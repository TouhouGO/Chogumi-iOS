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
        public enum TurnstileChallengeMessage {
            static let widgetFrameWidth: CGFloat = 304
            static let widgetFrameHeight: CGFloat = 73
            static let html = \"\"\"
            <meta name="viewport" content="width=device-width, initial-scale=1.0, user-scalable=no">
            <style>#widget, #widget > div { line-height: 0; font-size: 0; } #widget iframe { display: block; }</style>
            \"\"\"
        }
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
        public enum TurnstileChallengeMessage {
            static let widgetFrameWidth: CGFloat = 304
            static let widgetFrameHeight: CGFloat = 73
            static let html = \"\"\"
            <meta name="viewport" content="width=device-width, initial-scale=1.0, user-scalable=no">
            <style>#widget, #widget > div { line-height: 0; font-size: 0; } #widget iframe { display: block; }</style>
            \"\"\"
        }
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
                    .onChange(of: container.isLoginPresentationRequested) { _, isRequested in
                        guard isRequested else { return }
                        model.closeDetail()
                        model.dismissStatusComposer()
                    }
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
                    .chogumiZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: nil)
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Community/TimelineRowView.swift", bad_row)
        self.assertEqual(len(hits), 2, hits)
        self.assertTrue(any("groupCardRadius" in h for h in hits), hits)
        self.assertTrue(any("quoteWellRadius" in h for h in hits), hits)

    def test_timeline_row_zoom_source_requires_nil_corner_radius_and_forbids_non_nil(self) -> None:
        base = """
        struct TimelineEntryBodyView {
            var body: some View {
                let _ = TimelineLayoutMetrics.quoteBarWidth
                ChogumiFeatheredDivider()
                StackedAvatarCluster(items: [], avatarSize: 26, maxVisible: 4, ringColor: ChogumiColors.canvas)
                ChogumiGroupIconView()
                CommentSmileyGraphicView()
                SubjectPoster()
                subjectPosterJumpButton()
                ScrollView {}.scrollClipDisabled()
                __ZOOM_SOURCE__
            }
        }
        """
        good = base.replace(
            "__ZOOM_SOURCE__",
            "EmptyView().chogumiZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: nil)",
        )
        self.assertEqual(check_file_content("Chogumi/Features/Community/TimelineRowView.swift", good), [])

        bad_md = base.replace(
            "__ZOOM_SOURCE__",
            "EmptyView().chogumiZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: ChogumiRadius.md)",
        )
        hits_md = check_file_content("Chogumi/Features/Community/TimelineRowView.swift", bad_md)
        self.assertEqual(len(hits_md), 1, hits_md)
        self.assertIn("ChogumiRadius.md", hits_md[0])

        bad_literal = base.replace(
            "__ZOOM_SOURCE__",
            "EmptyView().chogumiZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: 12)",
        )
        hits_literal = check_file_content("Chogumi/Features/Community/TimelineRowView.swift", bad_literal)
        self.assertEqual(len(hits_literal), 1, hits_literal)
        self.assertIn("cornerRadius: 12", hits_literal[0])

        bad_omitted = base.replace(
            "__ZOOM_SOURCE__",
            "EmptyView().chogumiZoomSource(id: zoomSourceID, in: zoomNamespace)",
        )
        hits_omitted = check_file_content("Chogumi/Features/Community/TimelineRowView.swift", bad_omitted)
        self.assertEqual(len(hits_omitted), 1, hits_omitted)
        self.assertIn("cornerRadius: nil", hits_omitted[0])

        bad_missing = base.replace("__ZOOM_SOURCE__", "")
        hits_missing = check_file_content("Chogumi/Features/Community/TimelineRowView.swift", bad_missing)
        self.assertEqual(len(hits_missing), 1, hits_missing)
        self.assertIn("missing `.chogumiZoomSource", hits_missing[0])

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

    def test_turnstile_sheet_requires_web_session_bridge_origin_parser_inset_and_padded_frame(self) -> None:
        empty = "struct TurnstileChallengeSheet {}"
        hits = check_file_content("Chogumi/Features/Shared/TurnstileChallengeSheet.swift", empty)
        self.assertEqual(len(hits), 6, hits)
        self.assertTrue(any("contentInsetAdjustmentBehavior = .never" in h for h in hits), hits)
        self.assertTrue(any("widgetFrameWidth" in h for h in hits), hits)
        self.assertTrue(any("widgetFrameHeight" in h for h in hits), hits)

        unpadded = """
        struct TurnstileChallengeSheet {
            var body: some View {
                let _ = container.webSessionBridge.makeDataStore()
                webView.customUserAgent = NetworkConstants.webUserAgent
                webView.scrollView.contentInsetAdjustmentBehavior = .never
                let _ = TurnstileChallengeMessage.parse(data: nil, isMainFrame: true)
                EmptyView()
                    .frame(
                        width: TurnstileChallengeMessage.widgetWidth,
                        height: TurnstileChallengeMessage.widgetHeight
                    )
            }
        }
        """
        unpadded_hits = check_file_content("Chogumi/Features/Shared/TurnstileChallengeSheet.swift", unpadded)
        self.assertEqual(len(unpadded_hits), 4, unpadded_hits)
        self.assertTrue(any("widgetWidth" in h for h in unpadded_hits), unpadded_hits)
        self.assertTrue(any("widgetHeight" in h for h in unpadded_hits), unpadded_hits)
        self.assertTrue(any("widgetFrameWidth" in h for h in unpadded_hits), unpadded_hits)
        self.assertTrue(any("widgetFrameHeight" in h for h in unpadded_hits), unpadded_hits)

        good_sheet = """
        struct TurnstileChallengeSheet {
            var body: some View {
                let _ = container.webSessionBridge.makeDataStore()
                webView.customUserAgent = NetworkConstants.webUserAgent
                webView.scrollView.contentInsetAdjustmentBehavior = .never
                let _ = TurnstileChallengeMessage.parse(data: nil, isMainFrame: true)
                EmptyView()
                    .frame(
                        width: TurnstileChallengeMessage.widgetFrameWidth,
                        height: TurnstileChallengeMessage.widgetFrameHeight
                    )
            }
        }
        """
        self.assertEqual(check_file_content("Chogumi/Features/Shared/TurnstileChallengeSheet.swift", good_sheet), [])

    def test_community_presentation_requires_turnstile_block_iframe_zero_line_height_and_device_viewport(self) -> None:
        bad_turnstile = """
        public struct ChogumiGroupIconView {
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
            }
        }
        public enum TurnstileChallengeMessage {
            static let html = \"\"\"
            <meta name="viewport" content="width=\\(Int(widgetWidth)), initial-scale=1.0, user-scalable=no">
            <style>html, body { display: flex; align-items: center; overflow: hidden; }</style>
            \"\"\"
        }
        """
        hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiUI/CommunityPresentation.swift", bad_turnstile)
        self.assertEqual(len(hits), 7, hits)
        self.assertTrue(any("widgetFrameWidth" in h for h in hits), hits)
        self.assertTrue(any("widgetFrameHeight" in h for h in hits), hits)
        self.assertTrue(any("width=device-width" in h for h in hits), hits)
        self.assertTrue(any("line-height: 0" in h for h in hits), hits)
        self.assertTrue(any("font-size: 0" in h for h in hits), hits)
        self.assertTrue(any("#widget iframe { display: block; }" in h for h in hits), hits)
        self.assertTrue(any("forbidden pattern" in h and "viewport" in h for h in hits), hits)

    def test_timeline_view_model_requires_scope_policy_friend_badges_retry_gate_generation_and_draft_restore(self) -> None:
        empty = "final class TimelineViewModel {}"
        hits = check_file_content("Chogumi/Features/Community/TimelineViewModel.swift", empty)
        self.assertEqual(len(hits), 13, hits)
        self.assertTrue(any("TimelineFeedScope.resolvedScope(" in h for h in hits), hits)
        self.assertTrue(any("TimelineFeedScope.showsFriendBadge(" in h for h in hits), hits)
        self.assertTrue(any("friendsRepository.changes()" in h for h in hits), hits)
        self.assertTrue(any("shouldInvokeLoadMore" in h for h in hits), hits)
        self.assertTrue(any("detailSessionGeneration" in h for h in hits), hits)
        for gate in ("replyDraftGate", "statusDraftGate"):
            self.assertTrue(any(f"{gate}.restore(result)" in h for h in hits), hits)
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
            """
            struct UserTimelineScreen {
                var body: some View {
                    TimelinePaginationFooter()
                        .onChange(of: container.isLoginPresentationRequested) { _, isRequested in
                            guard isRequested else { return }
                            model.closeDetail()
                            model.dismissStatusComposer()
                        }
                }
            }
            """,
        )
        self.assertEqual(len(user_timeline_hits), 1, user_timeline_hits)
        self.assertIn("handleStatusComposerDismissed()", user_timeline_hits[0])

    def test_timeline_hosts_require_closing_sheets_when_login_presentation_is_requested(self) -> None:
        hosts = [
            (
                "Chogumi/Features/Community/TimelineFeedView.swift",
                """
                struct TimelineFeedView {
                    var body: some View {
                        ChogumiFeatheredDivider()
                        TimelinePaginationFooter()
                        ScrollView {}.scrollEdgeEffectStyle(.soft, for: .top)
                            .sheet(item: Binding(get: { model.activeDetailItem }, set: { if $0 == nil { model.closeDetail() } })) { _ in }
                            .sheet(isPresented: $x, onDismiss: { model.handleStatusComposerDismissed() }) {}
                            __LOGIN_OBSERVER__
                    }
                }
                """,
            ),
            (
                "Chogumi/Features/Profile/UserTimelineScreen.swift",
                """
                struct UserTimelineScreen {
                    var body: some View {
                        TimelinePaginationFooter()
                            .sheet(item: Binding(get: { model.activeDetailItem }, set: { if $0 == nil { model.closeDetail() } })) { _ in }
                            .sheet(isPresented: $x, onDismiss: { model.handleStatusComposerDismissed() }) {}
                            __LOGIN_OBSERVER__
                    }
                }
                """,
            ),
        ]

        valid_observer = """
        .onChange(of: container.isLoginPresentationRequested) { _, isRequested in
            guard isRequested else { return }
            if model.isDetailPresented {
                model.closeDetail()
            }
            if model.isStatusComposerPresented {
                model.dismissStatusComposer()
            }
        }
        """

        for rel, template in hosts:
            self.assertEqual(
                check_file_content(rel, template.replace("__LOGIN_OBSERVER__", valid_observer)),
                [],
            )

            missing_hits = check_file_content(rel, template.replace("__LOGIN_OBSERVER__", ""))
            self.assertEqual(len(missing_hits), 1, missing_hits)
            self.assertIn("isLoginPresentationRequested", missing_hits[0])

            empty_handler = ".onChange(of: container.isLoginPresentationRequested) { _, _ in }"
            empty_hits = check_file_content(rel, template.replace("__LOGIN_OBSERVER__", empty_handler))
            self.assertEqual(len(empty_hits), 3, empty_hits)
            self.assertTrue(any("closeDetail()" in h for h in empty_hits), empty_hits)
            self.assertTrue(any("dismissStatusComposer()" in h for h in empty_hits), empty_hits)

            missing_close_detail = """
            .onChange(of: container.isLoginPresentationRequested) { _, isRequested in
                if isRequested {
                    model.dismissStatusComposer()
                }
            }
            """
            no_detail_hits = check_file_content(rel, template.replace("__LOGIN_OBSERVER__", missing_close_detail))
            self.assertEqual(len(no_detail_hits), 1, no_detail_hits)
            self.assertIn("closeDetail()", no_detail_hits[0])

            missing_status_dismiss = """
            .onChange(of: container.isLoginPresentationRequested) { _, isRequested in
                if isRequested {
                    model.closeDetail()
                }
            }
            """
            no_status_hits = check_file_content(rel, template.replace("__LOGIN_OBSERVER__", missing_status_dismiss))
            self.assertEqual(len(no_status_hits), 1, no_status_hits)
            self.assertIn("dismissStatusComposer()", no_status_hits[0])

            unconditional = """
            .onChange(of: container.isLoginPresentationRequested) { _, _ in
                model.closeDetail()
                model.dismissStatusComposer()
            }
            """
            uncond_hits = check_file_content(rel, template.replace("__LOGIN_OBSERVER__", unconditional))
            self.assertEqual(len(uncond_hits), 1, uncond_hits)
            self.assertIn("requested flag", uncond_hits[0])

    def test_timeline_view_model_forbids_make_login_gate_inside_unauthenticated_branch(self) -> None:
        base_vm = """
        final class TimelineViewModel {
            func stub() {
                _ = TimelineFeedScope.resolvedScope(selected: .friends, isAuthenticated: container.isAuthenticated)
                _ = TimelineFeedScope.showsFriendBadge(for: 1, effectiveScope: .all, isAuthenticated: true, friendIds: [])
                _ = container.friendsRepository.changes()
                _ = TimelineScanBudget.shouldInvokeLoadMore(hasNextOffset: true, hasLoadMoreError: false, retryFailedPage: true)
                _ = detailSessionGeneration
                statusDraftGate.restore(result)
                replyDraftGate.restore(result)
                replyDraftGate.reset()
                restoreReplyDraft()
                _ = DraftRepository.timelineReplyDraftKey(timelineId: 1, postId: 0)
                _ = owner.session.sessionState == self.container.sessionState
            }
            func dismissStatusComposer() {}
            func handleStatusComposerDismissed() {}
            __EXTRA__
        }
        """

        good_extra = """
        func selectFeedScope(_ nextScope: TimelineFeedScope) {
            switch nextScope {
            case .friends:
                container.makeLoginGate().run { [weak self] in
                    self?.applyFeedScope(.friends)
                }
            case .all:
                applyFeedScope(.all)
            }
        }
        func handleSession() {
            if !container.isAuthenticated {
                closeDetail()
                return
            }
            container.makeLoginGate().run { [weak self] in
                self?.openStatusComposer()
            }
        }
        """
        self.assertEqual(
            check_file_content(
                "Chogumi/Features/Community/TimelineViewModel.swift",
                base_vm.replace("__EXTRA__", good_extra),
            ),
            [],
        )

        bad_cases = [
            (
                "compound_friends_not_auth",
                """
                func selectFeedScope(_ nextScope: TimelineFeedScope) {
                    if nextScope == .friends, !container.isAuthenticated {
                        container.makeLoginGate().run { [weak self] in
                            self?.applyFeedScope(.friends)
                        }
                        return
                    }
                }
                """,
            ),
            (
                "compound_optional_not_auth",
                """
                func selectDetailReplyTarget(_ target: ReaderReplyTarget?) {
                    if let target, !container.isAuthenticated {
                        let sessionGen = detailSessionGeneration
                        container.makeLoginGate().run { [weak self] in
                            guard let self, self.detailSessionGeneration == sessionGen else { return }
                            self.applyDetailReplyTarget(target)
                        }
                        return
                    }
                }
                """,
            ),
            (
                "explicit_false_comparison",
                """
                func f() {
                    if container.isAuthenticated == false {
                        container.makeLoginGate().run {}
                    }
                }
                """,
            ),
            (
                "if_authenticated_else_branch",
                """
                func f() {
                    if container.isAuthenticated {
                        applyFeedScope(.friends)
                    } else {
                        container.makeLoginGate().run {}
                    }
                }
                """,
            ),
            (
                "guard_authenticated_else_branch",
                """
                func f() {
                    guard container.isAuthenticated else {
                        container.makeLoginGate().run {}
                        return
                    }
                }
                """,
            ),
        ]

        for label, snippet in bad_cases:
            with self.subTest(case=label):
                hits = check_file_content(
                    "Chogumi/Features/Community/TimelineViewModel.swift",
                    base_vm.replace("__EXTRA__", snippet),
                )
                self.assertEqual(len(hits), 1, hits)
                self.assertIn("makeLoginGate().run", hits[0])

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
        self.assertEqual(len(hits), 7, hits)
        self.assertTrue(any("draftGate.restore(result)" in h for h in hits), hits)
        self.assertTrue(any("Menu" in h for h in hits), hits)
        self.assertTrue(any("GroupTopicTargetPickerPolicy." in h for h in hits), hits)
        self.assertTrue(any("isGroupPickerPresented" in h for h in hits), hits)
        self.assertTrue(any("GroupTopicTargetPickerSheet(" in h for h in hits), hits)
        self.assertTrue(any("ownerGeneration" in h for h in hits), hits)
        self.assertTrue(any("editingSession" in h for h in hits), hits)


if __name__ == "__main__":
    unittest.main()
