import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parent.parent
HOOK_DIR = REPO_ROOT / "agents" / "shared" / "hooks"
HOOK_PATH = HOOK_DIR / "hook.py"

if str(HOOK_DIR) not in sys.path:
    sys.path.insert(0, str(HOOK_DIR))

import hook  # noqa: E402


class HookPreToolSubprocessTests(unittest.TestCase):
    def _run_pre_tool(self, payload_or_raw):
        raw = (
            payload_or_raw
            if isinstance(payload_or_raw, str)
            else json.dumps(payload_or_raw)
        )
        return subprocess.run(
            [sys.executable, str(HOOK_PATH), "pre-tool"],
            input=raw,
            text=True,
            capture_output=True,
            timeout=5,
        )

    def assert_blocked(self, payload_or_raw):
        res = self._run_pre_tool(payload_or_raw)
        self.assertEqual(res.returncode, 2, f"stdout={res.stdout!r}, stderr={res.stderr!r}")
        out = json.loads(res.stdout)
        self.assertEqual(out.get("decision"), "deny")

    def assert_allowed(self, payload):
        res = self._run_pre_tool(payload)
        self.assertEqual(res.returncode, 0, f"stdout={res.stdout!r}, stderr={res.stderr!r}")
        out = json.loads(res.stdout)
        self.assertEqual(out.get("decision"), "allow")

    def test_fail_closed_on_invalid_or_non_object_json(self):
        self.assert_blocked("{invalid")
        self.assert_blocked("[1, 2, 3]")
        self.assert_blocked('"just a string"')

    def test_blocks_dangerous_rm_bypasses(self):
        home = os.path.expanduser("~")
        real_home = os.path.realpath(home)
        for cmd in (
            "sudo env rm -rf /",
            "sudo -u root /bin/rm -rf /etc",
            "rm -rf /./",
            "rm -rf /tmp/..",
            "rm -rf $HOME",
            "rm -rf ~/./",
            "rm -rf ~/.cache/..",
            "rm -rf $HOME/.cache/..",
            f"rm -rf {real_home}",
            f"rm -rf {home}/*",
            'bash -c "rm -rf /"',
            'env -S "rm -rf /"',
            'env --split-string="rm -rf /"',
            "timeout 10 rm -rf /var",
        ):
            with self.subTest(cmd=cmd):
                self.assert_blocked({"tool_name": "Bash", "tool_input": {"command": cmd}})

    def test_blocks_dangerous_chmod_bypasses(self):
        for cmd in (
            "sudo /bin/chmod -R 777 /etc",
            "chmod -R a+rwx ~",
            "chmod -R 0777 /",
        ):
            with self.subTest(cmd=cmd):
                self.assert_blocked({"tool_name": "Bash", "tool_input": {"command": cmd}})

    def test_blocks_dangerous_git_commands(self):
        for cmd in (
            "git -C . push --force",
            "git -C repo reset --hard",
            "git push origin -f",
            "git push -fu origin main",
            "git push origin +main",
            "git clean -fd",
            "git checkout .",
            "git checkout -f",
        ):
            with self.subTest(cmd=cmd):
                self.assert_blocked({"tool_name": "Bash", "tool_input": {"command": cmd}})

    def test_allows_safe_commands_and_force_with_lease(self):
        for cmd in (
            "rm -rf /tmp/build-cache",
            "rm -rf ~/.cache/mytool",
            "chmod -R a+rX /opt/nvim.new",
            "git push --force-with-lease origin feat/test",
            "git push --force-if-includes origin feat/test",
            'git commit -m "avoid git reset --hard"',
        ):
            with self.subTest(cmd=cmd):
                self.assert_allowed({"tool_name": "Bash", "tool_input": {"command": cmd}})

    def test_blocks_sensitive_files_symlinks_and_write_secrets(self):
        home = os.path.expanduser("~")
        for cmd in (
            "cat<.env",
            'bash -c "cat .env"',
            "python3 -c 'open(\".env\").read()'",
            f"cat {home}/.ssh/id_ed25519_gdtknight",
            f"cat {home}/.config/dotconfig/git-accounts.env",
            "cat ~/.netrc",
        ):
            with self.subTest(cmd=cmd):
                self.assert_blocked({"tool_name": "Bash", "tool_input": {"command": cmd}})

        self.assert_blocked(
            {"tool_name": "read_file", "tool_input": {"file_path": "~/.ssh/id_ed25519_gdtknight"}}
        )

        with tempfile.TemporaryDirectory() as tmpdir:
            env_file = os.path.join(tmpdir, ".env")
            with open(env_file, "w", encoding="utf-8") as fh:
                fh.write("SECRET=1\n")
            link_file = os.path.join(tmpdir, "safe_name.txt")
            os.symlink(env_file, link_file)
            self.assert_blocked({"tool_name": "read_file", "tool_input": {"file_path": link_file}})

        anthropic_dummy = "sk-ant-" + "a" * 24
        github_dummy = "ghp_" + "a" * 36
        self.assert_blocked(
            {
                "tool_name": "write_file",
                "tool_input": {
                    "Path": "a.py",
                    "Content": f"token = '{anthropic_dummy}'",
                },
            }
        )
        self.assert_blocked(
            {
                "tool_name": "edit_file",
                "tool_input": {
                    "Path": "a.py",
                    "Edits": [
                        {
                            "Target": "a",
                            "Replacement": github_dummy,
                        }
                    ],
                },
            }
        )

    def test_allows_template_files_and_placeholders(self):
        self.assert_allowed(
            {"tool_name": "read_file", "tool_input": {"file_path": ".env.example"}}
        )
        self.assert_allowed(
            {
                "tool_name": "write_file",
                "tool_input": {"Path": "README.md", "Content": 'OPENAI_KEY="sk-ant-..."'},
            }
        )

    def test_gemini_toolcall_payload_format(self):
        self.assert_blocked(
            {
                "toolCall": {
                    "name": "run_command",
                    "args": {"CommandLine": "git reset --hard"},
                }
            }
        )
        self.assert_allowed(
            {
                "toolCall": {
                    "name": "run_command",
                    "args": {"CommandLine": "git status"},
                }
            }
        )


