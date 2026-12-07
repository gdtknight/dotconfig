import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SHARED_DIR = REPO_ROOT / "agents" / "shared"

if str(SHARED_DIR) not in sys.path:
    sys.path.insert(0, str(SHARED_DIR))

import sync_mcp  # noqa: E402


class SyncMcpTests(unittest.TestCase):
    def test_validate_servers_normalizes_http_and_stdio(self):
        servers = sync_mcp.validate_servers(
            {
                "mcpServers": {
                    "remote": {
                        "url": "https://example.com/mcp",
                        "headers": {"Authorization": "Bearer test"},
                    },
                    "local": {
                        "command": "npx",
                        "args": ["-y", "server"],
                        "env": {"API_ENV": "dev"},
                        "disabled": True,
                    },
                }
            }
        )
        self.assertEqual(servers["remote"]["type"], "http")
        self.assertFalse(servers["remote"]["disabled"])
        self.assertEqual(servers["local"]["type"], "stdio")
        self.assertTrue(servers["local"]["disabled"])

    def test_validate_servers_rejects_invalid_payloads(self):
        for bad in (
            {},
            {"mcpServers": {"a": {"url": "https://x", "command": "cmd"}}},
            {"mcpServers": {"a": {}}},
            {"mcpServers": {"a": {"url": "https://x", "type": "stdio"}}},
            {"mcpServers": {"a": {"command": "cmd", "args": "not-a-list"}}},
        ):
            with self.subTest(bad=bad):
                with self.assertRaises(ValueError):
                    sync_mcp.validate_servers(bad)

    def test_render_gemini_json_maps_url_to_server_url(self):
        servers = sync_mcp.validate_servers(
            {
                "mcpServers": {
                    "graphify": {
                        "type": "http",
                        "url": "https://api.graphify.com/mcp",
                        "disabled": False,
                    }
                }
            }
        )
        parsed = json.loads(sync_mcp.render_gemini_json(servers))
        self.assertEqual(
            parsed["mcpServers"]["graphify"]["serverUrl"],
            "https://api.graphify.com/mcp",
        )
        self.assertFalse(parsed["mcpServers"]["graphify"]["disabled"])

    def test_render_codex_block_places_enabled_before_env_table(self):
        servers = sync_mcp.validate_servers(
            {
                "mcpServers": {
                    "demo": {
                        "command": "node",
                        "args": [r"C:\path\to\script.js", "a\\nb"],
                        "env": {"FOO": "bar"},
                        "disabled": True,
                    }
                }
            }
        )
        block = sync_mcp.render_codex_block(servers)
        self.assertLess(
            block.index("enabled = false"),
            block.index("[mcp_servers.demo.env]"),
        )

        existing = (
            'model = "gpt-6-luna"\n\n'
            f"{sync_mcp.MANAGED_BEGIN}\nold\n{sync_mcp.MANAGED_END}\n"
        )
        merged = sync_mcp.merge_codex_toml(existing, block)
        self.assertIn(r"C:\\path\\to\\script.js", merged)
        self.assertIn('model = "gpt-6-luna"', merged)

    def test_sync_claude_config_merges_removes_disabled_and_sets_0600(self):
        servers = sync_mcp.validate_servers(
            {
                "mcpServers": {
                    "enabled_srv": {"url": "https://example.com/mcp", "disabled": False},
                    "disabled_srv": {"url": "https://old.com/mcp", "disabled": True},
                }
            }
        )
        with tempfile.TemporaryDirectory() as tmpdir:
            claude_path = os.path.join(tmpdir, ".claude.json")
            with open(claude_path, "w", encoding="utf-8") as fh:
                json.dump(
                    {
                        "otherSetting": 42,
                        "mcpServers": {
                            "custom_user": {"type": "http", "url": "https://custom.local"},
                            "disabled_srv": {"type": "http", "url": "https://old.com/mcp"},
                        },
                    },
                    fh,
                )

            sync_mcp.sync_claude_config(claude_path, servers, dry_run=True)
            with open(claude_path, "r", encoding="utf-8") as fh:
                before = json.load(fh)
            self.assertIn("disabled_srv", before["mcpServers"])

            sync_mcp.sync_claude_config(claude_path, servers, dry_run=False)
            with open(claude_path, "r", encoding="utf-8") as fh:
                after = json.load(fh)

            self.assertEqual(after["otherSetting"], 42)
            self.assertIn("custom_user", after["mcpServers"])
            self.assertIn("enabled_srv", after["mcpServers"])
            self.assertNotIn("disabled_srv", after["mcpServers"])

            new_claude = os.path.join(tmpdir, ".claude_new.json")
            sync_mcp.sync_claude_config(new_claude, servers, dry_run=False)
            mode = os.stat(new_claude).st_mode & 0o777
            self.assertEqual(mode, 0o600)


if __name__ == "__main__":
    unittest.main()
