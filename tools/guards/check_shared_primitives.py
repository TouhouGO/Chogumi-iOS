"""Guards enforcing single shared UI primitives across finalized screens."""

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

PAGINATION_ENTRIES = {
    "Community/CircleScreen.swift": (("struct CircleGroupsChannelView", "feed"), ("struct CircleRakuenChannelView", "feed")),
    "Community/GroupDetailScreen.swift": (("var topicsListSection", "feed"),),
    "Messages/InboxScreen.swift": (("var messagesTabContent", "list"),),
    "Mono/MonoSecondaryViewsAndSheets.swift": (("struct MonoPersonCastsSheet", ""), ("struct MonoRelationsSheet", ""), ("struct MonoIndexesSheet", "")),
    "Profile/ProfileMonoCollectionsGrid.swift": (("func grid", "list"),),
    "Profile/UserCollectionsScreen.swift": (("func otherSubjectGrid", "list"),),
    "Reader/IndexScreen.swift": (("func entriesBodySection", "model.entriesList"),),
    "Search/SearchGlobalResultsStageView.swift": (("func monoListStage", "list"), ("struct SearchSubjectSortPageView", "list")),
    "SubjectDetail/SubjectCommunitySectionView.swift": (("var commentsStreamSection", "commentsList"),),
    "SubjectDetail/SubjectSecondaryCommunityScreens.swift": (("func collectorsGridContent", "list"), ("struct SubjectPagedListScaffold", "list")),
}
PAGED_LIST_PAGES = {
    "Community/AllGroupsScreen.swift": ("struct AllGroupsScreen",),
    "Community/MyTopicsScreen.swift": ("func remoteTopicsList",),
    "Profile/UserArchivesScreens.swift": ("struct UserIndexesScreen", "struct UserFriendsScreen", "struct UserBlogsScreen"),
}
RETIRED_PAGINATION_FOOTERS = re.compile(
    r"\b(?:CommunityPagingFooterView|SearchPaginationFooter|archivePagedFooter|pmLoadMoreFooter|entriesLoadMoreFooter)\b"
)

