"""Shared source discovery and Swift-aware comment/string masking for guards."""

from __future__ import annotations

from pathlib import Path
import re
from typing import Iterable, Iterator

REPO_ROOT = Path(__file__).resolve().parents[2]
APP_ROOT = REPO_ROOT / "Chogumi"
WIDGETS_ROOT = REPO_ROOT / "ChogumiWidgets"
KIT_SOURCES_ROOT = REPO_ROOT / "Packages" / "ChogumiKit" / "Sources"
KIT_UI_ROOT = KIT_SOURCES_ROOT / "ChogumiUI"
KIT_TESTS_ROOT = REPO_ROOT / "Packages" / "ChogumiKit" / "Tests"
NETROUTE_SOURCES_ROOT = REPO_ROOT / "Packages" / "ChogumiNetRoute" / "Sources"
NETROUTE_TESTS_ROOT = REPO_ROOT / "Packages" / "ChogumiNetRoute" / "Tests"
NETROUTE_GO_ROOT = REPO_ROOT / "Packages" / "ChogumiNetRoute" / "go"
DOCS_ROOT = REPO_ROOT / "docs"

_SKIP_DIR_NAMES = {".build", ".git", "DerivedData", "Pods", ".swiftpm"}
_DEBUG_TOKEN_RE = re.compile(r"(?<![A-Za-z0-9_])DEBUG\b")
_NOT_DEBUG_TOKEN_RE = re.compile(r"!\s*DEBUG\b")
_NOT_DEBUG_ONLY_RE = re.compile(r"^!\s*DEBUG$")
_DEBUG_ONLY_RE = re.compile(r"^DEBUG$")


def swift_files(*roots: Path) -> list[Path]:
    """Return sorted .swift files under the given roots, skipping build artifacts."""
    found: list[Path] = []
    for root in roots:
        if not root.exists():
            continue
        if root.is_file() and root.suffix == ".swift":
            found.append(root)
            continue
        for path in root.rglob("*.swift"):
            if any(part in _SKIP_DIR_NAMES for part in path.parts):
                continue
            found.append(path)
    return sorted(set(found))


def rel_path(path: Path, repo_root: Path = REPO_ROOT) -> str:
    try:
        return path.resolve().relative_to(repo_root.resolve()).as_posix()
    except ValueError:
        return path.as_posix()


def _classify_debug_condition(raw_condition: str) -> str:
    """Classify a Swift `#if` / `#elseif` condition with respect to `DEBUG`.

    Returns:
    - `"debug"`: branch compiles only when `DEBUG` is set (`#if DEBUG`, `#if DEBUG && ...`)
    - `"not_debug"`: branch is specifically `#if !DEBUG` (its `#else` is DEBUG-only)
    - `"other"`: unrelated conditional (e.g. `#if os(iOS)`, `#if canImport(UIKit)`)
    """
    cond = raw_condition.split("//", 1)[0].strip()
    if _DEBUG_ONLY_RE.fullmatch(cond):
        return "debug"
    if _NOT_DEBUG_ONLY_RE.fullmatch(cond):
        return "not_debug"
    if _NOT_DEBUG_TOKEN_RE.search(cond):
        return "other"
    if "||" not in cond and _DEBUG_TOKEN_RE.search(cond):
        return "debug"
    return "other"


def iter_lines_with_debug_state(text: str) -> Iterator[tuple[int, str, bool]]:
    """Yield `(1-based line_no, raw_line, is_inside_debug_only_branch)` for every line.

    Unrelated platform conditionals (`#if os(iOS) ... #else ... #endif`) never flip
    into DEBUG state on `#else`, preserving both production branches.
    """
    # Stack entries: (branch_kind_on_entry, currently_in_debug_branch)
    stack: list[tuple[str, bool]] = []
    for line_no, line in enumerate(text.splitlines(keepends=True), start=1):
        stripped = line.strip()
        if stripped.startswith("#if "):
            kind = _classify_debug_condition(stripped[4:])
            stack.append((kind, kind == "debug"))
            yield (line_no, line, any(in_dbg for _, in_dbg in stack))
            continue
        if stripped.startswith("#elseif "):
            kind = _classify_debug_condition(stripped[8:])
            if stack:
                stack[-1] = (kind, kind == "debug")
            yield (line_no, line, any(in_dbg for _, in_dbg in stack))
            continue
        if stripped.startswith("#else"):
            if stack:
                prev_kind, _ = stack[-1]
                # Only `#if !DEBUG`'s `#else` branch is DEBUG-only;
                # `#if DEBUG`'s `#else` is release, and unrelated `#if os(...)`'s `#else` is production.
                stack[-1] = ("else", prev_kind == "not_debug")
            yield (line_no, line, any(in_dbg for _, in_dbg in stack))
            continue
        if stripped.startswith("#endif"):
            in_dbg = any(flag for _, flag in stack)
            if stack:
                stack.pop()
            yield (line_no, line, in_dbg)
            continue
        yield (line_no, line, any(in_dbg for _, in_dbg in stack))


