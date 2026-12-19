"""Static contract guards for the Circle & Community suite (Circle, Timeline, Group, AllGroups, MyTopics, Turnstile)."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from tools.guards.sources import (
    REPO_ROOT,
    format_violations,
    mask_swift,
    strip_debug_blocks,
    swift_call_arguments,
)

REQUIRED_TOKENS_BY_FILE: dict[str, list[tuple[str, str]]] = {
    "Packages/ChogumiKit/Sources/ChogumiUI/AmbientCoverPalette.swift": [
        ("public struct CoverAmbientPalette", "shared cover/icon ambient color extraction algorithm must be decoupled into AmbientCoverPalette.swift"),
        ("public final class CoverAmbientPaletteCache", "shared ambient palette cache must live in AmbientCoverPalette.swift"),
        ("public struct ChogumiAmbientTopWashView", "shared y=0 viewport ambient top wash view must live in AmbientCoverPalette.swift"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/TextAndDateFormatting.swift": [
        ("if dayDiff == 1", "relativeTimeText must map dayDiff == 1 to yesterday matching Android RelativeTime.kt"),
        ('"昨天"', "relativeTimeText must return '昨天' for yesterday"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/CommunityPresentation.swift": [
        ("public struct ChogumiGroupIconView", "shared continuous-corner group icon primitive must live in CommunityPresentation.swift"),
        ("CoverAmbientPalette.extractAsync(", "ChogumiGroupIconView must reuse shared CoverAmbientPalette extraction"),
        ("CoverAmbientPaletteCache.shared", "ChogumiGroupIconView must preheat shared CoverAmbientPaletteCache"),
        ("public struct ChogumiUnderlineTabStrip", "shared frameless underline tab strip must live in CommunityPresentation.swift"),
        (".scrollEdgeEffectHidden(true, for: .all)", "ChogumiUnderlineTabStrip horizontal ScrollView must hide scroll edge effects so iOS 26 nav bar never draws a partial white backdrop"),
        ("public struct ChogumiFeatheredDivider", "shared feathered gradient hairline divider must live in CommunityPresentation.swift"),
        ("public struct ChogumiOpposingMetaRow", "shared zero-GeometryReader opposing author/source meta row must live in CommunityPresentation.swift"),
        ("public struct ChogumiPostReplyCountLabel", "shared right-edge aligned reply count label (showing 0) must live in CommunityPresentation.swift"),
        ("ChogumiTextFormatting.relativeTimeText(", "CommunityPresentation.projectTopicRow must use minute-level relativeTimeText"),
        ("public enum TurnstileChallengeMessage", "Turnstile main-frame & origin parser must be testable in ChogumiUI"),
        ("widgetFrameWidth", "TurnstileChallengeMessage must expose padded widgetFrameWidth for symmetric WKWebView breathing room"),
        ("widgetFrameHeight", "TurnstileChallengeMessage must expose padded widgetFrameHeight for symmetric WKWebView breathing room"),
        ("width=device-width, initial-scale=1.0, user-scalable=no", "TurnstileChallengeMessage.htmlDocument must use width=device-width viewport so the padded WKWebView renders 1:1 without scaling"),
        ("line-height: 0", "TurnstileChallengeMessage.htmlDocument must zero line-height on #widget to eliminate HTML5 baseline descender space"),
        ("font-size: 0", "TurnstileChallengeMessage.htmlDocument must zero font-size on #widget to eliminate inline baseline space"),
        ("#widget iframe { display: block; }", "TurnstileChallengeMessage.htmlDocument must render #widget iframe as block so the 300x65px card never clips at the top border"),
        ("pin.fill", "ChogumiGroupIconView must use semantic pin.fill badge for pinned groups"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/TimelinePresentation.swift": [
        ("public enum TimelineFeedScope:", "Circle Timeline Friends/All scope policy must live in pure testable TimelineFeedScope"),
        ("public struct TimelineDetailContentPresentation:", "Timeline detail full-body and multi-target projection must live in pure testable TimelineDetailContentPresentation"),
        ("public func mergeConsecutiveTimelineItems", "consecutive single-episode merge pure function must live in TimelinePresentation.swift"),
        ("public func groupConsecutiveTimelineByUser", "consecutive user grouping pure function must live in TimelinePresentation.swift"),
        ("public enum TimelineScanBudget", "400-item scan budget state machine must live in TimelinePresentation.swift"),
        ("public nonisolated static func shouldInvokeLoadMore(", "scan loop loadMore retry gate must live in TimelineScanBudget"),
        ("public struct TimelineDetailState", "optimistic idempotent timeline detail reaction state must live in TimelinePresentation.swift"),
    ],
    "Chogumi/Navigation/AppRouter.swift": [
        ("enum AppTabDetachedAction", "AppRouter must declare detached right-side tab bar action enum"),
        ("case circleCompose", "Circle tab must use detached right-side compose orb action"),
        ("func openCircle(channel: CircleChannel)", "AppRouter must support jumping directly to a specific Circle channel"),
    ],
    "Chogumi/Shell/NativeTabBarController.swift": [
        ("detachedAction: AppTabDetachedAction", "NativeTabBarController must render conditional detached search/compose orb"),
        ("square.and.pencil", "Circle detached tab orb must use semantic square.and.pencil icon"),
        ("requestCircleCompose()", "tapping Circle detached compose orb must trigger AppRouter.requestCircleCompose()"),
    ],
    "Chogumi/Features/Shared/CommentFloorView.swift": [
        ("struct ChogumiReactionPickerGridView", "shared 2-row Bangumi reaction grid must be extracted in CommentFloorView.swift"),
        ("struct CommentFloorReactionsRowView", "shared reaction chips row must be internal for reuse by TimelineDetailSheetView"),
        ("struct CommentSmileyGraphicView", "shared Bangumi smiley graphic renderer must be internal for reuse across Timeline and Floors"),
    ],
    "Chogumi/Features/Shared/TurnstileChallengeSheet.swift": [
        ("webSessionBridge.makeDataStore()", "TurnstileChallengeSheet must obtain WKWebsiteDataStore via WebSessionBridge"),
        ("NetworkConstants.webUserAgent", "TurnstileChallengeSheet must set NetworkConstants.webUserAgent"),
        ("TurnstileChallengeMessage.parse(", "TurnstileChallengeSheet must validate main-frame and origin via TurnstileChallengeMessage.parse"),
        ("contentInsetAdjustmentBehavior = .never", "TurnstileWebWidgetView must disable scrollView automatic safe-area inset adjustment inside modal NavigationStack sheets"),
        ("TurnstileChallengeMessage.widgetFrameWidth", "TurnstileChallengeSheet must size WKWebView with padded TurnstileChallengeMessage.widgetFrameWidth"),
        ("TurnstileChallengeMessage.widgetFrameHeight", "TurnstileChallengeSheet must size WKWebView with padded TurnstileChallengeMessage.widgetFrameHeight"),
    ],
    "Chogumi/Features/Community/CircleScreen.swift": [
        ("WheelCapsulePicker", "CircleScreen must mount centered 3-slot cyclic WheelCapsulePicker"),
        ("onReselectCurrent:", "CircleScreen WheelCapsulePicker must handle re-tapping the active channel to scroll to top / refresh"),
        ("router.rootTabRetapEvent", "CircleScreen must observe router.rootTabRetapEvent to scroll to top / refresh on bottom tab re-tap"),
        ("ChogumiWheelPagerStage", "CircleScreen must mount shared ChogumiWheelPagerStage"),
        ("ChogumiWheelPagerScrollStore", "CircleScreen must keep per-channel scroll memory in ChogumiWheelPagerScrollStore"),
        (".chogumiWheelPagerScrollPosition(", "CircleScreen channels must bind scroll memory via chogumiWheelPagerScrollPosition"),
        ("TimelineFeedView(", "CircleScreen timeline channel must reuse shared TimelineFeedView"),
        ("TimelineFeedScope.shouldHighlightFilterIcon(", "CircleScreen timeline top-left filter icon tint must delegate to TimelineFeedScope.shouldHighlightFilterIcon"),
        ("selectFeedScope(", "CircleScreen timeline top-left Menu must switch between Friends and All-site timeline scopes via selectFeedScope"),
        ("ChogumiGroupIconView", "CircleScreen MyGroupsDock must reuse ChogumiGroupIconView"),
        ("GroupTopicComposerSheet(", "CircleScreen detached compose orb on Groups/Rakuen must open shared GroupTopicComposerSheet"),
        ("line.3.horizontal.decrease", "CircleScreen Timeline & Rakuen filters must live in top-left semantic icon Menu"),
        ("doc.plaintext", "CircleScreen top-right toolbar must mount MyTopics doc.plaintext icon when authenticated"),
        ("navigation.onOpenMyTopics()", "CircleScreen top-right MyTopics button must invoke navigation.onOpenMyTopics()"),
        (".scrollClipDisabled()", "CircleScreen MyGroupsDock horizontal rail must disable clip for pin badge overhang"),
        (".scrollEdgeEffectHidden(true, for: .all)", "CircleScreen MyGroupsDock horizontal rail must hide scroll edge effects"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "CircleScreen channel scrolls must enable soft feathered top blur"),
    ],
    "Chogumi/Features/Community/TimelineFeedView.swift": [
        (".scrollEdgeEffectStyle(.soft, for: .top)", "TimelineFeedView must enable soft feathered top blur"),
        ("ChogumiFeatheredDivider(", "TimelineFeedView must separate frameless author groups with ChogumiFeatheredDivider"),
        ("TimelinePaginationFooter(", "TimelineFeedView must use the shared continuation and retry UI"),
        ("handleStatusComposerDismissed()", "TimelineFeedView status composer sheet must flush drafts on interactive dismissal"),
    ],
    "Chogumi/Features/Community/TimelineStatusComposerSheet.swift": [
        ("dismissStatusComposer()", "TimelineStatusComposerSheet cancel button must flush status drafts via dismissStatusComposer()"),
    ],
    "Chogumi/Features/Profile/UserTimelineScreen.swift": [
        ("TimelinePaginationFooter(", "UserTimelineScreen must use the shared continuation and retry UI"),
        ("handleStatusComposerDismissed()", "UserTimelineScreen status composer sheet must flush drafts on interactive dismissal"),
    ],
    "Chogumi/Features/Shared/TimelinePaginationFooter.swift": [
        ("TimelineScanBudget.defaultBudget", "the shared timeline footer must expose explicit continuation at the scan budget"),
        ("ChogumiPaginationFooter(", "the timeline footer must delegate paging progress and retry to the shared footer"),
    ],
    "Chogumi/Features/Community/TimelineRowView.swift": [
        ("ChogumiFeatheredDivider(", "TimelineRowView must separate multi-item sub-entries and skeleton rows with ChogumiFeatheredDivider"),
        ("TimelineLayoutMetrics.quoteBarWidth", "TimelineRowView subject quotes must render flush-left vertical bar below cover"),
        ("ringColor: ChogumiColors.canvas", "TimelineRowView frameless friend avatar cluster must use canvas ring color"),
        ("StackedAvatarCluster", "TimelineRowView friend-addition shape must reuse StackedAvatarCluster"),
        ("ChogumiGroupIconView", "TimelineRowView group targets must reuse ChogumiGroupIconView"),
        ("CommentSmileyGraphicView", "TimelineRowView inline reaction signals must reuse CommentSmileyGraphicView"),
        ("SubjectPoster", "TimelineRowView subject and strip shapes must reuse SubjectPoster"),
        ("subjectPosterJumpButton(", "TimelineRowView subject rows must isolate subject-jump Button strictly to the cover poster so tapping titles, trailing whitespace, or short quotes opens timeline detail"),
        (".scrollClipDisabled()", "TimelineRowView batch poster strip must disable clip"),
    ],
    "Chogumi/Features/Community/TimelineDetailSheetView.swift": [
        ("TimelineDetailContentPresentation.resolve(", "TimelineDetailSheetView must project full BBCode body and all targets via TimelineDetailContentPresentation.resolve"),
        ("TimelineDetailContentPresentation.targetCommentBBCode(", "TimelineDetailSheetView must render per-target batch collection BBCode comments via TimelineDetailContentPresentation.targetCommentBBCode"),
        ("ChogumiCommentFloorView", "TimelineDetailSheetView replies must reuse ChogumiCommentFloorView"),
        ("CommentFloorReactionsRowView", "TimelineDetailSheetView must reuse CommentFloorReactionsRowView"),
        ("ChogumiReactionPickerGridView", "TimelineDetailSheetView must reuse ChogumiReactionPickerGridView"),
        ("ChogumiReplyThumbDock", "TimelineDetailSheetView must reuse collapsed-by-default ChogumiReplyThumbDock"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "TimelineDetailSheetView must enable soft feathered top blur"),
        (".scrollEdgeEffectHidden(true, for: .bottom)", "TimelineDetailSheetView must hide bottom scroll blur behind thumb dock"),
        (".interactiveDismissDisabled(model.detailReplyComposer.isSending)", "TimelineDetailSheetView must disable interactive dismiss while sending a reply"),
        ("isTurnstilePresented: $model.isDetailReplyTurnstilePresented", "TimelineDetailSheetView replies must present visible TurnstileChallengeSheet inside ChogumiReplyThumbDock composer sheet"),
    ],
    "Chogumi/Features/Community/TimelineViewModel.swift": [
        ("TimelineFeedScope.resolvedScope(", "TimelineViewModel must resolve effective Friends/All scope via TimelineFeedScope.resolvedScope (guests default to .all)"),
        ("TimelineFeedScope.showsFriendBadge(", "TimelineViewModel must derive all-site friend badge visibility via TimelineFeedScope.showsFriendBadge"),
        ("friendsRepository.changes()", "TimelineViewModel must observe FriendsRepository.changes() for all-site friend badges"),
        ("TimelineScanBudget.shouldInvokeLoadMore(", "TimelineViewModel scan loop must use TimelineScanBudget.shouldInvokeLoadMore so explicit retries clear loadMoreError"),
        ("detailSessionGeneration", "TimelineViewModel must isolate async detail reply and reaction completions via detailSessionGeneration"),
        ("statusDraftGate.restore(result)", "Use statusDraftGate.restore(result) to prevent failed draft reads from enabling writes"),
        ("replyDraftGate.reset()", "TimelineViewModel must reset replyDraftGate after targeted reply submit before restoring main draft"),
        ("replyDraftGate.restore(result)", "Use replyDraftGate.restore(result) to prevent failed draft reads from enabling writes"),
        ("restoreReplyDraft(", "TimelineViewModel must restore the main direct-reply draft after targeted reply submit"),
        ("DraftRepository.timelineReplyDraftKey(", "TimelineViewModel must key reply drafts by per-postId DraftRepository.timelineReplyDraftKey"),
        ("func dismissStatusComposer()", "TimelineViewModel must flush status drafts when cancelling the status composer"),
        ("func handleStatusComposerDismissed()", "TimelineViewModel must flush status drafts when the status composer sheet dismisses"),
        ("owner.session.sessionState == self.container.sessionState", "TimelineViewModel must verify bound owner session matches container.sessionState before restoring drafts"),
    ],
    "Chogumi/Features/Community/GroupTopicComposerSheet.swift": [
        ("struct GroupTopicComposerSheet", "shared group topic composer must be decoupled in GroupTopicComposerSheet.swift"),
        ("TurnstileChallengeSheet", "GroupTopicComposerSheet must complete visible TurnstileChallengeSheet"),
        ("draftGate.restore(result)", "Use draftGate.restore(result) to prevent failed draft reads from enabling writes"),
        ("ReaderDraftPersistenceGate", "GroupTopicComposerSheet must serialize draft persistence via ReaderDraftPersistenceGate"),
        ("openSelectable(", "GroupTopicComposerSheet must support selecting a target joined group from CircleScreen"),
        ("mayHaveReachedServer", "GroupTopicComposerSheet must reconcile caller feeds on ambiguous publish failures"),
        ("groupsLoadFailure", "GroupTopicComposerSheet must distinguish joined-groups load failure from confirmed-empty membership"),
        ("GroupTopicTargetPickerPolicy.", "GroupTopicComposerSheet must delegate group picker transitions and filtering to shared GroupTopicTargetPickerPolicy"),
        ("isGroupPickerPresented", "GroupTopicComposerSheet must drive target group selection via in-sheet modal state"),
        ("GroupTopicTargetPickerSheet(", "GroupTopicComposerSheet must present target group selection directly over the composer sheet"),
        ("ownerGeneration", "GroupTopicComposerModel must guard async draft owner binds against session resets via ownerGeneration"),
        ("editingSession", "GroupTopicComposerModel must bind draft flushes to editingSession to prevent cross-account writes"),
    ],
    "Chogumi/Features/Community/GroupDetailScreen.swift": [
        ("ChogumiGroupIconView", "GroupDetailScreen header must reuse ChogumiGroupIconView"),
        ("ChogumiAmbientTopWashView", "GroupDetailScreen must wrap status bar & nav bar from y=0 with shared ChogumiAmbientTopWashView"),
        ("CoverAmbientPalette", "GroupDetailScreen ambient wash must use CoverAmbientPalette extracted from group icon"),
        ("GroupTopicComposerSheet(", "GroupDetailScreen must reuse shared GroupTopicComposerSheet"),
        ("person.crop.circle.badge.checkmark", "GroupDetailScreen joined membership toolbar button must use semantic icon"),
        ("person.crop.circle.badge.plus", "GroupDetailScreen join membership toolbar button must use semantic icon"),
        ("CollapsibleTextBlock", "GroupDetailScreen intro must reuse CollapsibleTextBlock"),
        ("MetaText(", "GroupDetailScreen header metadata must reuse MetaText with zero middle dots"),
        ("ChogumiTypography.navigationTitle", "GroupDetailScreen collapsed nav title must use ChogumiTypography.navigationTitle"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "GroupDetailScreen must enable soft feathered top blur"),
        (".scrollEdgeEffectHidden(true, for: .bottom)", "GroupDetailScreen must hide bottom scroll blur behind floating compose orb"),
        (".chogumiNoticeBottomInset(", "GroupDetailScreen must report notice bottom inset above floating compose orb"),
    ],
    "Chogumi/Features/Community/AllGroupsScreen.swift": [
        ("ChogumiGroupIconView", "AllGroupsScreen rows must reuse ChogumiGroupIconView"),
        ("ChogumiPagedListPage(", "AllGroupsScreen must inherit the shared page stages and scroll edges"),
    ],
    "Chogumi/Features/Community/MyTopicsScreen.swift": [
        ("ChogumiUnderlineTabStrip", "MyTopicsScreen must reuse ChogumiUnderlineTabStrip"),
        ("CommunityTopicRowView", "MyTopicsScreen remote tabs must reuse CommunityTopicRowView"),
        ("ChogumiEditorialCornerRow", "MyTopicsScreen draft rows must reuse ChogumiEditorialCornerRow"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "MyTopicsScreen must enable soft feathered top blur"),
    ],
    "Chogumi/Features/Community/CommunityTopicRowView.swift": [
        ("ChogumiFeatheredDivider(", "CommunityHairlineDivider must wrap shared ChogumiFeatheredDivider"),
        ("ChogumiOpposingMetaRow(", "CommunityTopicRowView must align author left and source right via ChogumiOpposingMetaRow"),
        ("ChogumiPostReplyCountLabel(", "CommunityTopicRowView must show 0-inclusive right-edge aligned reply counts via ChogumiPostReplyCountLabel"),
        ("SubjectPoster(", "CommunityTopicRowView must render SubjectPoster for authorless subject/episode topics even in mixed Rakuen all feed"),
        ("case .mono(", "CommunityTopicRowView must render mono portraits for authorless character/person topics even in mixed Rakuen all feed"),
    ],
    "Chogumi/Navigation/AppDestinationRegistry.swift": [
        ("CircleScreen(", "AppDestinationRegistry must wire .circle tab to CircleScreen"),
        ("GroupDetailScreen(", "AppDestinationRegistry must wire .group to GroupDetailScreen"),
        ("AllGroupsScreen(", "AppDestinationRegistry must wire .allGroups to AllGroupsScreen"),
        ("MyTopicsScreen(", "AppDestinationRegistry must wire .myTopics to MyTopicsScreen"),
    ],
}

FORBIDDEN_PATTERNS_BY_FILE: dict[str, list[tuple[re.Pattern[str], str]]] = {
    "Packages/ChogumiKit/Sources/ChogumiUI/CommunityPresentation.swift": [
        (re.compile(r'"star\.fill"'), "pinned group icon badge must use semantic pin.fill, never star.fill"),
        (re.compile(r"\bformatTabularPastDate\b"), "CommunityPresentation.projectTopicRow must use relativeTimeText instead of date-only formatTabularPastDate"),
        (re.compile(r'name="viewport"\s+content="width=(?!device-width\b)'), "TurnstileChallengeMessage.htmlDocument viewport must use width=device-width instead of a fixed pixel width"),
    ],
    "Chogumi/Features/Shared/TurnstileChallengeSheet.swift": [
        (re.compile(r"\bwidth\s*:\s*TurnstileChallengeMessage\.widgetWidth\s*(?:,|\))"), "TurnstileChallengeSheet must never frame TurnstileWebWidgetView to exact unpadded widgetWidth"),
        (re.compile(r"\bheight\s*:\s*TurnstileChallengeMessage\.widgetHeight\s*(?:,|\))"), "TurnstileChallengeSheet must never frame TurnstileWebWidgetView to exact unpadded widgetHeight"),
    ],
    "Chogumi/Navigation/AppRouter.swift": [
        (re.compile(r"\bcase\s+friendsFeed\b"), "Friends feed must jump to Circle .timeline instead of a standalone .friendsFeed route"),
    ],
    "Chogumi/Features/Community/CircleScreen.swift": [
        (re.compile(r"\.toolbar\(\s*removing\s*:\s*\.title\s*\)"), "CircleScreen must never combine .toolbar(removing: .title) with .principal WheelCapsulePicker"),
        (re.compile(r"\.safeAreaBar\(\s*edge\s*:\s*\.bottom\b"), "CircleScreen must never mount full-width bottom safeAreaBar curtain"),
        (re.compile(r"\bChogumiUnderlineTabStrip\b"), "CircleScreen Rakuen filter belongs in top-left icon Menu so root ScrollView gets soft top feathered bleed"),
        (re.compile(r'"(?:我的小组新帖|全站小组新帖)"'), "CircleScreen Groups channel must not render redundant section header text below the group dock"),
        (re.compile(r"case\s+\.timeline\s*:\s*EmptyView\s*\(\s*\)"), "CircleScreen trailingActionButton must keep MyTopics icon across all 3 channels (.timeline, .groups, .rakuen) when authenticated"),
    ],
    "Chogumi/Features/Community/TimelineFeedView.swift": [
        (re.compile(r"\bChogumiUnderlineTabStrip\b"), "TimelineFeedView scope/category switch belongs strictly in top-left filter Menu so root ScrollView gets soft top feathered bleed"),
    ],
    "Chogumi/Features/Community/TimelineRowView.swift": [
        (re.compile(r"\bTimelineLayoutMetrics\.groupCardRadius\b"), "TimelineRowView must stay frameless on canvas without floating white boxed cards"),
        (re.compile(r"\bTimelineLayoutMetrics\.quoteWellRadius\b"), "TimelineRowView must use flush-left vertical bar quotes instead of recessed gray boxes"),
    ],
    "Chogumi/Features/Community/GroupDetailScreen.swift": [
        (re.compile(r"\.safeAreaBar\(\s*edge\s*:\s*\.bottom\b"), "GroupDetailScreen floating compose orb must use safeAreaInset, never full-width safeAreaBar"),
        (re.compile(r'Text\(\s*verbatim\s*:\s*"(?:已加入|加入)"\s*\)'), "GroupDetailScreen membership toolbar button must use semantic icon instead of bare text"),
    ],
    "Chogumi/Features/Community/GroupTopicComposerSheet.swift": [
        (re.compile(r"\bMenu\s*\{"), "GroupTopicComposerSheet must not use inline Menu inside a modal sheet (presents over CircleScreen and dismisses composer); use nested GroupTopicTargetPickerSheet instead"),
    ],
    "Chogumi/Features/Community/TimelineDetailSheetView.swift": [
        (re.compile(r"\.safeAreaBar\(\s*edge\s*:\s*\.bottom\b"), "TimelineDetailSheetView reply dock must use safeAreaInset, never full-width safeAreaBar"),
        (re.compile(r"\bText\s*\(\s*verbatim\s*:\s*target\.description\b"), "TimelineDetailSheetView must never truncate target.description as plain Text inside jump card; render full BBCode body via TimelineDetailContentPresentation"),
    ],
    "Chogumi/Navigation/AppDestinationRegistry.swift": [
        (re.compile(r"\bCircleShellPlaceholderRoot\b"), "dead CircleShellPlaceholderRoot must be removed once CircleScreen is wired"),
        (re.compile(r"\bFriendsFeedScreen\b"), "FriendsFeedScreen must stay removed; Today & Sidebar jump directly to Circle .timeline"),
    ],
}

FORBIDDEN_FILES = (
    "Chogumi/Features/Community/FriendsFeedScreen.swift",
)


TIMELINE_ROW_REL = "Chogumi/Features/Community/TimelineRowView.swift"
TIMELINE_FEED_REL = "Chogumi/Features/Community/TimelineFeedView.swift"
USER_TIMELINE_REL = "Chogumi/Features/Profile/UserTimelineScreen.swift"
TIMELINE_VIEW_MODEL_REL = "Chogumi/Features/Community/TimelineViewModel.swift"
ZOOM_SOURCE_CALL_RE = re.compile(r"\.chogumiZoomSource\s*\(")
CORNER_RADIUS_ARG_RE = re.compile(r"\bcornerRadius\s*:\s*([^,)]+)")
ON_CHANGE_CALL_RE = re.compile(r"\.onChange\s*\(")
LOGIN_PRESENTATION_OF_RE = re.compile(r"\bof\s*:\s*[^,)]*\bisLoginPresentationRequested\b")
CLOSE_DETAIL_CALL_RE = re.compile(r"\bcloseDetail\s*\(\s*\)")
DISMISS_STATUS_COMPOSER_CALL_RE = re.compile(r"\bdismissStatusComposer\s*\(\s*\)")
CONDITIONAL_KEYWORD_RE = re.compile(r"\b(?:if|guard)\b")
IF_KEYWORD_RE = re.compile(r"(?<!#)\bif\b")
GUARD_KEYWORD_RE = re.compile(r"\bguard\b")
ELSE_KEYWORD_RE = re.compile(r"\belse\b")
UNAUTHENTICATED_COND_RE = re.compile(
    r"!\s*(?:self\.)?container\.isAuthenticated\b"
    r"|\b(?:self\.)?container\.isAuthenticated\s*==\s*false\b"
)
SOLE_AUTHENTICATED_COND_RE = re.compile(r"^\s*(?:self\.)?container\.isAuthenticated\s*$")
MAKE_LOGIN_GATE_RUN_RE = re.compile(r"\bmakeLoginGate\s*\(\s*\)\s*\.run\b")


def _find_matching_delimiter(code: str, opening: int, open_ch: str, close_ch: str) -> int | None:
    if opening < 0 or opening >= len(code) or code[opening] != open_ch:
        return None
    depth = 1
    for i in range(opening + 1, len(code)):
        ch = code[i]
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return i
    return None


def _has_top_level_or(condition: str) -> bool:
    paren_depth = 0
    bracket_depth = 0
    i = 0
    n = len(condition)
    while i < n:
        ch = condition[i]
        if ch == "(":
            paren_depth += 1
        elif ch == ")":
            paren_depth = max(0, paren_depth - 1)
        elif ch == "[":
            bracket_depth += 1
        elif ch == "]":
            bracket_depth = max(0, bracket_depth - 1)
        elif paren_depth == 0 and bracket_depth == 0 and condition[i : i + 2] == "||":
            return True
        i += 1
    return False


def _scan_to_top_level_brace(code: str, start: int) -> int | None:
    paren_depth = 0
    bracket_depth = 0
    for i in range(start, len(code)):
        ch = code[i]
        if ch == "(":
            paren_depth += 1
        elif ch == ")":
            paren_depth = max(0, paren_depth - 1)
        elif ch == "[":
            bracket_depth += 1
        elif ch == "]":
            bracket_depth = max(0, bracket_depth - 1)
        elif paren_depth == 0 and bracket_depth == 0:
            if ch == "{":
                return i
            if ch in (";", "}"):
                return None
    return None


def _check_login_presentation_sheet_dismissal(rel: str, code_only: str) -> list[str]:
    violations: list[str] = []
    bodies: list[str] = []

    for match in ON_CHANGE_CALL_RE.finditer(code_only):
        open_paren = match.end() - 1
        close_paren = _find_matching_delimiter(code_only, open_paren, "(", ")")
        if close_paren is None:
            continue
        args = code_only[open_paren + 1 : close_paren]
        if not LOGIN_PRESENTATION_OF_RE.search(args):
            continue

        pos = close_paren + 1
        while pos < len(code_only) and code_only[pos].isspace():
            pos += 1
        if pos < len(code_only) and code_only[pos] == "{":
            close_brace = _find_matching_delimiter(code_only, pos, "{", "}")
            if close_brace is not None:
                bodies.append(code_only[pos + 1 : close_brace])
                continue

        inline_brace = args.find("{")
        if inline_brace != -1:
            inline_close = _find_matching_delimiter(args, inline_brace, "{", "}")
            if inline_close is not None:
                bodies.append(args[inline_brace + 1 : inline_close])

    if not bodies:
        violations.append(
            f"{rel}: missing `.onChange(of: container.isLoginPresentationRequested)` handler "
            "to close presented timeline sheets before LoginScreen mounts"
        )
        return violations

    combined = "\n".join(bodies)
    if not CONDITIONAL_KEYWORD_RE.search(combined):
        violations.append(
            f"{rel}: `.onChange(of: container.isLoginPresentationRequested)` must gate dismissal on the requested flag"
        )
    if not CLOSE_DETAIL_CALL_RE.search(combined):
        violations.append(
            f"{rel}: `.onChange(of: container.isLoginPresentationRequested)` must call `closeDetail()` "
            "so TimelineDetailSheetView never blocks LoginScreen"
        )
    if not DISMISS_STATUS_COMPOSER_CALL_RE.search(combined):
        violations.append(
            f"{rel}: `.onChange(of: container.isLoginPresentationRequested)` must call `dismissStatusComposer()` "
            "so TimelineStatusComposerSheet never blocks LoginScreen"
        )
    return violations


def _check_timeline_vm_unauthenticated_login_gate(rel: str, code_only: str) -> list[str]:
    violations: list[str] = []

    for match in IF_KEYWORD_RE.finditer(code_only):
        brace_pos = _scan_to_top_level_brace(code_only, match.end())
        if brace_pos is None:
            continue
        close_brace = _find_matching_delimiter(code_only, brace_pos, "{", "}")
        if close_brace is None:
            continue
        condition = code_only[match.end() : brace_pos]
        body = code_only[brace_pos + 1 : close_brace]

        if UNAUTHENTICATED_COND_RE.search(condition) and not _has_top_level_or(condition):
            if MAKE_LOGIN_GATE_RUN_RE.search(body):
                line_no = code_only.count("\n", 0, match.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: `makeLoginGate().run` must not be nested inside an unauthenticated "
                    "`if !container.isAuthenticated` branch (its action closure is unreachable dead code)"
                )
            continue

        if SOLE_AUTHENTICATED_COND_RE.fullmatch(condition):
            pos = close_brace + 1
            while pos < len(code_only) and code_only[pos].isspace():
                pos += 1
            else_match = ELSE_KEYWORD_RE.match(code_only, pos)
            if else_match:
                else_pos = else_match.end()
                while else_pos < len(code_only) and code_only[else_pos].isspace():
                    else_pos += 1
                if else_pos < len(code_only) and code_only[else_pos] == "{":
                    else_close = _find_matching_delimiter(code_only, else_pos, "{", "}")
                    if else_close is not None:
                        else_body = code_only[else_pos + 1 : else_close]
                        if MAKE_LOGIN_GATE_RUN_RE.search(else_body):
                            line_no = code_only.count("\n", 0, else_match.start()) + 1
                            violations.append(
                                f"{rel}:{line_no}: `makeLoginGate().run` must not be nested inside the unauthenticated "
                                "`else` branch of `if container.isAuthenticated` (its action closure is unreachable dead code)"
                            )

    for match in GUARD_KEYWORD_RE.finditer(code_only):
        brace_pos = _scan_to_top_level_brace(code_only, match.end())
        if brace_pos is None:
            continue
        close_brace = _find_matching_delimiter(code_only, brace_pos, "{", "}")
        if close_brace is None:
            continue
        header = code_only[match.end() : brace_pos]
        else_matches = list(ELSE_KEYWORD_RE.finditer(header))
        if not else_matches:
            continue
        condition = header[: else_matches[-1].start()]
        if SOLE_AUTHENTICATED_COND_RE.fullmatch(condition):
            body = code_only[brace_pos + 1 : close_brace]
            if MAKE_LOGIN_GATE_RUN_RE.search(body):
                line_no = code_only.count("\n", 0, match.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: `makeLoginGate().run` must not be nested inside the unauthenticated "
                    "`else` branch of `guard container.isAuthenticated` (its action closure is unreachable dead code)"
                )

    return violations


def _check_timeline_row_zoom_source(rel: str, code_only: str) -> list[str]:
    violations: list[str] = []
    matches = list(ZOOM_SOURCE_CALL_RE.finditer(code_only))
    if not matches:
        violations.append(
            f"{rel}: missing `.chogumiZoomSource(..., cornerRadius: nil)` on frameless TimelineEntryBodyView"
        )
        return violations

    for match in matches:
        args = swift_call_arguments(code_only, match.end() - 1)
        radius_match = CORNER_RADIUS_ARG_RE.search(args)
        if not radius_match:
            violations.append(
                f"{rel}: `.chogumiZoomSource(...)` on frameless TimelineEntryBodyView must explicitly pass `cornerRadius: nil`"
            )
            continue
        found = radius_match.group(1).strip()
        if found != "nil":
            violations.append(
                f"{rel}: `.chogumiZoomSource(...)` on frameless TimelineEntryBodyView must pass `cornerRadius: nil` "
                f"(found `cornerRadius: {found}`, which clips flush reaction icons and poster corners)"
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
        # Allow string-literal checks like `"star.fill"` to inspect prod_code while syntax checks inspect code_only.
        haystack = prod_code if '"' in pattern.pattern else code_only
        if pattern.search(haystack):
            violations.append(f"{rel}: forbidden pattern `{pattern.pattern}` ({reason})")

    if rel == TIMELINE_ROW_REL:
        violations.extend(_check_timeline_row_zoom_source(rel, code_only))

    if rel in (TIMELINE_FEED_REL, USER_TIMELINE_REL):
        violations.extend(_check_login_presentation_sheet_dismissal(rel, code_only))

    if rel == TIMELINE_VIEW_MODEL_REL:
        violations.extend(_check_timeline_vm_unauthenticated_login_gate(rel, code_only))

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []
    for forbidden_rel in FORBIDDEN_FILES:
        if (repo_root / forbidden_rel).exists():
            violations.append(
                f"{forbidden_rel}: removed screen must not be reintroduced (route directly to Circle .timeline)"
            )
    targets = sorted(set(REQUIRED_TOKENS_BY_FILE) | set(FORBIDDEN_PATTERNS_BY_FILE))
    for rel in targets:
        path = repo_root / rel
        if not path.exists():
            violations.append(f"{rel}: required community suite contract file is missing")
            continue
        violations.extend(check_file_content(rel, path.read_text(encoding="utf-8")))
    return violations


def main() -> int:
    return format_violations("community_suite", run())


if __name__ == "__main__":
    sys.exit(main())
