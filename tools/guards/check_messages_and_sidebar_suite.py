"""Static contract guards for Personal Sidebar redesign, Unified Message Center, and Private Messages."""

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
    "Packages/ChogumiKit/Sources/ChogumiModel/PmAndNoticeModels.swift": [
        ("public enum InboxTab:", "InboxTab and smart landing rules must live in ChogumiModel, not ChogumiUI"),
        ("public static func initialTab(", "smart landing between notices and messages must live in ChogumiModel"),
        ("public func userKeyOrNull(", "nullable user profile/compose key helper must live in ChogumiModel"),
        ("public let replyReceiver: String?", "PmConversation must carry optional non-numeric replyReceiver from web reply form"),
        ("public var canReply: Bool", "PmConversation must derive canReply from non-blank replyReceiver"),
        ("public var isReadOnly: Bool", "PmConversation must derive isReadOnly when messages exist without replyReceiver"),
        ("public var destinationRoute: InAppRoute?", "NoticeBo destination route mapping must live in ChogumiModel"),
        ("public enum PmConversationTimeline", "10-minute PM run grouping and thread dividers must live in ChogumiModel"),
        ("public struct PmReplyTarget:", "PM reply target, draftKey, and newTopic rule must live in ChogumiModel"),
        ("public static func resolveForChat(", "PmReplyTarget.resolveForChat must centralize new-chat and read-only reply target resolution"),
        ("public enum PmRecipientFilter", "PM recipient filtering, blocklist exclusion, and dedup must live in ChogumiModel"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiNetwork/PmPageParsers.swift": [
        ('id == "pmReplyForm"', "PmPageParsers must scope reply receiver and related thread extraction to form#pmReplyForm"),
        ("let replyReceiver: String?", "PmPageParsers must extract optional non-numeric replyReceiver without requiring numeric peerId"),
        ("removingPercentEncoding", "PmPageParsers must percent-decode peerKey from /user/ href"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/InboxAndMessagesPresentation.swift": [
        ("public enum SidebarLayoutMetrics", "sidebar layout geometry constants must live in shared InboxAndMessagesPresentation.swift"),
        ("menuIconBaseFontSize", "sidebar menu icon base font size must be centralized in SidebarLayoutMetrics"),
        ("public enum InboxLayoutMetrics", "message center and PM conversation layout metrics must live in InboxAndMessagesPresentation.swift"),
        ("public struct ChogumiSidebarAmbientBackdrop", "sidebar top avatar ambient wash must live in shared ChogumiUI"),
        ("public struct PmBubbleCornerRadii", "10-minute grouped PM bubble radii must live in ChogumiUI"),
        ("public struct PmBubbleMaxWidthLayout", "intrinsic-width capped PM bubble Layout must live in shared InboxAndMessagesPresentation.swift"),
        ("public struct ChogumiPmReadOnlyNoticeBar", "read-only PM bottom Liquid Glass notice bar must live in shared InboxAndMessagesPresentation.swift"),
        ("public enum PmDateFormatting", "deterministic CalendarDate formatting must live in ChogumiUI"),
        ("var actionLabel: String", "localized NoticeKind action labels must live in ChogumiUI"),
    ],
    "Chogumi/App/AppContainer.swift": [
        ("unreadNoticeCount", "AppContainer must expose separate unreadNoticeCount for smart inbox landing and segmented tab counts"),
        ("unreadMessageCount", "AppContainer must expose separate unreadMessageCount for smart inbox landing and segmented tab counts"),
        ("unreadCountStream()", "AppContainer must observe NotificationRepository.unreadCountStream()"),
        ("unreadMessagesStream()", "AppContainer must observe NotificationRepository.unreadMessagesStream()"),
        ("refreshUnreadCountsIfEligible()", "AppContainer must expose sidebar-open unread refresh trigger"),
    ],
    "Chogumi/Shell/MainShellView.swift": [
        ("refreshUnreadCountsIfEligible()", "MainShellView must refresh unread counts when sidebar opens"),
    ],
    "Chogumi/Shell/PersonalSidebarView.swift": [
        ("ChogumiSidebarAmbientBackdrop(", "PersonalSidebarView must render soft top avatar ambient wash"),
        ("MonoCircularAvatarView(", "PersonalSidebarView must reuse MonoCircularAvatarView with palette callback"),
        ("ChogumiFeatheredDivider(", "PersonalSidebarView must separate Archive and Quick groups with a single ChogumiFeatheredDivider"),
        ("ChogumiTypography.bodyReading", "PersonalSidebarView menu titles must use Apple HIG Dynamic Type ChogumiTypography.bodyReading (.body 17pt regular)"),
        ("SidebarLayoutMetrics.menuIconBaseFontSize", "PersonalSidebarView menu icons must scale from SidebarLayoutMetrics.menuIconBaseFontSize"),
        ("SidebarLayoutMetrics.headerTitleSubtitleSpacing", "PersonalSidebarView header title-to-subtitle gap must use centralized SidebarLayoutMetrics.headerTitleSubtitleSpacing"),
        ("SidebarLayoutMetrics.headerBottomSpacing", "PersonalSidebarView header bottom spacing must use centralized SidebarLayoutMetrics.headerBottomSpacing"),
        ("InboxTab.initialTab(", "PersonalSidebarView single bell orb must smart-route via InboxTab.initialTab"),
        (".glassEffect(.regular.interactive(), in: .circle)", "PersonalSidebarView bell and settings orbs must use native interactive circular Liquid Glass"),
        ("userArchives(.collections)", "PersonalSidebarView must include My Collections archive entry"),
        ("retrySessionInitialization()", "PersonalSidebarView must preserve session initializationError retry"),
        ("refreshCurrentUser()", "PersonalSidebarView must preserve inline profile failure retry"),
    ],
    "Chogumi/Features/Messages/InboxViewModel.swift": [
        ("Pager<PmConversationSummary", "InboxViewModel must use shared Pager for PM conversations"),
        ("conversationsRead()", "InboxViewModel must subscribe to pmRepository.conversationsRead() to clear row unread count only after read succeeds"),
        ("expectedSession:", "InboxViewModel mark-read writes must pass expectedSession to prevent cross-account leaks"),
        (".advance(to:", "InboxViewModel notice loads must preserve displayed items across refreshes via Load.advance(to:)"),
        ("func handleSessionChange()", "InboxViewModel must cancel tasks and clear viewer state on session change"),
    ],
    "Chogumi/Features/Messages/InboxScreen.swift": [
        ("placement: .principal", "InboxScreen must host the Notices | Messages segmented Picker in nav bar .principal"),
        (".pickerStyle(.segmented)", "InboxScreen binary switcher must use native iOS 26 segmented Picker"),
        (".chogumiNavigationSegmentedPicker(width:", "InboxScreen .principal segmented Picker must apply shared .chogumiNavigationSegmentedPicker(width:) so its top specular rim stays inside UINavigationBar's 44pt bounds during interactive swipe-back"),
        (".sharedBackgroundVisibility(.hidden)", "InboxScreen .principal segmented Picker must hide shared toolbar glass wrapper"),
        ("@Environment(\\.accessibilityReduceMotion)", "InboxScreen segmented Picker must respect accessibilityReduceMotion"),
        ("ChogumiMotion.resolved(ChogumiMotion.indicator", "InboxScreen segmented Picker selection must animate via ChogumiMotion.indicator respecting reduceMotion"),
        ("PageStateScrollStage(", "InboxScreen empty and failure views must center via PageStateScrollStage"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "InboxScreen scroll views must enable soft top edge feathering"),
        ("ChogumiFeatheredDivider(", "InboxScreen rows must use ChogumiFeatheredDivider"),
        ("PmRecipientPickerSheet(", "InboxScreen Messages tab must present PmRecipientPickerSheet"),
        (".webLoginRequired", "InboxScreen must render dedicated web-session guidance without a futile retry button"),
    ],
    "Chogumi/Features/Messages/PmRecipientPickerSheet.swift": [
        ("PmRecipientFilter.filter(", "PmRecipientPickerSheet must filter recent contacts, friends, blocklist, and direct username via PmRecipientFilter"),
        ("container.blocklistRepository", "PmRecipientPickerSheet must observe live blocklist changes from container.blocklistRepository"),
        (".current()", "PmRecipientPickerSheet must subscribe to blocklistRepository.current()"),
        ("container.friendsRepository", "PmRecipientPickerSheet must load friends from container.friendsRepository"),
        (".users()", "PmRecipientPickerSheet must load friends via FriendsRepository.users()"),
        (".searchable(", "PmRecipientPickerSheet must use native searchable bar"),
    ],
    "Chogumi/Features/Messages/PmConversationViewModel.swift": [
        ("userKeyOrNull(", "PmConversationViewModel must resolve peerUserKey via userKeyOrNull so system peers with uid 0 return nil"),
        ("PmReplyTarget.resolveForChat(", "PmConversationViewModel must resolve activeReplyTarget via PmReplyTarget.resolveForChat"),
        ("var isReadOnlyConversation: Bool", "PmConversationViewModel must expose isReadOnlyConversation for read-only bottom notice bar"),
        ("expectedSession:", "PmConversationViewModel send must pass expectedSession"),
        ("pmRepo.erase(", "PmConversationViewModel must bind the confirmed erase to the session before enqueueing"),
        ("enqueueConversationOp(", "PmConversationViewModel must serialize conversation refreshes and erases"),
        ("draftRepository", "PmConversationViewModel must persist and discard drafts via DraftRepository"),
        ("composerEditGeneration", "PmConversationViewModel must guard async draft hydration and post-send draft clearing with composerEditGeneration"),
        ("hasUserEditedCurrentTarget", "PmConversationViewModel must never overwrite newer user edits when async draft hydration finishes"),
        ("if selectedThreadId == threadId", "PmConversationViewModel must preserve draftBody when reselecting the current thread from new-topic mode"),
        ("reconcileSelectedThread(", "PmConversationViewModel must reconcile draft state when the selected thread disappears"),
        ("transitionToSelectedThread(", "PmConversationViewModel must preserve old thread draft and restore new thread draft on both manual switch and thread disappearance"),
        ("PmConversationTimeline.buildRows(", "PmConversationViewModel must build message rows via PmConversationTimeline"),
        ("func handleSessionChange()", "PmConversationViewModel must flush drafts and reset state on session change"),
    ],
    "Chogumi/Features/Messages/ChatBubble.swift": [
        ("BBCodeView(", "ChatBubble bubbles must render body via shared BBCodeView"),
        ("expandsToFullWidth: false", "ChatBubble bubbles must use intrinsic-width BBCodeView(expandsToFullWidth: false)"),
        ("measuredWidth:", "ChatBubble bubbles must pass capped content width to BBCodeView for smiley/line wrapping"),
        ("PmBubbleMaxWidthLayout(", "ChatBubble bubbles must cap width with PmBubbleMaxWidthLayout instead of expanding FlexFrame"),
        ("ChogumiColors.accent", "ChatBubble outgoing bubbles must use ratified Theme Blue Solid fill"),
        ("ChogumiColors.onAccent", "ChatBubble outgoing bubbles must render high-contrast onAccent foreground and links"),
        ("PmBubbleCornerRadii.resolve(", "ChatBubble must compute grouped continuous bubble corners via PmBubbleCornerRadii"),
    ],
    "Chogumi/Features/Settings/SettingsRatingsCommunityView.swift": [
        ('Text(verbatim: "显示 Dollars")', "Dollars must remain an opt-in in ratings and community"),
        ("snapshot.features.dollars", "The switch follows the effective community setting"),
        ("container.selectShowDollars(nextValue)", "Save the choice through the settings coordinator"),
    ],
    "Chogumi/Navigation/AppRouter.swift": [
        ("if case .dollars = self { return features.dollars }", "Dollars requires the dedicated opt-in"),
        ("guard destination.isAvailable(in: features)", "Do not restore a disabled chat through navigation"),
    ],
    "Chogumi/Features/Messages/DollarsScreen.swift": [
        ("navigation.onOpenUser(message.userKey)", "Open the author profile by UID"),
        (".defaultScrollAnchor(atBottom ? .bottom : nil, for: .sizeChanges)", "Follow keyboard resizing only at the end of the chat"),
        ("ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress(", "A long press must not also open the profile"),
        (".chogumiScrollSafeLongPress(", "Use the shared scroll-safe long press for mentions"),
        ("insertMention: { mention(message) }", "Long press inserts a mention"),
        (".accessibilityAction(named:", "Expose the mention action to VoiceOver"),
        (".modifier(RoomSwipe(", "Keep the direction-aware reply gesture"),
        ("model.parent(ref)", "Resolve replies through the room identity and block filter"),
        (".onScrollTargetVisibilityChange(", "Preserve the return point while reading a quote"),
        ("ChatBubble(", "Dollars uses the shared BBCode bubble"),
        ("ChatComposerRow(", "Dollars uses the shared chat input"),
        ('.navigationTitle("Dollars")', "Use a single native Dollars title"),
        (".safeAreaBar(edge: .bottom)", "The input belongs in the native bottom bar"),
        ("scenePhase == .active", "Poll only while in the foreground"),
        ("loginGate.run", "Gate public writes before submitting"),
    ],
    "Chogumi/Features/Messages/RoomSheet.swift": [
        ("发言所有人可见", "The service choice must explain public visibility"),
        ('Toggle("分享在线状态", isOn: $model.notes.sharePresence)', "Presence sharing is a per-account choice"),
    ],
    "Chogumi/Features/Messages/PmConversationScreen.swift": [
        ("placement: .principal", "PmConversationScreen must display tappable peer header chip in .principal"),
        (".sharedBackgroundVisibility(.hidden)", "PmConversationScreen peer header chip must keep clean frameless principal placement"),
        ("ChatBubble(", "PMs must share the measured chat bubble"),
        ("ChatComposerRow(", "PMs must share the chat input row"),
        (".safeAreaBar(edge: .bottom)", "PmConversationScreen composer dock must mount via native iOS 26 safeAreaBar(edge: .bottom)"),
        ("ChogumiPmReadOnlyNoticeBar(", "PmConversationScreen must render ChogumiPmReadOnlyNoticeBar in .safeAreaBar(edge: .bottom) for read-only conversations"),
        ("model.isReadOnlyConversation", "PmConversationScreen must gate read-only notice bar on model.isReadOnlyConversation"),
        ("model.canCompose", "PmConversationScreen must gate reply actions and thread switches on model.canCompose"),
        (".disabled(model.isSending)", "PmConversationScreen must disable composer fields and thread switches while sending"),
        (".defaultScrollAnchor(.bottom)", "PmConversationScreen message stream must anchor naturally at the bottom"),
        ("confirmationDialog(", "PmConversationScreen erase action must confirm via destructive confirmationDialog"),
    ],
    "Chogumi/Navigation/AppDestinationRegistry.swift": [
        ("case .dollars:", "The sidebar must reach the room"),
        ("DollarsScreen(", "Use the native public chat screen"),
        ("InboxScreen(", "AppDestinationRegistry must wire .notifications and .pmInbox to InboxScreen"),
        ("PmConversationScreen(", "AppDestinationRegistry must wire .pmConversation and .pmPeerConversation to PmConversationScreen"),
        ("onOpenDirectMessage:", "AppDestinationRegistry must wire UserProfileScreen direct message action natively"),
        ("sessionScopedViewId(", "AppDestinationRegistry must scope InboxScreen and PmConversationScreen identities by account session"),
    ],
    "Chogumi/Features/Profile/UserProfileScreen.swift": [
        ("navigation.onOpenDirectMessage(", "UserProfileScreen direct message toolbar button must route natively through ProfileNavigationActions.onOpenDirectMessage"),
    ],
}

FORBIDDEN_PATTERNS_BY_FILE: dict[str, list[tuple[re.Pattern[str], str]]] = {
    "Chogumi/Shell/PersonalSidebarView.swift": [
        (re.compile(r"\bupdateThemeMode\b"), "PersonalSidebarView must not include a theme switcher control"),
        (re.compile(r"\bThemeMode\b"), "PersonalSidebarView must not include a theme switcher control"),
        (re.compile(r"\bmenuTitleFontSize\b"), "PersonalSidebarView must use ChogumiTypography.bodyReading instead of oversized custom menuTitleFontSize"),
        (re.compile(r"ChogumiTypography\.sectionTitle\.bold\s*\("), "PersonalSidebarView header titles must use ChogumiTypography.sectionTitle (.semibold) without .bold()"),
        (re.compile(r"\bChogumiTypography\.actionPrimary\b"), "PersonalSidebarView menu titles must use Apple HIG ChogumiTypography.bodyReading (.body regular) instead of semibold actionPrimary"),
        (re.compile(r'"站内短信"'), "PersonalSidebarView must merge notifications and PMs into a single top-right bell orb without a separate PM menu entry"),
        (re.compile(r'"个人归档"'), "PersonalSidebarView must not render small section header labels"),
        (re.compile(r'"浏览与提醒"'), "PersonalSidebarView must not render small section header labels"),
        (re.compile(r'"快捷直达"'), "PersonalSidebarView must not render small section header labels"),
        (re.compile(r"\btrailingCount\b"), "PersonalSidebarView menu rows must not display trailing numeric counts"),
        (re.compile(r"\bProfileShortcutKind\b"), "PersonalSidebarView must not compute or display archive counts via ProfileShortcutKind"),
        (re.compile(r"\bcountText\b"), "PersonalSidebarView menu rows must not render trailing numeric count text"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiNetwork/PmPageParsers.swift": [
        (re.compile(r"\bguard\s+let\s+peerId\b"), "PmPageParsers must not require numeric peerId or throw badResponse for custom-username/read-only conversations"),
    ],
    "Chogumi/Features/Messages/InboxScreen.swift": [
        (re.compile(r"\.toolbar\(\s*removing\s*:\s*\.title\s*\)"), "InboxScreen with .principal segmented Picker must never add .toolbar(removing: .title)"),
        (re.compile(r"\bChogumiBinarySlidingSwitch\b"), "InboxScreen must use native nav bar segmented Picker instead of floating binary switch"),
    ],
    "Chogumi/Features/Messages/PmConversationViewModel.swift": [
        (re.compile(r"\buserKeyOf\s*\("), "PmConversationViewModel must use userKeyOrNull instead of userKeyOf so uid 0 never produces '/user/0'"),
    ],
    "Chogumi/Features/Messages/PmConversationScreen.swift": [
        (re.compile(r"\.toolbar\(\s*removing\s*:\s*\.title\s*\)"), "PmConversationScreen with .principal peer chip must never add .toolbar(removing: .title)"),
        (re.compile(r"\.frame\(\s*maxWidth\s*:\s*maxBubbleWidth\b"), "PmConversationScreen must cap bubbles via PmBubbleMaxWidthLayout rather than expanding .frame(maxWidth: maxBubbleWidth)"),
    ],
    "Chogumi/Features/Profile/UserProfileScreen.swift": [
        (re.compile(r"\bpmComposeURL\b"), "UserProfileScreen direct message action must open native PM conversation instead of Safari fallback"),
    ],
}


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


def _check_dollars_placement(rel: str, source: str) -> list[str]:
    menu = re.search(r"\bvar\s+quickMenuItems\b[^{}]*\{", source)
    block = _extract_brace_block(source, menu.end() - 1) if menu else ""
    items = re.findall(r'SidebarMenuItem\(\s*id:\s*"([^"]+)"(.*?)\n\s*\)', block, re.DOTALL)
    names = [name for name, _ in items]
    entry = dict(items).get("dollars", "")
    if (
        names.count("dollars") != 1
        or names[names.index("dollars") - 1 : names.index("dollars") + 2] != ["friendsFeed", "dollars", "fullSchedule"]
        or source.count("destination: .dollars") != 1
        or "destination.isAvailable(in: container.resolvedFeatures)" not in block
        or not all(token in entry for token in (
            'title: "Dollars"', "destination: .dollars", "requiresAuth: true", "requiresCommunity: true"
        ))
    ):
        return [f"{rel}: Dollars must be a single authenticated community shortcut between friendsFeed and fullSchedule"]
    return []


def _check_sidebar_menu_row_contract(rel: str, code_only: str) -> list[str]:
    violations: list[str] = []
    row_match = re.search(r"\bfunc\s+sidebarMenuRow\s*\([^)]*\)\s*->\s*some\s+View\s*\{", code_only)
    if not row_match:
        return violations
    row_block = _extract_brace_block(code_only, row_match.end() - 1)
    if "weight: .regular" not in row_block:
        violations.append(
            f"{rel}: `sidebarMenuRow(_:)` icon must use `.regular` weight to pair with `.body` regular menu titles"
        )
    if "ChogumiColors.inkSecondary" not in row_block:
        violations.append(
            f"{rel}: `sidebarMenuRow(_:)` icon must use subdued `ChogumiColors.inkSecondary`"
        )
    if "ChogumiTypography.bodyReading" not in row_block:
        violations.append(
            f"{rel}: `sidebarMenuRow(_:)` title must use `ChogumiTypography.bodyReading`"
        )
    if "monospacedDigit" in row_block or "numericBadge" in row_block or "trailingCount" in row_block:
        violations.append(
            f"{rel}: `sidebarMenuRow(_:)` must show icon + title only without trailing numeric counts"
        )
    return violations


def _check_inbox_segmented_toolbar_stability(rel: str, code_only: str) -> list[str]:
    violations: list[str] = []
    body_match = re.search(r"\bvar\s+body\s*:\s*some\s+View\s*\{", code_only)
    if not body_match:
        return violations
    body_block = _extract_brace_block(code_only, body_match.end() - 1)
    if re.search(r"^\{\s*Group\s*\{", body_block):
        violations.append(
            f"{rel}: `InboxScreen.body` must wrap `switch container.sessionState` in a stable `ZStack {{ ... }}` instead of `Group {{ ... }}` so `.toolbar` does not tear down `UISegmentedControl` across tab switches"
        )
    if not re.search(r"^\{\s*ZStack\s*\{", body_block):
        violations.append(
            f"{rel}: `InboxScreen.body` must use a root `ZStack {{ ... }}` container for `.toolbar` and `.navigationTitle` stability"
        )
    principal_match = re.search(r"\bToolbarItem\s*\(\s*placement\s*:\s*\.principal\s*\)\s*\{", body_block)
    if principal_match:
        principal_block = _extract_brace_block(body_block, principal_match.end() - 1)
        after_principal = body_block[principal_match.end() - 1 + len(principal_block) :]
        if not re.match(r"\s*\.sharedBackgroundVisibility\s*\(\s*\.hidden\s*\)", after_principal):
            violations.append(
                f"{rel}: `InboxScreen` `ToolbarItem(placement: .principal)` must apply `.sharedBackgroundVisibility(.hidden)`"
            )
        if not re.search(
            r"selection\s*:\s*\$model\.activeTab\.animation\s*\(\s*ChogumiMotion\.resolved\s*\(\s*ChogumiMotion\.indicator\s*,\s*reducedMotion\s*:",
            principal_block,
        ):
            violations.append(
                f"{rel}: `InboxScreen` segmented `Picker` selection must animate via `$model.activeTab.animation(ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: ...))`"
            )
        if ".chogumiNavigationSegmentedPicker(width:" not in principal_block:
            violations.append(
                f"{rel}: `InboxScreen` `ToolbarItem(placement: .principal)` segmented `Picker` must apply `.chogumiNavigationSegmentedPicker(width:)` to prevent top specular rim clipping during interactive pop"
            )
    return violations


# 群聊的交互只检查实际代码，不把注释或字符串算作实现。
ROOM_CODE = {
    "Chogumi/Features/Messages/DollarsScreen.swift": (
        ".task(id: scenePhase == .active ? model.presenceMode : nil)", "await model.watchPresence()",
        "RoomRevision(", "model.revise(target, replacement: nil)", "withdrawing?.id == message.id",
        "model.notes.insertMention(message)", "RoomPostBubble(", "RoomNavigation(", "RoomSkeleton(", "revealBinding(", "contentKey: message.id", "BBCodeMaskRevealStore(",
        ".topBarPinnedTrailing", ".visibilityPriority(.high)", ".confirmationDialog(",
        "ChogumiLongPressInterceptingTouchView", "RoomReactionUsers(",
        "ForEach(model.lines)", "RoomReplyTile(", "GlassEffectContainer(", "reader.follow(",
        "case .pending, .ready:", ".onChange(of: reader.latestRevision)", "reader.phaseChanged(phase)",
        "reader.forget(line.id)", ".chogumiHorizontalPanGesture", "history == nil || draggingSkeleton",
        "if line.ends", "reader.moved(to: viewport, loading: loading)", "reader.requestedPosition.scrollTo(id: last, anchor: .bottom)",
        ".frame(in: .named(", "media.consume(", "RoomActions(", ".scrollPosition($position)",
        "@State private var position = ScrollPosition(", ".onChange(of: reader.scrollRevision)",
        "position = reader.requestedPosition", ".photosPicker(", "model.notes.masked.toggle()",
        "attachmentMenu(action: action)", "showsMicrophone: action == .record", "voice: { recordingRequest = true }",
        "canRecord: model.connected", "isSmileyPickerOpen: smileys, isSending: media.recording",
    ),
    "Chogumi/Features/Messages/RoomBubble.swift": ("RoomReplyTile(", "RoomMessageStack", "parent?.preview", "if message.edited", "if online"),
    "Chogumi/Features/Messages/RoomReader.swift": (
        "DollarsTrail(", "requestedPosition.scrollTo(y: y)", "offset + rect.minY - shift",
        "@ObservationIgnored var requestedPosition", "viewport.bottomCorrection(after: previous)",
        "guard atBottom, trail.depth == 0", "!pendingLayout, !animating, !tracking, !navigating", "trail.pop(", "trail.push(",
        "phase == .tracking || phase == .interacting", "revision == scrollRevision", "requestedPosition.scrollTo(y: viewport.bottom)",
    ),
    "Chogumi/Features/Messages/RoomSheet.swift": (
        "model.cancelUpload(media.attachmentID)", "reader.back(", "reader.latest()", "GlassEffectContainer(spacing: 0)", "returnsToLatest(",
        "DollarsUnread(", "mention: true", ".glassEffect(.regular.interactive()", ".searchable(", ".safeAreaBar(edge: .top",
    ),
    "Chogumi/Features/Messages/RoomActions.swift": (
        "ChogumiReactionPickerGridView(", "commonReactions", "DollarsReaction.wire(", "model.canManage(message)",
        "model.authorized ? edit : authorize", "model.authorized ? withdraw : authorize",
    ),
    "Chogumi/Features/Messages/RoomRevision.swift": (
        "State(initialValue: message.content)", "model.revise(message, replacement: draft)", "model.parent(message.roomID)?.id",
    ),
    "Chogumi/Features/Messages/RoomAuthorization.swift": (
        "RoomOAuth(", "SecureField(", "verification?.cancel()", "model.authorize(",
    ),
    "Chogumi/Features/Messages/RoomOAuth.swift": (
        "bridge.makeIsolatedDataStore()", "DollarsOAuth.isOpener(", "action.sourceFrame.isMainFrame",
        "allowsContentJavaScript = false", "in: .defaultClient", "DollarsOAuth.allows(",
    ),
    "Chogumi/Features/Messages/RoomReactions.swift": (
        "ChogumiReactionTouchOverlay(", "ReactionUsersSheet(", ".chogumiAnchoredSheetTransition(",
    ),
    "Chogumi/Features/Messages/DollarsViewModel.swift": (
        "row.id == message.id", "updated.applyRevision(", "owner == container.accountSession", "generation == authorizationGeneration",
        "DollarsLine.group(", "try next.stage(", "submitted()", "generation == room.editGeneration",
        "current.owner == container.accountSession", "room.activePosts.append(", "room.queue.withLock",
        "upload.task.cancel()", "!Task.isCancelled, uploadingID == attachmentID",
        "try next.prepare(", "updated.beforePaging(", "updated.reconcile(",
    ),
}


CHAT_STREAMS = {
    "Chogumi/Features/Messages/DollarsScreen.swift": "stream",
    "Chogumi/Features/Messages/PmConversationScreen.swift": "messageStreamView",
}


def _check_chat_top_edge(rel: str, code: str) -> list[str]:
    # 只检查消息流，不能让加载占位页的软边替真实消息通过检查。
    stream = re.search(r"\bfunc\s+" + CHAT_STREAMS[rel] + r"\s*\([^{]*\{", code)
    body = _extract_brace_block(code, stream.end() - 1) if stream else ""
    errors = []
    if not re.search(r"\.scrollEdgeEffectStyle\s*\(\s*\.soft\s*,\s*for\s*:\s*\.top\s*\)", body):
        errors.append(f"{rel}: message stream requires .scrollEdgeEffectStyle(.soft, for: .top)")
    for call in re.finditer(r"\.toolbarBackground(?:Visibility)?\s*\(", code):
        args = swift_call_arguments(code, call.end() - 1)
        if re.search(r"\bfor\s*:.*?\.navigationBar\b", args, re.S):
            errors.append(f"{rel}: remove {call.group()[:-1].strip()} and leave the navigation bar background to the system")
    return errors


def check_file_content(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_code = mask_swift(strip_debug_blocks(text), keep_strings=True)
    code_only = mask_swift(strip_debug_blocks(text), keep_strings=False)

    if rel in CHAT_STREAMS:
        violations.extend(_check_chat_top_edge(rel, code_only))

    for token in ROOM_CODE.get(rel, ()):
        if token not in code_only:
            violations.append(f"{rel}: missing room interaction `{token}`")
    if rel == "Chogumi/Features/Messages/DollarsViewModel.swift":
        submit = re.search(r"\bfunc\s+submit\s*\([^{}]*\{", code_only)
        if submit:
            body = _extract_brace_block(code_only, submit.end() - 1)
            send = re.search(r"\bdollarsRepository\.post\([^{}]*\)\s*\{", body)
            callback = _extract_brace_block(body, send.end() - 1) if send else ""
            if "try next.prepare(" not in callback or body.count("try next.prepare(") != 1:
                violations.append(f"{rel}: prepare the receipt baseline only in the beforeSend callback")
    if rel in ("Chogumi/Features/Messages/DollarsScreen.swift", "Chogumi/Features/Messages/RoomReader.swift"):
        if re.search(r"\.scrollPosition\s*\(\s*\$reader\s*\.|\.scrollTo\s*\(\s*edge:\s*\.bottom\b", code_only):
            violations.append(f"{rel}: avoid scroll feedback from shared bindings or forced edge jumps")
    if rel.endswith("/RoomBubble.swift"):
        skeleton = code_only.partition("struct RoomSkeleton:")[2]
        if re.search(r"\bScrollView\s*[{(]|\.scrollDisabled\s*\(", skeleton):
            violations.append(f"{rel}: loading bubbles must share the interactive room scroll view")
    if rel == "Chogumi/Features/Messages/RoomReader.swift":
        if re.search(r"\.scrollTo\s*\(\s*id:\s*last\s*,\s*anchor:\s*\.bottom\s*\)", code_only):
            violations.append(f"{rel}: follow the bottom edge instead of the estimated last row")
    if rel == "Chogumi/Features/Messages/DollarsScreen.swift":
        if re.search(r"\.navigationSubtitle\s*\(|placement\s*:\s*\.principal\b", code_only):
            violations.append(f"{rel}: keep the single native Dollars title without a subtitle or custom title stack")
        menu = re.search(r"\b(?:func|var)\s+attachmentMenu\b[^{]*\{", code_only)
        actions = _extract_brace_block(code_only, menu.end() - 1) if menu else ""
        if not re.search(r"\bMenu\s*\{", actions) or "showPicker = true" not in actions or "model.notes.masked.toggle()" not in actions:
            violations.append(f"{rel}: keep photos and text masking in the native attachment menu")
        if not re.search(r"if\s+action\s*==\s*\.send\s*\{\s*Button\b[^{}]*\{\s*recordingRequest\s*=\s*true", actions):
            violations.append(f"{rel}: offer menu recording only when the send arrow replaces the microphone")
        if re.search(r"\bpanel\s*=\s*\.attach\b", code_only):
            violations.append(f"{rel}: the attachment button must not present a sheet")
        if not re.search(r"\.overlay\s*\(\s*alignment:\s*\.bottom\s*\)\s*\{\s*RoomNavigation\s*\(", code_only):
            violations.append(f"{rel}: reading controls belong in a bottom overlay above the message stream")
        composer = code_only.partition("private var composer:")[2]
        if re.search(r"\.background\s*\(\s*ChogumiColors\.canvas\b", composer):
            violations.append(f"{rel}: keep the composer backdrop transparent")
        if re.search(r"\.id\s*\(\s*(?:generation|reader\.bottomGeneration)\s*\)", code_only):
            violations.append(f"{rel}: preserve the chat scroll view during navigation")
        if not re.search(r"withAnimation\s*\([^{}]*\)\s*\{\s*position\s*=\s*reader\.requestedPosition", code_only):
            violations.append(f"{rel}: animate the local scroll position write for navigation")
        if re.search(r"\bRoomNavigation\s*\(", composer):
            violations.append(f"{rel}: reading controls must not increase composer height")
        if re.search(r"\.onChange\s*\(\s*of:\s*model\.(?:sent|notes\.pending)\b", code_only):
            violations.append(f"{rel}: a late receipt must never consume the next attachment")

    if rel == "Chogumi/Features/Messages/RoomRevision.swift" and "model.notes.draft" in code_only:
        violations.append(f"{rel}: editing a message must preserve the outgoing draft")
    if rel == "Chogumi/Features/Messages/RoomOAuth.swift":
        for token in ("event.source !== child", "event.origin !== origin", "data.type !== 'rymk_auth'", "data.state !== state"):
            if token not in prod_code:
                violations.append(f"{rel}: missing OAuth popup check `{token}`")
    for token, reason in REQUIRED_TOKENS_BY_FILE.get(rel, []):
        if token not in prod_code:
            violations.append(f"{rel}: missing required `{token}` ({reason})")

    for pattern, reason in FORBIDDEN_PATTERNS_BY_FILE.get(rel, []):
        if pattern.search(prod_code):
            violations.append(f"{rel}: forbidden pattern `{pattern.pattern}` ({reason})")

    if rel in ("Chogumi/Features/Messages/InboxViewModel.swift", "Chogumi/Features/Messages/PmConversationViewModel.swift"):
        if re.search(r"(?:try\??\s+)?await\s+tokenStore\.session\(", code_only):
            violations.append(f"{rel}: capture the message action session before scheduling the write")
    if rel == "Chogumi/Navigation/AppDestinationRegistry.swift" and "container.accountSession?.generation" in prod_code:
        violations.append(f"{rel}: credential renewal must preserve the inbox tab and chat identity")

    if rel == "Chogumi/Shell/PersonalSidebarView.swift":
        violations.extend(_check_sidebar_menu_row_contract(rel, code_only))
        violations.extend(_check_dollars_placement(rel, prod_code))

    if rel == "Chogumi/Features/Messages/InboxScreen.swift":
        violations.extend(_check_inbox_segmented_toolbar_stability(rel, code_only))

    if rel == "Chogumi/Features/Messages/PmConversationViewModel.swift":
        stage_idx = prod_code.find("func stageCurrentDraftIfPossible(")
        if stage_idx == -1:
            violations.append(
                f"{rel}: missing `func stageCurrentDraftIfPossible(` "
                "(PmConversationViewModel must gate draft staging on hasUserEditedCurrentTarget)"
            )
        else:
            next_func_idx = prod_code.find("\n    private func ", stage_idx + 1)
            stage_body = prod_code[stage_idx : next_func_idx if next_func_idx != -1 else len(prod_code)]
            if "hasUserEditedCurrentTarget" not in stage_body:
                violations.append(
                    f"{rel}: `stageCurrentDraftIfPossible()` must check `hasUserEditedCurrentTarget` "
                    "so unhydrated empty fields never overwrite a saved draft"
                )

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []
    tracked = sorted(set(REQUIRED_TOKENS_BY_FILE) | set(FORBIDDEN_PATTERNS_BY_FILE) | set(ROOM_CODE))
    for rel in tracked:
        path = repo_root / rel
        if not path.exists():
            violations.append(f"{rel}: required file does not exist")
            continue
        violations.extend(check_file_content(rel, path.read_text(encoding="utf-8")))
    return violations


def main() -> int:
    violations = run()
    if violations:
        print(format_violations("messages_and_sidebar_suite", violations), file=sys.stderr)
        return 1
    print("[guard:messages_and_sidebar_suite] OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
