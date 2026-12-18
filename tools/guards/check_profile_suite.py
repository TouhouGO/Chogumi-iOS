"""Static contract guards for User Profile (Scheme B Hardware Backplate) and Shared Archives."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from tools.guards.sources import (
    REPO_ROOT,
    format_violations,
    mask_swift,
    strip_debug_blocks,
)

REQUIRED_TOKENS_BY_FILE: dict[str, list[tuple[str, str]]] = {
    "Packages/ChogumiKit/Sources/ChogumiModel/UserModels.swift": [
        ("public enum UserReportReason:", "server-facing report reason values must live in ChogumiModel, not ChogumiUI"),
        ("reason: UserReportReason", "UserModeration.report must accept typed UserReportReason instead of unchecked Int"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiModel/CareerStatisticsModels.swift": [
        ("public enum CareerPersonaTrait:", "career persona classification traits must live in ChogumiModel, not ChogumiUI"),
        ("public struct CareerPortrait:", "career portrait derivation and thresholds must live in ChogumiModel, not ChogumiUI"),
        ("public static func classifyPersona(", "newcomer threshold and rating-verdict persona classification must live in ChogumiModel"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/AmbientCoverPalette.swift": [
        ("public struct ChogumiProfileAmbientBackdrop", "expanded upper-half profile ambient wash must live in shared AmbientCoverPalette.swift"),
        ("public func profileGlowPrimary(", "profile ambient primary tint must derive from CoverAmbientPalette"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/SubjectPoster.swift": [
        ("UserCollectionListRowPresentation.project(", "长按预览须复用收藏列表的标题、评分、时间、标签与短评处理"),
        ("public struct SubjectCollectionCommentPreview:", "native context-menu short-comment preview model must live in shared SubjectPoster.swift"),
        ("public struct SubjectCollectionCommentPreviewCard: View", "100% opaque native context-menu short-comment preview card must live in shared SubjectPoster.swift"),
        ("commentPreview: SubjectCollectionCommentPreview? = nil", "subjectPosterContextMenu must accept optional commentPreview (nil keeps in-place opaque poster lift)"),
        (".background(ChogumiColors.elevated)", "SubjectCollectionCommentPreviewCard must render a 100% opaque elevated surface with zero transparent pixels"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/ProfilePresentation.swift": [
        ("public enum ProfileShortcutKind", "Scheme B profile shortcut definitions must live in ProfilePresentation.swift"),
        ("public enum CareerCardPresentation", "career card portrait projection must live in ProfilePresentation.swift"),
        ("public enum CareerCollageLayout", "3:4 career collage layout algorithm must live in ProfilePresentation.swift"),
        ("public nonisolated func groupUserTimelineByDay", "day-grouped user timeline projection must live in ProfilePresentation.swift"),
        ("public enum UserCollectionsViewMode:", "UserCollections grid/list view mode SSOT must live in ProfilePresentation.swift"),
        ("public struct UserCollectionListRowPresentation:", "UserCollections Option 3 editorial list row projection must live in ProfilePresentation.swift"),
        ("collectionListPosterSize = CGSize(width: 56, height: 75)", "UserCollections Option 3 editorial list poster must be locked to 56x75pt"),
        ("public struct UserCollectionCommentMeasurement:", "UserCollections editorial list comment truncation must carry rendered geometry measurements"),
        ("func showsCommentFoldToggle(", "UserCollections editorial list comment fold toggle must evaluate measured geometry"),
        ("CollapsibleTextBlock.isTruncatable(", "UserCollections editorial list comment fold toggle must delegate to CollapsibleTextBlock.isTruncatable"),
    ],
    "Chogumi/Features/Shared/CollectionEditSheet.swift": [
        ("commentPreview: SubjectCollectionCommentPreview? = nil", "subjectCollectionContextMenu must forward optional commentPreview to subjectPosterContextMenu"),
    ],
    "Chogumi/Features/Profile/UserProfileScreen.swift": [
        ("ChogumiProfileAmbientBackdrop(", "UserProfileScreen must wrap upper half and Liquid Glass tiles with expanded ChogumiProfileAmbientBackdrop"),
        ("MonoCircularAvatarView(", "UserProfileScreen centered avatar must reuse MonoCircularAvatarView"),
        ("GlassEffectContainer(", "Scheme B shortcut tiles must be coordinated via GlassEffectContainer"),
        (".glassEffect(.regular.interactive()", "Scheme B shortcut tiles must use native interactive Liquid Glass"),
        ("ConcentricRectangle(", "Career monolith must use iOS 26 ConcentricRectangle matching physical bezel curvature"),
        ("CareerCollageLayout.", "Career monolith collage must use CareerCollageLayout"),
        ("SubjectPoster(", "Career monolith collage tiles must reuse shared SubjectPoster primitive"),
        ("requestRemoveFriend()", "UserProfileScreen unfriend action must route through LoginGate-wrapped requestRemoveFriend()"),
        ("requestBlockUser()", "UserProfileScreen block action must route through LoginGate-wrapped requestBlockUser()"),
        ("makeLoginGate()", "UserProfileScreen direct-message action must route through shared LoginGate"),
        ("ToolbarItemGroup(placement: .topBarTrailing)", "UserProfileScreen other-user social actions must be grouped in top-right Liquid Glass ToolbarItemGroup"),
        ("ToolbarSpacer(.fixed, placement: .topBarTrailing)", "UserProfileScreen other-user social capsule must be split from the more menu via ToolbarSpacer(.fixed)"),
        ("person.badge.plus", "UserProfileScreen unfriended toolbar icon must use pure semantic SF Symbol person.badge.plus"),
        ("person.fill.checkmark", "UserProfileScreen friended toolbar icon must use filled semantic SF Symbol person.fill.checkmark"),
    ],
    "Chogumi/Features/Profile/UserProfileViewModel.swift": [
        ("editOpeningGeneration", "UserProfileViewModel must scope editable-profile baseline loads to the active sheet opening generation"),
        ("editInitiatingSession", "UserProfileViewModel must capture and verify initiating AccountSession across profile edits and invalidate on session change"),
        ("expectedSession:", "UserProfileViewModel must pass expectedSession into cross-async profile/report writes"),
        ("handleEditSheetDismissed", "UserProfileViewModel must cancel/invalidate in-flight edit loads when the edit sheet dismisses"),
        ("requestRemoveFriend()", "UserProfileViewModel must gate friendship removal through LoginGate"),
        ("requestBlockUser()", "UserProfileViewModel must gate blocklist confirmation through LoginGate"),
        ("syncAllUserCollections(", "UserProfileViewModel must sync complete own collections before publishing career statistics"),
        ("hasCompletedFullSync()", "UserProfileViewModel must guard reactive career recomputations behind confirmed full sync"),
        ("careerRecomputeTask", "UserProfileViewModel must isolate local career recomputations from the active full-sync task"),
        ("refresh: forceRefreshCovers", "UserProfileViewModel must bypass cached other-user collection buckets on explicit profile refresh"),
    ],
    "Chogumi/Features/Profile/UserProfileSheetsView.swift": [
        (".failureNoticeHost(model.editNotices)", "profile editing must present save failures inside the active sheet"),
        (".task(id: selectedPhotoItem)", "UserProfileEditSheet must bind avatar loading to .task(id: selectedPhotoItem) so newer photo picks cancel stale loads"),
        ("photoLoadGeneration", "UserProfileEditSheet must reject stale avatar photo completions via selection generation"),
        ("isLoadingSelectedPhoto", "UserProfileEditSheet must block Save while an avatar photo is still loading"),
    ],
    "Chogumi/Features/Profile/UserCollectionsScreen.swift": [
        ("ownPartitionMemo", "UserCollectionsViewModel must cache own partitions in `ownPartitionMemo` for synchronous 0ms status/domain switches"),
        ("observeLocalChanges()", "UserCollectionsViewModel must subscribe to local collection store writes to refresh own-collection grid immediately"),
        ("loadOwnerCounts(refresh: true)", "UserCollectionsViewModel must explicitly refresh owner counts on pull-to-refresh and confirmed local writes"),
        ("observeCollectionChanges()", "UserCollectionsViewModel must subscribe to confirmed mono collection changes for own character/person domains"),
        (".advance(to:", "UserCollectionsViewModel own-collection loads must advance via Load.advance(to:) to preserve loaded content during refresh/failures"),
        (".hiddenFailure(of:", "UserCollectionsViewModel must surface hidden refresh failures via failureNotices"),
        ("Pager<", "UserCollectionsViewModel paged domains must use the shared Pager primitive"),
        ("SubjectPoster(", "UserCollectionsScreen must reuse SubjectPoster"),
        ("ChogumiCoverBadgeOverlay(", "UserCollectionsScreen must reuse ChogumiCoverBadgeOverlay"),
        ("ChogumiCoverScoreBadge(", "UserCollectionsScreen public cover scores must be compile-time gated by ChogumiCoverScoreBadge"),
        (".chogumiCardZoomPosterAnchor(", "UserCollectionsScreen posters must anchor matchedTransitionSource on the opaque SubjectPoster"),
        (".chogumiCardZoomTouchScope(", "UserCollectionsScreen cards must attach chogumiCardZoomTouchScope outside the poster and title buttons"),
        (".subjectCollectionContextMenu(", "UserCollectionsScreen posters must attach shared subjectCollectionContextMenu"),
        ("commentPreview:", "UserCollectionsScreen grid and list posters must wire commentPreview into subjectCollectionContextMenu"),
        ("UserCollectionsViewMode", "UserCollectionsScreen must support native grid/list switching via UserCollectionsViewMode"),
        ("UserCollectionListRowPresentation", "UserCollectionsScreen list rows must derive content from UserCollectionListRowPresentation"),
        ("commentExpansion.reconcile(with: items)", "本人收藏快照更新时须清理旧短评的展开态"),
        ("commentExpansion.reconcile(with: otherCollections.items)", "他人收藏分页更新时须清理旧短评的展开态"),
        ("UserCollectionCommentMeasurement(", "UserCollectionsScreen list comments must capture rendered geometry measurements via UserCollectionCommentMeasurement"),
        ("showsCommentFoldToggle(", "UserCollectionsScreen list comments must decide expand/collapse visibility via showsCommentFoldToggle"),
        (".onGeometryChange(", "UserCollectionsScreen list comments must measure rendered text height via .onGeometryChange instead of fixed char-count heuristics"),
        ("ProfileLayoutMetrics.collectionListPosterSize", "UserCollectionsScreen list rows must use 56x75pt ProfileLayoutMetrics.collectionListPosterSize"),
        ("ToolbarItemGroup(placement: .topBarTrailing)", "UserCollectionsScreen subject domains must expose native top-right layout toggle and options menu"),
        ('"列表显示短评"', "UserCollectionsScreen options menu must expose synced 列表显示短评 toggle"),
        ("container.selectShowListComments(", "UserCollectionsScreen options menu must update shared showListComments synchronously"),
        ("ProfileMonoCollectionsGrid(", "Collection mono tabs must mount the shared character and person grid"),
        ("PageStateScrollStage(", "UserCollectionsScreen empty and failed states must render inside shared PageStateScrollStage"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "UserCollectionsScreen must enable soft top scroll edge feathering"),
        ("PartitionStageKey(", "UserCollectionsScreen must key domainContent by composite PartitionStageKey(domain:status:) to isolate scroll offset across status/domain switches"),
        ("ChogumiTransitionPolicy.inPlaceFadeTransition", "UserCollectionsScreen partition switches must crossfade via zero-scale ChogumiTransitionPolicy.inPlaceFadeTransition"),
        ("ChogumiMotion.stageCrossfade", "UserCollectionsScreen partition stage switches must animate with ChogumiMotion.stageCrossfade"),
        ("ChogumiMotion.tapPlace", "UserCollectionsScreen local collection edits/removals must animate neighbor reflow with ChogumiMotion.tapPlace"),
        (".contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))", "UserCollectionsScreen domain menu icon must gate .symbolEffect(.replace) with reduceMotion"),
    ],
    "Chogumi/Features/Profile/UserTimelineScreen.swift": [
        ("TimelineViewModel(", "UserTimelineScreen must reuse TimelineViewModel in user scope"),
        ("TimelineEntryBodyView(", "UserTimelineScreen must reuse PR #43 TimelineEntryBodyView"),
        ("TimelineDetailSheetView(", "UserTimelineScreen must reuse TimelineDetailSheetView"),
        ("groupUserTimelineByDay(", "UserTimelineScreen must group merged entries by calendar day"),
        ("ChogumiFeatheredDivider(", "UserTimelineScreen must separate rows with ChogumiFeatheredDivider"),
        ("PageStateScrollStage(", "UserTimelineScreen empty and failed states must render inside shared PageStateScrollStage"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "UserTimelineScreen must enable soft top scroll edge feathering"),
    ],
    "Chogumi/Features/Profile/UserArchivesScreens.swift": [
        ("Pager<", "All archive screen view models must use the shared Pager primitive to invalidate stale pages on refresh"),
        ("func handleSessionChange(userKey", "All archive view models must clear pagers and viewer-scoped lists on session or userKey change"),
        (".onChange(of: container.accountSession)", "Archive screens must resume unsettled pagination when the same account renews its session"),
        ("ChogumiPagedListPage(", "Ordinary archive lists must inherit shared empty and failed states"),
        ("staleSegments", "UserIndexesViewModel must invalidate inactive shown segments on confirmed index writes"),
        ("friendsChanges()", "UserFriendsViewModel must observe confirmed friend set changes to reconcile own following membership"),
        ("ProfileMonoCollectionsGrid(", "Standalone mono archives must mount the same character and person grid"),
        ("UserCollectionsViewModel(", "Standalone mono archives must use the shared collection model"),
        ("placement: .principal", "UserIndexesScreen, UserMonoCollectionsScreen, and UserFriendsScreen must place binary switchers in navigation bar .principal"),
        (".pickerStyle(.segmented)", "Archive binary switchers must use native iOS 26 segmented Picker in navigation bar"),
        (".chogumiNavigationSegmentedPicker(width:", "Archive .principal segmented Picker must apply shared .chogumiNavigationSegmentedPicker(width:) so its top specular rim stays inside UINavigationBar's 44pt bounds during interactive swipe-back"),
        (".sharedBackgroundVisibility(.hidden)", "Archive .principal segmented Picker must hide shared toolbar glass wrapper"),
        ("@Environment(\\.accessibilityReduceMotion)", "Archive segmented Picker screens must respect accessibilityReduceMotion"),
        ("ChogumiMotion.resolved(ChogumiMotion.indicator", "Archive segmented Picker selection must animate via ChogumiMotion.indicator respecting reduceMotion"),
        ("ChogumiEditorialCornerRow(", "UserIndexesScreen rows must reuse ChogumiEditorialCornerRow"),
        ("ChogumiPostReplyCountLabel(", "UserBlogsScreen rows must reuse ChogumiPostReplyCountLabel"),
        ("ChogumiPersonGridItem(", "UserFriendsScreen must reuse ChogumiPersonGridItem"),
        ("ChogumiFeatheredDivider(", "UserIndexesScreen and UserBlogsScreen must use ChogumiFeatheredDivider"),
        ("IndexEditorSheet(", "UserIndexesScreen create-index flow must reuse shared IndexEditorSheet"),
    ],
    "Chogumi/Features/Profile/ProfileMonoCollectionsGrid.swift": [
        ("ChogumiPersonGridItem(", "Both mono collection entries must use the shared portrait cards"),
        ("list.isConfirmedEmpty", "Sparse mono collection pages must retain their pagination entry"),
        ("model.loadMore(for:", "Pagination must target the same domain as its visible grid"),
        ("ChogumiMotion.tapPlace", "Local removals must reflow both mono collection grids consistently"),
    ],
    "Chogumi/Navigation/AppDestinationRegistry.swift": [
        ("UserProfileScreen(", "AppDestinationRegistry must wire .user to UserProfileScreen"),
        ("UserCollectionsScreen(", "AppDestinationRegistry must wire .userCollections to UserCollectionsScreen"),
        ("UserTimelineScreen(", "AppDestinationRegistry must wire .userTimeline to UserTimelineScreen"),
        ("UserFriendsScreen(", "AppDestinationRegistry must wire .userFriends to UserFriendsScreen"),
        ("UserBlogsScreen(", "AppDestinationRegistry must wire .userBlogs and .userArchives(.blogs) to UserBlogsScreen"),
        ("UserIndexesScreen(", "AppDestinationRegistry must wire .userIndexes and .userArchives(.catalogs) to UserIndexesScreen"),
        ("UserMonoCollectionsScreen(", "AppDestinationRegistry must wire .userMonoCollections and .userArchives(.characters) to UserMonoCollectionsScreen"),
        (".id(archiveViewId)", "AppDestinationRegistry .userArchives must bind view identity to account and userKey so switching accounts resets @State models"),
    ],
}

FORBIDDEN_PATTERNS_BY_FILE: dict[str, list[tuple[re.Pattern[str], str]]] = {
    "Packages/ChogumiKit/Sources/ChogumiUI/ProfilePresentation.swift": [
        (re.compile(r"\benum\s+UserReportReason\b"), "UserReportReason domain enum must live in ChogumiModel; keep only label extensions in ChogumiUI"),
        (re.compile(r"\benum\s+CareerPersonaTrait\b"), "CareerPersonaTrait domain enum must live in ChogumiModel; keep only label extensions in ChogumiUI"),
        (re.compile(r"\benum\s+TasteLean\b"), "TasteLean domain derivation must live in ChogumiModel"),
        (re.compile(r"\bstruct\s+CareerPortrait\b"), "CareerPortrait domain derivation must live in ChogumiModel"),
        (re.compile(r"\bfunc\s+resolvedCount\b"), "ProfileShortcutKind must not retain unused profile-tile resolvedCount helper"),
        (re.compile(r"\bneedsCommentFold\b"), "UserCollectionListRowPresentation must not use fixed char-count needsCommentFold heuristics (use measured geometry via CollapsibleTextBlock.isTruncatable)"),
        (re.compile(r"\bcollectionListCommentUnitsPerLine\b"), "ProfileLayoutMetrics must not hardcode collectionListCommentUnitsPerLine char-count heuristics"),
    ],
    "Chogumi/Features/Profile/UserProfileScreen.swift": [
        (re.compile(r"\bChogumiUnderlineTabStrip\b"), "UserProfileScreen uses Scheme B non-tab hardware backplate, never inline underline tabs"),
        (re.compile(r"\bWheelCapsulePicker\b"), "UserProfileScreen uses Scheme B clean centered top bar, never WheelCapsulePicker"),
        (re.compile(r"\.safeAreaBar\(\s*edge\s*:\s*\.bottom\b"), "UserProfileScreen must not add bottom safeAreaBar curtain"),
        (re.compile(r"\botherSocialActionsStrip\b"), "UserProfileScreen must not place a social action strip between shortcut tiles and the Career monolith"),
        (re.compile(r"\.buttonStyle\(\s*\.glassProminent\s*\)"), "UserProfileScreen must not render prominent CTA pills over the avatar ambient wash"),
        (re.compile(r"\bshortcutCount\b"), "UserProfileScreen shortcut tiles must show icon + text only without numeric counts"),
        (re.compile(r"\bcompactCountText\b"), "UserProfileScreen shortcut tiles must show icon + text only without numeric count formatting"),
        (re.compile(r"\.numericBadge\b"), "UserProfileScreen shortcut tiles must not render numeric badge counts"),
    ],
    "Chogumi/Features/Profile/UserProfileViewModel.swift": [
        (re.compile(r"\bfunc\s+shortcutCount\b"), "UserProfileViewModel must not expose profile shortcut tile counts (shortcut tiles are icon + text only)"),
    ],
    "Chogumi/Features/Shared/CollectionEditSheet.swift": [
        (
            re.compile(r'"查看短评"'),
            "subjectCollectionContextMenu must not add an extra 查看短评 menu item; native contextMenu preview card surfaces short comments directly",
        ),
    ],
    "Chogumi/Features/Profile/UserCollectionsScreen.swift": [
        (
            re.compile(r"\.chogumiCardZoomSource\s*\("),
            "UserCollectionsScreen transparent-title poster cells must split into inner .chogumiCardZoomPosterAnchor and outer .chogumiCardZoomTouchScope instead of .chogumiCardZoomSource",
        ),
        (
            re.compile(r"\bChogumiTactileKeyButtonStyle\b"),
            "UserCollectionsScreen poster cells must use .buttonStyle(.plain) instead of ChogumiTactileKeyButtonStyle so press scaling never interferes with card zoom or context menu lifting",
        ),
        (
            re.compile(r'"查看短评"'),
            "UserCollectionsScreen must not add a 查看短评 menu action; native contextMenu preview renders short comments directly",
        ),
    ],
    "Chogumi/Features/Profile/UserArchivesScreens.swift": [
        (re.compile(r"\bUserMonoCollectionsViewModel\b"), "Use the shared UserCollectionsViewModel for standalone archives"),
        (re.compile(r"\bChogumiBinarySlidingSwitch\b"), "Archive binary switchers must live in nav bar .principal segmented Picker instead of floating below nav bar"),
        (re.compile(r"\.toolbar\(\s*removing\s*:\s*\.title\s*\)"), "Archive screens with .principal segmented Picker must never add .toolbar(removing: .title)"),
    ],
}


ARCHIVE_SEGMENTED_SCREENS: tuple[str, ...] = (
    "UserIndexesScreen",
    "UserMonoCollectionsScreen",
    "UserFriendsScreen",
)


def _extract_brace_block(text: str, open_idx: int) -> str:
    depth = 0
    for idx in range(open_idx, len(text)):
        ch = text[idx]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return text[open_idx : idx + 1]
    return text[open_idx:]


def _check_archive_segmented_toolbar_stability(rel: str, prod_code: str) -> list[str]:
    """Ensure all 3 segmented archive screens keep stable toolbar identity & animated selection."""
    violations: list[str] = []
    for screen in ARCHIVE_SEGMENTED_SCREENS:
        struct_match = re.search(rf"\bstruct\s+{screen}\s*:\s*View\s*\{{", prod_code)
        if not struct_match:
            violations.append(f"{rel}: missing `struct {screen}: View`")
            continue
        struct_block = _extract_brace_block(prod_code, struct_match.end() - 1)
        stage_key = "model.selectedDomain" if screen == "UserMonoCollectionsScreen" else "model.segment"
        selection = "segment" if screen == "UserMonoCollectionsScreen" else "$model.segment"

        if "@Environment(\\.accessibilityReduceMotion)" not in struct_block:
            violations.append(
                f"{rel}: `{screen}` must read `@Environment(\\.accessibilityReduceMotion)` for segmented selection animation"
            )

        body_match = re.search(r"\bvar\s+body\s*:\s*some\s+View\s*\{", struct_block)
        if not body_match:
            violations.append(f"{rel}: `{screen}` is missing `var body: some View`")
            continue
        body_block = _extract_brace_block(struct_block, body_match.end() - 1)

        zstack_match = re.search(r"\bZStack\s*\{", body_block)
        if not zstack_match:
            violations.append(
                f"{rel}: `{screen}.body` must wrap conditional content in a stable `ZStack {{ ... }}` before `.toolbar` so `UISegmentedControl` is not torn down on segment/state changes"
            )
        else:
            zstack_block = _extract_brace_block(body_block, zstack_match.end() - 1)
            if not re.search(rf"\.id\s*\(\s*{re.escape(stage_key)}\s*\)", zstack_block):
                violations.append(
                    f"{rel}: `{screen}.body` `ZStack` content must attach `.id({stage_key})` to isolate scroll offset and drive segment crossfades"
                )
            if "ChogumiTransitionPolicy.inPlaceFadeTransition" not in zstack_block:
                violations.append(
                    f"{rel}: `{screen}.body` `ZStack` content must attach `.transition(ChogumiTransitionPolicy.inPlaceFadeTransition)`"
                )
            if not re.search(
                rf"\.animation\s*\(\s*ChogumiMotion\.resolved\s*\(\s*ChogumiMotion\.(?:stageCrossfade|episodeSurfaceCrossfade)\s*,\s*reducedMotion\s*:[^)]*\)\s*,\s*value\s*:\s*{re.escape(stage_key)}\s*\)",
                body_block,
            ):
                violations.append(
                    f"{rel}: `{screen}.body` `ZStack` must animate segment switches via `ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: ...)` on `value: {stage_key}`"
                )
        if re.search(r"\b(?:bodyContent|contentBody\s*\([^)]*\))\s*\n\s*\.(?:navigationTitle|toolbar)\b", body_block):
            violations.append(
                f"{rel}: `{screen}.body` must not attach `.toolbar`/`.navigationTitle` directly to conditional `bodyContent`/`contentBody` without a `ZStack` wrapper"
            )

        principal_match = re.search(r"\bToolbarItem\s*\(\s*placement\s*:\s*\.principal\s*\)\s*\{", body_block)
        if not principal_match:
            violations.append(f"{rel}: `{screen}` is missing `ToolbarItem(placement: .principal)`")
            continue
        principal_block = _extract_brace_block(body_block, principal_match.end() - 1)
        after_principal = body_block[principal_match.end() - 1 + len(principal_block) :]
        if not re.match(r"\s*\.sharedBackgroundVisibility\s*\(\s*\.hidden\s*\)", after_principal):
            violations.append(
                f"{rel}: `{screen}` `ToolbarItem(placement: .principal)` must apply `.sharedBackgroundVisibility(.hidden)`"
            )
        if not re.search(
            rf"selection\s*:\s*{re.escape(selection)}\.animation\s*\(\s*ChogumiMotion\.resolved\s*\(\s*ChogumiMotion\.indicator\s*,\s*reducedMotion\s*:",
            principal_block,
        ):
            violations.append(
                f"{rel}: `{screen}` segmented `Picker` selection must animate via `{selection}.animation(ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: ...))`"
            )
        if ".chogumiNavigationSegmentedPicker(width:" not in principal_block:
            violations.append(
                f"{rel}: `{screen}` `ToolbarItem(placement: .principal)` segmented `Picker` must apply `.chogumiNavigationSegmentedPicker(width:)` to prevent top specular rim clipping during interactive pop"
            )
    return violations


def _check_collections_stage_continuity(rel: str, code_only: str) -> list[str]:
    """Ensure UserCollectionsScreen keys its partition ZStack with PartitionStageKey + inPlaceFadeTransition."""
    violations: list[str] = []
    if not re.search(r"\bstruct\s+PartitionStageKey\s*:\s*[^{]*\bHashable\b", code_only):
        violations.append(
            f"{rel}: missing `struct PartitionStageKey: Hashable` composite stage key for domain/status transitions"
        )

    screen_match = re.search(r"\bstruct\s+UserCollectionsScreen\s*:\s*View\s*\{", code_only)
    if not screen_match:
        violations.append(f"{rel}: missing `struct UserCollectionsScreen: View`")
        return violations

    screen_block = _extract_brace_block(code_only, screen_match.end() - 1)
    if "@Environment(\\.accessibilityReduceMotion)" not in screen_block:
        violations.append(
            f"{rel}: `UserCollectionsScreen` must read `@Environment(\\.accessibilityReduceMotion)`"
        )

    body_match = re.search(r"\bvar\s+body\s*:\s*some\s+View\s*\{", screen_block)
    if not body_match:
        violations.append(f"{rel}: `UserCollectionsScreen` is missing `var body: some View`")
        return violations

    body_block = _extract_brace_block(screen_block, body_match.end() - 1)
    zstack_matches = list(re.finditer(r"\bZStack(?:\s*\([^)]*\))?\s*\{", body_block))
    stage_zstack_block: str | None = None
    for zm in zstack_matches:
        candidate = _extract_brace_block(body_block, zm.end() - 1)
        if re.search(r"\bdomainContent\b", candidate):
            stage_zstack_block = candidate
            break

    if stage_zstack_block is None:
        violations.append(
            f"{rel}: `UserCollectionsScreen.body` must wrap `domainContent` inside a `ZStack` stage container"
        )
    else:
        if not re.search(r"\bdomainContent\b\s*\.id\s*\(\s*stageKey\s*\)", stage_zstack_block):
            violations.append(
                f"{rel}: `UserCollectionsScreen.body` `domainContent` inside `ZStack` must chain `.id(stageKey)` directly"
            )
        if "ChogumiTransitionPolicy.inPlaceFadeTransition" not in stage_zstack_block:
            violations.append(
                f"{rel}: `UserCollectionsScreen.body` `domainContent` inside `ZStack` must attach `.transition(ChogumiTransitionPolicy.inPlaceFadeTransition)`"
            )

    if not re.search(
        r"\.animation\s*\(\s*ChogumiMotion\.resolved\s*\(\s*ChogumiMotion\.stageCrossfade\s*,\s*reducedMotion\s*:",
        body_block,
    ):
        violations.append(
            f"{rel}: `UserCollectionsScreen.body` must animate partition stage switches via `ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: ...)`"
        )

    return violations


def check_file_content(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_code = mask_swift(strip_debug_blocks(text), keep_strings=True)
    code_only = mask_swift(strip_debug_blocks(text), keep_strings=False)

    for token, reason in REQUIRED_TOKENS_BY_FILE.get(rel, []):
        if token not in prod_code:
            violations.append(f"{rel}: missing required `{token}` ({reason})")

    for pattern, reason in FORBIDDEN_PATTERNS_BY_FILE.get(rel, []):
        target_code = prod_code if '"' in pattern.pattern else code_only
        if pattern.search(target_code):
            violations.append(f"{rel}: forbidden pattern `{pattern.pattern}` ({reason})")

    if rel == "Chogumi/Features/Profile/UserCollectionsScreen.swift":
        poster_cell_match = re.search(r"\bfunc\s+subjectPosterCell\s*\([^{]*\{", prod_code)
        if poster_cell_match:
            poster_cell_block = _extract_brace_block(prod_code, poster_cell_match.end() - 1)
            for forbidden_badge in ('"text.quote"', '"quote.bubble"', '"quote.opening"'):
                if forbidden_badge in poster_cell_block:
                    violations.append(
                        f"{rel}: `subjectPosterCell` grid must remain 100% pure with zero quote badge ({forbidden_badge})"
                    )

    if rel == "Packages/ChogumiKit/Sources/ChogumiUI/ProfilePresentation.swift":
        shortcut_match = re.search(r"\benum\s+ProfileShortcutKind\b[^{]*\{", code_only)
        if shortcut_match:
            shortcut_block = _extract_brace_block(code_only, shortcut_match.end() - 1)
            if re.search(r"\bfunc\s+count\s*\(", shortcut_block):
                violations.append(
                    f"{rel}: `ProfileShortcutKind` must not retain dead `count(in:)` helper (neither UserProfileScreen nor PersonalSidebarView shows archive counts)"
                )

    if rel == "Chogumi/Features/Profile/UserCollectionsScreen.swift":
        violations.extend(_check_collections_stage_continuity(rel, code_only))

    if rel == "Chogumi/Features/Profile/UserArchivesScreens.swift":
        violations.extend(_check_archive_segmented_toolbar_stability(rel, code_only))

    if rel == "Chogumi/Features/Profile/UserProfileScreen.swift":
        tile_idx = prod_code.find("func shortcutTile(")
        if tile_idx == -1:
            violations.append(
                f"{rel}: missing `func shortcutTile(` "
                "(UserProfileScreen must render icon + text profile shortcut tiles)"
            )
        else:
            next_section = re.search(r"\n    (?:private |// MARK:)", prod_code[tile_idx + 1 :])
            tile_body = (
                prod_code[tile_idx : tile_idx + 1 + next_section.start()]
                if next_section
                else prod_code[tile_idx:]
            )
            if (
                "Image(systemName: kind.systemImage)" not in tile_body
                or "Text(verbatim: kind.title)" not in tile_body
            ):
                violations.append(
                    f"{rel}: `shortcutTile(_:)` must render icon (`kind.systemImage`) and text (`kind.title`)"
                )
            if ".count(" in tile_body:
                violations.append(
                    f"{rel}: `shortcutTile(_:)` must not render numeric counts (icon + text only)"
                )

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []
    targets = sorted(set(REQUIRED_TOKENS_BY_FILE) | set(FORBIDDEN_PATTERNS_BY_FILE))
    for rel in targets:
        path = repo_root / rel
        if not path.exists():
            violations.append(f"{rel}: required profile suite contract file is missing")
            continue
        violations.extend(check_file_content(rel, path.read_text(encoding="utf-8")))
    return violations


def main() -> int:
    return format_violations("profile_suite", run())


if __name__ == "__main__":
    sys.exit(main())
