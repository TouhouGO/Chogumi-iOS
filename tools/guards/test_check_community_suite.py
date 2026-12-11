"""Unit tests for tools/guards/check_community_suite.py."""

from __future__ import annotations

import unittest

from tools.guards.check_community_suite import check_file_content


class CheckCommunitySuiteTests(unittest.TestCase):
    def test_circle_screen_forbids_toolbar_removing_title_bottom_safe_area_bar_underline_and_group_header(self) -> None:
        bad = """
        struct CircleScreen {
            var body: some View {
                WheelCapsulePicker(onReselectCurrent: {})
                let _ = router.rootTabRetapEvent
                let _ = TimelineFeedScope.shouldHighlightFilterIcon(effectiveScope: .friends, filter: .all, isAuthenticated: true)
                let _ = model.selectFeedScope(.all)
                ChogumiWheelPagerStage()
                ChogumiWheelPagerScrollStore()
                TimelineFeedView()
                ChogumiGroupIconView()
                GroupTopicComposerSheet()
                ChogumiUnderlineTabStrip()
                Text(verbatim: "我的小组新帖")
                let icon = "line.3.horizontal.decrease"
                let myTopicsIcon = "doc.plaintext"
                let _ = navigation.onOpenMyTopics()
                switch channel {
                case .timeline: EmptyView()
                default: break
                }
                EmptyView()
                    .chogumiWheelPagerScrollPosition(store: s, item: .groups)
                    .scrollClipDisabled()
                    .scrollEdgeEffectHidden(true, for: .all)
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    .toolbar(removing: .title)
                    .safeAreaBar(edge: .bottom) { EmptyView() }
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Community/CircleScreen.swift", bad)
        self.assertEqual(len(hits), 5, hits)
        self.assertTrue(any("toolbar" in h for h in hits), hits)
        self.assertTrue(any("safeAreaBar" in h for h in hits), hits)
        self.assertTrue(any("ChogumiUnderlineTabStrip" in h for h in hits), hits)
        self.assertTrue(any("我的小组新帖" in h for h in hits), hits)
        self.assertTrue(any("timeline" in h for h in hits), hits)

    def test_group_icon_forbids_star_fill_and_tabular_date_in_community_presentation(self) -> None:
        bad = """
        public struct ChogumiGroupIconView {
            let icon = Image(systemName: "star.fill")
            let pin = Image(systemName: "pin.fill")
            func extract() { _ = CoverAmbientPalette.extractAsync(from: img); _ = CoverAmbientPaletteCache.shared }
        }
        public struct ChogumiUnderlineTabStrip {
            var body: some View { EmptyView().scrollEdgeEffectHidden(true, for: .all) }
        }
        public struct ChogumiFeatheredDivider {}
        public struct ChogumiOpposingMetaRow {}
        public struct ChogumiPostReplyCountLabel {}
        public enum CommunityPresentation {
            static func demo() {
                _ = ChogumiTextFormatting.relativeTimeText(millis: 1, nowMillis: 2, timeZone: .current)
                _ = ChogumiTextFormatting.formatTabularPastDate(millis: 1, nowMillis: 2, timeZone: .current)
            }
        }
        public enum TurnstileChallengeMessage {}
        """
        hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiUI/CommunityPresentation.swift", bad)
        self.assertEqual(len(hits), 2, hits)
        self.assertTrue(any("star.fill" in h for h in hits), hits)
        self.assertTrue(any("formatTabularPastDate" in h for h in hits), hits)

    def test_underline_tab_strip_requires_hidden_scroll_edge_effect(self) -> None:
        missing_edge_hide = """
        public struct ChogumiGroupIconView {
            let pin = Image(systemName: "pin.fill")
            func extract() { _ = CoverAmbientPalette.extractAsync(from: img); _ = CoverAmbientPaletteCache.shared }
        }
        public struct ChogumiUnderlineTabStrip {}
        public struct ChogumiFeatheredDivider {}
        public struct ChogumiOpposingMetaRow {}
        public struct ChogumiPostReplyCountLabel {}
        public enum CommunityPresentation {
            static func demo() {
                _ = ChogumiTextFormatting.relativeTimeText(millis: 1, nowMillis: 2, timeZone: .current)
            }
        }
        public enum TurnstileChallengeMessage {}
        """
        hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/CommunityPresentation.swift",
            missing_edge_hide,
        )
        self.assertEqual(len(hits), 1, hits)
        self.assertIn("scrollEdgeEffectHidden", hits[0])

    def test_group_detail_forbids_bottom_safe_area_bar_and_bare_membership_text(self) -> None:
        bad_group = """
        struct GroupDetailScreen {
            var body: some View {
                ChogumiGroupIconView()
                ChogumiAmbientTopWashView()
                let _: CoverAmbientPalette? = nil
                GroupTopicComposerSheet()
                let joinedIcon = "person.crop.circle.badge.checkmark"
                let joinIcon = "person.crop.circle.badge.plus"
                CollapsibleTextBlock()
                MetaText([])
                Text(verbatim: "已加入")
                Text("").font(ChogumiTypography.navigationTitle)
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    .scrollEdgeEffectHidden(true, for: .bottom)
                    .chogumiNoticeBottomInset(76)
                    .safeAreaBar(edge: .bottom) { EmptyView() }
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Community/GroupDetailScreen.swift", bad_group)
        self.assertEqual(len(hits), 2, hits)
        self.assertTrue(any("safeAreaBar" in h for h in hits), hits)
        self.assertTrue(any("已加入" in h for h in hits), hits)

    def test_timeline_feed_forbids_underline_tab_strip_and_requires_feathered_divider(self) -> None:
        bad_feed = """
        struct TimelineFeedView {
            var body: some View {
                ChogumiUnderlineTabStrip()
                TimelinePaginationFooter()
                ScrollView {}.scrollEdgeEffectStyle(.soft, for: .top)
                    .sheet(isPresented: $x, onDismiss: { model.handleStatusComposerDismissed() }) {}
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Community/TimelineFeedView.swift", bad_feed)
        self.assertEqual(len(hits), 2, hits)
        self.assertTrue(any("ChogumiUnderlineTabStrip" in h for h in hits), hits)
        self.assertTrue(any("ChogumiFeatheredDivider" in h for h in hits), hits)

    def test_timeline_row_forbids_boxed_cards_and_recessed_quote_wells(self) -> None:
        bad_row = """
        struct TimelineRowView {
            var body: some View {
                let _ = TimelineLayoutMetrics.groupCardRadius
                let _ = TimelineLayoutMetrics.quoteWellRadius
                let _ = TimelineLayoutMetrics.quoteBarWidth
                ChogumiFeatheredDivider()
                StackedAvatarCluster(items: [], avatarSize: 26, maxVisible: 4, ringColor: ChogumiColors.canvas)
                ChogumiGroupIconView()
                CommentSmileyGraphicView()
                SubjectPoster()
                subjectPosterJumpButton()
                ScrollView {}.scrollClipDisabled()
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Community/TimelineRowView.swift", bad_row)
        self.assertEqual(len(hits), 2, hits)
        self.assertTrue(any("groupCardRadius" in h for h in hits), hits)
        self.assertTrue(any("quoteWellRadius" in h for h in hits), hits)

    def test_topic_row_requires_feathered_divider_opposing_meta_and_reply_count(self) -> None:
        empty = "struct CommunityTopicRowView {}"
        hits = check_file_content("Chogumi/Features/Community/CommunityTopicRowView.swift", empty)
        self.assertEqual(len(hits), 5, hits)
        self.assertTrue(any("ChogumiFeatheredDivider" in h for h in hits), hits)
        self.assertTrue(any("ChogumiOpposingMetaRow" in h for h in hits), hits)
        self.assertTrue(any("ChogumiPostReplyCountLabel" in h for h in hits), hits)

    def test_destination_registry_forbids_dead_circle_placeholder_and_friends_feed(self) -> None:
        bad = """
        struct AppDestinationRegistry {
            func view() {
                CircleScreen()
                GroupDetailScreen()
                AllGroupsScreen()
                FriendsFeedScreen()
                MyTopicsScreen()
                CircleShellPlaceholderRoot()
            }
        }
        """
        hits = check_file_content("Chogumi/Navigation/AppDestinationRegistry.swift", bad)
        self.assertEqual(len(hits), 2, hits)
        self.assertTrue(any("CircleShellPlaceholderRoot" in h for h in hits), hits)
        self.assertTrue(any("FriendsFeedScreen" in h for h in hits), hits)

    def test_turnstile_sheet_requires_web_session_bridge_and_origin_parser(self) -> None:
        empty = "struct TurnstileChallengeSheet {}"
        hits = check_file_content("Chogumi/Features/Shared/TurnstileChallengeSheet.swift", empty)
        self.assertEqual(len(hits), 3, hits)

    def test_timeline_view_model_requires_scope_policy_friend_badges_retry_gate_generation_and_draft_restore(self) -> None:
        empty = "final class TimelineViewModel {}"
        hits = check_file_content("Chogumi/Features/Community/TimelineViewModel.swift", empty)
        self.assertEqual(len(hits), 11, hits)
        self.assertTrue(any("TimelineFeedScope.resolvedScope(" in h for h in hits), hits)
        self.assertTrue(any("TimelineFeedScope.showsFriendBadge(" in h for h in hits), hits)
        self.assertTrue(any("friendsRepository.changes()" in h for h in hits), hits)
        self.assertTrue(any("shouldInvokeLoadMore" in h for h in hits), hits)
        self.assertTrue(any("detailSessionGeneration" in h for h in hits), hits)
        self.assertTrue(any("replyDraftGate.reset()" in h for h in hits), hits)
        self.assertTrue(any("DraftRepository.timelineReplyDraftKey(" in h for h in hits), hits)
        self.assertTrue(any("func dismissStatusComposer()" in h for h in hits), hits)
        self.assertTrue(any("func handleStatusComposerDismissed()" in h for h in hits), hits)
        self.assertTrue(any("owner.session.sessionState == self.container.sessionState" in h for h in hits), hits)

        bad_detail = """
        struct TimelineDetailSheetView {
            func card() { Text(verbatim: target.description) }
        }
        """
        detail_hits = check_file_content("Chogumi/Features/Community/TimelineDetailSheetView.swift", bad_detail)
        self.assertTrue(any("TimelineDetailContentPresentation.resolve(" in h for h in detail_hits), detail_hits)
        self.assertTrue(any("TimelineDetailContentPresentation.targetCommentBBCode(" in h for h in detail_hits), detail_hits)
        self.assertTrue(any("target.description" in h for h in detail_hits), detail_hits)

        status_sheet_hits = check_file_content(
            "Chogumi/Features/Community/TimelineStatusComposerSheet.swift",
            "struct TimelineStatusComposerSheet {}",
        )
        self.assertEqual(len(status_sheet_hits), 1, status_sheet_hits)
        self.assertIn("dismissStatusComposer()", status_sheet_hits[0])

        user_timeline_hits = check_file_content(
            "Chogumi/Features/Profile/UserTimelineScreen.swift",
            "struct UserTimelineScreen { var body: some View { TimelinePaginationFooter() } }",
        )
        self.assertEqual(len(user_timeline_hits), 1, user_timeline_hits)
        self.assertIn("handleStatusComposerDismissed()", user_timeline_hits[0])

    def test_group_topic_composer_forbids_inline_menu_and_requires_nested_picker_sheet(self) -> None:
        bad = """
        struct GroupTopicComposerSheet {
            var body: some View {
                Menu {
                    Button("A") {}
                } label: {
                    Text(verbatim: "A")
                }
                let _ = ReaderDraftPersistenceGate()
                let _ = TurnstileChallengeSheet()
                let _ = groupsLoadFailure
                func openSelectable() { _ = mayHaveReachedServer }
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Community/GroupTopicComposerSheet.swift", bad)
        self.assertEqual(len(hits), 6, hits)
        self.assertTrue(any("Menu" in h for h in hits), hits)
        self.assertTrue(any("GroupTopicTargetPickerPolicy." in h for h in hits), hits)
        self.assertTrue(any("isGroupPickerPresented" in h for h in hits), hits)
        self.assertTrue(any("GroupTopicTargetPickerSheet(" in h for h in hits), hits)
        self.assertTrue(any("ownerGeneration" in h for h in hits), hits)
        self.assertTrue(any("editingSession" in h for h in hits), hits)


if __name__ == "__main__":
    unittest.main()
