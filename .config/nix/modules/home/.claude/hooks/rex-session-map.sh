#!/bin/sh
# SessionStart hook: record which Claude session runs in which Rex pane.
#
# Rex can tell what program a pane runs but not its Claude session ID, which
# the rex-annotate "fork" verdict (~/.config/rex/claude_fork.lua) needs to
# `claude --resume <id> --fork-session`. SessionStart fires again on /clear,
# /compact and resume, so the file always holds the pane's current session.
# Outside Rex (no REX_BLOCK) it does nothing. It never fails the session.

[ -n "$REX_BLOCK" ] || exit 0

dir="${XDG_STATE_HOME:-$HOME/.local/state}/rex-claude"
# block:0123-... -> block_0123-..., the same mangling claude_fork.lua uses.
name=$(printf '%s' "$REX_BLOCK" | tr -c 'A-Za-z0-9-' '_')

mkdir -p "$dir" 2>/dev/null || exit 0
jq -c '{session_id, cwd}' >"$dir/$name.json.tmp" 2>/dev/null &&
  mv "$dir/$name.json.tmp" "$dir/$name.json"
exit 0
