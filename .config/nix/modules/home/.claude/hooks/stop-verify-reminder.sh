#!/usr/bin/env bash
# Stop reminder (one-shot): if this session edited files and no test/verify
# command ran after the last edit, nudge once before finishing.
# Detection parses tool_use entries with jq instead of grepping raw text:
# transcripts embed skill listings and prose that mention test commands,
# so a raw grep is permanently suppressed. Never blocks twice
# (stop_hook_active) and fails open on any parse error.
set -u

command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)

active=$(printf '%s' "$input" | jq -r '.stop_hook_active // false')
[ "$active" = "true" ] && exit 0

transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty')
[ -f "$transcript" ] || exit 0

# Emit one word per relevant tool call, in order: "edit" or "verify". A Bash
# call that does both (`sed -i … && go test`) counts as verified.
# Bash edits are recognised by a short list of in-place editors plus redirects
# to a file. Redirects to /dev, /tmp, a variable or another descriptor are
# scratch output, not edits. Known limit: scripts that write files themselves
# (python, node) are not seen.
events=$(jq -rR '
  fromjson? | select(.type == "assistant") | .message.content[]?
  | select(.type == "tool_use")
  | if (.name | test("^(Edit|Write|NotebookEdit)$")) then "edit"
    elif .name == "Bash" then
      (.input.command // "")
      | if test("pytest|unittest|vitest|jest|(npm|pnpm|yarn|bun)( run)? test|cargo (test|nextest|check|clippy)|go (test|vet)|(make|just) (test|check)|nix flake check|nix(-| )build|nix-instantiate|home-manager (build|switch)|shellcheck|bats|ctest|check-agent-config") then "verify"
        elif test("(^|[\\s;|&(])(sed\\s+(-[a-zA-Z]+\\s+)*-[a-zA-Z]*i|perl\\s+-[a-zA-Z]*i|git\\s+apply|patch\\s|tee\\s+(-a\\s+)?[^\\s/$\"-])")
          or test("(^|[^0-9&>=-])>{1,2}\\|?\\s*\"?(?!/dev/|/tmp/|/private/tmp/)[A-Za-z0-9_./~]") then "edit"
        else empty end
    else empty end
' "$transcript" 2>/dev/null)

# The last event decides: a test run before the final edit proves nothing
# about that edit.
[ "$(printf '%s\n' "$events" | tail -1)" = "edit" ] || exit 0

echo "Files were edited after the last test or verify run (or none ran). Verify the change (run tests, or exercise the affected flow) before finishing — or state plainly why verification does not apply." >&2
exit 2
