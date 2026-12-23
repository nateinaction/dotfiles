"""Unit tests for dot_agents/skills/atlassian/scripts/executable_md2adf.py."""

from __future__ import annotations

import importlib.util
import json
import subprocess
import sys
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
MD2ADF_PATH = REPO_ROOT / "dot_agents/skills/atlassian/scripts/executable_md2adf.py"


def load_md2adf():
    spec = importlib.util.spec_from_file_location("md2adf", MD2ADF_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


md2adf = load_md2adf()


class TestInlineFormatting(unittest.TestCase):
    def test_bold_italic_code_and_links(self) -> None:
        doc = md2adf.convert(
            "**bold** _italic_ `code` [docs](https://example.com) https://example.org/path.",
            None,
            [],
        )
        content = doc["content"][0]["content"]
        self.assertEqual(
            content[0], {"type": "text", "text": "bold", "marks": [{"type": "strong"}]}
        )
        self.assertEqual(
            content[2], {"type": "text", "text": "italic", "marks": [{"type": "em"}]}
        )
        self.assertEqual(
            content[4], {"type": "text", "text": "code", "marks": [{"type": "code"}]}
        )
        self.assertEqual(
            content[6],
            {
                "type": "text",
                "text": "docs",
                "marks": [{"type": "link", "attrs": {"href": "https://example.com"}}],
            },
        )
        self.assertEqual(
            content[8],
            {
                "type": "text",
                "text": "https://example.org/path",
                "marks": [
                    {"type": "link", "attrs": {"href": "https://example.org/path"}}
                ],
            },
        )
        self.assertEqual(content[9], {"type": "text", "text": "."})

    def test_code_mark_never_combined_with_bold(self) -> None:
        doc = md2adf.convert("**see `foo` here**", None, [])
        content = doc["content"][0]["content"]
        code_nodes = [
            n for n in content if any(m["type"] == "code" for m in n.get("marks", []))
        ]
        self.assertEqual(len(code_nodes), 1)
        self.assertEqual(code_nodes[0]["marks"], [{"type": "code"}])

    def test_smart_links_for_project_keys(self) -> None:
        doc = md2adf.convert(
            "Fixed EX-123 and OTHER-9",
            "https://example.atlassian.net/",
            ["EX"],
        )
        content = doc["content"][0]["content"]
        self.assertEqual(
            content[1],
            {
                "type": "inlineCard",
                "attrs": {"url": "https://example.atlassian.net/browse/EX-123"},
            },
        )
        self.assertEqual(content[2], {"type": "text", "text": " and OTHER-9"})

    def test_project_keys_ignored_without_site(self) -> None:
        doc = md2adf.convert("EX-123", None, ["EX"])
        self.assertEqual(
            doc["content"][0]["content"], [{"type": "text", "text": "EX-123"}]
        )


class TestBlocks(unittest.TestCase):
    def test_headings_rules_and_hard_breaks(self) -> None:
        src = "## Heading\n\nline one\nline two\n\n---\n"
        doc = md2adf.convert(src, None, [])
        self.assertEqual(
            doc["content"][0],
            {
                "type": "heading",
                "attrs": {"level": 2},
                "content": [{"type": "text", "text": "Heading"}],
            },
        )
        self.assertEqual(
            doc["content"][1]["content"],
            [
                {"type": "text", "text": "line one"},
                {"type": "hardBreak"},
                {"type": "text", "text": "line two"},
            ],
        )
        self.assertEqual(doc["content"][2], {"type": "rule"})

    def test_table_handles_escaped_pipes_and_backticks(self) -> None:
        src = "| Key | Expr |\n| --- | --- |\n| `a|b` | x \\| y |\n| short |\n"
        doc = md2adf.convert(src, None, [])
        table = doc["content"][0]
        self.assertEqual(table["type"], "table")
        self.assertEqual(len(table["content"]), 3)
        row1 = table["content"][1]["content"]
        self.assertEqual(
            row1[0]["content"][0]["content"],
            [{"type": "text", "text": "a|b", "marks": [{"type": "code"}]}],
        )
        self.assertEqual(
            row1[1]["content"][0]["content"],
            [{"type": "text", "text": "x | y"}],
        )
        row2 = table["content"][2]["content"]
        self.assertEqual(len(row2), 2)

    def test_nested_lists_and_indented_code_fence(self) -> None:
        src = "1. First\n   ```sh\n   echo hi\n   ```\n   - Nested bullet\n2. Second\n"
        doc = md2adf.convert(src, None, [])
        ol = doc["content"][0]
        self.assertEqual(ol["type"], "orderedList")
        self.assertEqual(ol["attrs"], {"order": 1})
        first_content = ol["content"][0]["content"]
        self.assertEqual(first_content[1]["type"], "codeBlock")
        self.assertEqual(first_content[1]["attrs"], {"language": "sh"})
        self.assertEqual(
            first_content[1]["content"], [{"type": "text", "text": "echo hi"}]
        )
        self.assertEqual(first_content[2]["type"], "bulletList")

    def test_callout_panels_and_blockquotes(self) -> None:
        src = "> [!WARNING]\n> Watch out.\n\n> Plain quote.\n"
        doc = md2adf.convert(src, None, [])
        self.assertEqual(doc["content"][0]["type"], "panel")
        self.assertEqual(doc["content"][0]["attrs"], {"panelType": "warning"})
        self.assertEqual(doc["content"][1]["type"], "blockquote")

    def test_error_conditions(self) -> None:
        with self.assertRaisesRegex(ValueError, "unclosed code fence"):
            md2adf.convert("```python\nx = 1\n", None, [])

        with self.assertRaisesRegex(ValueError, "unknown callout"):
            md2adf.convert("> [!NOPE]\n> body\n", None, [])

        with self.assertRaisesRegex(ValueError, "panel cannot contain: table"):
            md2adf.convert(
                "> [!INFO]\n> | a | b |\n> | - | - |\n> | 1 | 2 |\n", None, []
            )

        deep = "\n".join(
            f"{'  ' * i}- level {i}" for i in range(md2adf.MAX_LIST_DEPTH + 1)
        )
        with self.assertRaisesRegex(ValueError, "deeper than"):
            md2adf.convert(deep, None, [])


class TestCli(unittest.TestCase):
    def test_cli_outputs_valid_adf_json(self) -> None:
        res = subprocess.run(
            [
                sys.executable,
                str(MD2ADF_PATH),
                "--site",
                "https://example.atlassian.net",
                "--project",
                "EX",
            ],
            input="See EX-42\n",
            text=True,
            capture_output=True,
            timeout=15,
            check=False,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        doc = json.loads(res.stdout)
        self.assertEqual(doc["type"], "doc")
        self.assertEqual(doc["version"], 1)

    def test_cli_returns_nonzero_on_parse_error(self) -> None:
        res = subprocess.run(
            [sys.executable, str(MD2ADF_PATH)],
            input="```\nunclosed\n",
            text=True,
            capture_output=True,
            timeout=15,
            check=False,
        )
        self.assertEqual(res.returncode, 1)
        self.assertIn("md2adf:", res.stderr)


if __name__ == "__main__":
    unittest.main()
