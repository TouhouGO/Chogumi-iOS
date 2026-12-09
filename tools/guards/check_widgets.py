"""Static architecture, isolation, typography, and rendering contract guards for ChogumiWidgets."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from tools.guards.sources import (
    REPO_ROOT,
    extract_string_literals,
    format_violations,
    iter_code_lines,
    mask_swift,
    rel_path,
    strip_debug_blocks,
    swift_files,
)

WIDGET_SHARED_REL = "Packages/ChogumiKit/Sources/ChogumiModel/WidgetShared.swift"
SNAPSHOT_MODELS_REL = "Packages/ChogumiKit/Sources/ChogumiModel/WidgetSnapshotModels.swift"
SNAPSHOT_BUILDER_REL = "Packages/ChogumiKit/Sources/ChogumiModel/WidgetSnapshotBuilder.swift"
AIRING_TIMELINE_REL = "Packages/ChogumiKit/Sources/ChogumiModel/WidgetAiringTimeline.swift"
WIDGET_PRESENTATION_REL = "Packages/ChogumiKit/Sources/ChogumiUI/WidgetPresentation.swift"
AIRING_PRESENTATION_REL = "Packages/ChogumiKit/Sources/ChogumiUI/WidgetAiringPresentation.swift"
CONTINUE_PRESENTATION_REL = "Packages/ChogumiKit/Sources/ChogumiUI/WidgetContinuePresentation.swift"
WIDGET_BUNDLE_REL = "ChogumiWidgets/ChogumiWidgetsBundle.swift"
AIRING_WIDGET_REL = "ChogumiWidgets/AiringWidget.swift"
AIRING_VIEWS_REL = "ChogumiWidgets/AiringWidgetViews.swift"
TO_WATCH_VIEWS_REL = "ChogumiWidgets/ToWatchWidgetViews.swift"
CONTINUE_WIDGET_REL = "ChogumiWidgets/ContinueWatchingWidget.swift"
CONTINUE_VIEWS_REL = "ChogumiWidgets/ContinueWatchingWidgetViews.swift"
CONTINUE_INTENTS_REL = "Chogumi/Widgets/Shared/ContinueWatchingIntents.swift"
SHARED_INTENT_REL = "Chogumi/Widgets/Shared/MarkEpisodeWatchedIntent.swift"
COORDINATOR_REL = "Chogumi/App/WidgetSnapshotCoordinator.swift"
NOTIFICATION_COORDINATOR_REL = "Chogumi/App/SystemNotificationCoordinator.swift"
EXECUTOR_REL = "Packages/ChogumiKit/Sources/ChogumiData/WidgetMarkWatchedExecutor.swift"
EP_TAP_COORDINATOR_REL = "Packages/ChogumiKit/Sources/ChogumiData/EpTapCoordinator.swift"
APP_ENTRY_REL = "Chogumi/ChogumiApp.swift"
INFO_PLIST_REL = "Chogumi/Info.plist"
PBXPROJ_REL = "Chogumi.xcodeproj/project.pbxproj"

APP_GROUP_LITERAL = "group.io.github.touhougo.chogumi"
WIDGET_KIND_PREFIX = "io.github.touhougo.chogumi.widget."
WIDGET_REFRESH_TASK_ID = "io.github.touhougo.chogumi.widgets.refresh"

AIRING_REQUIRED_FAMILIES: tuple[str, ...] = (
    ".systemSmall",
    ".systemMedium",
    ".systemLarge",
    ".accessoryCircular",
    ".accessoryRectangular",
    ".accessoryInline",
)

FORBIDDEN_WIDGET_IMPORTS_RE = re.compile(r"^\s*import\s+(ChogumiData|ChogumiNetwork)\b")
FIXED_SYSTEM_FONT_RE = re.compile(r"\.system\s*\(\s*size\s*:")
TASK_SLEEP_RE = re.compile(r"\bTask\.sleep\b")
WIDGET_STRUCT_RE = re.compile(
    r"\bstruct\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*[^{]*\bWidget\b[^{]*\{"
)
CONTAINER_BG_RE = re.compile(
    r"\.containerBackground\s*\([^)]*for\s*:\s*\.widget\b"
)
UIIMAGE_CALL_RE = re.compile(r"\bImage\s*\(\s*uiImage\s*:")
WIDGET_ACCENTED_MODE_RE = re.compile(r"\.widgetAccentedRenderingMode\s*\(")
SORTED_KEYS_RE = re.compile(r"\.sortedKeys\b")
BGM_DOMAIN_RE = re.compile(r"\b(?:bgm\.tv|bangumi\.tv|chii\.in)\b", re.IGNORECASE)
IMPLICIT_WALL_CLOCK_RE = re.compile(
    r"\bDate(?:\.init)?\s*\(\s*\)|\bDate\.now\b|(?<![A-Za-z0-9_])\.now\b"
)
TEXT_CALL_RE = re.compile(r"\bText\s*\(")
TIMER_STYLE_ARG_RE = re.compile(r"\bstyle\s*:\s*\.timer\b")
TIMER_INTERVAL_ARG_RE = re.compile(r"\btimerInterval\s*:")
COUNTS_DOWN_TRUE_RE = re.compile(r"\bcountsDown\s*:\s*true\b")
AIRING_BUNDLE_REG_RE = re.compile(r"\bAiringWidget\s*\(\s*\)")
AIRING_KIND_REF_RE = re.compile(r"\bWidgetShared\.airingKind\b")
CONTINUE_BUNDLE_REG_RE = re.compile(r"\bContinueWatchingWidget\s*\(\s*\)")
CONTINUE_KIND_REF_RE = re.compile(r"\bWidgetShared\.continueKind\b")
APP_INTENT_CONFIG_RE = re.compile(r"\bAppIntentConfiguration\s*\(")
CONTENT_MARGINS_DISABLED_RE = re.compile(r"\.contentMarginsDisabled\s*\(\s*\)")
SUPPORTED_FAMILIES_CALL_RE = re.compile(r"\.supportedFamilies\s*\(")
ANY_WIDGET_FAMILY_RE = re.compile(
    r"\.(?:systemSmall|systemMedium|systemLarge|systemExtraLarge|accessoryCircular|accessoryRectangular|accessoryInline)\b"
)
HANDLE_MARK_WATCHED_FUNC_RE = re.compile(r"\bfunc\s+handleMarkWatchedIntent\b[^{]*\{")
REBUILD_PASS_FUNC_RE = re.compile(r"\bfunc\s+performSingleRebuildPass\b[^{]*\{")
EXPORT_THUMB_COVERS_FUNC_RE = re.compile(r"\bfunc\s+exportCoverThumbnails\b[^{]*\{")
EXPORT_POSTER_COVERS_FUNC_RE = re.compile(r"\bfunc\s+exportPosterCovers\b[^{]*\{")
TOGGLE_CALL_RE = re.compile(r"\bToggle\s*\(")
BUTTON_CALL_RE = re.compile(r"\bButton\s*\(")
TOGGLE_STYLE_STRUCT_RE = re.compile(r"\bstruct\s+[A-Za-z_][A-Za-z0-9_]*\s*:\s*[^{]*\bToggleStyle\b[^{]*\{")
PERFORM_HANDLE_TAP_FUNC_RE = re.compile(r"\bfunc\s+performHandleTapUnlocked\b[^{]*\{")
EP_TAP_SEND_FUNC_RE = re.compile(r"\bprivate\s+func\s+send\s*\([^)]*\)[^{]*\{")
PROGRESS_ORIGIN_ENUM_RE = re.compile(r"\benum\s+ProgressOrigin\b[^{]*\{")
COMMITS_IMMEDIATELY_VAR_RE = re.compile(r"\bvar\s+commitsImmediately\s*:\s*Bool\s*\{")
LINK_TRAIL_CLOSURE_RE = re.compile(r"\bLink\s*\([^)]*\)\s*\{")
HIERARCHICAL_FG_STYLE_RE = re.compile(r"\.foregroundStyle\s*\(\s*\.(?:primary|secondary|tertiary)\b")
MARK_INTENT_STRUCT_RE = re.compile(r"\bstruct\s+MarkEpisodeWatchedIntent\s*:(?P<conform>[^{]*)\{")
LEGACY_INTENT_STRUCT_RE = re.compile(r"\bstruct\s+MarkEpisodeWatchedLegacyIntent\s*:(?P<conform>[^{]*)\{")
RECONCILE_AIRING_FUNC_RE = re.compile(r"\bfunc\s+reconcileAiringReminders\b[^{]*\{")
INNER_HIT_FRAME_RE = re.compile(
    r"\.frame\s*\(\s*width\s*:\s*(?:hitWidth|hitSide|WidgetLayoutMetrics\.checkHitWidth|WidgetContinueLayoutMetrics\.checkHitSide)\b"
)
PADDED_HIT_HELPER_RE = re.compile(r"\bfunc\s+paddedHitTarget\b[^{]*\{")


def _extract_delimited_block(text: str, open_idx: int, open_ch: str, close_ch: str) -> str:
    depth = 0
    end = open_idx
    n = len(text)
    while end < n:
        ch = text[end]
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return text[open_idx : end + 1]
        end += 1
    return text[open_idx:]


def _extract_brace_block(text: str, open_brace_idx: int) -> str:
    return _extract_delimited_block(text, open_brace_idx, "{", "}")


def _extract_paren_block(text: str, open_paren_idx: int) -> str:
    return _extract_delimited_block(text, open_paren_idx, "(", ")")


def check_widget_source_file(rel: str, text: str) -> list[str]:
    """Validate per-file rules for Swift sources under `ChogumiWidgets/`."""
    violations: list[str] = []
    prod_text = strip_debug_blocks(text)

    # W1: Extension target must not import ChogumiData or ChogumiNetwork (Plan A boundary).
    for line_no, line in iter_code_lines(text):
        match = FORBIDDEN_WIDGET_IMPORTS_RE.match(line)
        if match:
            violations.append(
                f"{rel}:{line_no}: forbidden `import {match.group(1)}` in ChogumiWidgets (extension links only ChogumiModel & ChogumiUI)"
            )
        if FIXED_SYSTEM_FONT_RE.search(line):
            violations.append(
                f"{rel}:{line_no}: forbidden fixed-size `.system(size:)` in ChogumiWidgets (use Dynamic Type tokens in ChogumiTypography)"
            )
        if TASK_SLEEP_RE.search(line):
            violations.append(
                f"{rel}:{line_no}: forbidden `Task.sleep` in ChogumiWidgets (widget extension must stay purely synchronous/read-only)"
            )

    # W5: Every `Image(uiImage:)` in production widget views must pair with `.widgetAccentedRenderingMode(`.
    prod_code = mask_swift(prod_text, keep_strings=False)
    for match in UIIMAGE_CALL_RE.finditer(prod_code):
        window = prod_code[match.start() : match.start() + 360]
        if not WIDGET_ACCENTED_MODE_RE.search(window):
            line_no = prod_code.count("\n", 0, match.start()) + 1
            violations.append(
                f"{rel}:{line_no}: `Image(uiImage:)` in ChogumiWidgets must pair with `.widgetAccentedRenderingMode(...)` for Tinted/Clear modes"
            )

    # W8: Zero hardcoded bgm.tv / bangumi.tv / chii.in domains inside ChogumiWidgets.
    for line_no, literal in extract_string_literals(prod_text):
        if BGM_DOMAIN_RE.search(literal):
            violations.append(
                f"{rel}:{line_no}: hardcoded Bangumi host literal in ChogumiWidgets (pre-build URLs via BgmWeb in snapshot)"
            )

    # W11: Forbid `Text(..., style: .timer)` in widget views (counts up past target; use `Text(timerInterval:countsDown:)`).
    for match in TEXT_CALL_RE.finditer(prod_code):
        arg_block = _extract_paren_block(prod_code, match.end() - 1)
        if TIMER_STYLE_ARG_RE.search(arg_block):
            line_no = prod_code.count("\n", 0, match.start()) + 1
            violations.append(
                f"{rel}:{line_no}: forbidden `Text(..., style: .timer)` in ChogumiWidgets (use `Text(timerInterval:countsDown: true)` so countdowns never go negative)"
            )

    # W12: Inside SwiftUI `Link(...) { ... }`, hierarchical `.primary`/`.secondary`/`.tertiary` resolve to link blue;
    # require explicit semantic `Color(.label)` / `Color(.secondaryLabel)` / `Color(.tertiaryLabel)`.
    for link_match in LINK_TRAIL_CLOSURE_RE.finditer(prod_code):
        link_block = _extract_brace_block(prod_code, link_match.end() - 1)
        for fg_match in HIERARCHICAL_FG_STYLE_RE.finditer(link_block):
            abs_offset = (link_match.end() - 1) + fg_match.start()
            line_no = prod_code.count("\n", 0, abs_offset) + 1
            violations.append(
                f"{rel}:{line_no}: forbidden hierarchical `{fg_match.group(0)}` inside widget `Link` label (use explicit `Color(.label)` / `Color(.secondaryLabel)` so Link tint does not turn text blue)"
            )

    return violations


def check_identifier_ssot(rel: str, text: str) -> list[str]:
    """W2: App Group ID and widget kind prefix literals may appear in Swift code ONLY in WidgetShared.swift."""
    if rel == WIDGET_SHARED_REL:
        return []
    violations: list[str] = []
    prod_text = strip_debug_blocks(text)
    for line_no, literal in extract_string_literals(prod_text):
        if APP_GROUP_LITERAL in literal:
            violations.append(
                f"{rel}:{line_no}: App Group identifier literal must appear only in `{WIDGET_SHARED_REL}`"
            )
        if WIDGET_KIND_PREFIX in literal:
            violations.append(
                f"{rel}:{line_no}: widget kind literal must appear only in `{WIDGET_SHARED_REL}`"
            )
    return violations


def check_widget_container_backgrounds(widget_files: dict[str, str]) -> list[str]:
    """W4: Every production `Widget` declaration under ChogumiWidgets must render through `containerBackground(for: .widget)`."""
    violations: list[str] = []
    prod_codes = {
        rel: mask_swift(strip_debug_blocks(text), keep_strings=False)
        for rel, text in widget_files.items()
    }
    views_with_bg: set[str] = set()
    view_decl_re = re.compile(r"\bstruct\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*[^{]*\bView\b[^{]*\{")
    for code in prod_codes.values():
        for match in view_decl_re.finditer(code):
            block = _extract_brace_block(code, match.end() - 1)
            if CONTAINER_BG_RE.search(block):
                views_with_bg.add(match.group(1))

    for rel, code in prod_codes.items():
        for match in WIDGET_STRUCT_RE.finditer(code):
            widget_name = match.group(1)
            block = _extract_brace_block(code, match.end() - 1)
            if CONTAINER_BG_RE.search(block):
                continue
            if any(re.search(rf"\b{re.escape(view_name)}\s*\(", block) for view_name in views_with_bg):
                continue
            line_no = code.count("\n", 0, match.start()) + 1
            violations.append(
                f"{rel}:{line_no}: Widget `{widget_name}` must configure `.containerBackground(for: .widget)` on its entry view"
            )
    return violations


def check_snapshot_codec_and_models(repo_root: Path) -> list[str]:
    """W6 & W8: Verify `.sortedKeys` in WidgetSnapshotCodec and zero hardcoded Bangumi hosts in widget model/UI files."""
    violations: list[str] = []
    models_path = repo_root / SNAPSHOT_MODELS_REL
    if not models_path.exists():
        violations.append(f"{SNAPSHOT_MODELS_REL}: missing widget snapshot models file")
    else:
        models_text = models_path.read_text(encoding="utf-8")
        models_code = mask_swift(strip_debug_blocks(models_text), keep_strings=False)
        if not SORTED_KEYS_RE.search(models_code):
            violations.append(
                f"{SNAPSHOT_MODELS_REL}: WidgetSnapshotCodec must configure `.sortedKeys` on JSONEncoder for deterministic snapshot hashing"
            )

    for rel in (
        SNAPSHOT_MODELS_REL,
        SNAPSHOT_BUILDER_REL,
        AIRING_TIMELINE_REL,
        WIDGET_PRESENTATION_REL,
        AIRING_PRESENTATION_REL,
        CONTINUE_PRESENTATION_REL,
    ):
        path = repo_root / rel
        if not path.exists():
            violations.append(f"{rel}: missing required widget shared file")
            continue
        prod_text = strip_debug_blocks(path.read_text(encoding="utf-8"))
        for line_no, literal in extract_string_literals(prod_text):
            if BGM_DOMAIN_RE.search(literal):
                violations.append(
                    f"{rel}:{line_no}: hardcoded Bangumi host literal in `{rel}` (generate URLs exclusively through BgmWeb)"
                )
    return violations


def check_airing_widget_contract(repo_root: Path) -> list[str]:
    """W10: Lock AiringWidget registration, WidgetShared.airingKind, and all 6 supported families."""
    violations: list[str] = []

    bundle_path = repo_root / WIDGET_BUNDLE_REL
    if not bundle_path.exists():
        violations.append(f"{WIDGET_BUNDLE_REL}: missing widget bundle entry file")
    else:
        bundle_code = mask_swift(strip_debug_blocks(bundle_path.read_text(encoding="utf-8")), keep_strings=False)
        if not AIRING_BUNDLE_REG_RE.search(bundle_code):
            violations.append(
                f"{WIDGET_BUNDLE_REL}: ChogumiWidgetsBundle must register `AiringWidget()`"
            )

    widget_path = repo_root / AIRING_WIDGET_REL
    if not widget_path.exists():
        violations.append(f"{AIRING_WIDGET_REL}: missing AiringWidget declaration file")
        return violations

    widget_code = mask_swift(strip_debug_blocks(widget_path.read_text(encoding="utf-8")), keep_strings=False)
    airing_struct_match = re.search(r"\bstruct\s+AiringWidget\s*:\s*[^{]*\bWidget\b[^{]*\{", widget_code)
    if not airing_struct_match:
        violations.append(f"{AIRING_WIDGET_REL}: missing `struct AiringWidget: Widget` declaration")
        return violations

    airing_block = _extract_brace_block(widget_code, airing_struct_match.end() - 1)
    if not AIRING_KIND_REF_RE.search(airing_block):
        violations.append(
            f"{AIRING_WIDGET_REL}: AiringWidget must reference `WidgetShared.airingKind`"
        )

    families_match = SUPPORTED_FAMILIES_CALL_RE.search(airing_block)
    if not families_match:
        violations.append(
            f"{AIRING_WIDGET_REL}: AiringWidget must explicitly declare `.supportedFamilies([...])` for all 6 families"
        )
    else:
        families_arg = _extract_paren_block(airing_block, families_match.end() - 1)
        missing_families = [
            family
            for family in AIRING_REQUIRED_FAMILIES
            if not re.search(rf"{re.escape(family)}\b", families_arg)
        ]
        if missing_families:
            violations.append(
                f"{AIRING_WIDGET_REL}: AiringWidget `.supportedFamilies` is missing {', '.join(missing_families)}"
            )

    return violations


def check_airing_pure_clock_and_timer(repo_root: Path) -> list[str]:
    """W11: Forbid implicit wall-clock reads in pure Airing helpers and enforce non-negative `Text(timerInterval:countsDown:)`."""
    violations: list[str] = []

    for rel in (AIRING_TIMELINE_REL, AIRING_PRESENTATION_REL):
        path = repo_root / rel
        if not path.exists():
            violations.append(f"{rel}: missing required pure Airing helper file")
            continue
        prod_code = mask_swift(strip_debug_blocks(path.read_text(encoding="utf-8")), keep_strings=False)
        for match in IMPLICIT_WALL_CLOCK_RE.finditer(prod_code):
            line_no = prod_code.count("\n", 0, match.start()) + 1
            violations.append(
                f"{rel}:{line_no}: forbidden implicit wall-clock `{match.group(0).strip()}` in pure Airing helper (inject `nowMillis` explicitly)"
            )

    views_path = repo_root / AIRING_VIEWS_REL
    if not views_path.exists():
        violations.append(f"{AIRING_VIEWS_REL}: missing AiringWidgetViews file")
    else:
        views_code = mask_swift(strip_debug_blocks(views_path.read_text(encoding="utf-8")), keep_strings=False)
        has_timer_interval_countdown = False
        for match in TEXT_CALL_RE.finditer(views_code):
            arg_block = _extract_paren_block(views_code, match.end() - 1)
            if TIMER_INTERVAL_ARG_RE.search(arg_block) and COUNTS_DOWN_TRUE_RE.search(arg_block):
                has_timer_interval_countdown = True
        if not has_timer_interval_countdown:
            violations.append(
                f"{AIRING_VIEWS_REL}: Airing widget countdowns must use `Text(timerInterval: ..., countsDown: true)`"
            )

    return violations


def check_shared_intent_and_pbxproj(repo_root: Path) -> list[str]:
    """W1 (target linkage) & W7: Verify iOS 27+ sessionless AppIntent + iOS 26 legacy fallback and dual-target pbxproj membership."""
    violations: list[str] = []
    intent_path = repo_root / SHARED_INTENT_REL
    if not intent_path.exists():
        violations.append(f"{SHARED_INTENT_REL}: missing shared MarkEpisodeWatchedIntent file")
    else:
        intent_code = mask_swift(strip_debug_blocks(intent_path.read_text(encoding="utf-8")), keep_strings=False)
        primary_match = MARK_INTENT_STRUCT_RE.search(intent_code)
        if not primary_match:
            violations.append(f"{SHARED_INTENT_REL}: missing `struct MarkEpisodeWatchedIntent: AppIntent` declaration")
        else:
            preceding = intent_code[max(0, primary_match.start() - 160) : primary_match.start()]
            if not re.search(r"@available\s*\(\s*iOS\s+27\.0\s*,\s*\*\s*\)", preceding):
                violations.append(
                    f"{SHARED_INTENT_REL}: `MarkEpisodeWatchedIntent` must be annotated `@available(iOS 27.0, *)`"
                )
            conform = primary_match.group("conform")
            if re.search(r"\bLiveActivityIntent\b", conform):
                violations.append(
                    f"{SHARED_INTENT_REL}: `MarkEpisodeWatchedIntent` must NOT conform to `LiveActivityIntent` (attaches SessionStartingAction and triggers a 3.0s SessionKit timeout freeze)"
                )
            primary_block = _extract_brace_block(intent_code, primary_match.end() - 1)
            if not re.search(r"\bsupportedModes\b", primary_block):
                violations.append(
                    f"{SHARED_INTENT_REL}: `MarkEpisodeWatchedIntent` must declare `supportedModes` (.background)"
                )
            if not re.search(r"\ballowedExecutionTargets\b", primary_block) or ".main" not in primary_block:
                violations.append(
                    f"{SHARED_INTENT_REL}: `MarkEpisodeWatchedIntent` must declare `allowedExecutionTargets` (.main)"
                )

        legacy_match = LEGACY_INTENT_STRUCT_RE.search(intent_code)
        if not legacy_match:
            violations.append(
                f"{SHARED_INTENT_REL}: missing iOS 26 fallback `struct MarkEpisodeWatchedLegacyIntent: AppIntent, LiveActivityIntent`"
            )
        else:
            legacy_conform = legacy_match.group("conform")
            if not re.search(r"\bLiveActivityIntent\b", legacy_conform):
                violations.append(
                    f"{SHARED_INTENT_REL}: `MarkEpisodeWatchedLegacyIntent` must conform to `LiveActivityIntent` for iOS 26 main-app background execution"
                )
            legacy_block = _extract_brace_block(intent_code, legacy_match.end() - 1)
            if not re.search(r"\bsupportedModes\b", legacy_block):
                violations.append(
                    f"{SHARED_INTENT_REL}: `MarkEpisodeWatchedLegacyIntent` must declare `supportedModes` (.background)"
                )

    pbx_path = repo_root / PBXPROJ_REL
    if not pbx_path.exists():
        violations.append(f"{PBXPROJ_REL}: missing Xcode project file")
        return violations
    pbx_text = pbx_path.read_text(encoding="utf-8")

    # Verify ChogumiWidgetsExtension native target does not link ChogumiData or ChogumiNetwork.
    target_match = re.search(
        r"/\*\s*ChogumiWidgetsExtension\s*\*/\s*=\s*\{\s*isa\s*=\s*PBXNativeTarget;(?P<body>[\s\S]*?)\n[ \t]*\};",
        pbx_text,
    )
    if not target_match:
        violations.append(f"{PBXPROJ_REL}: missing PBXNativeTarget `ChogumiWidgetsExtension`")
    else:
        target_body = target_match.group("body")
        for forbidden_dep in ("ChogumiData", "ChogumiNetwork"):
            if re.search(rf"\b{forbidden_dep}\b", target_body):
                violations.append(
                    f"{PBXPROJ_REL}: `ChogumiWidgetsExtension` must not link `{forbidden_dep}` (Plan A links only ChogumiModel & ChogumiUI)"
                )

    # Verify shared widget intent files are included in synchronized exception sets for ChogumiWidgetsExtension.
    exception_blocks = re.findall(
        r"isa\s*=\s*PBXFileSystemSynchronizedBuildFileExceptionSet;[\s\S]*?\n[ \t]*\};",
        pbx_text,
    )
    for shared_exception in (
        "Widgets/Shared/MarkEpisodeWatchedIntent.swift",
        "Widgets/Shared/ContinueWatchingIntents.swift",
    ):
        has_shared_membership = any(
            shared_exception in block and "ChogumiWidgetsExtension" in block
            for block in exception_blocks
        )
        if not has_shared_membership:
            violations.append(
                f"{PBXPROJ_REL}: `{shared_exception}` must be listed in a PBXFileSystemSynchronizedBuildFileExceptionSet for `ChogumiWidgetsExtension`"
            )

    return violations


def check_independent_background_refresh(repo_root: Path) -> list[str]:
    """W9: Verify widget snapshot renewal runs on its own BGAppRefreshTask independent of notification settings."""
    violations: list[str] = []
    info_plist = repo_root / INFO_PLIST_REL
    if not info_plist.exists() or WIDGET_REFRESH_TASK_ID not in info_plist.read_text(encoding="utf-8"):
        violations.append(
            f"{INFO_PLIST_REL}: missing permitted BGTaskScheduler identifier `{WIDGET_REFRESH_TASK_ID}` for independent widget renewal"
        )

    app_entry = repo_root / APP_ENTRY_REL
    if not app_entry.exists():
        violations.append(f"{APP_ENTRY_REL}: missing ChogumiApp entry file")
    else:
        app_code = mask_swift(strip_debug_blocks(app_entry.read_text(encoding="utf-8")), keep_strings=False)
        if ".backgroundTask(.appRefresh(WidgetShared.backgroundRefreshTaskId))" not in app_code:
            violations.append(
                f"{APP_ENTRY_REL}: must register independent `.backgroundTask(.appRefresh(WidgetShared.backgroundRefreshTaskId))`"
            )

    coordinator = repo_root / COORDINATOR_REL
    if not coordinator.exists():
        violations.append(f"{COORDINATOR_REL}: missing WidgetSnapshotCoordinator file")
    else:
        coord_code = mask_swift(strip_debug_blocks(coordinator.read_text(encoding="utf-8")), keep_strings=False)
        if "WidgetShared.backgroundRefreshTaskId" not in coord_code or "BGAppRefreshTaskRequest" not in coord_code:
            violations.append(
                f"{COORDINATOR_REL}: must schedule its own BGAppRefreshTaskRequest(identifier: WidgetShared.backgroundRefreshTaskId)"
            )
        if "epTapCoordinator.observePending(" in coord_code or "epTapCoordinator.observeActive(" in coord_code:
            violations.append(
                f"{COORDINATOR_REL}: must not feed subject-only epTapCoordinator pending/active streams into widget pending overlays (tie pending overlays to episodeId)"
            )
    return violations


def check_continue_widget_contract(repo_root: Path) -> list[str]:
    """W13: Lock ContinueWatchingWidget bundle registration, continueKind, AppIntentConfiguration, [.systemSmall]-only, and .contentMarginsDisabled()."""
    violations: list[str] = []

    bundle_path = repo_root / WIDGET_BUNDLE_REL
    if not bundle_path.exists():
        violations.append(f"{WIDGET_BUNDLE_REL}: missing widget bundle entry file")
    else:
        bundle_code = mask_swift(strip_debug_blocks(bundle_path.read_text(encoding="utf-8")), keep_strings=False)
        if not CONTINUE_BUNDLE_REG_RE.search(bundle_code):
            violations.append(
                f"{WIDGET_BUNDLE_REL}: ChogumiWidgetsBundle must register `ContinueWatchingWidget()`"
            )

    widget_path = repo_root / CONTINUE_WIDGET_REL
    if not widget_path.exists():
        violations.append(f"{CONTINUE_WIDGET_REL}: missing ContinueWatchingWidget declaration file")
        return violations

    widget_code = mask_swift(strip_debug_blocks(widget_path.read_text(encoding="utf-8")), keep_strings=False)
    struct_match = re.search(r"\bstruct\s+ContinueWatchingWidget\s*:\s*[^{]*\bWidget\b[^{]*\{", widget_code)
    if not struct_match:
        violations.append(f"{CONTINUE_WIDGET_REL}: missing `struct ContinueWatchingWidget: Widget` declaration")
        return violations

    block = _extract_brace_block(widget_code, struct_match.end() - 1)
    if not CONTINUE_KIND_REF_RE.search(block):
        violations.append(
            f"{CONTINUE_WIDGET_REL}: ContinueWatchingWidget must reference `WidgetShared.continueKind`"
        )
    if not APP_INTENT_CONFIG_RE.search(block):
        violations.append(
            f"{CONTINUE_WIDGET_REL}: ContinueWatchingWidget must use `AppIntentConfiguration(...)`"
        )
    if not CONTENT_MARGINS_DISABLED_RE.search(block):
        violations.append(
            f"{CONTINUE_WIDGET_REL}: ContinueWatchingWidget must apply `.contentMarginsDisabled()` for full-bleed poster layout"
        )

    families_match = SUPPORTED_FAMILIES_CALL_RE.search(block)
    if not families_match:
        violations.append(
            f"{CONTINUE_WIDGET_REL}: ContinueWatchingWidget must declare `.supportedFamilies([.systemSmall])`"
        )
    else:
        families_arg = _extract_paren_block(block, families_match.end() - 1)
        declared_families = ANY_WIDGET_FAMILY_RE.findall(families_arg)
        if declared_families != [".systemSmall"]:
            violations.append(
                f"{CONTINUE_WIDGET_REL}: ContinueWatchingWidget must support only `[.systemSmall]` (found {declared_families})"
            )

    return violations


def check_continue_intents_and_optimistic_reload(repo_root: Path) -> list[str]:
    """W14 & W15: Lock read-only extension EntityQuery hydration boundary and coordinator optimistic dual-kind reload."""
    violations: list[str] = []

    intents_path = repo_root / CONTINUE_INTENTS_REL
    if not intents_path.exists():
        violations.append(f"{CONTINUE_INTENTS_REL}: missing ContinueWatchingIntents file")
    else:
        intents_text = intents_path.read_text(encoding="utf-8")
        for line_no, line in iter_code_lines(intents_text):
            match = FORBIDDEN_WIDGET_IMPORTS_RE.match(line)
            if match:
                violations.append(
                    f"{CONTINUE_INTENTS_REL}:{line_no}: forbidden `import {match.group(1)}` in ContinueWatchingIntents"
                )
        intents_code = mask_swift(strip_debug_blocks(intents_text), keep_strings=False)
        if "WidgetSnapshotCodec.read" not in intents_code:
            violations.append(
                f"{CONTINUE_INTENTS_REL}: SubjectEntityQuery must read App Group snapshots via `WidgetSnapshotCodec.read`"
            )
        if "WidgetContinueResolver.resolveEntities" not in intents_code:
            violations.append(
                f"{CONTINUE_INTENTS_REL}: SubjectEntityQuery.entities(for:) must hydrate via `WidgetContinueResolver.resolveEntities` to preserve pinned IDs on removal or unavailability"
            )
        if "WidgetContinueResolver.selectableCandidates" not in intents_code:
            violations.append(
                f"{CONTINUE_INTENTS_REL}: SubjectEntityQuery.suggestedEntities() must filter via `WidgetContinueResolver.selectableCandidates`"
            )

    coordinator_path = repo_root / COORDINATOR_REL
    if not coordinator_path.exists():
        violations.append(f"{COORDINATOR_REL}: missing WidgetSnapshotCoordinator file")
    else:
        coord_code = mask_swift(strip_debug_blocks(coordinator_path.read_text(encoding="utf-8")), keep_strings=False)
        handle_match = HANDLE_MARK_WATCHED_FUNC_RE.search(coord_code)
        if not handle_match:
            violations.append(f"{COORDINATOR_REL}: missing `handleMarkWatchedIntent` method")
        else:
            handle_block = _extract_brace_block(coord_code, handle_match.end() - 1)
            if "WatchedActionRunner.runWithTimeout" in handle_block:
                violations.append(
                    f"{COORDINATOR_REL}: `handleMarkWatchedIntent` must not synchronously await `WatchedActionRunner.runWithTimeout` (return after optimistic local write under background task protection)"
                )
            if "makeOrGetMarkWatchedExecutor()" not in handle_block and "markWatchedExecutor" not in handle_block:
                violations.append(
                    f"{COORDINATOR_REL}: `handleMarkWatchedIntent` must delegate to `WidgetMarkWatchedExecutor`"
                )
        if "UIApplication.shared.beginBackgroundTask(" not in coord_code or "UIApplication.shared.endBackgroundTask(" not in coord_code:
            violations.append(
                f"{COORDINATOR_REL}: must wrap background settlement with `UIApplication.shared.beginBackgroundTask` / `endBackgroundTask`"
            )
        rebuild_match = REBUILD_PASS_FUNC_RE.search(coord_code)
        if not rebuild_match:
            violations.append(f"{COORDINATOR_REL}: missing `performSingleRebuildPass` method")
        else:
            rebuild_block = _extract_brace_block(coord_code, rebuild_match.end() - 1)
            if ".applyingCoverFiles(" not in rebuild_block:
                violations.append(
                    f"{COORDINATOR_REL}: `performSingleRebuildPass` must inject exported covers via single-pass `applyingCoverFiles(...)` instead of building snapshots twice"
                )
            if len(re.findall(r"\bWidgetSnapshotBuilder\.build\s*\(", rebuild_block)) > 1:
                violations.append(
                    f"{COORDINATOR_REL}: `performSingleRebuildPass` must not call `WidgetSnapshotBuilder.build` twice in one pass"
                )
        if "WidgetContinueResolver.posterExportSubjectIds" not in coord_code:
            violations.append(
                f"{COORDINATOR_REL}: poster export must prioritize explicitly pinned Continue Watching subjects via `WidgetContinueResolver.posterExportSubjectIds`"
            )
        if "widgetConfigurationIntent(of: ContinueWatchingConfigurationIntent.self)" not in coord_code:
            violations.append(
                f"{COORDINATOR_REL}: must read installed pinned subjects via `widgetConfigurationIntent(of: ContinueWatchingConfigurationIntent.self)`"
            )
        thumb_export_match = EXPORT_THUMB_COVERS_FUNC_RE.search(coord_code)
        if not thumb_export_match:
            violations.append(f"{COORDINATOR_REL}: missing `exportCoverThumbnails` method")
        else:
            thumb_export_block = _extract_brace_block(coord_code, thumb_export_match.end() - 1)
            if "fetchImageWithTimeout" in thumb_export_block or "imageCacheRepository.load(" in thumb_export_block:
                violations.append(
                    f"{COORDINATOR_REL}: `exportCoverThumbnails` must stay cache-only on the snapshot publication path (prefetch missing thumbnails off-path)"
                )

        poster_export_match = EXPORT_POSTER_COVERS_FUNC_RE.search(coord_code)
        if not poster_export_match:
            violations.append(f"{COORDINATOR_REL}: missing `exportPosterCovers` method")
        else:
            poster_export_block = _extract_brace_block(coord_code, poster_export_match.end() - 1)
            if "fetchImageWithTimeout" in poster_export_block or "imageCacheRepository.load(" in poster_export_block:
                violations.append(
                    f"{COORDINATOR_REL}: `exportPosterCovers` must stay cache-only on the snapshot publication path (prefetch poster upgrades off-path)"
                )

    executor_path = repo_root / EXECUTOR_REL
    if not executor_path.exists():
        violations.append(f"{EXECUTOR_REL}: missing `WidgetMarkWatchedExecutor` file")
    else:
        exec_code = mask_swift(strip_debug_blocks(executor_path.read_text(encoding="utf-8")), keep_strings=False)
        if "advanceResolvedOptimistically(" not in exec_code:
            violations.append(
                f"{EXECUTOR_REL}: `WidgetMarkWatchedExecutor` must dispatch via `epTapCoordinator.advanceResolvedOptimistically`"
            )
        if "beginBackgroundTask(" not in exec_code:
            violations.append(
                f"{EXECUTOR_REL}: `WidgetMarkWatchedExecutor` must acquire a background task token before returning optimistically"
            )

    return violations


def _extract_trailing_closure_after_paren(code: str, open_paren_idx: int) -> str:
    paren_block = _extract_paren_block(code, open_paren_idx)
    after_idx = open_paren_idx + len(paren_block)
    n = len(code)
    while after_idx < n and code[after_idx].isspace():
        after_idx += 1
    if after_idx < n and code[after_idx] == "{":
        return _extract_brace_block(code, after_idx)
    return ""


def _count_mark_watched_buttons(code: str) -> int:
    count = 0
    for match in BUTTON_CALL_RE.finditer(code):
        arg_block = _extract_paren_block(code, match.end() - 1)
        if "MarkEpisodeWatchedIntent" in arg_block or "MarkEpisodeWatchedLegacyIntent" in arg_block:
            count += 1
    return count


def check_interactive_check_control_contract(repo_root: Path) -> list[str]:
    """W16: Forbid WidgetKit Toggle(isOn:intent:) & custom ToggleStyle across ChogumiWidgets (triggers iOS 27.2 WidgetRenderer_Default 1-frame-behind pixel freeze), and lock Button(intent:) + .buttonStyle(.plain) + .invalidatableContent() + centered hit-target padding in W1 & W3 check controls."""
    violations: list[str] = []

    widgets_root = repo_root / "ChogumiWidgets"
    for path in swift_files(widgets_root):
        rel = rel_path(path, repo_root)
        code = mask_swift(strip_debug_blocks(path.read_text(encoding="utf-8")), keep_strings=False)
        for style_match in TOGGLE_STYLE_STRUCT_RE.finditer(code):
            line_no = code.count("\n", 0, style_match.start()) + 1
            violations.append(
                f"{rel}:{line_no}: forbidden custom `ToggleStyle` in ChogumiWidgets (triggers WidgetRenderer_Default 1-frame-behind pixel freeze; use `Button(intent:)` with `.buttonStyle(.plain)`)"
            )
        for toggle_match in TOGGLE_CALL_RE.finditer(code):
            arg_block = _extract_paren_block(code, toggle_match.end() - 1)
            if re.search(r"\bintent\s*:", arg_block):
                line_no = code.count("\n", 0, toggle_match.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: forbidden `Toggle(isOn:intent:)` in ChogumiWidgets (triggers WidgetRenderer_Default visual freeze on interactive widget taps; use `Button(intent:)` with `.buttonStyle(.plain)`)"
                )

    checks = (
        (
            TO_WATCH_VIEWS_REL,
            "ToWatchCheckControl",
            "WidgetLayoutMetrics.checkVerticalPadding(",
            "WidgetLayoutMetrics.checkTrailingPadding",
        ),
        (
            CONTINUE_VIEWS_REL,
            "ContinueWatchingCheckControl",
            "WidgetContinueLayoutMetrics.checkHitInset",
            None,
        ),
    )
    for rel, control_name, required_padding_a, required_padding_b in checks:
        path = repo_root / rel
        if not path.exists():
            violations.append(f"{rel}: missing interactive widget views file")
            continue
        code = mask_swift(strip_debug_blocks(path.read_text(encoding="utf-8")), keep_strings=False)

        struct_match = re.search(
            rf"\bstruct\s+{re.escape(control_name)}\s*:\s*[^{{]*\bView\b[^{{]*\{{",
            code,
        )
        if not struct_match:
            violations.append(f"{rel}: missing `struct {control_name}: View` declaration")
            continue

        block = _extract_brace_block(code, struct_match.end() - 1)
        has_primary_button = False
        has_legacy_button = False
        has_inner_hit_frame = False
        for button_match in BUTTON_CALL_RE.finditer(block):
            arg_block = _extract_paren_block(block, button_match.end() - 1)
            if re.search(r"\bintent\s*:\s*MarkEpisodeWatchedIntent\s*\(", arg_block):
                has_primary_button = True
            if re.search(r"\bintent\s*:\s*MarkEpisodeWatchedLegacyIntent\s*\(", arg_block):
                has_legacy_button = True
            label_block = _extract_trailing_closure_after_paren(block, button_match.end() - 1)
            if INNER_HIT_FRAME_RE.search(label_block):
                has_inner_hit_frame = True

        for link_match in re.finditer(r"\bLink\s*\(", block):
            label_block = _extract_trailing_closure_after_paren(block, link_match.end() - 1)
            if INNER_HIT_FRAME_RE.search(label_block):
                has_inner_hit_frame = True

        for helper_match in PADDED_HIT_HELPER_RE.finditer(block):
            helper_block = _extract_brace_block(block, helper_match.end() - 1)
            if INNER_HIT_FRAME_RE.search(helper_block):
                has_inner_hit_frame = True

        if not has_primary_button:
            violations.append(
                f"{rel}: `{control_name}` must use `Button(intent: MarkEpisodeWatchedIntent(...))` for freeze-free iOS 27+ interactive check actions"
            )
        if not has_legacy_button:
            violations.append(
                f"{rel}: `{control_name}` must keep iOS 26 fallback `Button(intent: MarkEpisodeWatchedLegacyIntent(...))`"
            )
        if ".buttonStyle(.plain)" not in block:
            violations.append(
                f"{rel}: `{control_name}` must apply `.buttonStyle(.plain)` to its interactive check buttons"
            )
        if ".allowsHitTesting(!isPending)" not in block:
            violations.append(
                f"{rel}: `{control_name}` must gate duplicate taps with `.allowsHitTesting(!isPending)`"
            )
        if ".invalidatableContent()" not in block:
            violations.append(
                f"{rel}: `{control_name}` must apply `.invalidatableContent()` to its check circle visual"
            )
        if (
            required_padding_a not in block
            or (required_padding_b is not None and required_padding_b not in block)
            or ".contentShape(Rectangle())" not in block
        ):
            violations.append(
                f"{rel}: `{control_name}` must center its hit target using `{required_padding_a}` padding and `.contentShape(Rectangle())` instead of top-aligned inner `.frame`"
            )
        if has_inner_hit_frame:
            violations.append(
                f"{rel}: `{control_name}` must not place `.frame(width: hitWidth/hitSide, ...)` inside Button/Link labels or `paddedHitTarget` (causes top-aligned archived hit rects; use symmetric `.padding(...)`)"
            )

        # Ensure failure retry helper also exists alongside checkButton (minimum 4 Button(intent:) calls: primary/legacy check + primary/legacy retry).
        if _count_mark_watched_buttons(block) < 4:
            violations.append(
                f"{rel}: `{control_name}` must provide both iOS 27+ and iOS 26 `Button(intent:)` paths for check and failure retry controls"
            )

    return violations


def check_immediate_widget_commit_policy(repo_root: Path) -> list[str]:
    """W17 & W18: Lock immediate zero-GET forward commit policy, optimistic dispatch, and delta airing notification reconcile."""
    violations: list[str] = []
    path = repo_root / EP_TAP_COORDINATOR_REL
    if not path.exists():
        violations.append(f"{EP_TAP_COORDINATOR_REL}: missing EpTapCoordinator file")
    else:
        code = mask_swift(strip_debug_blocks(path.read_text(encoding="utf-8")), keep_strings=False)

        origin_match = PROGRESS_ORIGIN_ENUM_RE.search(code)
        if not origin_match:
            violations.append(f"{EP_TAP_COORDINATOR_REL}: missing `enum ProgressOrigin` declaration")
        else:
            origin_block = _extract_brace_block(code, origin_match.end() - 1)
            prop_match = COMMITS_IMMEDIATELY_VAR_RE.search(origin_block)
            if not prop_match:
                violations.append(
                    f"{EP_TAP_COORDINATOR_REL}: `ProgressOrigin` must declare `var commitsImmediately: Bool`"
                )
            else:
                prop_block = _extract_brace_block(origin_block, prop_match.end() - 1)
                immediate_case = re.search(
                    r"\bcase\s+(?:\.widget\s*,\s*\.notification|\.notification\s*,\s*\.widget)\s*:\s*true\b",
                    prop_block,
                )
                if not immediate_case:
                    violations.append(
                        f"{EP_TAP_COORDINATOR_REL}: `ProgressOrigin.commitsImmediately` must return `true` for `.widget` and `.notification`"
                    )

        tap_match = PERFORM_HANDLE_TAP_FUNC_RE.search(code)
        if not tap_match:
            violations.append(f"{EP_TAP_COORDINATOR_REL}: missing `performHandleTapUnlocked` method")
        else:
            tap_block = _extract_brace_block(code, tap_match.end() - 1)
            branch_match = re.search(r"\bif\s+origin\.commitsImmediately\s*\{", tap_block)
            if not branch_match:
                violations.append(
                    f"{EP_TAP_COORDINATOR_REL}: `performHandleTapUnlocked` must branch on `if origin.commitsImmediately` to skip the 1.5s debounce wait"
                )
            else:
                immediate_block = _extract_brace_block(tap_block, branch_match.end() - 1)
                if "enqueue(.commitDue(" not in immediate_block:
                    violations.append(
                        f"{EP_TAP_COORDINATOR_REL}: immediate commit branch in `performHandleTapUnlocked` must enqueue `.commitDue(...)` directly"
                    )
                if "awaitCommit" in immediate_block or "awaiter(" in immediate_block or "epCommitDelayNanos" in immediate_block:
                    violations.append(
                        f"{EP_TAP_COORDINATOR_REL}: immediate commit branch in `performHandleTapUnlocked` must not wait on `awaitCommit` / `epCommitDelayNanos`"
                    )

        if "func advanceResolvedOptimistically(" not in code:
            violations.append(
                f"{EP_TAP_COORDINATOR_REL}: must expose `advanceResolvedOptimistically` for immediate optimistic widget returns"
            )
        send_match = EP_TAP_SEND_FUNC_RE.search(code)
        if not send_match:
            violations.append(f"{EP_TAP_COORDINATOR_REL}: missing `send(window:...)` method")
        else:
            send_block = _extract_brace_block(code, send_match.end() - 1)
            if "markForwardEpisodesWatched(" not in send_block:
                violations.append(
                    f"{EP_TAP_COORDINATOR_REL}: immediate forward episode commits in `send` must use zero-GET `progressOrchestrator.markForwardEpisodesWatched`"
                )

    notif_path = repo_root / NOTIFICATION_COORDINATOR_REL
    if not notif_path.exists():
        violations.append(f"{NOTIFICATION_COORDINATOR_REL}: missing SystemNotificationCoordinator file")
    else:
        notif_code = mask_swift(strip_debug_blocks(notif_path.read_text(encoding="utf-8")), keep_strings=False)
        reconcile_match = RECONCILE_AIRING_FUNC_RE.search(notif_code)
        if not reconcile_match:
            violations.append(f"{NOTIFICATION_COORDINATOR_REL}: missing `reconcileAiringReminders` method")
        else:
            reconcile_block = _extract_brace_block(notif_code, reconcile_match.end() - 1)
            if "airingWatchChangeAffectsFollowed(" not in reconcile_block:
                violations.append(
                    f"{NOTIFICATION_COORDINATOR_REL}: `reconcileAiringReminders` must short-circuit unrelated local watch changes via `airingWatchChangeAffectsFollowed`"
                )
            if "diffAiringScheduledNotifications(" not in reconcile_block:
                violations.append(
                    f"{NOTIFICATION_COORDINATOR_REL}: `reconcileAiringReminders` must diff pending requests via `diffAiringScheduledNotifications` before creating attachments or calling `center.add`"
                )

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []
    widgets_root = repo_root / "ChogumiWidgets"
    app_root = repo_root / "Chogumi"
    kit_sources = repo_root / "Packages" / "ChogumiKit" / "Sources"

    widget_files: dict[str, str] = {}
    for path in swift_files(widgets_root):
        rel = rel_path(path, repo_root)
        text = path.read_text(encoding="utf-8")
        widget_files[rel] = text
        violations.extend(check_widget_source_file(rel, text))

    violations.extend(check_widget_container_backgrounds(widget_files))

    for path in swift_files(app_root, widgets_root, kit_sources):
        rel = rel_path(path, repo_root)
        text = path.read_text(encoding="utf-8")
        violations.extend(check_identifier_ssot(rel, text))

    violations.extend(check_snapshot_codec_and_models(repo_root))
    violations.extend(check_shared_intent_and_pbxproj(repo_root))
    violations.extend(check_independent_background_refresh(repo_root))
    violations.extend(check_airing_widget_contract(repo_root))
    violations.extend(check_airing_pure_clock_and_timer(repo_root))
    violations.extend(check_continue_widget_contract(repo_root))
    violations.extend(check_continue_intents_and_optimistic_reload(repo_root))
    violations.extend(check_interactive_check_control_contract(repo_root))
    violations.extend(check_immediate_widget_commit_policy(repo_root))
    return violations


def main() -> int:
    return format_violations("widgets", run())


if __name__ == "__main__":
    sys.exit(main())
