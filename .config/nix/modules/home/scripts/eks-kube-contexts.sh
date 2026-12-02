# eks-kube-contexts: write one kubeconfig context per EKS cluster reachable
# through the AWS CLI profiles in ~/.aws/config — the kubectl counterpart of
# aws-sso-profiles.
#
# Contexts are named <profile>-<cluster>, e.g. cluster "api" seen through
# reed-dev-PowerUserAccess becomes reed-dev-PowerUserAccess-api. The context's
# user authenticates with that same profile, so the context name says which
# account and role kubectl acts as. Existing contexts are updated in place by
# `aws eks update-kubeconfig`; nothing is deleted. Contexts this command would
# have created for a scanned profile but whose cluster is gone are listed as
# stale.
#
# Wrapped by writeShellApplication (see home.nix), which supplies the shebang,
# `set -euo pipefail`, and aws/kubectl/jq on PATH.

usage() {
  cat <<'EOF'
Usage: eks-kube-contexts [options] [PROFILE...]

Create or update one kubeconfig context per EKS cluster reachable through AWS
CLI profiles. PROFILE defaults to every profile in ~/.aws/config except
"default".

Options:
  -m, --match REGEX    only scan profiles whose name matches REGEX
                       (e.g. 'PowerUserAccess$')
  -r, --region REGION  region to scan (repeatable; default: each profile's region)
  -A, --all-regions    scan every region enabled for the account
  -n, --dry-run        print the contexts without writing them
  -h, --help           show this help
EOF
}

match=""
regions=()
all_regions=0
dry_run=0
profiles=()

while [ $# -gt 0 ]; do
  case $1 in
    -m | --match)
      [ $# -ge 2 ] || { echo "error: $1 needs a value" >&2; exit 2; }
      match=$2
      shift 2
      ;;
    -r | --region)
      [ $# -ge 2 ] || { echo "error: $1 needs a value" >&2; exit 2; }
      regions+=("$2")
      shift 2
      ;;
    -A | --all-regions) all_regions=1; shift ;;
    -n | --dry-run) dry_run=1; shift ;;
    -h | --help) usage; exit 0 ;;
    -*) echo "error: unknown option: $1" >&2; usage >&2; exit 2 ;;
    *) profiles+=("$1"); shift ;;
  esac
done

if [ ${#profiles[@]} -eq 0 ]; then
  mapfile -t profiles < <(aws configure list-profiles | grep -vx default || true)
fi
if [ -n "$match" ]; then
  mapfile -t profiles < <(printf '%s\n' "${profiles[@]}" | grep -E -- "$match" || true)
fi
[ ${#profiles[@]} -gt 0 ] || { echo "error: no AWS profiles to scan" >&2; exit 1; }

# Fail fast on an expired SSO login, and log in once per session rather than
# once per profile: every profile of a session shares the same token.
ensure_login() {
  local profile=$1
  aws sts get-caller-identity --profile "$profile" >/dev/null 2>&1 && return 0
  echo "credentials for '$profile' are missing or expired; logging in..." >&2
  aws sso login --profile "$profile" >&2
}

profile_regions() {
  local profile=$1
  if [ "$all_regions" -eq 1 ]; then
    aws ec2 describe-regions --profile "$profile" --query 'Regions[].RegionName' --output text | tr '\t' '\n'
  elif [ ${#regions[@]} -gt 0 ]; then
    printf '%s\n' "${regions[@]}"
  else
    local r
    r=$(aws configure get region --profile "$profile" || true)
    [ -n "$r" ] || { echo "warning: '$profile' has no region; pass --region" >&2; return 0; }
    echo "$r"
  fi
}

declare -A wanted=()
count=0
for profile in "${profiles[@]}"; do
  ensure_login "$profile"
  while read -r region; do
    [ -n "$region" ] || continue
    while read -r cluster; do
      [ -n "$cluster" ] || continue
      ctx="$profile-$cluster"
      wanted[$ctx]=1
      count=$((count + 1))
      if [ "$dry_run" -eq 1 ]; then
        printf '%s\tcluster=%s region=%s profile=%s\n' "$ctx" "$cluster" "$region" "$profile"
        continue
      fi
      aws eks update-kubeconfig --name "$cluster" --region "$region" --profile "$profile" \
        --alias "$ctx" --user-alias "$ctx" >/dev/null
      echo "wrote $ctx" >&2
    done < <(aws eks list-clusters --profile "$profile" --region "$region" \
      --query 'clusters[]' --output text | tr '\t' '\n')
  done < <(profile_regions "$profile")
done

verb=$([ "$dry_run" -eq 1 ] && echo "would write" || echo "wrote")
echo "$verb $count context(s) from ${#profiles[@]} profile(s)" >&2

# Contexts named after a scanned profile whose cluster no longer exists.
while read -r ctx; do
  [ -n "$ctx" ] || continue
  [ -z "${wanted[$ctx]:-}" ] || continue
  for profile in "${profiles[@]}"; do
    if [[ $ctx == "$profile"-* ]]; then
      echo "stale: $ctx (cluster not found; remove with 'kubectl config delete-context $ctx')" >&2
      break
    fi
  done
done < <(kubectl config get-contexts -o name 2>/dev/null || true)
