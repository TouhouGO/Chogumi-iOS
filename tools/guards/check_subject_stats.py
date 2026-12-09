"""Guards enforcing SubjectStats iOS 26 architecture, hero baseline lock, 26-drawing completeness, and zero-button arrange."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from tools.guards.sources import (
    REPO_ROOT,
    extract_string_literals,
    format_violations,
    mask_swift,
    rel_path,
    strip_debug_blocks,
    swift_files,
)

STATS_FILE_PREFIXES = (
    "Chogumi/Features/SubjectDetail/SubjectStats",
    "Packages/ChogumiKit/Sources/ChogumiUI/SubjectStatsPresentation.swift",
)

FORBIDDEN_INSTRUCTIONAL_PROSE = (
    "点按查看",
    "点击柱子",
    "点击查看",
    "点击任意",
    "长按拖动",
)

ALL_26_DRAWING_CASES = (
    "case .ratingBars:",
    "case .ratingRows:",
    "case .ratingDots:",
    "case .controversySpectrum:",
    "case .controversyCamps:",
    "case .controversyRidge:",
    "case .controversyDial:",
    "case .statusRuler:",
    "case .statusDelta:",
    "case .collectionFlow:",
    "case .collectionBar:",
    "case .collectionRing:",
    "case .lifeline:",
    "case .episodeGrid:",
    "case .episodeBars:",
    "case .episodeLine:",
    "case .phaseSlope:",
    "case .phaseDistributions:",
    "case .collectLine:",
    "case .collectStrip:",
    "case .regdateLine:",
    "case .regdateDelta:",
    "case .tagCloud:",
    "case .tagRank:",
    "case .series:",
    "case .recommendations:",
)

HERO_STRUCT_START_RE = re.compile(r"\bstruct\s+SubjectStatsOpticalHeroView\s*:\s*View\s*\{")

# Every interactive statistical chart struct across Primary & Secondary MUST route through shared `TapChartView`.
REQUIRED_TAP_CHART_STRUCTS: dict[str, tuple[str, ...]] = {
    "Chogumi/Features/SubjectDetail/SubjectStatsChartsPrimary.swift": (
        "StatsRatingBarsView",
        "StatsRatingRowsView",
        "StatsRatingDotsView",
        "StatsControversySpectrumView",
        "StatsControversyCampsView",
        "StatsControversyRidgeView",
        "StatsControversyDialView",
        "StatsStatusRulerView",
        "StatsDivergingRowsView",
        "StatsCollectionFlowView",
        "StatsCollectionBarView",
        "StatsCollectionRingView",
    ),
    "Chogumi/Features/SubjectDetail/SubjectStatsChartsSecondary.swift": (
        "StatsLifelineView",
        "StatsEpisodeGridView",
        "StatsEpisodeBarsView",
        "StatsLineChartView",
        "StatsPhaseDistributionsView",
        "StatsCollectStripView",
    ),
}

FILE_CONTRACTS: dict[str, dict[str, list[tuple[str, str]]]] = {
    "Chogumi/Features/SubjectDetail/SubjectStatsScreen.swift": {
        "require": [
            ("ChogumiAmbientTopWashView", "SubjectStatsScreen must render ambient cover top wash via `ChogumiAmbientTopWashView`"),
            (".scrollEdgeEffectStyle(.soft, for: .top)", "SubjectStatsScreen must enable iOS 26 soft top scroll edge"),
            ("HStack(alignment: .lastTextBaseline", "SubjectStatsOpticalHeroView must lock macro score and right metadata to `.lastTextBaseline`"),
            ("BgmWeb.subjectStatsURL", "SubjectStatsScreen web portal link must use centralized `BgmWeb.subjectStatsURL`"),
            ("StatsInlineFailureView", "SubjectStatsScreen must isolate per-source 502 failures via `StatsInlineFailureView`"),
            ("SubjectStatsArrangeListView", "SubjectStatsScreen must switch into zero-button `SubjectStatsArrangeListView`"),
            ("Menu {", "SubjectStatsModuleHostView must use single native `Menu` for chart style switching"),
            ("SubjectStatsMetrics.styleMenuHitSize", "Chart style Menu button must preserve 44x44pt minimum hit area"),
        ],
        "forbid": [
            ("https://bgm.tv", "SubjectStatsScreen must never hardcode `bgm.tv` URLs; use `BgmWeb.subjectStatsURL`"),
            ("https://bangumi.tv", "SubjectStatsScreen must never hardcode `bangumi.tv` URLs; use `BgmWeb.subjectStatsURL`"),
        ],
    },
    "Chogumi/Features/SubjectDetail/SubjectStatsViewModel.swift": {
        "require": [
            ("layoutLoad: Load<[StatsModule]> = .pending", "SubjectStatsViewModel must keep persisted layout `.pending` until repository emits"),
            ("SubjectStatsModulePolicy.resolvingDefaultControversy", "SubjectStatsViewModel must inject default `.controversy` respecting persisted hidden state"),
            ("enqueueLayoutEdit", "SubjectStatsViewModel must serialize layout edits in FIFO order via `enqueueLayoutEdit`"),
            ("func retryRatingSplit(", "SubjectStatsViewModel must expose independent `retryRatingSplit()` for partial 502 recovery"),
            ("func retryEpisodes(", "SubjectStatsViewModel must expose independent `retryEpisodes()`"),
            ("func retryRecs(", "SubjectStatsViewModel must expose independent `retryRecs()`"),
            ("func retryRecentCollectTimes(", "SubjectStatsViewModel must expose independent `retryRecentCollectTimes()`"),
        ],
        "forbid": [
            ("layoutLoad = .ready(defaultStatsLayout()", "SubjectStatsViewModel must never eagerly seed defaultStatsLayout before persisted layout loads"),
        ],
    },
    "Chogumi/Features/SubjectDetail/SubjectStatsChartsPrimary.swift": {
        "require": [
            ("ChogumiCollectionStatusIcon", "Status charts must reuse decoupled `ChogumiCollectionStatusIcon` glyphs"),
            ("TapChartView<", "Interactive charts must use shared `TapChartView` with unobscured header readout"),
            ("ProportionalStripLayout.layout", "Segmented camp and collection bars must use `ProportionalStripLayout` to prevent right-edge overflow"),
            ("SubjectStatsMetrics.ratingMinePillWidth", "Rating mine badge geometry must be centralized in `SubjectStatsMetrics`"),
            ("SubjectStatsMetrics.dialArcLineWidth", "Controversy dial geometry must be centralized in `SubjectStatsMetrics`"),
            ("SubjectStatsMetrics.statusRulerMinePillWidth", "Status ruler geometry must be centralized in `SubjectStatsMetrics`"),
            ("placed.drawnRect(", "Status ruler must expose separated below-label marks in `TapChartView` so coinciding means remain individually selectable"),
            ("groupKey: \"score:", "Rating waffle chart must route cells through shared `TapChartView` with `groupKey`"),
            *[(case_token, f"StatsDrawingDispatcherView must handle `{case_token}`") for case_token in ALL_26_DRAWING_CASES],
        ],
        "forbid": [
            (".onTapGesture {", "Interactive canvas charts in SubjectStatsChartsPrimary must route through shared `TapChartView`"),
            ("Canvas {", "Statistical charts in SubjectStatsChartsPrimary must render through shared `TapChartView`, not raw `Canvas`"),
        ],
    },
    "Chogumi/Features/SubjectDetail/SubjectStatsChartsSecondary.swift": {
        "require": [
            ("SubjectStatsEpisodeGridLayout.balancedColumnCount", "Episode heatmap must balance rows via `SubjectStatsEpisodeGridLayout.balancedColumnCount`"),
            ("CountBarLayout.axisLabelIndices", "Line charts must thin X-axis labels via `CountBarLayout.axisLabelIndices`"),
            ("SubjectStatsSeriesSlope", "Series shelf must plot scores via `SubjectStatsSeriesSlope`"),
            ("SubjectStatsGridScale", "Line and bar charts must render clean horizontal grid ticks via `SubjectStatsGridScale`"),
            ("SubjectPosterBadgeCard", "Recommendations shelf must reuse `SubjectPosterBadgeCard` media library poster cards"),
            ("SubjectStatsMetrics.lifelineChamberGap", "Lifeline chamber geometry must be centralized in `SubjectStatsMetrics`"),
            ("SubjectStatsMetrics.lineChartStrokeWidth", "Line chart geometry must be centralized in `SubjectStatsMetrics`"),
        ],
        "forbid": [
            (".onTapGesture {", "Interactive charts in SubjectStatsChartsSecondary must route through shared `TapChartView`"),
        ],
    },
    "Chogumi/Features/SubjectDetail/SubjectStatsArrangeViews.swift": {
        "require": [
            (".onMove", "Stats arrange mode must use native `List` `.onMove` drag reordering"),
            (".deleteDisabled(true)", "Stats arrange mode must hide left red minus circles via `.deleteDisabled(true)`"),
            (".swipeActions(", "Stats arrange mode must use native `.swipeActions` swipe-to-remove"),
            (".scrollEdgeEffectStyle(.soft, for: .top)", "Stats arrange and sheet lists must enable iOS 26 soft top scroll edge"),
            (".interactiveDismissDisabled(", "Stats module editor must lock interactive dismiss while persisting edits"),
            ("StatsDrawingDispatcherView(", "Stats module editor must reuse `StatsDrawingDispatcherView` for live style previews"),
        ],
        "forbid": [
            ('"arrow.up"', "Stats arrange rows must not render per-row move-up buttons"),
            ('"arrow.down"', "Stats arrange rows must not render per-row move-down buttons"),
            ('"minus.circle"', "Stats arrange rows must not render per-row red minus buttons"),
            ('"arrow.up.circle"', "Stats arrange rows must not render per-row move-up buttons"),
            ('"arrow.down.circle"', "Stats arrange rows must not render per-row move-down buttons"),
        ],
    },
}


def _extract_brace_block(source: str, open_brace_index: int) -> str:
    depth = 0
    for idx in range(open_brace_index, len(source)):
        ch = source[idx]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return source[open_brace_index : idx + 1]
    return source[open_brace_index:]


def check_file_contract(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_text = strip_debug_blocks(text)
    prod_with_strings = mask_swift(prod_text, keep_strings=True)

    if any(rel.startswith(prefix) for prefix in STATS_FILE_PREFIXES):
        for line_no, literal in extract_string_literals(prod_text):
            for banned in FORBIDDEN_INSTRUCTIONAL_PROSE:
                if banned in literal:
                    violations.append(
                        f"{rel}:{line_no}: forbidden instructional prose `{banned}` in SubjectStats UI string (use pure data insight)"
                    )

    if rel == "Chogumi/Features/SubjectDetail/SubjectStatsScreen.swift":
        match = HERO_STRUCT_START_RE.search(prod_with_strings)
        if match:
            hero_block = _extract_brace_block(prod_with_strings, match.end() - 1)
            if ".glassEffect(" in hero_block:
                violations.append(
                    f"{rel}: `SubjectStatsOpticalHeroView` must remain frameless without `.glassEffect(` on static content"
                )

    required_charts = REQUIRED_TAP_CHART_STRUCTS.get(rel, ())
    for struct_name in required_charts:
        pattern = re.compile(rf"\bstruct\s+{re.escape(struct_name)}\s*:\s*View\s*\{{")
        match = pattern.search(prod_with_strings)
        if not match:
            violations.append(f"{rel}: missing required statistical chart struct `{struct_name}`")
            continue
        struct_block = _extract_brace_block(prod_with_strings, match.end() - 1)
        if "TapChartView<" not in struct_block:
            violations.append(
                f"{rel}: `{struct_name}` must route interactive drawing and hit-testing through shared `TapChartView`"
            )

    spec = FILE_CONTRACTS.get(rel)
    if spec:
        for required, reason in spec["require"]:
            if required not in prod_with_strings:
                violations.append(f"{rel}: missing required `{required}` ({reason})")
        for forbidden, reason in spec["forbid"]:
            if forbidden in prod_with_strings:
                violations.append(f"{rel}: forbidden `{forbidden}` ({reason})")

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []

    for rel in FILE_CONTRACTS:
        if not (repo_root / rel).exists():
            violations.append(f"{rel}: required SubjectStats contract file is missing")

    roots = [repo_root / "Chogumi", repo_root / "Packages" / "ChogumiKit" / "Sources"]
    for path in swift_files(*roots):
        rel = rel_path(path, repo_root)
        violations.extend(check_file_contract(rel, path.read_text(encoding="utf-8")))

    return violations


def main() -> int:
    return format_violations("subject_stats", run())


if __name__ == "__main__":
    sys.exit(main())
