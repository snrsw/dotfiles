#!/usr/bin/env bash
# Checks the agent configuration under .config/nix/modules/home: hook behaviour,
# skill script tests, JSON validity, and copies that must not drift apart.
# Needs bash, jq, make and python3 only, so it runs the same locally and in CI.
set -euo pipefail
cd "$(dirname "$0")/../.config/nix/modules/home"

echo "== JSON parses"
find .claude .codex -name '*.json' -print0 | xargs -0 -n1 jq empty

echo "== hooks"
python3 -m unittest discover -s tests

echo "== skill scripts"
for dir in .claude/skills/*/scripts; do
  (cd "$dir" && python3 -m unittest discover -p 'test_*.py')
done

# Each skill must work on its own (Codex links them one by one), so the shared
# scripts are copied rather than imported. diff_deps.py differs on purpose:
# pr-change-map's version reports every fan-in change.
echo "== shared scripts are identical"
for script in archetype_signals call_graph_slice containment_detect normalize_deps test_normalize_deps; do
  cmp ".claude/skills/pr-change-map/scripts/$script.py" \
    ".claude/skills/pr-dependency-review/scripts/$script.py"
done

echo "agent config OK"
