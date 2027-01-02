"""Unit tests for tools/guards/check_shared_primitives.py."""

from __future__ import annotations

import unittest

from tools.guards.check_shared_primitives import check_file_content


class CheckSharedPrimitivesTests(unittest.TestCase):
    def test_ipad_tab_width_does_not_force_compact_pages(self) -> None:
        rel = "Chogumi/Shell/NativeTabBarController.swift"
        code = "controller.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClass(widths.tabBar)"
        content = "host.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClass(widths.content)"

        def issues(source):
            return [hit for hit in check_file_content(rel, source) if "widths." in hit]

        self.assertTrue(issues(code + "\n// " + content))
        self.assertTrue(issues(content))
        self.assertFalse(issues(code + "\n" + content))
        self.assertTrue(issues(code + f'\nlet note = "{content}"'))
        self.assertFalse(issues(code + "\n" + content.replace(".horizontal", "\n    .horizontal")))
        for read in (
            "if host.traitOverrides.horizontalSizeClass != .regular {}",
            "let width = host.traitOverrides\n    .horizontalSizeClass",
            "let overrides = host.traitOverrides\nlet width = overrides.horizontalSizeClass",
        ):
            with self.subTest(read=read):
                self.assertTrue(any("未设置" in hit for hit in check_file_content(rel, read)))
            self.assertFalse(any("未设置" in hit for hit in check_file_content(rel, f'let note = "{read}"')))

    def test_my_topics_must_delegate_the_remote_list_inside_its_own_entry(self) -> None:
        rel = "Chogumi/Features/Community/MyTopicsScreen.swift"
        code = "func remoteTopicsList() -> some View { ChogumiPaginationFooter(list: feed) {} }"
        hits = check_file_content(rel, code + "\nfunc unrelated() { ChogumiPagedListPage(list: feed) } ")
        self.assertTrue(any("remoteTopicsList" in hit for hit in hits), hits)
        good = "func remoteTopicsList() -> some View { ChogumiPagedListPage(list: feed) {} }"
        self.assertFalse(any("remoteTopicsList" in hit for hit in check_file_content(rel, good)))

    def test_each_circle_channel_keeps_pagination_after_the_confirmed_empty_branch(self) -> None:
        rel = "Chogumi/Features/Community/CircleScreen.swift"
        template = """struct Circle{channel}ChannelView: View {{
    var body: some View {{
        if feed.isConfirmedEmpty {{ EmptyView() }}
        else {{ ChogumiPaginationFooter(list: feed) {{ loadMore() }} }}
    }}
}}
"""
        groups = template.format(channel="Groups")
        rakuen = template.format(channel="Rakuen")
        self.assertEqual(check_file_content(rel, groups + rakuen), [])
        bad = rakuen.replace("feed.isConfirmedEmpty", "feed.items.isEmpty").replace(
            "ChogumiPaginationFooter(list: feed) { loadMore() }", "EmptyView() // ChogumiPaginationFooter(list: feed)"
        )
        hits = check_file_content(rel, groups + bad)
        self.assertTrue(any("CircleRakuenChannelView" in hit and "must mount" in hit for hit in hits), hits)
        self.assertTrue(any("CircleRakuenChannelView" in hit and "confirmed-empty" in hit for hit in hits), hits)
        self.assertFalse(any("CircleGroupsChannelView" in hit for hit in hits), hits)

    def test_requires_scroll_clip_disabled_on_episode_rail(self) -> None:
        missing = "struct SubjectLuminousEpisodesRailView { EpisodeKeycapSurface() .episodeKeycapStateFeedback() .chogumiScrollSafeLongPress {} }"
        hits = check_file_content("Chogumi/Features/SubjectDetail/SubjectLuminousEpisodesRailView.swift", missing)
        self.assertEqual(len(hits), 1)
        self.assertIn(".scrollClipDisabled()", hits[0])

    def test_forbids_hero_max_pixel_cap_and_dock_quick_pill(self) -> None:
        bad = (
            "let heroPosterMaxPixelSize = 1200\n"
            "SubjectPoster(quality: .original, maxPixelSize: nil)\n"
            "HeroProgressiveBlurArtworkBackdrop(canvasColor: ChogumiColors.canvas)\n"
            "let halo = Color.white.opacity(0.45)\n"
            "coverAccentImmersionVeil\n"
        )
        hits = check_file_content("Chogumi/Features/SubjectDetail/SubjectHeroAndSynopsisView.swift", bad)
        self.assertTrue(any("heroPosterMaxPixelSize" in h for h in hits), hits)
        self.assertTrue(any("ChogumiColors.canvas" in h for h in hits), hits)
        self.assertTrue(any("Color\\.(white|black)" in h for h in hits), hits)
        self.assertTrue(any("coverAccentImmersionVeil" in h for h in hits), hits)
        self.assertTrue(any("ambientPalette.subjectPageBackgroundColor(for:" in h for h in hits), hits)
        self.assertTrue(any("paletteVisibleAspectRatio: backdropContext.visibleAspectRatio" in h for h in hits), hits)

    def test_requires_scheme_c_bottom_edge_immersion_and_forbids_mid_cover_fog(self) -> None:
        bad_scaffold = (
            "public struct HeroSharpArtworkDissolveMask { static let dissolveStartLocation: Double = 0.42 }\n"
            "public struct HeroProgressiveBlurArtworkBackdrop<Artwork: View>: View {\n"
            "  let canvasColor: Color\n"
            "  private var luminanceReadabilityVeil: some View { Color.black }\n"
            "  private var coverAccentImmersionVeil: some View { EmptyView() }\n"
            "  var body: some View { ZStack { HeroBottomBridgeMask(); HeroBlurredContinuationMask() } }\n"
            "}\n"
        )
        hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/ImmersiveHeroScaffold.swift",
            bad_scaffold,
        )
        self.assertTrue(any("dissolveStartLocation" in h and "0.82" in h for h in hits), hits)
        self.assertTrue(any("HeroDissolveCurve" in h for h in hits), hits)
        self.assertTrue(any("luminanceReadabilityVeil" in h for h in hits), hits)
        self.assertTrue(any("coverAccentImmersionVeil" in h for h in hits), hits)
        self.assertTrue(any("HeroBottomBridgeMask" in h for h in hits), hits)
        self.assertTrue(any("subjectBottomBridgeColors(for:" in h for h in hits), hits)
        self.assertTrue(any("bottom-edge cover colors rather than white/black" in h for h in hits), hits)
        self.assertTrue(any("beneath the calibrated `HeroBottomBridgeMask`" in h for h in hits), hits)
        self.assertTrue(any("attenuate blurred continuation" in h for h in hits), hits)

        bad_palette = "public struct CoverAmbientPalette {}\n"
        pal_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/AmbientCoverPalette.swift",
            bad_palette,
        )
        self.assertTrue(any("BottomEdgeProfile" in h for h in pal_hits), pal_hits)
        self.assertTrue(any("subjectEffectiveColorScheme(" in h for h in pal_hits), pal_hits)
        self.assertTrue(any("subjectPageBackgroundRGB(" in h for h in pal_hits), pal_hits)
        self.assertTrue(any("subjectBottomBridgeRGB(" in h for h in pal_hits), pal_hits)
        self.assertTrue(any("clampBridgeLuminance(" in h for h in pal_hits), pal_hits)
        self.assertTrue(any("aspectScopedCacheKey(" in h for h in pal_hits), pal_hits)

        bad_screen = (
            "struct SubjectDetailScreen {\n"
            "  var body: some View {\n"
            "    ImmersiveHeroScrollView(canvasColor: ChogumiColors.canvas) {}\n"
            "      .chogumiCanvasBackground()\n"
            "  }\n"
            "}\n"
        )
        screen_hits = check_file_content(
            "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift",
            bad_screen,
        )
        self.assertTrue(any("subjectPageBackgroundColor(for:" in h for h in screen_hits), screen_hits)
        self.assertTrue(any("usesUniformFullPageCanvas: true" in h for h in screen_hits), screen_hits)
        self.assertTrue(any("chogumiCanvasBackground" in h for h in screen_hits), screen_hits)
        self.assertTrue(any("ChogumiColors" in h for h in screen_hits), screen_hits)

    def test_forbids_duplicate_smiley_mapper_in_features(self) -> None:
        bad = "private func smileyCode(for value: Int) -> String { \"bgm24\" }\n"
        hits = check_file_content("Chogumi/Features/Circle/SomeView.swift", bad)
        self.assertEqual(len(hits), 1)
        self.assertIn("SmileyCatalog", hits[0])

    def test_requires_decoupled_collection_status_icon_in_dock_and_sheet(self) -> None:
        bad_dock = 'self.leadingSymbolName = "checkmark"\n'
        dock_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/SubjectDetailPresentation.swift",
            bad_dock,
        )
        self.assertTrue(any("ChogumiCollectionStatusSymbol" in h for h in dock_hits))
        self.assertTrue(any("ChogumiCollectionStatusIcon" in h for h in dock_hits))
        self.assertTrue(any("hardcode `checkmark`" in h for h in dock_hits))

        bad_sheet = "struct CollectionEditSheet { var body: some View { Text(verbatim: \"在看\") } }\n"
        sheet_hits = check_file_content(
            "Chogumi/Features/Shared/CollectionEditSheet.swift",
            bad_sheet,
        )
        self.assertTrue(any("ChogumiCollectionStatusSymbol" in h for h in sheet_hits), sheet_hits)
        self.assertTrue(any("ChogumiCollectionStatusIcon" in h for h in sheet_hits), sheet_hits)

    def test_requires_collection_tag_editing_contracts(self) -> None:
        bad_sheet = (
            "struct CollectionEditSheet {\n"
            "  let c = ChogumiCollectionStatusSymbol.symbolName(for: .doing)\n"
            "  var body: some View { ChogumiCollectionStatusIcon(collectionType: .doing) }\n"
            "}\n"
        )
        sheet_hits = check_file_content("Chogumi/Features/Shared/CollectionEditSheet.swift", bad_sheet)
        for token in (
            "CollectionTagEditorState",
            "CollectionTagEditorState.buildSaveDiff(",
            "tagDraft.commitInput()",
            "ChogumiFlowLayout(",
            ".scrollEdgeEffectHidden(true, for: .all)",
            ".fixedSize(horizontal: false, vertical: true)",
            ".scrollEdgeEffectStyle(.soft, for: .top)",
            ".interactiveDismissDisabled(model.isBusy)",
            ".disabled(model.isBusy)",
            "ChogumiRadius.concentric(",
        ):
            self.assertTrue(any(token in h for h in sheet_hits), f"Expected missing token {token} in {sheet_hits}")

        bad_models = "public struct UserCollectionBo {}\n"
        model_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiModel/CollectionModels.swift",
            bad_models,
        )
        self.assertTrue(any("public enum CollectionInput" in h for h in model_hits), model_hits)

        bad_ime_split = (
            "let _ = ChogumiCollectionStatusSymbol.self\n"
            "let _ = ChogumiCollectionStatusIcon.self\n"
            "let cut = typed.lastIndex(where: { $0.isWhitespace || $0.isNewline })\n"
        )
        ime_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/SubjectDetailPresentation.swift",
            bad_ime_split,
        )
        self.assertTrue(any("U+2006" in h for h in ime_hits), ime_hits)

    def test_requires_shared_primitives_in_calendar_and_scrim_tile(self) -> None:
        bad_cal = (
            "struct CalendarScreen { @State private var scrollPosition = ScrollPosition(edge: .top)\n"
            "  var body: some View { ScrollView { Text(\"x\") } } }\n"
        )
        cal_hits = check_file_content("Chogumi/Features/Calendar/CalendarScreen.swift", bad_cal)
        self.assertTrue(any("ChogumiWheelPagerStage" in h for h in cal_hits))
        self.assertTrue(any("ChogumiWheelPagerScrollStore" in h for h in cal_hits))
        self.assertTrue(any("transient slot-local" in h for h in cal_hits))
        self.assertTrue(any("ChogumiCollectionStatusIcon" in h for h in cal_hits))
        self.assertTrue(any(".scrollEdgeEffectStyle(.soft, for: .top)" in h for h in cal_hits))

        bad_sections = "struct CalendarSectionsView { var body: some View { EmptyView() } }\n"
        sec_hits = check_file_content("Chogumi/Features/Calendar/CalendarSectionsView.swift", bad_sections)
        self.assertTrue(any("ChogumiScrimPosterTile" in h for h in sec_hits))
        self.assertTrue(any("ChogumiCalendarColors" in h for h in sec_hits))

    def test_forbids_shared_observable_scroll_position_binding_in_wheel_pager(self) -> None:
        bad_pager = (
            "class ChogumiWheelPagerScrollStore { subscript(positionFor item: Int) -> ScrollPosition { .init() } }\n"
            "content.scrollPosition($bindableStore[positionFor: item])\n"
            ".offset(x: controller.dragOffsetX + CGFloat(slot.slotIndex) * controller.pageWidth)\n"
        )
        hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiUI/WheelPagerStage.swift", bad_pager)
        self.assertTrue(any("scrollPosition" in h for h in hits), hits)
        self.assertTrue(any("positionFor" in h for h in hits), hits)
        self.assertTrue(any("slotBaseOffsetX" in h for h in hits), hits)
        self.assertTrue(any("trackOffsetX" in h for h in hits), hits)
        self.assertTrue(any("dragOffsetX" in h for h in hits), hits)

    def test_forbids_leaked_with_animation_in_strip_and_wheel_picker(self) -> None:
        bad_strip = (
            "struct CalendarDayStripView {\n"
            "  let c = ChogumiCalendarColors.accent(for: 1)\n"
            "  let r = reduceMotion\n"
            "  func tap() { withAnimation(animation) { onSelectWeekday(5) } }\n"
            "}\n"
        )
        strip_hits = check_file_content("Chogumi/Features/Calendar/CalendarDayStripView.swift", bad_strip)
        self.assertTrue(any("value: selectedWeekday" in h for h in strip_hits), strip_hits)
        self.assertTrue(any("onSelectWeekday" in h for h in strip_hits), strip_hits)

        bad_picker = (
            "struct WheelCapsulePicker {\n"
            "  func step() { withAnimation(wheelAnimation) { continuousStep = 1; selection = next } }\n"
            "}\n"
        )
        picker_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiUI/WheelCapsulePicker.swift", bad_picker)
        self.assertTrue(any("selection" in h for h in picker_hits), picker_hits)

    def test_guards_tab_bar_push_stability_and_non_overflowing_skeletons(self) -> None:
        bad_tab_bar = (
            "final class Coordinator {\n"
            "  func syncTabs(on controller: UITabBarController, shouldHideTabBar: Bool, animated: Bool) {\n"
            "    if lastTabBarHidden != shouldHideTabBar {\n"
            "      controller.setTabBarHidden(shouldHideTabBar, animated: lastTabBarHidden != nil && animated)\n"
            "    }\n"
            "  }\n"
            "}\n"
        )
        tab_hits = check_file_content("Chogumi/Shell/NativeTabBarController.swift", bad_tab_bar)
        self.assertTrue(any("RootDependencyKey" in h for h in tab_hits), tab_hits)
        self.assertTrue(any("pendingTabBarHiddenTask" in h for h in tab_hits), tab_hits)
        self.assertTrue(any("tabBarHiddenGeneration" in h for h in tab_hits), tab_hits)
        self.assertTrue(any("setTabBarHidden" in h for h in tab_hits), tab_hits)

        bad_registry = "struct AppDestinationRegistry { init() {} }\n"
        reg_hits = check_file_content("Chogumi/Navigation/AppDestinationRegistry.swift", bad_registry)
        self.assertTrue(any("customIdentity" in h for h in reg_hits), reg_hits)

        bad_calendar_bar = (
            "struct CalendarScreen {\n"
            "  var body: some View {\n"
            "    ChogumiWheelPagerStage() ChogumiWheelSwipeController() ChogumiWheelPagerScrollStore()\n"
            "    .chogumiWheelPagerScrollPosition() ChogumiCollectionStatusIcon() ChogumiCalendarColors\n"
            "    .scrollEdgeEffectStyle(.soft, for: .top)\n"
            "    .safeAreaBar(edge: .top) { CalendarDayStripView().modifier(CalendarDayStripSlideEffect()) }\n"
            "  }\n"
            "}\n"
        )
        cal_bar_hits = check_file_content("Chogumi/Features/Calendar/CalendarScreen.swift", bad_calendar_bar)
        self.assertTrue(any(".safeAreaBar" in h for h in cal_bar_hits), cal_bar_hits)
        self.assertTrue(any("CalendarDayStripSlideEffect" in h for h in cal_bar_hits), cal_bar_hits)

        bad_today_skeleton = "struct TodaySkeletonView { var body: some View { HStack { Text(\"x\") } } }\n"
        skel_hits = check_file_content("Chogumi/Features/Today/TodaySkeletonView.swift", bad_today_skeleton)
        self.assertTrue(any("ScrollView(.horizontal)" in h for h in skel_hits), skel_hits)
        self.assertTrue(any(".scrollDisabled(true)" in h for h in skel_hits), skel_hits)

        bad_subject_skeleton = "struct SubjectDetailSkeletonView { var body: some View { ScrollView(.vertical) { HStack { Text(\"x\") } }.scrollDisabled(true) } }\n"
        subj_hits = check_file_content("Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift", bad_subject_skeleton)
        self.assertTrue(any("ScrollView(.horizontal)" in h for h in subj_hits), subj_hits)

    def test_forbids_today_to_watch_and_schedule_trailing_links(self) -> None:
        bad_to_watch = """
        struct TodayToWatchSectionView {
            let onOpenAll: () -> Void
            var body: some View {
                TodaySectionHeader(title: "待看", trailingTitle: "全部", onTrailingTap: onOpenAll)
            }
        }
        """
        tw_hits = check_file_content("Chogumi/Features/Today/TodayToWatchSectionView.swift", bad_to_watch)
        self.assertTrue(any('TodaySectionHeader(title: "待看")' in h for h in tw_hits), tw_hits)
        self.assertTrue(any("onOpenAll" in h for h in tw_hits), tw_hits)
        self.assertTrue(any("onTrailingTap" in h for h in tw_hits), tw_hits)
        self.assertTrue(any("全部" in h for h in tw_hits), tw_hits)

        bad_schedule = """
        struct TodayScheduleTimelineView {
            var onOpenFullSchedule: (() -> Void)? = nil
            var body: some View {
                TodaySectionHeader(title: "追更时间表", trailingTitle: "每日放送", onTrailingTap: onOpenFullSchedule)
            }
        }
        """
        sch_hits = check_file_content("Chogumi/Features/Today/TodayScheduleTimelineView.swift", bad_schedule)
        self.assertTrue(any('TodaySectionHeader(title: "追更时间表")' in h for h in sch_hits), sch_hits)
        self.assertTrue(any("onOpenFullSchedule" in h for h in sch_hits), sch_hits)
        self.assertTrue(any("onTrailingTap" in h for h in sch_hits), sch_hits)
        self.assertTrue(any("每日放送" in h for h in sch_hits), sch_hits)

        bad_toolbar = "struct TodaySectionHeader { let trailingTitle: String? }\n"
        tb_hits = check_file_content("Chogumi/Features/Today/TodayToolbarViews.swift", bad_toolbar)
        self.assertTrue(any("trailingTitle" in h for h in tb_hits), tb_hits)

        bad_screen = "struct TodayScreen { private func openAllDoingProgress() {} }\n"
        scr_hits = check_file_content("Chogumi/Features/Today/TodayScreen.swift", bad_screen)
        self.assertTrue(any("openAllDoingProgress" in h for h in scr_hits), scr_hits)

    def test_guards_persistent_detached_tab_and_circular_calendar_icon(self) -> None:
        bad_detached = (
            "final class Coordinator {\n"
            "  struct RootDependencyKey {}\n"
            "  var tabRootDependencyKeys: [Int: Int] = [:]\n"
            "  var pendingTabBarHiddenTask: Task<Void, Never>?\n"
            "  var tabBarHiddenGeneration: UInt64 = 0\n"
            "  lazy var searchTab = UISearchTab { _ in UIViewController() }\n"
            "  lazy var composeTab = UITab(title: \"撰写\", image: nil, identifier: \"x\") { _ in UIViewController() }\n"
            "}\n"
        )
        hits = check_file_content("Chogumi/Shell/NativeTabBarController.swift", bad_detached)
        self.assertTrue(any("detachedActionTab" in h for h in hits), hits)
        self.assertTrue(any("performBatchUpdates" in h for h in hits), hits)
        self.assertTrue(any("ChogumiDetachedTabSyncPolicy.resolveUpdate(" in h for h in hits), hits)
        self.assertTrue(any("composeTab" in h for h in hits), hits)
        self.assertTrue(any("searchTab" in h for h in hits), hits)

        bad_calendar_icon = 'case .dayGrid: "rectangle.3.group"\n'
        cal_icon_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/CalendarPresentation.swift",
            bad_calendar_icon,
        )
        self.assertTrue(any("square.grid.3x3" in h for h in cal_icon_hits), cal_icon_hits)
        self.assertTrue(any("rectangle" in h for h in cal_icon_hits), cal_icon_hits)

    def test_requires_creator_circular_avatar_on_mono_and_subject_index_rows(self) -> None:
        bad_mono = (
            "struct MonoSecondaryViews {\n"
            "  let _ = (ChogumiEditorialCornerRow.self, ChogumiCommentFloorView.self)\n"
            "}\n"
            "private struct MonoIndexRowButton: View {\n"
            '  var body: some View { Image(systemName: "folder") }\n'
            "}\n"
        )
        m_hits = check_file_content("Chogumi/Features/Mono/MonoSecondaryViewsAndSheets.swift", bad_mono)
        self.assertTrue(any("MonoCircularAvatarView(" in h for h in m_hits), m_hits)
        self.assertTrue(any('"folder"' in h for h in m_hits), m_hits)

        bad_subject = (
            "struct SubjectSecondaryCommunityScreens {\n"
            "  let _ = (ChogumiEditorialCornerRow.self, ChogumiReplyCountPill.self, ChogumiPersonGridItem.self, CollectionType.collectorFilterOrder)\n"
            "}\n"
            "private struct SubjectIndexRowCardView: View {\n"
            '  var body: some View { Image(systemName: "folder") }\n'
            "}\n"
        )
        s_hits = check_file_content("Chogumi/Features/SubjectDetail/SubjectSecondaryCommunityScreens.swift", bad_subject)
        self.assertTrue(any("MonoCircularAvatarView(" in h for h in s_hits), s_hits)
        self.assertTrue(any('"folder"' in h for h in s_hits), s_hits)

    def test_guards_zero_flicker_mono_portrait_upgrade_contracts(self) -> None:
        bad_mono_pres = "struct MonoCircularAvatarView { CachedAsyncImage(url: url) { $0 } placeholder: { MonoCircularCrestView() } }\n"
        pres_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/MonoPresentation.swift",
            bad_mono_pres,
        )
        self.assertTrue(any("MonoPortraitHintCache" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("phasePlaceholder:" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("portraitURL(raw:" in h for h in pres_hits), pres_hits)

        bad_cached = "struct CachedAsyncImage { func body() {} }\n"
        cached_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/CachedAsyncImage.swift",
            bad_cached,
        )
        self.assertTrue(any("CachedImagePlaceholderPhase" in h for h in cached_hits), cached_hits)
        self.assertTrue(any("firstCachedData(in:" in h for h in cached_hits), cached_hits)

        bad_skeleton = "struct MonoPageSkeletonView { var body: some View { Circle() } }\n"
        skel_hits = check_file_content("Chogumi/Features/Mono/MonoHeroStageView.swift", bad_skeleton)
        self.assertTrue(any("previewPortraitURL" in h for h in skel_hits), skel_hits)
        self.assertTrue(any("ImageViewerRequest.portrait(" in h for h in skel_hits), skel_hits)

    def test_guards_global_image_viewer_ssot_and_forbids_duplicate_avatar_sheet(self) -> None:
        bad_profile_sheet = "struct UserAvatarPreviewSheet: View { var body: some View { EmptyView() } }\n"
        sheet_hits = check_file_content(
            "Chogumi/Features/Profile/UserProfileSheetsView.swift",
            bad_profile_sheet,
        )
        self.assertTrue(any("UserAvatarPreviewSheet" in h for h in sheet_hits), sheet_hits)

        bad_viewer = (
            "final class ChogumiImageViewerViewController {\n"
            "  let ql = QLPreviewController()\n"
            "  let f = Text(\"x\").font(.system(size: 16, weight: .semibold))\n"
            "}\n"
        )
        viewer_hits = check_file_content(
            "Chogumi/Features/Shared/ChogumiImageViewerController.swift",
            bad_viewer,
        )
        self.assertTrue(any("QLPreviewController" in h for h in viewer_hits), viewer_hits)
        self.assertTrue(any("ImageAnalysisInteraction(" in h for h in viewer_hits), viewer_hits)
        self.assertTrue(any("PHAssetCreationRequest.forAsset()" in h for h in viewer_hits), viewer_hits)
        self.assertTrue(any("onOriginalLoadFailed" in h for h in viewer_hits), viewer_hits)
        self.assertTrue(any("retryOriginalLoad()" in h for h in viewer_hits), viewer_hits)
        self.assertTrue(any("ChogumiTypography" in h for h in viewer_hits), viewer_hits)

        bad_bbcode = "struct BBCodeView { var body: some View { EmptyView() } }\n"
        bb_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift",
            bad_bbcode,
        )
        self.assertTrue(any("galleryImageItems" in h for h in bb_hits), bb_hits)
        self.assertTrue(any("chogumiImageViewer" in h for h in bb_hits), bb_hits)

    def test_forbids_subject_detail_hero_cover_image_viewer(self) -> None:
        bad_detail = (
            "struct SubjectDetailScreen {\n"
            "  @Environment(\\.chogumiImageViewer) private var imageViewer\n"
            "  var body: some View {\n"
            "    let _ = subjectPageBackgroundColor(for: .dark)\n"
            "    let _ = subjectEffectiveColorScheme(for: .dark)\n"
            "    let _ = HeroLayoutMetrics.subjectCoverHeight(forScreenWidth: 400)\n"
            "    let _ = ImageViewerRequest.subjectCover(rawURL: nil, resolver: r)\n"
            "    ImmersiveHeroScrollView(usesUniformFullPageCanvas: true) {\n"
            "      ScrollView(.horizontal) { EmptyView() }.scrollDisabled(true)\n"
            "    }\n"
            "  }\n"
            "}\n"
        )
        detail_hits = check_file_content(
            "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift",
            bad_detail,
        )
        self.assertTrue(any("ImageViewerRequest" in h for h in detail_hits), detail_hits)
        self.assertTrue(any("chogumiImageViewer" in h for h in detail_hits), detail_hits)

        bad_hero = (
            "struct SubjectHeroArtworkBackdropView {\n"
            "  var body: some View {\n"
            "    SubjectPoster(quality: .original, maxPixelSize: nil,\n"
            "      placeholderColor: ambientPalette.subjectPageBackgroundColor(for: .dark),\n"
            "      paletteVisibleAspectRatio: backdropContext.visibleAspectRatio)\n"
            "      .chogumiImageViewerSource(id: nil)\n"
            "  }\n"
            "}\n"
        )
        hero_hits = check_file_content(
            "Chogumi/Features/SubjectDetail/SubjectHeroAndSynopsisView.swift",
            bad_hero,
        )
        self.assertTrue(any("chogumiImageViewerSource" in h for h in hero_hits), hero_hits)

    def test_forbids_raw_long_press_in_scrollable_features_and_allows_career_story(self) -> None:
        bad_explore = (
            "struct ExploreShelfHeaderView {\n"
            "  var body: some View { Text(\"x\").onLongPressGesture(perform: onEnterArrange) }\n"
            "}\n"
        )
        explore_hits = check_file_content("Chogumi/Features/Explore/ExploreWorksShelfViews.swift", bad_explore)
        self.assertTrue(any("chogumiScrollSafeLongPress" in h for h in explore_hits), explore_hits)
        self.assertTrue(any("raw long-press gesture" in h for h in explore_hits), explore_hits)

        bad_stats = (
            "struct StatsModuleCardView {\n"
            "  var body: some View { Text(\"x\").simultaneousGesture(LongPressGesture(minimumDuration: 0.45)) }\n"
            "}\n"
        )
        stats_hits = check_file_content("Chogumi/Features/SubjectDetail/SubjectStatsScreen.swift", bad_stats)
        self.assertTrue(any("chogumiScrollSafeLongPress" in h for h in stats_hits), stats_hits)
        self.assertTrue(any("raw long-press gesture" in h for h in stats_hits), stats_hits)

        good_explore = (
            "struct ExploreShelfHeaderView {\n"
            "  var body: some View { Text(\"x\").chogumiScrollSafeLongPress { onEnterArrange() } }\n"
            "}\n"
            "#if DEBUG\n"
            "#Preview { Text(\"preview\").onLongPressGesture {} }\n"
            "#endif\n"
        )
        self.assertEqual(
            check_file_content("Chogumi/Features/Explore/ExploreWorksShelfViews.swift", good_explore),
            [],
        )

        # Non-scrolling CareerStoryScreen remains explicitly allowlisted
        career_code = (
            "struct CareerStoryHoldGesture {\n"
            "  func make() -> UILongPressGestureRecognizer { UILongPressGestureRecognizer() }\n"
            "}\n"
        )
        self.assertEqual(
            check_file_content("Chogumi/Features/Career/Story/CareerStoryScreen.swift", career_code),
            [],
        )

    def test_locks_failure_notice_three_second_auto_dismiss_contract(self) -> None:
        rel = "Packages/ChogumiKit/Sources/ChogumiUI/SectionLoadAndNotices.swift"

        # 1. Missing auto-dismiss or wrong duration or retry-gated skip or view-level .task timer must fail
        bad = (
            "public final class FailureNoticeCenter {\n"
            "  nonisolated public static let defaultAutoDismissDuration: Duration = .seconds(8)\n"
            "  public func post() {\n"
            "    if retry == nil { scheduleAutoDismiss(for: id) }\n"
            "  }\n"
            "}\n"
            "public struct FailureNoticeHost: ViewModifier {\n"
            "  public func body(content: Content) -> some View {\n"
            "    content.task(id: center.current?.id) { try? await Task.sleep(for: .seconds(3)) }\n"
            "  }\n"
            "}\n"
        )
        hits = check_file_content(rel, bad)
        self.assertTrue(any("`.seconds(3)`" in h for h in hits), hits)
        self.assertTrue(any("activeTimerGeneration" in h for h in hits), hits)
        self.assertTrue(any("cancelAutoDismiss()" in h for h in hits), hits)
        self.assertTrue(any("isolated deinit" in h for h in hits), hits)
        self.assertTrue(any("self.current?.id ==" in h for h in hits), hits)
        self.assertTrue(any("regardless of `retryAction`" in h for h in hits), hits)
        self.assertTrue(any("must not run view-scoped `.task`" in h for h in hits), hits)
        self.assertTrue(any("center.dismiss(id: notice.id)" in h for h in hits), hits)

        # 2. Compliant 3.0s FailureNoticeCenter + FailureNoticeHost passes cleanly
        good = (
            "public final class FailureNoticeCenter {\n"
            "  nonisolated public static let defaultAutoDismissDuration: Duration = .seconds(3)\n"
            "  private var activeTimerGeneration: UInt64 = 0\n"
            "  public nonisolated init(\n"
            "    autoDismissDuration: Duration = FailureNoticeCenter.defaultAutoDismissDuration,\n"
            "    sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }\n"
            "  ) {}\n"
            "  isolated deinit { autoDismissTask?.cancel() }\n"
            "  private func cancelAutoDismiss() {}\n"
            "  private func scheduleAutoDismiss(for noticeID: UUID) {\n"
            "    cancelAutoDismiss()\n"
            "    if self.activeTimerGeneration == generation, self.current?.id == noticeID {\n"
            "      self.dismiss(id: noticeID)\n"
            "    }\n"
            "  }\n"
            "}\n"
            "public struct FailureNoticeHost: ViewModifier {\n"
            "  public func body(content: Content) -> some View {\n"
            "    FailureNoticeBanner(\n"
            "      onRetry: { center.dismiss(id: notice.id) },\n"
            "      onDismiss: { center.dismiss(id: notice.id) }\n"
            "    )\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(check_file_content(rel, good), [])

    def test_forbids_unanchored_container_confirmation_dialogs_and_allows_trigger_controls(self) -> None:
        # 1. Root Form / List / ScrollView / NavigationStack / Group / ZStack / VStack / ViewModifier content / unconstrained Color.clear fail
        bad_form = (
            "struct SampleSettingsView: View {\n"
            "  var body: some View {\n"
            "    Form {\n"
            "      Section { Button(role: .destructive) {} label: { Image(systemName: \"trash\") } }\n"
            "    }\n"
            "    .navigationTitle(\"设置\")\n"
            "    .confirmationDialog(\"退出当前账号\", isPresented: .constant(false)) { Button(\"取消\", role: .cancel) {} }\n"
            "  }\n"
            "}\n"
        )
        form_hits = check_file_content("Chogumi/Features/Settings/SampleSettingsView.swift", bad_form)
        self.assertEqual(len(form_hits), 1, form_hits)
        self.assertIn("container `Form`", form_hits[0])

        bad_containers = (
            "struct MultiBadView: View {\n"
            "  var body: some View {\n"
            "    NavigationStack {\n"
            "      List { EmptyView() }\n"
            "        .confirmationDialog(\"A\", isPresented: .constant(false)) {}\n"
            "    }\n"
            "    .confirmationDialog(\"B\", isPresented: .constant(false)) {}\n"
            "  }\n"
            "  var second: some View {\n"
            "    ScrollView { Group { EmptyView() }.confirmationDialog(\"C\", isPresented: .constant(false)) {} }\n"
            "      .confirmationDialog(\"D\", isPresented: .constant(false)) {}\n"
            "  }\n"
            "}\n"
            "struct BadHostModifier: ViewModifier {\n"
            "  func body(content: Content) -> some View {\n"
            "    content\n"
            "      .confirmationDialog(\"E\", isPresented: .constant(false)) {}\n"
            "      .background {\n"
            "        Color.clear\n"
            "          .allowsHitTesting(false)\n"
            "          .confirmationDialog(\"F\", isPresented: .constant(false)) {}\n"
            "      }\n"
            "  }\n"
            "}\n"
        )
        multi_hits = check_file_content("Chogumi/Features/Shared/MultiBadView.swift", bad_containers)
        self.assertEqual(len(multi_hits), 6, multi_hits)
        self.assertTrue(any("container `List`" in h for h in multi_hits), multi_hits)
        self.assertTrue(any("container `NavigationStack`" in h for h in multi_hits), multi_hits)
        self.assertTrue(any("container `Group`" in h for h in multi_hits), multi_hits)
        self.assertTrue(any("container `ScrollView`" in h for h in multi_hits), multi_hits)
        self.assertTrue(any("`ViewModifier` `content`" in h for h in multi_hits), multi_hits)
        self.assertTrue(any("unconstrained `Color.clear`" in h for h in multi_hits), multi_hits)

        # 2. Compliant Button, Menu, bubble layout, and explicit 1x1 Color.clear point anchor pass cleanly
        good_triggers = (
            "struct CompliantTriggersView: View {\n"
            "  var body: some View {\n"
            "    Form {\n"
            "      Section {\n"
            "        Button(role: .destructive) {} label: { Image(systemName: \"trash\") }\n"
            "          .confirmationDialog(\"退出当前账号\", isPresented: .constant(false)) {}\n"
            "      }\n"
            "    }\n"
            "    .toolbar {\n"
            "      ToolbarItem(placement: .topBarTrailing) { moreMenu }\n"
            "    }\n"
            "    .overlay(alignment: .topLeading) {\n"
            "      Color.clear\n"
            "        .frame(width: 1, height: 1)\n"
            "        .padding(.leading, 120)\n"
            "        .padding(.top, 240)\n"
            "        .confirmationDialog(\"与对方绝交？\", isPresented: .constant(false)) {}\n"
            "    }\n"
            "  }\n"
            "  private var moreMenu: some View {\n"
            "    Menu { Button(role: .destructive) {} label: { Image(systemName: \"trash\") } } label: { Image(systemName: \"ellipsis\") }\n"
            "      .confirmationDialog(\"删除？\", isPresented: .constant(false)) {}\n"
            "  }\n"
            "}\n"
            "#if DEBUG\n"
            "#Preview { Form { EmptyView() }.confirmationDialog(\"PreviewOnly\", isPresented: .constant(false)) {} }\n"
            "#endif\n"
        )
        self.assertEqual(
            check_file_content("Chogumi/Features/Settings/CompliantTriggersView.swift", good_triggers),
            [],
        )

    def test_forbids_on_geometry_change_after_ignores_safe_area_and_requires_root_tab_stabilizer(self) -> None:
        bad_probe_order = (
            "struct BadKeyboardProbeView: View {\n"
            "  var body: some View {\n"
            "    ZStack {\n"
            "      Color.clear\n"
            "        .ignoresSafeArea(.keyboard, edges: .bottom)\n"
            "        .allowsHitTesting(false)\n"
            "        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in }\n"
            "    }\n"
            "  }\n"
            "}\n"
        )
        probe_hits = check_file_content("Chogumi/Features/Auth/BadKeyboardProbeView.swift", bad_probe_order)
        self.assertEqual(len(probe_hits), 1, probe_hits)
        self.assertIn("chained after `.ignoresSafeArea(`", probe_hits[0])

        good_probe_order = (
            "struct GoodKeyboardProbeView: View {\n"
            "  var body: some View {\n"
            "    ZStack {\n"
            "      Color.clear\n"
            "        .allowsHitTesting(false)\n"
            "        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in }\n"
            "        .ignoresSafeArea(.keyboard, edges: .bottom)\n"
            "      VStack {}\n"
            "        .background { Color.black.ignoresSafeArea(.container, edges: .bottom) }\n"
            "        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in }\n"
            "    }\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(
            check_file_content("Chogumi/Features/Auth/GoodKeyboardProbeView.swift", good_probe_order),
            [],
        )

        tab_hits = check_file_content("Chogumi/Shell/NativeTabBarController.swift", "struct Stub {}\n")
        self.assertTrue(any("ChogumiRootTabBarSafeAreaPolicy" in h for h in tab_hits), tab_hits)
        self.assertTrue(any("RootTabBarSafeAreaStabilizer" in h for h in tab_hits), tab_hits)
        self.assertTrue(any("requestRootTabRetap(for:" in h for h in tab_hits), tab_hits)

    def test_requires_root_tab_retap_and_wheel_reselect_contracts(self) -> None:
        wheel_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiUI/WheelPagerStage.swift", "struct Stub {}\n")
        self.assertTrue(any("ChogumiRootTabRetapPolicy" in h for h in wheel_hits), wheel_hits)
        self.assertTrue(any("isScrolledDown(for" in h for h in wheel_hits), wheel_hits)

        picker_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiUI/WheelCapsulePicker.swift", "struct Stub {}\n")
        self.assertTrue(any("onReselectCurrent" in h for h in picker_hits), picker_hits)

        router_hits = check_file_content("Chogumi/Navigation/AppRouter.swift", "final class AppRouter {}\n")
        self.assertTrue(any("RootTabRetapEvent" in h for h in router_hits), router_hits)
        self.assertTrue(any("requestRootTabRetap(" in h for h in router_hits), router_hits)

        for rel in (
            "Chogumi/Features/Today/TodayScreen.swift",
            "Chogumi/Features/Explore/ExploreScreen.swift",
            "Chogumi/Features/Progress/ProgressScreen.swift",
        ):
            hits = check_file_content(rel, "struct Stub {}\n")
            self.assertTrue(any("router.rootTabRetapEvent" in h for h in hits), (rel, hits))

    def test_guards_mono_multi_va_presentation_and_hero_pill_contracts(self) -> None:
        bad_models = "public func characterVoiceActor(_ works: [MonoWorkBo]) -> MonoPersonRefBo? { nil }\n"
        model_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiModel/MonoModels.swift", bad_models)
        self.assertTrue(any("CharacterVoiceActorBo" in h for h in model_hits), model_hits)
        self.assertTrue(any("characterVoiceActors(" in h for h in model_hits), model_hits)
        self.assertTrue(any("characterVoiceActor" in h and "forbidden pattern" in h for h in model_hits), model_hits)

        bad_pres = (
            "public final class MonoPortraitHintCache: Sendable {}\n"
            "struct MonoCircularAvatarView { var body: some View { CachedAsyncImage(url: url, phasePlaceholder: { _ in EmptyView() }); _ = resolver.portraitURL(raw: nil, quality: .default) } }\n"
        )
        pres_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiUI/MonoPresentation.swift", bad_pres)
        for token in (
            "MonoVoiceActorItem",
            "characterVoiceActors(",
            "voiceActorPillTitle(",
            "uniqueSubjectVoiceActors(",
        ):
            self.assertTrue(any(token in h for h in pres_hits), (token, pres_hits))

        bad_hero = (
            "struct MonoHeroStageView {\n"
            "  let previewPortraitURL: String?\n"
            "  var body: some View {\n"
            "    let _ = ImageViewerRequest.portrait(rawURL: nil, resolver: r, sourceID: s)\n"
            "    if let actor = hero.voiceActor { Text(actor.name) }\n"
            "  }\n"
            "}\n"
        )
        hero_hits = check_file_content("Chogumi/Features/Mono/MonoHeroStageView.swift", bad_hero)
        for token in (
            "hero.primaryVoiceActor",
            "hero.hasMultipleVoiceActors",
            "onOpenVoiceActorsSheet",
            "hero.voiceActorPillCountSuffix",
            '"chevron.down"',
            "hero\\.voiceActor",
        ):
            self.assertTrue(any(token in h for h in hero_hits), (token, hero_hits))

        good_hero = (
            "struct MonoHeroStageView {\n"
            "  let previewPortraitURL: String?\n"
            "  let onOpenVoiceActorsSheet: () -> Void\n"
            "  var body: some View {\n"
            "    let _ = ImageViewerRequest.portrait(rawURL: nil, resolver: r, sourceID: s)\n"
            "    if let actor = hero.primaryVoiceActor {\n"
            "      let isMultiple = hero.hasMultipleVoiceActors\n"
            "      let suffix = hero.voiceActorPillCountSuffix\n"
            "      let icon = isMultiple ? \"chevron.down\" : \"chevron.right\"\n"
            "      Text(verbatim: actor.name + (suffix ?? \"\") + icon)\n"
            "    }\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(check_file_content("Chogumi/Features/Mono/MonoHeroStageView.swift", good_hero), [])


if __name__ == "__main__":
    unittest.main()