def strip_debug_blocks(text: str) -> str:
    """Blank out lines strictly inside DEBUG-only branches (preserving line numbers).

    Production branches (including `#else` of `#if os(iOS)` / `#if canImport(...)`
    and `#else` of `#if DEBUG`) are preserved intact.
    """
    out: list[str] = []
    for _, line, in_debug in iter_lines_with_debug_state(text):
        stripped = line.strip()
        if stripped.startswith(("#if ", "#elseif ", "#else", "#endif")):
            out.append(line)
        elif in_debug:
            out.append("\n" if line.endswith("\n") else "")
        else:
            out.append(line)
    return "".join(out)


def _blank_preserving_newlines(segment: str) -> str:
    return "".join("\n" if ch == "\n" else " " for ch in segment)


def mask_swift(text: str, *, keep_strings: bool = False) -> str:
    """Replace Swift comments (and optionally string literals) with spaces,
    preserving exact line numbers and character offsets.

    Handles:
    - `//` single-line comments
    - nested `/* ... */` block comments (Swift supports nesting)
    - normal `"..."`, multiline `\"\"\"...\"\"\"`, and raw `#\"...\"#` strings
    - escaped quotes inside strings
    """
    out: list[str] = []
    n = len(text)
    i = 0

    while i < n:
        ch = text[i]

        # Single-line comment
        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            j = i + 2
            while j < n and text[j] != "\n":
                j += 1
            out.append(" " * (j - i))
            i = j
            continue

        # Nested block comment
        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            depth = 1
            j = i + 2
            while j < n and depth > 0:
                if text[j] == "/" and j + 1 < n and text[j + 1] == "*":
                    depth += 1
                    j += 2
                elif text[j] == "*" and j + 1 < n and text[j + 1] == "/":
                    depth -= 1
                    j += 2
                else:
                    j += 1
            out.append(_blank_preserving_newlines(text[i:j]))
            i = j
            continue

        # String literal (optional `#` raw prefix + `"` or `"""`)
        hashes = 0
        if ch == "#":
            k = i
            while k < n and text[k] == "#":
                hashes += 1
                k += 1
            if k < n and text[k] == '"':
                start = i
                q = k
                if text[q : q + 3] == '"""':
                    end_delim = '"""' + ("#" * hashes)
                    j = q + 3
                    while j < n:
                        if hashes == 0 and text[j] == "\\" and j + 1 < n:
                            j += 2
                            continue
                        if text.startswith(end_delim, j):
                            j += len(end_delim)
                            break
                        j += 1
                else:
                    end_delim = '"' + ("#" * hashes)
                    j = q + 1
                    while j < n:
                        if hashes == 0 and text[j] == "\\" and j + 1 < n:
                            j += 2
                            continue
                        if hashes > 0 and text[j] == "\\" and text.startswith("#" * hashes, j + 1):
                            j += 1 + hashes + 1
                            continue
                        if text.startswith(end_delim, j):
                            j += len(end_delim)
                            break
                        if text[j] == "\n":
                            break
                        j += 1
                segment = text[start:j]
                out.append(segment if keep_strings else _blank_preserving_newlines(segment))
                i = j
                continue

        if ch == '"':
            start = i
            if text[i : i + 3] == '"""':
                j = i + 3
                while j < n:
                    if text[j] == "\\" and j + 1 < n:
                        j += 2
                        continue
                    if text[j : j + 3] == '"""':
                        j += 3
                        break
                    j += 1
            else:
                j = i + 1
                while j < n:
                    if text[j] == "\\" and j + 1 < n:
                        j += 2
                        continue
                    if text[j] == '"':
                        j += 1
                        break
                    if text[j] == "\n":
                        break
                    j += 1
            segment = text[start:j]
            out.append(segment if keep_strings else _blank_preserving_newlines(segment))
            i = j
            continue

        out.append(ch)
        i += 1

    return "".join(out)


