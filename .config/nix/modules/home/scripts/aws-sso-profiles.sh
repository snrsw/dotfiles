# aws-sso-profiles: write one ~/.aws/config profile per account × role that an
# IAM Identity Center (SSO) session can reach.
#
# Profiles are named <account-name-in-kebab-case>-<RoleName>, e.g. the
# PowerUserAccess role in account "ReedDev" becomes reed-dev-PowerUserAccess.
# Existing profiles are updated in place with `aws configure set`; nothing is
# deleted. Profiles bound to the session that SSO no longer offers are listed
# as stale so they can be removed by hand.
#
# Wrapped by writeShellApplication (see home.nix), which supplies the shebang,
# `set -euo pipefail`, and aws/jq on PATH.

usage() {
  cat <<'EOF'
Usage: aws-sso-profiles [options] [SSO_SESSION]

Create or update one AWS CLI profile per account and role reachable through an
sso-session in ~/.aws/config.

SSO_SESSION defaults to the only [sso-session ...] in the config.

Options:
  -r, --region REGION  region written to each profile
                       (default: [default] region, else the session's sso_region)
  -n, --dry-run        print the profiles without writing them
  -h, --help           show this help
EOF
}

config_file=${AWS_CONFIG_FILE:-$HOME/.aws/config}
region=""
dry_run=0
session=""

while [ $# -gt 0 ]; do
  case $1 in
    -r | --region)
      [ $# -ge 2 ] || { echo "error: $1 needs a value" >&2; exit 2; }
      region=$2
      shift 2
      ;;
    -n | --dry-run) dry_run=1; shift ;;
    -h | --help) usage; exit 0 ;;
    -*) echo "error: unknown option: $1" >&2; usage >&2; exit 2 ;;
    *)
      [ -z "$session" ] || { echo "error: only one SSO_SESSION allowed" >&2; exit 2; }
      session=$1
      shift
      ;;
  esac
done

[ -f "$config_file" ] || { echo "error: $config_file not found; run 'aws configure sso' first" >&2; exit 1; }

# Print the value of KEY inside the [SECTION] header of the config file.
ini_get() {
  awk -v section="[$1]" -v key="$2" '
    /^[[:space:]]*\[/ { in_section = ($0 == section); next }
    in_section {
      line = $0
      sub(/[[:space:]]*[#;].*$/, "", line)
      split(line, kv, "=")
      k = kv[1]; gsub(/[[:space:]]/, "", k)
      if (k == key) { v = substr(line, index(line, "=") + 1); gsub(/^[[:space:]]+|[[:space:]]+$/, "", v); print v; exit }
    }
  ' "$config_file"
}

if [ -z "$session" ]; then
  mapfile -t sessions < <(sed -nE 's/^[[:space:]]*\[sso-session[[:space:]]+([^]]+)\][[:space:]]*$/\1/p' "$config_file")
  case ${#sessions[@]} in
    0) echo "error: no [sso-session ...] in $config_file; run 'aws configure sso' first" >&2; exit 1 ;;
    1) session=${sessions[0]} ;;
    *) echo "error: several sso-sessions found (${sessions[*]}); pass one as SSO_SESSION" >&2; exit 2 ;;
  esac
fi

start_url=$(ini_get "sso-session $session" sso_start_url)
sso_region=$(ini_get "sso-session $session" sso_region)
[ -n "$start_url" ] && [ -n "$sso_region" ] || {
  echo "error: [sso-session $session] needs sso_start_url and sso_region" >&2
  exit 1
}
[ -n "$region" ] || region=$(ini_get default region)
[ -n "$region" ] || region=$sso_region

# Newest cached access token issued for this start URL, or nothing.
cached_token() {
  local cache_dir=$HOME/.aws/sso/cache
  [ -d "$cache_dir" ] || return 0
  # Unrelated cache files may not parse; skip them rather than fail.
  # shellcheck disable=SC2016 # $url is a jq variable, not a shell one.
  {
    find "$cache_dir" -maxdepth 1 -name '*.json' -print0 |
      xargs -0 -r -n 1 jq -r --arg url "${start_url%/}" '
        select(.accessToken? and ((.startUrl // "") | rtrimstr("/")) == $url)
        | [.expiresAt, .accessToken] | @tsv' 2>/dev/null || true
  } | sort -r | awk -F '\t' 'NR == 1 { print $2 }'
}

list_accounts() {
  aws sso list-accounts --access-token "$1" --region "$sso_region" --output json
}

token=$(cached_token)
if [ -z "$token" ] || ! accounts_json=$(list_accounts "$token" 2>/dev/null); then
  echo "SSO token for '$session' is missing or expired; logging in..." >&2
  aws sso login --sso-session "$session" >&2
  token=$(cached_token)
  [ -n "$token" ] || { echo "error: no SSO token cached after login" >&2; exit 1; }
  accounts_json=$(list_accounts "$token")
fi

# CamelCase / spaces / underscores -> kebab-case: "ReedDev" -> "reed-dev".
kebab() {
  sed -E 's/([a-z0-9])([A-Z])/\1-\2/g; s/[^A-Za-z0-9]+/-/g; s/^-+|-+$//g' <<<"$1" | tr '[:upper:]' '[:lower:]'
}

declare -A wanted=()
count=0
while IFS=$'\t' read -r account_id account_name; do
  prefix=$(kebab "$account_name")
  [ -n "$prefix" ] || prefix=$account_id
  while read -r role; do
    [ -n "$role" ] || continue
    profile="$prefix-$role"
    wanted[$profile]=1
    count=$((count + 1))
    if [ "$dry_run" -eq 1 ]; then
      printf '[profile %s]\nsso_session = %s\nsso_account_id = %s\nsso_role_name = %s\nregion = %s\n\n' \
        "$profile" "$session" "$account_id" "$role" "$region"
      continue
    fi
    aws configure set sso_session "$session" --profile "$profile"
    aws configure set sso_account_id "$account_id" --profile "$profile"
    aws configure set sso_role_name "$role" --profile "$profile"
    aws configure set region "$region" --profile "$profile"
    echo "wrote $profile" >&2
  done < <(aws sso list-account-roles --access-token "$token" --account-id "$account_id" \
    --region "$sso_region" --query 'roleList[].roleName' --output text | tr '\t' '\n')
done < <(jq -r '.accountList[] | [.accountId, .accountName] | @tsv' <<<"$accounts_json")

verb=$([ "$dry_run" -eq 1 ] && echo "would write" || echo "wrote")
echo "$verb $count profile(s) for sso-session '$session' (region $region)" >&2

# Profiles bound to this session that SSO no longer offers.
while read -r profile; do
  [ -n "$profile" ] || continue
  [ "$(ini_get "profile $profile" sso_session)" = "$session" ] || continue
  [ -n "${wanted[$profile]:-}" ] || echo "stale: $profile (not offered by SSO; remove it by hand if unused)" >&2
done < <(sed -nE 's/^[[:space:]]*\[profile[[:space:]]+([^]]+)\][[:space:]]*$/\1/p' "$config_file")
