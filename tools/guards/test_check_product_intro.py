"""Unit tests for tools/guards/check_product_intro.py (PI1-PI5)."""

from __future__ import annotations

import ast
import unittest

from tools.guards import check_product_intro
from tools.guards.sources import REPO_ROOT


class CheckProductIntroTests(unittest.TestCase):
    def test_python39_syntax_compatibility(self) -> None:
        for rel in (
            "tools/guards/check_product_intro.py",
            "tools/guards/test_check_product_intro.py",
        ):
            source = (REPO_ROOT / rel).read_text(encoding="utf-8")
            ast.parse(source, filename=rel, feature_version=(3, 9))

    def test_real_repository_passes_product_intro_guard(self) -> None:
        violations = check_product_intro.run(REPO_ROOT)
        self.assertEqual(violations, [], f"Expected zero product_intro violations, got: {violations}")

    def test_rejects_raw_animation_literals_colors_cached_image_and_hardcoded_copy(self) -> None:
        bad = '''
        import SwiftUI
        struct BadIntroView: View {
            var body: some View {
                let hex = "#F7F6F3"
                let c = Color(red: 0.1, green: 0.2, blue: 0.3)
                CachedAsyncImage(url: nil) { $0 } placeholder: { c }
                    .overlay(Text("硬编码中文"))
                    .animation(.easeInOut(duration: 0.4), value: hex)
                    .animation(.timingCurve(0.32, 0.72, 0, 1, duration: 0.5), value: hex)
                    .animation(.spring(response: 0.3), value: hex)
            }
        }
        '''
        hits = check_product_intro.check_intro_file_content(
            "Chogumi/Features/Auth/ProductIntro/BadIntroView.swift",
            bad,
        )
        self.assertTrue(any("[PI1]" in h and "easeInOut" in h for h in hits), hits)
        self.assertTrue(any("[PI1]" in h and "timingCurve" in h for h in hits), hits)
        self.assertTrue(any("[PI1]" in h and "spring" in h for h in hits), hits)
        self.assertTrue(any("[PI2]" in h for h in hits), hits)
        self.assertTrue(any("[PI3]" in h and "RGB" in h for h in hits), hits)
        self.assertTrue(any("[PI3]" in h and "hex" in h for h in hits), hits)
        self.assertTrue(any("[PI4]" in h for h in hits), hits)


if __name__ == "__main__":
    unittest.main()
