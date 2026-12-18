"""Unit tests for tools/guards/check_explore.py."""

from __future__ import annotations

import unittest

from tools.guards.check_explore import check_file_contract


class CheckExploreTests(unittest.TestCase):
    def test_carousel_stops_motion_and_keeps_curtain_full_bleed(self) -> None:
        root = "Chogumi/Features/Explore/"
        hits = check_file_contract(root + "ExploreFolioSlide.swift", "// stopDeviceMotionUpdates()")
        self.assertTrue(any("stopDeviceMotionUpdates" in h for h in hits))
        self.assertTrue(any("accessibilityReduceMotion" in h for h in hits))
        self.assertTrue(any("onScrollVisibilityChange" in h for h in hits))
        curtain = root + "ExploreCurtainSlide.swift"
        pinned = "let scale = HeroLayoutMetrics.pinnedArtworkScale(context: context, viewportMinY: y)"
        self.assertTrue(check_file_contract(curtain, pinned + "\nposter.overlay { SubjectPoster(rawURL: url) }"))
        self.assertTrue(check_file_contract(curtain, "poster.mask { gradient }"))
        self.assertEqual(check_file_contract(curtain, pinned + "\nposter.mask { gradient }"), [])

    def test_catches_forbidden_shelf_jargon_in_explore_and_search_strings(self) -> None:
        bad_search = 'let label = "固定到探索页货架"\n'
        hits = check_file_contract("Chogumi/Features/Search/SearchScreen.swift", bad_search)
        self.assertEqual(len(hits), 1)
        self.assertIn("货架", hits[0])

        # Comments are ignored; user-visible string literals are caught
        ok_comment = '// 探索页货架内部说明\nlet label = "固定到探索页模块"\n'
        self.assertEqual(check_file_contract("Chogumi/Features/Search/SearchScreen.swift", ok_comment), [])

    def test_catches_per_row_arrange_buttons_and_missing_native_list_modifiers(self) -> None:
        bad_arrange = 'Button {} label: { Image(systemName: "arrow.up"); Image(systemName: "minus.circle") }\n'
        hits = check_file_contract("Chogumi/Features/Explore/ExploreArrangeViews.swift", bad_arrange)
        self.assertTrue(any("arrow.up" in h for h in hits))
        self.assertTrue(any("minus.circle" in h for h in hits))
        self.assertTrue(any(".onMove(" in h for h in hits))
        self.assertTrue(any(".deleteDisabled(true)" in h for h in hits))

    def test_catches_custom_pan_gesture_and_placeholder_reintroduction(self) -> None:
        bad_explore = "private struct HackPan: UIGestureRecognizerRepresentable {}\n"
        e_hits = check_file_contract("Chogumi/Features/Explore/CustomHack.swift", bad_explore)
        self.assertEqual(len(e_hits), 1)
        self.assertIn("UIGestureRecognizerRepresentable", e_hits[0])

        bad_reg = "case .explore: ExploreShellPlaceholderRoot(router: router)\n"
        r_hits = check_file_contract("Chogumi/Navigation/AppDestinationRegistry.swift", bad_reg)
        self.assertTrue(any("ExploreShellPlaceholderRoot" in h for h in r_hits))
        self.assertTrue(any("ExploreScreen(" in h for h in r_hits))
        self.assertTrue(any("case .searchBrowse(" in h for h in r_hits))
        self.assertTrue(any("router.openBrowseSearch(" in h for h in r_hits))

    def test_catches_missing_router_browse_search_and_forbidden_trends_auto_activation(self) -> None:
        bad_router = (
            "func openContextualSearch() { openSearch(initialCriteria: defaultExploreSearchCriteria(for: .anime)) }\n"
        )
        hits = check_file_contract("Chogumi/Navigation/AppRouter.swift", bad_router)
        self.assertTrue(any("exploreSelectedType" in h for h in hits))
        self.assertTrue(any("exploreSearchAll" in h for h in hits))
        self.assertTrue(any("ExplorePresentation.resolveContextualSearch(" in h for h in hits))
        self.assertTrue(any("case searchBrowse(" in h for h in hits))
        self.assertTrue(any("func openBrowseSearch(" in h for h in hits))
        self.assertTrue(any("defaultExploreSearchCriteria" in h for h in hits))

        shell_hits = check_file_contract("Chogumi/Shell/MainShellView.swift", "struct MainShellView {}\n")
        self.assertTrue(any("router.exploreSearchAll" in h for h in shell_hits), shell_hits)

    def test_catches_eager_default_layout_and_missing_tile_reset_generation(self) -> None:
        bad_vm = "let layout = defaultShelfLayout(for: domain); self.activeFetchRound = round\n"
        vm_hits = check_file_contract("Chogumi/Features/Explore/ExploreViewModel.swift", bad_vm)
        self.assertTrue(any("defaultShelfLayout(for:" in h for h in vm_hits))
        self.assertTrue(any("activeFetchRound =" in h for h in vm_hits))
        self.assertTrue(any("ExploreFetchLifetimeTracker" in h for h in vm_hits))
        self.assertTrue(any("layoutLoadByType" in h for h in vm_hits))
        self.assertTrue(any("contentResetGeneration" in h for h in vm_hits))

        bad_tiles = (
            "struct ExploreTilesShelfView { "
            "let _ = (ExplorePresentation.rowWorks, ExplorePlatformLogoView.self, ExploreCompanyLogoPlateView.self, ExplorePresentation.decadeRulerTrackOffset); "
            "func f() { _ = self.chogumiWheelSwipeExcluded(); let x = (CGFloat(count - 1) * 0.5; companyMonogram(\"MA\") } }\n"
        )
        t_hits = check_file_contract("Chogumi/Features/Explore/ExploreTilesShelfViews.swift", bad_tiles)
        self.assertTrue(any("resetGeneration" in h for h in t_hits))
        self.assertTrue(any("ExploreEraStripView" in h for h in t_hits))
        self.assertTrue(any("ExploreCascadeWideTilesRow" in h for h in t_hits))
        self.assertTrue(any(".scrollDisabled(true)" in h for h in t_hits))
        self.assertTrue(any("secondaryButtonHitHeight" in h for h in t_hits))
        self.assertTrue(any("decadeRulerTrackOffset" in h for h in t_hits))
        self.assertTrue(any("(CGFloat(count - 1) * 0.5" in h for h in t_hits))
        self.assertTrue(any("companyMonogram(" in h for h in t_hits))

    def test_catches_hero_metadata_reintroduction_cramped_metrics_and_collage_filler(self) -> None:
        bad_hero = (
            "struct ExploreCinemaHeroView {\n"
            "  func f() { let metaParts = ExplorePresentation.heroMetaParts(s); if !metaParts.isEmpty {} }\n"
            "}\n"
        )
        h_hits = check_file_contract("Chogumi/Features/Explore/ExploreCinemaHeroView.swift", bad_hero)
        self.assertTrue(any("ExploreHeroCaptionView" in h for h in h_hits), h_hits)
        self.assertTrue(any("heroMetaParts" in h for h in h_hits), h_hits)
        self.assertTrue(any("metaParts" in h for h in h_hits), h_hits)
        self.assertTrue(any("if !metaParts.isEmpty" in h for h in h_hits), h_hits)

        bad_caption = (
            "public struct ExploreHeroCaptionView: View {\n"
            "  public let metaParts: [String]\n"
            "  var body: some View { MetaText(metaParts) }\n"
            "  private var metaLineStrut: some View { EmptyView() }\n"
            "}\n"
        )
        c_hits = check_file_contract(
            "Packages/ChogumiKit/Sources/ChogumiUI/ExplorePresentation.swift",
            bad_caption,
        )
        self.assertTrue(any("metaParts" in h for h in c_hits), c_hits)
        self.assertTrue(any("metaLineStrut" in h for h in c_hits), c_hits)
        self.assertTrue(any("MetaText(" in h for h in c_hits), c_hits)

        cramped_metrics = (
            "enum ExploreMetrics {\n"
            "  static let heroStageHeight: CGFloat = 248\n"
            "  static let heroPosterWidth: CGFloat = 176\n"
            "  static let heroPosterHeight: CGFloat = 235\n"
            "  static let heroSlideStepOffset: CGFloat = 146\n"
            "}\n"
        )
        m_hits = check_file_contract("Chogumi/Features/Explore/ExploreMetrics.swift", cramped_metrics)
        self.assertTrue(any("heroPosterWidth" in h for h in m_hits), m_hits)
        self.assertTrue(any("heroPosterHeight" in h for h in m_hits), m_hits)
        self.assertTrue(any("heroSlideStepOffset" in h for h in m_hits), m_hits)

        bad_works = (
            "struct ExploreWorksShelfView { "
            'let subtitle = "精选 \\(count) 部佳作"; '
            "let _ = (ExploreCoverFlowCaptionView.self, timelineYearsOf, stackedSpineTitle, coverFlowGeometry, deckCardGeometry); }\n"
        )
        w_hits = check_file_contract("Chogumi/Features/Explore/ExploreWorksShelfViews.swift", bad_works)
        self.assertTrue(any("ExplorePresentation.rankingCardPages" in h for h in w_hits))
        self.assertTrue(any("ExplorePresentation.collageRows" in h for h in w_hits))
        self.assertTrue(any("laurel.leading" in h for h in w_hits))
        self.assertTrue(any("ChogumiCoverScoreBadge.resolvedBadge(" in h for h in w_hits))
        self.assertTrue(any(".scrollDisabled(true)" in h for h in w_hits))
        self.assertTrue(any(".allowsHitTesting(false)" in h for h in w_hits))
        self.assertTrue(any("ExploreCoverFlowCaptionView" in h for h in w_hits))
        self.assertTrue(any("stackedSpineTitle" in h for h in w_hits))
        self.assertTrue(any("部佳作" in h for h in w_hits), w_hits)

    def test_forbids_wide_rectangle_3_group_icon_in_explore_toolbar(self) -> None:
        bad_explore = (
            'struct ExploreScreen {\n'
            '  let icon = Image(systemName: "rectangle.3.group")\n'
            '  func open() { router.openSearch(initialCriteria: c) }\n'
            '}\n'
        )
        hits = check_file_contract("Chogumi/Features/Explore/ExploreScreen.swift", bad_explore)
        self.assertTrue(any("rectangle.3.group" in h for h in hits), hits)
        self.assertTrue(any("square.grid.2x2" in h for h in hits), hits)
        self.assertTrue(any("router.openBrowseSearch(" in h for h in hits), hits)
        self.assertTrue(any("router.openSearch(" in h for h in hits), hits)

    def test_catches_hero_drag_gesture_and_requires_shared_horizontal_pan_bridge(self) -> None:
        multiline_drag_hero = (
            "struct ExploreCinemaHeroView {\n"
            "  var body: some View {\n"
            "    ZStack {}\n"
            "      .chogumiWheelSwipeExcluded()\n"
            "      .gesture(\n"
            "          DragGesture(minimumDistance: 10)\n"
            "      )\n"
            "  }\n"
            "}\n"
        )
        hits = check_file_contract("Chogumi/Features/Explore/ExploreCinemaHeroView.swift", multiline_drag_hero)
        self.assertTrue(any(".gesture(DragGesture" in h for h in hits), hits)
        self.assertTrue(any("DragGesture(" in h for h in hits), hits)
        self.assertTrue(any("ExplorePresentation.cinemaSlideDelta(" in h for h in hits), hits)
        self.assertTrue(any(".chogumiHorizontalPanGesture(" in h for h in hits), hits)
        self.assertTrue(any("ChogumiHorizontalCarouselSwipeMath.clampedDragOffsetX(" in h for h in hits), hits)
        self.assertTrue(any("ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(" in h for h in hits), hits)

        single_line_high_prio = (
            "struct ExploreCinemaHeroView {\n"
            "  var body: some View { ZStack {}.highPriorityGesture(DragGesture()) }\n"
            "}\n"
        )
        hp_hits = check_file_contract("Chogumi/Features/Explore/ExploreCinemaHeroView.swift", single_line_high_prio)
        self.assertTrue(any(".gesture(DragGesture" in h for h in hp_hits), hp_hits)

        valid_hero = (
            "struct ExploreCinemaHeroView {\n"
            "  var body: some View {\n"
            "    let _ = ExplorePresentation.cinemaSlideDelta(from: 0, to: 1, count: 2, dragDelta: 1)\n"
            "    let _ = ExplorePresentation.cinemaSlideGeometry(delta: 0)\n"
            "    let _ = ChogumiHorizontalCarouselSwipeMath.clampedDragOffsetX(0, stepOffset: 168, itemCount: 2, reduceMotion: false)\n"
            "    let _ = ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(translationX: 0, velocityX: 0, commitDistance: 48, commitVelocity: 300, itemCount: 2, isCancelled: false)\n"
            "    ZStack {\n"
            "      ChogumiCoverBadgeOverlay(posterCornerRadius: 20)\n"
            "      ExploreHeroCaptionView(rankIndex: 0, totalCount: 1, title: \"A\", year: nil, ratingScore: nil)\n"
            "    }\n"
            "    .subjectCollectionContextMenu()\n"
            "    .chogumiWheelSwipeExcluded()\n"
            "    .chogumiHorizontalPanGesture(isEnabled: true, onChanged: { _ in }, onEnded: { _, _, _ in })\n"
            "  }\n"
            "}\n"
        )
        self.assertEqual(
            check_file_contract("Chogumi/Features/Explore/ExploreCinemaHeroView.swift", valid_hero),
            [],
        )

        wheel_hits = check_file_contract(
            "Packages/ChogumiKit/Sources/ChogumiUI/WheelPagerStage.swift",
            "struct StubWheelPagerStage {}\n",
        )
        self.assertTrue(any("func chogumiHorizontalPanGesture(" in h for h in wheel_hits), wheel_hits)
        self.assertTrue(any("public enum ChogumiHorizontalPanPolicy" in h for h in wheel_hits), wheel_hits)
        self.assertTrue(any("public enum ChogumiHorizontalCarouselSwipeMath" in h for h in wheel_hits), wheel_hits)


if __name__ == "__main__":
    unittest.main()
