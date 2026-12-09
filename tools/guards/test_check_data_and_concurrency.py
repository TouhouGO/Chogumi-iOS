"""Unit tests for tools/guards/check_data_and_concurrency.py."""

from __future__ import annotations

import unittest

from tools.guards.check_data_and_concurrency import (
    check_preview_in_debug,
    check_source_file,
    check_test_file,
)


class CheckDataAndConcurrencyTests(unittest.TestCase):
    def test_app_shell_cannot_resubscribe_to_tokens_or_reset_every_generation(self) -> None:
        rel = "Chogumi/App/AppContainer.swift"
        current = "let stream = await authRepository.sessionSnapshots()"
        self.assertEqual(check_source_file(rel, current), [])
        self.assertTrue(check_source_file(rel, current + "\nlet obsolete = await tokenStore.sessionsWhenAvailable()"))
        widget = "Chogumi/App/WidgetSnapshotCoordinator.swift"
        self.assertEqual(check_source_file(widget, current), [])
        self.assertTrue(check_source_file(widget, current.replace("sessionSnapshots", "sessionStates")))
        rel = "Chogumi/RootView.swift"
        shell = "MainShellView(container: container, router: router).id(container.accountSession?.userId)"
        root = (
            "if container.sessionState == .initializing { ChogumiCanvasBackdrop() } else {"
            f" LaunchFlowCoordinatorView(container: container) {{ {shell} }} }}"
        )
        self.assertEqual(check_source_file(rel, root), [])
        self.assertTrue(check_source_file(rel, root.replace("userId", "generation")))
        self.assertTrue(check_source_file(rel, shell))

    def test_social_write_must_use_initiating_session_at_call_site(self) -> None:
        rel = "Chogumi/Features/Profile/UserProfileViewModel.swift"
        stale = "let outcome = try await repo.addFriend(username: display(user))"
        self.assertTrue(check_source_file(rel, stale + "\n// expectedSession: actionSession"))
        self.assertTrue(check_source_file(rel, stale[:-1] + ", expectedSession: nil)"))
        self.assertEqual(check_source_file(rel, stale[:-1] + ", expectedSession: actionSession)"), [])

    def test_session_recovery_distinguishes_unresolved_and_guest(self) -> None:
        rel = "Chogumi/Features/Community/CircleScreen.swift"
        hook = ".onChange(of: container.accountSession) { previous, current in "
        stale = hook + "if previous?.viewerId == current?.viewerId { model.renewSession() } }"
        good = hook + "if let current, previous?.userId == current.userId { model.renewSession() } }"
        self.assertTrue(check_source_file(rel, stale))
        self.assertEqual(check_source_file(rel, good), [])

    def test_catches_urlsession_shared_and_allows_comments(self) -> None:
        bad = "let (data, _) = try await URLSession.shared.data(from: url)\n"
        self.assertEqual(len(check_source_file("Chogumi/App/Foo.swift", bad)), 1)

        comment = "// Do not use URLSession.shared\n"
        self.assertEqual(check_source_file("Chogumi/App/Foo.swift", comment), [])

    def test_requires_watch_state_local_changes_with_observe_active(self) -> None:
        bad = "let s = container.epTapCoordinator.observeActive()\n"
        hits = check_source_file("Chogumi/Features/Foo/FooViewModel.swift", bad)
        self.assertEqual(len(hits), 1)
        self.assertIn("observeLocalChanges", hits[0])

        good = (
            "let a = container.epTapCoordinator.observeActive()\n"
            "let b = container.watchStateStore.observeLocalChanges()\n"
        )
        self.assertEqual(check_source_file("Chogumi/Features/Foo/FooViewModel.swift", good), [])

    def test_requires_preview_inside_debug_block(self) -> None:
        bad = '#Preview("Test") { Text("Hi") }\n'
        self.assertEqual(len(check_preview_in_debug("Chogumi/Foo.swift", bad)), 1)

        good = '#if DEBUG\n#Preview("Test") { Text("Hi") }\n#endif\n'
        self.assertEqual(check_preview_in_debug("Chogumi/Foo.swift", good), [])

        # `#else` of an unrelated `#if os(iOS)` is NOT a DEBUG branch and must fail
        platform_else_preview = (
            "#if os(iOS)\n"
            "let a = 1\n"
            "#else\n"
            '#Preview("Mac") { Text("Hi") }\n'
            "#endif\n"
        )
        self.assertEqual(len(check_preview_in_debug("Chogumi/Foo.swift", platform_else_preview)), 1)

        # `#if !DEBUG` is release-only; its `#else` is DEBUG-only
        not_debug_preview = (
            "#if !DEBUG\n"
            '#Preview("Bad") { Text("Hi") }\n'
            "#else\n"
            '#Preview("Good") { Text("Hi") }\n'
            "#endif\n"
        )
        hits = check_preview_in_debug("Chogumi/Foo.swift", not_debug_preview)
        self.assertEqual(len(hits), 1)
        self.assertIn(":2:", hits[0])

    def test_catches_task_sleep_in_tests(self) -> None:
        bad = "try await Task.sleep(for: .milliseconds(50))\n"
        self.assertEqual(len(check_test_file("Packages/ChogumiKit/Tests/ChogumiUITests/NewTests.swift", bad)), 1)

    def test_requires_draft_persistence_contracts(self) -> None:
        app_hits = check_source_file("Chogumi/ChogumiApp.swift", "struct ChogumiApp {}")
        self.assertEqual(len(app_hits), 1, app_hits)
        self.assertIn("draftRepository.flushPending()", app_hits[0])

        repo_hits = check_source_file(
            "Packages/ChogumiKit/Sources/ChogumiData/DraftRepository.swift",
            "public final class DraftRepository {}",
        )
        self.assertEqual(len(repo_hits), 2, repo_hits)
        self.assertTrue(any("stageTopicReplyDraft(" in h for h in repo_hits), repo_hits)
        self.assertTrue(any("timelineReplyDraftKey(" in h for h in repo_hits), repo_hits)

        helper_hits = check_source_file(
            "Chogumi/Features/Shared/SSOTFeatureHelpers.swift",
            "final class CommentReplyDraftHelper {}",
        )
        self.assertEqual(len(helper_hits), 4, helper_hits)
        self.assertTrue(any("unboundPendingDrafts" in h for h in helper_hits), helper_hits)
        self.assertTrue(any("ownerGeneration" in h for h in helper_hits), helper_hits)
        self.assertTrue(any("recordEdit(" in h for h in helper_hits), helper_hits)
        self.assertTrue(any("flushPending(" in h for h in helper_hits), helper_hits)

        mono_hits = check_source_file(
            "Chogumi/Features/Mono/MonoSecondaryViewsAndSheets.swift",
            "struct MonoReplyComposerSheet {}",
        )
        self.assertEqual(len(mono_hits), 2, mono_hits)
        self.assertTrue(any("draftHelper.recordEdit(" in h for h in mono_hits), mono_hits)
        self.assertTrue(any("owner.session.sessionState == container.sessionState" in h for h in mono_hits), mono_hits)

    def test_forbids_crlf_double_character_step(self) -> None:
        bad_suffix = 'if text.hasSuffix("\\r\\n") {\n    text.removeLast(2)\n}\n'
        hits_suffix = check_source_file("Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift", bad_suffix)
        self.assertEqual(len(hits_suffix), 1, hits_suffix)
        self.assertIn("1 Character", hits_suffix[0])

        bad_prefix = 'if spaces.hasPrefix("\\r\\n") { return String(spaces.dropFirst(2)) }\n'
        hits_prefix = check_source_file("Packages/ChogumiKit/Sources/ChogumiNetwork/PmPageParsers.swift", bad_prefix)
        self.assertEqual(len(hits_prefix), 1, hits_prefix)

        good = 'if let last = text.last, last == "\\r\\n" || last == "\\n" { text.removeLast() }\n'
        self.assertEqual(check_source_file("Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift", good), [])


if __name__ == "__main__":
    unittest.main()