class HookFormatFileTests(unittest.TestCase):
    def test_format_file_docker_isolation_and_fallback(self):
        real_home = os.path.realpath(os.path.expanduser("~"))
        with tempfile.TemporaryDirectory() as tmpdir:
            sample_py = os.path.join(tmpdir, "-sample.py")
            with open(sample_py, "w", encoding="utf-8") as fh:
                fh.write("x=1\n")
            real_tmpdir = os.path.realpath(tmpdir)

            calls = []

            def fake_run(cmd, **kwargs):
                calls.append((cmd, kwargs))
                return mock.Mock(returncode=1 if os.path.basename(cmd[0]) == "docker" else 0)

            with mock.patch(
                "hook.shutil.which",
                side_effect=lambda b: f"/usr/bin/{b}" if b in ("docker", "ruff") else None,
            ):
                with mock.patch("hook.subprocess.run", side_effect=fake_run):
                    hook.format_file(sample_py)

            self.assertEqual(len(calls), 2)
            docker_cmd, docker_kw = calls[0]
            self.assertIn("--network=none", docker_cmd)
            self.assertIn("--cap-drop=ALL", docker_cmd)
            self.assertIn("--security-opt=no-new-privileges", docker_cmd)
            self.assertIn("--user", docker_cmd)
            self.assertIn("HOME=/tmp", docker_cmd)
            self.assertIn(f"{real_tmpdir}:/workspace", docker_cmd)
            self.assertNotIn(f"{real_home}:{real_home}", docker_cmd)
            self.assertNotIn("/private:/private", docker_cmd)
            self.assertIn("--", docker_cmd)
            self.assertEqual(docker_cmd[-1], "/workspace/-sample.py")
            self.assertEqual(docker_kw["timeout"], hook.DOCKER_TIMEOUT_SECONDS)

            local_cmd, local_kw = calls[1]
            self.assertIn("--", local_cmd)
            self.assertEqual(local_cmd[-1], os.path.realpath(sample_py))
            self.assertEqual(local_kw["timeout"], hook.LOCAL_TIMEOUT_SECONDS)

    def test_skips_excalidraw_markdown(self):
        with mock.patch("hook.shutil.which") as mock_which:
            hook.format_file("/tmp/diagram.excalidraw.md")
            mock_which.assert_not_called()


if __name__ == "__main__":
    unittest.main()
