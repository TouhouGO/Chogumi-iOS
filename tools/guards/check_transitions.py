"""Guards for the unified continuity transition system (T1-T10).

Rules:
- T1: Forbid raw `.navigationTransition(.zoom(` (and `.zoom(sourceID:`) outside
  `Packages/ChogumiKit/Sources/ChogumiUI/TransitionPolicy.swift`.
- T2: Forbid unguarded `AnyNavigationTransition` or `.navigationTransition(.crossFade)`
  without `#available(iOS 27` (or `@available(iOS 27`) in the enclosing guard scope.
- T3: Forbid passing `ChogumiCornerShape`, `ConcentricRectangle`, `Capsule`, or `Circle`
  to `.clipShape(` inside `matchedTransitionSource(... configuration:`.
- T4: Forbid `.matchedGeometryEffect(` directly inside `LazyVStack` / `LazyVGrid` bodies,
  and require every `.matchedGeometryEffect(` call site to be gated by a `reduceMotion` /
  `accessibilityReduceMotion` conditional branch or inline ternary (not merely declared in the file).
- T5: Forbid calling `.matchedTransitionSource(` / `.chogumiZoomSource(` /
  `.chogumiSheetZoomSource(` / `.chogumiCardZoomSource(` AFTER `.subjectPosterContextMenu(` /
  `.subjectCollectionContextMenu(` on the same view chain, and forbid attaching
  `.subjectCollectionContextMenu(` / `.subjectPosterContextMenu(` to a transparent-title
  `.chogumiCardZoomTouchScope(` container or a layout stack enclosing `.chogumiCardZoomPosterAnchor(`.
- T6: Verify `ChogumiImageViewerViewController` keeps `.overFullScreen` (never `.fullScreen`
  and never UIKit `preferredTransition = .zoom`).
- T7: Verify every production `ImageViewerRequest.subjectCover(` / `.portrait(` call passes
  a non-nil `sourceID:` and every `ImageViewerRequest.bbCodeGallery(` call passes a non-nil
  `sourceScope:` so all image viewer surfaces maintain hero continuity.
- T8: Enforce the zero-coupling card-zoom contract: forbid retired push-zoom tokens
  (`chogumiTabZoomSource`, `chogumiZoomDestination`, `ChogumiZoomRoutePolicy`, `.coverExpand`,
  `onOpenSubjectWithSource`, `onOpenMonoWithSource`), forbid `zoomSource` / `sourceID` pollution
  in `AppRouteDestination`, forbid bare circular or tiny (<= 48pt) inline thumbnail zoom sources
  on `.chogumiCardZoomSource(`, and lock `ChogumiPushZoomRegistry` + `TouchDownRecognizer` +
  `chogumiCardZoomSource` / `chogumiPushZoomDestination` invariants in `TransitionPolicy.swift`.
- T9: Forbid retired `modeSwitchTransition` / `modeSwitchScale` / `resolvedModeSwitchScale`
  repo-wide (must use keep-alive stages and zero-scale `inPlaceFadeTransition`).
- T10: Forbid `defocusTargetScale < 1.0` (or shrinking `.progressiveDefocus` `targetScale`)
  and require `.ignoresSafeArea()` chained after `.progressiveDefocus(...)` in `MainShellView.swift`
  so the full-screen shell never shrinks inside bezel margins or clips blur at the top safe area.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

from tools.guards.sources import (
    REPO_ROOT,
    format_violations,
    mask_swift,
    rel_path,
    strip_debug_blocks,
    swift_files,
)

TRANSITION_POLICY_REL = "Packages/ChogumiKit/Sources/ChogumiUI/TransitionPolicy.swift"
IMAGE_VIEWER_REL = "Chogumi/Features/Shared/ChogumiImageViewerController.swift"
MAIN_SHELL_REL = "Chogumi/Shell/MainShellView.swift"
SIDEBAR_CONTAINER_REL = "Chogumi/Shell/SidebarContainerController.swift"
NATIVE_TAB_BAR_REL = "Chogumi/Shell/NativeTabBarController.swift"
APP_ROUTER_REL = "Chogumi/Navigation/AppRouter.swift"
SUBJECT_DETAIL_SCREEN_REL = "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift"
MONO_SCREEN_REL = "Chogumi/Features/Mono/MonoScreen.swift"
ZOOM_DESTINATION_SCREEN_RELS = frozenset({SUBJECT_DETAIL_SCREEN_REL, MONO_SCREEN_REL})

# T1: raw zoom navigation transitions outside TransitionPolicy.swift
RAW_ZOOM_NAV_TRANSITION_RE = re.compile(
    r"\.navigationTransition\s*\(\s*(?:AnyNavigationTransition\s*\(\s*)?"
    r"(?:ZoomNavigationTransition|NavigationTransition)?\.zoom\s*\("
)
RAW_ZOOM_SOURCE_ID_RE = re.compile(
    r"(?:ZoomNavigationTransition|NavigationTransition)?\.zoom\s*\(\s*sourceID\s*:"
)

# T2: iOS 27+ transition APIs requiring iOS 27 availability guard
IOS27_TRANSITION_API_RE = re.compile(
    r"\b(?:AnyNavigationTransition|CrossFadeNavigationTransition)\b"
    r"|\.navigationTransition\s*\(\s*(?:AnyNavigationTransition\s*\(\s*)?\.crossFade\b"
)
IF_AVAILABLE_IOS27_RE = re.compile(
    r"\bif\b[^;{]*#available\s*\([^)]*\biOS\s+27\b"
)
GUARD_AVAILABLE_IOS27_RE = re.compile(
    r"\bguard\b[^;{]*#available\s*\([^)]*\biOS\s+27\b[^;{]*\belse\s*\{"
)
ATTR_AVAILABLE_IOS27_RE = re.compile(
    r"@available\s*\([^)]*\biOS\s+27\b[^)]*\)"
)
DECL_ATTACHMENT_SUFFIX_RE = re.compile(
    r"^(?:\s*(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\))?"
    r"|public|internal|private|fileprivate|open|package|nonisolated|final|indirect"
    r"|static|class|mutating|nonmutating|override|convenience|required|lazy|weak|unowned)\b)*"
    r"\s*(?:struct|class|enum|extension|actor|protocol|func|var|init|subscript)\b"
)

# T3: matchedTransitionSource clipShape constraint
MATCHED_TRANSITION_SOURCE_RE = re.compile(r"\.matchedTransitionSource\s*\(")
CONFIG_LABEL_RE = re.compile(r"\bconfiguration\s*:")
CLIP_SHAPE_CALL_RE = re.compile(r"\.clipShape\s*\(")
FORBIDDEN_CLIP_SHAPE_RE = re.compile(
    r"\b(ChogumiCornerShape|ConcentricRectangle|Capsule|Circle)\b"
    r"|(?<![A-Za-z0-9_])\.(capsule|circle)\b"
)

# T4: matchedGeometryEffect inside LazyVStack / LazyVGrid or missing per-site reduceMotion guard
MATCHED_GEOMETRY_EFFECT_RE = re.compile(r"\.matchedGeometryEffect\s*\(")
REDUCE_MOTION_GUARD_RE = re.compile(r"\b(?:accessibilityReduceMotion|reduceMotion)\b")
REDUCE_MOTION_NEGATED_RE = re.compile(
    r"!\s*(?:accessibilityReduceMotion|reduceMotion)\b"
    r"|\b(?:accessibilityReduceMotion|reduceMotion)\s*==\s*false\b"
    r"|\bfalse\s*==\s*(?:accessibilityReduceMotion|reduceMotion)\b"
)
REDUCE_MOTION_TERNARY_RE = re.compile(
    r"\b(?:accessibilityReduceMotion|reduceMotion)\b[^,)]*\?"
)
GUARD_REDUCE_MOTION_ELSE_RE = re.compile(
    r"\bguard\b[^;{]*(?:!\s*(?:accessibilityReduceMotion|reduceMotion)\b"
    r"|\b(?:accessibilityReduceMotion|reduceMotion)\s*==\s*false\b"
    r"|\bfalse\s*==\s*(?:accessibilityReduceMotion|reduceMotion)\b)[^;{]*\belse\s*\{"
)
IF_KEYWORD_RE = re.compile(r"(?<![`.A-Za-z0-9_])if\b")
ELSE_ONLY_RE = re.compile(r"^\s*else\s*$")
LAZY_CONTAINER_RE = re.compile(r"\b(LazyVStack|LazyVGrid)\b")
CONTENT_CLOSURE_LABEL_RE = re.compile(r"\bcontent\s*:\s*\{")

# T5: zoom source modifier chained AFTER poster/collection or native context menu,
# and poster context menu platter isolation on transparent-title poster cards
POSTER_CONTEXT_MENU_RE = re.compile(
    r"\.(?:subjectPosterContextMenu|subjectCollectionContextMenu|contextMenu)\s*(?:\(|\{)"
)
SUBJECT_POSTER_CONTEXT_MENU_RE = re.compile(
    r"\.(?:subjectPosterContextMenu|subjectCollectionContextMenu)\s*\("
)
CARD_ZOOM_TOUCH_SCOPE_CALL_RE = re.compile(r"\.chogumiCardZoomTouchScope\s*\(")
CARD_ZOOM_POSTER_ANCHOR_CALL_RE = re.compile(r"\.chogumiCardZoomPosterAnchor\s*\(")
LAYOUT_STACK_HEAD_RE = re.compile(r"\b(VStack|HStack|ZStack)\s*(?:\([^)]*\))?\s*$")
CHAIN_MEMBER_RE = re.compile(r"\.\s*([A-Za-z_][A-Za-z0-9_]*)")
LABELED_CLOSURE_RE = re.compile(r"([A-Za-z_][A-Za-z0-9_]*)\s*:\s*\{")
ZOOM_SOURCE_MODIFIERS = frozenset(
    {
        "matchedTransitionSource",
        "chogumiZoomSource",
        "chogumiSheetZoomSource",
        "chogumiCardZoomSource",
        "chogumiCardZoomTouchScope",
        "chogumiCardZoomPosterAnchor",
    }
)

# T6: image viewer presentation style invariant
OVER_FULL_SCREEN_RE = re.compile(
    r"(?<![A-Za-z0-9_])modalPresentationStyle\s*=\s*(?:UIModalPresentationStyle)?\.overFullScreen\b"
)
FORBIDDEN_FULL_SCREEN_RE = re.compile(
    r"(?:UIModalPresentationStyle)?\.fullScreen\b"
)
FORBIDDEN_PREFERRED_ZOOM_RE = re.compile(
    r"(?<![A-Za-z0-9_])preferredTransition\s*=\s*(?:UIViewController\.Transition)?\.zoom\b"
    r"|\bUIViewController\.Transition\.zoom\b"
)
IMAGE_VIEWER_TYPE_RE = re.compile(r"\bChogumiImageViewerViewController\b")
ASSIGN_FULL_SCREEN_RE = re.compile(
    r"(?<![A-Za-z0-9_])modalPresentationStyle\s*=\s*(?:UIModalPresentationStyle)?\.fullScreen\b"
)

# T7: image viewer factory calls must wire hero source continuity (`sourceID:` / `sourceScope:`)
IMAGE_VIEWER_FACTORY_RE = re.compile(
    r"\bImageViewerRequest\s*\.\s*(subjectCover|portrait|bbCodeGallery)\s*\("
)
TOP_LEVEL_LABEL_RE = re.compile(r"([A-Za-z_][A-Za-z0-9_]*)\s*:")

# T8: zero-coupling card-zoom contract
RETIRED_PUSH_ZOOM_RE = re.compile(
    r"\b(chogumiTabZoomSource|chogumiZoomDestination|ChogumiZoomRoutePolicy"
    r"|onOpenSubjectWithSource|onOpenMonoWithSource)\b"
    r"|\.coverExpand\b"
)
APP_ROUTE_DESTINATION_DECL_RE = re.compile(r"\benum\s+AppRouteDestination\b")
ROUTE_CASE_DECL_RE = re.compile(r"(?<![A-Za-z0-9_])case\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(")
ROUTE_ZOOM_POLLUTION_RE = re.compile(
    r"\b(?:zoomSource|sourceID|ChogumiTransitionSourceID)\b"
)
CARD_ZOOM_SOURCE_CALL_RE = re.compile(r"\.(?:chogumiCardZoomSource|chogumiCardZoomPosterAnchor)\s*\(")
CARD_ZOOM_SOURCE_ONLY_RE = re.compile(r"\.chogumiCardZoomSource\s*\(")
CARD_ZOOM_TOUCH_PROBE_CALL_RE = re.compile(r"\.(?:chogumiCardZoomSource|chogumiCardZoomTouchScope)\s*\(")
TACTILE_KEY_BUTTON_STYLE_RE = re.compile(r"\bChogumiTactileKeyButtonStyle\b")
TRANSPARENT_TITLE_POSTER_CARD_FILES = frozenset(
    {
        "Chogumi/Features/Profile/UserCollectionsScreen.swift",
        "Chogumi/Features/Progress/ProgressPosterGridView.swift",
        "Chogumi/Features/Search/SearchGlobalResultsStageView.swift",
        "Chogumi/Features/Shared/SSOTFeatureHelpers.swift",
        "Chogumi/Features/Today/TodayToWatchSectionView.swift",
        "Chogumi/Features/Today/TodayScheduleTimelineView.swift",
        "Chogumi/Features/Today/TodayShelvesView.swift",
    }
)
BUTTON_CALL_RE = re.compile(r"\bButton\b")
CARD_ZOOM_SOURCE_DEFAULT_BG_RE = re.compile(
    r"\bfunc\s+chogumiCardZoomSource\s*\([^)]*\bbackground\s*:\s*Color\??\s*=\s*([^,)\n]+)"
)
NAVIGATION_CONTAINER_BG_RE = re.compile(
    r"\.containerBackground\s*\([^)]*,\s*for\s*:\s*(?:ContainerBackgroundPlacement)?\.navigation\s*\)"
)
FORBIDDEN_CARD_ZOOM_HEADS = frozenset({"Circle", "Capsule", "ChogumiAvatarImage"})
FORBIDDEN_CARD_ZOOM_RADIUS_RE = re.compile(
    r"/\s*2(?:\.0+)?\b"
    r"|\*\s*0\.5\b"
    r"|\b0\.5\s*\*"
    r"|\b(?:Circle|Capsule)\b"
    r"|(?<![A-Za-z0-9_])\.(?:circle|capsule)\b"
    r"|\bavatar[A-Za-z0-9_]*\b"
)
TINY_CARD_DIMENSION_MAX_PT = 48.0
EXPECTED_CARD_ZOOM_FILES: dict[str, tuple[tuple[str, str], ...]] = {
    "Chogumi/Features/Today/TodayToWatchSectionView.swift": (
        (r"\.chogumiCardZoomPosterAnchor\s*\(", "`.chogumiCardZoomPosterAnchor(...)` on `TodayToWatchCardView` poster"),
        (r"\.chogumiCardZoomTouchScope\s*\(", "`.chogumiCardZoomTouchScope(...)` on `TodayToWatchCardView` button"),
        (r'"today\.toWatch"', 'surface `"today.toWatch"`'),
    ),
    "Chogumi/Features/Today/TodayScheduleTimelineView.swift": (
        (r"\.chogumiCardZoomPosterAnchor\s*\(", "`.chogumiCardZoomPosterAnchor(...)` on `SchedulePosterCardView` poster"),
        (r"\.chogumiCardZoomTouchScope\s*\(", "`.chogumiCardZoomTouchScope(...)` on `SchedulePosterCardView` button"),
        (r'"today\.schedule\.', 'surface `"today.schedule.*"`'),
    ),
    "Chogumi/Features/Today/TodayContinueSectionView.swift": (
        (r"\.chogumiCardZoomSource\s*\(", "`.chogumiCardZoomSource(...)` on `TodayContinueRowView` outer elevated card"),
        (r'"today\.continue"', 'surface `"today.continue"`'),
        (r"\bbackground\s*:\s*ChogumiColors\.elevated\b", "`background: ChogumiColors.elevated` on `TodayContinueRowView`"),
        (r"\bChogumiPushZoomRegistry\.shared\.clearTouchDown\s*\(", "`ChogumiPushZoomRegistry.shared.clearTouchDown()` on inline progress actions"),
    ),
    "Chogumi/Features/Today/TodayShelvesView.swift": (
        (r"\.chogumiCardZoomPosterAnchor\s*\(", "`.chogumiCardZoomPosterAnchor(...)` on shelf poster cards"),
        (r"\.chogumiCardZoomTouchScope\s*\(", "`.chogumiCardZoomTouchScope(...)` on shelf card buttons"),
        (r'"today\.alsoDoing"', 'surface `"today.alsoDoing"` on `TodayDoingMiniCardView`'),
        (r'"today\.friends"', 'surface `"today.friends"` on `TodayFriendSubjectCardView`'),
    ),
    "Chogumi/Features/Progress/EditorialProgressCardView.swift": (
        (r"\.chogumiCardZoomSource\s*\(", "`.chogumiCardZoomSource(...)` on `EditorialProgressCardView`"),
    ),
    "Chogumi/Features/Progress/ProgressPosterGridView.swift": (
        (r"\.chogumiCardZoomPosterAnchor\s*\(", "`.chogumiCardZoomPosterAnchor(...)` on `ProgressPosterGridCellView`"),
        (r"\.chogumiCardZoomTouchScope\s*\(", "`.chogumiCardZoomTouchScope(...)` on `ProgressPosterGridCellView`"),
    ),
    "Chogumi/Features/Calendar/CalendarSectionsView.swift": (
        (r"\.chogumiCardZoomSource\s*\(", "`.chogumiCardZoomSource(...)` on `CalendarPosterTileButton`"),
    ),
    "Chogumi/Features/Explore/ExploreCinemaHeroView.swift": (
        (r"\.chogumiCardZoomSource\s*\(", "`.chogumiCardZoomSource(...)` on `ExploreCinemaHeroView`"),
    ),
    "Chogumi/Features/Explore/ExploreWorksShelfViews.swift": (
        (r"\.chogumiCardZoomSource\s*\(", "`.chogumiCardZoomSource(...)` on Explore work cards"),
        (r"\.chogumiCardZoomPosterAnchor\s*\(", "`.chogumiCardZoomPosterAnchor(...)` on Explore transparent-footer posters"),
        (r"\.chogumiCardZoomTouchScope\s*\(", "`.chogumiCardZoomTouchScope(...)` on Explore transparent-footer poster cards"),
    ),
    "Chogumi/Features/Search/SearchGlobalResultsStageView.swift": (
        (r"\.chogumiCardZoomPosterAnchor\s*\(", "`.chogumiCardZoomPosterAnchor(...)` on `SearchSubjectGridCell`"),
        (r"\.chogumiCardZoomTouchScope\s*\(", "`.chogumiCardZoomTouchScope(...)` on `SearchSubjectGridCell`"),
    ),
    "Chogumi/Features/Profile/UserCollectionsScreen.swift": (
        (r"\.chogumiCardZoomPosterAnchor\s*\(", "`.chogumiCardZoomPosterAnchor(...)` on `UserCollectionsScreen` poster"),
        (r"\.chogumiCardZoomTouchScope\s*\(", "`.chogumiCardZoomTouchScope(...)` on `UserCollectionsScreen` card"),
    ),
    "Chogumi/Features/SubjectDetail/SubjectOverviewRailsView.swift": (
        (r"\.chogumiCardZoomSource\s*\(", "`.chogumiCardZoomSource(...)` on `SubjectOverviewRailsView` cards"),
    ),
    "Chogumi/Features/Shared/SSOTFeatureHelpers.swift": (
        (r"\.chogumiCardZoomPosterAnchor\s*\(", "`.chogumiCardZoomPosterAnchor(...)` on `SubjectPosterBadgeCard`"),
        (r"\.chogumiCardZoomTouchScope\s*\(", "`.chogumiCardZoomTouchScope(...)` on `SubjectPosterBadgeCard`"),
    ),
    "Packages/ChogumiKit/Sources/ChogumiUI/PersonGridItem.swift": (
        (r"\.chogumiCardZoomSource\s*\(", "`.chogumiCardZoomSource(...)` on `ChogumiPersonGridItem`"),
    ),
}
TOUCH_DOWN_CLASS_RE = re.compile(r"\bclass\s+TouchDownRecognizer\b")
CANCEL_TOUCHES_FALSE_RE = re.compile(r"\bcancelsTouchesInView\s*=\s*false\b")
DELAY_BEGAN_FALSE_RE = re.compile(r"\bdelaysTouchesBegan\s*=\s*false\b")
DELAY_ENDED_FALSE_RE = re.compile(r"\bdelaysTouchesEnded\s*=\s*false\b")
STATE_FAILED_RE = re.compile(r"\bstate\s*=\s*(?:UIGestureRecognizer\.State)?\.failed\b")

# T9: repo-wide ban on retired scale mode-switch transition helpers
MODE_SWITCH_TRANSITION_RE = re.compile(
    r"\b(modeSwitchTransition|modeSwitchScale|resolvedModeSwitchScale)\b"
)

# T10: MainShellView zero-scale defocus (`defocusTargetScale >= 1.0`) + post-defocus `.ignoresSafeArea()`
DEFOCUS_TARGET_SCALE_DECL_RE = re.compile(
    r"\bdefocusTargetScale\b\s*(?::\s*[A-Za-z0-9_.]+\s*)?=\s*([+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+))"
)
PROGRESSIVE_DEFOCUS_CALL_RE = re.compile(r"\.progressiveDefocus\s*\(")
NUMERIC_LITERAL_RE = re.compile(r"^[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$")
KEYBOARD_ONLY_SAFE_AREA_RE = re.compile(r"^\s*(?:SafeAreaRegions)?\.keyboard(?:\s*,|\s*$)")
NON_TOP_EDGES_ONLY_RE = re.compile(r"\bedges\s*:")


def _line_no(text: str, pos: int) -> int:
    return text.count("\n", 0, pos) + 1


def _find_matching(text: str, open_idx: int, open_ch: str, close_ch: str) -> int | None:
    if open_idx >= len(text) or text[open_idx] != open_ch:
        return None
    depth = 0
    for i in range(open_idx, len(text)):
        ch = text[i]
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return i
    return None


def _collect_brace_blocks(masked: str) -> list[tuple[int, int]]:
    stack: list[int] = []
    blocks: list[tuple[int, int]] = []
    for i, ch in enumerate(masked):
        if ch == "{":
            stack.append(i)
        elif ch == "}" and stack:
            blocks.append((stack.pop(), i))
    blocks.sort(key=lambda pair: pair[0])
    return blocks


def _skip_ws(text: str, idx: int) -> int:
    n = len(text)
    while idx < n and text[idx].isspace():
        idx += 1
    return idx


def _enclosing_blocks(blocks: list[tuple[int, int]], pos: int) -> list[tuple[int, int]]:
    return [pair for pair in blocks if pair[0] < pos < pair[1]]


def _is_guarded_by_ios27_availability(
    masked: str, blocks: list[tuple[int, int]], pos: int
) -> bool:
    enclosing = _enclosing_blocks(blocks, pos)
    for open_idx, close_idx in enclosing:
        # 1. Inspect header immediately preceding this `{` back to previous `{`, `}`, or `;`.
        header_start = open_idx - 1
        while header_start >= 0 and masked[header_start] not in "{};":
            header_start -= 1
        header = masked[header_start + 1 : open_idx]

        # Check `if #available(iOS 27..., *) {` (not followed by an `else` before `{`).
        for if_match in IF_AVAILABLE_IOS27_RE.finditer(header):
            trailing = header[if_match.end() :]
            if not re.search(r"\belse\b", trailing):
                return True

        # Check `@available(iOS 27..., *)` attached directly to this declaration header.
        for attr_match in ATTR_AVAILABLE_IOS27_RE.finditer(header):
            suffix = header[attr_match.end() :]
            if DECL_ATTACHMENT_SUFFIX_RE.match(suffix):
                return True

        # 2. Check `guard #available(iOS 27..., *) else { ... }` at direct depth before `pos`.
        segment_start = open_idx + 1
        segment = masked[segment_start:pos]
        for guard_match in GUARD_AVAILABLE_IOS27_RE.finditer(segment):
            abs_start = segment_start + guard_match.start()
            guard_enclosing = _enclosing_blocks(blocks, abs_start)
            if not guard_enclosing or guard_enclosing[-1] != (open_idx, close_idx):
                continue
            else_open = segment_start + guard_match.end() - 1
            else_close = _find_matching(masked, else_open, "{", "}")
            if else_close is not None and else_close < pos:
                return True

    return False


def check_t1_raw_zoom_transitions(rel: str, masked: str) -> list[str]:
    if rel == TRANSITION_POLICY_REL:
        return []
    violations: list[str] = []
    seen_lines: set[int] = set()
    for pattern in (RAW_ZOOM_NAV_TRANSITION_RE, RAW_ZOOM_SOURCE_ID_RE):
        for match in pattern.finditer(masked):
            line = _line_no(masked, match.start())
            if line in seen_lines:
                continue
            seen_lines.add(line)
            violations.append(
                f"{rel}:{line}: [T1] forbidden raw `.navigationTransition(.zoom(...))` outside "
                f"`{TRANSITION_POLICY_REL}`; use `chogumiAnchoredSheetTransition`"
            )
    return violations


def check_t2_ios27_availability(
    rel: str, masked: str, blocks: list[tuple[int, int]]
) -> list[str]:
    violations: list[str] = []
    for match in IOS27_TRANSITION_API_RE.finditer(masked):
        if _is_guarded_by_ios27_availability(masked, blocks, match.start()):
            continue
        line = _line_no(masked, match.start())
        token = match.group(0).strip()
        violations.append(
            f"{rel}:{line}: [T2] unguarded iOS 27+ transition API `{token}`; "
            "must be enclosed in `#available(iOS 27...` or `@available(iOS 27...` for iOS 26.0 deployment target"
        )
    return violations


def check_t3_matched_source_clip_shape(rel: str, masked: str) -> list[str]:
    violations: list[str] = []
    for match in MATCHED_TRANSITION_SOURCE_RE.finditer(masked):
        open_paren = match.end() - 1
        close_paren = _find_matching(masked, open_paren, "(", ")")
        if close_paren is None:
            continue

        config_spans: list[tuple[int, int]] = []
        args_text = masked[open_paren + 1 : close_paren]
        cfg_match = CONFIG_LABEL_RE.search(args_text)
        if cfg_match is not None:
            config_spans.append((open_paren + 1 + cfg_match.end(), close_paren))

        after_paren = _skip_ws(masked, close_paren + 1)
        if after_paren < len(masked) and masked[after_paren] == "{":
            close_brace = _find_matching(masked, after_paren, "{", "}")
            if close_brace is not None:
                config_spans.append((after_paren, close_brace + 1))

        for span_start, span_end in config_spans:
            config_body = masked[span_start:span_end]
            for clip_match in CLIP_SHAPE_CALL_RE.finditer(config_body):
                clip_open = span_start + clip_match.end() - 1
                clip_close = _find_matching(masked, clip_open, "(", ")")
                if clip_close is None:
                    continue
                clip_args = masked[clip_open + 1 : clip_close]
                bad_shape = FORBIDDEN_CLIP_SHAPE_RE.search(clip_args)
                if bad_shape is not None:
                    shape_name = bad_shape.group(0)
                    line = _line_no(masked, clip_open + 1 + bad_shape.start())
                    violations.append(
                        f"{rel}:{line}: [T3] forbidden `{shape_name}` in `matchedTransitionSource` `.clipShape(...)`; "
                        "iOS 26 SDK strictly requires `RoundedRectangle(cornerRadius:style: .continuous)`"
                    )
    return violations


def _block_header(masked: str, open_idx: int) -> tuple[int, str]:
    header_start = open_idx - 1
    while header_start >= 0 and masked[header_start] not in "{};":
        header_start -= 1
    return header_start, masked[header_start + 1 : open_idx]


def _is_guarded_by_reduce_motion(
    masked: str,
    blocks: list[tuple[int, int]],
    block_by_close: dict[int, int],
    mge_match: re.Match[str],
) -> bool:
    # 1. Inline ternary conditional inside `.matchedGeometryEffect(...)` arguments
    #    (e.g. `id: reduceMotion ? "unique-\(idx)" : "shared"`).
    open_paren = mge_match.end() - 1
    close_paren = _find_matching(masked, open_paren, "(", ")")
    if close_paren is not None:
        args_text = masked[open_paren + 1 : close_paren]
        if REDUCE_MOTION_TERNARY_RE.search(args_text):
            return True

    pos = mge_match.start()
    for open_idx, close_idx in _enclosing_blocks(blocks, pos):
        header_start, header = _block_header(masked, open_idx)

        # 2a. Enclosing `if !reduceMotion { ... }` (or `else if !reduceMotion { ... }`).
        if_matches = list(IF_KEYWORD_RE.finditer(header))
        if if_matches:
            cond = header[if_matches[-1].end() :]
            if (
                not re.search(r"\belse\b", cond)
                and REDUCE_MOTION_NEGATED_RE.search(cond)
                and "||" not in cond
            ):
                return True

        # 2b. Enclosing `else { ... }` paired with a positive `if reduceMotion { ... }`.
        if ELSE_ONLY_RE.match(header) and header_start >= 0 and masked[header_start] == "}":
            if_open = block_by_close.get(header_start)
            if if_open is not None:
                _, if_header = _block_header(masked, if_open)
                prev_ifs = list(IF_KEYWORD_RE.finditer(if_header))
                if prev_ifs:
                    cond = if_header[prev_ifs[-1].end() :]
                    if (
                        REDUCE_MOTION_GUARD_RE.search(cond)
                        and not REDUCE_MOTION_NEGATED_RE.search(cond)
                        and "&&" not in cond
                        and "," not in cond
                    ):
                        return True

        # 2c. Preceding `guard !reduceMotion else { ... }` at direct depth in this block.
        segment_start = open_idx + 1
        segment = masked[segment_start:pos]
        for guard_match in GUARD_REDUCE_MOTION_ELSE_RE.finditer(segment):
            if "||" in guard_match.group(0):
                continue
            abs_start = segment_start + guard_match.start()
            guard_enclosing = _enclosing_blocks(blocks, abs_start)
            if not guard_enclosing or guard_enclosing[-1] != (open_idx, close_idx):
                continue
            else_open = segment_start + guard_match.end() - 1
            else_close = _find_matching(masked, else_open, "{", "}")
            if else_close is not None and else_close < pos:
                return True

    return False


def check_t4_matched_geometry_effect(
    rel: str,
    masked: str,
    blocks: list[tuple[int, int]] | None = None,
) -> list[str]:
    matches = list(MATCHED_GEOMETRY_EFFECT_RE.finditer(masked))
    if not matches:
        return []

    if blocks is None:
        blocks = _collect_brace_blocks(masked)
    block_by_close = {close_idx: open_idx for open_idx, close_idx in blocks}

    violations: list[str] = []

    for mge_match in matches:
        if not _is_guarded_by_reduce_motion(masked, blocks, block_by_close, mge_match):
            line = _line_no(masked, mge_match.start())
            violations.append(
                f"{rel}:{line}: [T4] `.matchedGeometryEffect(` is not gated by a `reduceMotion` / "
                "`accessibilityReduceMotion` branch or conditional ID; under Reduce Motion geometry "
                "must crossfade without sliding"
            )

    lazy_bodies: list[tuple[int, int, str]] = []
    for lazy_match in LAZY_CONTAINER_RE.finditer(masked):
        container_name = lazy_match.group(1)
        cursor = _skip_ws(masked, lazy_match.end())
        if cursor < len(masked) and masked[cursor] == "(":
            close_paren = _find_matching(masked, cursor, "(", ")")
            if close_paren is None:
                continue
            args_text = masked[cursor + 1 : close_paren]
            for content_match in CONTENT_CLOSURE_LABEL_RE.finditer(args_text):
                brace_open = cursor + 1 + content_match.end() - 1
                brace_close = _find_matching(masked, brace_open, "{", "}")
                if brace_close is not None:
                    lazy_bodies.append((brace_open, brace_close, container_name))
            cursor = _skip_ws(masked, close_paren + 1)

        if cursor < len(masked) and masked[cursor] == "{":
            brace_close = _find_matching(masked, cursor, "{", "}")
            if brace_close is not None:
                lazy_bodies.append((cursor, brace_close, container_name))

    for mge_match in matches:
        pos = mge_match.start()
        for body_open, body_close, container_name in lazy_bodies:
            if body_open < pos < body_close:
                line = _line_no(masked, pos)
                violations.append(
                    f"{rel}:{line}: [T4] forbidden `.matchedGeometryEffect(` inside `{container_name}` body; "
                    "lazy container cell reuse breaks geometry continuity"
                )
                break

    return violations


def _consume_trailing_closures(masked: str, idx: int) -> int:
    n = len(masked)
    cursor = idx
    while True:
        ws_end = _skip_ws(masked, cursor)
        if ws_end < n and masked[ws_end] == "{":
            close_brace = _find_matching(masked, ws_end, "{", "}")
            if close_brace is None:
                return cursor
            cursor = close_brace + 1
            continue
        labeled = LABELED_CLOSURE_RE.match(masked, ws_end)
        if labeled is not None:
            open_brace = labeled.end() - 1
            close_brace = _find_matching(masked, open_brace, "{", "}")
            if close_brace is None:
                return cursor
            cursor = close_brace + 1
            continue
        return cursor


def check_t5_zoom_source_after_context_menu(rel: str, masked: str) -> list[str]:
    violations: list[str] = []
    n = len(masked)
    for cm_match in POSTER_CONTEXT_MENU_RE.finditer(masked):
        opener = cm_match.end() - 1
        if masked[opener] == "(":
            close_paren = _find_matching(masked, opener, "(", ")")
            if close_paren is None:
                continue
            cursor = _consume_trailing_closures(masked, close_paren + 1)
        else:
            close_brace = _find_matching(masked, opener, "{", "}")
            if close_brace is None:
                continue
            cursor = _consume_trailing_closures(masked, close_brace + 1)

        while True:
            cursor = _skip_ws(masked, cursor)
            if cursor >= n or masked[cursor] != ".":
                break
            member = CHAIN_MEMBER_RE.match(masked, cursor)
            if member is None:
                break
            member_name = member.group(1)
            after_name = _skip_ws(masked, member.end())

            if member_name in ZOOM_SOURCE_MODIFIERS and after_name < n and masked[after_name] == "(":
                line = _line_no(masked, cursor)
                violations.append(
                    f"{rel}:{line}: [T5] forbidden `.{member_name}(` chained AFTER "
                    "`.subjectPosterContextMenu(` / `.subjectCollectionContextMenu(` / `.contextMenu`; "
                    "attach the zoom transition source to the inner view before the outer context menu"
                )
                break

            cursor = member.end()
            after_ws = _skip_ws(masked, cursor)
            if after_ws < n and masked[after_ws] == "(":
                call_close = _find_matching(masked, after_ws, "(", ")")
                if call_close is None:
                    break
                cursor = call_close + 1
            cursor = _consume_trailing_closures(masked, cursor)

    return violations


def check_t6_image_viewer_presentation(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_masked = mask_swift(strip_debug_blocks(text))

    if rel == IMAGE_VIEWER_REL:
        if not OVER_FULL_SCREEN_RE.search(prod_masked):
            violations.append(
                f"{rel}: [T6] `ChogumiImageViewerViewController` must keep `modalPresentationStyle = .overFullScreen`"
            )
        for bad in FORBIDDEN_FULL_SCREEN_RE.finditer(prod_masked):
            line = _line_no(prod_masked, bad.start())
            violations.append(
                f"{rel}:{line}: [T6] forbidden `.fullScreen` in `ChogumiImageViewerController.swift`; "
                "must stay `.overFullScreen` so translucent drag-to-dismiss reveals the underlying page"
            )
        for bad_zoom in FORBIDDEN_PREFERRED_ZOOM_RE.finditer(prod_masked):
            line = _line_no(prod_masked, bad_zoom.start())
            violations.append(
                f"{rel}:{line}: [T6] forbidden UIKit `preferredTransition = .zoom` in `ChogumiImageViewerController.swift`; "
                "must use custom `UIViewControllerTransitioningDelegate` over `.overFullScreen`"
            )
    elif IMAGE_VIEWER_TYPE_RE.search(prod_masked):
        for bad in ASSIGN_FULL_SCREEN_RE.finditer(prod_masked):
            line = _line_no(prod_masked, bad.start())
            violations.append(
                f"{rel}:{line}: [T6] forbidden `modalPresentationStyle = .fullScreen` alongside "
                "`ChogumiImageViewerViewController`; must stay `.overFullScreen`"
            )
        for bad_zoom in FORBIDDEN_PREFERRED_ZOOM_RE.finditer(prod_masked):
            line = _line_no(prod_masked, bad_zoom.start())
            violations.append(
                f"{rel}:{line}: [T6] forbidden UIKit `preferredTransition = .zoom` alongside "
                "`ChogumiImageViewerViewController`; must stay `.overFullScreen` with custom hero delegate"
            )

    return violations


def _top_level_arg_value(args_text: str, required_label: str) -> str | None:
    depth_paren = 0
    depth_brace = 0
    depth_bracket = 0
    n = len(args_text)
    i = 0
    expecting_arg = True

    while i < n:
        ch = args_text[i]
        if ch == "(":
            depth_paren += 1
            expecting_arg = False
            i += 1
            continue
        if ch == ")":
            depth_paren = max(0, depth_paren - 1)
            i += 1
            continue
        if ch == "{":
            depth_brace += 1
            expecting_arg = False
            i += 1
            continue
        if ch == "}":
            depth_brace = max(0, depth_brace - 1)
            i += 1
            continue
        if ch == "[":
            depth_bracket += 1
            expecting_arg = False
            i += 1
            continue
        if ch == "]":
            depth_bracket = max(0, depth_bracket - 1)
            i += 1
            continue

        if depth_paren == 0 and depth_brace == 0 and depth_bracket == 0:
            if ch == ",":
                expecting_arg = True
                i += 1
                continue
            if ch.isspace():
                i += 1
                continue
            if expecting_arg:
                match = TOP_LEVEL_LABEL_RE.match(args_text, i)
                if match is not None and match.group(1) == required_label:
                    val_start = match.end()
                    j = val_start
                    p = b = k = 0
                    while j < n:
                        c = args_text[j]
                        if c == "(":
                            p += 1
                        elif c == ")":
                            p = max(0, p - 1)
                        elif c == "{":
                            b += 1
                        elif c == "}":
                            b = max(0, b - 1)
                        elif c == "[":
                            k += 1
                        elif c == "]":
                            k = max(0, k - 1)
                        elif c == "," and p == 0 and b == 0 and k == 0:
                            break
                        j += 1
                    return args_text[val_start:j].strip()
                expecting_arg = False
        i += 1

    return None


def _is_literal_nil(expr: str) -> bool:
    s = expr.strip()
    while len(s) >= 2 and s[0] == "(" and s[-1] == ")":
        close_idx = _find_matching(s, 0, "(", ")")
        if close_idx != len(s) - 1:
            break
        s = s[1:-1].strip()
    return s == "nil"


def check_t7_image_viewer_request_source_wiring(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_masked = mask_swift(strip_debug_blocks(text))

    for match in IMAGE_VIEWER_FACTORY_RE.finditer(prod_masked):
        factory_name = match.group(1)
        open_paren = match.end() - 1
        close_paren = _find_matching(prod_masked, open_paren, "(", ")")
        if close_paren is None:
            continue
        args_text = prod_masked[open_paren + 1 : close_paren]
        required_label = "sourceScope" if factory_name == "bbCodeGallery" else "sourceID"
        arg_value = _top_level_arg_value(args_text, required_label)
        if arg_value is None:
            line = _line_no(prod_masked, match.start())
            violations.append(
                f"{rel}:{line}: [T7] `ImageViewerRequest.{factory_name}(...)` must pass `{required_label}:` "
                "and attach `.chogumiImageViewerSource(...)` so hero zoom and drag-back stay wired"
            )
        elif _is_literal_nil(arg_value):
            line = _line_no(prod_masked, match.start())
            violations.append(
                f"{rel}:{line}: [T7] `ImageViewerRequest.{factory_name}(...)` must not pass literal "
                f"`{required_label}: nil`; wire a non-nil source anchor via `.chogumiImageViewerSource(...)`"
            )

    return violations


def _skip_ws_back(text: str, idx: int) -> int:
    while idx > 0 and text[idx - 1].isspace():
        idx -= 1
    return idx


def _find_matching_back(text: str, close_idx: int, open_ch: str, close_ch: str) -> int | None:
    if close_idx < 0 or close_idx >= len(text) or text[close_idx] != close_ch:
        return None
    depth = 0
    for i in range(close_idx, -1, -1):
        ch = text[i]
        if ch == close_ch:
            depth += 1
        elif ch == open_ch:
            depth -= 1
            if depth == 0:
                return i
    return None


def _read_ident_back(text: str, end_idx: int) -> tuple[str, int] | None:
    i = end_idx
    while i > 0 and (text[i - 1].isalnum() or text[i - 1] == "_"):
        i -= 1
    if i == end_idx or text[i].isdigit():
        return None
    return text[i:end_idx], i


def _unwrap_parens(expr: str) -> str:
    s = expr.strip()
    while len(s) >= 2 and s[0] == "(" and s[-1] == ")":
        close_idx = _find_matching(s, 0, "(", ")")
        if close_idx != len(s) - 1:
            break
        s = s[1:-1].strip()
    return s


def _extract_receiver_chain_with_span(
    masked: str, dot_pos: int
) -> tuple[str | None, str, list[tuple[str, str]], int | None]:
    cursor = dot_pos
    head_ident: str | None = None
    head_args = ""
    head_start: int | None = None
    modifiers: list[tuple[str, str]] = []

    while True:
        cursor = _skip_ws_back(masked, cursor)
        while cursor > 0 and masked[cursor - 1] == "}":
            open_brace = _find_matching_back(masked, cursor - 1, "{", "}")
            if open_brace is None:
                return head_ident, head_args, modifiers, head_start
            cursor = _skip_ws_back(masked, open_brace)
            if cursor > 0 and masked[cursor - 1] == ":":
                lbl = _read_ident_back(masked, _skip_ws_back(masked, cursor - 1))
                if lbl is not None:
                    before_lbl = _skip_ws_back(masked, lbl[1])
                    if before_lbl > 0 and masked[before_lbl - 1] == "}":
                        cursor = before_lbl
                        continue
            if cursor > 0 and masked[cursor - 1] == "}":
                continue
            break

        call_args = ""
        cursor = _skip_ws_back(masked, cursor)
        if cursor > 0 and masked[cursor - 1] == ")":
            open_paren = _find_matching_back(masked, cursor - 1, "(", ")")
            if open_paren is None:
                break
            call_args = masked[open_paren + 1 : cursor - 1]
            cursor = _skip_ws_back(masked, open_paren)

        ident_info = _read_ident_back(masked, cursor)
        if ident_info is None:
            break
        ident_name, ident_start = ident_info
        before_ident = _skip_ws_back(masked, ident_start)
        if before_ident > 0 and masked[before_ident - 1] == ".":
            modifiers.append((ident_name, call_args))
            cursor = before_ident - 1
            continue
        head_ident = ident_name
        head_args = call_args
        head_start = ident_start
        break

    return head_ident, head_args, modifiers, head_start


def _extract_receiver_chain(
    masked: str, dot_pos: int
) -> tuple[str | None, str, list[tuple[str, str]]]:
    head_ident, head_args, modifiers, _ = _extract_receiver_chain_with_span(masked, dot_pos)
    return head_ident, head_args, modifiers


def check_t5_transparent_title_context_menu_isolation(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_masked = mask_swift(strip_debug_blocks(text))

    for cm_match in SUBJECT_POSTER_CONTEXT_MENU_RE.finditer(prod_masked):
        cm_pos = cm_match.start()
        cm_line = _line_no(prod_masked, cm_pos)
        _, _, modifiers, head_start = _extract_receiver_chain_with_span(prod_masked, cm_pos)
        modifier_names = {name for name, _ in modifiers}

        if "chogumiCardZoomTouchScope" in modifier_names:
            violations.append(
                f"{rel}:{cm_line}: [T5] forbidden `.subjectCollectionContextMenu(` / `.subjectPosterContextMenu(` "
                "chained on the same view as `.chogumiCardZoomTouchScope(`; attach the context menu strictly "
                "to the inner opaque `SubjectPoster` button so transparent title regions never enter the lifted platter"
            )
            continue

        if head_start is None:
            continue

        receiver_slice = prod_masked[head_start:cm_pos]
        if CARD_ZOOM_TOUCH_SCOPE_CALL_RE.search(receiver_slice):
            violations.append(
                f"{rel}:{cm_line}: [T5] forbidden `.subjectCollectionContextMenu(` / `.subjectPosterContextMenu(` "
                "wrapping a container with `.chogumiCardZoomTouchScope(`; move the context menu onto the inner "
                "opaque `SubjectPoster` button to avoid transparent platter shadow bleed"
            )
            continue

        anchor_matches = list(CARD_ZOOM_POSTER_ANCHOR_CALL_RE.finditer(receiver_slice))
        if not anchor_matches:
            continue

        receiver_blocks = _collect_brace_blocks(receiver_slice)
        for anchor_match in anchor_matches:
            enclosing = _enclosing_blocks(receiver_blocks, anchor_match.start())
            enclosing_stack: str | None = None
            for open_idx, _ in enclosing:
                _, header = _block_header(receiver_slice, open_idx)
                stack_match = LAYOUT_STACK_HEAD_RE.search(header)
                if stack_match is not None:
                    enclosing_stack = stack_match.group(1)
                    break
            if enclosing_stack is not None:
                violations.append(
                    f"{rel}:{cm_line}: [T5] forbidden `.subjectCollectionContextMenu(` / `.subjectPosterContextMenu(` "
                    f"wrapping `{enclosing_stack}` around `.chogumiCardZoomPosterAnchor(`; scope the context menu "
                    "to the opaque `SubjectPoster` button so unbacked title siblings stay outside the lifted platter"
                )
                break

    return violations


def check_t8_card_zoom_contract(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_masked = mask_swift(strip_debug_blocks(text))

    # 1. Forbid retired push-zoom symbols and *WithSource closure pollution.
    for match in RETIRED_PUSH_ZOOM_RE.finditer(prod_masked):
        token = match.group(0)
        line = _line_no(prod_masked, match.start())
        violations.append(
            f"{rel}:{line}: [T8] forbidden retired or polluting push-zoom token `{token}`; "
            "use zero-coupling `ChogumiPushZoomRegistry` + `.chogumiCardZoomSource(...)` "
            "without polluting `AppRouteDestination` or `*NavigationActions`"
        )

    # 2. Forbid `zoomSource` / `sourceID` / `ChogumiTransitionSourceID` inside `enum AppRouteDestination`.
    for enum_match in APP_ROUTE_DESTINATION_DECL_RE.finditer(prod_masked):
        cursor = _skip_ws(prod_masked, enum_match.end())
        while cursor < len(prod_masked) and prod_masked[cursor] != "{":
            cursor += 1
        if cursor >= len(prod_masked):
            continue
        close_brace = _find_matching(prod_masked, cursor, "{", "}")
        if close_brace is None:
            continue
        enum_body = prod_masked[cursor + 1 : close_brace]
        for case_match in ROUTE_CASE_DECL_RE.finditer(enum_body):
            open_paren = cursor + 1 + case_match.end() - 1
            close_paren = _find_matching(prod_masked, open_paren, "(", ")")
            if close_paren is None or close_paren > close_brace:
                continue
            case_args = prod_masked[open_paren + 1 : close_paren]
            bad_param = ROUTE_ZOOM_POLLUTION_RE.search(case_args)
            if bad_param is not None:
                line = _line_no(prod_masked, open_paren + 1 + bad_param.start())
                violations.append(
                    f"{rel}:{line}: [T8] forbidden `{bad_param.group(0)}` in "
                    f"`AppRouteDestination.{case_match.group(1)}`; route enum cases must stay 100% "
                    "free of UI transition source payloads"
                )

    # 3. Enforce discrete card geometry on every `.chogumiCardZoomSource(...)` call site.
    for call_match in CARD_ZOOM_SOURCE_CALL_RE.finditer(prod_masked):
        call_line = _line_no(prod_masked, call_match.start())
        open_paren = call_match.end() - 1
        close_paren = _find_matching(prod_masked, open_paren, "(", ")")
        if close_paren is None:
            continue
        args_text = prod_masked[open_paren + 1 : close_paren]

        radius_arg = _top_level_arg_value(args_text, "cornerRadius")
        if radius_arg is None:
            violations.append(
                f"{rel}:{call_line}: [T8] `.chogumiCardZoomSource(...)` must pass explicit `cornerRadius:` "
                "for continuous `RoundedRectangle` card clipping"
            )
        else:
            unwrapped_radius = _unwrap_parens(radius_arg)
            if NUMERIC_LITERAL_RE.match(unwrapped_radius) and float(unwrapped_radius) <= 0:
                violations.append(
                    f"{rel}:{call_line}: [T8] `.chogumiCardZoomSource(...)` `cornerRadius` must be > 0 "
                    f"(got {unwrapped_radius})"
                )
            elif FORBIDDEN_CARD_ZOOM_RADIUS_RE.search(unwrapped_radius):
                violations.append(
                    f"{rel}:{call_line}: [T8] forbidden circular or avatar-derived `cornerRadius: {unwrapped_radius}` "
                    "in `.chogumiCardZoomSource(...)`; attach zoom source to the discrete rectangular card container"
                )

        head_ident, head_args, chain_mods = _extract_receiver_chain(prod_masked, call_match.start())
        chain_names = [name for name, _ in chain_mods]
        if head_ident is not None:
            chain_names.append(head_ident)

        bad_head = next((n for n in chain_names if n in FORBIDDEN_CARD_ZOOM_HEADS), None)
        if bad_head is not None:
            violations.append(
                f"{rel}:{call_line}: [T8] forbidden `.chogumiCardZoomSource(...)` directly on `{bad_head}`; "
                "never attach push card-zoom onto bare circular avatars (attach to the outer card `VStack` instead)"
            )

        all_arg_groups: list[tuple[str, str]] = list(chain_mods)
        if head_ident is not None and head_args:
            all_arg_groups.append((head_ident, head_args))

        for mod_name, mod_args in all_arg_groups:
            if mod_name == "clipShape" and FORBIDDEN_CLIP_SHAPE_RE.search(mod_args):
                bad_shape = FORBIDDEN_CLIP_SHAPE_RE.search(mod_args)
                shape_token = bad_shape.group(0) if bad_shape else mod_args.strip()
                violations.append(
                    f"{rel}:{call_line}: [T8] forbidden `.chogumiCardZoomSource(...)` on view clipped to "
                    f"`{shape_token}` unless `RoundedRectangle`; circular/capsule sources cause pop squeeze"
                )
                break
            if mod_name in ("frame", head_ident):
                for dim_label in ("width", "height", "size"):
                    dim_val = _top_level_arg_value(mod_args, dim_label)
                    if dim_val is None:
                        continue
                    unwrapped_dim = _unwrap_parens(dim_val)
                    if NUMERIC_LITERAL_RE.match(unwrapped_dim) and float(unwrapped_dim) <= TINY_CARD_DIMENSION_MAX_PT:
                        violations.append(
                            f"{rel}:{call_line}: [T8] forbidden `.chogumiCardZoomSource(...)` on tiny inline "
                            f"thumbnail (`{dim_label}: {unwrapped_dim}` <= {int(TINY_CARD_DIMENSION_MAX_PT)}pt); "
                            "reserve push zoom strictly for discrete vertical/card containers"
                        )
                        break

    # 4. Forbid touch-probe zoom modifiers (`chogumiCardZoomSource` / `chogumiCardZoomTouchScope`) inside `Button` label closures.
    button_label_ranges: list[tuple[int, int]] = []
    n = len(prod_masked)
    for btn_match in BUTTON_CALL_RE.finditer(prod_masked):
        cursor = _skip_ws(prod_masked, btn_match.end())
        if cursor >= n:
            continue
        if prod_masked[cursor] == "(":
            close_paren = _find_matching(prod_masked, cursor, "(", ")")
            if close_paren is None:
                continue
            after_paren = _skip_ws(prod_masked, close_paren + 1)
            if after_paren < n and prod_masked[after_paren] == "{":
                close_brace = _find_matching(prod_masked, after_paren, "{", "}")
                if close_brace is not None:
                    # `Button(action: ...) { label }` or `Button(role: ...) { action } label: { label }`
                    after_first = _skip_ws(prod_masked, close_brace + 1)
                    labeled = LABELED_CLOSURE_RE.match(prod_masked, after_first)
                    if labeled is not None and labeled.group(1) == "label":
                        lbl_open = labeled.end() - 1
                        lbl_close = _find_matching(prod_masked, lbl_open, "{", "}")
                        if lbl_close is not None:
                            button_label_ranges.append((lbl_open, lbl_close))
                    else:
                        button_label_ranges.append((after_paren, close_brace))
        elif prod_masked[cursor] == "{":
            # `Button { action } label: { label }`
            action_close = _find_matching(prod_masked, cursor, "{", "}")
            if action_close is None:
                continue
            after_action = _skip_ws(prod_masked, action_close + 1)
            labeled = LABELED_CLOSURE_RE.match(prod_masked, after_action)
            if labeled is not None and labeled.group(1) == "label":
                lbl_open = labeled.end() - 1
                lbl_close = _find_matching(prod_masked, lbl_open, "{", "}")
                if lbl_close is not None:
                    button_label_ranges.append((lbl_open, lbl_close))

    if button_label_ranges:
        for probe_match in CARD_ZOOM_TOUCH_PROBE_CALL_RE.finditer(prod_masked):
            pos = probe_match.start()
            if any(start < pos < end for start, end in button_label_ranges):
                probe_line = _line_no(prod_masked, pos)
                violations.append(
                    f"{rel}:{probe_line}: [T8] forbidden `{probe_match.group(0).strip()}` inside a `Button` label closure; "
                    "attach `chogumiCardZoomSource` / `chogumiCardZoomTouchScope` outside `Button` so `GestureMask.gesture` never suppresses `TouchDownRecognizer`"
                )

    # 5. Verify `TouchDownRecognizer` zero-interference invariants whenever declared.
    for td_match in TOUCH_DOWN_CLASS_RE.finditer(prod_masked):
        td_line = _line_no(prod_masked, td_match.start())
        cursor = td_match.end()
        while cursor < len(prod_masked) and prod_masked[cursor] != "{":
            cursor += 1
        if cursor >= len(prod_masked):
            continue
        close_brace = _find_matching(prod_masked, cursor, "{", "}")
        if close_brace is None:
            continue
        td_body = prod_masked[cursor + 1 : close_brace]
        for required_re, desc in (
            (CANCEL_TOUCHES_FALSE_RE, "cancelsTouchesInView = false"),
            (DELAY_BEGAN_FALSE_RE, "delaysTouchesBegan = false"),
            (DELAY_ENDED_FALSE_RE, "delaysTouchesEnded = false"),
            (STATE_FAILED_RE, "state = .failed"),
        ):
            if not required_re.search(td_body):
                violations.append(
                    f"{rel}:{td_line}: [T8] `TouchDownRecognizer` must set `{desc}` so scroll views, "
                    "wheel pagers, buttons, and context menus remain 100% unaffected"
                )

    # 6. Transparent-title poster card files must use split anchor + touch scope with `.buttonStyle(.plain)`.
    if rel in TRANSPARENT_TITLE_POSTER_CARD_FILES:
        for src_match in CARD_ZOOM_SOURCE_ONLY_RE.finditer(prod_masked):
            line = _line_no(prod_masked, src_match.start())
            violations.append(
                f"{rel}:{line}: [T8] forbidden `.chogumiCardZoomSource(` in transparent-title poster file `{rel}`; "
                "split into inner `.chogumiCardZoomPosterAnchor(...)` on `SubjectPoster` and outer "
                "`.chogumiCardZoomTouchScope(...)`"
            )
        for tactile_match in TACTILE_KEY_BUTTON_STYLE_RE.finditer(prod_masked):
            line = _line_no(prod_masked, tactile_match.start())
            violations.append(
                f"{rel}:{line}: [T8] forbidden `ChogumiTactileKeyButtonStyle` in transparent-title poster file "
                f"`{rel}`; use `.buttonStyle(.plain)` so press scaling never interferes with zoom or context menu lifting"
            )

    return violations


def check_t8_expected_card_zoom_files(rel: str, text: str) -> list[str]:
    required = EXPECTED_CARD_ZOOM_FILES.get(rel)
    if not required:
        return []
    stripped = strip_debug_blocks(text)
    prod_with_strings = mask_swift(stripped, keep_strings=True)
    prod_masked = mask_swift(stripped)
    violations: list[str] = []
    for pattern, label in required:
        if not re.search(pattern, prod_with_strings):
            violations.append(
                f"{rel}: [T8] `{rel}` must wire {label} to keep discrete card zoom seamless across surfaces"
            )
    if rel == "Chogumi/Features/Today/TodayContinueSectionView.swift":
        clear_hits = re.findall(r"\bChogumiPushZoomRegistry\.shared\.clearTouchDown\s*\(", prod_masked)
        if len(clear_hits) < 2:
            violations.append(
                f"{rel}: [T8] `TodayContinueRowView` must call `ChogumiPushZoomRegistry.shared.clearTouchDown()` "
                "inside both `advanceEpisode()` and `markFinished()` so tapping `+1` never arms a stale zoom touch-down"
            )
    elif rel == "Chogumi/Features/Today/TodayShelvesView.swift":
        anchor_hits = re.findall(r"\.chogumiCardZoomPosterAnchor\s*\(", prod_masked)
        scope_hits = re.findall(r"\.chogumiCardZoomTouchScope\s*\(", prod_masked)
        if len(anchor_hits) < 2 or len(scope_hits) < 2:
            violations.append(
                f"{rel}: [T8] `TodayShelvesView.swift` must wire `.chogumiCardZoomPosterAnchor(...)` + "
                "`.chogumiCardZoomTouchScope(...)` on both `TodayDoingMiniCardView` (`today.alsoDoing`) "
                "and `TodayFriendSubjectCardView` (`today.friends`)"
            )
    return violations


def check_t8_zoom_destination_container_background(rel: str, text: str) -> list[str]:
    if rel not in ZOOM_DESTINATION_SCREEN_RELS:
        return []
    prod_masked = mask_swift(strip_debug_blocks(text))
    if not NAVIGATION_CONTAINER_BG_RE.search(prod_masked):
        return [
            f"{rel}: [T8] pushed zoom destination `{rel}` must declare "
            "`.containerBackground(..., for: .navigation)` so system zoom morphing never flashes "
            "default Light Mode `systemBackground` (#FFFFFF)"
        ]
    return []


def check_t8_transition_policy_contract(rel: str, text: str) -> list[str]:
    if rel != TRANSITION_POLICY_REL:
        return []
    violations: list[str] = []
    prod_masked = mask_swift(strip_debug_blocks(text))
    required_patterns: tuple[tuple[str, str], ...] = (
        (r"\b(?:case|static\s+let)\s+cardExpand\b", "`ChogumiPageTransitionKind.cardExpand`"),
        (r"\bclass\s+ChogumiPushZoomRegistry\b", "`ChogumiPushZoomRegistry`"),
        (r"\bclass\s+TouchDownRecognizer\b", "`TouchDownRecognizer`"),
        (r"\bfunc\s+chogumiCardZoomSource\s*\(", "`View.chogumiCardZoomSource(...)`"),
        (r"\bfunc\s+chogumiCardZoomTouchScope\s*\(", "`View.chogumiCardZoomTouchScope(...)`"),
        (r"\bfunc\s+chogumiCardZoomPosterAnchor\s*\(", "`View.chogumiCardZoomPosterAnchor(...)`"),
        (r"\bfunc\s+chogumiPushZoomDestination\s*\(", "`View.chogumiPushZoomDestination(...)`"),
        (r"\benum\s+ChogumiDismissingTransitionTarget\b", "`ChogumiDismissingTransitionTarget`"),
        (r"\benum\s+ChogumiPushZoomPopPolicy\b", "`ChogumiPushZoomPopPolicy`"),
        (r"\bfunc\s+resolvedDetailNavigationBarColorScheme\s*\(", "`ChogumiPushZoomPopPolicy.resolvedDetailNavigationBarColorScheme(...)`"),
        (r"\benum\s+ChogumiNavigationTransitionInspector\b", "`ChogumiNavigationTransitionInspector`"),
        (r"\bfunc\s+activeTransitionCoordinator\s*\(", "`ChogumiNavigationTransitionInspector.activeTransitionCoordinator(...)`"),
    )
    for pattern, label in required_patterns:
        if not re.search(pattern, prod_masked):
            violations.append(
                f"{rel}: [T8] `{TRANSITION_POLICY_REL}` must define {label} for zero-coupling card zoom continuity"
            )
    bg_match = CARD_ZOOM_SOURCE_DEFAULT_BG_RE.search(prod_masked)
    if bg_match is not None and bg_match.group(1).strip() != "nil":
        line = _line_no(prod_masked, bg_match.start())
        violations.append(
            f"{rel}:{line}: [T8] `chogumiCardZoomSource` `background` default must be `nil` "
            f"(got `{bg_match.group(1).strip()}`); opaque card surfaces must opt in explicitly so "
            "transparent poster cards never render a static white box"
        )
    return violations


def check_t8_dismissing_hit_shield_contract(rel: str, text: str) -> list[str]:
    prod_masked = mask_swift(strip_debug_blocks(text))
    requirements_by_file: dict[str, tuple[tuple[str, str], ...]] = {
        SIDEBAR_CONTAINER_REL: (
            (
                r"\bclass\s+NavigationDismissHitShieldView\b",
                "`NavigationDismissHitShieldView` passive hit-test reroute container",
            ),
            (
                r"\bChogumiNavigationTransitionInspector\s*\.\s*activeDismissingTransition\s*\(",
                "`ChogumiNavigationTransitionInspector.activeDismissingTransition(...)` lookup",
            ),
            (
                r"\bmatch\s*\.\s*isCancelledPush\b",
                "`match.isCancelledPush` guard so normal committed pops stay 100% untouched",
            ),
            (
                r"\bclass\s+CancelledPushDragSettleRecognizer\s*:\s*UIGestureRecognizer\b",
                "`CancelledPushDragSettleRecognizer` pre-scroll portal settle observer",
            ),
        ),
        MAIN_SHELL_REL: (
            (
                r"\bonSettleCancelledPushDrag\s*:",
                "`onSettleCancelledPushDrag:` wiring to settle cancelled-push portal before scroll",
            ),
        ),
        NATIVE_TAB_BAR_REL: (
            (
                r"\bactiveDismissingTargetDepthProvider\b",
                "`router.activeDismissingTargetDepthProvider` read-only provider binding",
            ),
            (
                r"\bChogumiNavigationTransitionInspector\b",
                "`ChogumiNavigationTransitionInspector` shared dismissing transition lookup",
            ),
            (
                r"\bChogumiNavigationTransitionInspector\s*\.\s*activeTransitionCoordinator\s*\(",
                "`ChogumiNavigationTransitionInspector.activeTransitionCoordinator(...)` gating tab-bar reveal during zoom pop",
            ),
            (
                r"\bfunc\s+applyTabBarRevealAfterNavigationTransitionIfNeeded\s*\(",
                "`applyTabBarRevealAfterNavigationTransitionIfNeeded(...)` preventing concurrent `setTabBarHidden(false, animated: true)` from detaching zoom portal",
            ),
        ),
        APP_ROUTER_REL: (
            (
                r"\bvar\s+activeDismissingTargetDepthProvider\b",
                "`AppRouter.activeDismissingTargetDepthProvider` read-only provider hook",
            ),
            (
                r"\bChogumiPushZoomPopPolicy\s*\.\s*stalePathTrimCount\s*\(",
                "`ChogumiPushZoomPopPolicy.stalePathTrimCount(...)` stale-slot trimming on push",
            ),
            (
                r"\bfunc\s+settleActiveDismissingPathIfNeeded\s*\(",
                "`AppRouter.settleActiveDismissingPathIfNeeded(...)` pre-scroll stale-slot settle",
            ),
        ),
        SUBJECT_DETAIL_SCREEN_REL: (
            (
                r"\bChogumiPushZoomPopPolicy\s*\.\s*resolvedDetailNavigationBarColorScheme\s*\(",
                "`ChogumiPushZoomPopPolicy.resolvedDetailNavigationBarColorScheme(...)` scroll-gated toolbar color scheme",
            ),
        ),
    }
    required = requirements_by_file.get(rel)
    if not required:
        return []
    violations: list[str] = []
    for pattern, label in required:
        if not re.search(pattern, prod_masked):
            violations.append(
                f"{rel}: [T8] `{rel}` must wire {label} so taps during iOS 27 cancelled-push "
                "or committed-pop tails route cleanly to the visible destination without mutating "
                "or snapping native zoom-out animations"
            )
    return violations


def check_t9_keep_alive_stage_transitions(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_masked = mask_swift(strip_debug_blocks(text))
    for match in MODE_SWITCH_TRANSITION_RE.finditer(prod_masked):
        token = match.group(0)
        line = _line_no(prod_masked, match.start())
        violations.append(
            f"{rel}:{line}: [T9] forbidden `{token}` (`0.985` scale) in `{rel}`; "
            "keep background scroll stages mounted and crossfade overlays with `inPlaceFadeTransition`"
        )
    return violations


def _has_post_defocus_full_safe_area_ignore(masked: str, after_call_idx: int) -> bool:
    n = len(masked)
    cursor = _consume_trailing_closures(masked, after_call_idx)
    while True:
        cursor = _skip_ws(masked, cursor)
        if cursor >= n or masked[cursor] != ".":
            return False
        member = CHAIN_MEMBER_RE.match(masked, cursor)
        if member is None:
            return False
        member_name = member.group(1)
        after_name = _skip_ws(masked, member.end())
        call_args = ""
        if after_name < n and masked[after_name] == "(":
            call_close = _find_matching(masked, after_name, "(", ")")
            if call_close is None:
                return False
            call_args = masked[after_name + 1 : call_close].strip()
            cursor = call_close + 1
        else:
            cursor = member.end()
        cursor = _consume_trailing_closures(masked, cursor)

        if member_name == "ignoresSafeArea" and after_name < n and masked[after_name] == "(":
            if not call_args:
                return True
            if KEYBOARD_ONLY_SAFE_AREA_RE.match(call_args):
                continue
            if NON_TOP_EDGES_ONLY_RE.search(call_args):
                edges_val = _top_level_arg_value(call_args, "edges") or ""
                if ".all" not in edges_val and ".top" not in edges_val and ".vertical" not in edges_val:
                    continue
            return True


def check_t10_main_shell_zero_scale_defocus(rel: str, text: str) -> list[str]:
    if rel != MAIN_SHELL_REL:
        return []
    violations: list[str] = []
    prod_masked = mask_swift(strip_debug_blocks(text))

    for match in DEFOCUS_TARGET_SCALE_DECL_RE.finditer(prod_masked):
        value = float(match.group(1))
        if abs(value - 1.0) > 1e-9:
            line = _line_no(prod_masked, match.start())
            violations.append(
                f"{rel}:{line}: [T10] `defocusTargetScale` must equal `1.0` (got {match.group(1)}); "
                "never scale the full-screen shell during search defocus"
            )

    for match in PROGRESSIVE_DEFOCUS_CALL_RE.finditer(prod_masked):
        call_line = _line_no(prod_masked, match.start())
        open_paren = match.end() - 1
        close_paren = _find_matching(prod_masked, open_paren, "(", ")")
        if close_paren is None:
            continue
        args_text = prod_masked[open_paren + 1 : close_paren]
        target_scale_arg = _top_level_arg_value(args_text, "targetScale")
        if target_scale_arg is None:
            violations.append(
                f"{rel}:{call_line}: [T10] `.progressiveDefocus(...)` in `{MAIN_SHELL_REL}` must pass "
                "explicit `targetScale: ShellOverlayMetrics.defocusTargetScale` (`1.0`)"
            )
        else:
            unwrapped = _unwrap_parens(target_scale_arg)
            if NUMERIC_LITERAL_RE.match(unwrapped) and abs(float(unwrapped) - 1.0) > 1e-9:
                violations.append(
                    f"{rel}:{call_line}: [T10] `.progressiveDefocus(...)` `targetScale` must equal `1.0` "
                    f"(got {unwrapped}); never scale the full-screen shell during search defocus"
                )

        if not _has_post_defocus_full_safe_area_ignore(prod_masked, close_paren + 1):
            violations.append(
                f"{rel}:{call_line}: [T10] `.progressiveDefocus(...)` in `{MAIN_SHELL_REL}` must be "
                "followed by `.ignoresSafeArea()` on the same view chain so `blur(..., opaque: true)` "
                "covers the top status-bar and Dynamic Island band without clipping"
            )

    return violations


def check_source_file(rel: str, text: str) -> list[str]:
    masked = mask_swift(text)
    blocks = _collect_brace_blocks(masked)
    violations: list[str] = []
    violations.extend(check_t1_raw_zoom_transitions(rel, masked))
    violations.extend(check_t2_ios27_availability(rel, masked, blocks))
    violations.extend(check_t3_matched_source_clip_shape(rel, masked))
    violations.extend(check_t4_matched_geometry_effect(rel, masked, blocks))
    violations.extend(check_t5_zoom_source_after_context_menu(rel, masked))
    violations.extend(check_t5_transparent_title_context_menu_isolation(rel, text))
    violations.extend(check_t6_image_viewer_presentation(rel, text))
    violations.extend(check_t7_image_viewer_request_source_wiring(rel, text))
    violations.extend(check_t8_card_zoom_contract(rel, text))
    violations.extend(check_t9_keep_alive_stage_transitions(rel, text))
    violations.extend(check_t10_main_shell_zero_scale_defocus(rel, text))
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
        text = path.read_text(encoding="utf-8")
        violations.extend(check_source_file(rel, text))
        if rel == TRANSITION_POLICY_REL:
            violations.extend(check_t8_transition_policy_contract(rel, text))
        if rel in ZOOM_DESTINATION_SCREEN_RELS:
            violations.extend(check_t8_zoom_destination_container_background(rel, text))
        if rel in EXPECTED_CARD_ZOOM_FILES:
            violations.extend(check_t8_expected_card_zoom_files(rel, text))
        if rel in (
            SIDEBAR_CONTAINER_REL,
            MAIN_SHELL_REL,
            NATIVE_TAB_BAR_REL,
            APP_ROUTER_REL,
            SUBJECT_DETAIL_SCREEN_REL,
        ):
            violations.extend(check_t8_dismissing_hit_shield_contract(rel, text))

    if IMAGE_VIEWER_REL not in seen_rels:
        violations.append(f"{IMAGE_VIEWER_REL}: [T6] required image viewer controller file is missing")
    if TRANSITION_POLICY_REL not in seen_rels:
        violations.append(f"{TRANSITION_POLICY_REL}: [T1] required transition policy file is missing")
    if MAIN_SHELL_REL not in seen_rels:
        violations.append(f"{MAIN_SHELL_REL}: [T10] required main shell file is missing")
    if SIDEBAR_CONTAINER_REL not in seen_rels:
        violations.append(f"{SIDEBAR_CONTAINER_REL}: [T8] required sidebar container file is missing")
    if NATIVE_TAB_BAR_REL not in seen_rels:
        violations.append(f"{NATIVE_TAB_BAR_REL}: [T8] required native tab bar file is missing")
    if APP_ROUTER_REL not in seen_rels:
        violations.append(f"{APP_ROUTER_REL}: [T8] required app router file is missing")
    for expected_zoom_rel in sorted(EXPECTED_CARD_ZOOM_FILES):
        if expected_zoom_rel not in seen_rels:
            violations.append(
                f"{expected_zoom_rel}: [T8] expected discrete card-zoom file is missing from `EXPECTED_CARD_ZOOM_FILES`"
            )

    return violations


def main() -> int:
    return format_violations("transitions", run())


if __name__ == "__main__":
    sys.exit(main())
