---
name: codex
description: Use OpenAI Codex CLI to run AI-powered coding tasks in the terminal. Use when the user wants to run codex, delegate a task to codex, use codex exec for non-interactive runs, or review code with codex.
---

# Codex CLI

Codex is a second coding agent, on a different model. Reach for it to get an
independent review, or to hand off a self-contained task.

Its flags change between releases. The commands below were checked against
codex-cli 0.180.0; if one is rejected, trust `codex <command> --help` over this
file.

## Review

```sh
codex review --uncommitted        # staged, unstaged and untracked changes
codex review --base main          # this branch against main
codex review --commit <sha>
codex review "<instructions>"     # e.g. the spec to check the change against
```

## Delegate a task

```sh
codex exec -s read-only "explain how auth tokens are refreshed"
codex exec -s workspace-write "add tests for src/parser.ts; run them"
codex exec -s workspace-write - < prompt.md
```

- Codex starts with no knowledge of this conversation. State the goal, the
  constraints, and how to tell it worked.
- Pick the narrowest sandbox that can do the job. Never pass a
  `--dangerously-*` flag unless the user asks for it by name.
- `-o <file>` saves the final message; `-C <dir>` sets the working directory;
  `--worktree` keeps the edits out of the current checkout.
- Leave the model and effort to the user's config. Override with `-m` or
  `--effort` only when asked.
- Edits land directly in the working tree. Read the diff before reporting the
  task as done.

## Continue a session

```sh
codex exec resume --last "now handle the empty-input case"
```
