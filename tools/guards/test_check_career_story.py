"""Unit tests for tools/guards/check_career_story.py."""

from __future__ import annotations

import unittest

from tools.guards.check_career_story import check_required_tokens, check_story_file


class CheckCareerStoryTests(unittest.TestCase):
    def test_chapter_forbids_raw_colors_fonts_and_rounded(self) -> None:
        rel = "Chogumi/Features/Career/Story/Chapters/SampleChapter.swift"
        bad = (
            "let c = Color(red: 1, green: 0, blue: 0)\n"
            "let c2 = Color.black.opacity(0.5)\n"
            "let f = Font.system(size: 20, weight: .bold)\n"
            "let r = Font.system(.headline, design: .rounded)\n"
        )
        violations = check_story_file(rel, bad)
        self.assertEqual(len(violations), 4)

    def test_story_forbids_repeat_forever_and_ta_pronoun(self) -> None:
        rel = "Chogumi/Features/Career/Story/Chapters/OpeningChapter.swift"
        bad = (
            "withAnimation(.linear.repeatForever()) {}\n"
            'let copy = "TA 的番组生涯"\n'
        )
        violations = check_story_file(rel, bad)
        self.assertEqual(len(violations), 2)

        good = 'let copy = "椎名 的番组生涯"\nlet tag = "DATA"\n'
        self.assertEqual(check_story_file(rel, good), [])

    def test_story_forbids_cube_projection_brightness_and_timeline_date_onchange(self) -> None:
        rel = "Chogumi/Features/Career/Story/CareerStoryScreen.swift"
        bad = (
            "EmptyView().rotation3DEffect(.degrees(45), axis: (0, 1, 0))\n"
            "EmptyView().brightness(-0.65)\n"
            "EmptyView().onChange(of: timeline.date) { _, _ in }\n"
        )
        violations = check_story_file(rel, bad)
        self.assertEqual(len(violations), 3)
        joined = "\n".join(violations)
        self.assertIn("forbid 3D cube projection in Career Story", joined)
        self.assertIn("forbid offscreen Metal brightness filter on story chapters", joined)
        self.assertIn("forbid mutating state inside TimelineView date onChange", joined)

        allowed = (
            "EmptyView().onChange(of: container.sessionState) { _, _ in }\n"
            "EmptyView().onChange(of: reduceMotion) { _, _ in }\n"
        )
        self.assertEqual(check_story_file(rel, allowed), [])

    def test_shell_and_registry_forbid_parallel_career_mounts(self) -> None:
        for rel in ("Chogumi/Navigation/AppDestinationRegistry.swift", "Chogumi/Shell/MainShellView.swift"):
            with self.subTest(rel=rel):
                self.assertEqual(len(check_required_tokens(rel, "CareerStoryScreen()")), 1)
                self.assertEqual(check_required_tokens(rel, "UserProfileScreen()"), [])

    def test_profile_screen_requires_career_monolith_zoom_tokens(self) -> None:
        rel = "Chogumi/Features/Profile/UserProfileScreen.swift"
        bad = "struct UserProfileScreen: View { var body: some View { EmptyView() } }\n"
        violations = check_required_tokens(rel, bad)
        self.assertEqual(len(violations), 8)
        joined = "\n".join(violations)
        for token in (
            ".chogumiZoomSource(",
            ".careerMonolith(",
            ".chogumiAnchoredSheetTransition(",
            "kind: .fullScreenCard",
            ".fullScreenCover(item: presentedCareerStory)",
        ):
            self.assertIn(token, joined)

        good = """
        struct UserProfileScreen: View {
            var presentedCareerStory: Context? { router.activeCareerStoryContext }
            func openStory() { router.presentCareerStory(hostID: hostID) }
            private var careerMonolithSourceID: ChogumiTransitionSourceID { .careerMonolith(userKey: "u") }
            var body: some View {
                EmptyView()
                    .chogumiZoomSource(id: careerMonolithSourceID, in: ns, cornerRadius: 28)
                    .fullScreenCover(item: presentedCareerStory) { ctx in
                        CareerStoryScreen(userKey: ctx.userKey, displayName: ctx.displayName, container: c, usesSystemZoomDismiss: true, onClose: {})
                            .chogumiAnchoredSheetTransition(sourceID: careerMonolithSourceID, in: ns, kind: .fullScreenCard)
                    }
            }
        }
        """
        self.assertEqual(check_required_tokens(rel, good), [])

    def test_career_story_screen_requires_uses_system_zoom_dismiss(self) -> None:
        rel = "Chogumi/Features/Career/Story/CareerStoryScreen.swift"
        base = """
        private struct ParallaxTransition {}
        TimelineView(.animation) { _ in EmptyView() }
        GlassEffectContainer(spacing: 6) { EmptyView().glassEffect(.regular.interactive(), in: .circle) }
        EmptyView().sensoryFeedback(.selection, trigger: 0)
        EmptyView().accessibilityAdjustableAction { _ in }
        model.cancelActiveTasks()
        """
        violations = check_required_tokens(rel, base)
        self.assertEqual(len(violations), 1)
        self.assertIn("usesSystemZoomDismiss", violations[0])

        missing_parallax = base.replace("private struct ParallaxTransition {}\n", "") + "\nlet usesSystemZoomDismiss: Bool\n"
        parallax_violations = check_required_tokens(rel, missing_parallax)
        self.assertEqual(len(parallax_violations), 1)
        self.assertIn("ParallaxTransition", parallax_violations[0])

        good = base + "\nlet usesSystemZoomDismiss: Bool\n"
        self.assertEqual(check_required_tokens(rel, good), [])

    def test_app_router_requires_one_career_presentation_state(self) -> None:
        rel = "Chogumi/Navigation/AppRouter.swift"
        bad = """
        struct CareerStoryLaunchContext: Identifiable {}
        func presentCareerStory(userKey: String, displayName: String) {}
        """
        violations = check_required_tokens(rel, bad)
        self.assertEqual(len(violations), 2)
        joined = "\n".join(violations)
        self.assertIn("activeCareerStoryContext", joined)
        self.assertIn("func dismissCareerStory(matching", joined)

        good = (
            bad
            + "\nprivate(set) var activeCareerStoryContext: CareerStoryLaunchContext?\n"
            + "func dismissCareerStory(matching id: UUID? = nil) {}\n"
        )
        self.assertEqual(check_required_tokens(rel, good), [])


if __name__ == "__main__":
    unittest.main()