def extract_string_literals(text: str) -> Iterator[tuple[int, str]]:
    """Yield `(line_number, raw_literal_content)` for every Swift string literal
    outside comments."""
    no_comments = mask_swift(text, keep_strings=True)
    n = len(no_comments)
    i = 0
    line = 1

    while i < n:
        ch = no_comments[i]
        if ch == "\n":
            line += 1
            i += 1
            continue

        hashes = 0
        if ch == "#":
            k = i
            while k < n and no_comments[k] == "#":
                hashes += 1
                k += 1
            if k < n and no_comments[k] == '"':
                start_line = line
                q = k
                if no_comments[q : q + 3] == '"""':
                    end_delim = '"""' + ("#" * hashes)
                    j = q + 3
                    while j < n:
                        if no_comments[j] == "\n":
                            line += 1
                        if hashes == 0 and no_comments[j] == "\\" and j + 1 < n:
                            if no_comments[j + 1] == "\n":
                                line += 1
                            j += 2
                            continue
                        if no_comments.startswith(end_delim, j):
                            yield (start_line, no_comments[q + 3 : j])
                            j += len(end_delim)
                            break
                        j += 1
                    i = j
                    continue
                else:
                    end_delim = '"' + ("#" * hashes)
                    j = q + 1
                    while j < n:
                        if hashes == 0 and no_comments[j] == "\\" and j + 1 < n:
                            j += 2
                            continue
                        if no_comments.startswith(end_delim, j):
                            yield (start_line, no_comments[q + 1 : j])
                            j += len(end_delim)
                            break
                        if no_comments[j] == "\n":
                            break
                        j += 1
                    i = j
                    continue

        if ch == '"':
            start_line = line
            if no_comments[i : i + 3] == '"""':
                j = i + 3
                while j < n:
                    if no_comments[j] == "\n":
                        line += 1
                    if no_comments[j] == "\\" and j + 1 < n:
                        if no_comments[j + 1] == "\n":
                            line += 1
                        j += 2
                        continue
                    if no_comments[j : j + 3] == '"""':
                        yield (start_line, no_comments[i + 3 : j])
                        j += 3
                        break
                    j += 1
                i = j
                continue
            else:
                j = i + 1
                while j < n:
                    if no_comments[j] == "\\" and j + 1 < n:
                        j += 2
                        continue
                    if no_comments[j] == '"':
                        yield (start_line, no_comments[i + 1 : j])
                        j += 1
                        break
                    if no_comments[j] == "\n":
                        break
                    j += 1
                i = j
                continue

        i += 1


def iter_code_lines(text: str, *, keep_strings: bool = False) -> Iterator[tuple[int, str]]:
    """Yield `(1-based line_no, masked_line)` with comments (and strings) masked."""
    masked = mask_swift(text, keep_strings=keep_strings)
    for idx, line in enumerate(masked.splitlines(), start=1):
        yield (idx, line)


def swift_call_arguments(code: str, opening: int) -> str:
    """Arguments of a call in masked Swift source, including nested calls."""
    depth = 1
    for i in range(opening + 1, len(code)):
        if code[i] == "(":
            depth += 1
        elif code[i] == ")":
            depth -= 1
            if depth == 0:
                return code[opening + 1:i]
    return ""


def format_violations(guard_name: str, violations: Iterable[str]) -> int:
    items = list(violations)
    if not items:
        print(f"[guard:{guard_name}] OK")
        return 0
    print(f"[guard:{guard_name}] FAILED ({len(items)} violation(s)):")
    for item in items:
        print(f"  - {item}")
    return 1
