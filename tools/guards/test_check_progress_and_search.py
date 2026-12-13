"""Unit tests for tools/guards/check_progress_and_search.py."""

from __future__ import annotations

import unittest

from tools.guards.check_progress_and_search import check_file_contract


class CheckProgressAndSearchTests(unittest.TestCase):
    def test_catches_reintroduced_eyebrow_and_scope_mode(self) -> None:
        bad_progress = "struct EditorialCardEyebrowRow {}\nlet s = \"已播未看 3\"\n"
        hits = check_file_contract("Chogumi/Features/Progress/EditorialProgressCardView.swift", bad_progress)
        self.assertTrue(any("EditorialCardEyebrowRow" in h for h in hits))
        self.assertTrue(any("已播未看" in h for h in hits))

        bad_router = "enum SearchScopeMode { case global, collection }\n"
        router_hits = check_file_contract("Chogumi/Navigation/AppRouter.swift", bad_router)
        self.assertTrue(any("SearchScopeMode" in h for h in router_hits))

    def test_catches_duplicate_controls_divider_banner_and_poster_meta_in_search(self) -> None:
        bad_idle = 'Button("全部筛选条件 ›") {}\nText(verbatim: "清空")\n'
        idle_hits = check_file_contract("Chogumi/Features/Search/SearchGlobalIdleStageView.swift", bad_idle)
        self.assertTrue(any("全部筛选条件" in h for h in idle_hits))
        self.assertTrue(any('Text(verbatim: "清空")' in h for h in idle_hits))

        bad_screen = "VStack { Divider() }\n"
        screen_hits = check_file_contract("Chogumi/Features/Search/SearchScreen.swift", bad_screen)
        self.assertTrue(any("Divider(" in h for h in screen_hits))
        self.assertTrue(any("NavigationStack" in h for h in screen_hits))

        bad_results = (
            "struct SearchGlobalResultsStageView {\n"
            "  var body: some View { ChogumiWheelPagerStage(); let _ = chogumiWheelPagerScrollPosition }\n"
            "}\n"
            "private struct SearchSubjectGridCell: View {\n"
            "  var body: some View { VStack { Text(verbatim: subject.displayName); MetaText([\"2024 年\"]) } }\n"
            "}\n"
        )
        res_hits = check_file_contract("Chogumi/Features/Search/SearchGlobalResultsStageView.swift", bad_results)
        self.assertEqual(sum("MetaText" in hit for hit in res_hits), 1)

    def test_catches_duplicate_pan_gesture_and_anchor_bypass(self) -> None:
        bad_vm = (
            "var searchQuery: String = \"\"\n"
            "let x = statusIsLoading ? nil : anchoredIdsByStatus[status]\n"
            "let badDefault = container.preferences?.progressDefaultType?.concreteOrNil\n"
        )
        vm_hits = check_file_contract("Chogumi/Features/Progress/ProgressViewModel.swift", bad_vm)
        self.assertTrue(any("statusIsLoading" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("ProgressInitialScopeTracker" in h for h in vm_hits), vm_hits)
        self.assertTrue(any("container.preferences?.progressDefaultType" in h for h in vm_hits), vm_hits)

        bad_gesture = "private struct CustomPan: UIGestureRecognizerRepresentable {}\n"
        g_hits = check_file_contract("Chogumi/Features/Search/SomePager.swift", bad_gesture)
        self.assertEqual(len(g_hits), 1)
        self.assertIn("ChogumiWheelPagerStage", g_hits[0])

    def test_catches_two_item_wheel_wrap_around_regression(self) -> None:
        bad_wheel = "if wrapsAround && items.count > 2 { return true }\nif count == 2 { return nil }\n"
        w_hits = check_file_contract("Packages/ChogumiKit/Sources/ChogumiUI/WheelCapsulePicker.swift", bad_wheel)
        self.assertTrue(any("items.count > 2" in h for h in w_hits))
        self.assertTrue(any("if count == 2" in h for h in w_hits))
        self.assertTrue(any("preferredDirection" in h for h in w_hits))

    def test_requires_small_image_scale_on_wide_scope_toolbar_menus(self) -> None:
        bad_progress = (
            "struct ProgressScreen { let _ = (ChogumiWheelPagerStage.self, WheelCapsulePicker.self, ChogumiSearchThumbDock.self, isProgressSearchActive) }\n"
            "private struct ProgressSubjectTypeMenu: View {\n"
            "  var body: some View { Image(systemName: selectedSubjectType.symbolNameOrAll) }\n"
            "}\n"
        )
        p_hits = check_file_contract("Chogumi/Features/Progress/ProgressScreen.swift", bad_progress)
        self.assertTrue(any(".imageScale(.small)" in h for h in p_hits), p_hits)

        bad_search = (
            "struct SearchScreen { let _ = (NavigationStack.self, WheelCapsulePicker.self, ChogumiWheelSwipeController.self); "
            "func f() { _ = self.sharedBackgroundVisibility(.hidden).labelStyle(.iconOnly) } }\n"
            "private struct SearchScopeToolbarMenu: View {\n"
            "  var body: some View { Image(systemName: currentScope.symbolName) }\n"
            "}\n"
        )
        s_hits = check_file_contract("Chogumi/Features/Search/SearchScreen.swift", bad_search)
        self.assertTrue(any(".imageScale(.small)" in h for h in s_hits), s_hits)

    def test_forbids_airtime_quick_presets_in_search_filter_and_presentation(self) -> None:
        bad_sheet = (
            "struct SearchFilterSheetView {\n"
            "  var body: some View {\n"
            '    ForEach(scale.quickPresets(currentYear: 2026), id: \\.label) { _ in Text("2020 年代") }\n'
            "  }\n"
            "}\n"
        )
        sheet_hits = check_file_contract("Chogumi/Features/Search/SearchFilterSheetView.swift", bad_sheet)
        self.assertTrue(any("quickPresets" in h for h in sheet_hits), sheet_hits)
        self.assertTrue(any("年代" in h for h in sheet_hits), sheet_hits)
        self.assertTrue(any("SearchYearRangeSliderView" in h for h in sheet_hits), sheet_hits)

        bad_pres = "public func quickPresets(currentYear: Int) -> [(String, SearchAirtime)] { [] }\n"
        pres_hits = check_file_contract("Packages/ChogumiKit/Sources/ChogumiUI/SearchPresentation.swift", bad_pres)
        self.assertTrue(any("quickPresets" in h for h in pres_hits), pres_hits)

    def test_locks_dock_glass_merge_spacing_below_hstack_rest_gap(self) -> None:
        base_shell = (
            "private enum SearchOverlayMetrics {\n"
            "  static let dockGlassMergeSpacing: CGFloat = {VALUE}\n"
            "}\n"
            "struct ChogumiSearchThumbDock {\n"
            "  let retractsBeforeDismiss: Bool = false\n"
            "  func render() {\n"
            '    let _ = "magnifyingglass"\n'
            "    GlassEffectContainer(spacing: SearchOverlayMetrics.dockGlassMergeSpacing) {}\n"
            "  }\n"
            "}\n"
        )
        for sticky_value in ("28", "12", "ChogumiSpacing.sm", "ChogumiSpacing.xl"):
            hits = check_file_contract(
                "Chogumi/Shell/SearchOverlayShellView.swift",
                base_shell.replace("{VALUE}", sticky_value),
            )
            self.assertTrue(
                any("dockGlassMergeSpacing" in h for h in hits),
                f"Expected violation for {sticky_value}, got {hits}",
            )

        for valid_value in ("ChogumiSpacing.xs", "8", "8.0"):
            hits = check_file_contract(
                "Chogumi/Shell/SearchOverlayShellView.swift",
                base_shell.replace("{VALUE}", valid_value),
            )
            self.assertEqual(hits, [], f"Expected clean pass for {valid_value}, got {hits}")

    def test_locks_progress_inline_search_inset_and_scroll_edge_effect_hidden(self) -> None:
        bad_progress = (
            "struct ProgressScreen {\n"
            "  var body: some View {\n"
            "    ChogumiWheelPagerStage()\n"
            "    WheelCapsulePicker()\n"
            "    .safeAreaBar(\n"
            "      edge: .bottom\n"
            "    ) { if router.isProgressSearchActive { ChogumiSearchThumbDock() } }\n"
            "  }\n"
            "}\n"
            "private struct ProgressSubjectTypeMenu: View {\n"
            "  var body: some View { Image(systemName: s).imageScale(.small) }\n"
            "}\n"
        )
        p_hits = check_file_contract("Chogumi/Features/Progress/ProgressScreen.swift", bad_progress)
        self.assertTrue(any("safeAreaBar" in h for h in p_hits), p_hits)
        self.assertTrue(any(".safeAreaInset(edge: .bottom, spacing: 0)" in h for h in p_hits), p_hits)
        self.assertTrue(any("retractsBeforeDismiss: true" in h for h in p_hits), p_hits)
        self.assertTrue(any(".scrollEdgeEffectHidden(" in h for h in p_hits), p_hits)
        self.assertTrue(any("ChogumiMotion.tapPlace" in h for h in p_hits), p_hits)

        good_progress = (
            "struct ProgressScreen {\n"
            "  var body: some View {\n"
            "    ChogumiWheelPagerStage()\n"
            "    WheelCapsulePicker()\n"
            '    let _ = ("列表显示短评", container.selectShowListComments(true), card.withListCommentsVisible(true))\n'
            "    let _ = ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false)\n"
            "    ScrollView(.vertical) {}.scrollEdgeEffectHidden(router.isProgressSearchActive, for: .bottom)\n"
            "    .safeAreaInset(edge: .bottom, spacing: 0) {\n"
            "      if router.isProgressSearchActive { ChogumiSearchThumbDock(retractsBeforeDismiss: true) }\n"
            "    }\n"
            "  }\n"
            "}\n"
            "private struct ProgressSubjectTypeMenu: View {\n"
            "  var body: some View { Image(systemName: s).imageScale(.small) }\n"
            "}\n"
        )
        self.assertEqual(
            check_file_contract("Chogumi/Features/Progress/ProgressScreen.swift", good_progress),
            [],
        )

        # Reject bare ChogumiMotion.tapPlace without allowCrossFade: false (Reduce Motion layout drift).
        bad_reflow = good_progress.replace(
            "ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false)",
            "ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)",
        )
        reflow_hits = check_file_contract("Chogumi/Features/Progress/ProgressScreen.swift", bad_reflow)
        self.assertTrue(any("allowCrossFade: false" in h for h in reflow_hits), reflow_hits)

        bad_skeleton = "struct ProgressSkeletonScrollView: View { var body: some View { ScrollView(.vertical) {} } }\n"
        sk_hits = check_file_contract("Chogumi/Features/Progress/ProgressSkeletonViews.swift", bad_skeleton)
        self.assertTrue(any(".scrollEdgeEffectHidden(" in h for h in sk_hits), sk_hits)

        bad_grid = 'struct ProgressPosterGridView: View { var body: some View { Image(systemName: "text.quote") } }\n'
        grid_hits = check_file_contract("Chogumi/Features/Progress/ProgressPosterGridView.swift", bad_grid)
        self.assertTrue(any(".chogumiCardZoomTouchScope(" in h for h in grid_hits), grid_hits)
        self.assertTrue(any(".chogumiCardZoomPosterAnchor(" in h for h in grid_hits), grid_hits)
        self.assertTrue(any("commentPreview:" in h for h in grid_hits), grid_hits)
        self.assertTrue(any("text.quote" in h for h in grid_hits), grid_hits)

        bad_card = "struct EditorialProgressCardView: View { var body: some View { Text(presentation.title); Text(presentation.ratingBadgeText ?? \"\") } }\n"
        card_hits = check_file_contract("Chogumi/Features/Progress/EditorialProgressCardView.swift", bad_card)
        self.assertTrue(any(".chogumiCardZoomSource(" in h for h in card_hits), card_hits)
        self.assertTrue(any("presentation.commentExcerpt" in h for h in card_hits), card_hits)
        self.assertTrue(any("commentPreview:" in h for h in card_hits), card_hits)

        bad_pres = "public struct ProgressCardPresentation {}"
        pres_hits = check_file_contract("Packages/ChogumiKit/Sources/ChogumiUI/ProgressPresentation.swift", bad_pres)
        self.assertTrue(any("commentExcerpt: String?" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("listCommentExcerpt(" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("withListCommentsVisible(" in h for h in pres_hits), pres_hits)

    def test_locks_search_toolbar_single_trailing_button_and_unclipped_badge_orb(self) -> None:
        bad_search = (
            "struct SearchScreen {\n"
            "  var body: some View {\n"
            "    NavigationStack {\n"
            "      Color.clear\n"
            "        .toolbar {\n"
            "          ToolbarItem(placement: .principal) { WheelCapsulePicker() }\n"
            "            .sharedBackgroundVisibility(.hidden)\n"
            "          ToolbarItem(placement: .topBarTrailing) { SearchPinShelfToolbarButton() }\n"
            "          ToolbarItem(placement: .topBarTrailing) {\n"
            "            if activeFilterCount > 0 { SearchActiveFilterToolbarButton() } else { SearchIdleFilterToolbarButton() }\n"
            "          }\n"
            "          .sharedBackgroundVisibility(activeFilterCount > 0 ? .hidden : .automatic)\n"
            "          .chogumiSheetZoomSource(id: id, in: ns)\n"
            "        }\n"
            "    }\n"
            "    let _ = ChogumiWheelSwipeController.self\n"
            "  }\n"
            "}\n"
            "private struct SearchScopeToolbarMenu: View {\n"
            "  var body: some View { Image(systemName: s).imageScale(.small).labelStyle(.iconOnly) }\n"
            "}\n"
        )
        hits = check_file_contract("Chogumi/Features/Search/SearchScreen.swift", bad_search)
        self.assertTrue(any("found 2 `.topBarTrailing`" in h for h in hits), hits)
        self.assertTrue(any("SearchPinShelfToolbarButton" in h for h in hits), hits)
        self.assertTrue(any("SearchActiveFilterToolbarButton" in h for h in hits), hits)
        self.assertTrue(any(".chogumiSheetZoomSource(" in h for h in hits), hits)
        self.assertTrue(any("sharedBackgroundVisibility" in h for h in hits), hits)
        self.assertTrue(any("ChogumiBadgedOrbButton" in h for h in hits), hits)

        good_search = (
            "struct SearchScreen {\n"
            "  var body: some View {\n"
            "    NavigationStack {\n"
            "      Color.clear\n"
            "        .toolbar {\n"
            "          ToolbarItem(placement: .principal) { WheelCapsulePicker() }\n"
            "            .sharedBackgroundVisibility(.hidden)\n"
            "          ToolbarItem(placement: .topBarTrailing) { ChogumiBadgedOrbButton() }\n"
            "            .sharedBackgroundVisibility(.hidden)\n"
            "        }\n"
            "    }\n"
            "    let _ = ChogumiWheelSwipeController.self\n"
            "  }\n"
            "}\n"
            "private struct SearchScopeToolbarMenu: View {\n"
            "  var body: some View { Image(systemName: s).imageScale(.small).labelStyle(.iconOnly) }\n"
            "}\n"
        )
        self.assertEqual(
            check_file_contract("Chogumi/Features/Search/SearchScreen.swift", good_search),
            [],
        )

        # CoverBadge.swift: ChogumiBadgedOrbButton must place .chogumiZoomSource BEFORE ChogumiCountBadge,
        # and ChogumiCountBadge must inset its accent fill under strokeBorder.
        bad_badge = (
            "public struct ChogumiCountBadge: View {\n"
            "  public var body: some View { Text(\"1\").background(ChogumiColors.accent, in: .capsule) }\n"
            "}\n"
            "public struct ChogumiBadgedOrbButton: View {\n"
            "  public var body: some View {\n"
            "    Circle().overlay { ChogumiCountBadge(text: \"1\") }.chogumiZoomSource(id: id, in: ns, cornerRadius: 22)\n"
            "  }\n"
            "}\n"
        )
        badge_hits = check_file_contract(
            "Packages/ChogumiKit/Sources/ChogumiUI/CoverBadge.swift",
            bad_badge,
        )
        self.assertTrue(any("BEFORE overlaying `ChogumiCountBadge(`" in h for h in badge_hits), badge_hits)
        self.assertTrue(any("must inset its accent capsule fill" in h for h in badge_hits), badge_hits)

        good_badge = (
            "public struct ChogumiCountBadge: View {\n"
            "  public var body: some View { Text(\"1\").background { Capsule().inset(by: 0.75).fill(ChogumiColors.accent) } }\n"
            "}\n"
            "public struct ChogumiBadgedOrbButton: View {\n"
            "  public var body: some View {\n"
            "    Circle().chogumiZoomSource(id: id, in: ns, cornerRadius: 22).overlay { ChogumiCountBadge(text: \"1\") }\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(
            check_file_contract(
                "Packages/ChogumiKit/Sources/ChogumiUI/CoverBadge.swift",
                good_badge,
            ),
            [],
        )

    def test_locks_search_filter_bento_matrix_and_forbids_legacy_sheet_title(self) -> None:
        legacy_sheet = (
            "struct SearchFilterSheetView {\n"
            '  var sheetTitle: String = "一屏结构化筛选"\n'
            "}\n"
        )
        legacy_hits = check_file_contract(
            "Chogumi/Features/Search/SearchFilterSheetView.swift",
            legacy_sheet,
        )
        self.assertTrue(any('var sheetTitle: String = "筛选"' in h for h in legacy_hits), legacy_hits)
        self.assertTrue(any("SearchFilterBentoPresentation" in h for h in legacy_hits), legacy_hits)
        self.assertTrue(any("一屏结构化筛选" in h for h in legacy_hits), legacy_hits)

        legacy_screen_hits = check_file_contract(
            "Chogumi/Features/Search/SearchScreen.swift",
            'let label = "打开一屏结构化筛选"\n',
        )
        self.assertTrue(any("一屏结构化筛选" in h for h in legacy_screen_hits), legacy_screen_hits)

        legacy_pres_hits = check_file_contract(
            "Packages/ChogumiKit/Sources/ChogumiUI/SearchPresentation.swift",
            'public let legacyTitle = "一屏结构化筛选"\n',
        )
        self.assertTrue(any("一屏结构化筛选" in h for h in legacy_pres_hits), legacy_pres_hits)

        compliant_sheet = (
            "struct SearchFilterSheetView {\n"
            '  var sheetTitle: String = "筛选"\n'
            "  var body: some View {\n"
            "    let orderedDrawers = SearchFilterBentoPresentation.orderedDrawers(for: selectedType)\n"
            "    let _ = orderedDrawers\n"
            "    themeWordsBentoCard()\n"
            "    dimensionBentoCard()\n"
            "    airtimeBentoCard()\n"
            "    let _ = SearchYearRangeSliderView.self\n"
            "    let _ = (airtime.airtimeReadout(), airtime.airtimeHint)\n"
            "    if viewModel.canToggleExplorePin { viewModel.onToggleExplorePin() }\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(
            check_file_contract(
                "Chogumi/Features/Search/SearchFilterSheetView.swift",
                compliant_sheet,
            ),
            [],
        )

    def test_locks_theme_words_first_in_search_filter_bento_order(self) -> None:
        demoted_theme_sheet = (
            "struct SearchFilterSheetView {\n"
            '  var sheetTitle: String = "筛选"\n'
            "  var body: some View {\n"
            "    let orderedDrawers = SearchFilterBentoPresentation.orderedDrawers(for: selectedType)\n"
            "    let _ = orderedDrawers\n"
            "    dimensionBentoCard()\n"
            "    themeWordsBentoCard()\n"
            "    airtimeBentoCard()\n"
            "    let _ = SearchYearRangeSliderView.self\n"
            "    let _ = (airtime.airtimeReadout(), airtime.airtimeHint)\n"
            "    if viewModel.canToggleExplorePin { viewModel.onToggleExplorePin() }\n"
            "  }\n"
            "}\n"
        )
        sheet_hits = check_file_contract(
            "Chogumi/Features/Search/SearchFilterSheetView.swift",
            demoted_theme_sheet,
        )
        self.assertTrue(
            any("themeWordsBentoCard(" in h for h in sheet_hits),
            sheet_hits,
        )

        demoted_pres = (
            "public enum SearchFilterBentoPresentation {\n"
            "  public static func orderedDrawers(for subjectType: SubjectType?) -> [SearchFilterBentoDrawerID] {\n"
            "    var drawers: [SearchFilterBentoDrawerID] = []\n"
            "    drawers.append(.dimension(.category))\n"
            "    drawers.append(.themeWords)\n"
            "    drawers.append(.airtime)\n"
            "    return drawers\n"
            "  }\n"
            "}\n"
        )
        pres_hits = check_file_contract(
            "Packages/ChogumiKit/Sources/ChogumiUI/SearchPresentation.swift",
            demoted_pres,
        )
        self.assertTrue(
            any("orderedDrawers(for:)" in h for h in pres_hits),
            pres_hits,
        )

        compliant_pres = (
            "public enum SearchFilterBentoPresentation {\n"
            "  public static func orderedDrawers(for subjectType: SubjectType?) -> [SearchFilterBentoDrawerID] {\n"
            "    var drawers: [SearchFilterBentoDrawerID] = []\n"
            "    drawers.append(.themeWords)\n"
            "    drawers.append(.dimension(.category))\n"
            "    drawers.append(.airtime)\n"
            "    return drawers\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(
            check_file_contract(
                "Packages/ChogumiKit/Sources/ChogumiUI/SearchPresentation.swift",
                compliant_pres,
            ),
            [],
        )


if __name__ == "__main__":
    unittest.main()
