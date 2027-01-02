"""Merge declared Codex settings into the config.toml that Codex also writes.

Usage: merge_config.py DECLARED TARGET [--untrust DIR]

Declared keys win; every other key in TARGET is kept. --untrust drops DIR's
[projects] entry. Feature flags that Codex has retired are dropped too. A
TARGET that is not valid TOML is left untouched, so a hand-edit typo never
costs the user their config or fails the whole switch.
"""
import argparse
import os
import sys
import tempfile

import tomlkit
from tomlkit.exceptions import TOMLKitError

RETIRED_FEATURES = ("web_search_request", "js_repl")


def merge(declared, target):
    for key, value in declared.items():
        if isinstance(value, dict) and isinstance(target.get(key), dict):
            merge(value, target[key])
        else:
            target[key] = value


def prune(target, untrust):
    target.get("projects", {}).pop(untrust, None)
    for feature in RETIRED_FEATURES:
        target.get("features", {}).pop(feature, None)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("declared")
    parser.add_argument("target")
    parser.add_argument("--untrust")
    args = parser.parse_args()

    with open(args.declared, encoding="utf-8") as f:
        declared = tomlkit.parse(f.read())
    try:
        with open(args.target, encoding="utf-8") as f:
            target = tomlkit.parse(f.read())
    except FileNotFoundError:
        target = tomlkit.document()
    except TOMLKitError as error:
        print(f"warning: {args.target} not updated: {error}", file=sys.stderr)
        return

    merge(declared, target)
    prune(target, args.untrust)
    merged = tomlkit.dumps(target)
    # mkstemp creates the file 0600, the mode Codex itself uses.
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(os.path.abspath(args.target)))
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(merged)
    os.replace(tmp, args.target)


if __name__ == "__main__":
    main()