REQUIRED_TOKENS_BY_FILE: dict[str, list[tuple[str, str]]] = {
    "Packages/ChogumiKit/Sources/ChogumiUI/ChogumiPagedListPage.swift": [
        ("resolvePageState(from: list)", "普通分页须从同一列表推导首屏状态"),
        ("PageStateScrollStage(", "空态与失败态须使用居中滚动舞台"),
        ("ChogumiPaginationFooter(list: list", "续取须使用当前列表与共享页尾"),
    ],
    # S1: Shadowed horizontal episode rails must disable clip to prevent flat shadow bands
    "Chogumi/Features/SubjectDetail/SubjectLuminousEpisodesRailView.swift": [
        (".scrollClipDisabled()", "episode horizontal rail must set `.scrollClipDisabled()` to prevent clipped shadow bands"),
        ("EpisodeKeycapSurface", "episode horizontal rail must reuse `EpisodeKeycapSurface`"),
        ("episodeKeycapStateFeedback", "episode horizontal rail must reuse `.episodeKeycapStateFeedback`"),
        ("chogumiScrollSafeLongPress", "episode horizontal rail long-press must use `.chogumiScrollSafeLongPress` to avoid right-edge vertical scrollbar scrubbing conflicts"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectEpisodesScreen.swift": [
        (".scrollClipDisabled()", "episode range track must set `.scrollClipDisabled()` to prevent clipped shadow bands"),
        ("EpisodeKeycapSurface", "all-episodes grid must reuse `EpisodeKeycapSurface`"),
        ("episodeKeycapStateFeedback", "all-episodes grid must reuse `.episodeKeycapStateFeedback`"),
        ("chogumiScrollSafeLongPress", "all-episodes 5-column grid long-press must use `.chogumiScrollSafeLongPress` so column 5 never hijacks right-edge scrollbar scrubbing"),
    ],
    # S2 & S3: Community, index rows & collectors panel must use shared primitives
    "Chogumi/Features/SubjectDetail/SubjectSecondaryCommunityScreens.swift": [
        ("ChogumiEditorialCornerRow", "secondary community/index screens must reuse `ChogumiEditorialCornerRow`"),
        ("ChogumiReplyCountPill", "secondary community screens must reuse `ChogumiReplyCountPill`"),
        ("ChogumiPersonGridItem", "collectors panel must reuse `ChogumiPersonGridItem`"),
        ("collectorFilterOrder", "collectors panel must use `CollectionType.collectorFilterOrder` (5 states, default `.doing`)"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectCommunitySectionView.swift": [
        ("ChogumiEditorialCornerRow", "subject community digest must reuse `ChogumiEditorialCornerRow`"),
        ("ChogumiCommentFloorView", "subject reviews must reuse `ChogumiCommentFloorView`"),
    ],
    # S4: All comment floors & mono index rows must reuse shared primitives
    "Chogumi/Features/SubjectDetail/EpisodeDiscussionSheet.swift": [
        ("ChogumiCommentFloorView", "episode discussion must reuse `ChogumiCommentFloorView`"),
    ],
    "Chogumi/Features/Mono/MonoSecondaryViewsAndSheets.swift": [
        ("ChogumiEditorialCornerRow", "mono index rows must reuse `ChogumiEditorialCornerRow`"),
        ("ChogumiCommentFloorView", "mono comments must reuse `ChogumiCommentFloorView`"),
    ],
    # S5: Subject Detail hero foreground must request uncompressed .original without maxPixelSize cap,
    # keep 0%..82% sharp cover completely un-fogged, and immerse via Scheme C bottom-edge 3-zone bridge + full-page canvas
    "Chogumi/Features/SubjectDetail/SubjectHeroAndSynopsisView.swift": [
        ("quality: .original", "subject hero foreground must request `quality: .original`"),
        ("maxPixelSize: nil", "subject hero foreground must pass `maxPixelSize: nil` (zero downsampling)"),
        ("ambientPalette.subjectPageBackgroundColor(for:", "subject hero artwork placeholder must match unified full-page bottom-edge background color"),
        ("paletteVisibleAspectRatio: backdropContext.visibleAspectRatio", "subject hero poster must extract bottom-edge palette for the current visible hero aspect ratio (portrait and landscape)"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/AmbientCoverPalette.swift": [
        ("public struct BottomEdgeProfile:", "cover ambient palette must expose strict bottom-18% `BottomEdgeProfile` sampling"),
        ("public func subjectEffectiveColorScheme(", "cover ambient palette must derive Scheme C adaptive dark-bottom polarity via `subjectEffectiveColorScheme(`"),
        ("public func subjectPageBackgroundRGB(", "cover ambient palette must derive full-page bottom-edge background RGB"),
        ("public func subjectBottomBridgeRGB(", "cover ambient palette must derive L/C/R 3-zone bottom bridge RGB"),
        ("clampBridgeLuminance(", "cover ambient palette must luminance-clamp L/C/R bottom bridge zones for WCAG contrast"),
        ("aspectScopedCacheKey(", "cover ambient palette must isolate non-default aspect ratios in cache via `aspectScopedCacheKey(`"),
        ("public func heroAccentBackingRGB(", "cover ambient palette must derive light/dark calibrated cover-accent backing RGB"),
        ("public func heroAccentWashRGB(", "cover ambient palette must derive light/dark calibrated cover-accent wash RGB"),
        ("public func heroBackdropTintRGB(", "cover ambient palette must derive light/dark trailing cover-accent tint RGB"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/ImmersiveHeroScaffold.swift": [
        ("public enum HeroDissolveCurve", "hero cover dissolve and backdrop fade must centralize C2 curves in `HeroDissolveCurve`"),
        ("HeroDissolveCurve.fadeOutStops(", "hero sharp artwork bottom-edge feather mask must use multi-stop C2 `HeroDissolveCurve.fadeOutStops(`"),
        ("HeroDissolveCurve.bellStops(", "hero local blur extension and bottom L/C/R bridge must use zero-edge C2 `HeroDissolveCurve.bellStops(`"),
        ("HeroDissolveCurve.backdropColumnStops(", "hero backdrop wash must fade via C2 `HeroDissolveCurve.backdropColumnStops(` without hard seams"),
        ("public struct HeroBottomBridgeMask:", "hero bottom-edge immersion must expose `HeroBottomBridgeMask` for extended L/C/R transition"),
        ("ambientPalette.subjectBottomBridgeColors(for:", "hero backdrop must blend 3-zone L/C/R bottom-edge colors across title and upper synopsis"),
        ("ambientPalette.subjectPageBackgroundColor(for:", "hero backdrop must back onto unified full-page `subjectPageBackgroundColor`"),
        ("usesUniformFullPageCanvas:", "hero scroll container must support `usesUniformFullPageCanvas` for full-page cover-tinted screens"),
    ],
    # S6: Decoupled 5-state collection status icon must be the single source of truth across orb, dock & sheet
    "Packages/ChogumiKit/Sources/ChogumiUI/CoverBadge.swift": [
        ("ChogumiCollectionStatusSymbol", "cover collection orb must delegate symbol/color lookup to `ChogumiCollectionStatusSymbol`"),
        ("ChogumiCollectionStatusIcon", "cover collection orb must render via decoupled `ChogumiCollectionStatusIcon`"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/SubjectDetailPresentation.swift": [
        ("ChogumiCollectionStatusSymbol", "subject detail thumb dock must derive semantic icon from `ChogumiCollectionStatusSymbol`"),
        ("ChogumiCollectionStatusIcon", "subject detail thumb dock must render semantic state icon via `ChogumiCollectionStatusIcon`"),
    ],
    "Chogumi/Features/Shared/CollectionEditSheet.swift": [
        (".failureNoticeHost(model.notices)", "collection sheet must present save failures inside the active sheet"),
        ("ChogumiCollectionStatusSymbol", "collection edit sheet status selector must reuse `ChogumiCollectionStatusSymbol` semantic colors"),
        ("ChogumiCollectionStatusIcon", "collection edit sheet status selector must render icon + label via `ChogumiCollectionStatusIcon`"),
        ("CollectionTagEditorState", "collection edit sheet must manage tag editing through `CollectionTagEditorState`"),
        ("CollectionTagEditorState.buildSaveDiff(", "collection edit sheet must build save payloads via `CollectionTagEditorState.buildSaveDiff(`"),
        ("tagDraft.commitInput()", "collection edit sheet must commit pending tag input before saving"),
        ("ChogumiFlowLayout(", "collection edit sheet selected tags must wrap via shared `ChogumiFlowLayout`"),
        (".scrollEdgeEffectHidden(true, for: .all)", "collection edit sheet horizontal tag rail must hide scroll edge effects"),
        (".fixedSize(horizontal: false, vertical: true)", "collection edit sheet horizontal tag rail must lock vertical intrinsic sizing inside vertical ScrollView"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "collection edit sheet scroll view must declare soft top scroll edge effect"),
        (".interactiveDismissDisabled(model.isBusy)", "collection edit sheet must disable interactive dismiss while busy"),
        (".disabled(model.isBusy)", "collection edit sheet form must disable edits while save/remove is in flight"),
        ("ChogumiRadius.concentric(", "collection edit sheet tag well must derive inner corner radius via `ChogumiRadius.concentric(`"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiModel/CollectionModels.swift": [
        ("public enum CollectionInput", "collection tag normalization and validation rules must live in `ChogumiModel.CollectionInput` (SSOT)"),
    ],
    # S7: Calendar high-density redesign must reuse shared primitives (zero bespoke poster/pager/icon redrawing)
    "Packages/ChogumiKit/Sources/ChogumiUI/ScrimPosterTile.swift": [
        ("SubjectPoster", "scrim poster tile must build on `SubjectPoster`"),
        ("ChogumiCoverBadgeOverlay", "scrim poster tile must position corner badges via `ChogumiCoverBadgeOverlay`"),
        ("ChogumiCoverTagBadge", "scrim poster tile must render leading tags via `ChogumiCoverTagBadge`"),
        ("ChogumiCoverCollectionOrb", "scrim poster tile must render collection orbs via `ChogumiCoverCollectionOrb`"),
        ("ChogumiCoverScoreBadge.resolvedBadge", "scrim poster tile must enforce `AppFeatures` rating gate via `ChogumiCoverScoreBadge.resolvedBadge`"),
        ("ChogumiColors.coverScrimBacking", "scrim poster tile must use centralized `ChogumiColors.coverScrimBacking`"),
    ],
    "Chogumi/Features/Calendar/CalendarScreen.swift": [
        ("ChogumiWheelPagerStage", "calendar single-day view must reuse shared `ChogumiWheelPagerStage` for 1:1 horizontal weekday swiping"),
        ("ChogumiWheelSwipeController", "calendar must bind swipe state via shared `ChogumiWheelSwipeController`"),
        ("ChogumiWheelPagerScrollStore", "calendar must persist weekday scroll positions outside transient pager slots via `ChogumiWheelPagerScrollStore`"),
        ("chogumiWheelPagerScrollPosition", "calendar day slots must bind scroll position via `.chogumiWheelPagerScrollPosition`"),
        ("ChogumiCollectionStatusIcon", "calendar following filter button must reuse decoupled `ChogumiCollectionStatusIcon`"),
        ("ChogumiCalendarColors", "calendar top bar active accents must use centralized `ChogumiCalendarColors`"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "calendar root scroll views must declare soft feathered top edge"),
    ],
    "Chogumi/Features/Progress/ProgressScreen.swift": [
        ("ChogumiWheelPagerScrollStore", "progress screen must persist status scroll positions outside transient pager slots via `ChogumiWheelPagerScrollStore`"),
        ("chogumiWheelPagerScrollPosition", "progress status slots must bind scroll position via `.chogumiWheelPagerScrollPosition`"),
        ("router.rootTabRetapEvent", "progress screen must observe `router.rootTabRetapEvent` to scroll to top / refresh on bottom tab re-tap"),
        ("onReselectCurrent:", "progress WheelCapsulePicker must handle center-slot re-tap to scroll to top / refresh"),
    ],
    "Chogumi/Features/Today/TodayScreen.swift": [
        ("ChogumiWheelPagerScrollStore", "today screen must track vertical scroll offset via `ChogumiWheelPagerScrollStore` for bottom tab re-tap scroll-to-top / refresh"),
        ("router.rootTabRetapEvent", "today screen must observe `router.rootTabRetapEvent` to scroll to top / refresh on bottom tab re-tap"),
    ],
    "Chogumi/Features/Explore/ExploreScreen.swift": [
        ("router.rootTabRetapEvent", "explore screen must observe `router.rootTabRetapEvent` to scroll to top / refresh on bottom tab re-tap"),
        ("onReselectCurrent:", "explore WheelCapsulePicker must handle center-slot re-tap to scroll to top / refresh"),
    ],
    "Chogumi/Navigation/AppRouter.swift": [
        ("struct RootTabRetapEvent", "AppRouter must expose monotonic `RootTabRetapEvent` for bottom tab bar re-tap scroll-to-top / refresh"),
        ("func requestRootTabRetap(", "AppRouter must expose `requestRootTabRetap(for:)`"),
    ],
    "Chogumi/Features/Search/SearchGlobalResultsStageView.swift": [
        ("ChogumiWheelPagerScrollStore", "search results must persist sort scroll positions outside transient pager slots via `ChogumiWheelPagerScrollStore`"),
        ("chogumiWheelPagerScrollPosition", "search sort slots must bind scroll position via `.chogumiWheelPagerScrollPosition`"),
    ],
    "Chogumi/Features/Calendar/CalendarSectionsView.swift": [
        ("ChogumiScrimPosterTile", "calendar poster wall & 7-day board must reuse decoupled `ChogumiScrimPosterTile`"),
        ("ChogumiCalendarColors", "calendar accents must read from centralized `ChogumiCalendarColors`"),
        ("subjectCollectionContextMenu", "calendar items must attach shared `.subjectCollectionContextMenu`"),
        (".scrollClipDisabled()", "calendar horizontal following rail must disable scroll clip to preserve card shadows"),
        (".scrollDisabled(true)", "calendar skeleton horizontal rail must live inside a non-interactive `ScrollView(.horizontal)` so it never widens the page beyond screen width"),
    ],
    "Chogumi/Features/Today/TodaySkeletonView.swift": [
        ("ScrollView(.horizontal)", "today skeleton horizontal rails must wrap fixed-width placeholder rows in `ScrollView(.horizontal)`"),
        (".scrollDisabled(true)", "today skeleton horizontal rails must disable interactive scrolling on placeholder `ScrollView(.horizontal)`"),
    ],
    "Chogumi/Features/Today/TodayToWatchSectionView.swift": [
        ('TodaySectionHeader(title: "待看")', "Today To Watch section header must show title only without a trailing action link"),
    ],
    "Chogumi/Features/Today/TodayScheduleTimelineView.swift": [
        ('TodaySectionHeader(title: "追更时间表")', "Today Schedule timeline section header must show title only without a trailing action link"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift": [
        ("subjectPageBackgroundColor(for:", "subject detail must dye the entire page canvas via `subjectPageBackgroundColor(for:`"),
        ("subjectEffectiveColorScheme(for:", "subject detail must apply Scheme C adaptive dark-bottom polarity via `subjectEffectiveColorScheme(for:`"),
        ("usesUniformFullPageCanvas: true", "subject detail must enable `usesUniformFullPageCanvas: true` so scrolled content never reverts to white/black"),
        ("HeroLayoutMetrics.subjectCoverHeight(", "subject detail must size cover generously via `HeroLayoutMetrics.subjectCoverHeight(`"),
        ("ScrollView(.horizontal)", "subject detail skeleton horizontal rail must wrap fixed-width placeholder tiles in `ScrollView(.horizontal)`"),
        (".scrollDisabled(true)", "subject detail skeleton horizontal rail must disable interactive scrolling on placeholder `ScrollView(.horizontal)`"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/CalendarPresentation.swift": [
        ('"square.grid.3x3"', "CalendarDisplayMode.dayGrid must use compact circular SF Symbol `square.grid.3x3` so the native toolbar orb stays an exact 44x44 circle"),
    ],
    "Chogumi/Shell/NativeTabBarController.swift": [
        ("RootDependencyKey", "tab bar controller must guard `host.rootView` replacement by `RootDependencyKey` so subpage pushes never rebuild tab `NavigationStack` hosts mid-transition"),
        ("tabRootDependencyKeys", "tab bar controller must track per-tab `tabRootDependencyKeys` before rewriting `host.rootView`"),
        ("pendingTabBarHiddenTask", "tab bar controller must defer animated `setTabBarHidden` via `pendingTabBarHiddenTask` out of synchronous `updateUIViewController` push layout"),
        ("tabBarHiddenGeneration", "deferred `setTabBarHidden` task must verify monotonic `tabBarHiddenGeneration` to prevent stale visibility writes"),
        ("detachedActionTab", "tab bar controller must reuse a single persistent `detachedActionTab` updated in place instead of swapping separate tabs"),
        ("performBatchUpdates", "tab bar controller must coalesce structural `setTabs` and `setProminentTabIdentifier` inside `performBatchUpdates` on iOS 27+"),
        ("ChogumiDetachedTabSyncPolicy.resolveUpdate(", "tab bar controller must delegate structural vs in-place detached tab decisions to tested `ChogumiDetachedTabSyncPolicy`"),
        ("ChogumiRootTabBarSafeAreaPolicy", "tab bar controller must stabilize all 4 root tabs' bottom safe area across subpage push/pop tabBar hide/reveal via `ChogumiRootTabBarSafeAreaPolicy`"),
        ("RootTabBarSafeAreaStabilizer", "TabStackHostView must attach `RootTabBarSafeAreaStabilizer` to `registry.rootView` so centered root states never shift +/-24.7pt when UITabBar hides/reveals"),
        ("requestRootTabRetap(for:", "tab bar controller must emit `router.requestRootTabRetap(for:)` when re-tapping an already-at-root tab"),
    ],
    "Chogumi/Navigation/AppDestinationRegistry.swift": [
        ("customIdentity", "destination registry must expose `customIdentity` (nil for default production registry) so `NativeTabBarController` skips redundant `host.rootView` swaps"),
    ],
    "Chogumi/Features/Calendar/CalendarDayStripView.swift": [
        ("ChogumiCalendarColors", "calendar 7-day strip must use centralized `ChogumiCalendarColors`"),
        ("reduceMotion", "calendar 7-day strip must guard `.matchedGeometryEffect` against `accessibilityReduceMotion`"),
        ("value: selectedWeekday", "calendar 7-day strip must scope its indicator animation locally via `.animation(..., value: selectedWeekday)`"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/WheelPagerStage.swift": [
        ("ChogumiWheelSwipeMath.slotBaseOffsetX", "wheel pager stage must compute static per-slot base offsets via `ChogumiWheelSwipeMath.slotBaseOffsetX` inside a non-animated `.transaction(_:body:)`"),
        ("ChogumiWheelSwipeMath.trackOffsetX", "wheel pager stage must apply rigid carousel drag displacement at the outer `ZStack` via `ChogumiWheelSwipeMath.trackOffsetX`"),
        ("public enum ChogumiRootTabRetapPolicy", "wheel pager stage must expose pure testable `ChogumiRootTabRetapPolicy` for single-tap scroll-to-top and top/double-tap refresh"),
        ("public func isScrolledDown(for", "ChogumiWheelPagerScrollStore must expose `isScrolledDown(for:)` for deterministic retap scroll-to-top decisions"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/WheelCapsulePicker.swift": [
        ("onReselectCurrent", "WheelCapsulePicker must expose `onReselectCurrent` so tapping the active center slot triggers scroll-to-top / refresh"),
    ],
    # S8: Zero-flicker mono & user portrait/avatar upgrade (frame-0 cache hit + neutral loading skeleton, crest only on failure/empty)
    "Packages/ChogumiKit/Sources/ChogumiNetwork/BgmWeb.swift": [
        ("public static func portraitURL(", "mono & user portrait/avatar URL resolution must live in single-source `BgmWeb.portraitURL`"),
        ("public static func originalImageURL(", "Bangumi resized/legacy image-to-original upgrade must live in single-source `BgmWeb.originalImageURL`"),
        ("splitBangumiMedia(", "all Bangumi `/pic/{cover|icon|crt|person|user|photo}/` size variants must share `splitBangumiMedia(`"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/CachedAsyncImage.swift": [
        ("public enum CachedImagePlaceholderPhase:", "`CachedAsyncImage` must distinguish `.loading` vs `.failed` placeholders so remote portraits never flash text crests while loading"),
        ("firstCachedData(in:", "`CachedAsyncImage` load coordinator must fall back to disk-cached placeholder candidates before flashing empty/failed"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiModel/MonoModels.swift": [
        ("public struct CharacterVoiceActorBo:", "multi-VA domain aggregation model must live in MonoModels.swift (SSOT)"),
        ("public func characterVoiceActors(", "character voice actor deduplication & originating-work pinning must live in MonoModels.swift (SSOT)"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/MonoPresentation.swift": [
        ("public final class MonoPortraitHintCache:", "list-to-detail mono portrait hints must live in bounded thread-safe `MonoPortraitHintCache`"),
        ("phasePlaceholder:", "`MonoCircularAvatarView` must use `phasePlaceholder:` so `.loading` shows neutral skeleton and text crest appears only on `.failed` or missing URL"),
        ("portraitURL(raw:", "`MonoCircularAvatarView` must resolve mono/user portrait URLs via `portraitURL(raw:quality:)`"),
        ("public struct MonoVoiceActorItem:", "character multi-VA presentation item must live in `MonoPresentation.swift`"),
        ("public static func characterVoiceActors(", "`MonoPresentation` must expose single-source `characterVoiceActors(_:preferredSubjectId:)` projection"),
        ("public static func voiceActorPillTitle(", "`MonoHeroStageView` single CV pill copy must derive from `MonoPresentation.voiceActorPillTitle`"),
        ("public static func uniqueSubjectVoiceActors(", "`SubjectPeopleScreen` must deduplicate character CVs via `MonoPresentation.uniqueSubjectVoiceActors`"),
    ],
    "Chogumi/Features/Mono/MonoHeroStageView.swift": [
        ("previewPortraitURL", "`MonoPageSkeletonView` must render cached `previewPortraitURL` immediately on frame 0 while mono details load"),
        ("ImageViewerRequest.portrait(", "`MonoHeroStageView` portrait tap must open the unified global image viewer"),
        ("hero.primaryVoiceActor", "`MonoHeroStageView` must render the single CV pill from `hero.primaryVoiceActor`"),
        ("hero.hasMultipleVoiceActors", "`MonoHeroStageView` must branch single-VA direct tap vs multi-VA sheet via `hero.hasMultipleVoiceActors`"),
        ("onOpenVoiceActorsSheet", "`MonoHeroStageView` must trigger the native multi-VA sheet via `onOpenVoiceActorsSheet`"),
        ("hero.voiceActorPillCountSuffix", "`MonoHeroStageView` must render the multi-VA count suffix via `hero.voiceActorPillCountSuffix`"),
        ('"chevron.down"', "`MonoHeroStageView` multi-VA CV pill must display `chevron.down`"),
    ],
    "Chogumi/Features/Mono/MonoViewModel.swift": [
        ("MonoPortraitHintCache.shared", "`MonoViewModel` must read & update `MonoPortraitHintCache.shared` so entering MonoScreen renders the cached list portrait on frame 0"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/ImageViewerPresentation.swift": [
        ("public struct ImageViewerRequest:", "global image viewer request model and factories must live in shared `ImageViewerPresentation.swift`"),
        ("originalImageURL(for:", "BBCode gallery viewer requests must upgrade resized Bangumi URLs to originals via `resolver.originalImageURL(for:)` while retaining embedded URLs as placeholders"),
        ("public enum ImageViewerPhysics", "zoom/dismiss physics and gesture thresholds must live in pure `ImageViewerPhysics`"),
        ("public enum ImageExportFormat:", "lossless magic-byte image export format sniffing must live in `ImageExportFormat`"),
        ("var chogumiImageViewer: ImageViewerHandler", "global image viewer handler must be injected via `EnvironmentValues.chogumiImageViewer`"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift": [
        ("galleryImageItems", "`BBCodeRenderDocument` must collect document-wide non-linked images in reading order for multi-image Lightbox paging"),
        ("chogumiImageViewer", "`CollapsibleBBCodeView` must route non-linked BBCode image taps to the global `chogumiImageViewer` environment handler"),
    ],
    "Chogumi/Features/Shared/ChogumiImageViewerController.swift": [
        ("final class ChogumiImageViewerPresenter", "app-wide image viewer presentation must be centralized in `ChogumiImageViewerPresenter`"),
        ("final class ChogumiImageViewerViewController", "full-screen zoomable viewer must be centralized in `ChogumiImageViewerViewController`"),
        ("ImageAnalysisInteraction(", "iOS image viewer must attach native VisionKit `ImageAnalysisInteraction` when supported"),
        ("PHAssetCreationRequest.forAsset()", "saving images must write original raw bytes via `PHAssetCreationRequest` without re-encoding loss"),
        ("ImageExportFormat.detect(from:", "image save/share must validate magic bytes via `ImageExportFormat.detect(from:)`"),
        ("onOriginalLoadFailed", "image viewer must surface original-image load/decode failures with retry even when a low-res placeholder is already visible"),
        ("retryOriginalLoad()", "image viewer failure notice must wire in-place `retryOriginalLoad()` without forcing dismiss-and-reopen"),
        ("ChogumiTypography.actionPrimary", "image viewer floating glass controls must use scalable `ChogumiTypography` tokens rather than fixed point font sizes"),
    ],
    "Chogumi/Features/Profile/UserProfileScreen.swift": [
        ("ImageViewerRequest.portrait(", "`UserProfileScreen` avatar tap must open the unified global image viewer"),
    ],
    "Chogumi/Features/Community/GroupDetailScreen.swift": [
        ("ImageViewerRequest.portrait(", "`GroupDetailScreen` group icon tap must open the unified global image viewer"),
    ],
    "Chogumi/ChogumiApp.swift": [
        ("chogumiImageViewer", "`ChogumiApp` root environment must inject `chogumiImageViewer`"),
    ],
    "Chogumi/Shell/MainShellView.swift": [
        ("chogumiImageViewer", "`chogumiShellEnvironment` must inject `chogumiImageViewer` across UIKit hosting boundaries"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectStatsScreen.swift": [
        ("chogumiScrollSafeLongPress", "SubjectStatsScreen module header long-press must use `.chogumiScrollSafeLongPress` to avoid right-edge scrollbar scrubbing conflicts"),
    ],
    "Chogumi/Features/Explore/ExploreWorksShelfViews.swift": [
        ("chogumiScrollSafeLongPress", "ExploreShelfHeaderView arrange long-press must use `.chogumiScrollSafeLongPress` instead of blocking vertical ScrollView or conflicting with scrollbar scrubbing"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/SectionLoadAndNotices.swift": [
        ("defaultAutoDismissDuration", "`FailureNoticeCenter` must expose `defaultAutoDismissDuration` (3.0s) as single source of truth"),
        ("Task.sleep(for:", "`FailureNoticeCenter` default production sleep closure must use `Task.sleep(for:)`"),
        ("activeTimerGeneration", "`FailureNoticeCenter` must isolate per-notice auto-dismiss timers via `activeTimerGeneration` so replaced/reposted notices never dismiss early"),
        ("scheduleAutoDismiss(", "`FailureNoticeCenter` must schedule 3.0s auto-dismiss for active notices"),
        ("cancelAutoDismiss()", "`FailureNoticeCenter` must cancel pending auto-dismiss timers on manual dismiss, retry, replacement, and clearAll"),
        ("isolated deinit", "`FailureNoticeCenter` must cancel any in-flight auto-dismiss task on `isolated deinit`"),
    ],
}

FORBIDDEN_PATTERNS_BY_FILE: dict[str, list[tuple[re.Pattern[str], str]]] = {
    "Chogumi/Features/SubjectDetail/SubjectHeroAndSynopsisView.swift": [
        (re.compile(r"\bheroPosterMaxPixelSize\b"), "hero foreground must not cap poster resolution via `heroPosterMaxPixelSize`"),
        (re.compile(r"\bSubjectThumbDockQuickPill\b"), "subject detail bottom thumb dock must hold only the collection/rating pill (no +1 pill)"),
        (re.compile(r"\bProgressActionPill\b"), "subject detail bottom thumb dock must not embed `ProgressActionPill`"),
        (re.compile(r"\bChogumiColors\.canvas\b"), "subject hero artwork backdrop must immerse into cover bottom-edge color rather than plain `ChogumiColors.canvas`"),
        (re.compile(r"\bColor\.(white|black)\b"), "subject hero artwork and foreground must not use raw white/black scrims or halos"),
        (re.compile(r"\bcoverAccentImmersionVeil\b"), "subject hero must not cover mid-artwork with opaque fog veils"),
        (re.compile(r"\.chogumiImageViewerSource\s*\("), "subject hero cover does not open the full-screen image viewer and must not mount an unused cover viewer anchor"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/ImmersiveHeroScaffold.swift": [
        (re.compile(r"\bluminanceReadabilityVeil\b"), "do not reintroduce white/black `luminanceReadabilityVeil`"),
        (re.compile(r"\bcoverAccentImmersionVeil\b"), "do not reintroduce mid-cover `coverAccentImmersionVeil` fog over sharp cover artwork"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift": [
        (re.compile(r"\bSubjectThumbDockQuickPill\b"), "subject detail bottom thumb dock must not embed a +1 quick-advance pill"),
        (re.compile(r"\.chogumiCanvasBackground\s*\("), "subject detail must use unified full-page `subjectPageBackgroundColor` rather than plain `.chogumiCanvasBackground()`"),
        (re.compile(r"canvasColor\s*:\s*ChogumiColors\.canvas\b"), "subject detail `ImmersiveHeroScrollView` must pass cover-tinted `pageBackground`, not plain `ChogumiColors.canvas`"),
        (re.compile(r"\bImageViewerRequest\.subjectCover\s*\("), "subject detail top cover tap must not open the full-screen image viewer"),
        (re.compile(r"\bchogumiImageViewer\b"), "subject detail must not bind top cover taps to `chogumiImageViewer`"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/SubjectDetailPresentation.swift": [
        (re.compile(r'self\.leadingSymbolName\s*=\s*"checkmark"'), "subject detail thumb dock must not hardcode `checkmark` for all collected states"),
        (re.compile(r"\.lastIndex\(where:\s*\{\s*\$0\.isWhitespace"), "never split live tag input on `Character.isWhitespace` (breaks iOS Pinyin IME U+2006 syllable separator)"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/WheelPagerStage.swift": [
        (re.compile(r"\.scrollPosition\(\$bindable"), "never bind `.scrollPosition` to a shared `@Observable` store dictionary (causes cross-slot ScrollToScrollStateRequest hang); keep local `@State ScrollPosition` per mounted slot"),
        (re.compile(r"\bsubscript\s*\(\s*positionFor\b"), "do not expose an `@Observable` `ScrollPosition` dictionary subscript on `ChogumiWheelPagerScrollStore`"),
        (re.compile(r"dragOffsetX\s*\+\s*CGFloat\(slot\.slotIndex\)"), "never mix animated `dragOffsetX` with per-slot `slotIndex * pageWidth` in a single `.offset(x:)` (causes offscreen slots to fly across the viewport on multi-step or 2/3-item switches)"),
    ],
    "Chogumi/Features/Calendar/CalendarDayStripView.swift": [
        (re.compile(r"withAnimation\([^)]*\)\s*\{\s*onSelectWeekday\("), "never wrap external `onSelectWeekday` in `withAnimation` (leaks strip indicator spring into `ChogumiWheelPagerStage` slot offsets)"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/WheelCapsulePicker.swift": [
        (re.compile(r"withAnimation\([^)]*\)\s*\{[^}]*\bselection\s*=\s*next\b"), "never assign external `selection = next` inside `withAnimation` (leaks drum animation into `ChogumiWheelPagerStage` 2/3-item slot offsets)"),
    ],
    "Chogumi/Features/Calendar/CalendarScreen.swift": [
        (re.compile(r"@State\s+private\s+var\s+scrollPosition\s*=\s*ScrollPosition\("), "do not keep transient slot-local `ScrollPosition`; hoist via `ChogumiWheelPagerScrollStore`"),
        (re.compile(r"\.safeAreaBar\s*\(\s*edge:\s*\.top\b"), "do not mount `CalendarDayStripView` in `.safeAreaBar(edge: .top)`; keep it in a stable outer `VStack(spacing: 0)` above `stageBody` so `.loading -> .content` swaps never jump vertically"),
        (re.compile(r"\bCalendarDayStripSlideEffect\b"), "do not slide or clip `CalendarDayStripView` on display mode switches; fade it in place without vertical translation"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/CalendarPresentation.swift": [
        (re.compile(r'"rectangle\.3\.group"'), "wide `rectangle.3.group` SF Symbol stretches the native 44x44 Liquid Glass toolbar button into an oval; use `square.grid.3x3`"),
    ],
    "Chogumi/Shell/NativeTabBarController.swift": [
        (re.compile(r"controller\.setTabBarHidden\(\s*shouldHideTabBar\s*,\s*animated:\s*lastTabBarHidden\s*!=\s*nil"), "never invoke animated `setTabBarHidden` synchronously inside `syncTabs` (wraps newly pushed `NavigationStack` hosting controller initial sizing inside `UITabBarController`'s layout animation)"),
        (re.compile(r"\bcomposeTab\b"), "do not allocate a separate `composeTab` alongside `searchTab`; mutate a single persistent `detachedActionTab` in place"),
        (re.compile(r"\bsearchTab\b"), "do not swap a separate `searchTab` via `setTabs`; mutate a single persistent `detachedActionTab` in place"),
    ],
    "Chogumi/Features/Progress/ProgressScreen.swift": [
        (re.compile(r"@State\s+private\s+var\s+scrollPosition\s*=\s*ScrollPosition\("), "do not keep transient slot-local `ScrollPosition`; hoist via `ChogumiWheelPagerScrollStore`"),
    ],
    "Chogumi/Features/Search/SearchGlobalResultsStageView.swift": [
        (re.compile(r"@State\s+private\s+var\s+scrollPosition\s*=\s*ScrollPosition\("), "do not keep transient slot-local `ScrollPosition`; hoist via `ChogumiWheelPagerScrollStore`"),
    ],
    "Chogumi/Features/Today/TodayToWatchSectionView.swift": [
        (re.compile(r"\bonOpenAll\b"), "TodayToWatchSectionView must not accept an unused onOpenAll trailing-link callback"),
        (re.compile(r"\bonTrailingTap\b"), "TodayToWatchSectionView header must not attach a trailing action"),
        (re.compile(r'"全部"'), "TodayToWatchSectionView must not display a trailing 全部 link"),
    ],
    "Chogumi/Features/Today/TodayScheduleTimelineView.swift": [
        (re.compile(r"\bonOpenFullSchedule\b"), "TodayScheduleTimelineView must not accept an unused onOpenFullSchedule trailing-link callback"),
        (re.compile(r"\bonTrailingTap\b"), "TodayScheduleTimelineView header must not attach a trailing action"),
        (re.compile(r'"每日放送"'), "TodayScheduleTimelineView must not display a trailing 每日放送 link"),
    ],
    "Chogumi/Features/Today/TodayToolbarViews.swift": [
        (re.compile(r"\btrailingTitle\b"), "TodaySectionHeader must not retain dead trailingTitle text-link parameter"),
    ],
    "Chogumi/Features/Today/TodayScreen.swift": [
        (re.compile(r"\bopenAllDoingProgress\b"), "TodayScreen must not retain dead openAllDoingProgress helper after removing To Watch trailing link"),
    ],
    "Chogumi/Features/Profile/UserProfileSheetsView.swift": [
        (re.compile(r"\bUserAvatarPreviewSheet\b"), "do not reintroduce duplicate `UserAvatarPreviewSheet`; all image previews must use the single global `ChogumiImageViewerPresenter`"),
    ],
    "Chogumi/Features/Profile/UserProfileScreen.swift": [
        (re.compile(r"\bUserAvatarPreviewSheet\b"), "UserProfileScreen must open avatar previews through `chogumiImageViewer`, not `UserAvatarPreviewSheet`"),
        (re.compile(r"\bisAvatarPreviewPresented\b"), "UserProfileScreen must not retain dead `isAvatarPreviewPresented` sheet state"),
    ],
    "Chogumi/Features/Profile/UserProfileViewModel.swift": [
        (re.compile(r"\bisAvatarPreviewPresented\b"), "UserProfileViewModel must not retain dead `isAvatarPreviewPresented` state after migrating to global image viewer"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiModel/MonoModels.swift": [
        (re.compile(r"\bfunc\s+characterVoiceActor\s*\("), "do not reintroduce retired single-VA `characterVoiceActor(_:)`; use `characterVoiceActors(_:preferredSubjectId:)`"),
    ],
    "Chogumi/Features/Mono/MonoHeroStageView.swift": [
        (re.compile(r"\bhero\.voiceActor\b"), "`MonoHeroStageView` must read `hero.primaryVoiceActor` / `hero.voiceActors` instead of retired single-VA `hero.voiceActor`"),
    ],
    "Chogumi/Features/Shared/ChogumiImageViewerController.swift": [
        (re.compile(r"\bQLPreviewController\b|\.quickLookPreview\s*\("), "remote image viewer must use native `UIScrollView` + `ImageDataProviding`, not local-file-only `QuickLook`"),
        (re.compile(r"\.font\(\s*\.system\(\s*size\s*:"), "image viewer controls and error views must use scalable `ChogumiTypography` tokens instead of fixed `.font(.system(size:))`"),
    ],
}

DUPLICATE_SMILEY_RE = re.compile(r"\bfunc\s+smileyCode\b")
RAW_FEATURE_LONG_PRESS_RE = re.compile(
    r"\.onLongPressGesture\s*\(|\bLongPressGesture\s*\(|\bUILongPressGestureRecognizer\s*\("
)
SCROLL_FREE_LONG_PRESS_ALLOWLIST: set[str] = {
    # Full-screen 16-chapter story player has no UIScrollView or right-edge scrollbar.
    "Chogumi/Features/Career/Story/CareerStoryScreen.swift",
}
MONO_INDEX_ROW_BLOCK_RE = re.compile(
    r"struct\s+MonoIndexRowButton\b[\s\S]*?(?=\n// MARK:|\nprivate struct\s+|\nstruct\s+|\Z)"
)
SUBJECT_INDEX_ROW_BLOCK_RE = re.compile(
    r"struct\s+SubjectIndexRowCardView\b[\s\S]*?(?=\n// MARK:|\nprivate struct\s+|\nstruct\s+|\Z)"
)
HERO_PROGRESSIVE_BACKDROP_BLOCK_RE = re.compile(
    r"public\s+struct\s+HeroProgressiveBlurArtworkBackdrop\b[\s\S]*?(?=\n/// |\npublic struct\s+|\nprivate struct\s+|\npublic enum\s+|\Z)"
)
HERO_DISSOLVE_START_RE = re.compile(
    r"dissolveStartLocation\s*:\s*Double\s*=\s*([0-9]+(?:\.[0-9]+)?)"
)
NOTICE_AUTO_DISMISS_DURATION_RE = re.compile(
    r"defaultAutoDismissDuration\s*:\s*Duration\s*=\s*\.seconds\(\s*([0-9]+(?:\.[0-9]+)?)\s*\)"
)
FAILURE_NOTICE_CENTER_BLOCK_RE = re.compile(
    r"public\s+final\s+class\s+FailureNoticeCenter\b[\s\S]*?(?=\npublic\s+struct\s+|\nprivate\s+struct\s+|\Z)"
)
FAILURE_NOTICE_HOST_BLOCK_RE = re.compile(
    r"public\s+struct\s+FailureNoticeHost\b[\s\S]*?(?=\nprivate\s+struct\s+|\npublic\s+extension\s+|\Z)"
)
RETRY_GATED_AUTODISMISS_RE = re.compile(
    r"if\s+[^\{\n]*\b(?:retry|retryAction)\s*==\s*nil\b[\s\S]{0,120}?scheduleAutoDismiss"
)
FORBIDDEN_DIALOG_CONTAINER_RE = re.compile(
    r"\b(Form|List|ScrollView|ScrollViewReader|NavigationStack|NavigationSplitView|"
    r"GeometryReader|TabView|PageStateScrollStage|ImmersiveHeroScrollView|"
    r"Group|ZStack|VStack|HStack|LazyVStack|LazyHStack|LazyVGrid|LazyHGrid|Section)\b"
)
VIEW_MODIFIER_BODY_RE = re.compile(
    r"\bfunc\s+body\s*\(\s*content\s*:\s*Content\s*\)\s*->\s*some\s+View\s*\{"
)
UNCONSTRAINED_PLACEHOLDER_RE = re.compile(r"\bColor\.clear\b|\bEmptyView\s*\(\s*\)")


def _extract_delimited_with_end(
    source: str, open_index: int, open_ch: str, close_ch: str
) -> tuple[str, int]:
    depth = 0
    for idx in range(open_index, len(source)):
        ch = source[idx]
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return source[open_index : idx + 1], idx
    return source[open_index:], len(source) - 1


def _skip_labeled_trailing_closures(code: str, start_idx: int) -> int:
    n = len(code)
    idx = start_idx
    while idx < n:
        t = idx
        while t < n and code[t].isspace():
            t += 1
        m = re.match(r"([A-Za-z_][A-Za-z0-9_]*)\s*:\s*\{", code[t:])
        if not m:
            break
        _, brace_end = _extract_delimited_with_end(code, t + m.end() - 1, "{", "}")
        idx = brace_end + 1
    return idx


def _skip_ws_and_directives(code: str, start_idx: int) -> int:
    n = len(code)
    ws = start_idx
    while ws < n:
        if code[ws].isspace():
            ws += 1
            continue
        if code[ws] == "#":
            line_end = code.find("\n", ws)
            directive = code[ws : n if line_end == -1 else line_end].strip()
            if directive.startswith(("#if ", "#elseif ", "#else", "#endif")):
                ws = n if line_end == -1 else line_end + 1
                continue
        break
    return ws


def _iter_top_level_chained_modifiers(
    code: str, start_idx: int
) -> list[tuple[int, str, str]]:
    mods: list[tuple[int, str, str]] = []
    n = len(code)
    idx = start_idx
    while idx < n:
        ws = _skip_ws_and_directives(code, idx)
        if ws >= n or code[ws] != ".":
            break
        j = ws + 1
        if j >= n or not (code[j].isalpha() or code[j] == "_"):
            break
        while j < n and (code[j].isalnum() or code[j] == "_"):
            j += 1
        mod_name = code[ws + 1 : j]
        paren_args = ""
        k = j
        while k < n and code[k].isspace():
            k += 1
        if k < n and code[k] == "(":
            paren_block, paren_end = _extract_delimited_with_end(code, k, "(", ")")
            paren_args = (
                paren_block[1:-1]
                if paren_block.startswith("(") and paren_block.endswith(")")
                else paren_block
            )
            idx = paren_end + 1
        else:
            idx = j
        t = idx
        while t < n and code[t].isspace():
            t += 1
        if t < n and code[t] == "{":
            _, brace_end = _extract_delimited_with_end(code, t, "{", "}")
            idx = _skip_labeled_trailing_closures(code, brace_end + 1)
        mods.append((ws, mod_name, paren_args))
    return mods


def _has_finite_wh_frame_args(arg_text: str) -> bool:
    parts: list[str] = []
    depth_paren = depth_brace = depth_bracket = 0
    start = 0
    for i, ch in enumerate(arg_text):
        if ch == "(":
            depth_paren += 1
        elif ch == ")":
            depth_paren = max(0, depth_paren - 1)
        elif ch == "{":
            depth_brace += 1
        elif ch == "}":
            depth_brace = max(0, depth_brace - 1)
        elif ch == "[":
            depth_bracket += 1
        elif ch == "]":
            depth_bracket = max(0, depth_bracket - 1)
        elif ch == "," and depth_paren == 0 and depth_brace == 0 and depth_bracket == 0:
            parts.append(arg_text[start:i])
            start = i + 1
    parts.append(arg_text[start:])

    args: dict[str, str] = {}
    for raw_part in parts:
        if ":" not in raw_part:
            continue
        key, val = raw_part.split(":", 1)
        args[key.strip()] = re.sub(r"\s+", " ", val).strip()
    width_val = args.get("width", "")
    height_val = args.get("height", "")
    if not width_val or not height_val or width_val == "nil" or height_val == "nil":
        return False
    if "infinity" in width_val or "infinity" in height_val:
        return False
    return True


def check_confirmation_dialog_anchoring(rel: str, prod_code_only: str) -> list[str]:
    """Forbid attaching `.confirmationDialog(` onto full-screen/layout containers,
    `ViewModifier` `content`, or unconstrained `Color.clear` / `EmptyView()`.

    On iOS 26 Liquid Glass, `.confirmationDialog(` morphs and anchors a floating callout
    bubble directly to the view on which `.confirmationDialog` is called. Attaching it
    to a root `Form`, `List`, `ScrollView`, `NavigationStack`, `Group`, stack, or full-screen
    `Color.clear` detaches the bubble from the tapped control.
    """
    if ".confirmationDialog" not in prod_code_only:
        return []

    violations: list[str] = []
    reported_lines: set[int] = set()
    n = len(prod_code_only)

    for match in FORBIDDEN_DIALOG_CONTAINER_RE.finditer(prod_code_only):
        prefix = prod_code_only[max(0, match.start() - 32) : match.start()]
        if re.search(r"\b(?:struct|class|enum|protocol|extension|typealias|func)\s+$", prefix):
            continue
        prev_idx = match.start() - 1
        while prev_idx >= 0 and prod_code_only[prev_idx].isspace():
            prev_idx -= 1
        if prev_idx >= 0 and prod_code_only[prev_idx] == ".":
            continue

        container_name = match.group(1)
        idx = match.end()
        while idx < n and prod_code_only[idx].isspace():
            idx += 1
        if idx < n and prod_code_only[idx] == "(":
            _, paren_end = _extract_delimited_with_end(prod_code_only, idx, "(", ")")
            idx = paren_end + 1
            while idx < n and prod_code_only[idx].isspace():
                idx += 1
        if idx >= n or prod_code_only[idx] != "{":
            continue
        _, brace_end = _extract_delimited_with_end(prod_code_only, idx, "{", "}")
        after_body = _skip_labeled_trailing_closures(prod_code_only, brace_end + 1)

        for dot_pos, mod_name, _ in _iter_top_level_chained_modifiers(prod_code_only, after_body):
            if mod_name == "confirmationDialog":
                line_no = prod_code_only.count("\n", 0, dot_pos) + 1
                if line_no not in reported_lines:
                    reported_lines.add(line_no)
                    violations.append(
                        f"{rel}:{line_no}: `.confirmationDialog(` attached to container `{container_name}` anchors the iOS 26 Liquid Glass bubble to the full container instead of the user's tap target (attach `.confirmationDialog(` directly to the triggering `Button`/`Menu`/row control or compact 1x1 point anchor)"
                    )

    for vm_match in VIEW_MODIFIER_BODY_RE.finditer(prod_code_only):
        open_brace = vm_match.end() - 1
        body_block, _ = _extract_delimited_with_end(prod_code_only, open_brace, "{", "}")
        for content_match in re.finditer(r"\bcontent\b", body_block):
            abs_start = open_brace + content_match.start()
            prev_idx = abs_start - 1
            while prev_idx >= open_brace and prod_code_only[prev_idx].isspace():
                prev_idx -= 1
            if prev_idx >= open_brace and prod_code_only[prev_idx] in (".", ":"):
                continue
            for dot_pos, mod_name, _ in _iter_top_level_chained_modifiers(
                prod_code_only, open_brace + content_match.end()
            ):
                if mod_name == "confirmationDialog":
                    line_no = prod_code_only.count("\n", 0, dot_pos) + 1
                    if line_no not in reported_lines:
                        reported_lines.add(line_no)
                        violations.append(
                            f"{rel}:{line_no}: `.confirmationDialog(` attached directly to `ViewModifier` `content` anchors the iOS 26 Liquid Glass bubble to the entire modified view (attach to the triggering `Button`/`Menu` or compact 1x1 point anchor)"
                        )

    for ph_match in UNCONSTRAINED_PLACEHOLDER_RE.finditer(prod_code_only):
        placeholder_desc = re.sub(r"\s+", "", ph_match.group(0))
        has_compact_wh_frame = False
        for dot_pos, mod_name, paren_args in _iter_top_level_chained_modifiers(
            prod_code_only, ph_match.end()
        ):
            if mod_name == "frame" and _has_finite_wh_frame_args(paren_args):
                has_compact_wh_frame = True
            elif mod_name == "confirmationDialog" and not has_compact_wh_frame:
                line_no = prod_code_only.count("\n", 0, dot_pos) + 1
                if line_no not in reported_lines:
                    reported_lines.add(line_no)
                    violations.append(
                        f"{rel}:{line_no}: `.confirmationDialog(` attached to unconstrained `{placeholder_desc}` anchors the iOS 26 Liquid Glass bubble to the full parent bounds (attach to the triggering `Button`/`Menu` or constrain a 1x1 point anchor with explicit `.frame(width:height:)`)"
                    )

    return violations


def check_safe_area_geometry_probe_order(rel: str, prod_code_only: str) -> list[str]:
    """Forbid chaining `.onGeometryChange(` after `.ignoresSafeArea(` on the same view.

    In SwiftUI, `.ignoresSafeArea(...)` expands the layout proposal passed DOWN to its
    inner child without changing the layout size reported UP to outer modifiers. Placing
    `.onGeometryChange` outside `.ignoresSafeArea` silently reads the unexpanded size
    (causing `LoginScreen` keyboard overlap `fullStageHeight - keyboardConstrainedHeight`
    to evaluate to `0pt` and cover input fields completely).
    """
    if ".ignoresSafeArea" not in prod_code_only or ".onGeometryChange" not in prod_code_only:
        return []

    violations: list[str] = []
    reported_lines: set[int] = set()
    for match in re.finditer(r"\.ignoresSafeArea\b", prod_code_only):
        chain = _iter_top_level_chained_modifiers(prod_code_only, match.start())
        if len(chain) < 2:
            continue
        for dot_pos, mod_name, _ in chain[1:]:
            if mod_name == "onGeometryChange":
                line_no = prod_code_only.count("\n", 0, dot_pos) + 1
                if line_no not in reported_lines:
                    reported_lines.add(line_no)
                    violations.append(
                        f"{rel}:{line_no}: `.onGeometryChange(` chained after `.ignoresSafeArea(` reads the pre-expansion layout size instead of safe-area-ignoring bounds (place `.onGeometryChange(` BEFORE `.ignoresSafeArea(`)"
                    )
    return violations


def check_pagination_entries(rel: str, code: str) -> list[str]:
    prefix = "Chogumi/Features/"
    if not rel.startswith(prefix):
        return []
    violations = []
    if RETIRED_PAGINATION_FOOTERS.search(code):
        violations.append(f"{rel}: pagination progress and retry must use ChogumiPaginationFooter")
    for entry in PAGED_LIST_PAGES.get(rel.removeprefix(prefix), ()):
        signature = re.search(rf"\b{re.escape(entry)}\b[^{{]*\{{", code)
        body = _extract_delimited_with_end(code, signature.end() - 1, "{", "}")[0] if signature else ""
        if not re.search(r"\bChogumiPagedListPage\s*\(", body) or "ChogumiPaginationFooter(" in body:
            violations.append(f"{rel}: `{entry}` must delegate the whole list to ChogumiPagedListPage")
    for entry, list_expression in PAGINATION_ENTRIES.get(rel.removeprefix(prefix), ()):
        signature = re.search(rf"\b{re.escape(entry)}\b[^{{]*\{{", code)
        if not signature:
            violations.append(f"{rel}: missing production pagination entry `{entry}`")
            continue
        body, _ = _extract_delimited_with_end(code, signature.end() - 1, "{", "}")
        if not re.search(r"\bChogumiPaginationFooter\s*\(", body):
            violations.append(f"{rel}: `{entry}` must mount ChogumiPaginationFooter")
        if list_expression:
            confirmed_empty = f"{list_expression}.isConfirmedEmpty"
            if confirmed_empty not in body:
                violations.append(f"{rel}: `{entry}` must use `{confirmed_empty}` before showing empty content")
            local_empty = re.escape(list_expression)
            if re.search(rf"\bif\s+{local_empty}\.items\.isEmpty\s*\{{", body):
                violations.append(f"{rel}: `{entry}` bypasses the confirmed-empty check with `items.isEmpty`")
    return violations


def check_file_content(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_code = mask_swift(strip_debug_blocks(text), keep_strings=True)
    code_only = mask_swift(text, keep_strings=False)

    for token, reason in REQUIRED_TOKENS_BY_FILE.get(rel, []):
        if token not in prod_code:
            violations.append(f"{rel}: missing required `{token}` ({reason})")

    for pattern, reason in FORBIDDEN_PATTERNS_BY_FILE.get(rel, []):
        if pattern.search(prod_code):
            violations.append(f"{rel}: forbidden pattern `{pattern.pattern}` ({reason})")

    if rel == "Chogumi/Features/Mono/MonoSecondaryViewsAndSheets.swift":
        row_match = MONO_INDEX_ROW_BLOCK_RE.search(prod_code)
        if not row_match:
            violations.append(f"{rel}: expected `MonoIndexRowButton` definition")
        else:
            row_block = row_match.group(0)
            if "MonoCircularAvatarView(" not in row_block:
                violations.append(
                    f"{rel}: `MonoIndexRowButton` must render index creator circular avatar via `MonoCircularAvatarView(`"
                )
            if '"folder"' in row_block:
                violations.append(
                    f"{rel}: `MonoIndexRowButton` must not render generic `\"folder\"` icon box (use creator circular avatar)"
                )

    if rel == "Chogumi/Features/SubjectDetail/SubjectSecondaryCommunityScreens.swift":
        row_match = SUBJECT_INDEX_ROW_BLOCK_RE.search(prod_code)
        if not row_match:
            violations.append(f"{rel}: expected `SubjectIndexRowCardView` definition")
        else:
            row_block = row_match.group(0)
            if "MonoCircularAvatarView(" not in row_block:
                violations.append(
                    f"{rel}: `SubjectIndexRowCardView` must render index creator circular avatar via `MonoCircularAvatarView(`"
                )
            if '"folder"' in row_block:
                violations.append(
                    f"{rel}: `SubjectIndexRowCardView` must not render generic `\"folder\"` icon box (use creator circular avatar)"
                )

    if rel == "Packages/ChogumiKit/Sources/ChogumiUI/ImmersiveHeroScaffold.swift":
        dissolve_match = HERO_DISSOLVE_START_RE.search(prod_code)
        if not dissolve_match or float(dissolve_match.group(1)) < 0.82:
            found_val = dissolve_match.group(1) if dissolve_match else "missing"
            violations.append(
                f"{rel}: `HeroSharpArtworkDissolveMask.dissolveStartLocation` must be >= 0.82 to keep the cover clear and un-fogged (found {found_val})"
            )
        backdrop_match = HERO_PROGRESSIVE_BACKDROP_BLOCK_RE.search(prod_code)
        if not backdrop_match:
            violations.append(f"{rel}: expected `HeroProgressiveBlurArtworkBackdrop` definition")
        else:
            backdrop_block = backdrop_match.group(0)
            if re.search(r"\bColor\.(black|white)\b", backdrop_block) or re.search(r"\bcanvasColor\b", backdrop_block):
                violations.append(
                    f"{rel}: `HeroProgressiveBlurArtworkBackdrop` must immerse using bottom-edge cover colors rather than white/black or `canvasColor` scrims"
                )
            blur_pos = backdrop_block.find("HeroBlurredContinuationMask()")
            bridge_pos = backdrop_block.find("HeroBottomBridgeMask()")
            if blur_pos == -1 or bridge_pos == -1 or blur_pos > bridge_pos:
                violations.append(
                    f"{rel}: `HeroProgressiveBlurArtworkBackdrop` must render `HeroBlurredContinuationMask` beneath the calibrated `HeroBottomBridgeMask` layer so bright/dark blurred covers never break foreground text contrast"
                )
            if ".overlay(pageBackground.opacity(" not in backdrop_block:
                violations.append(
                    f"{rel}: `HeroProgressiveBlurArtworkBackdrop` must attenuate blurred continuation via `.overlay(pageBackground.opacity(...))` to preserve WCAG text contrast"
                )

    if rel == "Packages/ChogumiKit/Sources/ChogumiUI/SectionLoadAndNotices.swift":
        dur_match = NOTICE_AUTO_DISMISS_DURATION_RE.search(prod_code)
        if not dur_match or abs(float(dur_match.group(1)) - 3.0) > 1e-6:
            found_dur = dur_match.group(1) if dur_match else "missing"
            violations.append(
                f"{rel}: `FailureNoticeCenter.defaultAutoDismissDuration` must equal `.seconds(3)` (found {found_dur})"
            )
        center_match = FAILURE_NOTICE_CENTER_BLOCK_RE.search(prod_code)
        if not center_match:
            violations.append(f"{rel}: expected `FailureNoticeCenter` class definition")
        else:
            center_block = center_match.group(0)
            if "self.current?.id ==" not in center_block:
                violations.append(
                    f"{rel}: `FailureNoticeCenter` auto-dismiss task must verify `self.current?.id ==` alongside `activeTimerGeneration` before dismissing"
                )
            if RETRY_GATED_AUTODISMISS_RE.search(center_block):
                violations.append(
                    f"{rel}: `FailureNoticeCenter` must auto-dismiss all failure notices after 3.0s regardless of `retryAction` (never skip when `retry != nil`)"
                )
        host_match = FAILURE_NOTICE_HOST_BLOCK_RE.search(prod_code)
        if not host_match:
            violations.append(f"{rel}: expected `FailureNoticeHost` struct definition")
        else:
            host_block = host_match.group(0)
            if re.search(r"\.task\s*[\(\{]|\bTask\.sleep\b", host_block):
                violations.append(
                    f"{rel}: `FailureNoticeHost` must not run view-scoped `.task` / `Task.sleep` timers (keep 3.0s timer ownership inside `FailureNoticeCenter` so view re-renders and multi-host sheets never reset or duplicate timers)"
                )
            if host_block.count("center.dismiss(id: notice.id)") < 2:
                violations.append(
                    f"{rel}: `FailureNoticeHost` must route both `onRetry` and `onDismiss` through `center.dismiss(id: notice.id)` to cancel pending timers cleanly"
                )

    if rel.startswith("Chogumi/Features/") and DUPLICATE_SMILEY_RE.search(code_only):
        violations.append(f"{rel}: duplicate smiley mapping; reuse `SmileyCatalog.code(ofReaction:)`")

    prod_code_only = mask_swift(strip_debug_blocks(text), keep_strings=False)
    if rel == "Chogumi/Shell/NativeTabBarController.swift":
        for owner, field in (("controller", "tabBar"), ("host", "content")):
            assignment = (
                rf"\b{owner}\s*\.\s*traitOverrides\s*\.\s*horizontalSizeClass\s*=\s*"
                rf"UIUserInterfaceSizeClass\s*\(\s*widths\s*\.\s*{field}\s*\)"
            )
            if not re.search(assignment, prod_code_only):
                violations.append(f"{rel}: {owner} 应使用 widths.{field} 设置宽度类别")

        aliases = re.findall(r"\b(?:let|var)\s+(\w+)\s*=\s*[\w.]+\.traitOverrides\b(?!\s*\.)", prod_code_only)
        receivers = "|".join([r"\.\s*traitOverrides", *map(re.escape, aliases)])
        if re.search(rf"(?:{receivers})\s*\.\s*horizontalSizeClass\b(?!\s*=(?!=))", prod_code_only):
            violations.append(f"{rel}: 禁止读取可能未设置的宽度覆盖值，UIKit 会在冷启动时抛出异常")

    violations.extend(check_pagination_entries(rel, prod_code_only))
    if (
        rel.startswith("Chogumi/Features/")
        and rel not in SCROLL_FREE_LONG_PRESS_ALLOWLIST
        and RAW_FEATURE_LONG_PRESS_RE.search(prod_code_only)
    ):
        violations.append(
            f"{rel}: raw long-press gesture in scrollable feature view is forbidden; reuse `.chogumiScrollSafeLongPress(` so right-edge UIScrollView scrollbar scrubbing and active scrolling never misfire"
        )

    if rel.endswith(".swift"):
        violations.extend(check_confirmation_dialog_anchoring(rel, prod_code_only))
        violations.extend(check_safe_area_geometry_probe_order(rel, prod_code_only))

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []
    checked_rels: set[str] = set()
    required_entries = {f"Chogumi/Features/{rel}" for rel in PAGINATION_ENTRIES}
    for rel in sorted(set(REQUIRED_TOKENS_BY_FILE) | set(FORBIDDEN_PATTERNS_BY_FILE) | required_entries):
        checked_rels.add(rel)
        path = repo_root / rel
        if not path.exists():
            violations.append(f"{rel}: required contract file is missing")
            continue
        violations.extend(check_file_content(rel, path.read_text(encoding="utf-8")))

    # Scan all UI Swift files across App, Widgets, and ChogumiUI for shared-primitive & dialog-anchor contracts
    for path in swift_files(
        repo_root / "Chogumi",
        repo_root / "ChogumiWidgets",
        repo_root / "Packages" / "ChogumiKit" / "Sources" / "ChogumiUI",
    ):
        rel = rel_path(path, repo_root)
        if rel in checked_rels:
            continue
        checked_rels.add(rel)
        violations.extend(check_file_content(rel, path.read_text(encoding="utf-8")))

    info_plist_path = repo_root / "Chogumi" / "Info.plist"
    if not info_plist_path.exists():
        violations.append("Chogumi/Info.plist: missing required Info.plist")
    else:
        info_plist_text = info_plist_path.read_text(encoding="utf-8")
        if "<key>NSPhotoLibraryAddUsageDescription</key>" not in info_plist_text:
            violations.append(
                "Chogumi/Info.plist: missing `NSPhotoLibraryAddUsageDescription` required by `PHPhotoLibrary.requestAuthorization(for: .addOnly)` in `ChogumiImageViewerController`"
            )

    return violations


def main() -> int:
    return format_violations("shared_primitives", run())


if __name__ == "__main__":
    sys.exit(main())
