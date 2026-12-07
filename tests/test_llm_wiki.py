import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SCRIPTS_DIR = REPO_ROOT / "agents" / "shared" / "skills" / "llm-wiki" / "scripts"

if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import excalidraw_gen  # noqa: E402
import wiki_tool  # noqa: E402


class LlmWikiTests(unittest.TestCase):
    def test_init_log_and_lint_clean_vault(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            rc = wiki_tool.cmd_init(
                tmpdir,
                name="Test Wiki",
                domain="Engineering",
                force=False,
                include_templates=True,
            )
            self.assertEqual(rc, 0)
            root = Path(tmpdir)
            self.assertTrue((root / "WIKI_SCHEMA.md").is_file())
            self.assertTrue((root / "wiki" / "index.md").is_file())
            self.assertTrue((root / "wiki" / "log.md").is_file())
            self.assertTrue((root / "wiki" / "overview.md").is_file())

            log_rc = wiki_tool.cmd_log(tmpdir, "ingest", "Initial Source", "Added notes")
            self.assertEqual(log_rc, 0)
            log_text = (root / "wiki" / "log.md").read_text(encoding="utf-8")
            self.assertIn("ingest | Initial Source", log_text)

            buf = io.StringIO()
            with contextlib.redirect_stdout(buf):
                lint_rc = wiki_tool.cmd_lint(tmpdir)
            self.assertEqual(lint_rc, 0, buf.getvalue())

    def test_lint_detects_missing_frontmatter_and_broken_links(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            wiki_tool.cmd_init(tmpdir, name="Test", domain="Test", force=False, include_templates=False)
            broken_page = Path(tmpdir) / "wiki" / "concepts" / "broken.md"
            broken_page.write_text("# Broken\nSee [[non-existent-page]]\n", encoding="utf-8")

            buf = io.StringIO()
            with contextlib.redirect_stdout(buf):
                lint_rc = wiki_tool.cmd_lint(tmpdir)
            out = buf.getvalue()
            self.assertEqual(lint_rc, 1)
            self.assertIn("Missing YAML frontmatter", out)
            self.assertIn("Broken wikilink [[non-existent-page]]", out)
            self.assertIn("Not listed in wiki/index.md", out)
            self.assertIn("Orphan page", out)

    def test_excalidraw_generate_and_validate(self):
        spec = {
            "id": "arch-diagram",
            "title": "Architecture",
            "direction": "LR",
            "tags": ["architecture"],
            "sources": ["wiki/overview.md"],
            "groups": [{"id": "core", "label": "Core"}],
            "nodes": [
                {"id": "n1", "label": "Input", "kind": "source", "group": "core", "link": "overview"},
                {"id": "n2", "label": "Output", "kind": "concept", "group": "core"},
            ],
            "edges": [{"from": "n1", "to": "n2", "label": "feeds"}],
        }
        scene, text_elements, element_links = excalidraw_gen.build_scene(spec)
        self.assertEqual(scene["type"], "excalidraw")
        self.assertEqual(scene["version"], 2)
        self.assertTrue(any(tid == "n1-text" for tid, _ in text_elements))
        self.assertEqual(element_links, [("n1", "[[overview]]")])

        md_text = excalidraw_gen.render_obsidian_md(spec, scene, text_elements, element_links)
        with tempfile.TemporaryDirectory() as tmpdir:
            exc_path = Path(tmpdir) / "arch.excalidraw.md"
            exc_path.write_text(md_text, encoding="utf-8")
            ok, errs = excalidraw_gen.validate_file(str(exc_path))
            self.assertTrue(ok, f"Unexpected errors: {errs}")

            bad_scene = dict(scene)
            bad_scene["elements"] = [el for el in scene["elements"] if el["id"] != "n2"]
            bad_path = Path(tmpdir) / "bad.excalidraw"
            bad_path.write_text(json.dumps(bad_scene), encoding="utf-8")
            bad_ok, bad_errs = excalidraw_gen.validate_file(str(bad_path))
            self.assertFalse(bad_ok)
            self.assertTrue(bad_errs)


if __name__ == "__main__":
    unittest.main()
