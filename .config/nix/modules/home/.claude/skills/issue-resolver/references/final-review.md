# Final-review mode (trial)

An opt-in, cheaper alternative to the two scored loops: one independent check of
the finished change against the spec. It is on trial. The scored loops stay the
default until the comparison below says otherwise.

## Procedure

Replaces steps 5 and 7 of the main procedure; every other step is unchanged,
including the protected-domain gate and the draft PR.

1. Draft the plan and implement it test-first. No plan review; spike only if an
   unknown blocks the plan.
2. Run the tests, typecheck and build. Fix failures before asking for a review.
3. Dispatch one fresh `checker` agent with the acceptance criteria and the diff
   location — nothing about how the change was made (`maker-checker`).
4. On FAIL, fix what it reports and dispatch a fresh checker. At most 2 checks in
   total; if the second fails, mark the issue blocked and raise a DR.

## Comparing it with the scored loops

Run the same issue both ways, each from the same base commit in its own worktree,
and add a row per run to `evals/ledger.md`:

| Column | Meaning |
|---|---|
| issue, base commit | what was run |
| mode | `scored` or `final-review` |
| criteria met | acceptance criteria that hold, judged by a person or by hidden tests |
| defects | real defects found afterwards — by CI, a human, or a reviewer who does not know the mode |
| agents, tokens, minutes | cost |

Judge by criteria met and defects, never by either mode's own scores. After at
least 5 issues: if final-review meets as many criteria with no more defects, raise
a DR to make it the default. Otherwise delete this file.
