"""Guards for networking boundaries, reactive watch-state sync, `#Preview` gating, and test determinism."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from tools.guards.sources import (
    REPO_ROOT,
    format_violations,
    iter_code_lines,
    iter_lines_with_debug_state,
    mask_swift,
    rel_path,
    strip_debug_blocks,
    swift_call_arguments,
    swift_files,
)

URLSESSION_SHARED_RE = re.compile(r"\bURLSession\.shared\b")
TASK_SLEEP_RE = re.compile(r"\bTask\.sleep\b")
OBSERVE_ACTIVE_RE = re.compile(r"\bobserveActive\(\s*\)")
OBSERVE_WATCH_LOCAL_RE = re.compile(r"\bwatchStateStore\.observeLocalChanges\(\s*\)|\bobserveLocalChanges\(\s*\)")
PREVIEW_MACRO_RE = re.compile(r"^\s*#Preview\b")
# Swift treats `"\r\n"` as a single `Character` (1 Extended Grapheme Cluster);
# combining `hasPrefix("\r\n")` / `hasSuffix("\r\n")` with `dropFirst(2)` / `removeFirst(2)` /
# `dropLast(2)` / `removeLast(2)` traps with SIGTRAP on `"\r\n"` or deletes an adjacent character.
CRLF_DOUBLE_STEP_RE = re.compile(
    r'\.(?:hasPrefix|hasSuffix)\(\s*"\\r\\n"\s*\)[\s\S]{0,160}?\.(?:dropFirst|removeFirst|dropLast|removeLast)\(\s*2\s*\)'
)

REQUIRED_DRAFT_TOKENS_BY_FILE: dict[str, list[tuple[str, str]]] = {
    "Chogumi/ChogumiApp.swift": [
        ("draftRepository.flushPending()", "AppRootView must flush pending drafts when scenePhase leaves .active"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiData/DraftRepository.swift": [
        ("func stageTopicReplyDraft(", "DraftRepository must stage topic reply drafts into the unified pending queue under draftLock"),
        ("static func timelineReplyDraftKey(", "DraftRepository must define canonical per-postId timelineReplyDraftKey"),
    ],
    "Chogumi/Features/Shared/SSOTFeatureHelpers.swift": [
        ("unboundPendingDrafts", "CommentReplyDraftHelper must buffer edits typed before draftOwner resolves"),
        ("ownerGeneration", "CommentReplyDraftHelper must guard async bind completions with ownerGeneration against resetOwner"),
        ("func recordEdit(", "CommentReplyDraftHelper must provide debounced recordEdit persistence"),
        ("func flushPending(", "CommentReplyDraftHelper must provide uncancelled flushPending for view disappearance"),
    ],
    "Chogumi/Features/Mono/MonoSecondaryViewsAndSheets.swift": [
        ("draftHelper.recordEdit(", "MonoReplyComposerSheet must route text edits through debounced, unbound-safe recordEdit"),
        ("owner.session.sessionState == container.sessionState", "MonoReplyComposerSheet must verify bound owner session matches container.sessionState before restoring"),
    ],
}

# Operations entered from an app UI must keep the session that was visible when the user acted.
SESSION_BOUND_WRITES = {
    "addFriend", "removeFriend", "addUserToBlocklist", "removeUserFromBlocklist", "setCollected",
    "createTopic", "editPost", "deletePost", "setPostReaction", "setCommentReaction",
    "setEpisodeCommentReaction", "publish", "reply", "delete", "react",
}
SESSION_BOUND_CALL_RE = re.compile(
    r"\b(?:try\s+await)\s+[\w.]+\.(" + "|".join(sorted(SESSION_BOUND_WRITES)) + r")\s*\("
)


# Legacy network/timeout tests pre-existing before this guard was introduced;
# new or other test files must use deterministic gates/signals with zero `Task.sleep`.
TASK_SLEEP_TEST_ALLOWLIST = {
    "Packages/ChogumiKit/Tests/ChogumiNetworkTests/UserPrivacyTimelineAndWebSettingsTests.swift",
    "Packages/ChogumiKit/Tests/ChogumiDataTests/UserSocialNsfwAndTimelineRepositoriesTests.swift",
}


def check_preview_in_debug(rel: str, text: str) -> list[str]:
    """Ensure every `#Preview` block is enclosed inside a DEBUG-only branch so Release builds never break."""
    violations: list[str] = []
    masked_with_strings = mask_swift(text, keep_strings=True)
    for line_no, line, in_debug in iter_lines_with_debug_state(masked_with_strings):
        if PREVIEW_MACRO_RE.match(line) and not in_debug:
            violations.append(
                f"{rel}:{line_no}: `#Preview` must be wrapped inside `#if DEBUG` so Release builds never fail"
            )
    return violations


def check_source_file(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    for line_no, line in iter_code_lines(text):
        if URLSESSION_SHARED_RE.search(line):
            violations.append(
                f"{rel}:{line_no}: forbidden `URLSession.shared`; route all requests via injected HTTPTransport / ChogumiImageDataProvider"
            )

    masked = mask_swift(text)
    if rel.startswith("Chogumi/Features/") and OBSERVE_ACTIVE_RE.search(masked):
        if "watchStateStore" not in masked or not OBSERVE_WATCH_LOCAL_RE.search(masked):
            violations.append(
                f"{rel}: observes `epTapCoordinator.observeActive()` without subscribing to `watchStateStore.observeLocalChanges()`"
            )

    if rel.startswith("Chogumi/Features/"):
        runtime = mask_swift(strip_debug_blocks(text))
        for match in SESSION_BOUND_CALL_RE.finditer(runtime):
            arguments = swift_call_arguments(runtime, match.end() - 1)
            if not re.search(r"\bexpectedSession\s*:\s*(?!nil\b)[\w.]+\s*(?:,|$)", arguments):
                line_no = runtime.count("\n", 0, match.start()) + 1
                violations.append(f"{rel}:{line_no}: `{match[1]}` must pass the initiating account session")
        if re.search(r"\.onChange\(of:\s*container\.accountSession\)[^{]*\{[^}]*\?\.viewerId\s*==", runtime):
            violations.append(f"{rel}: session recovery must recognize a resolved guest after nil")

    if rel in REQUIRED_DRAFT_TOKENS_BY_FILE:
        prod_code = mask_swift(strip_debug_blocks(text), keep_strings=True)
        for token, reason in REQUIRED_DRAFT_TOKENS_BY_FILE[rel]:
            if token not in prod_code:
                violations.append(f"{rel}: missing required `{token}` ({reason})")

    if rel == "Chogumi/App/AppContainer.swift":
        runtime = mask_swift(strip_debug_blocks(text))
        if "authRepository.sessionSnapshots()" not in runtime or "tokenStore.sessionsWhenAvailable(" in runtime:
            violations.append(f"{rel}: the app shell must receive identity and credentials from one session snapshot stream")
    if rel == "Chogumi/App/WidgetSnapshotCoordinator.swift" and "authRepository.sessionSnapshots()" not in masked:
        violations.append(f"{rel}: widget identity includes the session generation and must observe session snapshots")
    if rel == "Chogumi/RootView.swift":
        if not re.search(r"MainShellView\([^)]*\)\s*\.id\(container\.accountSession\?\.userId\)", masked):
            violations.append(f"{rel}: the main shell must scope page state to the account user ID")
        if not re.search(
            r"if\s+container\.sessionState\s*==\s*\.initializing\s*\{\s*ChogumiCanvasBackdrop\(\)\s*}\s*else\s*\{\s*LaunchFlowCoordinatorView\([^)]*\)\s*\{\s*MainShellView\(",
            masked,
        ):
            violations.append(f"{rel}: mount the main shell after initial session resolution")

    masked_with_strings = mask_swift(text, keep_strings=True)
    for match in CRLF_DOUBLE_STEP_RE.finditer(masked_with_strings):
        line_no = masked_with_strings.count("\n", 0, match.start()) + 1
        violations.append(
            f"{rel}:{line_no}: Swift `\"\\r\\n\"` is 1 Character (Extended Grapheme Cluster); "
            "never combine `hasPrefix(\"\\r\\n\")` / `hasSuffix(\"\\r\\n\")` with `dropFirst(2)` / `removeFirst(2)` / `dropLast(2)` / `removeLast(2)`"
        )

    violations.extend(check_preview_in_debug(rel, text))
    return violations


def check_test_file(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    if rel in TASK_SLEEP_TEST_ALLOWLIST:
        return violations
    for line_no, line in iter_code_lines(text):
        if TASK_SLEEP_RE.search(line):
            violations.append(
                f"{rel}:{line_no}: forbidden `Task.sleep` in tests; use deterministic continuations or monotonic wait predicates"
            )
    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []
    seen_rels: set[str] = set()
    for path in swift_files(
        repo_root / "Chogumi",
        repo_root / "ChogumiWidgets",
        repo_root / "Packages" / "ChogumiKit" / "Sources",
    ):
        rel = rel_path(path, repo_root)
        seen_rels.add(rel)
        violations.extend(check_source_file(rel, path.read_text(encoding="utf-8")))

    for rel in sorted(REQUIRED_DRAFT_TOKENS_BY_FILE):
        if rel not in seen_rels:
            violations.append(f"{rel}: required draft contract file is missing")

    for path in swift_files(repo_root / "Packages" / "ChogumiKit" / "Tests"):
        rel = rel_path(path, repo_root)
        violations.extend(check_test_file(rel, path.read_text(encoding="utf-8")))

    return violations


def main() -> int:
    return format_violations("data_and_concurrency", run())


if __name__ == "__main__":
    sys.exit(main())
