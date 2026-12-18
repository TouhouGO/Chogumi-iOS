"""Guards enforcing Explore iOS 26 architecture, zero-button native arrange, module naming, and Search default sync."""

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

# Forbidden user-visible naming ("货架" must never appear in Explore or Search UI strings).
FORBIDDEN_UI_JARGON = "货架"
JARGON_CHECK_PREFIXES = (
    "Chogumi/Features/Explore/",
    "Chogumi/Features/Search/",
)

# Forbidden filler copy on Explore cards ("精选 N 部佳作" / "部佳作").
FORBIDDEN_EXPLORE_FILLER = "部佳作"
FILLER_CHECK_PREFIXES = (
    "Chogumi/Features/Explore/",
    "Packages/ChogumiKit/Sources/ChogumiUI/ExplorePresentation.swift",
)

HERO_CAPTION_BLOCK_RE = re.compile(
    r"public\s+struct\s+ExploreHeroCaptionView\b[\s\S]*?(?=\n// MARK:|\npublic struct\s+|\nprivate struct\s+|\nstruct\s+|\Z)"
)
METRIC_ASSIGNMENT_RE = re.compile(
    r"\bstatic\s+let\s+(heroPosterWidth|heroPosterHeight|heroStageHeight|heroSlideStepOffset)\s*:\s*CGFloat\s*=\s*([0-9]+(?:\.[0-9]+)?)"
)
HERO_DRAG_GESTURE_RE = re.compile(
    r"\.(?:gesture|simultaneousGesture|highPriorityGesture)\s*\(\s*DragGesture\b"
)

