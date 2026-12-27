"""Offline schema and path validation for server.json and .claude-plugin manifests."""

import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO_URL = "https://github.com/omerdeb/computer-use-linux"
OWNER_URL = "https://github.com/omerdeb"


def _load_json(rel_path: str) -> dict:
    path = ROOT / rel_path
    assert path.is_file(), f"missing manifest: {rel_path}"
    data = json.loads(path.read_text(encoding="utf-8"))
    assert isinstance(data, dict), f"{rel_path} must be a JSON object"
    return data


class PluginManifestsTest(unittest.TestCase):
    def test_server_json(self):
        data = _load_json("server.json")
        for key in ("$schema", "name", "title", "description", "version", "websiteUrl", "repository", "packages"):
            self.assertIn(key, data)
            self.assertTrue(data[key], f"server.json missing non-empty {key}")

        self.assertEqual(data["name"], "io.github.omerdeb/computer-use-linux")
        self.assertEqual(data["repository"].get("url"), REPO_URL)
        self.assertEqual(data["repository"].get("source"), "github")

        packages = data["packages"]
        self.assertIsInstance(packages, list)
        self.assertGreater(len(packages), 0)
        pkg = packages[0]
        self.assertEqual(pkg.get("registryType"), "pypi")
        self.assertEqual(pkg.get("identifier"), "computer-use-linux")
        self.assertEqual(pkg.get("transport", {}).get("type"), "stdio")

    def test_claude_plugin_json(self):
        data = _load_json(".claude-plugin/plugin.json")
        for key in ("name", "version", "description", "author", "license", "repository", "skills", "mcpServers"):
            self.assertIn(key, data)
            self.assertTrue(data[key], f".claude-plugin/plugin.json missing non-empty {key}")

        self.assertEqual(data["name"], "computer-use-linux")
        self.assertEqual(data["license"], "MIT")
        self.assertEqual(data["repository"], REPO_URL)
        self.assertEqual(data["author"].get("url"), OWNER_URL)

        skills = data["skills"]
        self.assertIsInstance(skills, list)
        self.assertIn("adapters/skill", skills)
        for skill_path in skills:
            self.assertTrue((ROOT / skill_path).exists(), f"missing skill path: {skill_path}")

        mcp_server = data["mcpServers"].get("computer-use-linux", {})
        args = mcp_server.get("args", [])
        self.assertTrue(args, "mcpServers.computer-use-linux.args must be non-empty")
        prefix = "${CLAUDE_PLUGIN_ROOT}/"
        resolved_args = [arg[len(prefix):] for arg in args if isinstance(arg, str) and arg.startswith(prefix)]
        self.assertIn("adapters/mcp/server.py", resolved_args)
        for rel in resolved_args:
            self.assertTrue((ROOT / rel).is_file(), f"missing MCP server path: {rel}")

    def test_claude_marketplace_json(self):
        data = _load_json(".claude-plugin/marketplace.json")
        for key in ("name", "owner", "plugins"):
            self.assertIn(key, data)
            self.assertTrue(data[key], f".claude-plugin/marketplace.json missing non-empty {key}")

        self.assertEqual(data["name"], "computer-use-linux")
        self.assertEqual(data["owner"].get("url"), OWNER_URL)

        plugins = data["plugins"]
        self.assertIsInstance(plugins, list)
        self.assertGreater(len(plugins), 0)
        entry = plugins[0]
        self.assertEqual(entry.get("name"), "computer-use-linux")
        self.assertEqual(entry.get("license"), "MIT")
        self.assertTrue(entry.get("description"))
        self.assertTrue(entry.get("version"))
        source = entry.get("source")
        self.assertTrue(source)
        self.assertTrue((ROOT / source).exists(), f"missing marketplace plugin source: {source}")


if __name__ == "__main__":
    unittest.main()
