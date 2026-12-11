"""Unit tests for tools/guards/check_reader_suite.py."""

from __future__ import annotations

import unittest

from tools.guards.check_reader_suite import check_file_content


class CheckReaderSuiteTests(unittest.TestCase):
    def test_index_screen_forbids_wheel_controls_and_reactions(self) -> None:
        bad = """
        struct IndexScreen {
            var body: some View {
                WheelCapsulePicker()
                ChogumiBinarySlidingSwitch()
                ChogumiCommentFloorView(allowedReactions: commonReactions)
                CommentFloorExpansionStore()
                ChogumiReplyThumbDock()
                IndexDetailsPresentation.route
                IndexEditorSheet()
                IndexEntryCommentSheet()
                IndexLinkSheet()
                .onMove(perform: nil)
                reactionsOf(surface: s)
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Reader/IndexScreen.swift", bad)
        self.assertTrue(any("WheelCapsulePicker" in h for h in hits), hits)
        self.assertTrue(any("commonReactions" in h for h in hits), hits)

    def test_blog_screen_forbids_reactions_and_bottom_safe_area_bar(self) -> None:
        bad = """
        struct BlogScreen {
            var body: some View {
                ChogumiCommentFloorView(allowedReactions: commonReactions)
                CommentFloorExpansionStore()
                ChogumiReplyThumbDock()
                reactionsOf(surface: s)
                .scrollClipDisabled()
                .scrollEdgeEffectHidden(true, for: .bottom)
                .safeAreaBar(edge: .bottom) { EmptyView() }
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Reader/BlogScreen.swift", bad)
        self.assertTrue(any("safeAreaBar" in h for h in hits), hits)
        self.assertTrue(any("commonReactions" in h for h in hits), hits)

    def test_episode_discussion_forbids_permanent_composer_bar(self) -> None:
        bad = """
        struct EpisodeDiscussionScreen {
            var titleTuck = ChogumiScrollTuckModel()
            var body: some View {
                Text(verbatim: "EP 1")
                    .font(ChogumiTypography.navigationTitle)
                    .chogumiScrollTuckTitle(model: titleTuck)
                    .safeAreaBar(edge: .bottom) {
                        EpisodeReplyComposerBar()
                    }
            }
        }
        """
        hits = check_file_content("Chogumi/Features/SubjectDetail/EpisodeDiscussionScreen.swift", bad)
        self.assertEqual(len(hits), 2, hits)
        self.assertTrue(any("safeAreaBar" in h for h in hits), hits)
        self.assertTrue(any("EpisodeReplyComposerBar" in h for h in hits), hits)

    def test_blog_and_episode_discussion_require_scroll_tuck_title(self) -> None:
        missing_tuck_blog = """
        struct BlogScreen {
            var body: some View {
                EmptyView()
            }
        }
        """
        blog_hits = check_file_content("Chogumi/Features/Reader/BlogScreen.swift", missing_tuck_blog)
        self.assertTrue(any("ChogumiScrollTuckModel" in h for h in blog_hits), blog_hits)
        self.assertTrue(any(".chogumiScrollTuckTitle(" in h for h in blog_hits), blog_hits)
        self.assertTrue(any("ChogumiTypography.navigationTitle" in h for h in blog_hits), blog_hits)

        missing_tuck_ep = """
        struct EpisodeDiscussionScreen {
            var body: some View {
                EmptyView()
            }
        }
        """
        ep_hits = check_file_content("Chogumi/Features/SubjectDetail/EpisodeDiscussionScreen.swift", missing_tuck_ep)
        self.assertTrue(any("ChogumiScrollTuckModel" in h for h in ep_hits), ep_hits)
        self.assertTrue(any(".chogumiScrollTuckTitle(" in h for h in ep_hits), ep_hits)
        self.assertTrue(any("ChogumiTypography.navigationTitle" in h for h in ep_hits), ep_hits)

    def test_reader_presentation_requires_collapsed_default(self) -> None:
        bad = """
        public struct ReaderReplyComposerState {
            public init(isExpanded: Bool = true) {}
        }
        public final class ReaderReplyComposerStore {}
        public struct ReaderFloorAnchorState {}
        public final class ReaderFloorAnchorController {}
        public struct ReaderDraftPersistenceGate {}
        public enum IndexEntryPictureMode {}
        public struct ChogumiBinarySlidingSwitch {}
        public enum IndexDetailsPresentation {
            public static func showsCollectControl(for details: IndexDetailsBo?) -> Bool { false }
        }
        """
        hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiUI/ReaderPresentation.swift", bad)
        self.assertEqual(len(hits), 1)
        self.assertIn("isExpanded: Bool = false", hits[0])

    def test_view_models_require_draft_gate_comments_generation_and_load_all_retry(self) -> None:
        empty_vm = "final class DummyViewModel {}"
        self.assertTrue(
            any("ReaderDraftPersistenceGate" in h for h in check_file_content("Chogumi/Features/Reader/TopicViewModel.swift", empty_vm))
        )
        blog_hits = check_file_content("Chogumi/Features/Reader/BlogViewModel.swift", empty_vm)
        self.assertTrue(any("ReaderDraftPersistenceGate" in h for h in blog_hits), blog_hits)
        self.assertTrue(any("commentsLoadGeneration" in h for h in blog_hits), blog_hits)
        self.assertTrue(any("draftHelper.recordEdit(" in h for h in blog_hits), blog_hits)
        self.assertTrue(any("owner.session.sessionState == container.sessionState" in h for h in blog_hits), blog_hits)
        index_hits = check_file_content("Chogumi/Features/Reader/IndexViewModel.swift", empty_vm)
        self.assertTrue(any("ReaderDraftPersistenceGate" in h for h in index_hits), index_hits)
        self.assertTrue(any("retryFailedPage: true" in h for h in index_hits), index_hits)
        self.assertTrue(any("reconciledCategory(" in h for h in index_hits), index_hits)
        self.assertTrue(any("editorGeneration" in h for h in index_hits), index_hits)
        self.assertTrue(any("draftHelper.recordEdit(" in h for h in index_hits), index_hits)
        self.assertTrue(any("owner.session.sessionState == container.sessionState" in h for h in index_hits), index_hits)
        topic_hits = check_file_content("Chogumi/Features/Reader/TopicViewModel.swift", empty_vm)
        self.assertTrue(any("editPostGeneration" in h for h in topic_hits), topic_hits)
        self.assertTrue(any("stageTopicReplyDraft(" in h for h in topic_hits), topic_hits)
        self.assertTrue(any("unboundTopicDrafts" in h for h in topic_hits), topic_hits)
        self.assertTrue(any("owner.session.sessionState == container.sessionState" in h for h in topic_hits), topic_hits)
        ep_hits = check_file_content("Chogumi/Features/SubjectDetail/EpisodeDiscussionSheet.swift", empty_vm)
        self.assertTrue(any("ReaderDraftPersistenceGate" in h for h in ep_hits), ep_hits)
        self.assertTrue(any("draftHelper.recordEdit(" in h for h in ep_hits), ep_hits)
        self.assertTrue(any("owner.session.sessionState == container.sessionState" in h for h in ep_hits), ep_hits)

    def test_destination_registry_requires_all_three_reader_screens(self) -> None:
        bad = """
        struct AppDestinationRegistry {
            func view() {
                TopicScreen()
            }
        }
        """
        hits = check_file_content("Chogumi/Navigation/AppDestinationRegistry.swift", bad)
        self.assertEqual(len(hits), 2)
        self.assertTrue(any("BlogScreen(" in h for h in hits), hits)
        self.assertTrue(any("IndexScreen(" in h for h in hits), hits)

    def test_top_bar_soft_blur_navigation_title_blog_menu_and_episode_push_guards(self) -> None:
        bad_blog = """
        struct BlogScreen {
            var body: some View {
                Text(BlogReadingPresentation.compactTextSizeBadge(for: .standard))
            }
        }
        """
        blog_hits = check_file_content("Chogumi/Features/Reader/BlogScreen.swift", bad_blog)
        self.assertTrue(any("compactTextSizeBadge" in h for h in blog_hits), blog_hits)
        self.assertTrue(any(".scrollEdgeEffectStyle(.soft, for: .top)" in h for h in blog_hits), blog_hits)
        self.assertTrue(any("selectReadingTextSize(" in h for h in blog_hits), blog_hits)

        bad_topic = """
        struct TopicScreen {
            var body: some View {
                MetaText(["group", "12 小时前", "35 回复"])
            }
        }
        """
        topic_hits = check_file_content("Chogumi/Features/Reader/TopicScreen.swift", bad_topic)
        self.assertTrue(any("ChogumiTypography.navigationTitle" in h for h in topic_hits), topic_hits)
        self.assertTrue(any(".scrollEdgeEffectStyle(.soft, for: .top)" in h for h in topic_hits), topic_hits)
        self.assertTrue(any("MetaText" in h for h in topic_hits), topic_hits)

        bad_subject = """
        struct SubjectDetailScreen {
            var body: some View {
                EpisodeDiscussionSheet()
            }
        }
        """
        subject_hits = check_file_content("Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift", bad_subject)
        self.assertTrue(any("EpisodeDiscussionSheet" in h for h in subject_hits), subject_hits)
        self.assertTrue(any("navigation.onOpenEpisode(" in h for h in subject_hits), subject_hits)
        self.assertTrue(any("ChogumiTypography.navigationTitle" in h for h in subject_hits), subject_hits)

        bad_sheet = "struct EpisodeDiscussionSheet {}"
        sheet_hits = check_file_content("Chogumi/Features/SubjectDetail/EpisodeDiscussionSheet.swift", bad_sheet)
        self.assertTrue(any("struct\\s+EpisodeDiscussionSheet" in h for h in sheet_hits), sheet_hits)
        self.assertTrue(any(".scrollEdgeEffectStyle(.soft, for: .top)" in h for h in sheet_hits), sheet_hits)

    def test_guards_comment_floor_moderation_and_shared_report_sheet(self) -> None:
        bad_floor = "struct CommentFloorItemView { var body: some View { EmptyView().contextMenu { Button {} label: { EmptyView() } } } }\n"
        floor_hits = check_file_content("Chogumi/Features/Shared/CommentFloorView.swift", bad_floor)
        self.assertTrue(any("CommentFloorModerationPresentation(" in h for h in floor_hits), floor_hits)
        self.assertTrue(any("contextMenu" in h for h in floor_hits), floor_hits)

        bad_profile_sheet = "struct UserReportSheet: View { var body: some View { EmptyView() } }\n"
        profile_hits = check_file_content("Chogumi/Features/Profile/UserProfileSheetsView.swift", bad_profile_sheet)
        self.assertTrue(any("UserReportSheet" in h for h in profile_hits), profile_hits)

        bad_host = "final class CommentModerationController {}\n"
        host_hits = check_file_content("Chogumi/Features/Shared/CommentModerationHost.swift", bad_host)
        self.assertTrue(any("struct ModerationReportSheet" in h for h in host_hits), host_hits)
        self.assertTrue(any("expectedSession:" in h for h in host_hits), host_hits)
        self.assertTrue(any("reportRound" in h for h in host_hits), host_hits)
        self.assertTrue(any(".interactiveDismissDisabled(" in h for h in host_hits), host_hits)
        self.assertTrue(any(".failureNoticeHost(" in h for h in host_hits), host_hits)

        bad_subject_comm = "struct SubjectCommunitySectionView {}\n"
        sc_hits = check_file_content("Chogumi/Features/SubjectDetail/SubjectCommunitySectionView.swift", bad_subject_comm)
        self.assertTrue(any("surface: .subjectComments(" in h for h in sc_hits), sc_hits)
        self.assertTrue(any("onModerate:" in h for h in sc_hits), sc_hits)
        self.assertTrue(any("onShowReactionUsers:" in h for h in sc_hits), sc_hits)

    def test_guards_reaction_users_sheet_and_touch_overlay_across_surfaces(self) -> None:
        bad_floor = "struct CommentReactionVotersSheet {}\n"
        floor_hits = check_file_content("Chogumi/Features/Shared/CommentFloorView.swift", bad_floor)
        self.assertTrue(any("CommentReactionVotersSheet" in h for h in floor_hits), floor_hits)
        self.assertTrue(any("ChogumiReactionTouchOverlay(" in h for h in floor_hits), floor_hits)
        self.assertTrue(any("ChogumiLongPressInterceptingTouchView" in h for h in floor_hits), floor_hits)
        self.assertTrue(any("onShowReactionUsers:" in h for h in floor_hits), floor_hits)

        sheet_hits = check_file_content("Chogumi/Features/Shared/ReactionUsersSheet.swift", "struct Dummy {}\n")
        self.assertEqual(len(sheet_hits), 6, sheet_hits)
        self.assertTrue(any(".chogumiAnchoredSheetTransition(" in h for h in sheet_hits), sheet_hits)
        self.assertTrue(any(".matchedGeometryEffect(" in h for h in sheet_hits), sheet_hits)

        pres_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/ReactionUsersPresentation.swift",
            "enum Dummy {}\n",
        )
        self.assertEqual(len(pres_hits), 11, pres_hits)
        self.assertTrue(any("ReactionUsersZoomAnchor" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("ChogumiScrollGuardedLongPressRecognizer" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("ChogumiScrollSafeLongPressInspector" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("shouldReactionTouchRecognizeSimultaneously(" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("shouldReactionTouchBeRequiredToFail(" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("chogumiFloorTouchGate" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("absorbsTapWhenDisabled" in h for h in pres_hits), pres_hits)

        poll_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/ReactionPoll/ReactionPollPlugin.swift",
            "struct Dummy {}\n",
        )
        self.assertTrue(any(".chogumiZoomSource(" in h for h in poll_hits), poll_hits)

        for host_rel in (
            "Chogumi/Features/Reader/TopicScreen.swift",
            "Chogumi/Features/Reader/BlogScreen.swift",
            "Chogumi/Features/Reader/IndexScreen.swift",
            "Chogumi/Features/SubjectDetail/EpisodeDiscussionSheet.swift",
            "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift",
            "Chogumi/Features/Mono/MonoScreen.swift",
            "Chogumi/Features/Community/TimelineDetailSheetView.swift",
        ):
            host_hits = check_file_content(host_rel, "struct Dummy {}\n")
            self.assertTrue(any(".commentReactionUsersHost(" in h for h in host_hits), (host_rel, host_hits))
            self.assertTrue(any("onShowReactionUsers:" in h for h in host_hits), (host_rel, host_hits))

    def test_guards_scroll_safe_long_press_and_forbids_unconditional_simultaneity(self) -> None:
        bad_floor = """
        struct CommentFloorLongPressGesture {
            func make() -> UILongPressGestureRecognizer { UILongPressGestureRecognizer() }
            func gestureRecognizer(
                _ g: UIGestureRecognizer,
                shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
            ) -> Bool {
                true
            }
        }
        """
        floor_hits = check_file_content("Chogumi/Features/Shared/CommentFloorView.swift", bad_floor)
        self.assertTrue(any("chogumiScrollSafeLongPress" in h for h in floor_hits), floor_hits)
        self.assertTrue(any("UILongPressGestureRecognizer" in h for h in floor_hits), floor_hits)
        self.assertTrue(any("shouldRecognizeSimultaneouslyWith" in h for h in floor_hits), floor_hits)

        bad_reaction_touch = """
        public final class ChogumiLongPressInterceptingTouchView {
            let lp = UILongPressGestureRecognizer()
            func sim() -> Bool { otherGestureRecognizer is UIPanGestureRecognizer }
            func badReuse() -> Bool { ChogumiScrollSafeLongPressInspector.shouldRecognizeSimultaneously(a, with: b) }
        }
        """
        rt_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/ReactionUsersPresentation.swift",
            bad_reaction_touch,
        )
        self.assertTrue(any("UILongPressGestureRecognizer" in h for h in rt_hits), rt_hits)
        self.assertTrue(any("UIPanGestureRecognizer" in h for h in rt_hits), rt_hits)
        self.assertTrue(any("shouldRecognizeSimultaneously" in h for h in rt_hits), rt_hits)

        pres_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/CommentFloorPresentation.swift",
            "enum Empty {}\n",
        )
        self.assertTrue(any("ChogumiScrollSafeLongPressPolicy" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("ChogumiScrollGuardedLongPressRecognizer" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("ChogumiFloorTouchGate" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("func chogumiScrollSafeLongPress(" in h for h in pres_hits), pres_hits)

    def test_guards_own_index_collect_hiding_and_web_uncollect_fallback(self) -> None:
        bad_index_screen = """
        struct IndexScreen {
            var body: some View {
                if model.details != nil {
                    collectCountToolbarButton
                }
            }
        }
        """
        screen_hits = check_file_content("Chogumi/Features/Reader/IndexScreen.swift", bad_index_screen)
        self.assertTrue(any("model.canToggleCollection" in h for h in screen_hits), screen_hits)
        self.assertTrue(any("model\\.details\\s*!=\\s*nil" in h for h in screen_hits), screen_hits)

        vm_hits = check_file_content("Chogumi/Features/Reader/IndexViewModel.swift", "final class IndexViewModel {}\n")
        self.assertTrue(any("IndexDetailsPresentation.showsCollectControl(" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("canToggleCollection" in h for h in vm_hits), vm_hits)

        model_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiModel/IndexModels.swift", "public struct IndexDetailsBo {}\n")
        self.assertTrue(any("var canToggleCollection: Bool" in h for h in model_hits), model_hits)

        repo_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiData/IndexRepository.swift", "public final class IndexRepository {}\n")
        self.assertTrue(any(".onWebIfServerError(reason: .indexUncollectUnavailable)" in h for h in repo_hits), repo_hits)
        self.assertTrue(any("BgmWeb.indexUncollectPath(" in h for h in repo_hits), repo_hits)

        bad_mapper = "let x = IndexDetailsBo(isCollected: collectedAt != nil)\n"
        mapper_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiData/CommunityMonoIndexAndNoticeMappers.swift", bad_mapper)
        self.assertTrue(any("isCollected: (collectedAt ?? 0) > 0" in h for h in mapper_hits), mapper_hits)
        self.assertTrue(any("collectedAt\\s*!=\\s*nil" in h for h in mapper_hits), mapper_hits)

    def test_guards_cached_floor_reading_isolated_composer_and_floor_anchoring(self) -> None:
        bad_topic_screen = """
        struct TopicScreen {
            var body: some View {
                ScrollView {
                    ForEach(Array(reading.replies.enumerated()), id: \\.element.id) { _, _ in EmptyView() }
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) {
                    Text(model.composerStore.text)
                }
            }
        }
        """
        topic_hits = check_file_content("Chogumi/Features/Reader/TopicScreen.swift", bad_topic_screen)
        joined_topic = "\n".join(topic_hits)
        self.assertIn("composerStore", joined_topic)
        self.assertIn("scrollDismissesKeyboard", joined_topic)
        self.assertIn("enumerated", joined_topic)
        self.assertIn(".chogumiReplyComposerSheet(", joined_topic)
        self.assertIn(".ignoresSafeArea(.keyboard, edges: .bottom)", joined_topic)
        self.assertIn("ReaderFloorAnchorController(", joined_topic)
        self.assertIn(".onScrollPhaseChange", joined_topic)

        bad_vm = """
        final class TopicViewModel {
            var reading: FloorReading {
                FloorReading(allQuoteTargets: resolveQuoteTargets([]))
            }
        }
        """
        for rel in (
            "Chogumi/Features/Reader/TopicViewModel.swift",
            "Chogumi/Features/Reader/BlogViewModel.swift",
            "Chogumi/Features/Reader/IndexViewModel.swift",
            "Chogumi/Features/Community/TimelineViewModel.swift",
        ):
            vm_hits = check_file_content(rel, bad_vm)
            joined_vm = "\n".join(vm_hits)
            self.assertIn("FloorReadingCache(", joined_vm, (rel, vm_hits))
            self.assertIn("ReaderReplyComposerStore()", joined_vm, (rel, vm_hits))
            self.assertIn("resolveQuoteTargets", joined_vm, (rel, vm_hits))

        dock_hits = check_file_content("Chogumi/Features/Shared/ReplyThumbDockView.swift", "struct Empty {}\n")
        joined_dock = "\n".join(dock_hits)
        self.assertIn("composer.hasUnsentDraft", joined_dock)
        self.assertIn("func chogumiReplyComposerSheet(", joined_dock)
        self.assertIn("struct ReplyDockComposerSheetContent", joined_dock)


if __name__ == "__main__":
    unittest.main()
