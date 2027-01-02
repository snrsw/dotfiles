"""Behaviour tests for the Claude Code / Codex hooks in ../.claude/hooks."""
import json
import pathlib
import subprocess
import tempfile
import unittest

HOOKS = pathlib.Path(__file__).resolve().parent.parent / ".claude" / "hooks"
BLOCK, ALLOW = 2, 0


def run(hook, payload):
    return subprocess.run(["bash", str(HOOKS / hook)], input=json.dumps(payload),
                          capture_output=True, text=True).returncode


class CommitGate(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = pathlib.Path(tmp.name)
        for name, recipe in (("failing", "false"), ("passing", "true"), ("with space", "false")):
            (self.root / name).mkdir()
            (self.root / name / "Makefile").write_text(f"test:\n\t@{recipe}\n")

    def gate(self, command, cwd="failing"):
        return run("pre-commit-test-gate.sh",
                   {"tool_input": {"command": command}, "cwd": str(self.root / cwd)})

    def test_blocks_every_spelling_of_commit(self):
        for command in ("git commit -m x", "git -C . commit -m x", "git -c a=b commit -m x",
                        "git --no-pager commit", "git --git-dir .git commit", "cd . && git commit",
                        ["bash", "-lc", "git commit -m x"]):
            with self.subTest(command=command):
                self.assertEqual(self.gate(command), BLOCK)

    def test_ignores_commands_that_do_not_commit(self):
        for command in ('echo "git commit"', "git commit-graph write", "git log", "git -C . status",
                        "git commit --no-verify -m x", "git -C . commit --no-verify"):
            with self.subTest(command=command):
                self.assertEqual(self.gate(command), ALLOW)

    def test_no_verify_inside_message_does_not_bypass(self):
        self.assertEqual(self.gate('git commit -m "drop --no-verify"'), BLOCK)

    def test_dash_c_runs_the_target_repository_tests(self):
        self.assertEqual(self.gate("git -C ../passing commit -m x"), ALLOW)
        self.assertEqual(self.gate("git -C ../failing commit -m x", cwd="passing"), BLOCK)
        self.assertEqual(self.gate("git -C '../with space' commit -m x", cwd="passing"), BLOCK)

    def test_unresolvable_target_fails_open(self):
        self.assertEqual(self.gate('git -C "$repo" commit -m x'), ALLOW)


class StopReminder(unittest.TestCase):
    def stop(self, *calls, active=False):
        with tempfile.NamedTemporaryFile("w", suffix=".jsonl") as f:
            for name, command in calls:
                f.write(json.dumps({"type": "assistant", "message": {"content": [
                    {"type": "tool_use", "name": name, "input": {"command": command}}]}}) + "\n")
            f.flush()
            return run("stop-verify-reminder.sh",
                       {"transcript_path": f.name, "stop_hook_active": active})

    EDIT = ("Edit", "")

    def test_reminds_when_last_edit_is_unverified(self):
        for calls in ([self.EDIT], [("Bash", "go test ./..."), self.EDIT],
                      [("Bash", "sed -i s/a/b/ f")], [("Bash", "sed -i '' s/a/b/ f")],
                      [("Bash", "cat > src/a.py <<'E'\nx\nE")], [("Bash", "echo x >> notes.md")]):
            with self.subTest(calls=calls):
                self.assertEqual(self.stop(*calls), BLOCK)

    def test_quiet_when_verified_after_the_edit(self):
        for command in ("go test ./...", "nix build .#x", "python3 -m unittest",
                        "sed -i s/a/b/ f && make test"):
            with self.subTest(command=command):
                self.assertEqual(self.stop(self.EDIT, ("Bash", command)), ALLOW)

    def test_quiet_when_nothing_was_edited(self):
        for command in ("ls 2>/dev/null", "cmd > /dev/null 2>&1", "jq . a > /tmp/x",
                        "git log --format='%h -> %s'", "sed -n 1,5p f"):
            with self.subTest(command=command):
                self.assertEqual(self.stop(("Bash", command)), ALLOW)

    def test_never_blocks_twice(self):
        self.assertEqual(self.stop(self.EDIT, active=True), ALLOW)


if __name__ == "__main__":
    unittest.main()