FILE_CONTRACTS: dict[str, dict[str, list[tuple[str, str]]]] = {
    "Chogumi/Features/Explore/ExploreScreen.swift": {
        "require": [
            ("ChogumiWheelPagerStage", "ExploreScreen must reuse shared `ChogumiWheelPagerStage` for 5-domain swiping"),
            ("WheelCapsulePicker", "ExploreScreen must mount `WheelCapsulePicker` in toolbar `.principal`"),
            ("ImmersiveHeroScrollView", "ExploreScreen must mount the cinema hero via shared `ImmersiveHeroScrollView`"),
            ("scrollPosition: ChogumiWheelPagerScrollModifier(", "Explore browse must remember the immersive scroll position per domain"),
            ("TodayLeadingAvatarButton", "ExploreScreen must mount leading sidebar avatar button"),
            (".sharedBackgroundVisibility(.hidden)", "ExploreScreen principal wheel and avatar must hide shared toolbar glass"),
            ("ExploreCinemaHeroView", "ExploreScreen must host full-bleed `ExploreCinemaHeroView`"),
            ("ExploreConsoleStripView", "ExploreScreen must host single-row glass `ExploreConsoleStripView`"),
            ("fromRootOf: .explore", "探索根页打开作品须以根层级解析旧详情退场后的路径"),
            ("ExploreCarouselPicker(", "轮播样式须从整理模块进入并在原页面预览"),
            ("ExploreArrangeListView", "ExploreScreen must switch into zero-button `ExploreArrangeListView`"),
            ("ExplorePresentation.cinemaHeroHeight", "ExploreScreen must size hero via `ExplorePresentation.cinemaHeroHeight`"),
            ('"square.grid.2x2"', "ExploreScreen top-right arrange button must use compact circular SF Symbol `square.grid.2x2` (exact 44x44 circle)"),
            ("router.openBrowseSearch(", "ExploreScreen filtered browse entry points must push `.searchBrowse` via `router.openBrowseSearch`"),
        ],
        "forbid": [
            ("UIPanGestureRecognizer", "ExploreScreen must not define a second pan recognizer outside `WheelPagerStage.swift`"),
            (".toolbar(removing: .title)", "never combine `.toolbar(removing: .title)` with `.principal` wheel picker"),
            ('"rectangle.3.group"', "wide `rectangle.3.group` SF Symbol stretches native 44x44 Liquid Glass toolbar button into an oval"),
            ("router.openSearch(", "ExploreScreen must not open `SearchOverlayShellView` directly; push `.searchBrowse` via `router.openBrowseSearch`"),
        ],
    },
    "Chogumi/Features/Explore/ExploreArrangeViews.swift": {
        "require": [
            ('"近期热门轮播"', "顶部轮播须保留独立入口"),
            (".onMove(", "Explore arrange mode must use native `List` `.onMove` drag reordering"),
            (".swipeActions(", "Explore arrange mode must use native `.swipeActions` swipe-to-remove"),
            (".deleteDisabled(true)", "Explore arrange mode must hide left red minus circles via `.deleteDisabled(true)`"),
            ("SearchFilterSheetView", "Explore module editor must reuse shared `SearchFilterSheetView`"),
            ("ExploreStyleSketchView", "Explore module editor must display style sketches via `ExploreStyleSketchView`"),
        ],
        "forbid": [
            ('"arrow.up"', "Explore arrange rows must not render per-row move-up buttons"),
            ('"arrow.down"', "Explore arrange rows must not render per-row move-down buttons"),
            ('"minus.circle"', "Explore arrange rows must not render per-row red minus delete buttons"),
            ('"arrow.up.circle"', "Explore arrange rows must not render per-row move-up buttons"),
            ('"arrow.down.circle"', "Explore arrange rows must not render per-row move-down buttons"),
        ],
    },
    "Chogumi/Features/Explore/ExploreFolioSlide.swift": {
        "require": [
            ("accessibilityReduceMotion", "扉页须尊重减弱动态效果"),
            ("onScrollVisibilityChange", "封面离开视口须暂停姿态采样"),
            ("phase == .active", "仅在前台读取设备姿态"),
            ("stopDeviceMotionUpdates()", "退出时须停止读取姿态"),
        ],
        "forbid": [],
    },
    "Chogumi/Features/Explore/ExploreCurtainSlide.swift": {
        "require": [
            ("HeroLayoutMetrics.pinnedArtworkScale(", "流幕须复用共享的下拉贴顶几何"),
        ],
        "forbid": [("SubjectPoster(", "流幕只使用共享主画面，不叠加小封面")],
    },
    "Chogumi/Features/Explore/ExploreCinemaHeroView.swift": {
        "require": [
            ("ExplorePresentation.cinemaSlideDelta(", "画廊须按当前拖动方向解析双海报邻居位置"),
            ("ExplorePresentation.cinemaSlideGeometry", "Cinema hero must compute slide transforms via `ExplorePresentation.cinemaSlideGeometry`"),
            ("ExploreHeroCaptionView", "Cinema hero caption and skeleton must use constant-height `ExploreHeroCaptionView` so swiping never shifts vertically"),
            (".chogumiWheelSwipeExcluded()", "Cinema hero horizontal gallery must isolate gestures from outer domain wheel swipe"),
            (".chogumiHorizontalPanGesture(", "Cinema hero horizontal gallery must use shared axis-locked `.chogumiHorizontalPanGesture(...)` from `WheelPagerStage.swift`"),
            ("ChogumiHorizontalCarouselSwipeMath.clampedDragOffsetX(", "Cinema hero must clamp drag offset via `ChogumiHorizontalCarouselSwipeMath.clampedDragOffsetX` so posters never vanish mid-drag and Reduce Motion stays stationary"),
            ("ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(", "Cinema hero must resolve pan release and cancellation reset via `ChogumiHorizontalCarouselSwipeMath.resolveStepDelta`"),
            ("ChogumiCoverBadgeOverlay", "Cinema hero active poster must use unified `ChogumiCoverBadgeOverlay`"),
            ("subjectCollectionContextMenu", "Cinema hero posters must attach unified `.subjectCollectionContextMenu`"),
        ],
        "forbid": [
            ("DragGesture(", "Cinema hero must not use SwiftUI `DragGesture(` over child poster buttons; use shared axis-locked `.chogumiHorizontalPanGesture(...)`"),
            ("heroMetaParts", "Cinema hero must not compute or render a metadata row beneath the title"),
            ("metaParts", "Cinema hero caption must not pass or render metadata parts beneath the title"),
            ("if !metaParts.isEmpty", "Cinema hero must never conditionally omit a metadata row"),
        ],
    },
    "Packages/ChogumiKit/Sources/ChogumiUI/WheelPagerStage.swift": {
        "require": [
            ("func chogumiHorizontalPanGesture(", "WheelPagerStage must expose shared axis-locked `.chogumiHorizontalPanGesture(...)` bridge for nested horizontal carousels"),
            ("public enum ChogumiHorizontalPanPolicy", "WheelPagerStage must expose pure testable `ChogumiHorizontalPanPolicy`"),
            ("public enum ChogumiHorizontalCarouselSwipeMath", "WheelPagerStage must expose pure testable `ChogumiHorizontalCarouselSwipeMath`"),
        ],
        "forbid": [],
    },
    "Chogumi/Features/Explore/ExploreWorksShelfViews.swift": {
        "require": [
            ("SubjectPosterBadgeCard", "Explore poster rows must reuse `SubjectPosterBadgeCard`"),
            ("ExplorePresentation.shouldShowShelf", "Explore shelves must gate visibility via `ExplorePresentation.shouldShowShelf`"),
            ("ExploreInlineShelfFailureView", "Explore work shelves must render inline failure state instead of vanishing on load failure"),
            ("ExplorePresentation.rankingCardPages", "Explore ranking cards must paginate via `ExplorePresentation.rankingCardPages`"),
            ("ExplorePresentation.posterWallColumns", "Explore 2-row poster walls must pair columns via `ExplorePresentation.posterWallColumns`"),
            ("ExplorePresentation.laureateGroups", "Explore laureate cards must slice groups via `ExplorePresentation.laureateGroups`"),
            ("ExplorePresentation.collageRows", "Explore poster collage cards must build staggered rows via `ExplorePresentation.collageRows`"),
            ('"laurel.leading"', "Explore ranking and laureate cards must use verified `laurel.leading` SF Symbol"),
            ('"laurel.trailing"', "Explore ranking and laureate cards must use verified `laurel.trailing` SF Symbol"),
            ("ChogumiExploreColors.mediaCardTintGradient", "Explore media library cards must tint via `ChogumiExploreColors.mediaCardTintGradient`"),
            ("ChogumiExploreColors.curatedDrawerSurface", "Explore curated hero drawers must use `ChogumiExploreColors.curatedDrawerSurface`"),
            (".scrollClipDisabled()", "Explore shadowed horizontal poster rails must use `.scrollClipDisabled()` so shadows never clip"),
            (".scrollDisabled(true)", "Explore horizontal skeleton rails must disable scrolling via `.scrollDisabled(true)`"),
            ("ChogumiCoverScoreBadge.resolvedBadge(", "Explore focus posters must use shared score visibility and rank fallback"),
            (".overlay(alignment: .center)", "Explore staggered poster collage must mount its wide rows in an overlay on a flexible host so it never widens parent ScrollView"),
            (".allowsHitTesting(false)", "Explore wide poster collage rows must disable child hit-testing so off-edge posters never intercept margin taps"),
        ],
        "forbid": [
            ("ExploreCoverFlowCaptionView", "Retired legacy CoverFlow view must stay removed"),
            ("timelineYearsOf", "Retired legacy timeline grouping must stay removed"),
            ("stackedSpineTitle", "Retired legacy spine style must stay removed"),
            ("coverFlowGeometry", "Retired legacy CoverFlow geometry must stay removed"),
            ("deckCardGeometry", "Retired legacy deck geometry must stay removed"),
            ("部佳作", "Explore posterCollage and sibling cards must not display `精选 N 部佳作` filler copy"),
        ],
    },
    "Chogumi/Features/Explore/ExploreViewModel.swift": {
        "require": [
            ("layoutLoadByType", "ExploreViewModel must keep persisted layout `.pending` until ExploreLayoutRepository emits"),
            ("contentResetGeneration", "ExploreViewModel must bump `contentResetGeneration` on session reset so mounted tiles reload"),
            ("func retryShelf(", "ExploreViewModel must support retrying individual failed modules"),
            ("ExploreFetchLifetimeTracker", "ExploreViewModel must isolate single-module retry lifetimes from page-wide fetch rounds via `ExploreFetchLifetimeTracker`"),
            ("shelfRetryTasks", "ExploreViewModel must track per-module retry tasks independently in `shelfRetryTasks`"),
        ],
        "forbid": [
            ("defaultShelfLayout(for:", "ExploreViewModel must never seed defaultShelfLayout before persisted layout loads"),
            ("activeFetchRound =", "ExploreViewModel must not mutate a shared `activeFetchRound` directly; use `ExploreFetchLifetimeTracker` so inline retries never invalidate sibling loads"),
        ],
    },
    "Chogumi/Features/Explore/ExploreTilesShelfViews.swift": {
        "require": [
            ("ExplorePresentation.rowWorks", "Cascade, stacked, and cover tiles must deduplicate works via `ExplorePresentation.rowWorks`"),
            ("ExplorePlatformLogoView", "Platform logo tiles must render official vector marks via `ExplorePlatformLogoView`"),
            ("ExploreCompanyLogoPlateView", "Company logo tiles must render trimmed logos on white plate via `ExploreCompanyLogoPlateView`"),
            ("ChogumiExploreColors.mediaCardTintGradient", "Media library portal cards must use centralized `ChogumiExploreColors.mediaCardTintGradient`"),
            ("ExploreEraStripView", "Decade browse must render frameless media library `ExploreEraStripView`"),
            ("ExploreCascadeWideTilesRow", "Theme/region portal must render vertical-poster waterfall `ExploreCascadeWideTilesRow`"),
            ("ExploreStackedTilesRow", "Genre portal must render 3-layer depth-stacked `ExploreStackedTilesRow`"),
            ("ExploreCoverTilesRow", "Format/tokusatsu portal must render frameless vertical `ExploreCoverTilesRow`"),
            (".chogumiWheelSwipeExcluded()", "Era strip pill rail must isolate horizontal scrolls from outer domain swipe"),
            (".scrollDisabled(true)", "Era strip skeleton rail must disable scrolling via `.scrollDisabled(true)`"),
            ("ChogumiControlMetrics.secondaryButtonHitHeight", "Era strip interactive pills must maintain 44pt minimum tap target height"),
            ("resetGeneration", "Tile shelves and era strip must key reload tasks on `resetGeneration`"),
        ],
        "forbid": [
            ("decadeRulerTrackOffset", "Retired decade dial ruler must stay removed in favor of `ExploreEraStripView`"),
            ("(CGFloat(count - 1) * 0.5", "Portal shelves must not reintroduce half-screen leading gaps"),
            ("companyMonogram(", "Company logo fallback must not render chopped 2-letter monograms"),
        ],
    },
    "Chogumi/Navigation/AppRouter.swift": {
        "require": [
            ("exploreSelectedType", "AppRouter must track Explore's active subject type"),
            ("exploreSearchAll", "AppRouter must sync Explore search default preference (`exploreSearchAll`)"),
            ("ExplorePresentation.resolveContextualSearch(", "AppRouter.openContextualSearch() must resolve Explore search behavior via `ExplorePresentation.resolveContextualSearch`"),
            ("isExploreArranging", "AppRouter must track Explore arrange mode to hide tab bar and sidebar swipe"),
            ("case searchBrowse(", "AppRouter must define `.searchBrowse` pushed route for Explore and tag drill-downs"),
            ("func openBrowseSearch(", "AppRouter must push `.searchBrowse` onto the active tab stack via `openBrowseSearch`"),
            ("openFiltersInitially", "SearchLaunchContext must support opening filter sheet directly from Explore"),
        ],
        "forbid": [
            ("defaultExploreSearchCriteria", "Explore contextual search must never force legacy `.trends` sort via `defaultExploreSearchCriteria`; use `ExplorePresentation.contextualSearchCriteria` (`.collects` when `exploreSearchAll == false`, idle when `true`)"),
        ],
    },
    "Chogumi/Shell/MainShellView.swift": {
        "require": [
            ("router.exploreSearchAll", "MainShellView must sync `container.preferences?.exploreSearchAll` into `router.exploreSearchAll`"),
        ],
        "forbid": [],
    },
    "Chogumi/Navigation/AppDestinationRegistry.swift": {
        "require": [
            ("ExploreScreen(", "AppDestinationRegistry must mount `ExploreScreen` for `.explore` tab"),
            ("case .searchBrowse(", "AppDestinationRegistry must mount `.searchBrowse` in `pushedBrowse` mode"),
            ("router.openBrowseSearch(", "Subject tag drill-downs must push `.searchBrowse` via `router.openBrowseSearch`"),
        ],
        "forbid": [
            ("ExploreShellPlaceholderRoot", "obsolete `ExploreShellPlaceholderRoot` must remain deleted"),
        ],
    },
}


