"""Unit tests for tools/guards/check_subject_stats.py."""

from __future__ import annotations

import unittest

from tools.guards.check_subject_stats import ALL_26_DRAWING_CASES, check_file_contract


class CheckSubjectStatsTests(unittest.TestCase):
    def test_catches_instructional_prose_in_stats_ui_strings(self) -> None:
        bad = 'let subtitle = "点按查看各分数分布"\n'
        hits = check_file_contract("Chogumi/Features/SubjectDetail/SubjectStatsChartsPrimary.swift", bad)
        self.assertTrue(any("点按查看" in h for h in hits))

        ok_comment = '// 点按查看仅用于注释\nlet subtitle = "众数 9 分  占 29%"\n'
        comment_hits = check_file_contract("Packages/ChogumiKit/Sources/ChogumiUI/SubjectStatsPresentation.swift", ok_comment)
        self.assertEqual(comment_hits, [])

    def test_catches_missing_baseline_alignment_and_glass_on_hero(self) -> None:
        bad_screen = """
struct SubjectStatsOpticalHeroView: View {
    var body: some View {
        HStack(alignment: .center) {
            Text(verbatim: "8.75")
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
    }
}
let url = "https://bgm.tv/subject/1/stats"
"""
        hits = check_file_contract("Chogumi/Features/SubjectDetail/SubjectStatsScreen.swift", bad_screen)
        self.assertTrue(any("lastTextBaseline" in h for h in hits))
        self.assertTrue(any(".glassEffect(" in h for h in hits))
        self.assertTrue(any("https://bgm.tv" in h for h in hits))
        self.assertTrue(any("BgmWeb.subjectStatsURL" in h for h in hits))
        self.assertTrue(any("Menu {" in h for h in hits))

    def test_catches_eager_default_layout_and_missing_partial_retries(self) -> None:
        bad_vm = "var layoutLoad = .ready(defaultStatsLayout(), fromCache: true)\n"
        hits = check_file_contract("Chogumi/Features/SubjectDetail/SubjectStatsViewModel.swift", bad_vm)
        self.assertTrue(any("layoutLoad: Load<[StatsModule]> = .pending" in h for h in hits))
        self.assertTrue(any("defaultStatsLayout()" in h for h in hits))
        self.assertTrue(any("retryRatingSplit(" in h for h in hits))

    def test_catches_missing_drawing_case_in_dispatcher(self) -> None:
        partial_cases = "\n".join(ALL_26_DRAWING_CASES[:-1])
        hits = check_file_contract(
            "Chogumi/Features/SubjectDetail/SubjectStatsChartsPrimary.swift",
            f"struct StatsDrawingDispatcherView {{ {partial_cases} }}\n",
        )
        self.assertTrue(any("case .recommendations:" in h for h in hits))
        self.assertTrue(any("ChogumiCollectionStatusIcon" in h for h in hits))
        self.assertTrue(any("SubjectStatsMetrics.ratingMinePillWidth" in h for h in hits))
        self.assertTrue(any("SubjectStatsMetrics.dialArcLineWidth" in h for h in hits))
        self.assertTrue(any("placed.drawnRect(" in h for h in hits))
        self.assertTrue(any('groupKey: "score:' in h for h in hits))

    def test_catches_per_row_arrange_buttons_and_missing_native_modifiers(self) -> None:
        bad_arrange = 'Button {} label: { Image(systemName: "arrow.up"); Image(systemName: "minus.circle") }\n'
        hits = check_file_contract("Chogumi/Features/SubjectDetail/SubjectStatsArrangeViews.swift", bad_arrange)
        self.assertTrue(any("arrow.up" in h for h in hits))
        self.assertTrue(any("minus.circle" in h for h in hits))
        self.assertTrue(any(".onMove" in h for h in hits))
        self.assertTrue(any(".deleteDisabled(true)" in h for h in hits))
        self.assertTrue(any(".scrollEdgeEffectStyle(.soft, for: .top)" in h for h in hits))
        self.assertTrue(any(".interactiveDismissDisabled(" in h for h in hits))
        self.assertTrue(any("StatsDrawingDispatcherView(" in h for h in hits))

    def test_catches_interactive_chart_bypassing_tap_chart(self) -> None:
        bad_strip = """
struct StatsControversyCampsView: View {
    var body: some View {
        Button("camp") {}
    }
}
struct StatsCollectionRingView: View {
    var body: some View {
        Canvas { _, _ in }
    }
}
"""
        hits = check_file_contract("Chogumi/Features/SubjectDetail/SubjectStatsChartsPrimary.swift", bad_strip)
        self.assertTrue(any("`StatsControversyCampsView` must route" in h for h in hits))
        self.assertTrue(any("`StatsCollectionRingView` must route" in h for h in hits))
        self.assertTrue(any("Canvas {" in h for h in hits))
