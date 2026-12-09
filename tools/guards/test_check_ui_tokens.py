"""Unit tests for tools/guards/check_ui_tokens.py."""

from __future__ import annotations

import unittest

from tools.guards.check_ui_tokens import (
    DESTINATION_REGISTRY_REL,
    check_destination_registry_coverage,
    check_text,
)


class CheckUITokensTests(unittest.TestCase):
    def test_catches_rounded_font_and_ignores_comments(self) -> None:
        bad = "let f = Font.system(.headline, design: .rounded)\n"
        self.assertEqual(len(check_text("Chogumi/Foo.swift", bad)), 1)

        bad2 = "Text(\"hi\").fontDesign(.rounded)\n"
        self.assertEqual(len(check_text("Chogumi/Foo.swift", bad2)), 1)

        commented = "// Never use design: .rounded\nlet f = Font.system(.headline, design: .default)\n"
        self.assertEqual(check_text("Chogumi/Foo.swift", commented), [])

        # Registered sole artboard exception in CareerStoryTheme.swift; Chapters/* remains forbidden.
        self.assertEqual(
            check_text("Chogumi/Features/Career/Story/CareerStoryTheme.swift", bad),
            [],
        )
        self.assertEqual(
            len(check_text("Chogumi/Features/Career/Story/Chapters/FormStampsChapter.swift", bad)),
            1,
        )

    def test_catches_middle_dots_in_prod_but_allows_debug_fixtures(self) -> None:
        bad = 'let s = "动画 · 2026"\n'
        self.assertEqual(len(check_text("Chogumi/Foo.swift", bad, scan_middle_dots=True)), 1)

        debug_only = '#if DEBUG\nlet jp = "ぼっち・ざ・ろっく！"\n#endif\n'
        self.assertEqual(check_text("Chogumi/Foo.swift", debug_only, scan_middle_dots=True), [])

        # Production `#else` branch of an unrelated platform `#if` must still be scanned!
        platform_else = (
            "#if os(iOS)\n"
            'let ios = "ok"\n'
            "#else\n"
            'let mac = "动画 · 2026"\n'
            "#endif\n"
        )
        self.assertEqual(len(check_text("Chogumi/Foo.swift", platform_else, scan_middle_dots=True)), 1)

    def test_catches_raw_rgb_outside_allowlist(self) -> None:
        bad = "let c = Color(red: 0.1, green: 0.2, blue: 0.3)\n"
        self.assertEqual(len(check_text("Chogumi/Features/Foo.swift", bad, scan_raw_rgb=True)), 1)
        self.assertEqual(
            check_text("Packages/ChogumiKit/Sources/ChogumiUI/DesignTokens.swift", bad, scan_raw_rgb=True),
            [],
        )
        self.assertEqual(
            check_text("Packages/ChogumiKit/Sources/ChogumiUI/AmbientCoverPalette.swift", bad, scan_raw_rgb=True),
            [],
        )
        self.assertEqual(
            check_text("Chogumi/Features/Career/Story/CareerStoryTheme.swift", bad, scan_raw_rgb=True),
            [],
        )
        self.assertEqual(
            len(check_text("Chogumi/Features/Career/Story/Chapters/OpeningChapter.swift", bad, scan_raw_rgb=True)),
            1,
        )

    def test_catches_text_only_toolbar_and_chogumi_buttons(self) -> None:
        bad_toolbar = """
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { dismiss() }
            }
        }
        """
        self.assertEqual(len(check_text("Chogumi/Foo.swift", bad_toolbar, scan_icon_buttons=True)), 1)

        bad_toolbar_label = """
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Text(verbatim: "取消") }
            }
        }
        """
        self.assertEqual(len(check_text("Chogumi/Foo.swift", bad_toolbar_label, scan_icon_buttons=True)), 1)

        good_toolbar = """
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button { dismiss() } label: { Image(systemName: "checkmark") }
                    .accessibilityLabel(Text(verbatim: "完成"))
            }
        }
        """
        self.assertEqual(check_text("Chogumi/Foo.swift", good_toolbar, scan_icon_buttons=True), [])

        bad_btn = 'ChogumiSecondaryButton("重试", variant: .surfacePill) {}\n'
        self.assertEqual(len(check_text("Chogumi/Foo.swift", bad_btn, scan_icon_buttons=True)), 1)

        good_btn = 'ChogumiSecondaryButton("重试", systemImage: "arrow.clockwise", variant: .surfacePill) {}\n'
        self.assertEqual(check_text("Chogumi/Foo.swift", good_btn, scan_icon_buttons=True), [])

    def test_catches_greedy_color_clear_height_frame(self) -> None:
        bad = "Color.clear.frame(height: 1)\n"
        self.assertEqual(len(check_text("Chogumi/Foo.swift", bad)), 1)

        good = "Color.clear.frame(width: 90, height: 28)\n"
        self.assertEqual(check_text("Chogumi/Foo.swift", good), [])

    def test_catches_toolbar_removing_title_with_principal(self) -> None:
        bad = (
            ".toolbar(removing: .title)\n"
            ".toolbar { ToolbarItem(placement: .principal) { WheelCapsulePicker() } }\n"
        )
        self.assertEqual(len(check_text("Chogumi/Features/Search/SearchScreen.swift", bad)), 1)

        good = ".toolbar { ToolbarItem(placement: .principal) { WheelCapsulePicker() } }\n"
        self.assertEqual(check_text("Chogumi/Features/Search/SearchScreen.swift", good), [])

    def test_requires_navigation_titles_and_unconditional_principal(self) -> None:
        missing_today = (
            "struct TodayScreen: View { var body: some View { EmptyView().navigationBarTitleDisplayMode(.inline) } }\n"
        )
        today_hits = check_text("Chogumi/Features/Today/TodayScreen.swift", missing_today, scan_icon_buttons=True)
        self.assertTrue(any(".navigationTitle(" in h for h in today_hits), today_hits)
        self.assertTrue(any(".toolbar(removing: .title)" in h for h in today_hits), today_hits)

        good_today = (
            'struct TodayScreen: View { var body: some View { EmptyView().navigationTitle(Text(verbatim: "今日")).toolbar(removing: .title) } }\n'
        )
        self.assertEqual(
            check_text("Chogumi/Features/Today/TodayScreen.swift", good_today, scan_icon_buttons=True),
            [],
        )

        # Conditional `.principal` without `else` leaks `.navigationTitle` onto the top bar.
        bad_detail = """
        struct SubjectDetailScreen: View {
            var body: some View {
                EmptyView()
                    .navigationTitle(Text(verbatim: "作品详情"))
                    .toolbar {
                        ToolbarItem(placement: .principal) {
                            if let subject = viewModel.subject {
                                Text(verbatim: subject.displayName)
                            }
                        }
                    }
            }
        }
        """
        detail_hits = check_text(
            "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift",
            bad_detail,
            scan_icon_buttons=True,
        )
        self.assertEqual(len(detail_hits), 1)
        self.assertIn("unconditional `else` fallback", detail_hits[0])

        good_detail = """
        struct SubjectDetailScreen: View {
            var body: some View {
                EmptyView()
                    .navigationTitle(Text(verbatim: "作品详情"))
                    .toolbar {
                        ToolbarItem(placement: .principal) {
                            if let subject = viewModel.subject {
                                Text(verbatim: subject.displayName)
                            } else {
                                Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
                            }
                        }
                    }
            }
        }
        """
        self.assertEqual(
            check_text(
                "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift",
                good_detail,
                scan_icon_buttons=True,
            ),
            [],
        )

        # Wrapping `ToolbarItem(placement: .principal)` inside `if` also drops titleView.
        bad_topic = """
        struct TopicScreen: View {
            var body: some View {
                EmptyView()
                    .navigationTitle(Text(verbatim: "话题"))
                    .toolbar {
                        if let parent = model.topic?.parent {
                            ToolbarItem(placement: .principal) {
                                Text(verbatim: parent.title)
                            }
                        }
                    }
            }
        }
        """
        topic_hits = check_text(
            "Chogumi/Features/Reader/TopicScreen.swift",
            bad_topic,
            scan_icon_buttons=True,
        )
        self.assertEqual(len(topic_hits), 1)
        self.assertIn("conditional `if ... { ToolbarItem(placement: .principal) }`", topic_hits[0])

        bad_principal_segmented = """
        struct SampleSegmentedScreen: View {
            var body: some View {
                EmptyView()
                    .navigationTitle(Text(verbatim: "目录"))
                    .toolbar {
                        ToolbarItem(placement: .principal) {
                            Picker("分类", selection: $selection) { EmptyView() }
                                .pickerStyle(.segmented)
                        }
                    }
            }
        }
        """
        seg_hits = check_text("Chogumi/Foo.swift", bad_principal_segmented, scan_icon_buttons=True)
        self.assertEqual(len(seg_hits), 1)
        self.assertIn("chogumiNavigationSegmentedPicker(width:", seg_hits[0])

        ok_principal_segmented = """
        struct SampleSegmentedScreen: View {
            var body: some View {
                EmptyView()
                    .navigationTitle(Text(verbatim: "目录"))
                    .toolbar {
                        ToolbarItem(placement: .principal) {
                            Picker("分类", selection: $selection) { EmptyView() }
                                .pickerStyle(.segmented)
                                .chogumiNavigationSegmentedPicker(width: 176)
                        }
                    }
            }
        }
        """
        self.assertEqual(
            check_text("Chogumi/Foo.swift", ok_principal_segmented, scan_icon_buttons=True),
            [],
        )

    def test_forbids_circular_icon_side_frame_inside_native_glass_toolbar(self) -> None:
        bad_inline = """
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {} label: {
                    Image(systemName: "slider.horizontal.3")
                        .frame(
                            width: ChogumiControlMetrics.circularIconSide,
                            height: ChogumiControlMetrics.circularIconSide
                        )
                }
            }
        }
        """
        inline_hits = check_text("Chogumi/Foo.swift", bad_inline, scan_icon_buttons=True)
        self.assertEqual(len(inline_hits), 1)
        self.assertIn("56x44 ovals", inline_hits[0])

        bad_helper = """
        struct SampleView: View {
            var body: some View {
                EmptyView().toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        trailingMoreMenu
                    }
                }
            }
            private var trailingMoreMenu: some View {
                Menu {} label: {
                    Image(systemName: "ellipsis")
                        .frame(width: ChogumiControlMetrics.circularIconSide, height: ChogumiControlMetrics.circularIconSide)
                }
            }
        }
        """
        helper_hits = check_text("Chogumi/Foo.swift", bad_helper, scan_icon_buttons=True)
        self.assertEqual(len(helper_hits), 1)
        self.assertIn("trailingMoreMenu", helper_hits[0])

        # Custom-styled toolbar buttons that hide native shared glass are allowed to size themselves to 44x44.
        ok_hidden_glass = """
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {} label: {
                    Image(systemName: "checkmark")
                        .frame(width: ChogumiControlMetrics.circularIconSide, height: ChogumiControlMetrics.circularIconSide)
                        .background(ChogumiColors.accent, in: .circle)
                }
            }
            .sharedBackgroundVisibility(.hidden)
        }
        """
        self.assertEqual(check_text("Chogumi/Foo.swift", ok_hidden_glass, scan_icon_buttons=True), [])

    def test_auto_requires_navigation_title_for_inline_nav_bar_and_forbids_empty_titles(self) -> None:
        # Any unregistered screen/sheet declaring `.navigationBarTitleDisplayMode(.inline)` needs `.navigationTitle(`.
        missing_inline = """
        struct FutureSheetView: View {
            var body: some View {
                Text(verbatim: "内容")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        """
        missing_hits = check_text("Chogumi/Features/Future/FutureSheetView.swift", missing_inline, scan_icon_buttons=True)
        self.assertEqual(len(missing_hits), 1)
        self.assertIn(".navigationBarTitleDisplayMode(.inline)", missing_hits[0])

        ok_inline = """
        struct FutureSheetView: View {
            var body: some View {
                Text(verbatim: "内容")
                    .navigationTitle(Text(verbatim: "将来面板"))
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        """
        self.assertEqual(
            check_text("Chogumi/Features/Future/FutureSheetView.swift", ok_inline, scan_icon_buttons=True),
            [],
        )

        # SearchScreen is registered and must keep non-empty title + unconditional `.principal`.
        bad_search = """
        struct SearchScreen: View {
            var body: some View {
                EmptyView()
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        if showsSortWheel {
                            ToolbarItem(placement: .principal) {
                                WheelCapsulePicker()
                            }
                            .sharedBackgroundVisibility(.hidden)
                        }
                    }
            }
        }
        """
        search_hits = check_text("Chogumi/Features/Search/SearchScreen.swift", bad_search, scan_icon_buttons=True)
        self.assertTrue(any("`SearchScreen` must declare `.navigationTitle(...)`" in h for h in search_hits), search_hits)
        self.assertTrue(any("conditional `if ... { ToolbarItem(placement: .principal) }`" in h for h in search_hits), search_hits)

        # Empty or whitespace-only `.navigationTitle(...)` literals are forbidden across production UI files.
        for empty_call in (
            '.navigationTitle("")',
            '.navigationTitle("   ")',
            '.navigationTitle(Text(""))',
            '.navigationTitle(Text(verbatim: ""))',
            '.navigationTitle(\n    Text(verbatim: "  ")\n)',
            '.navigationTitle(LocalizedStringKey(""))',
        ):
            snippet = f"struct AnyView: View {{ var body: some View {{ EmptyView(){empty_call} }} }}\n"
            hits = check_text("Chogumi/Features/AnyView.swift", snippet, scan_icon_buttons=True)
            self.assertEqual(len(hits), 1, f"expected violation for {empty_call}: {hits}")
            self.assertIn("empty `.navigationTitle(...)`", hits[0])

        # Comments and `#if DEBUG` empty titles do not trigger false positives.
        debug_empty = '#if DEBUG\nlet _ = EmptyView().navigationTitle("")\n#endif\n// .navigationTitle("")\n'
        self.assertEqual(check_text("Chogumi/Features/AnyView.swift", debug_empty, scan_icon_buttons=True), [])

    def test_destination_registry_cross_checks_all_routed_screens(self) -> None:
        registry = """
        struct AppDestinationRegistry {
            func defaultRootView() -> some View {
                TodayScreen()
            }
            func defaultDestinationView() -> some View {
                switch dest {
                case .a:
                    RoutedMissingTitleScreen()
                case .b:
                    CareerStoryScreen()
                        .toolbar(.hidden, for: .navigationBar)
                case .c:
                    RoutedExtensionTitleScreen()
                }
            }
            static func archiveDestinationView() -> some View {
                ArchivedOkScreen()
            }
        }
        """
        app_files = {
            DESTINATION_REGISTRY_REL: registry,
            "Chogumi/Features/Today/TodayScreen.swift": (
                'struct TodayScreen: View { var body: some View { EmptyView().navigationTitle("今日") } }\n'
            ),
            "Chogumi/Features/Foo/RoutedMissingTitleScreen.swift": (
                "struct RoutedMissingTitleScreen: View { var body: some View { EmptyView() } }\n"
            ),
            "Chogumi/Features/Career/Story/CareerStoryScreen.swift": (
                "struct CareerStoryScreen: View { var body: some View { EmptyView() } }\n"
            ),
            "Chogumi/Features/Foo/RoutedExtensionTitleScreen.swift": (
                "struct RoutedExtensionTitleScreen: View {}\n"
                'extension RoutedExtensionTitleScreen { var body: some View { EmptyView().navigationTitle("扩展标题") } }\n'
            ),
            "Chogumi/Features/Profile/ArchivedOkScreen.swift": (
                'struct ArchivedOkScreen: View { var body: some View { EmptyView().navigationTitle("归档") } }\n'
            ),
        }
        hits = check_destination_registry_coverage(registry, app_files)
        self.assertEqual(len(hits), 1, hits)
        self.assertIn("RoutedMissingTitleScreen", hits[0])

    def test_generalizes_explicit_width_height_frames_in_native_glass_action_toolbars(self) -> None:
        # Hardcoded numeric `.frame(width: 44, height: 44)` in inline item, struct helper, and ToolbarItemGroup.
        bad_numeric = """
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {} label: {
                    Image(systemName: "plus")
                        .frame(width: 44, height: 44)
                }
            }
        }
        """
        hits = check_text("Chogumi/Foo.swift", bad_numeric, scan_icon_buttons=True)
        self.assertEqual(len(hits), 1, hits)
        self.assertIn(".frame(width: 44, height: 44)", hits[0])

        bad_struct_helper = """
        struct SampleScreen: View {
            var body: some View {
                EmptyView().toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        CustomToolbarIconButton()
                    }
                }
            }
        }
        private struct CustomToolbarIconButton: View {
            var body: some View {
                Button {} label: {
                    Image(systemName: "gearshape")
                        .frame(width: LocalMetrics.buttonSize, height: LocalMetrics.buttonSize, alignment: .center)
                }
            }
        }
        """
        struct_hits = check_text("Chogumi/Foo.swift", bad_struct_helper, scan_icon_buttons=True)
        self.assertEqual(len(struct_hits), 1, struct_hits)
        self.assertIn("CustomToolbarIconButton", struct_hits[0])

        # Sibling `.sharedBackgroundVisibility(.hidden)` on a later ToolbarItem must NOT excuse an earlier item.
        bad_sibling = """
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {} label: {
                    Image(systemName: "plus")
                        .frame(width: 44, height: 44)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {} label: {
                    Image(systemName: "checkmark")
                        .frame(width: 44, height: 44)
                }
            }
            .sharedBackgroundVisibility(.hidden)
        }
        """
        sibling_hits = check_text("Chogumi/Foo.swift", bad_sibling, scan_icon_buttons=True)
        self.assertEqual(len(sibling_hits), 1, sibling_hits)

        # Allowed: `minHeight`-only count pills, `1x1` invisible placeholders, and `.principal` controls.
        ok_cases = """
        .toolbar {
            ToolbarItem(placement: .principal) {
                Color.clear.frame(width: 152, height: 36)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {} label: {
                    HStack {
                        Image(systemName: "bookmark")
                        Text(verbatim: "12")
                    }
                    .frame(minHeight: ChogumiControlMetrics.circularIconSide)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if isReady {
                    Button {} label: { Image(systemName: "ellipsis") }
                } else {
                    Color.clear.frame(width: 1, height: 1)
                }
            }
        }
        """
        self.assertEqual(check_text("Chogumi/Foo.swift", ok_cases, scan_icon_buttons=True), [])

    def test_guards_wide_sf_symbols_in_visible_toolbar_labels_without_flagging_menu_dropdowns(self) -> None:
        # Direct wide symbol in ToolbarItem Button without `.imageScale(.small)` is forbidden.
        bad_button = """
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {} label: {
                    Image(systemName: "rectangle.3.group")
                }
            }
        }
        """
        btn_hits = check_text("Chogumi/Foo.swift", bad_button, scan_icon_buttons=True)
        self.assertEqual(len(btn_hits), 1, btn_hits)
        self.assertIn("rectangle.3.group", btn_hits[0])

        # Direct wide symbol in `Menu { ... } label: { ... }` visible label is forbidden unless `.imageScale(.small)`.
        bad_menu_label = """
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button {} label: { Text(verbatim: "项目") }
                } label: {
                    Image(systemName: "gamecontroller")
                }
            }
        }
        """
        menu_hits = check_text("Chogumi/Foo.swift", bad_menu_label, scan_icon_buttons=True)
        self.assertEqual(len(menu_hits), 1, menu_hits)
        self.assertIn("gamecontroller", menu_hits[0])

        # Shorthand `Menu("游戏", systemImage: "gamecontroller.fill") { ... }` visible label is caught too.
        bad_menu_shorthand = """
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu("游戏", systemImage: "gamecontroller.fill") {
                    Button("A") {}
                }
            }
        }
        """
        short_hits = check_text("Chogumi/Foo.swift", bad_menu_shorthand, scan_icon_buttons=True)
        self.assertEqual(len(short_hits), 1, short_hits)
        self.assertIn("gamecontroller.fill", short_hits[0])

        # Wide SF Symbol inside a Menu DROPDOWN action list (like EpisodeDiscussionScreen's `play.tv`) is ALLOWED.
        ok_menu_dropdown = """
        struct EpisodeLikeScreen: View {
            var body: some View {
                EmptyView().toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        trailingMoreMenu
                    }
                }
            }
            private var trailingMoreMenu: some View {
                Menu {
                    Button {} label: {
                        SwiftUI.Label {
                            Text(verbatim: "查看所属作品")
                        } icon: {
                            Image(systemName: "play.tv")
                        }
                    }
                    Menu {
                        Button {} label: { Image(systemName: "gamecontroller") }
                    } label: {
                        Image(systemName: "rectangle.3.group")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
            }
        }
        """
        self.assertEqual(check_text("Chogumi/Foo.swift", ok_menu_dropdown, scan_icon_buttons=True), [])

        # Wide SF Symbol in visible label WITH `.imageScale(.small)` is ALLOWED.
        ok_scaled = """
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button {} label: { Image(systemName: "play.tv") }
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "类别")
                    } icon: {
                        Image(systemName: "play.tv")
                            .imageScale(.small)
                    }
                    .labelStyle(.iconOnly)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {} label: {
                    Image(systemName: "play.tv.fill")
                }
                .imageScale(.small)
            }
        }
        """
        self.assertEqual(check_text("Chogumi/Foo.swift", ok_scaled, scan_icon_buttons=True), [])

        # Sibling `.imageScale(.small)` inside ToolbarItemGroup or Menu dropdown must NOT excuse an unscaled wide icon.
        bad_group_leak = """
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {} label: {
                    Image(systemName: "gamecontroller")
                        .imageScale(.small)
                }
                Button {} label: {
                    Image(systemName: "rectangle.3.group")
                }
            }
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button {} label: {
                        Image(systemName: "star").imageScale(.small)
                    }
                } label: {
                    Image(systemName: "play.tv")
                }
            }
        }
        """
        leak_hits = check_text("Chogumi/Foo.swift", bad_group_leak, scan_icon_buttons=True)
        self.assertEqual(len(leak_hits), 2, leak_hits)
        self.assertTrue(any("rectangle.3.group" in h for h in leak_hits), leak_hits)
        self.assertTrue(any("play.tv" in h for h in leak_hits), leak_hits)

        # Hidden-glass and `.principal` items are excluded from the native-glass circular icon check.
        ok_excluded = """
        .toolbar {
            ToolbarItem(placement: .principal) {
                Image(systemName: "rectangle.3.group")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {} label: {
                    Image(systemName: "gamecontroller")
                }
            }
            .sharedBackgroundVisibility(.hidden)
        }
        """
        self.assertEqual(check_text("Chogumi/Foo.swift", ok_excluded, scan_icon_buttons=True), [])

    def test_u9_forbids_optional_force_unwrapping_binding_init(self) -> None:
        bad = """
        struct CrashSheet: View {
            var body: some View {
                EmptyView().sheet(isPresented: $open) {
                    if let binding = Binding($model.createDraft) {
                        Editor(draft: binding)
                    }
                    if let other = Binding(optionalDraftBinding) {
                        Editor(draft: other)
                    }
                }
            }
        }
        """
        hits = check_text("Chogumi/Foo.swift", bad, scan_icon_buttons=True)
        self.assertEqual(len(hits), 2, hits)
        self.assertTrue(all("Binding(_:)" in h for h in hits), hits)

        ok = """
        struct SafeSheet: View {
            var body: some View {
                EmptyView().sheet(item: $model.createDraft) { initial in
                    Editor(
                        draft: Binding.chogumiUnwrapped($model.createDraft, fallback: initial),
                        flag: Binding(get: { true }, set: { _ in }),
                        projected: Binding(projectedValue: otherBinding),
                        fixed: Binding.constant("ok")
                    )
                }
            }
        }
        """
        self.assertEqual(check_text("Chogumi/Foo.swift", ok, scan_icon_buttons=True), [])


if __name__ == "__main__":
    unittest.main()
