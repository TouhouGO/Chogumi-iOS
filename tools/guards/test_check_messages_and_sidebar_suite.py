"""Unit tests for tools/guards/check_messages_and_sidebar_suite.py."""

from __future__ import annotations

import unittest

from tools.guards.check_messages_and_sidebar_suite import check_file_content


class CheckMessagesAndSidebarSuiteTests(unittest.TestCase):
    def test_room_only_tracks_a_post_inside_the_send_callback(self) -> None:
        rel = "Chogumi/Features/Messages/DollarsViewModel.swift"
        track = "try next.prepare(id, history: history, persist: room.persist)"
        send = "try await container.dollarsRepository.post(post.wire, session: session)"
        for body, expected in ((f"{track}\n{send} {{}}", True), (f"{send} {{ {track} }}", False)):
            errors = check_file_content(rel, f"private func submit() async throws {{ {body} }}")
            self.assertEqual(any("beforeSend" in error for error in errors), expected)

    def test_dollars_is_one_authenticated_community_shortcut(self) -> None:
        source = """
        private var quickMenuItems: [SidebarMenuItem] {
            let all = [
                SidebarMenuItem(id: "friendsFeed", title: "好友动态"
                ),
                SidebarMenuItem(id: "dollars", title: "Dollars", destination: .dollars,
                    requiresAuth: true, requiresCommunity: true
                ),
                SidebarMenuItem(id: "fullSchedule", title: "每日放送"
                )
            ]
            return all.filter { item in
                if case .push(let destination) = item.action {
                    return destination.isAvailable(in: container.resolvedFeatures)
                }
                return true
            }
        }
        """

        def violations(code: str) -> list[str]:
            return [error for error in check_file_content("Chogumi/Shell/PersonalSidebarView.swift", code)
                    if "Dollars" in error]

        self.assertFalse(violations(source))
        self.assertTrue(violations(source.replace("requiresAuth: true", "requiresAuth: false")))
        self.assertTrue(violations(source.replace("requiresCommunity: true", "requiresCommunity: false")))
        self.assertTrue(violations(source.replace("friendsFeed", "other")))
        self.assertTrue(violations(source + source))
        self.assertTrue(violations(source.replace("destination.isAvailable(in: container.resolvedFeatures)", "true")))
        bad = check_file_content("Chogumi/Features/Messages/DollarsScreen.swift", "struct DollarsScreen {}")
        for token in ("ChatBubble(", "ChatComposerRow(", '.navigationTitle("Dollars")', "scenePhase == .active", "loginGate.run"):
            self.assertTrue(any(token in hit for hit in bad), bad)

    def test_dollars_title_uses_only_the_native_single_line(self) -> None:
        screen = "Chogumi/Features/Messages/DollarsScreen.swift"
        title = '.navigationTitle("Dollars")'
        for suffix, expected in (("", False), (' // .navigationSubtitle("隐藏")', False),
                                 ('.navigationSubtitle("所有人可见")', True), ("ToolbarItem(placement: .principal)", True)):
            errors = check_file_content(screen, title + suffix)
            self.assertEqual(any("single native Dollars title" in error for error in errors), expected)

    def test_room_oauth_and_revision_isolation(self) -> None:
        path = "Chogumi/Features/Messages/RoomOAuth.swift"
        for check in ("event.source !== child", "event.origin !== origin", "data.type !== 'rymk_auth'", "data.state !== state"):
            self.assertTrue(any(check in e for e in check_file_content(path, "// " + check)))
            self.assertFalse(any(check in e for e in check_file_content(path, 'let script = "' + check + '"')))
        revision = "Chogumi/Features/Messages/RoomRevision.swift"
        self.assertTrue(any("outgoing draft" in e for e in check_file_content(revision, "model.notes.draft = text")))
        self.assertFalse(any("outgoing draft" in e for e in check_file_content(revision, "// model.notes.draft")))

    def test_room_layout_and_reply_lifetime(self) -> None:
        for name, token in (
            ("DollarsScreen", "ForEach(model.lines)"),
            ("DollarsScreen", "await model.watchPresence()"),
            ("DollarsScreen", "withdrawing?.id == message.id"),
            ("RoomRevision", "model.revise(message, replacement: draft)"),
            ("RoomActions", "model.canManage(message)"),
            ("RoomAuthorization", "verification?.cancel()"),
            ("RoomOAuth", "bridge.makeIsolatedDataStore()"),
            ("RoomOAuth", "in: .defaultClient"),
            ("DollarsViewModel", "row.id == message.id"),
            ("DollarsViewModel", "DollarsLine.group("),
            ("DollarsScreen", "case .pending, .ready:"),
            ("DollarsScreen", ".chogumiHorizontalPanGesture"),
            ("DollarsScreen", "history == nil || draggingSkeleton"),
            ("DollarsScreen", "reader.forget(line.id)"),
            ("DollarsScreen", ".onChange(of: reader.latestRevision)"),
            ("DollarsScreen", "RoomReplyTile("),
            ("DollarsScreen", "GlassEffectContainer("),
            ("DollarsScreen", "reader.follow("),
            ("DollarsScreen", "reader.moved(to: viewport, loading: loading)"),
            ("DollarsScreen", "reader.requestedPosition.scrollTo(id: last, anchor: .bottom)"),
            ("DollarsScreen", ".scrollPosition($position)"),
            ("DollarsScreen", "showsMicrophone: action == .record"),
            ("DollarsScreen", "voice: { recordingRequest = true }"),
            ("DollarsScreen", "isSmileyPickerOpen: smileys, isSending: media.recording"),
            ("DollarsScreen", ".onChange(of: reader.scrollRevision)"),
            ("RoomReader", "viewport.bottomCorrection(after: previous)"),
            ("RoomReader", "guard atBottom, trail.depth == 0"),
            ("RoomReader", "!pendingLayout, !animating, !tracking, !navigating"),
            ("RoomReader", "phase == .tracking || phase == .interacting"),
            ("RoomReader", "revision == scrollRevision"),
            ("DollarsViewModel", "upload.task.cancel()"),
            ("DollarsViewModel", "!Task.isCancelled, uploadingID == attachmentID"),
            ("RoomSheet", "model.cancelUpload(media.attachmentID)"),
            ("DollarsScreen", ".frame(in: .named("),
            ("RoomReader", "offset + rect.minY - shift"),
            ("RoomBubble", "RoomReplyTile("),
            ("RoomBubble", "RoomMessageStack"),
            ("RoomReader", "DollarsTrail("),
            ("RoomReader", "requestedPosition.scrollTo(y: y)"),
            ("RoomReader", "requestedPosition.scrollTo(y: viewport.bottom)"),
            ("RoomSheet", "reader.back("),
            ("DollarsViewModel", "try next.stage("),
            ("DollarsScreen", ".topBarPinnedTrailing"),
            ("DollarsScreen", ".visibilityPriority(.high)"),
            ("DollarsScreen", "RoomPostBubble("),
            ("DollarsScreen", "model.notes.insertMention(message)"),
            ("DollarsScreen", ".confirmationDialog("),
            ("RoomActions", "ChogumiReactionPickerGridView("),
            ("RoomReactions", "ChogumiReactionTouchOverlay("),
            ("RoomReactions", "ReactionUsersSheet("),
            ("RoomSheet", "GlassEffectContainer(spacing: 0)"),
            ("RoomSheet", "returnsToLatest("),
            ("RoomSheet", ".safeAreaBar(edge: .top"),
            ("DollarsScreen", "BBCodeMaskRevealStore("),
            ("DollarsScreen", "contentKey: message.id"),
            ("RoomSheet", "DollarsUnread("),
            ("DollarsViewModel", "generation == room.editGeneration"),
            ("DollarsViewModel", "current.owner == container.accountSession"),
            ("DollarsViewModel", "room.activePosts.append("),
            ("DollarsViewModel", "room.queue.withLock"),
            ("DollarsViewModel", "try next.prepare("),
            ("DollarsViewModel", "updated.beforePaging("),
            ("DollarsViewModel", "updated.reconcile("),
            ("DollarsViewModel", "submitted()"),
        ):
            rel = "Chogumi/Features/Messages/" + name + ".swift"
            for source, expected in (("// " + token, True), ('let text = "' + token + '"', True), (token, False)):
                with self.subTest(name=name, token=token, source=source):
                    errors = check_file_content(rel, source)
                    self.assertEqual(any(token in error for error in errors), expected)

    def test_room_reading_buttons_float_independently_of_composer(self) -> None:
        screen = "Chogumi/Features/Messages/DollarsScreen.swift"
        overlay = ".overlay(alignment: .bottom) { RoomNavigation(model: model, reader: reader) }"
        for text, expected in (
            (overlay, False), ("// " + overlay, True), ('let sample = "' + overlay + '"', True),
            (".safeAreaBar(edge: .bottom) { RoomNavigation() }", True),
            (overlay + "\nprivate var composer: some View { RoomNavigation() }", True),
        ):
            with self.subTest(text=text):
                errors = check_file_content(screen, text)
                self.assertEqual(any("reading controls" in hit for hit in errors), expected)

    def test_room_preserves_the_scroll_view_and_animates_its_local_position(self) -> None:
        screen = "Chogumi/Features/Messages/DollarsScreen.swift"
        bubble = "Chogumi/Features/Messages/RoomBubble.swift"
        animation = "withAnimation(motion) { position = reader.requestedPosition }"
        for file, text, reason, expected in (
            (screen, animation, "local scroll position", False),
            (screen, "// " + animation, "local scroll position", True),
            (screen, "withAnimation(motion) { reader.latest() }", "local scroll position", True),
            (screen, ".id(generation)", "preserve the chat", True),
            (screen, ".id(line.id)", "preserve the chat", False),
            (screen, "private var composer: some View { v.background(ChogumiColors.canvas) }", "backdrop", True),
            (screen, "private var composer: some View { v.glassEffect() }", "backdrop", False),
            (bubble, "struct RoomSkeleton: View { ScrollView {} }", "loading bubbles", True),
            (bubble, "struct RoomSkeleton: View { VStack {} }", "loading bubbles", False),
        ):
            with self.subTest(text=text):
                self.assertEqual(any(reason in error for error in check_file_content(file, text)), expected)

    def test_room_must_not_seek_the_estimated_last_row_during_resize(self) -> None:
        reader = "Chogumi/Features/Messages/RoomReader.swift"
        screen = "Chogumi/Features/Messages/DollarsScreen.swift"
        line = "position.scrollTo(id: last, anchor: .bottom)"
        for file, source, expected in ((reader, line, True), (reader, "// " + line, False),
                                       (reader, line.replace("last", "target.id"), False), (screen, line, False)):
            errors = check_file_content(file, source)
            self.assertEqual(any("estimated last row" in hit for hit in errors), expected)

    def test_room_does_not_feed_scroll_updates_into_its_observable_reader(self) -> None:
        screen = "Chogumi/Features/Messages/DollarsScreen.swift"
        reader = "Chogumi/Features/Messages/RoomReader.swift"
        for file, source, expected in (
            (screen, ".scrollPosition($reader.position)", True),
            (screen, ".scrollPosition( $reader.requestedPosition )", True),
            (reader, "position.scrollTo(edge: .bottom)", True),
            (reader, "func align() { requestedPosition.scrollTo(edge: .bottom) }", True),
            (screen, ".scrollPosition($position)", False),
            (reader, "requestedPosition.scrollTo(y: y)", False),
            (screen, "// .scrollPosition($reader.position)", False),
        ):
            with self.subTest(source=source):
                errors = check_file_content(file, source)
                self.assertEqual(any("scroll feedback" in error for error in errors), expected)

    def test_room_attachment_menu_is_native_and_does_not_open_a_sheet(self) -> None:
        path = "Chogumi/Features/Messages/DollarsScreen.swift"
        menu = """private var attachmentMenu: some View {
            Menu {
                Button("选择图片") { showPicker = true }
                if action == .send { Button("录制语音") { recordingRequest = true } }
                Button("标记文字剧透") { model.notes.masked.toggle() }
            } label: { Image(systemName: "plus") }
        }"""
        for text, invalid in (
            (menu, False), (menu.replace("Menu {", "List {"), True),
            (menu.replace("showPicker = true", "/* showPicker = true */"), True),
            (menu.replace("model.notes.masked.toggle()", ""), True),
            (menu.replace("if action == .send", "if true"), True),
            (menu + "\nButton { panel = .attach }", True), (menu + "\n// panel = .attach", False),
        ):
            with self.subTest(text=text):
                errors = check_file_content(path, text)
                self.assertEqual(any("attachment menu" in error or "present a sheet" in error
                                     or "menu recording" in error for error in errors), invalid)

    def test_room_cannot_clear_media_on_late_receipt(self) -> None:
        source = ".onChange(of: model.sent) { _, _ in media.clear() }"
        for text, expected in ((source, True), ("// " + source, False)):
            errors = check_file_content("Chogumi/Features/Messages/DollarsScreen.swift", text)
            self.assertEqual(any("late receipt" in error for error in errors), expected)

    def test_chat_streams_require_soft_top_edge_without_bar_override(self) -> None:
        soft = ".scrollEdgeEffectStyle(.soft, for: .top)"
        canvas = ".toolbarBackground(ChogumiColors.canvas, for: .navigationBar)"
        visible = ".toolbarBackgroundVisibility(.visible, for: .navigationBar)"
        for screen, method in (("DollarsScreen", "stream"), ("PmConversationScreen", "messageStreamView")):
            path = f"Chogumi/Features/Messages/{screen}.swift"
            for edge in ("", ".scrollEdgeEffectStyle(.hard, for: .top)", ".scrollEdgeEffectStyle(.soft, for: .bottom)",
                         "// " + soft, f'let example = "{soft}"', soft):
                with self.subTest(screen=screen, edge=edge):
                    source = f"func {method}() -> some View {{ ScrollView {{ messages }}\n{edge}\n}}\nvar skeleton: some View {{ view{soft} }}"
                    self.assertEqual(any(soft in error for error in check_file_content(path, source)), edge != soft)
            for modifier, invalid in (
                (canvas, True), (visible, True), (canvas + "\n" + visible, True),
                (".toolbarBackground(.visible, for: .navigationBar)", True),
                (".toolbarBackground(Color.white.opacity(1),\n for: .navigationBar)", True),
                ("// " + visible, False), (f'let example = "{canvas}"', False),
                (".toolbarBackground(.visible, for: .bottomBar)", False), ("", False),
            ):
                with self.subTest(screen=screen, modifier=modifier):
                    source = f"func {method}() -> some View {{ ScrollView {{ messages }}{soft} }}\n{modifier}"
                    errors = check_file_content(path, source)
                    self.assertEqual(any("navigation bar background" in error for error in errors), invalid)

    def test_dollars_requires_profile_long_press_and_settings(self) -> None:
        screen = "Chogumi/Features/Messages/DollarsScreen.swift"
        settings = "Chogumi/Features/Settings/SettingsRatingsCommunityView.swift"
        router = "Chogumi/Navigation/AppRouter.swift"
        for file, token in (
            (screen, ".modifier(RoomSwipe("),
            (screen, "model.parent(ref)"),
            (screen, ".onScrollTargetVisibilityChange("),
            (screen, "insertMention: { mention(message) }"),
            (screen, "ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress("),
            (screen, "navigation.onOpenUser(message.userKey)"),
            (screen, ".defaultScrollAnchor(atBottom ? .bottom : nil, for: .sizeChanges)"),
            (settings, "container.selectShowDollars(nextValue)"),
            (router, "if case .dollars = self { return features.dollars }"),
        ):
            with self.subTest(file=file, token=token):
                self.assertTrue(any(token in e for e in check_file_content(file, "// " + token)))
                self.assertFalse(any(token in e for e in check_file_content(file, token)))

    def test_message_routes_keep_the_tab_and_writes_capture_the_tap_session(self) -> None:
        registry = "Chogumi/Navigation/AppDestinationRegistry.swift"
        bad = 'func sessionScopedViewId() -> String { "uid-\\(container.accountSession?.generation)" }'
        self.assertTrue(any("credential renewal" in hit for hit in check_file_content(registry, bad)))
        for name in ("InboxViewModel", "PmConversationViewModel"):
            rel = f"Chogumi/Features/Messages/{name}.swift"
            hits = check_file_content(rel, "Task { let expectedSession = try? await tokenStore.session() }")
            self.assertTrue(any("before scheduling" in hit for hit in hits), hits)

    def test_sidebar_forbids_theme_switcher_section_headers_and_separate_pm_entry(self) -> None:
        bad = """
        struct PersonalSidebarView {
            @ScaledMetric private var menuTitleFontSize: CGFloat = 18.5
            func demo() {
                let _ = ThemeMode.allCases
                container.updateThemeMode(.dark)
                let _ = ChogumiTypography.sectionTitle.bold()
                let _ = ChogumiTypography.actionPrimary
                let a = "站内短信"
                let b = "个人归档"
                let c = "快捷直达"
            }
            private func sidebarMenuRow(_ item: SidebarMenuItem) -> some View {
                let countText = ProfileShortcutKind.collections.count(in: user).map(String.init)
                let _ = item.trailingCount
                HStack {
                    Image(systemName: item.systemImage)
                        .font(.system(size: menuIconFontSize, weight: .medium, design: .default))
                        .foregroundStyle(ChogumiColors.inkPrimary)
                    Text(verbatim: item.title)
                        .font(ChogumiTypography.actionPrimary)
                    if let countText {
                        Text(verbatim: countText).font(ChogumiTypography.meta.monospacedDigit())
                    }
                }
            }
        }
        """
        hits = check_file_content("Chogumi/Shell/PersonalSidebarView.swift", bad)
        self.assertTrue(any("updateThemeMode" in h for h in hits), hits)
        self.assertTrue(any("ThemeMode" in h for h in hits), hits)
        self.assertTrue(any("menuTitleFontSize" in h for h in hits), hits)
        self.assertTrue(any("sectionTitle" in h and "bold" in h for h in hits), hits)
        self.assertTrue(any("actionPrimary" in h for h in hits), hits)
        self.assertTrue(any("站内短信" in h for h in hits), hits)
        self.assertTrue(any("个人归档" in h for h in hits), hits)
        self.assertTrue(any("快捷直达" in h for h in hits), hits)
        self.assertTrue(any("trailingCount" in h for h in hits), hits)
        self.assertTrue(any("ProfileShortcutKind" in h for h in hits), hits)
        self.assertTrue(any("countText" in h for h in hits), hits)
        self.assertTrue(any("icon + title only without trailing numeric counts" in h for h in hits), hits)
        self.assertTrue(any("ChogumiSidebarAmbientBackdrop(" in h for h in hits), hits)
        self.assertTrue(any("ChogumiTypography.bodyReading" in h for h in hits), hits)
        self.assertTrue(any("SidebarLayoutMetrics.menuIconBaseFontSize" in h for h in hits), hits)
        self.assertTrue(any("SidebarLayoutMetrics.headerTitleSubtitleSpacing" in h for h in hits), hits)
        self.assertTrue(any("SidebarLayoutMetrics.headerBottomSpacing" in h for h in hits), hits)
        self.assertTrue(any("weight: .regular" in h or "`.regular` weight" in h for h in hits), hits)
        self.assertTrue(any("ChogumiColors.inkSecondary" in h for h in hits), hits)
        self.assertTrue(any("InboxTab.initialTab(" in h for h in hits), hits)
        self.assertTrue(any("ChogumiFeatheredDivider(" in h for h in hits), hits)
        self.assertTrue(any("userArchives(.collections)" in h for h in hits), hits)

    def test_inbox_forbids_toolbar_removing_title_and_requires_segmented_picker(self) -> None:
        bad = """
        struct InboxScreen {
            var body: some View {
                Group {
                    ChogumiBinarySlidingSwitch()
                }
                .toolbar(removing: .title)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Picker("消息分类", selection: $model.activeTab) { EmptyView() }
                    }
                }
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Messages/InboxScreen.swift", bad)
        self.assertTrue(any("removing" in h for h in hits), hits)
        self.assertTrue(any("ChogumiBinarySlidingSwitch" in h for h in hits), hits)
        self.assertTrue(any("placement: .principal" in h for h in hits), hits)
        self.assertTrue(any(".pickerStyle(.segmented)" in h for h in hits), hits)
        self.assertTrue(any(".chogumiNavigationSegmentedPicker(width:" in h for h in hits), hits)
        self.assertTrue(any(".sharedBackgroundVisibility(.hidden)" in h for h in hits), hits)
        self.assertTrue(any("accessibilityReduceMotion" in h for h in hits), hits)
        self.assertTrue(any("ChogumiMotion.indicator" in h for h in hits), hits)
        self.assertTrue(any("ZStack" in h for h in hits), hits)
        self.assertTrue(any("PageStateScrollStage(" in h for h in hits), hits)
        self.assertTrue(any("PmRecipientPickerSheet(" in h for h in hits), hits)
        self.assertTrue(any(".webLoginRequired" in h for h in hits), hits)

    def test_pm_conversation_and_profile_dm_contracts(self) -> None:
        bad_pm = """
        struct PmConversationScreen {
            var body: some View {
                Text("x")
                    .frame(maxWidth: maxBubbleWidth, alignment: .leading)
                    .toolbar(removing: .title)
            }
        }
        """
        pm_hits = check_file_content("Chogumi/Features/Messages/PmConversationScreen.swift", bad_pm)
        self.assertTrue(any("removing" in h for h in pm_hits), pm_hits)
        self.assertTrue(any("maxBubbleWidth" in h for h in pm_hits), pm_hits)
        self.assertTrue(any("ChatBubble(" in h for h in pm_hits), pm_hits)
        self.assertTrue(any("ChatComposerRow(" in h for h in pm_hits), pm_hits)
        bubble_hits = check_file_content("Chogumi/Features/Messages/ChatBubble.swift", bad_pm)
        self.assertTrue(any("BBCodeView(" in h for h in bubble_hits), bubble_hits)
        self.assertTrue(any("expandsToFullWidth: false" in h for h in bubble_hits), bubble_hits)
        self.assertTrue(any("measuredWidth:" in h for h in bubble_hits), bubble_hits)
        self.assertTrue(any("PmBubbleMaxWidthLayout(" in h for h in bubble_hits), bubble_hits)
        self.assertTrue(any("ChogumiColors.accent" in h for h in bubble_hits), bubble_hits)
        self.assertTrue(any("ChogumiColors.onAccent" in h for h in bubble_hits), bubble_hits)
        self.assertTrue(any("PmBubbleCornerRadii.resolve(" in h for h in bubble_hits), bubble_hits)
        self.assertTrue(any(".safeAreaBar(edge: .bottom)" in h for h in pm_hits), pm_hits)
        self.assertTrue(any("ChogumiPmReadOnlyNoticeBar(" in h for h in pm_hits), pm_hits)
        self.assertTrue(any("model.isReadOnlyConversation" in h for h in pm_hits), pm_hits)
        self.assertTrue(any("model.canCompose" in h for h in pm_hits), pm_hits)
        self.assertTrue(any(".disabled(model.isSending)" in h for h in pm_hits), pm_hits)
        self.assertTrue(any("confirmationDialog(" in h for h in pm_hits), pm_hits)

        vm_hits = check_file_content(
            "Chogumi/Features/Messages/PmConversationViewModel.swift",
            """
            final class Dummy {
                var key: String { userKeyOf(username: "", uid: 0) }
                private func stageCurrentDraftIfPossible() {
                    guard let owner = draftOwner, let key = activeDraftKey else { return }
                }
            }
            """,
        )
        self.assertTrue(any("userKeyOf" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("userKeyOrNull(" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("PmReplyTarget.resolveForChat(" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("var isReadOnlyConversation: Bool" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("composerEditGeneration" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("hasUserEditedCurrentTarget" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("if selectedThreadId == threadId" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("reconcileSelectedThread(" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("transitionToSelectedThread(" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("stageCurrentDraftIfPossible()" in h for h in vm_hits), vm_hits)

        parser_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiNetwork/PmPageParsers.swift",
            """
            enum PmPageParsers {
                static func demo(peerKey: String) throws {
                    guard let peerId = Int(peerKey) else { throw Failure.badResponse }
                    _ = peerId
                }
            }
            """,
        )
        self.assertTrue(any("guard" in h and "peerId" in h for h in parser_hits), parser_hits)
        self.assertTrue(any("pmReplyForm" in h for h in parser_hits), parser_hits)
        self.assertTrue(any("replyReceiver" in h for h in parser_hits), parser_hits)
        self.assertTrue(any("removingPercentEncoding" in h for h in parser_hits), parser_hits)

        model_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiModel/PmAndNoticeModels.swift",
            "enum Dummy {}",
        )
        self.assertTrue(any("public func userKeyOrNull(" in h for h in model_hits), model_hits)
        self.assertTrue(any("public let replyReceiver: String?" in h for h in model_hits), model_hits)
        self.assertTrue(any("public var canReply: Bool" in h for h in model_hits), model_hits)
        self.assertTrue(any("public var isReadOnly: Bool" in h for h in model_hits), model_hits)
        self.assertTrue(any("public static func resolveForChat(" in h for h in model_hits), model_hits)

        bad_profile = """
        struct UserProfileScreen {
            func openDirectMessage() {
                openExternal(BgmWeb.pmComposeURL(userId: 1))
            }
        }
        """
        prof_hits = check_file_content("Chogumi/Features/Profile/UserProfileScreen.swift", bad_profile)
        self.assertTrue(any("pmComposeURL" in h for h in prof_hits), prof_hits)
        self.assertTrue(any("navigation.onOpenDirectMessage(" in h for h in prof_hits), prof_hits)


if __name__ == "__main__":
    unittest.main()