def check_file_contract(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_text = strip_debug_blocks(text)
    prod_with_strings = mask_swift(prod_text, keep_strings=True)
    code_only = mask_swift(prod_text, keep_strings=False)

    if any(rel.startswith(prefix) for prefix in JARGON_CHECK_PREFIXES):
        for line_no, literal in extract_string_literals(prod_text):
            if FORBIDDEN_UI_JARGON in literal:
                violations.append(
                    f"{rel}:{line_no}: forbidden user-visible term `{FORBIDDEN_UI_JARGON}` (use `模块` instead)"
                )

    if any(rel.startswith(prefix) for prefix in FILLER_CHECK_PREFIXES):
        for line_no, literal in extract_string_literals(prod_text):
            if FORBIDDEN_EXPLORE_FILLER in literal:
                violations.append(
                    f"{rel}:{line_no}: forbidden filler copy `{FORBIDDEN_EXPLORE_FILLER}` on Explore card"
                )

    spec = FILE_CONTRACTS.get(rel)
    if spec:
        for required, reason in spec["require"]:
            if required not in prod_with_strings:
                violations.append(f"{rel}: missing required `{required}` ({reason})")
        for forbidden, reason in spec["forbid"]:
            if forbidden in prod_with_strings:
                violations.append(f"{rel}: forbidden `{forbidden}` ({reason})")

    if rel == "Packages/ChogumiKit/Sources/ChogumiUI/ExplorePresentation.swift":
        caption_match = HERO_CAPTION_BLOCK_RE.search(prod_with_strings)
        if not caption_match:
            violations.append(f"{rel}: expected `ExploreHeroCaptionView` definition")
        else:
            caption_block = caption_match.group(0)
            for forbidden_token in ("metaParts", "metaLineStrut", "MetaText("):
                if forbidden_token in caption_block:
                    violations.append(
                        f"{rel}: `ExploreHeroCaptionView` must not include `{forbidden_token}` (no metadata row below hero title)"
                    )

    if rel == "Chogumi/Features/Explore/ExploreMetrics.swift":
        metrics = {
            m.group(1): float(m.group(2))
            for m in METRIC_ASSIGNMENT_RE.finditer(code_only)
        }
        poster_w = metrics.get("heroPosterWidth")
        poster_h = metrics.get("heroPosterHeight")
        stage_h = metrics.get("heroStageHeight")
        step_offset = metrics.get("heroSlideStepOffset")
        if poster_w is None or poster_w < 200:
            violations.append(
                f"{rel}: `heroPosterWidth` must be >= 200pt for commanding cinema hero framing (got {poster_w})"
            )
        if poster_h is None or poster_h < 266:
            violations.append(
                f"{rel}: `heroPosterHeight` must be >= 266pt for commanding 3:4 cinema hero framing (got {poster_h})"
            )
        if poster_w is not None and poster_h is not None and poster_h > 0:
            ratio = poster_w / poster_h
            if abs(ratio - 0.75) > 0.01:
                violations.append(
                    f"{rel}: hero poster must keep strict 3:4 portrait aspect ratio (got {poster_w}x{poster_h}, ratio={ratio:.4f})"
                )
        if stage_h is None or (poster_h is not None and stage_h <= poster_h):
            violations.append(
                f"{rel}: `heroStageHeight` must exceed `heroPosterHeight` to prevent shadow/frame clipping (got stage={stage_h}, poster={poster_h})"
            )
        if step_offset is None or step_offset < 164:
            violations.append(
                f"{rel}: `heroSlideStepOffset` must be >= 164pt proportionally widened for enlarged hero poster (got {step_offset})"
            )

    if rel == "Chogumi/Features/Explore/ExploreCinemaHeroView.swift":
        if HERO_DRAG_GESTURE_RE.search(code_only):
            violations.append(
                f"{rel}: forbidden plain `.gesture(DragGesture` on cinema hero; use shared axis-locked `.chogumiHorizontalPanGesture(...)`"
            )

    if rel.startswith("Chogumi/Features/Explore/") and "UIGestureRecognizerRepresentable" in code_only:
        violations.append(
            f"{rel}: custom `UIGestureRecognizerRepresentable` forbidden in Explore; reuse `ChogumiWheelPagerStage`"
        )

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []

    for rel in FILE_CONTRACTS:
        if not (repo_root / rel).exists():
            violations.append(f"{rel}: required Explore contract file is missing")

    roots = [repo_root / "Chogumi", repo_root / "Packages" / "ChogumiKit" / "Sources"]
    for path in swift_files(*roots):
        rel = rel_path(path, repo_root)
        violations.extend(check_file_contract(rel, path.read_text(encoding="utf-8")))

    return violations


def main() -> int:
    return format_violations("explore", run())


if __name__ == "__main__":
    sys.exit(main())
