"""Static contract guards for the reader suite (Topic, Blog, Index) and shared collapsed reply dock."""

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
    "Chogumi/Features/Shared/ReplyThumbDockView.swift": [
        ("struct ChogumiReplyThumbDock", "shared collapsed-by-default reply thumb dock must live in ReplyThumbDockView.swift"),
        ("GlassEffectContainer", "expanded reply dock must coordinate Liquid Glass surfaces via GlassEffectContainer"),
        ("makeLoginGate()", "collapsed reply button must route unauthenticated taps through LoginGate"),
        ("composer.hasUnsentDraft", "collapsed reply orb must observe only boolean hasUnsentDraft rather than raw draft text"),
        ("func chogumiReplyComposerSheet(", "ReplyThumbDockView must expose external .chogumiReplyComposerSheet modifier mounted outside ScrollView.safeAreaInset"),
        ("struct ReplyDockComposerSheetContent", "ReplyThumbDockView must isolate composer.text observation inside leaf ReplyDockComposerSheetContent"),
    ],
    "Chogumi/Features/Reader/TopicScreen.swift": [
        ("ChogumiCommentFloorView", "TopicScreen must reuse ChogumiCommentFloorView"),
        ("CommentFloorExpansionStore", "TopicScreen must lift floor expansion state via CommentFloorExpansionStore"),
        ("ChogumiReplyThumbDock", "TopicScreen must use collapsed-by-default ChogumiReplyThumbDock"),
        (".chogumiReplyComposerSheet(", "TopicScreen must host reply composer sheet outside ScrollView.safeAreaInset via .chogumiReplyComposerSheet"),
        (".ignoresSafeArea(.keyboard, edges: .bottom)", "TopicScreen scroll stage must isolate modal keyboard safe-area changes to prevent scroll offset jump on sheet dismiss"),
        ("ReaderFloorAnchorController(", "TopicScreen must anchor notification/quote jumps via shared ReaderFloorAnchorController"),
        (".onScrollPhaseChange", "TopicScreen must cancel active floor anchoring immediately when the user starts scrolling"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "TopicScreen must enable soft feathered top scroll edge blur"),
        (".scrollEdgeEffectHidden(true, for: .bottom)", "TopicScreen must hide bottom scroll edge blur behind thumb dock"),
        ("ChogumiTypography.navigationTitle", "TopicScreen principal jump title must use canonical ChogumiTypography.navigationTitle"),
        ("ownFloorActionsOf(", "TopicScreen must compute own-post edit/delete actions via ownFloorActionsOf"),
        (".commentModerationHost(", "TopicScreen must host screen-level comment moderation via .commentModerationHost"),
        ("surface: model.surface", "TopicScreen comment floors must pass surface: model.surface for report target resolution"),
        ("onModerate:", "TopicScreen comment floors must wire onModerate: to the shared CommentModerationController"),
        (".commentReactionUsersHost(", "TopicScreen must host screen-level ReactionUsersSheet via .commentReactionUsersHost"),
        ("onShowReactionUsers:", "TopicScreen comment floors must wire onShowReactionUsers: to ReactionUsersState"),
    ],
    "Chogumi/Features/Reader/BlogScreen.swift": [
        ("ChogumiCommentFloorView", "BlogScreen must reuse ChogumiCommentFloorView"),
        ("CommentFloorExpansionStore", "BlogScreen must lift floor expansion state via CommentFloorExpansionStore"),
        ("ChogumiReplyThumbDock", "BlogScreen must use collapsed-by-default ChogumiReplyThumbDock"),
        (".chogumiReplyComposerSheet(", "BlogScreen must host reply composer sheet outside ScrollView.safeAreaInset via .chogumiReplyComposerSheet"),
        (".ignoresSafeArea(.keyboard, edges: .bottom)", "BlogScreen scroll stage must isolate modal keyboard safe-area changes"),
        ("ReaderFloorAnchorController(", "BlogScreen must anchor notification/quote jumps via shared ReaderFloorAnchorController"),
        (".onScrollPhaseChange", "BlogScreen must cancel active floor anchoring immediately when the user starts scrolling"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "BlogScreen must enable soft feathered top scroll edge blur"),
        (".scrollEdgeEffectHidden(true, for: .bottom)", "BlogScreen must hide bottom scroll edge blur behind thumb dock"),
        ("reactionsOf(surface:", "BlogScreen must derive allowedReactions from reactionsOf(surface:) (empty)"),
        ("selectReadingTextSize(", "BlogScreen must host reading text size selector inside the trailing more menu"),
        (".scrollClipDisabled()", "BlogScreen horizontal subject reference strip must disable clip"),
        (".commentModerationHost(", "BlogScreen must host screen-level comment moderation via .commentModerationHost"),
        ("surface: model.surface", "BlogScreen comment floors must pass surface: model.surface"),
        ("onModerate:", "BlogScreen comment floors must wire onModerate: to the shared CommentModerationController"),
        ("ChogumiScrollTuckModel", "BlogScreen must track article masthead collapse with ChogumiScrollTuckModel"),
        (".chogumiScrollTuckTitle(", "BlogScreen principal title must use 28pt scroll-linked .chogumiScrollTuckTitle"),
        ("ChogumiTypography.navigationTitle", "BlogScreen collapsed navigation title must use canonical ChogumiTypography.navigationTitle"),
        (".commentReactionUsersHost(", "BlogScreen must host screen-level ReactionUsersSheet via .commentReactionUsersHost"),
        ("onShowReactionUsers:", "BlogScreen comment floors must wire onShowReactionUsers: to ReactionUsersState"),
    ],
    "Chogumi/Features/Reader/IndexScreen.swift": [
        ("ChogumiBinarySlidingSwitch", "IndexScreen must use native 2-segment ChogumiBinarySlidingSwitch for 收录 / 留言"),
        ("ChogumiCommentFloorView", "IndexScreen comments must reuse ChogumiCommentFloorView"),
        ("CommentFloorExpansionStore", "IndexScreen comments must lift floor expansion state via CommentFloorExpansionStore"),
        ("ChogumiReplyThumbDock", "IndexScreen comments must use collapsed-by-default ChogumiReplyThumbDock"),
        (".chogumiReplyComposerSheet(", "IndexScreen must host reply composer sheet outside List.safeAreaInset via .chogumiReplyComposerSheet"),
        (".ignoresSafeArea(.keyboard, edges: .bottom)", "IndexScreen scroll stage must isolate modal keyboard safe-area changes"),
        ("ReaderFloorAnchorController(", "IndexScreen must anchor quote jumps via shared ReaderFloorAnchorController"),
        (".onScrollPhaseChange", "IndexScreen must cancel active floor anchoring immediately when the user starts scrolling"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "IndexScreen must enable soft feathered top scroll edge blur"),
        ("ChogumiTypography.navigationTitle", "IndexScreen collapsed navigation title must use canonical ChogumiTypography.navigationTitle"),
        ("reactionsOf(surface:", "IndexScreen comments must derive allowedReactions from reactionsOf(surface:) (empty)"),
        ("IndexDetailsPresentation", "IndexScreen must project 7-category morphology and tabs via IndexDetailsPresentation"),
        ("IndexEditorSheet", "IndexScreen must present IndexEditorSheet for own-index editing"),
        ("IndexEntryCommentSheet", "IndexScreen must present IndexEntryCommentSheet for entry note editing"),
        ("IndexLinkSheet", "IndexScreen must present IndexLinkSheet for 7-category link collection"),
        (".onMove(", "IndexScreen must support native List drag-to-reorder on own indexes"),
        (".interactiveDismissDisabled(", "IndexScreen editor sheets must lock interactive dismissal while saving/adding"),
        (".commentModerationHost(", "IndexScreen must host screen-level comment moderation via .commentModerationHost"),
        ("surface: model.surface", "IndexScreen comment floors must pass surface: model.surface"),
        ("onModerate:", "IndexScreen comment floors must wire onModerate: to the shared CommentModerationController"),
        (".commentReactionUsersHost(", "IndexScreen must host screen-level ReactionUsersSheet via .commentReactionUsersHost"),
        ("onShowReactionUsers:", "IndexScreen comment floors must wire onShowReactionUsers: to ReactionUsersState"),
        ("model.canToggleCollection", "IndexScreen must gate top-bar collect button on model.canToggleCollection so own indexes hide the collect button"),
    ],
    "Chogumi/Features/Reader/TopicViewModel.swift": [
        ("FloorReadingCache(", "TopicViewModel must cache FloorReading via FloorReadingCache instead of recomputing in body"),
        ("ReaderReplyComposerStore()", "TopicViewModel must isolate composer draft state via ReaderReplyComposerStore"),
        ("ReaderDraftPersistenceGate", "TopicViewModel must guard target-switch draft writes with ReaderDraftPersistenceGate"),
        ("editPostGeneration", "TopicViewModel must associate own-post edit requests with editPostGeneration"),
        ("stageTopicReplyDraft(", "TopicViewModel must stage topic reply drafts via DraftRepository.stageTopicReplyDraft"),
        ("unboundTopicDrafts", "TopicViewModel must buffer topic reply edits typed before draftOwner resolves"),
        ("owner.session.sessionState == container.sessionState", "TopicViewModel must verify bound owner session matches container.sessionState before restoring"),
    ],
    "Chogumi/Features/Reader/BlogViewModel.swift": [
        ("FloorReadingCache(", "BlogViewModel must cache FloorReading via FloorReadingCache instead of recomputing in body"),
        ("ReaderReplyComposerStore()", "BlogViewModel must isolate composer draft state via ReaderReplyComposerStore"),
        ("ReaderDraftPersistenceGate", "BlogViewModel must guard target-switch draft writes with ReaderDraftPersistenceGate"),
        ("commentsLoadGeneration", "BlogViewModel must share commentsLoadGeneration across loadAll and refreshCommentsOnly"),
        ("draftHelper.recordEdit(", "BlogViewModel must route edits through debounced, unbound-safe CommentReplyDraftHelper.recordEdit"),
        ("owner.session.sessionState == container.sessionState", "BlogViewModel must verify bound owner session matches container.sessionState before restoring"),
    ],
    "Chogumi/Features/Reader/IndexViewModel.swift": [
        ("FloorReadingCache(", "IndexViewModel must cache commentReading via FloorReadingCache instead of recomputing in body"),
        ("ReaderReplyComposerStore()", "IndexViewModel must isolate composer draft state via ReaderReplyComposerStore"),
        ("ReaderDraftPersistenceGate", "IndexViewModel must guard target-switch draft writes with ReaderDraftPersistenceGate"),
        ("retryFailedPage: true", "IndexViewModel retryLoadAllEntries must clear loadMoreError by issuing loadMore before resuming loop"),
        ("IndexDetailsPresentation.reconciledCategory(", "IndexViewModel must reconcile selectedCategory when refreshed details empty the active category"),
        ("editorGeneration", "IndexViewModel must isolate editor save completions via editorGeneration"),
        ("draftHelper.recordEdit(", "IndexViewModel must route edits through debounced, unbound-safe CommentReplyDraftHelper.recordEdit"),
        ("owner.session.sessionState == container.sessionState", "IndexViewModel must verify bound owner session matches container.sessionState before restoring"),
        ("IndexDetailsPresentation.showsCollectControl(", "IndexViewModel must derive canToggleCollection via IndexDetailsPresentation.showsCollectControl"),
        ("canToggleCollection", "IndexViewModel.toggleCollect must guard canToggleCollection before and after LoginGate"),
    ],
    "Chogumi/Features/SubjectDetail/EpisodeDiscussionScreen.swift": [
        ("ChogumiScrollTuckModel", "EpisodeDiscussionScreen must track episode summary card collapse with ChogumiScrollTuckModel"),
        (".chogumiScrollTuckTitle(", "EpisodeDiscussionScreen principal title must use 28pt scroll-linked .chogumiScrollTuckTitle"),
        ("ChogumiTypography.navigationTitle", "EpisodeDiscussionScreen collapsed navigation title must use canonical ChogumiTypography.navigationTitle"),
    ],
    "Chogumi/Features/SubjectDetail/EpisodeDiscussionSheet.swift": [
        ("FloorReadingCache(", "EpisodeDiscussionModel must cache FloorReading via FloorReadingCache"),
        ("ReaderReplyComposerStore()", "EpisodeDiscussionModel must isolate composer draft state via ReaderReplyComposerStore"),
        ("struct EpisodeThreadContentView", "EpisodeDiscussionSheet.swift must define EpisodeThreadContentView"),
        ("ChogumiReplyThumbDock", "EpisodeDiscussionSheet must reuse collapsed-by-default ChogumiReplyThumbDock"),
        (".chogumiReplyComposerSheet(", "EpisodeThreadContentView must host reply composer sheet outside ScrollView.safeAreaInset via .chogumiReplyComposerSheet"),
        (".ignoresSafeArea(.keyboard, edges: .bottom)", "EpisodeThreadContentView scroll stage must isolate modal keyboard safe-area changes"),
        ("ReaderFloorAnchorController(", "EpisodeThreadContentView must anchor notification/quote jumps via shared ReaderFloorAnchorController"),
        (".onScrollPhaseChange", "EpisodeThreadContentView must cancel active floor anchoring immediately when the user starts scrolling"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "EpisodeThreadContentView must enable soft feathered top scroll edge blur"),
        (".scrollEdgeEffectHidden(true, for: .bottom)", "EpisodeThreadContentView must hide bottom scroll edge blur behind thumb dock"),
        (".onScrollGeometryChange(", "EpisodeThreadContentView must report scroll offset for EpisodeDiscussionScreen title tuck"),
        ("ReaderDraftPersistenceGate", "EpisodeDiscussionModel must guard target-switch draft writes with ReaderDraftPersistenceGate"),
        ("draftHelper.recordEdit(", "EpisodeDiscussionModel must route edits through debounced, unbound-safe CommentReplyDraftHelper.recordEdit"),
        ("owner.session.sessionState == container.sessionState", "EpisodeDiscussionModel must verify bound owner session matches container.sessionState before restoring"),
        (".commentModerationHost(", "EpisodeThreadContentView must host screen-level comment moderation via .commentModerationHost"),
        ("surface: .episode(", "EpisodeThreadContentView floors must pass surface: .episode(...)"),
        ("onModerate:", "EpisodeThreadContentView floors must wire onModerate: to the shared CommentModerationController"),
        (".commentReactionUsersHost(", "EpisodeThreadContentView must host screen-level ReactionUsersSheet via .commentReactionUsersHost"),
        ("onShowReactionUsers:", "EpisodeThreadContentView floors must wire onShowReactionUsers: to ReactionUsersState"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift": [
        ("ChogumiTypography.navigationTitle", "SubjectDetailScreen principal title must use canonical ChogumiTypography.navigationTitle"),
        ("navigation.onOpenEpisode(", "SubjectDetailScreen must push EpisodeDiscussionScreen as a subpage instead of presenting a bottom sheet"),
        (".commentModerationHost(", "SubjectDetailScreen must host screen-level comment moderation via .commentModerationHost"),
        (".commentReactionUsersHost(", "SubjectDetailScreen must host screen-level ReactionUsersSheet via .commentReactionUsersHost"),
        ("onShowReactionUsers:", "SubjectDetailScreen must wire onShowReactionUsers: into SubjectCommunitySectionView"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectCommunitySectionView.swift": [
        ("surface: .subjectComments(", "SubjectCommunitySectionView floors must pass surface: .subjectComments(...) (Block only, no Report)"),
        ("onModerate:", "SubjectCommunitySectionView floors must wire onModerate: to the shared CommentModerationController"),
        ("onShowReactionUsers:", "SubjectCommunitySectionView floors must forward onShowReactionUsers:"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectEpisodesScreen.swift": [
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SubjectEpisodesScreen must enable soft feathered top scroll edge blur"),
        ("navigation.onOpenEpisode(", "SubjectEpisodesScreen must push EpisodeDiscussionScreen as a subpage instead of presenting a bottom sheet"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectSecondaryCommunityScreens.swift": [
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SubjectSecondaryCommunityScreens must enable soft feathered top scroll edge blur"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectRelationsScreen.swift": [
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SubjectRelationsScreen must enable soft feathered top scroll edge blur"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectPeopleScreen.swift": [
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SubjectPeopleScreen must enable soft feathered top scroll edge blur"),
        ("MonoPresentation.uniqueSubjectVoiceActors(", "SubjectPeopleScreen must deduplicate character CVs via MonoPresentation.uniqueSubjectVoiceActors"),
        ("MonoPresentation.subjectVoiceActorBadgeText(", "SubjectPeopleScreen CV +N label must derive from MonoPresentation.subjectVoiceActorBadgeText"),
        ("Menu {", "SubjectPeopleScreen multi-CV row must mount native SwiftUI Menu on the existing CV +N label"),
        ("sourceSubjectId: subjectId", "SubjectPeopleScreen character taps must forward sourceSubjectId: subjectId so originating work CV pins first"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectStatsScreen.swift": [
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SubjectStatsScreen must enable soft feathered top scroll edge blur"),
    ],
    "Chogumi/Features/Mono/MonoViewModel.swift": [
        ("FloorReadingCache(", "MonoViewModel must cache commentReading via FloorReadingCache instead of recomputing on every body evaluation"),
        ("preferredSubjectId: sourceSubjectId", "MonoViewModel must pass sourceSubjectId to MonoPresentation.heroPresentation so originating work CV pins first"),
        ("isVoiceActorsSheetPresented", "MonoViewModel must manage multi-VA sheet presentation via isVoiceActorsSheetPresented"),
    ],
    "Chogumi/Features/Mono/MonoScreen.swift": [
        ("ChogumiTypography.navigationTitle", "MonoScreen principal title must use canonical ChogumiTypography.navigationTitle"),
        (".ignoresSafeArea(.keyboard, edges: .bottom)", "MonoScreen must isolate modal keyboard safe-area changes so dismissing MonoReplyComposerSheet never jumps scroll position"),
        (".commentModerationHost(", "MonoScreen must host screen-level comment moderation via .commentModerationHost"),
        (".commentReactionUsersHost(", "MonoScreen must host screen-level ReactionUsersSheet via .commentReactionUsersHost"),
        ("onShowReactionUsers:", "MonoScreen must wire onShowReactionUsers: into MonoCommentsSectionView"),
        ("MonoVoiceActorsSheet(", "MonoScreen must host native MonoVoiceActorsSheet for multi-VA characters"),
        ("isVoiceActorsSheetPresented", "MonoScreen must bind MonoVoiceActorsSheet to model.isVoiceActorsSheetPresented"),
        ("sourceSubjectId:", "MonoScreen must accept optional sourceSubjectId for originating-work CV prioritization"),
    ],
    "Chogumi/Features/Mono/MonoSecondaryViewsAndSheets.swift": [
        ("surface: .mono(", "MonoCommentsSectionView floors must pass surface: .mono(...)"),
        ("onModerate:", "MonoCommentsSectionView floors must wire onModerate: to the shared CommentModerationController"),
        ("onShowReactionUsers:", "MonoCommentsSectionView floors must forward onShowReactionUsers:"),
        ("ForEach(displayed,", "MonoCommentsSectionView LazyVStack must iterate displayed directly with constant single-view rows"),
        ("struct MonoVoiceActorsSheet:", "MonoSecondaryViewsAndSheets must define native medium-detent MonoVoiceActorsSheet"),
        (".presentationDetents([.medium, .large])", "MonoVoiceActorsSheet must present at [.medium, .large] detents"),
        (".presentationDragIndicator(.visible)", "MonoVoiceActorsSheet must display a visible drag indicator"),
        ("actor.isOriginatingWork", "MonoVoiceActorsSheet must highlight originating work voice actor when preferredSubjectId matched"),
    ],
    "Chogumi/Features/Community/TimelineDetailSheetView.swift": [
        (".chogumiReplyComposerSheet(", "TimelineDetailSheetView must host reply composer sheet outside ScrollView.safeAreaInset via .chogumiReplyComposerSheet"),
        (".ignoresSafeArea(.keyboard, edges: .bottom)", "TimelineDetailSheetView scroll stage must isolate modal keyboard safe-area changes"),
        ("ReaderFloorAnchorController(", "TimelineDetailSheetView must anchor quote jumps via shared ReaderFloorAnchorController"),
        (".onScrollPhaseChange", "TimelineDetailSheetView must cancel active floor anchoring immediately when the user starts scrolling"),
        (".commentModerationHost(", "TimelineDetailSheetView must host comment moderation via .commentModerationHost"),
        ("surface: .timeline(", "TimelineDetailSheetView floors must pass surface: .timeline(...)"),
        ("onModerate:", "TimelineDetailSheetView floors must wire onModerate: to the shared CommentModerationController"),
        (".commentReactionUsersHost(", "TimelineDetailSheetView must host ReactionUsersSheet for both timeline item and reply floors"),
        ("openTimeline(", "TimelineDetailSheetView main reaction bar must open ReactionUsersSheet on long-press"),
        ("onShowReactionUsers:", "TimelineDetailSheetView must wire onShowReactionUsers: on both main item and reply floors"),
    ],
    "Chogumi/Features/Community/TimelineViewModel.swift": [
        ("FloorReadingCache(", "TimelineViewModel must cache detailReading via FloorReadingCache instead of recomputing in body"),
        ("ReaderReplyComposerStore()", "TimelineViewModel must isolate detail reply draft state via ReaderReplyComposerStore"),
    ],
    "Chogumi/Features/Profile/UserProfileScreen.swift": [
        (".moderationReportSheet(", "UserProfileScreen must reuse shared ModerationReportSheet via .moderationReportSheet"),
    ],
    "Chogumi/Features/Shared/CommentModerationHost.swift": [
        ("final class CommentModerationController", "shared comment/user moderation controller must live in CommentModerationHost.swift"),
        ("struct ModerationReportSheet", "single shared report sheet must live in CommentModerationHost.swift"),
        ("func commentModerationHost(", "CommentModerationHost.swift must provide .commentModerationHost modifier"),
        ("func moderationReportSheet(", "CommentModerationHost.swift must provide .moderationReportSheet modifier for UserProfileScreen reuse"),
        ("expectedSession:", "CommentModerationController must pass expectedSession to report and blocklist writes"),
        ("reportRound", "CommentModerationController must invalidate stale in-flight report submissions via reportRound"),
        ("addUserToBlocklist(", "CommentModerationController must invoke userRepository.addUserToBlocklist"),
        (".interactiveDismissDisabled(", "ModerationReportSheet must lock interactive dismiss while submitting"),
        (".failureNoticeHost(", "ModerationReportSheet must mount an in-sheet FailureNoticeHost so submission errors stay visible"),
    ],
    "Chogumi/Features/Shared/CommentFloorView.swift": [
        ("ReaderFloorAnchorState.isFloorVisible(", "高亮主楼与楼中楼须按实际视口计算可见性"),
        ("setFloorVisible(", "高亮楼层须将可见性回传给当前页面的定位控制器"),
        ("CommentFloorModerationPresentation(", "CommentFloorView must compute moderation popover gating via shared CommentFloorModerationPresentation"),
        ("surface:", "ChogumiCommentFloorView must accept optional CommentSurface for floor report target resolution"),
        ("onModerate:", "ChogumiCommentFloorView must expose onModerate callback for popover report/block actions"),
        ("onShowReactionUsers:", "ChogumiCommentFloorView must expose onShowReactionUsers callback for long-press reaction users drawer"),
        ("ChogumiReactionTouchOverlay(", "CommentFloorReactionsRowView chips must use ChogumiReactionTouchOverlay to isolate long-press from floor popover"),
        ("ChogumiLongPressInterceptingTouchView", "CommentFloorView must ignore touches inside ChogumiLongPressInterceptingTouchView"),
        ("chogumiScrollSafeLongPress", "CommentFloorView must use shared .chogumiScrollSafeLongPress so right-edge scrollbar scrubbing and active UIScrollView scrolling never misfire the reaction popover"),
        ("ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress(", "CommentFloorGestureModifier must gate post-long-press reply taps via ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress("),
        ("floorTouchGate.shouldSuppressFloorTap(", "CommentFloorGestureModifier must suppress floor reply taps when a child reaction chip or poll option handled the touch"),
        (".environment(\\.chogumiFloorTouchGate, floorTouchGate)", "CommentFloorItemView must inject floor-scoped ChogumiFloorTouchGate to isolate reaction and poll touches from reply taps"),
        ("CommentFloorMetrics.reactionChipHitExpansion", "CommentFloorReactionChipView must expand ChogumiReactionTouchOverlay hit zone via CommentFloorMetrics.reactionChipHitExpansion to eliminate inter-chip tap-through"),
        (".chogumiZoomSource(", "CommentFloorReactionChipView must bind chogumiZoomSource for anchored reaction users sheet zoom"),
    ],
    "Chogumi/Features/Shared/ReactionUsersSheet.swift": [
        ("struct ReactionUsersSheet:", "shared reaction users sheet must live in ReactionUsersSheet.swift"),
        ("ChogumiPersonGridItem(", "ReactionUsersSheet must reuse shared ChogumiPersonGridItem avatar grid"),
        ("BgmWeb.userAvatarURL(", "ReactionUsersSheet must resolve member avatars via BgmWeb.userAvatarURL"),
        ("func commentReactionUsersHost(", "ReactionUsersSheet.swift must expose .commentReactionUsersHost modifier"),
        (".chogumiAnchoredSheetTransition(", "ReactionUsersSheet must mount unified chogumiAnchoredSheetTransition"),
        (".matchedGeometryEffect(", "ReactionUsersSheet filter bar must animate active smiley pill with matchedGeometryEffect"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/ReactionUsersPresentation.swift": [
        ("public final class ReactionUsersState", "screen-level ReactionUsersState must live in ReactionUsersPresentation.swift"),
        ("public struct ReactionUsersSheetProjection:", "pure ReactionUsersSheetProjection must live in ReactionUsersPresentation.swift"),
        ("public struct ReactionUsersZoomAnchor:", "zoom source anchor for reaction users sheet must live in ReactionUsersPresentation.swift"),
        ("public final class ChogumiLongPressInterceptingTouchView:", "long-press touch interceptor UIView must live in ReactionUsersPresentation.swift"),
        ("public struct ChogumiReactionTouchOverlay:", "shared reaction chip/poll long-press overlay must live in ReactionUsersPresentation.swift"),
        ("ChogumiScrollGuardedLongPressRecognizer", "ChogumiLongPressInterceptingTouchView must use ChogumiScrollGuardedLongPressRecognizer to avoid right-edge scrollbar and active scroll conflicts"),
        ("ChogumiScrollSafeLongPressInspector", "ChogumiLongPressInterceptingTouchView must delegate touch/scroll/simultaneity checks to ChogumiScrollSafeLongPressInspector"),
        ("shouldReactionTouchRecognizeSimultaneously(", "ChogumiLongPressInterceptingTouchView must use dedicated reaction simultaneity policy that forbids recognizing simultaneously with parent tap gestures"),
        ("shouldReactionTouchBeRequiredToFail(", "ChogumiLongPressInterceptingTouchView must require ancestor non-scroll gestures to fail before recognizing"),
        ("chogumiFloorTouchGate", "ChogumiReactionTouchOverlay must bind ChogumiFloorTouchGate from environment so child touches always suppress parent floor reply taps"),
        ("absorbsTapWhenDisabled", "ChogumiLongPressInterceptingTouchView must keep tap absorption active while disabled/mutating to prevent tap-through"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/ReactionPoll/ReactionPollPlugin.swift": [
        (".chogumiZoomSource(", "ReactionPollOptionRow must bind chogumiZoomSource for anchored reaction users sheet zoom"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/CommentFloorPresentation.swift": [
        ("public enum CommentFloorModerationAction:", "ChogumiUI must expose CommentFloorModerationAction"),
        ("public struct CommentFloorModerationPresentation:", "ChogumiUI must expose pure testable CommentFloorModerationPresentation"),
        ("public struct ModerationReportDraft:", "ChogumiUI must expose pure testable ModerationReportDraft with 2000-char cap and dynamic titles"),
        ("public struct ModerationBlockConfirm:", "ChogumiUI must expose ModerationBlockConfirm"),
        ("floorReportTargetOf(", "CommentFloorModerationPresentation must delegate report target mapping to ChogumiModel.floorReportTargetOf"),
        ("public enum ChogumiScrollSafeLongPressPolicy", "ChogumiUI must centralize pure testable scrollbar grab-zone and active-scroll exclusion policy in ChogumiScrollSafeLongPressPolicy"),
        ("public final class ChogumiScrollGuardedLongPressRecognizer:", "ChogumiUI must provide shared UIKit ChogumiScrollGuardedLongPressRecognizer with in-flight scroll cancellation"),
        ("public enum ChogumiScrollSafeLongPressInspector", "ChogumiUI must provide shared UIKit ChogumiScrollSafeLongPressInspector for UIScrollView & ScrollIndicator inspection"),
        ("public final class ChogumiFloorTouchGate", "ChogumiUI must expose per-floor ChogumiFloorTouchGate for isolating child reaction/poll touches from floor reply taps"),
        ("func chogumiScrollSafeLongPress(", "ChogumiUI must expose shared .chogumiScrollSafeLongPress( View modifier"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/DesignTokens.swift": [
        ("static let navigationTitle:", "ChogumiTypography must expose canonical navigationTitle constant for top-bar text"),
    ],
    "Chogumi/Navigation/AppDestinationRegistry.swift": [
        ("TopicScreen(", "AppDestinationRegistry must wire .topic to TopicScreen"),
        ("BlogScreen(", "AppDestinationRegistry must wire .blog to BlogScreen"),
        ("IndexScreen(", "AppDestinationRegistry must wire .index to IndexScreen"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/ReaderPresentation.swift": [
        ("isExpanded: Bool = false", "ReaderReplyComposerState must default to collapsed (isExpanded = false)"),
        ("public final class ReaderReplyComposerStore", "ChogumiUI must expose fine-grained @Observable ReaderReplyComposerStore to decouple draft keystrokes from reader screens"),
        ("public struct ReaderFloorAnchorState", "ChogumiUI must expose pure testable ReaderFloorAnchorState for layout-settled floor anchoring"),
        ("public final class ReaderFloorAnchorController", "ChogumiUI must expose non-@Observable ReaderFloorAnchorController"),
        ("previousHeight: CGFloat? = nil", "ReaderFloorAnchorState/Controller.handleContentHeightChanged must accept previousHeight baseline so first height shifts compute exact deltas"),
        ("func consumePendingPositiveGrowth(", "ReaderFloorAnchorState must consume pending positive growth while keeping isScrollActionPending active for follow-up echo absorption"),
        ("struct ReaderDraftPersistenceGate", "ChogumiUI must expose ReaderDraftPersistenceGate for target-switch draft safety"),
        ("enum IndexEntryPictureMode", "IndexDetailsPresentation must explicitly differentiate poster/avatar/none morphologies"),
        ("struct ChogumiBinarySlidingSwitch", "ChogumiUI must provide native 2-segment ChogumiBinarySlidingSwitch"),
        ("func showsCollectControl(", "IndexDetailsPresentation must expose showsCollectControl(for:) delegating to IndexDetailsBo.canToggleCollection"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiModel/CommunityModels.swift": [
        ("public func quotablePostsOf(", "ChogumiModel must centralize quotablePostsOf(_:) for FloorReadingCache"),
        ("public struct FloorReadingCache", "ChogumiModel must provide single-source FloorReadingCache to avoid per-keystroke quote target recomputation"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiModel/IndexModels.swift": [
        ("var canToggleCollection: Bool", "IndexDetailsBo must expose single-source-of-truth canToggleCollection (!isOwn)"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiData/IndexRepository.swift": [
        (".onWebIfServerError(reason: .indexUncollectUnavailable)", "IndexRepository.setCollected must fall back to web session erase_collect with read-back verification on 5xx uncollect"),
        ("BgmWeb.indexUncollectPath(", "IndexRepository.setCollected web fallback must route through BgmWeb.indexUncollectPath"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiData/CommunityMonoIndexAndNoticeMappers.swift": [
        ("isCollected: (collectedAt ?? 0) > 0", "P1IndexDTO.toDetailsBo must treat collectedAt <= 0 as uncollected"),
    ],
}

FORBIDDEN_PATTERNS_BY_FILE: dict[str, list[tuple[re.Pattern[str], str]]] = {
    "Chogumi/Features/Reader/TopicScreen.swift": [
        (re.compile(r"\.safeAreaBar\(\s*edge\s*:\s*\.bottom\b"), "TopicScreen must not use full-width bottom safeAreaBar curtain"),
        (re.compile(r"\bMetaText\s*\("), "TopicScreen header must not repeat group/time/reply-count MetaText already shown in nav bar, #1 floor, and replies divider"),
        (re.compile(r"\b(?:composerState|composerStore)\.text\b"), "TopicScreen.body must never read composer draft text (causes full-page BBCode/quote re-eval on every keystroke)"),
        (re.compile(r"\.scrollDismissesKeyboard\s*\("), "TopicScreen has no inline text fields; omit .scrollDismissesKeyboard to avoid sheet keyboard dismissal scroll jumps"),
        (re.compile(r"ForEach\s*\(\s*Array\s*\(\s*reading\.(?:replies|floors)\.enumerated\s*\("), "TopicScreen LazyVStack ForEach must iterate reading.replies directly with constant single-view rows (avoid ForEach slow path)"),
    ],
    "Chogumi/Features/Reader/TopicViewModel.swift": [
        (re.compile(r"\bresolveQuoteTargets\s*\("), "TopicViewModel must delegate quote resolution to FloorReadingCache instead of recomputing in a getter"),
    ],
    "Chogumi/Features/Reader/BlogScreen.swift": [
        (re.compile(r"\.safeAreaBar\(\s*edge\s*:\s*\.bottom\b"), "BlogScreen must not use full-width bottom safeAreaBar curtain"),
        (re.compile(r"\b(?:commonReactions|subjectCollectReactions)\b"), "Blog comments have zero server reactions; never pass commonReactions/subjectCollectReactions"),
        (re.compile(r"\bcompactTextSizeBadge\b"), "BlogScreen must place reading text size inside the trailing more menu instead of a standalone Aa toolbar button"),
        (re.compile(r"\b(?:composerState|composerStore)\.text\b"), "BlogScreen.body must never read composer draft text"),
        (re.compile(r"\.scrollDismissesKeyboard\s*\("), "BlogScreen has no inline text fields; omit .scrollDismissesKeyboard"),
        (re.compile(r"ForEach\s*\(\s*Array\s*\(\s*reading\.floors\.enumerated\s*\("), "BlogScreen LazyVStack ForEach must iterate reading.floors directly with constant single-view rows"),
    ],
    "Chogumi/Features/Reader/BlogViewModel.swift": [
        (re.compile(r"\bresolveQuoteTargets\s*\("), "BlogViewModel must delegate quote resolution to FloorReadingCache instead of recomputing in a getter"),
    ],
    "Chogumi/Features/Reader/IndexScreen.swift": [
        (re.compile(r"\.safeAreaBar\(\s*edge\s*:\s*\.bottom\b"), "IndexScreen must not use full-width bottom safeAreaBar curtain"),
        (re.compile(r"\b(?:WheelCapsulePicker|ChogumiWheelPagerStage)\b"), "IndexScreen binary pane switcher must never use 3-slot cyclic wheel controls"),
        (re.compile(r"\b(?:commonReactions|subjectCollectReactions)\b"), "Index comments have zero server reactions; never pass commonReactions/subjectCollectReactions"),
        (re.compile(r"\bif\s+model\.details\s*!=\s*nil\b"), "IndexScreen must never gate collect toolbar button on `model.details != nil`; use `model.canToggleCollection`"),
        (re.compile(r"\b(?:composerState|composerStore)\.text\b"), "IndexScreen.body must never read composer draft text"),
        (re.compile(r"\.scrollDismissesKeyboard\s*\("), "IndexScreen has no inline text fields; omit .scrollDismissesKeyboard"),
        (re.compile(r"ForEach\s*\(\s*Array\s*\(\s*reading\.floors\.enumerated\s*\("), "IndexScreen comments ForEach must iterate reading.floors directly with constant single-view rows"),
    ],
    "Chogumi/Features/Reader/IndexViewModel.swift": [
        (re.compile(r"\bresolveQuoteTargets\s*\("), "IndexViewModel must delegate quote resolution to FloorReadingCache instead of recomputing in a getter"),
    ],
    "Chogumi/Features/Community/TimelineDetailSheetView.swift": [
        (re.compile(r"\bdetailReplyComposer\.text\b"), "TimelineDetailSheetView.body must never read composer draft text"),
        (re.compile(r"\.scrollDismissesKeyboard\s*\("), "TimelineDetailSheetView has no inline text fields; omit .scrollDismissesKeyboard"),
        (re.compile(r"ForEach\s*\(\s*Array\s*\(\s*reading\.floors\.enumerated\s*\("), "TimelineDetailSheetView LazyVStack ForEach must iterate reading.floors directly with constant single-view rows"),
    ],
    "Chogumi/Features/Community/TimelineViewModel.swift": [
        (re.compile(r"\bresolveQuoteTargets\s*\("), "TimelineViewModel must delegate quote resolution to FloorReadingCache instead of recomputing in a getter"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiData/CommunityMonoIndexAndNoticeMappers.swift": [
        (re.compile(r"isCollected\s*:\s*collectedAt\s*!=\s*nil"), "P1IndexDTO.toDetailsBo must not use `collectedAt != nil` (collectedAt == 0 is uncollected)"),
    ],
    "Chogumi/Features/SubjectDetail/EpisodeDiscussionScreen.swift": [
        (re.compile(r"\.safeAreaBar\(\s*edge\s*:\s*\.bottom\b"), "EpisodeDiscussionScreen must not use full-width bottom safeAreaBar curtain"),
        (re.compile(r"\bEpisodeReplyComposerBar\b"), "EpisodeDiscussionScreen must not mount permanently expanded EpisodeReplyComposerBar"),
    ],
    "Chogumi/Features/SubjectDetail/EpisodeDiscussionSheet.swift": [
        (re.compile(r"\.safeAreaBar\(\s*edge\s*:\s*\.bottom\b"), "EpisodeDiscussionSheet must not use full-width bottom safeAreaBar curtain"),
        (re.compile(r"\bEpisodeReplyComposerBar\b"), "EpisodeDiscussionSheet must delete and never mount EpisodeReplyComposerBar"),
        (re.compile(r"\bstruct\s+EpisodeDiscussionSheet\b"), "Episode discussion must be pushed as EpisodeDiscussionScreen subpage, never presented as EpisodeDiscussionSheet"),
        (re.compile(r"\bresolveQuoteTargets\s*\("), "EpisodeDiscussionModel must delegate quote resolution to FloorReadingCache"),
        (re.compile(r"\.scrollDismissesKeyboard\s*\("), "EpisodeThreadContentView has no inline text fields; omit .scrollDismissesKeyboard"),
        (re.compile(r"ForEach\s*\(\s*Array\s*\(\s*reading\.floors\.enumerated\s*\("), "EpisodeThreadContentView LazyVStack ForEach must iterate reading.floors directly with constant single-view rows"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift": [
        (re.compile(r"\bEpisodeDiscussionSheet\("), "SubjectDetailScreen must push EpisodeDiscussionScreen instead of presenting EpisodeDiscussionSheet"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectEpisodesScreen.swift": [
        (re.compile(r"\bEpisodeDiscussionSheet\("), "SubjectEpisodesScreen must push EpisodeDiscussionScreen instead of presenting EpisodeDiscussionSheet"),
    ],
    "Chogumi/Features/Shared/CommentFloorView.swift": [
        (re.compile(r"\.contextMenu\b"), "CommentFloorView must keep LongPressGesture -> .popover and never attach .contextMenu (prevents gesture conflict)"),
        (re.compile(r"\bstruct\s+CommentReactionVotersSheet\b"), "CommentReactionVotersSheet must stay deleted; reuse screen-level ReactionUsersSheet"),
        (re.compile(r"\bUILongPressGestureRecognizer\s*\("), "CommentFloorView must not instantiate raw UILongPressGestureRecognizer; reuse shared .chogumiScrollSafeLongPress("),
        (re.compile(r"shouldRecognizeSimultaneouslyWith[\s\S]{0,160}\{\s*(?:return\s+)?true\s*\}"), "CommentFloorView must never unconditionally return true from shouldRecognizeSimultaneouslyWith"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/ReactionUsersPresentation.swift": [
        (re.compile(r"\bUILongPressGestureRecognizer\s*\("), "ChogumiLongPressInterceptingTouchView must instantiate ChogumiScrollGuardedLongPressRecognizer instead of raw UILongPressGestureRecognizer"),
        (re.compile(r"otherGestureRecognizer\s+is\s+UIPanGestureRecognizer"), "ChogumiLongPressInterceptingTouchView must not allow simultaneous recognition with UIPanGestureRecognizer"),
        (re.compile(r"ChogumiScrollSafeLongPressInspector\.shouldRecognizeSimultaneously\s*\("), "ChogumiLongPressInterceptingTouchView must not call floor-level shouldRecognizeSimultaneously( (which allows simultaneous UITapGestureRecognizer and causes reply tap-through)"),
    ],
    "Chogumi/Features/SubjectDetail/SubjectCommunitySectionView.swift": [
        (re.compile(r"ForEach\s*\(\s*Array\s*\(\s*commentsList\.items\.enumerated\s*\("), "SubjectCommunitySectionView LazyVStack ForEach must iterate commentsList.items directly with constant single-view rows"),
    ],
    "Chogumi/Features/Mono/MonoViewModel.swift": [
        (re.compile(r"\bMonoPresentation\.commentReading\s*\("), "MonoViewModel must cache commentReading via FloorReadingCache instead of recomputing MonoPresentation.commentReading in a getter"),
        (re.compile(r"\bresolveQuoteTargets\s*\("), "MonoViewModel must delegate quote resolution to FloorReadingCache"),
    ],
    "Chogumi/Features/Mono/MonoScreen.swift": [
        (re.compile(r"\.scrollDismissesKeyboard\s*\("), "MonoScreen has no inline text fields; omit .scrollDismissesKeyboard to avoid sheet keyboard dismissal scroll jumps"),
    ],
    "Chogumi/Features/Mono/MonoSecondaryViewsAndSheets.swift": [
        (re.compile(r"ForEach\s*\(\s*Array\s*\(\s*(?:displayed|floors|reading\.floors)\.enumerated\s*\("), "MonoCommentsSectionView LazyVStack ForEach must iterate displayed directly with constant single-view rows"),
    ],
    "Chogumi/Features/Profile/UserProfileSheetsView.swift": [
        (re.compile(r"\bstruct\s+UserReportSheet\b"), "UserReportSheet must stay deleted; reuse shared ModerationReportSheet in CommentModerationHost.swift"),
    ],
}

FLOOR_ANCHOR_SCREENS: tuple[str, ...] = (
    "Chogumi/Features/Reader/TopicScreen.swift",
    "Chogumi/Features/Reader/BlogScreen.swift",
    "Chogumi/Features/Reader/IndexScreen.swift",
    "Chogumi/Features/SubjectDetail/EpisodeDiscussionSheet.swift",
    "Chogumi/Features/Community/TimelineDetailSheetView.swift",
)

HANDLE_HEIGHT_CALL_RE = re.compile(r"\bfloorAnchorController\.handleContentHeightChanged\s*\(")
EPISODE_THREAD_VIEW_RE = re.compile(r"\bstruct\s+EpisodeThreadContentView\b[^{]*\{")
EPISODE_VIEW_FORBIDDEN_DRAFT_RE = re.compile(r"\b(?:composerStore\.text|composerText)\b")
INDEX_ANCHOR_CANCEL_KEYS: tuple[str, ...] = ("model.commentSort", "model.commentCreatorOnly")
EXECUTE_FUNC_RE = re.compile(r"\bfunc\s+execute\s*\([^{]*\{")


def _extract_brace_block(code: str, open_brace_index: int) -> str:
    """Return the substring from `{` through its matching `}` in masked Swift source."""
    if open_brace_index < 0 or open_brace_index >= len(code) or code[open_brace_index] != "{":
        return ""
    depth = 0
    for idx in range(open_brace_index, len(code)):
        ch = code[idx]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return code[open_brace_index : idx + 1]
    return ""


def _check_floor_anchor_previous_height(rel: str, code_only: str) -> list[str]:
    matches = list(HANDLE_HEIGHT_CALL_RE.finditer(code_only))
    if not matches:
        return [
            f"{rel}: missing `floorAnchorController.handleContentHeightChanged(..., previousHeight: ...)` call"
        ]
    violations: list[str] = []
    for match in matches:
        args = swift_call_arguments(code_only, match.end() - 1)
        if not re.search(r"\bpreviousHeight\s*:", args):
            violations.append(
                f"{rel}: `floorAnchorController.handleContentHeightChanged(...)` must forward `previousHeight:` so the first height change uses the exact delta"
            )
    return violations


def _check_index_sort_filter_anchor_cancel(rel: str, code_only: str) -> list[str]:
    violations: list[str] = []
    for key in INDEX_ANCHOR_CANCEL_KEYS:
        pattern = re.compile(rf"\.onChange\s*\(\s*of\s*:\s*{re.escape(key)}\s*\)\s*\{{")
        matched = False
        for match in pattern.finditer(code_only):
            block = _extract_brace_block(code_only, match.end() - 1)
            if "floorAnchorController.cancel()" in block:
                matched = True
                break
        if not matched:
            violations.append(
                f"{rel}: missing `.onChange(of: {key})` cancelling `floorAnchorController.cancel()`"
            )
    return violations


def _check_episode_thread_view_draft_isolation(rel: str, code_only: str) -> list[str]:
    match = EPISODE_THREAD_VIEW_RE.search(code_only)
    if not match:
        return []
    view_body = _extract_brace_block(code_only, match.end() - 1)
    if EPISODE_VIEW_FORBIDDEN_DRAFT_RE.search(view_body):
        return [
            f"{rel}: `EpisodeThreadContentView` must never read `composerStore.text` or `composerText` (causes full-thread re-evaluation on every keystroke)"
        ]
    return []


def _check_reader_anchor_followup_absorption(rel: str, code_only: str) -> list[str]:
    match = EXECUTE_FUNC_RE.search(code_only)
    if not match:
        return []
    exec_body = _extract_brace_block(code_only, match.end() - 1)
    violations: list[str] = []
    if "visiblePostId" not in exec_body:
        violations.append(f"{rel}: 末次校正须核对 visiblePostId，避免可见楼层重复滚动")
    if "consumePendingPositiveGrowth(" not in exec_body:
        violations.append(
            f"{rel}: `ReaderFloorAnchorController.execute` must consume pending positive growth via `consumePendingPositiveGrowth(` before calling `markScrollActionCompleted`"
        )
    for completion in re.finditer(r"\bmarkScrollActionCompleted\s*\(", exec_body):
        tail = exec_body[completion.end() :]
        next_settle = re.search(r"\bscheduleSettleExpirationCheck\s*\(", tail)
        segment = tail[: next_settle.start()] if next_settle else tail[:300]
        if re.search(r"\b(?:perform|performNonAnimatedScroll|scrollAndWait)\s*\(", segment):
            violations.append(
                f"{rel}: `ReaderFloorAnchorController.execute` must not trigger a follow-up scroll after `markScrollActionCompleted` (follow-up scroll and 50ms echo absorption must run while `isScrollActionPending == true`)"
            )
            break
    return violations


def check_file_content(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_code = mask_swift(strip_debug_blocks(text), keep_strings=True)
    code_only = mask_swift(strip_debug_blocks(text), keep_strings=False)

    for token, reason in REQUIRED_TOKENS_BY_FILE.get(rel, []):
        if token not in prod_code:
            violations.append(f"{rel}: missing required `{token}` ({reason})")

    for pattern, reason in FORBIDDEN_PATTERNS_BY_FILE.get(rel, []):
        if pattern.search(code_only):
            violations.append(f"{rel}: forbidden pattern `{pattern.pattern}` ({reason})")

    if rel in FLOOR_ANCHOR_SCREENS:
        if not re.search(r"\.environment\(\s*\\\.readerFloorAnchorController\s*,\s*floorAnchorController\s*\)", code_only):
            violations.append(f"{rel}: 阅读页须向楼层注入本页的 readerFloorAnchorController")
        violations.extend(_check_floor_anchor_previous_height(rel, code_only))

    if rel == "Chogumi/Features/Reader/IndexScreen.swift":
        violations.extend(_check_index_sort_filter_anchor_cancel(rel, code_only))

    if rel == "Chogumi/Features/SubjectDetail/EpisodeDiscussionSheet.swift":
        violations.extend(_check_episode_thread_view_draft_isolation(rel, code_only))

    if rel == "Packages/ChogumiKit/Sources/ChogumiUI/ReaderPresentation.swift":
        violations.extend(_check_reader_anchor_followup_absorption(rel, code_only))

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []
    targets = sorted(set(REQUIRED_TOKENS_BY_FILE) | set(FORBIDDEN_PATTERNS_BY_FILE))
    for rel in targets:
        path = repo_root / rel
        if not path.exists():
            violations.append(f"{rel}: required reader suite contract file is missing")
            continue
        violations.extend(check_file_content(rel, path.read_text(encoding="utf-8")))
    return violations


def main() -> int:
    return format_violations("reader_suite", run())


if __name__ == "__main__":
    sys.exit(main())
