"""Unit tests for tools/guards/check_transitions.py (T1-T10)."""

from __future__ import annotations

import unittest

from tools.guards.check_transitions import (
    APP_ROUTER_REL,
    EXPECTED_CARD_ZOOM_FILES,
    IMAGE_VIEWER_REL,
    MAIN_SHELL_REL,
    NATIVE_TAB_BAR_REL,
    SIDEBAR_CONTAINER_REL,
    TRANSITION_POLICY_REL,
    check_source_file,
    check_t8_dismissing_hit_shield_contract,
    check_t8_expected_card_zoom_files,
    check_t8_transition_policy_contract,
    check_t8_zoom_destination_container_background,
)


class CheckTransitionsTests(unittest.TestCase):
    # MARK: - T1

    def test_t1_forbids_raw_zoom_transition_outside_transition_policy(self) -> None:
        bad_direct = (
            "struct DetailView: View {\n"
            "    @Namespace private var ns\n"
            "    var body: some View {\n"
            "        Text(\"Hi\").navigationTransition(.zoom(sourceID: \"a\", in: ns))\n"
            "    }\n"
            "}\n"
        )
        hits = check_source_file("Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift", bad_direct)
        self.assertEqual(len(hits), 1, hits)
        self.assertIn("[T1]", hits[0])

        bad_indirect = (
            "func makeTransition(ns: Namespace.ID) {\n"
            "    let _ = ZoomNavigationTransition.zoom(sourceID: \"a\", in: ns)\n"
            "}\n"
        )
        hits_indirect = check_source_file("Chogumi/Navigation/AppDestinationRegistry.swift", bad_indirect)
        self.assertEqual(len(hits_indirect), 1, hits_indirect)
        self.assertIn("[T1]", hits_indirect[0])

        # Allowed inside TransitionPolicy.swift
        allowed = (
            "func apply(content: Content, id: ChogumiTransitionSourceID, ns: Namespace.ID) -> some View {\n"
            "    content.navigationTransition(.zoom(sourceID: id, in: ns))\n"
            "}\n"
        )
        self.assertEqual(check_source_file(TRANSITION_POLICY_REL, allowed), [])

        # Comments mentioning `.navigationTransition(.zoom(` are ignored
        comment_only = "// Use chogumiAnchoredSheetTransition instead of .navigationTransition(.zoom(sourceID: id, in: ns))\n"
        self.assertEqual(check_source_file("Chogumi/Features/Today/TodayScreen.swift", comment_only), [])

    # MARK: - T2

    def test_t2_forbids_unguarded_ios27_transition_apis(self) -> None:
        unguarded_any = (
            "func body(content: Content) -> some View {\n"
            "    content.navigationTransition(AnyNavigationTransition(.automatic))\n"
            "}\n"
        )
        hits = check_source_file(TRANSITION_POLICY_REL, unguarded_any)
        self.assertEqual(len(hits), 1, hits)
        self.assertIn("[T2]", hits[0])

        unguarded_crossfade = (
            "var body: some View {\n"
            "    Text(\"Sheet\").navigationTransition(.crossFade)\n"
            "}\n"
        )
        hits_cf = check_source_file("Chogumi/Features/Shared/FooSheet.swift", unguarded_crossfade)
        self.assertEqual(len(hits_cf), 1, hits_cf)
        self.assertIn("[T2]", hits_cf[0])

        wrong_else_branch = (
            "func body(content: Content) -> some View {\n"
            "    if #available(iOS 27.0, *) {\n"
            "        content.navigationTransition(.automatic)\n"
            "    } else {\n"
            "        content.navigationTransition(AnyNavigationTransition(.automatic))\n"
            "    }\n"
            "}\n"
        )
        hits_else = check_source_file(TRANSITION_POLICY_REL, wrong_else_branch)
        self.assertEqual(len(hits_else), 1, hits_else)
        self.assertIn("[T2]", hits_else[0])

        wrong_ios26_check = (
            "func body(content: Content) -> some View {\n"
            "    if #available(iOS 26.0, *) {\n"
            "        content.navigationTransition(.crossFade)\n"
            "    }\n"
            "}\n"
        )
        hits_26 = check_source_file(TRANSITION_POLICY_REL, wrong_ios26_check)
        self.assertEqual(len(hits_26), 1, hits_26)
        self.assertIn("[T2]", hits_26[0])

        inside_guard_else = (
            "func body(content: Content) -> some View {\n"
            "    guard #available(iOS 27.0, *) else {\n"
            "        return content.navigationTransition(AnyNavigationTransition(.automatic))\n"
            "    }\n"
            "    return content.navigationTransition(.automatic)\n"
            "}\n"
        )
        hits_guard_else = check_source_file(TRANSITION_POLICY_REL, inside_guard_else)
        self.assertEqual(len(hits_guard_else), 1, hits_guard_else)
        self.assertIn("[T2]", hits_guard_else[0])

        # Valid: inside `if #available(iOS 27.0, *)`
        valid_if = (
            "func body(content: Content) -> some View {\n"
            "    if #available(iOS 27.0, *) {\n"
            "        let t: AnyNavigationTransition = if cond {\n"
            "            AnyNavigationTransition(.zoom(sourceID: id, in: ns))\n"
            "        } else {\n"
            "            AnyNavigationTransition(.automatic)\n"
            "        }\n"
            "        content.navigationTransition(t)\n"
            "    } else {\n"
            "        content.navigationTransition(.automatic)\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(check_source_file(TRANSITION_POLICY_REL, valid_if), [])

        # Valid: after `guard #available(iOS 27.0, *) else { ... }`
        valid_guard = (
            "func body(content: Content) -> some View {\n"
            "    guard #available(iOS 27.0, *) else {\n"
            "        return content.navigationTransition(.automatic)\n"
            "    }\n"
            "    return content.navigationTransition(AnyNavigationTransition(.crossFade))\n"
            "}\n"
        )
        self.assertEqual(check_source_file(TRANSITION_POLICY_REL, valid_guard), [])

        # Valid: inside `@available(iOS 27.0, *)` declaration
        valid_attr = (
            "@available(iOS 27.0, *)\n"
            "private func applyFade(_ content: Content) -> some View {\n"
            "    content.navigationTransition(.crossFade)\n"
            "}\n"
        )
        self.assertEqual(check_source_file(TRANSITION_POLICY_REL, valid_attr), [])

    # MARK: - T3

    def test_t3_forbids_non_rounded_rectangle_clip_shapes_in_matched_source(self) -> None:
        for bad_shape in (
            "ChogumiCornerShape(radius: 12)",
            "ConcentricRectangle()",
            "Capsule()",
            "Circle()",
            ".capsule",
            ".circle",
        ):
            trailing_bad = (
                "poster.matchedTransitionSource(id: id, in: ns) { config in\n"
                f"    config.clipShape({bad_shape})\n"
                "}\n"
            )
            hits = check_source_file("Chogumi/Features/Today/Card.swift", trailing_bad)
            self.assertEqual(len(hits), 1, f"expected violation for {bad_shape}, got {hits}")
            self.assertIn("[T3]", hits[0])

            labeled_bad = (
                "poster.matchedTransitionSource(\n"
                "    id: id,\n"
                "    in: ns,\n"
                f"    configuration: {{ $0.clipShape({bad_shape}) }}\n"
                ")\n"
            )
            hits_labeled = check_source_file("Chogumi/Features/Today/Card.swift", labeled_bad)
            self.assertEqual(len(hits_labeled), 1, f"expected violation for labeled {bad_shape}, got {hits_labeled}")
            self.assertIn("[T3]", hits_labeled[0])

        # Valid: RoundedRectangle with continuous corners
        valid = (
            "poster.matchedTransitionSource(id: id, in: ns) { configuration in\n"
            "    configuration.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))\n"
            "}\n"
        )
        self.assertEqual(check_source_file(TRANSITION_POLICY_REL, valid), [])

        # Unrelated .clipShape(Capsule()) outside matchedTransitionSource is unaffected
        unrelated = (
            "Text(\"Badge\")\n"
            "    .clipShape(Capsule())\n"
            "    .matchedTransitionSource(id: id, in: ns)\n"
        )
        self.assertEqual(check_source_file("Chogumi/Features/Today/Card.swift", unrelated), [])

    # MARK: - T4

    def test_t4_forbids_matched_geometry_in_lazy_containers_and_requires_reduce_motion(self) -> None:
        missing_reduce_motion = (
            "struct TabStrip: View {\n"
            "    @Namespace private var ns\n"
            "    var body: some View {\n"
            "        HStack {\n"
            "            Capsule().matchedGeometryEffect(id: \"tab\", in: ns)\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
        hits_rm = check_source_file("Chogumi/Features/Foo/TabStrip.swift", missing_reduce_motion)
        self.assertEqual(len(hits_rm), 1, hits_rm)
        self.assertIn("[T4]", hits_rm[0])
        self.assertIn("reduceMotion", hits_rm[0])

        in_lazy_vstack = (
            "struct FeedView: View {\n"
            "    @Namespace private var ns\n"
            "    @Environment(\\.accessibilityReduceMotion) private var reduceMotion\n"
            "    var body: some View {\n"
            "        LazyVStack(spacing: 8) {\n"
            "            ForEach(items) { item in\n"
            "                if !reduceMotion {\n"
            "                    Row().matchedGeometryEffect(id: item.id, in: ns)\n"
            "                }\n"
            "            }\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
        hits_lazy_v = check_source_file("Chogumi/Features/Foo/FeedView.swift", in_lazy_vstack)
        self.assertEqual(len(hits_lazy_v), 1, hits_lazy_v)
        self.assertIn("[T4]", hits_lazy_v[0])
        self.assertIn("LazyVStack", hits_lazy_v[0])

        in_lazy_vgrid = (
            "struct GridView: View {\n"
            "    @Namespace private var ns\n"
            "    @Environment(\\.accessibilityReduceMotion) private var reduceMotion\n"
            "    var body: some View {\n"
            "        LazyVGrid(columns: cols) {\n"
            "            ForEach(items) { item in\n"
            "                if !reduceMotion {\n"
            "                    Tile().matchedGeometryEffect(id: item.id, in: ns)\n"
            "                }\n"
            "            }\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
        hits_lazy_g = check_source_file("Chogumi/Features/Foo/GridView.swift", in_lazy_vgrid)
        self.assertEqual(len(hits_lazy_g), 1, hits_lazy_g)
        self.assertIn("[T4]", hits_lazy_g[0])
        self.assertIn("LazyVGrid", hits_lazy_g[0])

        # Valid: LazyVStack in one view/method and matchedGeometryEffect in an HStack header with reduceMotion
        valid = (
            "struct ScreenView: View {\n"
            "    @Namespace private var ns\n"
            "    @Environment(\\.accessibilityReduceMotion) private var reduceMotion\n"
            "    var body: some View {\n"
            "        VStack {\n"
            "            HStack {\n"
            "                if !reduceMotion {\n"
            "                    Capsule().matchedGeometryEffect(id: \"pill\", in: ns)\n"
            "                }\n"
            "            }\n"
            "            LazyVStack {\n"
            "                Text(\"Row\")\n"
            "            }\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(check_source_file("Chogumi/Features/Foo/ScreenView.swift", valid), [])

    def test_t4_requires_per_site_reduce_motion_gate(self) -> None:
        # Mere @Environment declaration + withAnimation(..., reducedMotion: reduceMotion)
        # must NOT satisfy T4 when .matchedGeometryEffect itself is ungated.
        declared_only = (
            "struct BinarySwitch: View {\n"
            "    @Namespace private var ns\n"
            "    @Environment(\\.accessibilityReduceMotion) private var reduceMotion\n"
            "    var body: some View {\n"
            "        Button {\n"
            "            let anim = ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion)\n"
            "            withAnimation(anim) { selected = true }\n"
            "        } label: {\n"
            "            if isSelected {\n"
            "                Capsule().matchedGeometryEffect(id: \"thumb\", in: ns)\n"
            "            }\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
        hits = check_source_file("Chogumi/Features/Foo/BinarySwitch.swift", declared_only)
        self.assertEqual(len(hits), 1, hits)
        self.assertIn("[T4]", hits[0])
        self.assertIn(":10:", hits[0])

        # Second ungated call site in a file that already has one gated site must still be caught.
        mixed_sites = (
            "struct DualTabs: View {\n"
            "    @Namespace private var ns\n"
            "    @Environment(\\.accessibilityReduceMotion) private var reduceMotion\n"
            "    var body: some View {\n"
            "        VStack {\n"
            "            if !reduceMotion {\n"
            "                Capsule().matchedGeometryEffect(id: \"first\", in: ns)\n"
            "            }\n"
            "            if isSelected {\n"
            "                Capsule().matchedGeometryEffect(id: \"second\", in: ns)\n"
            "            }\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
        hits_mixed = check_source_file("Chogumi/Features/Foo/DualTabs.swift", mixed_sites)
        self.assertEqual(len(hits_mixed), 1, hits_mixed)
        self.assertIn("[T4]", hits_mixed[0])
        self.assertIn(":10:", hits_mixed[0])

        # Inverted branches must be rejected.
        wrong_then = (
            "struct WrongThen: View {\n"
            "    @Environment(\\.accessibilityReduceMotion) private var reduceMotion\n"
            "    var body: some View {\n"
            "        if reduceMotion {\n"
            "            Capsule().matchedGeometryEffect(id: \"pill\", in: ns)\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(len(check_source_file("Chogumi/Features/Foo/WrongThen.swift", wrong_then)), 1)

        wrong_else = (
            "struct WrongElse: View {\n"
            "    @Environment(\\.accessibilityReduceMotion) private var reduceMotion\n"
            "    var body: some View {\n"
            "        if !reduceMotion {\n"
            "            Capsule()\n"
            "        } else {\n"
            "            Capsule().matchedGeometryEffect(id: \"pill\", in: ns)\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(len(check_source_file("Chogumi/Features/Foo/WrongElse.swift", wrong_else)), 1)

        disjunction_then = (
            "struct DisjunctionThen: View {\n"
            "    @Environment(\\.accessibilityReduceMotion) private var reduceMotion\n"
            "    var body: some View {\n"
            "        if !reduceMotion || forceSlide {\n"
            "            Capsule().matchedGeometryEffect(id: \"pill\", in: ns)\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(len(check_source_file("Chogumi/Features/Foo/DisjunctionThen.swift", disjunction_then)), 1)

        conjunction_else = (
            "struct ConjunctionElse: View {\n"
            "    @Environment(\\.accessibilityReduceMotion) private var reduceMotion\n"
            "    var body: some View {\n"
            "        if isSelected && reduceMotion {\n"
            "            Capsule()\n"
            "        } else {\n"
            "            Capsule().matchedGeometryEffect(id: \"pill\", in: ns)\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(len(check_source_file("Chogumi/Features/Foo/ConjunctionElse.swift", conjunction_else)), 1)

        inside_guard_else = (
            "func indicator() -> some View {\n"
            "    guard !reduceMotion else {\n"
            "        return Capsule().matchedGeometryEffect(id: \"pill\", in: ns)\n"
            "    }\n"
            "    return Capsule()\n"
            "}\n"
        )
        self.assertEqual(len(check_source_file("Chogumi/Features/Foo/GuardElse.swift", inside_guard_else)), 1)

        # Valid patterns: `if reduceMotion { ... } else { ... }`, inline ternary ID, and `guard !reduceMotion`.
        valid_else = (
            "struct ValidElse: View {\n"
            "    @Environment(\\.accessibilityReduceMotion) private var reduceMotion\n"
            "    var body: some View {\n"
            "        if reduceMotion {\n"
            "            Capsule()\n"
            "        } else {\n"
            "            Capsule().matchedGeometryEffect(id: \"pill\", in: ns)\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(check_source_file("Chogumi/Features/Foo/ValidElse.swift", valid_else), [])

        valid_ternary = (
            "struct ValidTernary: View {\n"
            "    @Environment(\\.accessibilityReduceMotion) private var reduceMotion\n"
            "    var body: some View {\n"
            "        Capsule().matchedGeometryEffect(\n"
            "            id: reduceMotion ? \"pill-\\(idx)\" : \"pill\",\n"
            "            in: ns\n"
            "        )\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(check_source_file("Chogumi/Features/Foo/ValidTernary.swift", valid_ternary), [])

        valid_guard = (
            "func indicator() -> some View {\n"
            "    guard !reduceMotion else {\n"
            "        return Capsule()\n"
            "    }\n"
            "    return Capsule().matchedGeometryEffect(id: \"pill\", in: ns)\n"
            "}\n"
        )
        self.assertEqual(check_source_file("Chogumi/Features/Foo/ValidGuard.swift", valid_guard), [])

    # MARK: - T5

    def test_t5_forbids_zoom_source_after_poster_or_collection_context_menu(self) -> None:
        bad_direct = (
            "SubjectPoster(rawURL: url)\n"
            "    .subjectCollectionContextMenu(subject: subject, container: container)\n"
            "    .chogumiSheetZoomSource(id: sourceID, in: ns)\n"
        )
        hits_direct = check_source_file("Chogumi/Features/Today/Card.swift", bad_direct)
        self.assertEqual(len(hits_direct), 1, hits_direct)
        self.assertIn("[T5]", hits_direct[0])

        bad_intervening = (
            "SubjectPoster(rawURL: url)\n"
            "    .subjectPosterContextMenu(cornerRadius: 12) {\n"
            "        Button(\"Copy\") {}\n"
            "    }\n"
            "    .padding(.bottom, 4)\n"
            "    .overlay {\n"
            "        Color.clear\n"
            "    }\n"
            "    .matchedTransitionSource(id: sourceID, in: ns)\n"
        )
        hits_intervening = check_source_file("Chogumi/Features/Today/Card.swift", bad_intervening)
        self.assertEqual(len(hits_intervening), 1, hits_intervening)
        self.assertIn("[T5]", hits_intervening[0])

        bad_explicit_source = (
            "SubjectPoster(rawURL: url)\n"
            "    .subjectCollectionContextMenu(subject: subject, container: container)\n"
            "    .chogumiZoomSource(id: sourceID, in: ns, cornerRadius: 12)\n"
        )
        hits_explicit = check_source_file("Chogumi/Features/Today/Card.swift", bad_explicit_source)
        self.assertEqual(len(hits_explicit), 1, hits_explicit)
        self.assertIn("[T5]", hits_explicit[0])

        bad_card_source = (
            "VStack { SubjectPoster(rawURL: url) }\n"
            "    .subjectCollectionContextMenu(subject: subject, container: container)\n"
            "    .chogumiCardZoomSource(\n"
            "        target: .subject(id: 1),\n"
            "        surface: \"today\",\n"
            "        cornerRadius: ChogumiRadius.md\n"
            "    )\n"
        )
        hits_card = check_source_file("Chogumi/Features/Today/Card.swift", bad_card_source)
        self.assertEqual(len(hits_card), 1, hits_card)
        self.assertIn("[T5]", hits_card[0])
        self.assertIn("chogumiCardZoomSource", hits_card[0])

        # Valid: zoom source BEFORE context menu on same chain
        valid_before = (
            "VStack { SubjectPoster(rawURL: url) }\n"
            "    .chogumiCardZoomSource(\n"
            "        target: .subject(id: 1),\n"
            "        surface: \"today\",\n"
            "        cornerRadius: ChogumiRadius.md\n"
            "    )\n"
            "    .subjectCollectionContextMenu(subject: subject, container: container)\n"
        )
        self.assertEqual(check_source_file("Chogumi/Features/Today/Card.swift", valid_before), [])

        # Invalid: touch scope or poster anchor chained AFTER context menu
        bad_scope_after = (
            "Button(action: open) { SubjectPoster(rawURL: url) }\n"
            "    .subjectCollectionContextMenu(subject: subject, container: container)\n"
            "    .chogumiCardZoomTouchScope(target: .subject(id: 1), surface: \"today\")\n"
        )
        hits_scope = check_source_file("Chogumi/Features/Today/Card.swift", bad_scope_after)
        self.assertEqual(len(hits_scope), 1, hits_scope)
        self.assertIn("[T5]", hits_scope[0])

        bad_anchor_after = (
            "SubjectPoster(rawURL: url)\n"
            "    .subjectCollectionContextMenu(subject: subject, container: container)\n"
            "    .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)\n"
        )
        hits_anchor = check_source_file("Chogumi/Features/Today/Card.swift", bad_anchor_after)
        self.assertEqual(len(hits_anchor), 1, hits_anchor)
        self.assertIn("[T5]", hits_anchor[0])

        # Invalid: zoom source chained AFTER native SwiftUI .contextMenu
        bad_native_cm = (
            "Button(action: open) { SubjectPoster(rawURL: url) }\n"
            "    .contextMenu { Button(\"Open\") { open() } }\n"
            "    .chogumiCardZoomSource(target: .subject(id: 1), surface: \"today\", cornerRadius: ChogumiRadius.md)\n"
        )
        hits_native_cm = check_source_file("Chogumi/Features/Today/Card.swift", bad_native_cm)
        self.assertEqual(len(hits_native_cm), 1, hits_native_cm)
        self.assertIn("[T5]", hits_native_cm[0])

        # Valid: sibling view after a previous view's context menu
        valid_siblings = (
            "VStack {\n"
            "    SubjectPoster(rawURL: urlA)\n"
            "        .chogumiZoomSource(id: idA, in: ns, cornerRadius: 12)\n"
            "        .subjectCollectionContextMenu(subject: a, container: container)\n"
            "    SubjectPoster(rawURL: urlB)\n"
            "        .chogumiZoomSource(id: idB, in: ns, cornerRadius: 12)\n"
            "        .subjectCollectionContextMenu(subject: b, container: container)\n"
            "}\n"
        )
        self.assertEqual(check_source_file("Chogumi/Features/Today/Card.swift", valid_siblings), [])

    def test_t5_forbids_poster_context_menu_wrapping_transparent_title_container(self) -> None:
        # 1. Context menu chained on same view as .chogumiCardZoomTouchScope (wraps transparent title strip)
        bad_chained_touch_scope = (
            "Button(action: open) {\n"
            "    VStack {\n"
            "        SubjectPoster(rawURL: url)\n"
            "            .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)\n"
            "        Text(verbatim: title)\n"
            "    }\n"
            "}\n"
            ".buttonStyle(.plain)\n"
            ".chogumiCardZoomTouchScope(target: .subject(id: 1), surface: \"today.toWatch\")\n"
            ".subjectCollectionContextMenu(subjectId: 1, container: container)\n"
        )
        hits_chained = check_source_file("Chogumi/Features/Today/TodayToWatchSectionView.swift", bad_chained_touch_scope)
        self.assertEqual(len(hits_chained), 1, hits_chained)
        self.assertIn("[T5]", hits_chained[0])
        self.assertIn("chogumiCardZoomTouchScope", hits_chained[0])

        # 2. Context menu on outer ZStack enclosing .chogumiCardZoomTouchScope (e.g. ProgressPosterGridView)
        bad_outer_zstack = (
            "ZStack(alignment: .bottomTrailing) {\n"
            "    Button(action: open) {\n"
            "        VStack {\n"
            "            SubjectPoster(rawURL: url)\n"
            "                .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)\n"
            "            Text(verbatim: title)\n"
            "        }\n"
            "    }\n"
            "    .buttonStyle(.plain)\n"
            "    .chogumiCardZoomTouchScope(target: .subject(id: 1), surface: \"progress.grid.doing\")\n"
            "    ProgressActionPill()\n"
            "}\n"
            ".accessibilityElement(children: .contain)\n"
            ".subjectCollectionContextMenu(subjectId: 1, container: container)\n"
        )
        hits_zstack = check_source_file("Chogumi/Features/Progress/ProgressPosterGridView.swift", bad_outer_zstack)
        self.assertEqual(len(hits_zstack), 1, hits_zstack)
        self.assertIn("[T5]", hits_zstack[0])
        self.assertIn("chogumiCardZoomTouchScope", hits_zstack[0])

        # 3. Context menu on Button wrapping VStack/HStack around .chogumiCardZoomPosterAnchor even with outer touchScope
        bad_stack_around_anchor = (
            "VStack {\n"
            "    Button(action: open) {\n"
            "        VStack {\n"
            "            SubjectPoster(rawURL: url)\n"
            "                .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)\n"
            "            Text(verbatim: title)\n"
            "        }\n"
            "    }\n"
            "    .buttonStyle(.plain)\n"
            "    .subjectCollectionContextMenu(subjectId: 1, container: container)\n"
            "}\n"
            ".chogumiCardZoomTouchScope(target: .subject(id: 1), surface: \"userCollections.own.anime\")\n"
        )
        hits_stack = check_source_file("Chogumi/Features/Profile/UserCollectionsScreen.swift", bad_stack_around_anchor)
        self.assertEqual(len(hits_stack), 1, hits_stack)
        self.assertIn("[T5]", hits_stack[0])
        self.assertIn("VStack", hits_stack[0])

        # 4. Valid: poster-only Button with inner SubjectPoster(overlay: ZStack) + anchor + contextMenu, sibling title Button, outer touchScope
        valid_isolated = (
            "VStack(alignment: .leading, spacing: 0) {\n"
            "    Button(action: open) {\n"
            "        SubjectPoster(rawURL: url) {\n"
            "            ZStack {\n"
            "                ChogumiCoverBadgeOverlay(posterCornerRadius: ChogumiRadius.md)\n"
            "            }\n"
            "        }\n"
            "        .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)\n"
            "        .contentShape(ChogumiCornerShape(radius: ChogumiRadius.md))\n"
            "    }\n"
            "    .buttonStyle(.plain)\n"
            "    .accessibilityLabel(Text(verbatim: title))\n"
            "    .subjectCollectionContextMenu(subjectId: 1, container: container)\n"
            "    Button(action: open) {\n"
            "        Text(verbatim: title)\n"
            "            .padding(.top, ChogumiSpacing.xs)\n"
            "            .contentShape(.rect)\n"
            "    }\n"
            "    .buttonStyle(.plain)\n"
            "    .accessibilityHidden(true)\n"
            "}\n"
            ".chogumiCardZoomTouchScope(target: .subject(id: 1), surface: \"userCollections.own.anime\")\n"
        )
        self.assertEqual(
            check_source_file("Chogumi/Features/Profile/UserCollectionsScreen.swift", valid_isolated),
            [],
        )

    # MARK: - T6

    def test_t6_enforces_image_viewer_over_full_screen(self) -> None:
        bad_full_screen = (
            "final class ChogumiImageViewerViewController: UIViewController {}\n"
            "func present() {\n"
            "    viewer.modalPresentationStyle = .fullScreen\n"
            "}\n"
        )
        hits_bad = check_source_file(IMAGE_VIEWER_REL, bad_full_screen)
        self.assertEqual(len(hits_bad), 2, hits_bad)
        self.assertTrue(all("[T6]" in h for h in hits_bad), hits_bad)

        missing_over_full_screen = (
            "final class ChogumiImageViewerViewController: UIViewController {}\n"
            "func present() {\n"
            "    viewer.modalPresentationStyle = .pageSheet\n"
            "}\n"
        )
        hits_missing = check_source_file(IMAGE_VIEWER_REL, missing_over_full_screen)
        self.assertEqual(len(hits_missing), 1, hits_missing)
        self.assertIn("[T6]", hits_missing[0])

        # Forbidden UIKit preferredTransition = .zoom in image viewer controller
        bad_preferred_zoom = (
            "final class ChogumiImageViewerViewController: UIViewController {}\n"
            "func present() {\n"
            "    viewer.modalPresentationStyle = .overFullScreen\n"
            "    viewer.preferredTransition = .zoom { _ in nil }\n"
            "}\n"
        )
        hits_zoom = check_source_file(IMAGE_VIEWER_REL, bad_preferred_zoom)
        self.assertEqual(len(hits_zoom), 1, hits_zoom)
        self.assertIn("[T6]", hits_zoom[0])
        self.assertIn("preferredTransition", hits_zoom[0])

        # Forbidden bare property assignments inside VC methods/extensions (no leading dot)
        bad_bare_zoom = (
            "final class ChogumiImageViewerViewController: UIViewController {\n"
            "    override func viewDidLoad() {\n"
            "        modalPresentationStyle = .overFullScreen\n"
            "        preferredTransition = .zoom { _ in nil }\n"
            "    }\n"
            "}\n"
        )
        hits_bare_zoom = check_source_file(IMAGE_VIEWER_REL, bad_bare_zoom)
        self.assertEqual(len(hits_bare_zoom), 1, hits_bare_zoom)
        self.assertIn("[T6]", hits_bare_zoom[0])
        self.assertIn("preferredTransition", hits_bare_zoom[0])

        bad_bare_external = (
            "extension ChogumiImageViewerViewController {\n"
            "    func configure() {\n"
            "        modalPresentationStyle = .fullScreen\n"
            "        preferredTransition = .zoom { _ in nil }\n"
            "    }\n"
            "}\n"
        )
        hits_bare_ext = check_source_file("Chogumi/Features/Shared/ViewerExt.swift", bad_bare_external)
        self.assertEqual(len(hits_bare_ext), 2, hits_bare_ext)
        self.assertTrue(all("[T6]" in h for h in hits_bare_ext), hits_bare_ext)

        # Valid: keeps .overFullScreen (comment mentioning .fullScreenCover and preferredTransition is ignored)
        valid = (
            "/// Works from any .fullScreenCover or .sheet without preferredTransition = .zoom.\n"
            "final class ChogumiImageViewerViewController: UIViewController {}\n"
            "func present() {\n"
            "    viewer.modalPresentationStyle = .overFullScreen\n"
            "}\n"
        )
        self.assertEqual(check_source_file(IMAGE_VIEWER_REL, valid), [])

        # Valid: bare modalPresentationStyle = .overFullScreen inside VC init/method
        valid_bare = (
            "final class ChogumiImageViewerViewController: UIViewController {\n"
            "    func configure() {\n"
            "        modalPresentationStyle = .overFullScreen\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(check_source_file(IMAGE_VIEWER_REL, valid_bare), [])

    # MARK: - T7

    def test_t7_requires_source_wiring_on_image_viewer_request_factories(self) -> None:
        missing_cover_source = (
            "func tapCover() {\n"
            "    let req = ImageViewerRequest.subjectCover(\n"
            "        rawURL: subject.coverURL,\n"
            "        resolver: container.mediaURLResolver\n"
            "    )\n"
            "}\n"
        )
        hits_cover = check_source_file("Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift", missing_cover_source)
        self.assertEqual(len(hits_cover), 1, hits_cover)
        self.assertIn("[T7]", hits_cover[0])
        self.assertIn("sourceID:", hits_cover[0])

        missing_portrait_source = (
            "func tapAvatar() {\n"
            "    let req = ImageViewerRequest.portrait(\n"
            "        rawURL: user.avatarURL,\n"
            "        resolver: resolver\n"
            "    )\n"
            "}\n"
        )
        hits_portrait = check_source_file("Chogumi/Features/Profile/UserProfileScreen.swift", missing_portrait_source)
        self.assertEqual(len(hits_portrait), 1, hits_portrait)
        self.assertIn("[T7]", hits_portrait[0])

        missing_bbcode_scope = (
            "func tapImage() {\n"
            "    let req = ImageViewerRequest.bbCodeGallery(\n"
            "        items: galleryItems,\n"
            "        tappedGalleryIndex: item.galleryIndex,\n"
            "        tappedURL: resolvedURL,\n"
            "        resolver: mediaURLResolver\n"
            "    )\n"
            "}\n"
        )
        hits_bbcode = check_source_file("Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift", missing_bbcode_scope)
        self.assertEqual(len(hits_bbcode), 1, hits_bbcode)
        self.assertIn("[T7]", hits_bbcode[0])
        self.assertIn("sourceScope:", hits_bbcode[0])

        # Nested closure containing sourceID: must not mask a missing top-level sourceID:
        nested_only = (
            "func tapAvatar() {\n"
            "    let req = ImageViewerRequest.portrait(\n"
            "        rawURL: makeURL(sourceID: foo),\n"
            "        resolver: resolver\n"
            "    )\n"
            "}\n"
        )
        hits_nested = check_source_file("Chogumi/Features/Mono/MonoHeroStageView.swift", nested_only)
        self.assertEqual(len(hits_nested), 1, hits_nested)
        self.assertIn("[T7]", hits_nested[0])

        # Literal nil for sourceID: / sourceScope: must be rejected
        literal_nil_cover = (
            "func tapCover() {\n"
            "    let req = ImageViewerRequest.subjectCover(\n"
            "        rawURL: subject.coverURL,\n"
            "        resolver: container.mediaURLResolver,\n"
            "        sourceID: nil\n"
            "    )\n"
            "}\n"
        )
        hits_nil_cover = check_source_file("Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift", literal_nil_cover)
        self.assertEqual(len(hits_nil_cover), 1, hits_nil_cover)
        self.assertIn("[T7]", hits_nil_cover[0])
        self.assertIn("sourceID: nil", hits_nil_cover[0])

        literal_nil_portrait = (
            "func tapAvatar() {\n"
            "    let req = ImageViewerRequest.portrait(\n"
            "        rawURL: user.avatarURL,\n"
            "        resolver: resolver,\n"
            "        sourceID: (nil)\n"
            "    )\n"
            "}\n"
        )
        hits_nil_portrait = check_source_file("Chogumi/Features/Profile/UserProfileScreen.swift", literal_nil_portrait)
        self.assertEqual(len(hits_nil_portrait), 1, hits_nil_portrait)
        self.assertIn("[T7]", hits_nil_portrait[0])

        literal_nil_scope = (
            "func tapImage() {\n"
            "    let req = ImageViewerRequest.bbCodeGallery(\n"
            "        items: galleryItems,\n"
            "        tappedGalleryIndex: 0,\n"
            "        tappedURL: resolvedURL,\n"
            "        resolver: mediaURLResolver,\n"
            "        sourceScope: nil\n"
            "    )\n"
            "}\n"
        )
        hits_nil_scope = check_source_file("Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift", literal_nil_scope)
        self.assertEqual(len(hits_nil_scope), 1, hits_nil_scope)
        self.assertIn("[T7]", hits_nil_scope[0])
        self.assertIn("sourceScope: nil", hits_nil_scope[0])

        # Valid wired calls + #if DEBUG block ignored
        valid_all = (
            "func wireAll() {\n"
            "    let _ = ImageViewerRequest.subjectCover(\n"
            "        rawURL: url,\n"
            "        resolver: resolver,\n"
            "        sourceID: coverSourceID\n"
            "    )\n"
            "    let _ = ImageViewerRequest.portrait(\n"
            "        rawURL: url,\n"
            "        resolver: resolver,\n"
            "        sourceID: avatarSourceID\n"
            "    )\n"
            "    let _ = ImageViewerRequest.bbCodeGallery(\n"
            "        items: galleryItems,\n"
            "        tappedGalleryIndex: 0,\n"
            "        tappedURL: url,\n"
            "        resolver: resolver,\n"
            "        sourceScope: contentKey\n"
            "    )\n"
            "}\n"
            "#if DEBUG\n"
            "func previewOnly() {\n"
            "    let _ = ImageViewerRequest.portrait(rawURL: url, resolver: resolver)\n"
            "}\n"
            "#endif\n"
        )
        self.assertEqual(check_source_file("Chogumi/Features/Shared/Demo.swift", valid_all), [])

    # MARK: - T8

    def test_t8_forbids_retired_push_zoom_plumbing_on_subject_mono_and_callers(self) -> None:
        bad_subject_dest = (
            "struct SubjectDetailScreen: View {\n"
            "    var body: some View {\n"
            "        Color.clear.chogumiZoomDestination(sourceID: zoomSource)\n"
            "    }\n"
            "}\n"
        )
        hits_subj = check_source_file("Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift", bad_subject_dest)
        self.assertEqual(len(hits_subj), 1, hits_subj)
        self.assertIn("[T8]", hits_subj[0])
        self.assertIn("chogumiZoomDestination", hits_subj[0])

        bad_mono_dest = (
            "struct MonoScreen: View {\n"
            "    var body: some View {\n"
            "        Color.clear.chogumiZoomDestination(sourceID: zoomSource)\n"
            "    }\n"
            "}\n"
        )
        hits_mono = check_source_file("Chogumi/Features/Mono/MonoScreen.swift", bad_mono_dest)
        self.assertEqual(len(hits_mono), 1, hits_mono)
        self.assertIn("[T8]", hits_mono[0])

        bad_caller = (
            "SubjectPoster(rawURL: url)\n"
            "    .chogumiTabZoomSource(id: sourceID, cornerRadius: 12)\n"
        )
        hits_caller = check_source_file("Chogumi/Features/Today/TodayScreen.swift", bad_caller)
        self.assertEqual(len(hits_caller), 1, hits_caller)
        self.assertIn("[T8]", hits_caller[0])
        self.assertIn("chogumiTabZoomSource", hits_caller[0])

        bad_policy = "let spec = ChogumiTransitionSpec.coverExpand(source: nil); let _ = ChogumiZoomRoutePolicy.self\n"
        hits_policy = check_source_file(APP_ROUTER_REL, bad_policy)
        self.assertEqual(len(hits_policy), 2, hits_policy)
        self.assertTrue(all("[T8]" in h for h in hits_policy), hits_policy)

        bad_closure = "struct NavActions { let onOpenSubjectWithSource: (Int, ChogumiTransitionSourceID?) -> Void }\n"
        hits_closure = check_source_file("Chogumi/Features/Today/TodayScreen.swift", bad_closure)
        self.assertEqual(len(hits_closure), 1, hits_closure)
        self.assertIn("[T8]", hits_closure[0])
        self.assertIn("onOpenSubjectWithSource", hits_closure[0])

    def test_t8_enforces_zero_coupling_route_and_discrete_card_zoom_contract(self) -> None:
        # 1. AppRouteDestination must stay 100% free of zoomSource / sourceID payloads.
        bad_route_enum = (
            "nonisolated enum AppRouteDestination: Hashable, Sendable {\n"
            "    case subject(id: Int, zoomSource: ChogumiTransitionSourceID? = nil)\n"
            "    case mono(type: MonoType, id: Int)\n"
            "}\n"
        )
        hits_route = check_source_file(APP_ROUTER_REL, bad_route_enum)
        self.assertEqual(len(hits_route), 1, hits_route)
        self.assertIn("[T8]", hits_route[0])
        self.assertIn("AppRouteDestination.subject", hits_route[0])

        clean_route_enum = (
            "nonisolated enum AppRouteDestination: Hashable, Sendable {\n"
            "    case subject(id: Int)\n"
            "    case mono(type: MonoType, id: Int)\n"
            "}\n"
        )
        self.assertEqual(check_source_file(APP_ROUTER_REL, clean_route_enum), [])

        # 2. Bare circular avatar or <= 48pt inline thumbnail zoom sources must be rejected.
        bad_bare_circle = (
            "Circle()\n"
            "    .frame(width: 64, height: 64)\n"
            "    .chogumiCardZoomSource(\n"
            "        target: .monoSeed(id: 1),\n"
            "        surface: \"cast\",\n"
            "        cornerRadius: 12\n"
            "    )\n"
        )
        hits_circle = check_source_file("Chogumi/Features/Mono/Cast.swift", bad_bare_circle)
        self.assertEqual(len(hits_circle), 1, hits_circle)
        self.assertIn("[T8]", hits_circle[0])
        self.assertIn("Circle", hits_circle[0])

        bad_avatar_half_radius = (
            "VStack { Text(\"A\") }\n"
            "    .chogumiCardZoomSource(\n"
            "        target: .monoSeed(id: 1),\n"
            "        surface: \"personGrid\",\n"
            "        cornerRadius: avatarSize / 2\n"
            "    )\n"
        )
        hits_half = check_source_file("Packages/ChogumiKit/Sources/ChogumiUI/PersonGridItem.swift", bad_avatar_half_radius)
        self.assertEqual(len(hits_half), 1, hits_half)
        self.assertIn("[T8]", hits_half[0])

        bad_tiny_28pt = (
            "SubjectPoster(rawURL: url)\n"
            "    .frame(width: 28, height: 28)\n"
            "    .chogumiCardZoomSource(\n"
            "        target: .subject(id: 42),\n"
            "        surface: \"inlineRow\",\n"
            "        cornerRadius: ChogumiRadius.sm\n"
            "    )\n"
        )
        hits_tiny = check_source_file("Chogumi/Features/Today/Row.swift", bad_tiny_28pt)
        self.assertEqual(len(hits_tiny), 1, hits_tiny)
        self.assertIn("[T8]", hits_tiny[0])
        self.assertIn("28", hits_tiny[0])

        bad_circle_clip = (
            "Image(systemName: \"person\")\n"
            "    .clipShape(Circle())\n"
            "    .chogumiCardZoomSource(\n"
            "        target: .monoSeed(id: 9),\n"
            "        surface: \"cast\",\n"
            "        cornerRadius: ChogumiRadius.md\n"
            "    )\n"
        )
        hits_clip = check_source_file("Chogumi/Features/Mono/Cast.swift", bad_circle_clip)
        self.assertEqual(len(hits_clip), 1, hits_clip)
        self.assertIn("[T8]", hits_clip[0])

        # Valid: outer vertical card VStack wrapping an inner circular avatar with continuous md radius.
        valid_person_card = (
            "VStack(alignment: .center, spacing: ChogumiSpacing.xs) {\n"
            "    ChogumiAvatarImage(rawURL: avatarURL, size: 72, resolver: resolver)\n"
            "        .clipShape(Circle())\n"
            "    Text(name)\n"
            "}\n"
            ".frame(width: width, alignment: .top)\n"
            ".contentShape(Rectangle())\n"
            ".chogumiCardZoomSource(\n"
            "    target: .monoSeed(id: 12),\n"
            "    surface: \"personGrid\",\n"
            "    cornerRadius: ChogumiRadius.md,\n"
            "    background: ChogumiColors.canvas\n"
            ")\n"
        )
        self.assertEqual(
            check_source_file("Packages/ChogumiKit/Sources/ChogumiUI/PersonGridItem.swift", valid_person_card),
            [],
        )

        # 3. TouchDownRecognizer zero-interference invariants & TransitionPolicy contract.
        bad_touch_recognizer = (
            "final class TouchDownRecognizer: UIGestureRecognizer {\n"
            "    override init(target: Any?, action: Selector?) {\n"
            "        super.init(target: target, action: action)\n"
            "        cancelsTouchesInView = true\n"
            "        delaysTouchesBegan = false\n"
            "        delaysTouchesEnded = false\n"
            "    }\n"
            "    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {\n"
            "        state = .failed\n"
            "    }\n"
            "}\n"
        )
        hits_td = check_source_file(TRANSITION_POLICY_REL, bad_touch_recognizer)
        self.assertEqual(len(hits_td), 1, hits_td)
        self.assertIn("[T8]", hits_td[0])
        self.assertIn("cancelsTouchesInView = false", hits_td[0])

        missing_policy_contract = "public enum ChogumiPageTransitionKind { case push }\n"
        hits_contract = check_t8_transition_policy_contract(TRANSITION_POLICY_REL, missing_policy_contract)
        self.assertEqual(len(hits_contract), 12, hits_contract)
        self.assertTrue(all("[T8]" in h for h in hits_contract), hits_contract)

        # 4. chogumiCardZoomSource default background must stay nil (forbid silent elevated white box).
        bad_default_bg = (
            "public enum ChogumiPageTransitionKind { case push; public static let cardExpand: Self = .push }\n"
            "public final class ChogumiPushZoomRegistry {}\n"
            "final class TouchDownRecognizer {}\n"
            "public enum ChogumiDismissingTransitionTarget { case fromViewController(targetStackIndex: Int) }\n"
            "public enum ChogumiPushZoomPopPolicy {\n"
            "    public static func resolvedDetailNavigationBarColorScheme() {}\n"
            "}\n"
            "public enum ChogumiNavigationTransitionInspector {\n"
            "    public static func activeTransitionCoordinator() {}\n"
            "}\n"
            "public extension View {\n"
            "    func chogumiCardZoomSource(target: Int?, surface: String, cornerRadius: CGFloat, background: Color? = ChogumiColors.elevated) -> some View { self }\n"
            "    func chogumiCardZoomTouchScope(target: Int?, surface: String) -> some View { self }\n"
            "    func chogumiCardZoomPosterAnchor(cornerRadius: CGFloat) -> some View { self }\n"
            "    func chogumiPushZoomDestination(sourceID: Int?, in ns: Int?) -> some View { self }\n"
            "}\n"
        )
        hits_bg = check_t8_transition_policy_contract(TRANSITION_POLICY_REL, bad_default_bg)
        self.assertEqual(len(hits_bg), 1, hits_bg)
        self.assertIn("[T8]", hits_bg[0])
        self.assertIn("background", hits_bg[0])

        # 5. chogumiCardZoomPosterAnchor enforces discrete rectangular geometry, and pushed zoom
        #    destinations must declare `.containerBackground(..., for: .navigation)`.
        bad_poster_anchor_circle = (
            "Circle()\n"
            "    .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)\n"
        )
        hits_pa_circle = check_source_file("Chogumi/Features/Today/Card.swift", bad_poster_anchor_circle)
        self.assertEqual(len(hits_pa_circle), 1, hits_pa_circle)
        self.assertIn("[T8]", hits_pa_circle[0])

        # 6. Touch-probe zoom source inside Button label must be rejected (GestureMask.gesture bug).
        bad_in_button_label = (
            "Button(action: open) {\n"
            "    SubjectPoster(rawURL: url)\n"
            "        .chogumiCardZoomSource(target: .subject(id: 1), surface: \"today\", cornerRadius: ChogumiRadius.md)\n"
            "}\n"
        )
        hits_btn_label = check_source_file("Chogumi/Features/Today/Card.swift", bad_in_button_label)
        self.assertEqual(len(hits_btn_label), 1, hits_btn_label)
        self.assertIn("[T8]", hits_btn_label[0])
        self.assertIn("Button", hits_btn_label[0])

        # Valid: chogumiCardZoomPosterAnchor inside Button label paired with outer chogumiCardZoomTouchScope.
        valid_split_anchor = (
            "Button(action: open) {\n"
            "    SubjectPoster(rawURL: url)\n"
            "        .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)\n"
            "}\n"
            ".chogumiCardZoomTouchScope(target: .subject(id: 1), surface: \"today\")\n"
        )
        self.assertEqual(check_source_file("Chogumi/Features/Today/Card.swift", valid_split_anchor), [])

        missing_nav_bg = (
            "struct SubjectDetailScreen: View {\n"
            "    var body: some View { Color.black }\n"
            "}\n"
        )
        hits_nav_bg = check_t8_zoom_destination_container_background(
            "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift",
            missing_nav_bg,
        )
        self.assertEqual(len(hits_nav_bg), 1, hits_nav_bg)
        self.assertIn("containerBackground", hits_nav_bg[0])

        valid_nav_bg = (
            "struct SubjectDetailScreen: View {\n"
            "    var body: some View {\n"
            "        Color.black.containerBackground(resolvedPageBackground, for: .navigation)\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(
            check_t8_zoom_destination_container_background(
                "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift",
                valid_nav_bg,
            ),
            [],
        )

    def test_t8_enforces_passive_dismissing_hit_shield_and_stale_slot_contract(self) -> None:
        empty_sidebar = "final class SidebarContainerViewController: UIViewController {}\n"
        hits_sidebar = check_t8_dismissing_hit_shield_contract(SIDEBAR_CONTAINER_REL, empty_sidebar)
        self.assertEqual(len(hits_sidebar), 4, hits_sidebar)
        self.assertTrue(all("[T8]" in h for h in hits_sidebar), hits_sidebar)

        valid_sidebar = (
            "private final class NavigationDismissHitShieldView: UIView, UIGestureRecognizerDelegate {\n"
            "    func check(_ vc: UIViewController) {\n"
            "        if let match = ChogumiNavigationTransitionInspector.activeDismissingTransition(in: vc),\n"
            "           match.isCancelledPush {}\n"
            "    }\n"
            "}\n"
            "private final class CancelledPushDragSettleRecognizer: UIGestureRecognizer {}\n"
        )
        self.assertEqual(check_t8_dismissing_hit_shield_contract(SIDEBAR_CONTAINER_REL, valid_sidebar), [])

        empty_shell = "struct MainShellView: View { var body: some View { Color.clear } }\n"
        self.assertEqual(len(check_t8_dismissing_hit_shield_contract(MAIN_SHELL_REL, empty_shell)), 1)

        valid_shell = "NativeSidebarContainer(onSettleCancelledPushDrag: {}) { Color.clear } main: { Color.clear }\n"
        self.assertEqual(check_t8_dismissing_hit_shield_contract(MAIN_SHELL_REL, valid_shell), [])

        empty_tabbar = "final class Coordinator {}\n"
        hits_tabbar = check_t8_dismissing_hit_shield_contract(NATIVE_TAB_BAR_REL, empty_tabbar)
        self.assertEqual(len(hits_tabbar), 4, hits_tabbar)

        valid_tabbar = (
            "func bind(_ router: AppRouter, _ host: UIViewController) {\n"
            "    router.activeDismissingTargetDepthProvider = { _ in\n"
            "        ChogumiNavigationTransitionInspector.activeDismissingTransition(in: host)?.targetStackIndex\n"
            "    }\n"
            "    _ = ChogumiNavigationTransitionInspector.activeTransitionCoordinator(in: host)\n"
            "}\n"
            "func applyTabBarRevealAfterNavigationTransitionIfNeeded() {}\n"
        )
        self.assertEqual(check_t8_dismissing_hit_shield_contract(NATIVE_TAB_BAR_REL, valid_tabbar), [])

        empty_router = "final class AppRouter {}\n"
        hits_router = check_t8_dismissing_hit_shield_contract(APP_ROUTER_REL, empty_router)
        self.assertEqual(len(hits_router), 3, hits_router)

        valid_router = (
            "final class AppRouter {\n"
            "    var activeDismissingTargetDepthProvider: ((AppTab) -> Int?)?\n"
            "    func settleActiveDismissingPathIfNeeded(on tab: AppTab? = nil) {}\n"
            "    func trim(_ count: Int, _ idx: Int) -> Int? {\n"
            "        ChogumiPushZoomPopPolicy.stalePathTrimCount(currentPathCount: count, dismissingTargetStackIndex: idx)\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(check_t8_dismissing_hit_shield_contract(APP_ROUTER_REL, valid_router), [])

        empty_detail = "struct SubjectDetailScreen: View { var body: some View { Color.clear } }\n"
        self.assertEqual(
            len(
                check_t8_dismissing_hit_shield_contract(
                    "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift",
                    empty_detail,
                )
            ),
            1,
        )
        valid_detail = (
            "struct SubjectDetailScreen: View {\n"
            "    var body: some View {\n"
            "        Color.clear.toolbarColorScheme(\n"
            "            ChogumiPushZoomPopPolicy.resolvedDetailNavigationBarColorScheme(\n"
            "                hasResolvedPalette: true,\n"
            "                titleTuckProgress: 0,\n"
            "                isDisappearing: false,\n"
            "                effectiveColorScheme: .dark\n"
            "            ),\n"
            "            for: .navigationBar\n"
            "        )\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(
            check_t8_dismissing_hit_shield_contract(
                "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift",
                valid_detail,
            ),
            [],
        )

    def test_t8_enforces_expected_card_zoom_files_including_all_five_today_sections(self) -> None:
        for today_rel in (
            "Chogumi/Features/Today/TodayToWatchSectionView.swift",
            "Chogumi/Features/Today/TodayScheduleTimelineView.swift",
            "Chogumi/Features/Today/TodayContinueSectionView.swift",
            "Chogumi/Features/Today/TodayShelvesView.swift",
        ):
            self.assertIn(today_rel, EXPECTED_CARD_ZOOM_FILES)

        unwired_continue = "struct TodayContinueRowView: View { var body: some View { EmptyView() } }\n"
        hits_continue = check_t8_expected_card_zoom_files(
            "Chogumi/Features/Today/TodayContinueSectionView.swift",
            unwired_continue,
        )
        self.assertTrue(any("today.continue" in h for h in hits_continue), hits_continue)
        self.assertTrue(any("ChogumiColors.elevated" in h for h in hits_continue), hits_continue)
        self.assertTrue(any("clearTouchDown" in h for h in hits_continue), hits_continue)

        single_clear_continue = (
            "struct TodayContinueRowView: View {\n"
            "    var body: some View {\n"
            "        HStack {}\n"
            "            .chogumiCardZoomSource(target: .subject(id: 1), surface: \"today.continue\", cornerRadius: ChogumiRadius.lg, background: ChogumiColors.elevated)\n"
            "    }\n"
            "    func advanceEpisode() { ChogumiPushZoomRegistry.shared.clearTouchDown() }\n"
            "    func markFinished() {}\n"
            "}\n"
        )
        hits_single_clear = check_t8_expected_card_zoom_files(
            "Chogumi/Features/Today/TodayContinueSectionView.swift",
            single_clear_continue,
        )
        self.assertEqual(len(hits_single_clear), 1, hits_single_clear)
        self.assertIn("markFinished", hits_single_clear[0])

        valid_continue = (
            "struct TodayContinueRowView: View {\n"
            "    var body: some View {\n"
            "        HStack {}\n"
            "            .chogumiCardZoomSource(target: .subject(id: 1), surface: \"today.continue\", cornerRadius: ChogumiRadius.lg, background: ChogumiColors.elevated)\n"
            "    }\n"
            "    func advanceEpisode() { ChogumiPushZoomRegistry.shared.clearTouchDown() }\n"
            "    func markFinished() { ChogumiPushZoomRegistry.shared.clearTouchDown() }\n"
            "}\n"
        )
        self.assertEqual(
            check_t8_expected_card_zoom_files(
                "Chogumi/Features/Today/TodayContinueSectionView.swift",
                valid_continue,
            ),
            [],
        )

        partial_shelves = (
            "struct TodayDoingMiniCardView: View {\n"
            "    var body: some View {\n"
            "        Button(action: {}) {\n"
            "            SubjectPoster(rawURL: nil).chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.sm)\n"
            "        }\n"
            "        .chogumiCardZoomTouchScope(target: .subject(id: 1), surface: \"today.alsoDoing\")\n"
            "    }\n"
            "}\n"
        )
        hits_partial_shelves = check_t8_expected_card_zoom_files(
            "Chogumi/Features/Today/TodayShelvesView.swift",
            partial_shelves,
        )
        self.assertTrue(any("today.friends" in h for h in hits_partial_shelves), hits_partial_shelves)

        valid_shelves = (
            partial_shelves
            + "struct TodayFriendSubjectCardView: View {\n"
            "    var body: some View {\n"
            "        Button(action: {}) {\n"
            "            SubjectPoster(rawURL: nil).chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)\n"
            "        }\n"
            "        .chogumiCardZoomTouchScope(target: .subject(id: 2), surface: \"today.friends\")\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(
            check_t8_expected_card_zoom_files(
                "Chogumi/Features/Today/TodayShelvesView.swift",
                valid_shelves,
            ),
            [],
        )

        # UserCollectionsScreen and all transparent-title poster files forbid .chogumiCardZoomSource and ChogumiTactileKeyButtonStyle.
        bad_collections = (
            "Button(action: open) {\n"
            "    VStack {\n"
            "        SubjectPoster(rawURL: nil)\n"
            "        Text(verbatim: \"日常\")\n"
            "    }\n"
            "}\n"
            ".buttonStyle(ChogumiTactileKeyButtonStyle())\n"
            ".chogumiCardZoomSource(target: .subject(id: 1), surface: \"userCollections.own.anime\", cornerRadius: ChogumiRadius.md)\n"
        )
        hits_collections_src = check_source_file(
            "Chogumi/Features/Profile/UserCollectionsScreen.swift",
            bad_collections,
        )
        self.assertEqual(len(hits_collections_src), 2, hits_collections_src)
        self.assertTrue(any("chogumiCardZoomSource" in h for h in hits_collections_src), hits_collections_src)
        self.assertTrue(any("ChogumiTactileKeyButtonStyle" in h for h in hits_collections_src), hits_collections_src)

        hits_collections_expected = check_t8_expected_card_zoom_files(
            "Chogumi/Features/Profile/UserCollectionsScreen.swift",
            bad_collections,
        )
        self.assertEqual(len(hits_collections_expected), 2, hits_collections_expected)
        self.assertTrue(any("chogumiCardZoomPosterAnchor" in h for h in hits_collections_expected), hits_collections_expected)
        self.assertTrue(any("chogumiCardZoomTouchScope" in h for h in hits_collections_expected), hits_collections_expected)

    # MARK: - T9

    def test_t9_forbids_mode_switch_scale_transition_repo_wide(self) -> None:
        sample_rels = (
            "Chogumi/Features/Calendar/CalendarScreen.swift",
            "Chogumi/Features/Explore/ExploreScreen.swift",
            "Chogumi/Features/Progress/ProgressScreen.swift",
            "Chogumi/Features/SubjectDetail/SubjectStatsScreen.swift",
            "Chogumi/Features/Community/IndexScreen.swift",
            MAIN_SHELL_REL,
            TRANSITION_POLICY_REL,
        )
        bad_overlay = (
            "var body: some View {\n"
            "    OverlayView().transition(ChogumiTransitionPolicy.modeSwitchTransition)\n"
            "}\n"
        )
        for rel in sample_rels:
            hits = check_source_file(rel, bad_overlay)
            self.assertEqual(len(hits), 1, f"expected [T9] for {rel}, got {hits}")
            self.assertIn("[T9]", hits[0])
            self.assertIn("modeSwitchTransition", hits[0])

        bad_scale_helpers = (
            "let a = ChogumiTransitionPolicy.modeSwitchScale\n"
            "let b = ChogumiTransitionPolicy.resolvedModeSwitchScale(reducedMotion: false)\n"
        )
        hits_helpers = check_source_file(TRANSITION_POLICY_REL, bad_scale_helpers)
        self.assertEqual(len(hits_helpers), 2, hits_helpers)
        self.assertTrue(all("[T9]" in h for h in hits_helpers), hits_helpers)

        valid_fade = (
            "var body: some View {\n"
            "    OverlayView().transition(ChogumiTransitionPolicy.inPlaceFadeTransition)\n"
            "}\n"
        )
        for rel in sample_rels:
            self.assertEqual(check_source_file(rel, valid_fade), [])

    # MARK: - T10

    def test_t10_forbids_shrinking_defocus_scale_and_requires_post_defocus_ignores_safe_area(self) -> None:
        bad_metric = (
            "private enum ShellOverlayMetrics {\n"
            "    static let defocusTargetScale: CGFloat = 0.96\n"
            "}\n"
            "struct MainShellView: View {\n"
            "    var body: some View {\n"
            "        Color.clear\n"
            "            .progressiveDefocus(progress: p, targetScale: ShellOverlayMetrics.defocusTargetScale)\n"
            "            .ignoresSafeArea()\n"
            "    }\n"
            "}\n"
        )
        hits_metric = check_source_file(MAIN_SHELL_REL, bad_metric)
        self.assertEqual(len(hits_metric), 1, hits_metric)
        self.assertIn("[T10]", hits_metric[0])
        self.assertIn("0.96", hits_metric[0])

        bad_inline_literal = (
            "struct MainShellView: View {\n"
            "    var body: some View {\n"
            "        Color.clear\n"
            "            .progressiveDefocus(progress: p, targetScale: 0.985)\n"
            "            .ignoresSafeArea()\n"
            "    }\n"
            "}\n"
        )
        hits_inline = check_source_file(MAIN_SHELL_REL, bad_inline_literal)
        self.assertEqual(len(hits_inline), 1, hits_inline)
        self.assertIn("[T10]", hits_inline[0])

        bad_omitted_arg = (
            "struct MainShellView: View {\n"
            "    var body: some View {\n"
            "        Color.clear\n"
            "            .progressiveDefocus(progress: p, maxBlurRadius: 14)\n"
            "            .ignoresSafeArea()\n"
            "    }\n"
            "}\n"
        )
        hits_omitted = check_source_file(MAIN_SHELL_REL, bad_omitted_arg)
        self.assertEqual(len(hits_omitted), 1, hits_omitted)
        self.assertIn("[T10]", hits_omitted[0])

        # Inner .ignoresSafeArea() BEFORE .progressiveDefocus(...) without outer .ignoresSafeArea()
        # AFTER .progressiveDefocus(...) must be rejected (causes top #F7F6F3 status-bar blank band).
        bad_missing_outer_ignores = (
            "private enum ShellOverlayMetrics {\n"
            "    static let defocusTargetScale: CGFloat = 1.0\n"
            "}\n"
            "struct MainShellView: View {\n"
            "    var body: some View {\n"
            "        Color.clear\n"
            "            .ignoresSafeArea()\n"
            "            .progressiveDefocus(\n"
            "                progress: p,\n"
            "                maxBlurRadius: 14,\n"
            "                targetScale: ShellOverlayMetrics.defocusTargetScale\n"
            "            )\n"
            "            .allowsHitTesting(false)\n"
            "    }\n"
            "}\n"
        )
        hits_missing_ignores = check_source_file(MAIN_SHELL_REL, bad_missing_outer_ignores)
        self.assertEqual(len(hits_missing_ignores), 1, hits_missing_ignores)
        self.assertIn("[T10]", hits_missing_ignores[0])
        self.assertIn("ignoresSafeArea", hits_missing_ignores[0])

        bad_keyboard_only = (
            "struct MainShellView: View {\n"
            "    var body: some View {\n"
            "        Color.clear\n"
            "            .progressiveDefocus(progress: p, targetScale: 1.0)\n"
            "            .ignoresSafeArea(.keyboard)\n"
            "    }\n"
            "}\n"
        )
        hits_kb = check_source_file(MAIN_SHELL_REL, bad_keyboard_only)
        self.assertEqual(len(hits_kb), 1, hits_kb)
        self.assertIn("[T10]", hits_kb[0])

        bad_keyboard_top = (
            "struct MainShellView: View {\n"
            "    var body: some View {\n"
            "        Color.clear\n"
            "            .progressiveDefocus(progress: p, targetScale: 1.0)\n"
            "            .ignoresSafeArea(.keyboard, edges: .top)\n"
            "    }\n"
            "}\n"
        )
        hits_kb_top = check_source_file(MAIN_SHELL_REL, bad_keyboard_top)
        self.assertEqual(len(hits_kb_top), 1, hits_kb_top)
        self.assertIn("[T10]", hits_kb_top[0])

        bad_scale_over_one = (
            "private enum ShellOverlayMetrics {\n"
            "    static let defocusTargetScale: CGFloat = 1.05\n"
            "}\n"
            "struct MainShellView: View {\n"
            "    var body: some View {\n"
            "        Color.clear\n"
            "            .progressiveDefocus(progress: p, targetScale: 1.05)\n"
            "            .ignoresSafeArea()\n"
            "    }\n"
            "}\n"
        )
        hits_over = check_source_file(MAIN_SHELL_REL, bad_scale_over_one)
        self.assertEqual(len(hits_over), 2, hits_over)
        self.assertTrue(all("[T10]" in h for h in hits_over), hits_over)

        valid_shell = (
            "private enum ShellOverlayMetrics {\n"
            "    static let defocusTargetScale: CGFloat = 1.0\n"
            "}\n"
            "struct MainShellView: View {\n"
            "    var body: some View {\n"
            "        Color.clear\n"
            "            .ignoresSafeArea()\n"
            "            .progressiveDefocus(\n"
            "                progress: p,\n"
            "                maxBlurRadius: 14,\n"
            "                targetScale: ShellOverlayMetrics.defocusTargetScale\n"
            "            )\n"
            "            .ignoresSafeArea()\n"
            "            .allowsHitTesting(true)\n"
            "    }\n"
            "}\n"
        )
        self.assertEqual(check_source_file(MAIN_SHELL_REL, valid_shell), [])


if __name__ == "__main__":
    unittest.main()
