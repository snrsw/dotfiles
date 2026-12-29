# decisions.md

DR log for the skills loop-engineering refactor (see plan.md), plus the
platform-support decisions below.

## Linux support (2026-07-31)

User answers when the config was extended to a second platform. A later session
should not "correct" these without asking.

- **Target: non-NixOS distro, standalone home-manager.** Not NixOS, not WSL. This
  is why `targets.genericLinux.enable` and nixGL are needed at all — on NixOS both
  would be wrong.
- **Architecture: x86_64-linux only.** aarch64-linux was offered and declined, so
  `systems` lists two entries. Adding arm64 later means adding its
  `newrelic-cli` release asset to the per-system table in flake.nix.
- **Scope: full desktop parity** — VS Code, ghostty, and fonts are ported, not just
  the CLI set. This is what pulls in nixGL and `fonts.fontconfig.enable`.
- **nixGL wrapper: `mesa`** (nixGL's `nixGLIntel`, which covers Intel and AMD).
  Chosen as the safe default because the target machine's GPU was not specified.
  An NVIDIA host needs `defaultWrapper = "nvidia"`, which is untested here.
- **Layout: separate module files** (`home.nix` shared + `darwin.nix` / `linux.nix`)
  rather than `lib.mkIf` guards inside one file.
- Do NOT: reintroduce `vscode` into `home.packages`. `programs.vscode` installs it,
  and on Linux that package is nixGL-wrapped — a second copy collides on `bin/code`.
- Not verified: no x86_64-linux build was run. Verification was cross-evaluation
  from darwin (catches option/type/attribute errors) plus a byte-identical darwin
  closure. First real Linux `switch` may still surface build-time breakage.

## DR: Scored review contract without a schema parameter
- **Date**: 2026-07-06
- **Context**: Rebuilding issue-resolver/issue-loop on the Agent tool, which cannot schema-constrain subagent output the way the (nonexistent) Workflow engine promised.
- **Decision**: Prompt + parse — every reviewer ends its reply with one fenced json block; one re-ask on parse failure, then the axis is blocked for the round.
- **Rationale**: Keeps the ≥ 80 gates machine-checkable. Free-text verdicts would degrade the loop to vibes.

## DR: Concurrency cap
- **Date**: 2026-07-06
- **Context**: The old cap came from the Workflow runtime; loop-automation's rails require an explicit one.
- **Decision**: MAX_PARALLEL = 10, shared across reviewers, refuters, and background implementers. (User override; the recommendation was 4.)
- **Rationale**: User call — more parallelism per round; still an explicit, stated cap.

## DR: Orchestration locus
- **Date**: 2026-07-06
- **Context**: Subagents may not be able to dispatch further subagents; whoever runs the loop must be able to fan out fresh-context reviewers.
- **Decision**: The main session orchestrates and dispatches all subagents. Nested per-issue orchestrators are a fast path only after verifying subagent nesting works in the environment.
- **Rationale**: A subagent that cannot fan out silently degrades to self-grading, which maker-checker forbids.

## DR: empirical-prompt-tuning — vendor vs keep third-party pin
- **Date**: 2026-07-06
- **Context**: The skill is nix-pinned from mizchi/skills (home.nix); it has upstream quirks (a dangling retrospective-codify reference, no ledger location, a SKILL-ja.md duplicate).
- **Decision**: Keep the pin. skill-lint (W11) whitelists the directory. Ledger convention for our own skills: `<skill>/evals/ledger.md`.
- **Rationale**: The quirks are peripheral to its value; a pin keeps maintenance at zero.

## DR: skill-lint as a GitHub Action
- **Date**: 2026-07-06
- **Context**: W11's deterministic gate only closes the loop if it fires without anyone remembering. A workflow file is an infrastructure change (protected domain).
- **Decision**: Yes — read-only Action (`permissions: contents: read`) on pull requests plus a weekly off-peak cron, with `workflow_dispatch` as the kill switch. Lands with W11.
- **Rationale**: A gate that depends on being remembered is not a gate.

## DR: Hook enforcement level for the quality gates
- **Date**: 2026-07-07
- **Context**: Wiring the automation layer (spec-first rule, routing, design-panel, checker agent) needed a call on the two settings.json hooks: does the PreToolUse test gate block `git commit` on failure, and does the Stop-hook verification nudge block the turn.
- **Decision**: Commit gate blocks (exit 2 on test failure, fail-open on unknown project shape / missing runner, `--no-verify` escape). Stop hook reminds once (exit 2 with `stop_hook_active` loop guard, fires only when the transcript shows edits but no test/verify activity).
- **Rationale**: User call ("block on commits"). A commit with failing tests is exactly what the gate exists to stop, and the block is deterministic; blocking every turn-end would nag on Q&A sessions, so the stop side stays a one-shot nudge.

## DR: Accept residual risks at the eval resource cutoff
- **Date**: 2026-07-07
- **Context**: Three-iteration empirical eval of the workflow layer ended when the org spend limit blocked the final routing probe. All criticals had passed two consecutive rounds where re-tested.
- **Decision**: Ship as-is. Accepted (all low, fail-open): heredoc/escaped-quote lexing in the commit gate, alternate git syntax evasion, the stop reminder's prose-grep suppression. Deferred one-time checks: reminder against a real transcript, design-panel name resolution from ~/.claude/workflows, and the skipped iter3 routing probe.
- **Rationale**: Severity trended down across iterations (bugs → corner cases → wording); the gate is fail-open by design, so residual misses degrade to "no gate", never a wrong block. The skill's resource-cutoff rule applies.

## DR: Response-style restatements — delete, keep, or measure first
- **Date**: 2026-07-30
- **Context**: C-wave dedup rule says eliminate the ~140 generic restatement lines across 10 skills; commit e86fd32 added them deliberately, on an admittedly unmeasured mechanism ("a foregrounded format spec beats passive background context").
- **Decision**: Measure first (C0). Delete only if executors without the restatements score comparably against the response-style checklist. Artifact-specific specializations stay either way.
- **Rationale**: Reversing a merged, reasoned decision needs evidence, not a competing article's general claim.

## DR: Safety rails duplicated in 3 loop skills
- **Date**: 2026-07-30
- **Context**: loop-automation, issue-loop, and issue-resolver each carry the five safety rails with drifted wording; plan.md had logged the duplication as deliberate.
- **Decision**: Keep the rails inline in all three (an unattended issue-resolver run never loads loop-automation), but make the five rails word-for-word identical, with only the constants (MAX_PARALLEL, MAX_ROUNDS) differing.
- **Rationale**: Rails are genuine safety constraints, exempt from the dedup rule; identical wording makes drift machine-checkable.

## DR: Stale "no workflow engine" claim
- **Date**: 2026-07-30
- **Context**: Three skills state "there is no workflow-script engine and no /goal built-in" as fact; the current harness ships a Workflow tool, so the fact is now false while the no-Workflow-orchestration decision stands.
- **Decision**: Reword from fact to decision — "orchestrate via Agent fan-out; do not use the Workflow tool even where present (user decision)" — stated once in loop-automation; the other two point at it.
- **Rationale**: A false factual claim erodes trust in the rest of the skill; the underlying user decision is unchanged.

## C0 verdict: response-style restatements are load-bearing only in template skills
- **Date**: 2026-07-30
- **Method**: Blind executor A/B runs (skill text with vs without its Response Style section), fixed 6-item checklist graded by fresh blind graders. pr-body: n=4 per variant; debug: n=2 per variant. Checklists and the decision rule (delete only if the without-variant lands within 10 points and its critical-item failures do not exceed the with-variant's) were fixed before any run. One grading round was discarded and redone because the grader's source material omitted a clause the executors had seen.
- **Scores**: pr-body with 77.3 / without 66.5 — gap 10.8, and the critical "lead with the conclusion" item passed 4/4 with vs 1/4 without (executors without the restatement reproduced the commit message's 60-word causal chain as the opening sentence). debug with 83.0 / without 87.5 — the without-variant scored higher with all critical items passing.
- **Decision**: Keep restatements in skills that hand over a fixed output template (pr-body, commit-message, pr-dependency-review, issue-loop, issue-resolver, plan-state, extract-skill-from-session, replay-prompt). Delete them in free-form-artifact skills: debug (measured) and maker-checker (same artifact class — a free-form verdict; extended by analogy, not measured).
- **Rationale**: The e86fd32 hypothesis ("a foregrounded format spec beats passive background context") is confirmed exactly where a format spec exists and refuted where none does. The always-loaded rules/response-style.md carries free-form outputs on its own.

## DR: Superpowers plugin skill overlap
- **Date**: 2026-07-30
- **Context**: 9 superpowers skills compete with local skills (tdd, debug, git-wt, maker-checker, plan-state, issue-resolver) for the same triggers — the largest single context cost found in the audit.
- **Decision**: Out of C-wave scope; handle as a separate follow-up task.
- **Rationale**: Third-party plugin configuration is a different change surface (settings.json) with its own trade-offs; bundling it would blur the C-wave's verification.

## DR: Codex parity for skills and rules
- **Date**: 2026-09-02
- **Context**: `~/.codex/AGENTS.md` and `~/.agents/skills` were already wired, but Codex loaded only 1 of the 21 skills and none of the three rules. Measured with `codex debug prompt-input` on codex-cli 0.151.0, which renders the model-visible prompt.
- **Root cause**: Codex does not follow a symlinked `SKILL.md`. `recursive = true` on `home.file.".agents/skills"` produces exactly that — a real directory holding one symlink per file. `terminal-browser` was the only skill Codex saw because darwin.nix declares it as a whole-directory symlink. Isolated with three probe skills: real dir + real file loads, symlinked dir loads, real dir + symlinked file does not.
- **Decision**: One `home.file` entry per skill, generated from `builtins.readDir ./.claude/skills`, so each skill directory is symlinked as a unit. Not a single non-recursive `.agents/skills` link — that would collide with darwin.nix's `terminal-browser` entry and block adding third-party skills individually.
- **Decision**: `~/.codex/AGENTS.md` is a generated concatenation of `CLAUDE.md` plus `rules/*.md`. Codex has no equivalent of `~/.claude/rules`, and `~/.codex/rules/` is a sandbox-permission file, not instructions. The rules stay separate files on disk, so Claude Code's own loading is unchanged.
- **Decision**: Own skills only. The four nix-pinned third-party skills (eli5, grilling, grill-me, empirical-prompt-tuning) stay Claude-only — they are written for Claude Code and untested on Codex.
- **Decision**: No per-skill exclusion list. `loop-automation` is largely about Claude Code Routines, but it also covers GitHub Actions, and an exclusion list is one more thing to keep in sync.
- **Verified**: All 21 skills and all three rules appear in Codex's prompt; nothing was truncated by the skills context budget. Darwin builds, Linux cross-evaluates. Rewording the 7 skills that name Claude-only tools is still deferred — see plan.md.

## Goal-section A/B: inconclusive, because `goal-relevance` and `entropy` contradict each other
- **Date**: 2026-09-13
- **Method**: Blind executor A/B over the four `document-style` evals. A = skill at `origin/main`, B = the same skill plus the `## Goal` section. Each arm's `SKILL.md` was injected identically via `claude -p --safe-mode --append-system-prompt`, so neither arm saw the machine's installed skills, CLAUDE.md, or hooks. 2 runs per eval per arm (16 runs); one fresh grader per run, seeing only the produced document and the assertion list — never the arm.
- **Scores**: A 60/68 assertions passed (88%), B 58/68 (85%). Split by eval type: generative (design doc, Japanese explainer) A 32/34, B 34/34; revision (`revise-*`) A 28/34, B 24/34. `goal-relevance`, the assertion added with the section: A 8/8, B 6/8. `information-preserved`: A 4/4, B 4/4.
- **Root cause of the `goal-relevance` result**: clause 1 of the assertion ("names what it should let the reader decide, do, or understand") rewards the sentence that the skill's own no-announcement rule deletes, so it fights `entropy` in the same eval. On `revise-overwrought-rollout` the two assertions traded places run for run: A/2 and B/2 each wrote "This document describes … so that …", each passed `goal-relevance` citing that sentence, and each failed `entropy` citing the same sentence; B/1 deleted the announcement, passed `entropy`, and failed `goal-relevance` for stating "no reader-oriented purpose". Clause 1 is also graded inconsistently — A/1 passed it on title-plus-thesis alone, which B/1 was failed for.
- **Decision**: The `## Goal` section stays, as the user requested. The measurement neither supports nor refutes it: the one assertion that was supposed to test it is measuring an artifact of its own wording.
- **Decision**: Narrow `goal-relevance` to its second clause — every sentence advances what the document is for, with no true-but-irrelevant background — in all four evals. Clause 1 duplicated `overview-first` and collided with `entropy`. The narrowed assertion is unmeasured; the next run of these evals is its first.
- **Over-deletion hypothesis**: raised mid-run when a baseline revision kept a phase table and a concrete 1% → 2% → 4% → 8% example that the treatment run dropped. Not supported and not refuted. `information-preserved` held 4/4 in both arms, so no hard fact was lost; every B loss fell on the revision evals (`complex-fact-example`, `no-back-references`, `inline-references`), but each is a single run.
- **Unrelated findings, present in both arms**: `bold-skim-layer` fails 0/2 in both arms on `revise-overwrought-rollout` because the assertion forbids bold on labels while the skill's Emphasis section explicitly permits it at the head of a list item — the assertion and the skill disagree, and one of them should change. `complex-fact-example` is weak in both arms (A 1/2, B 0/2): executors restate the doubling rule abstractly instead of giving a step sequence.
- **Method caveats**: n=2 per cell, so a 60-vs-58 split is noise. The runner filled its parallel pool in list order, so all arm-A runs executed before all arm-B runs rather than interleaved; grading was blind and the skill difference was injected deterministically, so this does not bias the comparison, but it is not a controlled ordering.

## DR: Drafting Process placement
- **Date**: 2026-09-16
- **Context**: Reviewing `document-style` against Vitter's "Structure + Style = Communication" (2011) found product rules and revision tools but no composition procedure. Version-by-version refinement is the one rule Vitter marks as most important.
- **Decision**: A short section in `document-style`, gated to writing from scratch, with the worked example in `references/drafting-process.md`. Not a separate skill.
- **Rationale**: "write a doc" is one trigger and should load rules and process together. The process exists to produce the structure the Top-Down Structure section demands. Four steps do not justify a skill. Matches the earlier move of the verification loop into `references/`. A separate skill only makes sense for an outline-approval workflow, which can call `document-style` later without moving anything.
- **Scope of the same review**: adopted sentence order (active voice, verb near subject, known before new) and the no-bare-this rule; deferred phrase-level fillers, italics for defined terms, and an English-mechanics reference file; rejected Vitter's ban on singular "they" as outdated.

## DR: How prv and agnt follow new releases
- **Date**: 2026-10-22
- **Context**: prv and agnt should install at their newest release tag without the tag written into this repo. A git or github flake input cannot express "newest tag": with a ref it is fixed, without one it follows the default branch.
- **Decision**: Publish each release tag of both repos to FlakeHub (snrsw/prv#91, snrsw/agnt#9) and use `https://flakehub.com/f/snrsw/<repo>/*` inputs here. agnt also gains `packages.default`, so its overlay entry becomes `agnt.packages.<system>.default` like prv's.
- **Rationale**: `*` resolves to the highest published version on a plain `nix flake update`, which the daily lock-update workflow already runs. Rejected: following the default branch (gives the newest commit, not the newest release) and the `hm-switch` tag-rewrite function (works, but needs a custom command and edits `flake.nix` on every switch).

## DR: Verify and auto-merge the daily flake.lock PR
- **Date**: 2026-12-05
- **Context**: The daily update PR was only evaluated, never built, and waited for a manual merge. Evaluation misses packages that fail to compile, drifted fetch hashes and broken overrides.
- **Decision**: A new `check-flake.yml` builds `activationPackage` for `x86_64-linux` on ubuntu and `aarch64-darwin` on a macOS arm64 runner, using `cache.numtide.com` so codex is not compiled. It also runs on PRs that touch `.config/nix`. After both builds pass, it squash-merges the update PR, but only if the PR changes nothing but `flake.lock` and the branch head is still the tested commit. The update workflow no longer evaluates; it dispatches the check instead.
- **Rationale**: A PR opened with `GITHUB_TOKEN` triggers no `pull_request` workflows, but a `workflow_dispatch` does run, so no PAT or GitHub App is needed. The workflow merges the PR itself rather than using GitHub's auto-merge, because auto-merge needs "Allow auto-merge" plus a required-status-check ruleset on `main`, and neither is set up. Rejected: a PAT (a long-lived secret to rotate) and building inside the update workflow (the checks would not appear on the PR).

## DR: Where antigravity-cli comes from
- **Date**: 2026-12-19
- **Context**: Google's Antigravity CLI (`agy`) should be on PATH on both platforms. Upstream documents only a `curl | bash` installer, which home-manager cannot pin or update.
- **Decision**: Install `llm-agents.antigravity-cli` from numtide/llm-agents.nix, the input that already supplies codex.
- **Rationale**: Both llm-agents.nix and nixpkgs package the same upstream release tarballs for `aarch64-darwin` and `x86_64-linux`. llm-agents.nix follows releases faster (1.5.30 at the current lock versus 1.5.21 in the locked nixpkgs and 1.5.29 on nixos-unstable), `cache.numtide.com` already serves its builds in CI, and its darwin build checks Google's code signature. The daily `nix flake update` moves it like codex. Rejected: nixpkgs `antigravity-cli` (lags behind releases) and the upstream installer script (unpinned, writes outside the Nix store).

## DR: Agent config audit against December 2026 guidance
- **Date**: 2026-12-30
- **Context**: An audit of the Claude Code and Codex setup against Anthropic's and OpenAI's current guidance. The user approved seven fixes plus the simplification items.
- **Decision**: Secrets and irreversible git commands are denied, and `git push`, `git restore` and `gh pr merge` ask first. Effort defaults to `medium` and fast mode is opt-in per session. Agent teams are off.
- **Decision**: `~/.codex/config.toml` is merged from a declared subset, not replaced, because Codex keeps its own state there. The home directory is no longer a trusted project. `~/.codex/hooks.json` is replaced on every switch, which drops the Orca hooks; Orca is no longer installed.
- **Decision**: `pr-change-map` and `pr-dependency-review` keep their own copies of the shared scripts, and `scripts/check-agent-config.sh` fails when they differ. Each skill has to work alone, so a shared directory or a symlink would break it under Codex.
- **Decision**: `issue-resolver` gains an opt-in final-review mode. The scored loops stay the default until its ledger holds a comparison over at least 5 issues.
- **Consequence**: An unattended run stops at `git push`, including `issue-loop` and `issue-resolver` opening draft PRs. Remove the two push rules from `permissions.ask` if that costs more than it protects.
- **Not done**: The Bash sandbox stays off. Its effect on the Nix daemon, `gh` and SSH was not tested. The new evals for `okf`, `commit-message` and `pr-body` were written but not run.
