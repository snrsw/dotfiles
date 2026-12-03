#!/usr/bin/env bash
# Print a Markdown table of the top-level flake inputs whose locked revision
# differs between two flake.lock files.
#
#   flake-lock-diff.sh OLD_LOCK NEW_LOCK
set -euo pipefail

old=$1
new=$2

jq -r --slurpfile old "$old" '
  def info(n):
    (n.locked // {}) as $l
    | "\(($l.rev // $l.version // "?") | tostring | .[0:12]) (\(($l.lastModified // 0) | strftime("%Y-%m-%d")))";
  . as $new
  | ["| Input | Before | After |", "|---|---|---|"]
  + [ $new.nodes.root.inputs | to_entries[]
      | .key as $k
      | ($old[0].nodes[$old[0].nodes.root.inputs[$k] // ""] // null) as $o
      | ($new.nodes[.value]) as $n
      | select(($o.locked.narHash // "") != ($n.locked.narHash // ""))
      | "| \($k) | \(if $o then info($o) else "(new)" end) | \(info($n)) |" ]
  | if length == 2 then "No top-level input changed." else .[] end
' "$new"
