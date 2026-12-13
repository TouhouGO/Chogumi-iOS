"""Guards enforcing finalized Progress & Search decoupling, chrome hygiene, and unified wheel framework."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from tools.guards.sources import (
    REPO_ROOT,
    format_violations,
    mask_swift,
    rel_path,
    strip_debug_blocks,
    swift_files,
)

# Files that must remain deleted after Progress/Global Search decoupling & toolbar unification.
FORBIDDEN_FILES = [
    "Chogumi/Features/Search/CollectionSearchStageView.swift",
    "Chogumi/Features/Search/SearchTopControlBar.swift",
]

# Symbols that must never reappear anywhere in production Swift sources.
GLOBAL_FORBIDDEN_SYMBOLS: list[tuple[re.Pattern[str], str]] = [
    (re.compile(r"\bSearchScopeMode\b"), "Progress search is inline; global Search must not carry a `SearchScopeMode` switcher"),
    (re.compile(r"\bcontextualSearchMode\b"), "use `AppRouter.openContextualSearch()` routing Progress to inline search"),
    (re.compile(r"\bSearchActiveFilterSummary\b"), "filtered Search results must not render a duplicate active-filter summary banner"),
    (re.compile(r"\bactiveFilterSummary\b"), "filtered Search results must not compute or display an active-filter summary banner"),
    (re.compile(r"\bEditorialCardEyebrowRow\b"), "Progress list cards must not render an eyebrow metadata row (type/year/aired-unwatched)"),
    (re.compile(r"\beyebrowMetaParts\b"), "Progress list cards must not project eyebrow metadata"),
    (re.compile(r"\bProgressStatusDotTone\b"), "Progress list cards must not render eyebrow status dots"),
    (re.compile(r"\bProgressHorizontalWheelPanGesture\b"), "horizontal wheel pan gesture lives uniquely in `ChogumiUI/WheelPagerStage.swift`"),
    (re.compile(r"\bquickPresets\b"), "SearchFilterSheetView airtime section must not render quick year/decade preset chips above the range slider"),
]

# Contract checks on specific files.
FILE_CONTRACTS: dict[str, dict[str, list[tuple[str, str]]]] = {
    "Chogumi/Features/Progress/ProgressScreen.swift": {
        "require": [
            ("ChogumiWheelPagerStage", "ProgressScreen must use shared `ChogumiWheelPagerStage`"),
            ("WheelCapsulePicker", "ProgressScreen must mount `WheelCapsulePicker` in toolbar `.principal`"),
            ("ChogumiSearchThumbDock", "ProgressScreen must present inline search via shared `ChogumiSearchThumbDock`"),
            ("isProgressSearchActive", "ProgressScreen must bind inline search visibility to `router.isProgressSearchActive`"),
            (".safeAreaInset(edge: .bottom, spacing: 0)", "ProgressScreen must mount inline search dock via `.safeAreaInset(edge: .bottom, spacing: 0)` instead of full-width `.safeAreaBar`"),
            ("retractsBeforeDismiss: true", "ProgressScreen inline search dock must retract its capsule before dismissing"),
            (".scrollEdgeEffectHidden(", "ProgressScreen scroll stages must hide bottom `UIScrollEdgeEffect` blur curtain while inline search is active"),
            ("ChogumiMotion.tapPlace", "ProgressScreen active slot must animate filter/sort/search/removal item reflows via `ChogumiMotion.tapPlace`"),
            ('"列表显示短评"', "ProgressScreen options menu must expose the shared `列表显示短评` toggle"),
            ("container.selectShowListComments(", "ProgressScreen options menu must update shared `showListComments` synchronously"),
            (".withListCommentsVisible(", "ProgressScreen list cards must gate Option B comment excerpt on shared `showListComments`"),
        ],
        "forbid": [
            ("UIPanGestureRecognizer", "ProgressScreen must not define a second pan-gesture pager outside `WheelPagerStage.swift`"),
            (".safeAreaBar(edge: .bottom)", "ProgressScreen must not mount full-width `.safeAreaBar(edge: .bottom)` blur curtain for inline search"),
        ],
    },
    "Chogumi/Features/Progress/ProgressSkeletonViews.swift": {
        "require": [
            (".scrollEdgeEffectHidden(", "ProgressSkeletonScrollView must hide bottom `UIScrollEdgeEffect` blur curtain when inline search is active"),
        ],
        "forbid": [],
    },
    "Chogumi/Features/Progress/ProgressViewModel.swift": {
        "require": [
            ("var searchQuery: String", "ProgressViewModel must support in-place `searchQuery` filtering"),
            ("anchoredIdsByStatus", "ProgressViewModel must preserve `stableOrder` anchoring until explicit refresh/filter change"),
            ("ProgressInitialScopeTracker", "ProgressViewModel must sync `progressDefaultType` on first open after eager tab creation while preserving open-tab state thereafter"),
            ("(container.preferences ?? AppPreferencesSnapshot()).progressDefaultType?.concreteOrNil", "ProgressViewModel must fall back to `AppPreferencesSnapshot()` when preferences are still `.pending`"),
        ],
        "forbid": [
            ("statusIsLoading", "ProgressViewModel must never bypass `stableOrder` anchoring while syncing in background"),
            ("container.preferences?.progressDefaultType", "ProgressViewModel must not read optional `container.preferences?.progressDefaultType` without `AppPreferencesSnapshot()` fallback"),
        ],
    },
    "Chogumi/Features/Progress/EditorialProgressCardView.swift": {
        "require": [
            ("presentation.title", "EditorialProgressCardView must render card title directly"),
            ("presentation.ratingBadgeText", "EditorialProgressCardView preserves personal rating on title line"),
            ("presentation.commentExcerpt", "EditorialProgressCardView must render Option B quiet 1-line comment excerpt when present"),
            (".chogumiCardZoomSource(", "EditorialProgressCardView must attach discrete card-zoom source before subjectCollectionContextMenu"),
            ("commentPreview:", "EditorialProgressCardView must wire commentPreview into subjectCollectionContextMenu"),
        ],
        "forbid": [
            ("已播未看", "Progress list cards must not display aired-unwatched text"),
        ],
    },
    "Chogumi/Features/Progress/ProgressPosterGridView.swift": {
        "require": [
            (".chogumiCardZoomTouchScope(", "ProgressPosterGridCellView must attach discrete card-zoom touch scope before subjectCollectionContextMenu"),
            (".chogumiCardZoomPosterAnchor(", "ProgressPosterGridCellView must anchor matchedTransitionSource on its opaque SubjectPoster"),
            ("commentPreview:", "ProgressPosterGridCellView must wire commentPreview into subjectCollectionContextMenu"),
        ],
        "forbid": [
            ('"text.quote"', "ProgressPosterGridView must stay 100% pure with zero quote badges"),
            ('"quote.bubble"', "ProgressPosterGridView must stay 100% pure with zero quote badges"),
        ],
    },
    "Packages/ChogumiKit/Sources/ChogumiUI/ProgressPresentation.swift": {
        "require": [
            ("searchQuery: String", "ProgressPresentation must accept inline `searchQuery`"),
            ("CollectionSearchMatcher.matches", "ProgressPresentation must reuse `CollectionSearchMatcher.matches`"),
            ("public let commentExcerpt: String?", "ProgressCardPresentation must carry Option B commentExcerpt"),
            ("public static func listCommentExcerpt(", "ProgressPresentation must normalize and gate list comment excerpts via `listCommentExcerpt`"),
            ("public func withListCommentsVisible(", "ProgressCardPresentation must support gating commentExcerpt via `withListCommentsVisible`"),
        ],
        "forbid": [
            ("已播未看", "ProgressPresentation must not build eyebrow aired-unwatched strings for list cards"),
        ],
    },
    "Chogumi/Navigation/AppRouter.swift": {
        "require": [
            ("isProgressSearchActive", "AppRouter must track inline Progress search separately from Global Search"),
            ("openProgressSearch", "AppRouter must expose `openProgressSearch()` for Progress tab"),
        ],
        "forbid": [],
    },
    "Chogumi/Shell/SearchOverlayShellView.swift": {
        "require": [
            ("struct ChogumiSearchThumbDock", "SearchOverlayShellView must export shared `ChogumiSearchThumbDock`"),
            ("magnifyingglass", "ChogumiSearchThumbDock must use a semantic magnifyingglass icon without scope switcher"),
            ("GlassEffectContainer(spacing: SearchOverlayMetrics.dockGlassMergeSpacing)", "ChogumiSearchThumbDock must bind GlassEffectContainer merge spacing to SearchOverlayMetrics.dockGlassMergeSpacing"),
            ("retractsBeforeDismiss", "ChogumiSearchThumbDock must support retractsBeforeDismiss close choreography"),
        ],
        "forbid": [
            ("全站", "bottom search dock must not contain a `全站` scope selector menu"),
            ("scopeMode", "SearchOverlayShellView must only serve Global Search without `scopeMode`"),
        ],
    },
    "Chogumi/Features/Search/SearchScreen.swift": {
        "require": [
            ("NavigationStack", "SearchScreen must share ProgressScreen's native `NavigationStack` + `.toolbar` structure"),
            ("WheelCapsulePicker", "SearchScreen must mount `WheelCapsulePicker` in toolbar `.principal`"),
            (".sharedBackgroundVisibility(.hidden)", "SearchScreen principal `WheelCapsulePicker` and badged filter orb must hide shared toolbar glass"),
            (".labelStyle(.iconOnly)", "SearchScreen top-left scope menu must be a circular semantic icon button matching ProgressScreen"),
            ("ChogumiWheelSwipeController", "SearchScreen must drive sort wheel via shared `ChogumiWheelSwipeController`"),
            ("ChogumiBadgedOrbButton", "SearchScreen top-right filter button must use single unconditional `ChogumiBadgedOrbButton` so count badge is never clipped"),
        ],
        "forbid": [
            ("Divider(", "SearchScreen must not draw a horizontal top divider line under the toolbar"),
            ("SearchTopControlBar", "SearchScreen must use native `.toolbar`, not custom `SearchTopControlBar`"),
            ("CollectionSearchStageView", "SearchScreen must not host Progress collection search"),
            ("SearchIdleFilterToolbarButton", "SearchScreen must not split idle/active filter buttons into conditional Button branches"),
            ("SearchActiveFilterToolbarButton", "SearchScreen must not split idle/active filter buttons into conditional Button branches"),
            ("SearchPinShelfToolbarButton", "SearchScreen must keep at most 1 trailing toolbar item so `.principal` WheelCapsulePicker stays centered at screenWidth / 2"),
            (".chogumiSheetZoomSource(", "SearchScreen badged filter button must anchor zoom on its 44pt orb via `ChogumiBadgedOrbButton`, never `ToolbarItem.chogumiSheetZoomSource` which clips protruding badges"),
        ],
    },
    "Chogumi/Features/Search/SearchGlobalIdleStageView.swift": {
        "require": [
            ('"trash"', "recent search clear action must use semantic `trash` icon rather than text"),
        ],
        "forbid": [
            ("全部筛选条件", "idle search screen must not duplicate the top-right filter button with `全部筛选条件`"),
            ('Text(verbatim: "清空")', "prefer semantic icon button over `清空` text button"),
        ],
    },
    "Chogumi/Features/Search/SearchGlobalResultsStageView.swift": {
        "require": [
            ("ChogumiWheelPagerStage", "Global Search subject results must share `ChogumiWheelPagerStage` for 1:1 horizontal sort swiping"),
            ("chogumiWheelPagerScrollPosition", "each Search sort page must persist its independent scroll position via `ChogumiWheelPagerScrollStore`"),
        ],
        "forbid": [
            ("ActiveFilterSummaryBar", "filtered Search results must not render an active-filter summary banner"),
            ("项筛选", "filtered Search results must not duplicate active filter count in a banner"),
            ("resolvedMetaParts", "Search subject poster cells must not display year or rank beneath the title"),
            ("UIPanGestureRecognizer", "Search results must reuse `ChogumiWheelPagerStage` instead of building a second pan recognizer"),
        ],
    },
    "Chogumi/Features/Search/SearchFilterSheetView.swift": {
        "require": [
            ('var sheetTitle: String = "筛选"', 'SearchFilterSheetView default sheetTitle must be `"筛选"`'),
            ("SearchFilterBentoPresentation", "SearchFilterSheetView must use `SearchFilterBentoPresentation` for Concentric Bento Summary Matrix state and summaries"),
            ("SearchFilterBentoPresentation.orderedDrawers(for:", "SearchFilterSheetView must drive Bento accordion drawer order from `SearchFilterBentoPresentation.orderedDrawers(for:)` so `题材` sits first right below the tag search well"),
            ("SearchYearRangeSliderView", "SearchFilterSheetView airtime section must keep dual-thumb `SearchYearRangeSliderView`"),
            ("airtime.airtimeReadout()", "SearchFilterSheetView airtime header must retain readout"),
            ("airtime.airtimeHint", "SearchFilterSheetView airtime section must retain helper caption"),
            ("canToggleExplorePin", "SearchFilterSheetView must surface Explore module pinning consolidated out of SearchScreen toolbar"),
            ("onToggleExplorePin", "SearchFilterSheetView must wire Explore module pin/unpin action"),
        ],
        "forbid": [
            ("一屏结构化筛选", "SearchFilterSheetView must use pure `筛选` title rather than `一屏结构化筛选`"),
            ("quickPresets", "SearchFilterSheetView airtime section must not render quick year/decade preset chips"),
            ("年代", "SearchFilterSheetView must not render quick decade preset chips above the slider"),
        ],
    },
    "Packages/ChogumiKit/Sources/ChogumiUI/SearchPresentation.swift": {
        "require": [
            (
                "public static func orderedDrawers(for subjectType: SubjectType?) -> [SearchFilterBentoDrawerID]",
                "SearchFilterBentoPresentation must expose `orderedDrawers(for:)` placing `.themeWords` first",
            ),
        ],
        "forbid": [],
    },
    "Packages/ChogumiKit/Sources/ChogumiUI/CoverBadge.swift": {
        "require": [
            ("public struct ChogumiBadgedOrbButton", "shared badged circular orb button must live in CoverBadge.swift"),
        ],
        "forbid": [],
    },
    "Packages/ChogumiKit/Sources/ChogumiUI/WheelCapsulePicker.swift": {
        "require": [
            ("preferredDirection", "WheelCapsulePicker must preserve swipe direction on 2-item cyclic wheels"),
        ],
        "forbid": [
            ("items.count > 2", "2-item cyclic wheels (e.g. Search rank/collects) must wrap around on both sides (`items.count > 1`)"),
            ("if count == 2", "WheelDrumTrack must not blank out the leading slot for 2-item cyclic wheels"),
        ],
    },
}

SUBJECT_CELL_BLOCK_RE = re.compile(
    r"struct\s+SearchSubjectGridCell\b[\s\S]*?(?=\n// MARK:|\nprivate struct\s+|\nstruct\s+|\Z)"
)
PROGRESS_SCOPE_MENU_RE = re.compile(
    r"struct\s+ProgressSubjectTypeMenu\b[\s\S]*?(?=\n// MARK:|\nprivate struct\s+|\nstruct\s+|\Z)"
)
SEARCH_SCOPE_MENU_RE = re.compile(
    r"struct\s+SearchScopeToolbarMenu\b[\s\S]*?(?=\n// MARK:|\nprivate struct\s+|\nstruct\s+|\Z)"
)
TOP_BAR_TRAILING_ITEM_RE = re.compile(
    r"\bToolbarItem(?:Group)?\s*\(\s*placement\s*:\s*\.topBarTrailing\s*\)"
)
SHARED_BG_CALL_RE = re.compile(
    r"\.sharedBackgroundVisibility\s*\(([^)]*)\)"
)
BADGED_ORB_STRUCT_RE = re.compile(
    r"public\s+struct\s+ChogumiBadgedOrbButton\b[\s\S]*?(?=\n// MARK:|\npublic struct\s+|\nprivate struct\s+|\nstruct\s+|\Z)"
)
COUNT_BADGE_STRUCT_RE = re.compile(
    r"public\s+struct\s+ChogumiCountBadge\b[\s\S]*?(?=\n// MARK:|\npublic struct\s+|\nprivate struct\s+|\nstruct\s+|\Z)"
)
FILTER_SHEET_BODY_RE = re.compile(
    r"var\s+body\s*:\s*some\s+View\b[\s\S]*?(?=\n\s*// MARK:|\n\s*private\s+func\s+|\Z)"
)
ORDERED_DRAWERS_FUNC_RE = re.compile(
    r"public\s+static\s+func\s+orderedDrawers\s*\([^)]*\)\s*->\s*\[SearchFilterBentoDrawerID\][\s\S]*?(?=\n\s*public\s+static\s+|\n\s*///|\n\}|\Z)"
)
PROGRESS_REFLOW_RE = re.compile(
    r"ChogumiMotion\.resolved\s*\(\s*ChogumiMotion\.tapPlace\s*,\s*reducedMotion\s*:[^,)]*,\s*allowCrossFade\s*:\s*false\s*\)"
)
BOTTOM_SAFE_AREA_BAR_RE = re.compile(r"\.safeAreaBar\s*\(\s*edge\s*:\s*\.bottom\b")
DOCK_MERGE_SPACING_RE = re.compile(
    r"\bdockGlassMergeSpacing\b(?:\s*:\s*[A-Za-z0-9_.]+)?\s*=\s*([^\n;]+)"
)
NUMERIC_LITERAL_RE = re.compile(r"^[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$")
SPACING_TOKEN_VALUES: dict[str, float] = {
    "ChogumiSpacing.xxs": 4.0,
    "ChogumiSpacing.xs": 8.0,
    "ChogumiSpacing.sm": 12.0,
    "ChogumiSpacing.md": 16.0,
    "ChogumiSpacing.lg": 20.0,
    "ChogumiSpacing.xl": 24.0,
    "ChogumiSpacing.xxl": 32.0,
    "ChogumiSpacing.xxxl": 40.0,
}


def _resolve_dock_merge_spacing(expr: str) -> float | None:
    cleaned = expr.strip()
    if cleaned in SPACING_TOKEN_VALUES:
        return SPACING_TOKEN_VALUES[cleaned]
    if NUMERIC_LITERAL_RE.match(cleaned):
        return float(cleaned)
    return None


def check_file_contract(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_with_strings = mask_swift(strip_debug_blocks(text), keep_strings=True)
    code_only = mask_swift(text, keep_strings=False)

    for pattern, reason in GLOBAL_FORBIDDEN_SYMBOLS:
        if pattern.search(code_only):
            violations.append(f"{rel}: forbidden symbol `{pattern.pattern}` ({reason})")

    spec = FILE_CONTRACTS.get(rel)
    if spec:
        for required, reason in spec["require"]:
            if required not in prod_with_strings:
                violations.append(f"{rel}: missing required `{required}` ({reason})")
        for forbidden, reason in spec["forbid"]:
            if forbidden in prod_with_strings:
                violations.append(f"{rel}: forbidden `{forbidden}` ({reason})")

    # Specific structural assertion on SearchSubjectGridCell: no MetaText below title
    if rel == "Chogumi/Features/Search/SearchGlobalResultsStageView.swift":
        match = SUBJECT_CELL_BLOCK_RE.search(prod_with_strings)
        if not match:
            violations.append(f"{rel}: expected `SearchSubjectGridCell` definition")
        elif "MetaText(" in match.group(0):
            violations.append(
                f"{rel}: `SearchSubjectGridCell` must not render `MetaText` (no year/rank subtitle below poster title)"
            )

    # Wide scope SF Symbols (`gamecontroller`, `play.tv`) stretch 44x44 native glass orbs into ovals
    # unless scaled via `.imageScale(.small)` inside the top-left scope menu.
    if rel == "Chogumi/Features/Progress/ProgressScreen.swift":
        menu_match = PROGRESS_SCOPE_MENU_RE.search(prod_with_strings)
        if menu_match and ".imageScale(.small)" not in menu_match.group(0):
            violations.append(
                f"{rel}: `ProgressSubjectTypeMenu` must apply `.imageScale(.small)` on its icon so wide symbols like `gamecontroller` stay exact 44x44 circles"
            )
        if not PROGRESS_REFLOW_RE.search(code_only):
            violations.append(
                f"{rel}: ProgressScreen item reflow must resolve `ChogumiMotion.tapPlace` with `allowCrossFade: false` so Reduce Motion produces zero layout displacement"
            )
        if BOTTOM_SAFE_AREA_BAR_RE.search(code_only) and not any(
            ".safeAreaBar(edge: .bottom)" in v for v in violations
        ):
            violations.append(
                f"{rel}: forbidden `.safeAreaBar(edge: .bottom)` (ProgressScreen must use `.safeAreaInset(edge: .bottom, spacing: 0)` without full-width blur curtain)"
            )
    if rel == "Chogumi/Shell/SearchOverlayShellView.swift":
        spacing_match = DOCK_MERGE_SPACING_RE.search(code_only)
        if spacing_match is None:
            violations.append(
                f"{rel}: missing `dockGlassMergeSpacing` constant for `ChogumiSearchThumbDock` `GlassEffectContainer`"
            )
        else:
            raw_expr = spacing_match.group(1).strip()
            resolved_val = _resolve_dock_merge_spacing(raw_expr)
            if resolved_val is None or not (0.0 < resolved_val < 12.0):
                violations.append(
                    f"{rel}: `dockGlassMergeSpacing` must be strictly `< 12` (`ChogumiSpacing.xs` = 8pt, got `{raw_expr}`) so Liquid Glass shapes detach cleanly at 12pt `HStack` rest spacing"
                )
    if rel == "Chogumi/Features/Search/SearchScreen.swift":
        menu_match = SEARCH_SCOPE_MENU_RE.search(prod_with_strings)
        if menu_match and ".imageScale(.small)" not in menu_match.group(0):
            violations.append(
                f"{rel}: `SearchScopeToolbarMenu` must apply `.imageScale(.small)` on its icon so wide symbols like `gamecontroller` stay exact 44x44 circles"
            )
        trailing_items = TOP_BAR_TRAILING_ITEM_RE.findall(code_only)
        if len(trailing_items) > 1:
            violations.append(
                f"{rel}: found {len(trailing_items)} `.topBarTrailing` toolbar items; SearchScreen must mount at most 1 trailing circular button so `.principal` `WheelCapsulePicker` stays horizontally centered at `screenWidth / 2`"
            )
        for bg_match in SHARED_BG_CALL_RE.finditer(code_only):
            arg = bg_match.group(1).strip()
            if arg != ".hidden":
                violations.append(
                    f"{rel}: `.sharedBackgroundVisibility({arg})` must be unconditional `.hidden` (dynamic visibility toggling during anchored `.sheet` zoom leaves a stuck glass platter rim)"
                )

    if rel == "Packages/ChogumiKit/Sources/ChogumiUI/CoverBadge.swift":
        orb_match = BADGED_ORB_STRUCT_RE.search(code_only)
        if orb_match:
            orb_body = orb_match.group(0)
            zoom_idx = orb_body.find(".chogumiZoomSource(")
            badge_idx = orb_body.find("ChogumiCountBadge(")
            if zoom_idx == -1 or badge_idx == -1 or zoom_idx > badge_idx:
                violations.append(
                    f"{rel}: `ChogumiBadgedOrbButton` must attach `.chogumiZoomSource(` to the circular orb BEFORE overlaying `ChogumiCountBadge(` so zoom portal clipping never cuts the badge"
                )
        badge_match = COUNT_BADGE_STRUCT_RE.search(code_only)
        if badge_match and ".inset(by:" not in badge_match.group(0):
            violations.append(
                f"{rel}: `ChogumiCountBadge` must inset its accent capsule fill under `strokeBorder` when bordered so no accent fringe bleeds outside the cutout border"
            )

    if rel == "Chogumi/Features/Search/SearchFilterSheetView.swift":
        body_match = FILTER_SHEET_BODY_RE.search(code_only)
        if body_match:
            body_src = body_match.group(0)
            theme_idx = body_src.find("themeWordsBentoCard(")
            dim_idx = body_src.find("dimensionBentoCard(")
            air_idx = body_src.find("airtimeBentoCard(")
            if theme_idx == -1 or dim_idx == -1 or air_idx == -1 or not (theme_idx < dim_idx < air_idx):
                violations.append(
                    f"{rel}: `SearchFilterSheetView.body` must place `themeWordsBentoCard(` first right below the tag search well (`themeWordsBentoCard` -> `dimensionBentoCard` -> `airtimeBentoCard`)"
                )

    if rel == "Packages/ChogumiKit/Sources/ChogumiUI/SearchPresentation.swift":
        fn_match = ORDERED_DRAWERS_FUNC_RE.search(code_only)
        if fn_match:
            fn_src = fn_match.group(0)
            theme_idx = fn_src.find(".themeWords")
            dim_idx = fn_src.find(".dimension(")
            air_idx = fn_src.find(".airtime")
            if theme_idx == -1 or dim_idx == -1 or air_idx == -1 or not (theme_idx < dim_idx < air_idx):
                violations.append(
                    f"{rel}: `SearchFilterBentoPresentation.orderedDrawers(for:)` must emit `.themeWords` before `.dimension(...)` and `.airtime`"
                )

    # Permanently forbid legacy "一屏结构化筛选" copy across all Search* files
    is_search_file = rel.startswith("Chogumi/Features/Search/") or Path(rel).name.startswith("Search")
    if is_search_file and "一屏结构化筛选" in prod_with_strings and not any(
        "一屏结构化筛选" in v for v in violations
    ):
        violations.append(
            f"{rel}: forbidden `一屏结构化筛选` across Search* (use `筛选` instead)"
        )

    # No duplicate horizontal wheel pan recognizers in Progress or Search feature folders
    if (
        rel.startswith("Chogumi/Features/Progress/")
        or rel.startswith("Chogumi/Features/Search/")
    ) and "UIGestureRecognizerRepresentable" in code_only:
        violations.append(
            f"{rel}: custom `UIGestureRecognizerRepresentable` forbidden in Progress/Search; reuse `ChogumiWheelPagerStage`"
        )

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []

    for rel in FORBIDDEN_FILES:
        if (repo_root / rel).exists():
            violations.append(f"{rel}: obsolete file must not exist (decoupled/unified framework)")

    for rel in FILE_CONTRACTS:
        if not (repo_root / rel).exists():
            violations.append(f"{rel}: required contract file is missing")

    roots = [repo_root / "Chogumi", repo_root / "Packages" / "ChogumiKit" / "Sources"]
    for path in swift_files(*roots):
        rel = rel_path(path, repo_root)
        violations.extend(check_file_contract(rel, path.read_text(encoding="utf-8")))

    return violations


def main() -> int:
    return format_violations("progress_and_search", run())


if __name__ == "__main__":
    sys.exit(main())
