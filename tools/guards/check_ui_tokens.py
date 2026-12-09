"""UI typography, color token, separator, and iOS 26 toolbar safety guards."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from tools.guards.sources import (
    APP_ROOT,
    KIT_SOURCES_ROOT,
    KIT_UI_ROOT,
    REPO_ROOT,
    extract_string_literals,
    format_violations,
    iter_code_lines,
    mask_swift,
    rel_path,
    strip_debug_blocks,
    swift_files,
)

ROUNDED_FONT_RE = re.compile(r"(?:\bdesign\s*:\s*\.rounded\b|\.fontDesign\(\s*\.rounded\s*\))")
RAW_RGB_RE = re.compile(r"\b(?:UI)?Color\(\s*red\s*:")
GREEDY_CLEAR_FRAME_RE = re.compile(r"\bColor\.clear\s*\.frame\(\s*height\s*:\s*1\b")
TOOLBAR_REMOVING_TITLE_RE = re.compile(r"\.toolbar\(\s*removing\s*:\s*\.title\s*\)")
TOOLBAR_PRINCIPAL_RE = re.compile(r"placement\s*:\s*\.principal\b")
TOOLBAR_ITEM_START_RE = re.compile(r"\bToolbarItem\s*\([^)]*\)\s*\{")
TOOLBAR_ANY_ITEM_START_RE = re.compile(r"\bToolbarItem(?:Group)?\s*(?:\([^)]*\))?\s*\{")
TOOLBAR_PRINCIPAL_ITEM_START_RE = re.compile(
    r"\bToolbarItem\s*\(\s*placement\s*:\s*\.principal\s*\)\s*\{"
)
CONDITIONAL_PRINCIPAL_ITEM_RE = re.compile(
    r"\bif\b[^{}]*\{\s*ToolbarItem\s*\(\s*placement\s*:\s*\.principal\b"
)
INLINE_NAV_BAR_RE = re.compile(r"\.navigationBarTitleDisplayMode\s*\(\s*\.inline\s*\)")
EMPTY_NAV_TITLE_RE = re.compile(
    r"\.navigationTitle\s*\(\s*(?:"
    r'(?:"""[ \t\r\n]*"""|#*"[ \t\r\n]*"#*)'
    r'|(?:SwiftUI\.)?Text\s*\(\s*(?:verbatim\s*:\s*)?(?:"""[ \t\r\n]*"""|#*"[ \t\r\n]*"#*)\s*\)'
    r'|LocalizedStringKey\s*\(\s*(?:"""[ \t\r\n]*"""|#*"[ \t\r\n]*"#*)\s*\)'
    r")\s*\)"
)
SHARED_BG_HIDDEN_RE = re.compile(r"\.sharedBackgroundVisibility\s*\(\s*\.hidden\s*\)")
FRAME_CALL_RE = re.compile(r"\.frame\s*\(")
UNLABELED_BINDING_INIT_RE = re.compile(r"\bBinding\s*\(")
SAFE_BINDING_FIRST_ARG_RE = re.compile(r"^\s*(?:get|projectedValue)\s*:")
ONE_LITERAL_RE = re.compile(r"^1(?:\.0+)?$")
IMAGE_SCALE_SMALL_RE = re.compile(r"\.imageScale\s*\(\s*\.small\s*\)")
MENU_TOKEN_RE = re.compile(r"\bMenu\b")
MENU_CONTENT_ARG_RE = re.compile(r"\bcontent\s*:\s*\{")
MENU_CONTENT_REF_RE = re.compile(r"\bcontent\s*:\s*([A-Za-z_][A-Za-z0-9_]*)\b")
VAR_VIEW_DEF_RE = re.compile(r"\bvar\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*some\s+View\s*\{")
FUNC_START_RE = re.compile(r"\bfunc\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?:<[^>{}]*>)?\s*\(")
FUNC_VIEW_RETURN_RE = re.compile(r"^\s*->\s*some\s+View\s*\{")
VIEW_STRUCT_DEF_RE = re.compile(
    r"\bstruct\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?:<[^>{}]*>)?\s*:\s*[^{]*\bView\b[^{]*\{"
)
CONTAINER_DECL_RE = re.compile(
    r"\b(?:struct|extension)\s+([A-Za-z_][A-Za-z0-9_]*)\b[^{]*\{"
)
BUTTON_STRING_INIT_RE = re.compile(r"\bButton\s*\(\s*\"[^\"]+\"\s*(?:,|\))")
CHOGUMI_BUTTON_STRING_INIT_RE = re.compile(
    r"\bChogumi(?:Primary|Secondary)Button\s*\(\s*\"[^\"]+\"(?:[^()]|\([^()]*\))*\)"
)
ICON_MARKERS = (
    "Image(systemName:",
    "systemImage:",
    "Image(",
    "ChogumiCollectionStatusIcon",
    "ChogumiUserAvatarView",
)
WIDE_TOOLBAR_SYMBOLS = (
    "rectangle.3.group",
    "gamecontroller",
    "gamecontroller.fill",
    "play.tv",
    "play.tv.fill",
)
WIDE_TOOLBAR_SYMBOL_RE = re.compile(
    r'"(' + "|".join(re.escape(sym) for sym in WIDE_TOOLBAR_SYMBOLS) + r')"'
)

DESTINATION_REGISTRY_REL = "Chogumi/Navigation/AppDestinationRegistry.swift"
DESTINATION_REGISTRY_FUNCTIONS = (
    "defaultRootView",
    "defaultDestinationView",
    "archiveDestinationView",
)
# Routed destinations that intentionally hide the navigation bar (e.g. full-screen story covers).
NAV_BAR_HIDDEN_DESTINATIONS = {
    "CareerStoryScreen",
}

# All 4 root tab screens, SearchScreen, and all pushed navigation destinations that show a navigation bar
# must set `.navigationTitle(...)` so UIKit's back-button long-press history menu is never blank.
# Maps relative file path -> tuple of View struct names required to declare `.navigationTitle(`.
REQUIRED_NAV_TITLE_SCREENS: dict[str, tuple[str, ...]] = {
    # 4 Root Tabs & Global Search
    "Chogumi/Features/Today/TodayScreen.swift": ("TodayScreen",),
    "Chogumi/Features/Explore/ExploreScreen.swift": ("ExploreScreen",),
    "Chogumi/Features/Progress/ProgressScreen.swift": ("ProgressScreen",),
    "Chogumi/Features/Community/CircleScreen.swift": ("CircleScreen",),
    "Chogumi/Features/Search/SearchScreen.swift": ("SearchScreen",),
    # Pushed Destinations
    "Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift": ("SubjectDetailScreen",),
    "Chogumi/Features/SubjectDetail/SubjectEpisodesScreen.swift": ("SubjectEpisodesScreen",),
    "Chogumi/Features/SubjectDetail/SubjectPeopleScreen.swift": ("SubjectPeopleScreen",),
    "Chogumi/Features/SubjectDetail/SubjectRelationsScreen.swift": ("SubjectRelationsScreen",),
    "Chogumi/Features/SubjectDetail/SubjectStatsScreen.swift": ("SubjectStatsScreen",),
    "Chogumi/Features/SubjectDetail/SubjectSecondaryCommunityScreens.swift": (
        "SubjectReviewsScreen",
        "SubjectTopicsScreen",
        "SubjectIndexesScreen",
    ),
    "Chogumi/Features/SubjectDetail/EpisodeDiscussionScreen.swift": ("EpisodeDiscussionScreen",),
    "Chogumi/Features/Mono/MonoScreen.swift": ("MonoScreen",),
    "Chogumi/Features/Calendar/CalendarScreen.swift": ("CalendarScreen",),
    "Chogumi/Features/Reader/TopicScreen.swift": ("TopicScreen",),
    "Chogumi/Features/Reader/BlogScreen.swift": ("BlogScreen",),
    "Chogumi/Features/Reader/IndexScreen.swift": ("IndexScreen",),
    "Chogumi/Features/Community/GroupDetailScreen.swift": ("GroupDetailScreen",),
    "Chogumi/Features/Community/AllGroupsScreen.swift": ("AllGroupsScreen",),
    "Chogumi/Features/Community/MyTopicsScreen.swift": ("MyTopicsScreen",),
    "Chogumi/Features/Profile/UserProfileScreen.swift": ("UserProfileScreen",),
    "Chogumi/Features/Profile/UserCollectionsScreen.swift": ("UserCollectionsScreen",),
    "Chogumi/Features/Profile/UserTimelineScreen.swift": ("UserTimelineScreen",),
    "Chogumi/Features/Profile/UserArchivesScreens.swift": (
        "UserIndexesScreen",
        "UserMonoCollectionsScreen",
        "UserFriendsScreen",
        "UserBlogsScreen",
    ),
    "Chogumi/Features/Messages/InboxScreen.swift": ("InboxScreen",),
    "Chogumi/Features/Messages/PmConversationScreen.swift": ("PmConversationScreen",),
    "Chogumi/Features/Settings/SettingsScreen.swift": ("SettingsScreen",),
    "Chogumi/Features/Settings/SettingsAppearanceView.swift": ("SettingsAppearanceView",),
    "Chogumi/Features/Settings/SettingsHomeProgressView.swift": ("SettingsHomeProgressView",),
    "Chogumi/Features/Settings/SettingsRatingsCommunityView.swift": ("SettingsRatingsCommunityView",),
    "Chogumi/Features/Settings/SettingsContentFilterView.swift": ("SettingsContentFilterView",),
    "Chogumi/Features/Settings/SettingsAboutView.swift": ("SettingsAboutView",),
    "Chogumi/Features/Settings/MutedGroupsSettingsView.swift": ("MutedGroupsSettingsView",),
    "Chogumi/Features/Settings/BlockedUsersSettingsView.swift": ("BlockedUsersSettingsView",),
}

# Screens with an intentionally blank navigation bar center (no `.principal`) must pair
# `.navigationTitle(...)` with `.toolbar(removing: .title)` so back-button history is populated
# while the visible center title label stays hidden.
BLANK_CENTER_NAV_TITLE_SCREENS = {
    "Chogumi/Features/Today/TodayScreen.swift",
    "Chogumi/Features/Profile/UserProfileScreen.swift",
}

FORBIDDEN_MIDDLE_DOTS = ("\u00B7", "\u2022", "\u30FB", "\u22C5", "\u2219", "\u2027", "\uFF65")

# Files legitimately implementing the centralized color token ramp, dynamic
# deterministic palette algorithms, or the art-directed 16-chapter Career Story
# fixed palette (documented in docs/design/ios-ui-system.md §1.8).
RAW_RGB_ALLOWLIST = {
    "Packages/ChogumiKit/Sources/ChogumiUI/DesignTokens.swift",
    "Packages/ChogumiKit/Sources/ChogumiUI/AmbientCoverPalette.swift",
    "Packages/ChogumiKit/Sources/ChogumiUI/ImmersiveHeroScaffold.swift",
    "Chogumi/Features/Career/Story/CareerStoryTheme.swift",
}

# Sole registered exception for `.rounded` typography: the 09.5 Airmail Perf
# chapter in Career Story (centralized in CareerStoryTheme.swift and locked by
# tools/guards/check_career_story.py; docs/design/ios-ui-system.md §1.5).
ROUNDED_FONT_ALLOWLIST = {
    "Chogumi/Features/Career/Story/CareerStoryTheme.swift",
}


def _extract_delimited_with_end(
    source: str,
    open_index: int,
    open_ch: str,
    close_ch: str,
) -> tuple[str, int]:
    depth = 0
    for idx in range(open_index, len(source)):
        ch = source[idx]
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return source[open_index : idx + 1], idx
    return source[open_index:], len(source) - 1


def _extract_brace_block_with_end(source: str, open_brace_index: int) -> tuple[str, int]:
    return _extract_delimited_with_end(source, open_brace_index, "{", "}")


def _extract_brace_block(source: str, open_brace_index: int) -> str:
    block, _ = _extract_brace_block_with_end(source, open_brace_index)
    return block


def _skip_labeled_trailing_closures(code: str, start_idx: int) -> int:
    n = len(code)
    idx = start_idx
    while idx < n:
        t = idx
        while t < n and code[t].isspace():
            t += 1
        m = re.match(r"([A-Za-z_][A-Za-z0-9_]*)\s*:\s*\{", code[t:])
        if not m:
            break
        _, brace_end = _extract_delimited_with_end(code, t + m.end() - 1, "{", "}")
        idx = brace_end + 1
    return idx


def _extract_chained_modifiers(code: str, start_idx: int) -> tuple[str, int]:
    """Return the contiguous `.modifier(...)` / `.modifier { ... }` chain starting at `start_idx`."""
    n = len(code)
    idx = start_idx
    while idx < n:
        ws = idx
        while ws < n and code[ws].isspace():
            ws += 1
        if ws >= n or code[ws] != ".":
            break
        j = ws + 1
        if j >= n or not (code[j].isalpha() or code[j] == "_"):
            break
        while j < n and (code[j].isalnum() or code[j] == "_"):
            j += 1
        k = j
        while k < n and code[k].isspace():
            k += 1
        if k < n and code[k] == "(":
            _, paren_end = _extract_delimited_with_end(code, k, "(", ")")
            idx = paren_end + 1
        else:
            idx = j
        t = idx
        while t < n and code[t].isspace():
            t += 1
        if t < n and code[t] == "{":
            _, brace_end = _extract_delimited_with_end(code, t, "{", "}")
            idx = _skip_labeled_trailing_closures(code, brace_end + 1)
    return code[start_idx:idx], idx


def _has_unconditional_top_level_else(block_with_braces: str) -> bool:
    """Return True when a conditional block `{ if ... }` ends with an unconditional top-level `else {`."""
    inner = (
        block_with_braces[1:-1]
        if block_with_braces.startswith("{") and block_with_braces.endswith("}")
        else block_with_braces
    )
    depth = 0
    i = 0
    n = len(inner)
    while i < n:
        ch = inner[i]
        if ch == "{":
            depth += 1
            i += 1
            continue
        if ch == "}":
            depth = max(0, depth - 1)
            i += 1
            continue
        if depth == 0 and inner.startswith("else", i):
            prev_ok = i == 0 or not (inner[i - 1].isalnum() or inner[i - 1] == "_")
            after_idx = i + 4
            next_ok = after_idx >= n or not (inner[after_idx].isalnum() or inner[after_idx] == "_")
            if prev_ok and next_ok and inner[after_idx:].lstrip().startswith("{"):
                return True
        i += 1
    return False


def _extract_view_struct_block(source: str, struct_name: str) -> str | None:
    pattern = re.compile(rf"\bstruct\s+{re.escape(struct_name)}\b[^{{]*\{{")
    match = pattern.search(source)
    if not match:
        return None
    return _extract_brace_block(source, match.end() - 1)


def _extract_type_and_extension_code(source: str, struct_name: str) -> str | None:
    struct_block = _extract_view_struct_block(source, struct_name)
    if struct_block is None:
        return None
    parts = [struct_block]
    ext_pattern = re.compile(rf"\bextension\s+{re.escape(struct_name)}\b[^{{]*\{{")
    for ext_match in ext_pattern.finditer(source):
        parts.append(_extract_brace_block(source, ext_match.end() - 1))
    return "\n".join(parts)


def _check_navigation_titles_and_principal(
    rel: str,
    prod_code: str,
    prod_with_strings: str,
) -> list[str]:
    violations: list[str] = []
    required_structs = REQUIRED_NAV_TITLE_SCREENS.get(rel)
    reported_missing_title = False
    if required_structs:
        if len(required_structs) == 1:
            member_code = _extract_type_and_extension_code(prod_code, required_structs[0])
            scope = member_code if member_code is not None else prod_code
            if ".navigationTitle(" not in scope:
                reported_missing_title = True
                violations.append(
                    f"{rel}: `{required_structs[0]}` must declare `.navigationTitle(...)` so UIKit's back-button long-press history menu is never blank"
                )
        else:
            for struct_name in required_structs:
                member_code = _extract_type_and_extension_code(prod_code, struct_name)
                if member_code is None:
                    violations.append(f"{rel}: expected `{struct_name}` view struct definition")
                elif ".navigationTitle(" not in member_code:
                    reported_missing_title = True
                    violations.append(
                        f"{rel}: `{struct_name}` must declare `.navigationTitle(...)` so UIKit's back-button long-press history menu is never blank"
                    )

    # U7b: Automatically require `.navigationTitle(` in every production UI file that configures an
    # inline navigation bar so new screens and sheets are guarded without manual dict registration.
    inline_match = INLINE_NAV_BAR_RE.search(prod_code)
    if not reported_missing_title and inline_match is not None and ".navigationTitle(" not in prod_code:
        line_no = prod_code.count("\n", 0, inline_match.start()) + 1
        violations.append(
            f"{rel}:{line_no}: file declares `.navigationBarTitleDisplayMode(.inline)` without `.navigationTitle(...)` (set a non-empty navigation title so back-button history is never blank)"
        )

    # U7c: Forbid empty or whitespace-only `.navigationTitle("")` / `Text("")` / `Text(verbatim: "")`.
    for empty_match in EMPTY_NAV_TITLE_RE.finditer(prod_with_strings):
        if not prod_code.startswith(".navigationTitle", empty_match.start()):
            continue
        line_no = prod_with_strings.count("\n", 0, empty_match.start()) + 1
        violations.append(
            f"{rel}:{line_no}: empty `.navigationTitle(...)` is forbidden (provide a non-empty navigation title so back-button history is never blank)"
        )

    if rel in BLANK_CENTER_NAV_TITLE_SCREENS and not TOOLBAR_REMOVING_TITLE_RE.search(prod_code):
        violations.append(
            f"{rel}: blank-center screen with `.navigationTitle(...)` must pair `.toolbar(removing: .title)` so the center title label stays hidden"
        )

    # Whenever a screen sets `.navigationTitle(...)` (or is required to / uses an inline nav bar)
    # and mounts `.principal`, `.principal` must unconditionally emit a non-empty view; otherwise
    # SwiftUI drops `navigationItem.titleView = nil` and visibly leaks `.navigationTitle` onto the top bar.
    should_check_principal = (
        required_structs is not None
        or ".navigationTitle(" in prod_code
        or inline_match is not None
    ) and TOOLBAR_PRINCIPAL_RE.search(prod_code) is not None
    if should_check_principal:
        for match in CONDITIONAL_PRINCIPAL_ITEM_RE.finditer(prod_code):
            line_no = prod_code.count("\n", 0, match.start()) + 1
            violations.append(
                f"{rel}:{line_no}: conditional `if ... {{ ToolbarItem(placement: .principal) }}` drops titleView and visibly leaks `.navigationTitle` onto the top bar; mount `ToolbarItem(placement: .principal)` unconditionally with a non-empty `else` fallback"
            )
        for match in TOOLBAR_PRINCIPAL_ITEM_START_RE.finditer(prod_code):
            block = _extract_brace_block(prod_code, match.end() - 1)
            body_stripped = block[1:-1].lstrip()
            if re.match(r"^if\b", body_stripped) and not _has_unconditional_top_level_else(block):
                line_no = prod_code.count("\n", 0, match.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: conditional `ToolbarItem(placement: .principal)` without an unconditional `else` fallback evaluates to EmptyView and visibly leaks `.navigationTitle` onto the top bar"
                )
            if re.search(r"\.pickerStyle\s*\(\s*\.segmented\s*\)", block) and ".chogumiNavigationSegmentedPicker(width:" not in block:
                line_no = prod_code.count("\n", 0, match.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: segmented `Picker` inside `ToolbarItem(placement: .principal)` must apply `.chogumiNavigationSegmentedPicker(width:)` so its top specular rim stays inside UINavigationBar's 44pt bounds during interactive pop"
                )

    return violations


def _split_top_level_args(arg_text: str) -> list[str]:
    parts: list[str] = []
    depth_paren = depth_brace = depth_bracket = 0
    start = 0
    for i, ch in enumerate(arg_text):
        if ch == "(":
            depth_paren += 1
        elif ch == ")":
            depth_paren = max(0, depth_paren - 1)
        elif ch == "{":
            depth_brace += 1
        elif ch == "}":
            depth_brace = max(0, depth_brace - 1)
        elif ch == "[":
            depth_bracket += 1
        elif ch == "]":
            depth_bracket = max(0, depth_bracket - 1)
        elif ch == "," and depth_paren == 0 and depth_brace == 0 and depth_bracket == 0:
            parts.append(arg_text[start:i])
            start = i + 1
    parts.append(arg_text[start:])
    return parts


def _find_explicit_wh_frames(code: str) -> list[tuple[int, str]]:
    """Return `(offset, formatted_frame)` for every `.frame(width: <X>, height: <Y>)`
    in `code`, excluding `width: 1, height: 1` invisible placeholders and `nil` dimensions."""
    hits: list[tuple[int, str]] = []
    for match in FRAME_CALL_RE.finditer(code):
        open_paren = match.end() - 1
        paren_block, _ = _extract_delimited_with_end(code, open_paren, "(", ")")
        inner = (
            paren_block[1:-1]
            if paren_block.startswith("(") and paren_block.endswith(")")
            else paren_block
        )
        args: dict[str, str] = {}
        for raw_part in _split_top_level_args(inner):
            if ":" not in raw_part:
                continue
            key, val = raw_part.split(":", 1)
            args[key.strip()] = re.sub(r"\s+", " ", val).strip()
        if "width" not in args or "height" not in args:
            continue
        width_val = args["width"]
        height_val = args["height"]
        if not width_val or not height_val or width_val == "nil" or height_val == "nil":
            continue
        if ONE_LITERAL_RE.fullmatch(width_val) and ONE_LITERAL_RE.fullmatch(height_val):
            continue
        hits.append((match.start(), f".frame(width: {width_val}, height: {height_val})"))
    return hits


def _blank_span_preserving_newlines(chars: list[str], start: int, end_inclusive: int) -> None:
    for i in range(start, min(end_inclusive + 1, len(chars))):
        if chars[i] != "\n":
            chars[i] = " "


def _mask_menu_dropdown_content(code: str, with_strings: str) -> tuple[str, str]:
    """Blank out SwiftUI `Menu` dropdown item blocks (preserving line numbers and offsets)
    while keeping visible toolbar menu labels (`label: { ... }` and `Menu(..., systemImage:)`) intact."""
    code_chars = list(code)
    str_chars = list(with_strings)
    n = len(code)
    pos = 0
    while pos < n:
        m = MENU_TOKEN_RE.search(code, pos)
        if not m:
            break
        prev_idx = m.start() - 1
        while prev_idx >= 0 and code[prev_idx].isspace():
            prev_idx -= 1
        if prev_idx >= 0 and code[prev_idx] == ".":
            pos = m.end()
            continue
        prefix = code[max(0, m.start() - 24) : m.start()]
        if re.search(r"\b(?:struct|class|enum|protocol|typealias|extension|func|var|let)\s+$", prefix):
            pos = m.end()
            continue

        j = m.end()
        while j < n and code[j].isspace():
            j += 1
        if j < n and code[j] == "<":
            depth = 0
            while j < n:
                if code[j] == "<":
                    depth += 1
                elif code[j] == ">":
                    depth -= 1
                    if depth == 0:
                        j += 1
                        break
                j += 1
            while j < n and code[j].isspace():
                j += 1

        if j < n and code[j] == "{":
            # `Menu { <dropdown> } label: { <visible> }`
            _, close_idx = _extract_delimited_with_end(code, j, "{", "}")
            _blank_span_preserving_newlines(code_chars, j, close_idx)
            _blank_span_preserving_newlines(str_chars, j, close_idx)
            pos = close_idx + 1
            continue

        if j < n and code[j] == "(":
            _, paren_close = _extract_delimited_with_end(code, j, "(", ")")
            after_paren = paren_close + 1
            while after_paren < n and code[after_paren].isspace():
                after_paren += 1
            if after_paren < n and code[after_paren] == "{":
                # `Menu("title", systemImage: "...") { <dropdown> }`
                _, close_idx = _extract_delimited_with_end(code, after_paren, "{", "}")
                _blank_span_preserving_newlines(code_chars, after_paren, close_idx)
                _blank_span_preserving_newlines(str_chars, after_paren, close_idx)
                pos = close_idx + 1
                continue

            # `Menu(content: { <dropdown> }, label: { <visible> })` or `Menu(content: helper, ...)`
            arg_inner = code[j + 1 : paren_close]
            depth_p = depth_b = depth_k = 0
            k = 0
            while k < len(arg_inner):
                ch = arg_inner[k]
                if ch == "(":
                    depth_p += 1
                elif ch == ")":
                    depth_p = max(0, depth_p - 1)
                elif ch == "{":
                    depth_b += 1
                elif ch == "}":
                    depth_b = max(0, depth_b - 1)
                elif ch == "[":
                    depth_k += 1
                elif ch == "]":
                    depth_k = max(0, depth_k - 1)
                elif depth_p == 0 and depth_b == 0 and depth_k == 0:
                    cm = MENU_CONTENT_ARG_RE.match(arg_inner, k)
                    if cm:
                        brace_abs = j + 1 + cm.end() - 1
                        _, brace_end = _extract_delimited_with_end(code, brace_abs, "{", "}")
                        _blank_span_preserving_newlines(code_chars, brace_abs, brace_end)
                        _blank_span_preserving_newlines(str_chars, brace_abs, brace_end)
                        k = brace_end - (j + 1) + 1
                        continue
                    rm = MENU_CONTENT_REF_RE.match(arg_inner, k)
                    if rm:
                        ref_start = j + 1 + rm.start(1)
                        ref_end = j + 1 + rm.end(1) - 1
                        _blank_span_preserving_newlines(code_chars, ref_start, ref_end)
                        _blank_span_preserving_newlines(str_chars, ref_start, ref_end)
                        k = rm.end()
                        continue
                k += 1
            pos = paren_close + 1
            continue

        pos = m.end()

    return "".join(code_chars), "".join(str_chars)


def _enclosing_brace_blocks(code: str, target_pos: int) -> list[tuple[int, int]]:
    """Return all `{ ... }` ranges in `code` enclosing `target_pos`, innermost first."""
    stack: list[int] = []
    enclosing: list[tuple[int, int]] = []
    for idx, ch in enumerate(code):
        if ch == "{":
            stack.append(idx)
        elif ch == "}" and stack:
            open_idx = stack.pop()
            if open_idx < target_pos < idx:
                enclosing.append((open_idx, idx))
    enclosing.sort(key=lambda r: r[0], reverse=True)
    return enclosing


def _enclosing_call_parens(code: str, target_pos: int, lower_bound: int, upper_bound: int) -> list[tuple[int, int]]:
    """Return all `Ident(...)` paren ranges enclosing `target_pos` inside `(lower_bound, upper_bound)`."""
    stack: list[int] = []
    matches: list[tuple[int, int]] = []
    for idx in range(lower_bound, min(upper_bound + 1, len(code))):
        ch = code[idx]
        if ch == "(":
            stack.append(idx)
        elif ch == ")" and stack:
            open_idx = stack.pop()
            if open_idx < target_pos < idx:
                prev = open_idx - 1
                while prev >= lower_bound and code[prev].isspace():
                    prev -= 1
                if prev >= lower_bound and (code[prev].isalnum() or code[prev] == "_"):
                    matches.append((open_idx, idx))
    matches.sort(key=lambda r: r[0], reverse=True)
    return matches


def _depth0_inner_text(code: str, open_idx: int, close_idx: int) -> str:
    """Return text strictly at brace depth 0 inside `(open_idx + 1, close_idx)`."""
    chars: list[str] = []
    depth = 0
    for idx in range(open_idx + 1, close_idx):
        ch = code[idx]
        if ch == "{":
            depth += 1
            chars.append(" ")
        elif ch == "}":
            depth = max(0, depth - 1)
            chars.append(" ")
        elif depth == 0:
            chars.append(ch)
        else:
            chars.append("\n" if ch == "\n" else " ")
    return "".join(chars)


def _chain_after_block_has_small_scale(code: str, close_idx: int) -> bool:
    chain, _ = _extract_chained_modifiers(code, close_idx + 1)
    if IMAGE_SCALE_SMALL_RE.search(chain):
        return True
    after_trailing = _skip_labeled_trailing_closures(code, close_idx + 1)
    if after_trailing > close_idx + 1:
        trailing_chain, _ = _extract_chained_modifiers(code, after_trailing)
        if IMAGE_SCALE_SMALL_RE.search(trailing_chain):
            return True
    return False


def _has_small_image_scale_for_symbol(
    visible_code: str,
    sym_pos: int,
    *,
    is_item_group: bool = False,
) -> bool:
    enclosing = _enclosing_brace_blocks(visible_code, sym_pos)
    for _, b_close in enclosing:
        if _chain_after_block_has_small_scale(visible_code, b_close):
            return True

    inner_open, inner_close = enclosing[0] if enclosing else (-1, len(visible_code))
    call_parens = _enclosing_call_parens(visible_code, sym_pos, inner_open + 1, inner_close - 1)
    if call_parens:
        for _, call_close in call_parens:
            cursor = call_close + 1
            while cursor < len(visible_code) and visible_code[cursor].isspace():
                cursor += 1
            if cursor < len(visible_code) and visible_code[cursor] == "{":
                _, brace_end = _extract_delimited_with_end(visible_code, cursor, "{", "}")
                cursor = brace_end + 1
            cursor = _skip_labeled_trailing_closures(visible_code, cursor)
            chain, _ = _extract_chained_modifiers(visible_code, cursor)
            if IMAGE_SCALE_SMALL_RE.search(chain):
                return True
        return False

    if is_item_group and len(enclosing) <= 1:
        return False

    if inner_open >= 0:
        depth0 = _depth0_inner_text(visible_code, inner_open, inner_close)
        return IMAGE_SCALE_SMALL_RE.search(depth0) is not None
    return IMAGE_SCALE_SMALL_RE.search(visible_code) is not None


def _all_helper_calls_have_small_scale(visible_code: str, ident: str) -> bool:
    pattern = re.compile(rf"\b{re.escape(ident)}\b")
    found = False
    for match in pattern.finditer(visible_code):
        found = True
        enclosing = _enclosing_brace_blocks(visible_code, match.start())
        if any(_chain_after_block_has_small_scale(visible_code, b_close) for _, b_close in enclosing):
            continue
        cursor = match.end()
        while cursor < len(visible_code) and visible_code[cursor].isspace():
            cursor += 1
        if cursor < len(visible_code) and visible_code[cursor] == "(":
            _, paren_end = _extract_delimited_with_end(visible_code, cursor, "(", ")")
            cursor = paren_end + 1
            while cursor < len(visible_code) and visible_code[cursor].isspace():
                cursor += 1
        if cursor < len(visible_code) and visible_code[cursor] == "{":
            _, brace_end = _extract_delimited_with_end(visible_code, cursor, "{", "}")
            cursor = _skip_labeled_trailing_closures(visible_code, brace_end + 1)
        chain, _ = _extract_chained_modifiers(visible_code, cursor)
        if IMAGE_SCALE_SMALL_RE.search(chain):
            continue
        return False
    return found


def _collect_helper_views(prod_code: str) -> tuple[
    dict[str, list[tuple[int, int]]],
    dict[str, list[tuple[int, int]]],
    list[tuple[str, int, int]],
]:
    """Collect `var`/`func -> some View` helpers, `struct ...: View` definitions, and container spans."""
    helper_views: dict[str, list[tuple[int, int]]] = {}
    for var_match in VAR_VIEW_DEF_RE.finditer(prod_code):
        name = var_match.group(1)
        if name == "body":
            continue
        open_idx = var_match.end() - 1
        _, close_idx = _extract_brace_block_with_end(prod_code, open_idx)
        helper_views.setdefault(name, []).append((open_idx, close_idx))

    for func_match in FUNC_START_RE.finditer(prod_code):
        name = func_match.group(1)
        if name == "body":
            continue
        _, paren_close = _extract_delimited_with_end(prod_code, func_match.end() - 1, "(", ")")
        ret_match = FUNC_VIEW_RETURN_RE.match(prod_code[paren_close + 1 :])
        if not ret_match:
            continue
        open_idx = paren_close + 1 + ret_match.end() - 1
        _, close_idx = _extract_brace_block_with_end(prod_code, open_idx)
        helper_views.setdefault(name, []).append((open_idx, close_idx))

    struct_views: dict[str, list[tuple[int, int]]] = {}
    for struct_match in VIEW_STRUCT_DEF_RE.finditer(prod_code):
        name = struct_match.group(1)
        open_idx = struct_match.end() - 1
        _, close_idx = _extract_brace_block_with_end(prod_code, open_idx)
        struct_views.setdefault(name, []).append((open_idx, close_idx))

    containers: list[tuple[str, int, int]] = []
    for c_match in CONTAINER_DECL_RE.finditer(prod_code):
        c_open = c_match.end() - 1
        _, c_close = _extract_brace_block_with_end(prod_code, c_open)
        containers.append((c_match.group(1), c_open, c_close))

    return helper_views, struct_views, containers


def _resolve_helper_spans(
    ident: str,
    call_pos: int,
    helper_views: dict[str, list[tuple[int, int]]],
    struct_views: dict[str, list[tuple[int, int]]],
    containers: list[tuple[str, int, int]],
) -> list[tuple[int, int, bool]]:
    """Return `(open_idx, close_idx, is_struct)` for helper view(s) matching `ident`."""
    results: list[tuple[int, int, bool]] = []
    enclosing = [
        (name, c_open, c_close)
        for name, c_open, c_close in containers
        if c_open < call_pos < c_close
    ]
    owner_name = max(enclosing, key=lambda item: item[1])[0] if enclosing else None
    owner_spans = [
        (c_open, c_close)
        for name, c_open, c_close in containers
        if owner_name is not None and name == owner_name
    ]

    if ident in helper_views:
        entries = helper_views[ident]
        scoped = [
            span
            for span in entries
            if any(c_open < span[0] < c_close for c_open, c_close in owner_spans)
        ]
        for h_open, h_close in (scoped or entries):
            results.append((h_open, h_close, False))

    if ident in struct_views and ident != owner_name:
        for s_open, s_close in struct_views[ident]:
            results.append((s_open, s_close, True))

    return results


def _check_native_glass_toolbar_icons(
    rel: str,
    prod_code: str,
    prod_with_strings: str,
) -> list[str]:
    violations: list[str] = []
    helper_views, struct_views, containers = _collect_helper_views(prod_code)

    reported_frame_lines: set[int] = set()
    reported_symbol_hits: set[tuple[int, str]] = set()

    def report_frames(scope_open: int, scope_close: int, helper_name: str | None) -> None:
        scope_code = prod_code[scope_open : scope_close + 1]
        for offset, frame_desc in _find_explicit_wh_frames(scope_code):
            line_no = prod_code.count("\n", 0, scope_open + offset) + 1
            if line_no in reported_frame_lines:
                continue
            reported_frame_lines.add(line_no)
            if helper_name is None:
                violations.append(
                    f"{rel}:{line_no}: explicit `{frame_desc}` inside native-glass ToolbarItem/ToolbarItemGroup bloats 44x44 circles into 56x44 ovals (remove the explicit frame or add `.sharedBackgroundVisibility(.hidden)`)"
                )
            else:
                violations.append(
                    f"{rel}:{line_no}: explicit `{frame_desc}` in native-glass toolbar helper `{helper_name}` bloats 44x44 circles into 56x44 ovals (remove the explicit frame)"
                )

    def report_wide_symbols(
        scope_open: int,
        scope_close: int,
        helper_name: str | None,
        *,
        is_item_group: bool = False,
        caller_has_small_scale: bool = False,
    ) -> tuple[str, str]:
        slice_code = prod_code[scope_open : scope_close + 1]
        slice_strings = prod_with_strings[scope_open : scope_close + 1]
        visible_code, visible_strings = _mask_menu_dropdown_content(slice_code, slice_strings)
        if not caller_has_small_scale:
            for sym_match in WIDE_TOOLBAR_SYMBOL_RE.finditer(visible_strings):
                sym_name = sym_match.group(1)
                if _has_small_image_scale_for_symbol(
                    visible_code,
                    sym_match.start(),
                    is_item_group=is_item_group,
                ):
                    continue
                line_no = prod_code.count("\n", 0, scope_open + sym_match.start()) + 1
                key = (line_no, sym_name)
                if key in reported_symbol_hits:
                    continue
                reported_symbol_hits.add(key)
                if helper_name is None:
                    violations.append(
                        f"{rel}:{line_no}: wide SF Symbol `{sym_name}` in native-glass ToolbarItem/ToolbarItemGroup stretches 44x44 circles into ovals (use a square symbol or apply `.imageScale(.small)`)"
                    )
                else:
                    violations.append(
                        f"{rel}:{line_no}: wide SF Symbol `{sym_name}` in native-glass toolbar helper `{helper_name}` stretches 44x44 circles into ovals (use a square symbol or apply `.imageScale(.small)`)"
                    )
        return visible_code, visible_strings

    for match in TOOLBAR_ANY_ITEM_START_RE.finditer(prod_code):
        header = match.group(0)
        if TOOLBAR_PRINCIPAL_RE.search(header):
            continue
        is_item_group = header.startswith("ToolbarItemGroup")
        open_idx = match.end() - 1
        _, close_idx = _extract_brace_block_with_end(prod_code, open_idx)
        chained_mods, _ = _extract_chained_modifiers(prod_code, close_idx + 1)
        if SHARED_BG_HIDDEN_RE.search(chained_mods):
            continue

        # U8a: Direct explicit `.frame(width: <X>, height: <Y>)` check.
        report_frames(open_idx, close_idx, helper_name=None)

        # U8b: Direct visible wide-SF-Symbol check (excluding Menu dropdown rows).
        visible_item_code, _ = report_wide_symbols(
            open_idx,
            close_idx,
            helper_name=None,
            is_item_group=is_item_group,
        )

        # Single-hop helper views referenced in this ToolbarItem/ToolbarItemGroup.
        item_code = prod_code[open_idx : close_idx + 1]
        for ident in sorted(set(re.findall(r"\b([A-Za-z_][A-Za-z0-9_]*)\b", item_code))):
            for h_open, h_close, _ in _resolve_helper_spans(
                ident,
                open_idx,
                helper_views,
                struct_views,
                containers,
            ):
                report_frames(h_open, h_close, helper_name=ident)

        # For wide SF Symbols, only follow helpers referenced in the visible (non-dropdown) toolbar code.
        for ident in sorted(set(re.findall(r"\b([A-Za-z_][A-Za-z0-9_]*)\b", visible_item_code))):
            caller_scaled = _all_helper_calls_have_small_scale(visible_item_code, ident)
            for h_open, h_close, is_struct in _resolve_helper_spans(
                ident,
                open_idx,
                helper_views,
                struct_views,
                containers,
            ):
                if is_struct:
                    struct_slice = prod_code[h_open : h_close + 1]
                    body_match = re.search(r"\bvar\s+body\s*:\s*some\s+View\s*\{", struct_slice)
                    if body_match:
                        b_open = h_open + body_match.end() - 1
                        _, b_close = _extract_brace_block_with_end(prod_code, b_open)
                    else:
                        b_open, b_close = h_open, h_close
                    visible_body_code, _ = report_wide_symbols(
                        b_open,
                        b_close,
                        helper_name=ident,
                        caller_has_small_scale=caller_scaled,
                    )
                    # Also check private view helpers inside the same struct referenced in visible `body`.
                    for sub_ident in sorted(
                        set(re.findall(r"\b([A-Za-z_][A-Za-z0-9_]*)\b", visible_body_code))
                    ):
                        if sub_ident not in helper_views:
                            continue
                        sub_scaled = caller_scaled or _all_helper_calls_have_small_scale(
                            visible_body_code, sub_ident
                        )
                        for sub_open, sub_close in helper_views[sub_ident]:
                            if h_open < sub_open < h_close:
                                report_wide_symbols(
                                    sub_open,
                                    sub_close,
                                    helper_name=f"{ident}.{sub_ident}",
                                    caller_has_small_scale=sub_scaled,
                                )
                else:
                    report_wide_symbols(
                        h_open,
                        h_close,
                        helper_name=ident,
                        caller_has_small_scale=caller_scaled,
                    )

    return violations


def check_destination_registry_coverage(
    registry_text: str,
    app_files: dict[str, str],
) -> list[str]:
    """Cross-check `AppDestinationRegistry.swift` so every routed App screen
    (except `NAV_BAR_HIDDEN_DESTINATIONS`) declares `.navigationTitle(...)`."""
    violations: list[str] = []
    reg_code = mask_swift(strip_debug_blocks(registry_text), keep_strings=False)

    # Index every non-private App `struct <Name>: View` (+ same-file `extension <Name>`) outside AppDestinationRegistry.
    app_views: dict[str, tuple[str, str]] = {}
    for rel, text in app_files.items():
        if rel == DESTINATION_REGISTRY_REL:
            continue
        file_code = mask_swift(strip_debug_blocks(text), keep_strings=False)
        for match in VIEW_STRUCT_DEF_RE.finditer(file_code):
            prefix = file_code[max(0, match.start() - 24) : match.start()]
            if re.search(r"\b(?:private|fileprivate)\s+$", prefix):
                continue
            name = match.group(1)
            member_code = _extract_type_and_extension_code(file_code, name)
            if member_code is not None:
                app_views[name] = (rel, member_code)

    checked_screens: set[str] = set()
    for fn_name in DESTINATION_REGISTRY_FUNCTIONS:
        fn_match = re.search(rf"\bfunc\s+{re.escape(fn_name)}\b[^{{]*\{{", reg_code)
        if not fn_match:
            violations.append(
                f"{DESTINATION_REGISTRY_REL}: expected `{fn_name}` method for navigation-title destination cross-check"
            )
            continue
        fn_block = _extract_brace_block(reg_code, fn_match.end() - 1)
        for screen_name in sorted(set(re.findall(r"\b([A-Z][A-Za-z0-9_]*)\s*\(", fn_block))):
            if screen_name in NAV_BAR_HIDDEN_DESTINATIONS or screen_name in checked_screens:
                continue
            view_entry = app_views.get(screen_name)
            if view_entry is None:
                continue
            checked_screens.add(screen_name)
            screen_rel, screen_code = view_entry
            if ".navigationTitle(" not in screen_code:
                violations.append(
                    f"{DESTINATION_REGISTRY_REL}: routed screen `{screen_name}` ({screen_rel}) must declare `.navigationTitle(...)` so UIKit's back-button long-press history menu is never blank"
                )

    return violations


def check_text(
    rel: str,
    text: str,
    *,
    scan_middle_dots: bool = False,
    scan_raw_rgb: bool = False,
    scan_icon_buttons: bool = False,
) -> list[str]:
    violations: list[str] = []
    masked = mask_swift(text)

    # U1: Strictly forbid `.rounded` font design across all source code outside the registered exception.
    for line_no, line in iter_code_lines(text):
        if rel not in ROUNDED_FONT_ALLOWLIST and ROUNDED_FONT_RE.search(line):
            violations.append(f"{rel}:{line_no}: forbidden `.rounded` font design (docs/design/ios-ui-system.md §1.5)")
        if scan_raw_rgb and rel not in RAW_RGB_ALLOWLIST and RAW_RGB_RE.search(line):
            violations.append(
                f"{rel}:{line_no}: raw Color(red:)/UIColor(red:) outside token palette (use ChogumiColors / ChogumiThemePalette)"
            )

    # U4: Catch greedy width-less `Color.clear.frame(height:)` placeholders.
    collapsed = re.sub(r"\s+", " ", masked)
    if GREEDY_CLEAR_FRAME_RE.search(collapsed):
        for match in GREEDY_CLEAR_FRAME_RE.finditer(masked):
            line_no = masked.count("\n", 0, match.start()) + 1
            violations.append(
                f"{rel}:{line_no}: greedy width-less `Color.clear.frame(height:)` shifts adjacent HStack columns; specify width or use ChogumiEditorialCornerRow"
            )

    # U5: Forbid `.toolbar(removing: .title)` in any view that also mounts `.principal`.
    if TOOLBAR_REMOVING_TITLE_RE.search(masked) and TOOLBAR_PRINCIPAL_RE.search(masked):
        violations.append(
            f"{rel}: `.toolbar(removing: .title)` combined with `ToolbarItem(placement: .principal)` hides the center wheel on iOS 26"
        )

    # U6: Global icon-first button rule (docs/design/ios-ui-system.md §1.2 & §2.4).
    if scan_icon_buttons:
        prod_text = strip_debug_blocks(text)
        prod_code = mask_swift(prod_text, keep_strings=False)
        prod_with_strings = mask_swift(prod_text, keep_strings=True)
        for match in CHOGUMI_BUTTON_STRING_INIT_RE.finditer(prod_with_strings):
            if "systemImage:" not in match.group(0):
                line_no = prod_with_strings.count("\n", 0, match.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: text-only ChogumiPrimaryButton/ChogumiSecondaryButton is forbidden (pass `systemImage:` per docs/design/ios-ui-system.md §2.4)"
                )

        for match in TOOLBAR_ITEM_START_RE.finditer(prod_with_strings):
            block = _extract_brace_block(prod_with_strings, match.end() - 1)
            if "Button" not in block:
                continue
            has_icon = any(marker in block for marker in ICON_MARKERS)
            has_bare_string_button = (
                BUTTON_STRING_INIT_RE.search(block) is not None and "systemImage:" not in block
            )
            has_text_only_button_label = "Text(" in block and not has_icon
            if has_bare_string_button or has_text_only_button_label:
                line_no = prod_with_strings.count("\n", 0, match.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: text-only ToolbarItem Button is forbidden (use semantic SF Symbol icon per docs/design/ios-ui-system.md §1.2)"
                )

        # U7: Non-empty navigationTitle coverage + inline nav bar auto-coverage + unconditional `.principal`.
        violations.extend(_check_navigation_titles_and_principal(rel, prod_code, prod_with_strings))

        # U8: Native-glass action toolbar circular icon guards (explicit width/height frames & wide SF Symbols).
        violations.extend(_check_native_glass_toolbar_icons(rel, prod_code, prod_with_strings))

        # U9: Forbid SwiftUI's crashing `Binding(_ base: Binding<Value?>)` force-unwrapping initializer.
        for b_match in UNLABELED_BINDING_INIT_RE.finditer(prod_code):
            prev_idx = b_match.start() - 1
            while prev_idx >= 0 and prod_code[prev_idx].isspace():
                prev_idx -= 1
            if prev_idx >= 0 and prod_code[prev_idx] == ".":
                continue
            prefix = prod_code[max(0, b_match.start() - 24) : b_match.start()]
            if re.search(r"\b(?:func|init|typealias|struct|class|enum)\s+$", prefix):
                continue
            open_paren = b_match.end() - 1
            paren_block, _ = _extract_delimited_with_end(prod_code, open_paren, "(", ")")
            inner = paren_block[1:-1] if paren_block.startswith("(") and paren_block.endswith(")") else paren_block
            if not SAFE_BINDING_FIRST_ARG_RE.match(inner):
                line_no = prod_code.count("\n", 0, b_match.start()) + 1
                violations.append(
                    f"{rel}:{line_no}: forbidden `Binding(_:)` optional force-unwrapping initializer traps with EXC_BREAKPOINT during sheet dismissal (use `Binding.chogumiUnwrapped(_:fallback:)` or `Binding(get:set:)`)"
                )

    # U2: Forbid middle-dot separator characters in production UI string literals.
    if scan_middle_dots:
        prod_text = strip_debug_blocks(text)
        for line_no, literal in extract_string_literals(prod_text):
            hit = next((ch for ch in FORBIDDEN_MIDDLE_DOTS if ch in literal), None)
            if hit is not None:
                violations.append(
                    f"{rel}:{line_no}: forbidden middle-dot separator {hit!r} in UI string literal (use MetaText)"
                )

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    app_root = repo_root / "Chogumi"
    widgets_root = repo_root / "ChogumiWidgets"
    kit_sources = repo_root / "Packages" / "ChogumiKit" / "Sources"
    kit_ui = kit_sources / "ChogumiUI"

    violations: list[str] = []
    for required_rel in REQUIRED_NAV_TITLE_SCREENS:
        if not (repo_root / required_rel).exists():
            violations.append(f"{required_rel}: required navigation-title screen file is missing")

    app_file_texts: dict[str, str] = {}
    app_files_set = set(swift_files(app_root))
    ui_files = set(swift_files(app_root, widgets_root, kit_ui))
    for path in swift_files(app_root, widgets_root, kit_sources):
        rel = rel_path(path, repo_root)
        text = path.read_text(encoding="utf-8")
        if path in app_files_set:
            app_file_texts[rel] = text
        in_ui = path in ui_files
        violations.extend(
            check_text(
                rel,
                text,
                scan_middle_dots=in_ui,
                scan_raw_rgb=in_ui,
                scan_icon_buttons=in_ui,
            )
        )

    registry_text = app_file_texts.get(DESTINATION_REGISTRY_REL)
    if registry_text is None:
        violations.append(f"{DESTINATION_REGISTRY_REL}: destination registry file is missing")
    else:
        violations.extend(check_destination_registry_coverage(registry_text, app_file_texts))

    return violations


def main() -> int:
    return format_violations("ui_tokens", run())


if __name__ == "__main__":
    sys.exit(main())
