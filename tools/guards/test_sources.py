"""Unit tests for tools/guards/sources.py."""

from __future__ import annotations

import unittest

from tools.guards.sources import (
    extract_string_literals,
    iter_code_lines,
    mask_swift,
    strip_debug_blocks,
)


class SourcesTests(unittest.TestCase):
    def test_mask_swift_handles_nested_block_comments_and_strings(self) -> None:
        src = (
            'let a = "hello /* not comment */"\n'
            '/* outer /* nested */ still comment */\n'
            'let b = 1 // trailing comment "str"\n'
        )
        masked = mask_swift(src)
        lines = masked.splitlines()
        self.assertEqual(len(lines), 3)
        self.assertNotIn("hello", lines[0])
        self.assertEqual(lines[1].strip(), "")
        self.assertEqual(lines[2].strip(), "let b = 1")

    def test_extract_string_literals_ignores_comments(self) -> None:
        src = (
            '// "commented"\n'
            'let x = "visible"\n'
            'let y = #"raw "quoted""#\n'
        )
        extracted = list(extract_string_literals(src))
        self.assertEqual(extracted, [(2, "visible"), (3, 'raw "quoted"')])

    def test_strip_debug_blocks_preserves_line_numbers(self) -> None:
        src = (
            'let prod = "A"\n'
            "#if DEBUG\n"
            'let fixture = "ぼっち・ざ・ろっく！"\n'
            "#else\n"
            'let releaseOnly = "B"\n'
            "#endif\n"
            'let after = "C"\n'
        )
        stripped = strip_debug_blocks(src)
        lines = stripped.splitlines()
        self.assertEqual(len(lines), 7)
        self.assertIn("prod", lines[0])
        self.assertEqual(lines[2], "")
        self.assertIn("releaseOnly", lines[4])
        self.assertIn("after", lines[6])

    def test_strip_debug_blocks_preserves_non_debug_else_branches(self) -> None:
        src = (
            "#if os(iOS)\n"
            'let iosText = "iOS"\n'
            "#else\n"
            'let macText = "macOS · forbidden"\n'
            "#endif\n"
            "#if !DEBUG\n"
            'let releaseOnly = "R"\n'
            "#else\n"
            'let debugViaElse = "D"\n'
            "#endif\n"
            "#if canImport(UIKit)\n"
            'let uikit = "U"\n'
            "#elseif DEBUG\n"
            'let debugElif = "DE"\n'
            "#else\n"
            'let fallbackProd = "FP"\n'
            "#endif\n"
        )
        stripped = strip_debug_blocks(src)
        lines = stripped.splitlines()
        self.assertEqual(len(lines), 17)
        self.assertIn("iosText", lines[1])
        self.assertIn("macText", lines[3])
        self.assertIn("releaseOnly", lines[6])
        self.assertEqual(lines[8], "")
        self.assertIn("uikit", lines[11])
        self.assertEqual(lines[13], "")
        self.assertIn("fallbackProd", lines[15])

    def test_iter_code_lines_preserves_line_numbers(self) -> None:
        src = "line1\n/*\nblock\n*/\nline5\n"
        result = dict(iter_code_lines(src))
        self.assertEqual(result[1].strip(), "line1")
        self.assertEqual(result[3].strip(), "")
        self.assertEqual(result[5].strip(), "line5")


if __name__ == "__main__":
    unittest.main()
