"""Static architecture, motion, token, reuse, and copy guards for ProductIntro (PI1-PI5)."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from tools.guards.sources import (
    REPO_ROOT,
    extract_string_literals,
    format_violations,
    mask_swift,
    rel_path,
    strip_debug_blocks,
    swift_files,
)

PRODUCT_INTRO_DIR = "Chogumi/Features/Auth/ProductIntro"
PRESENTATION_REL = "Packages/ChogumiKit/Sources/ChogumiUI/ProductIntroPresentation.swift"
APP_CONTAINER_REL = "Chogumi/App/AppContainer.swift"
LOGIN_SCREEN_REL = "Chogumi/Features/Auth/LoginScreen.swift"

REQUIRED_INTRO_FILES = (
    f"{PRODUCT_INTRO_DIR}/ProductIntroModel.swift",
    f"{PRODUCT_INTRO_DIR}/ProductIntroHero.swift",
    f"{PRODUCT_INTRO_DIR}/ProductIntroWordmarkDot.swift",
    f"{PRODUCT_INTRO_DIR}/ProductIntroStage.swift",
)

FORBIDDEN_ANIMATION_LITERALS_RE = re.compile(
    r"\.(?:easeInOut|easeIn|easeOut|linear)\s*\(\s*duration\s*:"
    r"|\.timingCurve\s*\("
    r"|\.spring\s*\("
)
HEX_COLOR_RE = re.compile(r"(?:#[0-9A-Fa-f]{3,8}\b|\b0x[0-9A-Fa-f]{6,8}\b)")
RAW_RGB_RE = re.compile(r"\b(?:UI)?Color\s*\(\s*(?:\.[A-Za-z0-9_]+\s*,\s*)?red\s*:")
CJK_RE = re.compile(r"[\u4e00-\u9fff]")


def check_intro_file_content(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_text = strip_debug_blocks(text)
    masked = mask_swift(prod_text, keep_strings=False)
    with_strings = mask_swift(prod_text, keep_strings=True)

    # PI1: Forbid raw SwiftUI animation curve literals inside ProductIntro/.
    for match in FORBIDDEN_ANIMATION_LITERALS_RE.finditer(masked):
        line_no = masked.count("\n", 0, match.start()) + 1
        violations.append(
            f"{rel}:{line_no}: [PI1] forbidden raw animation literal `{match.group(0)}`; route animations through `ChogumiMotion` or `ProductIntroMotion`"
        )

    # PI2: Forbid parallel cover/smiley re-implementations inside ProductIntro/.
    if "CachedAsyncImage(" in masked:
        line_no = masked.count("\n", 0, masked.index("CachedAsyncImage(")) + 1
        violations.append(
            f"{rel}:{line_no}: [PI2] ProductIntro must reuse `SubjectPoster` and `CommentSmileyGraphicView` instead of direct `CachedAsyncImage`"
        )

    # PI3: Forbid hardcoded hex or raw RGB colors.
    for match in RAW_RGB_RE.finditer(masked):
        line_no = masked.count("\n", 0, match.start()) + 1
        violations.append(
            f"{rel}:{line_no}: [PI3] forbidden hardcoded RGB color inside ProductIntro (use `ChogumiColors` / `ChogumiExploreColors` / `ChogumiPortraitCrestPalette`)"
        )
    for line_no, literal in extract_string_literals(prod_text):
        if HEX_COLOR_RE.search(literal):
            violations.append(
                f"{rel}:{line_no}: [PI3] forbidden hex color literal `{literal}` inside ProductIntro"
            )
        # PI4: All user-facing Chinese copy must live exclusively in ProductIntroCopy.
        if CJK_RE.search(literal):
            violations.append(
                f"{rel}:{line_no}: [PI4] hardcoded Chinese copy `{literal}` inside ProductIntro view; centralize all copy in `ProductIntroCopy`"
            )

    _ = with_strings
    return violations


def check_presentation_file(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_text = strip_debug_blocks(text)
    masked = mask_swift(prod_text, keep_strings=False)
    for match in RAW_RGB_RE.finditer(masked):
        line_no = masked.count("\n", 0, match.start()) + 1
        violations.append(
            f"{rel}:{line_no}: [PI3] forbidden raw RGB color in `ProductIntroPresentation.swift`"
        )
    for line_no, literal in extract_string_literals(prod_text):
        if HEX_COLOR_RE.search(literal):
            violations.append(
                f"{rel}:{line_no}: [PI3] forbidden hex color literal `{literal}` in `ProductIntroPresentation.swift`"
            )
    if "public enum ProductIntroCopy" not in masked:
        violations.append(f"{rel}: [PI4] missing centralized `ProductIntroCopy` enum")
    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []

    presentation_path = repo_root / PRESENTATION_REL
    if not presentation_path.exists():
        violations.append(f"{PRESENTATION_REL}: required ProductIntro presentation file is missing")
    else:
        violations.extend(check_presentation_file(PRESENTATION_REL, presentation_path.read_text(encoding="utf-8")))

    intro_dir = repo_root / PRODUCT_INTRO_DIR
    for req_rel in REQUIRED_INTRO_FILES:
        if not (repo_root / req_rel).exists():
            violations.append(f"{req_rel}: required ProductIntro file is missing")

    combined_intro_code = ""
    for path in swift_files(intro_dir):
        rel = rel_path(path, repo_root)
        text = path.read_text(encoding="utf-8")
        violations.extend(check_intro_file_content(rel, text))
        combined_intro_code += "\n" + mask_swift(strip_debug_blocks(text), keep_strings=False)

    # PI2: Verify shared primitive reuse across ProductIntro/.
    for symbol in ("SubjectPoster(", "EpisodeKeycapSurface(", "CommentSmileyGraphicView("):
        if symbol not in combined_intro_code:
            violations.append(
                f"{PRODUCT_INTRO_DIR}: [PI2] ProductIntro must reuse shared primitive `{symbol}`"
            )

    # PI5: Verify AppContainer, LoginScreen, and flexible GeometryReader stage wiring.
    stage_rel = f"{PRODUCT_INTRO_DIR}/ProductIntroStage.swift"
    stage_path = repo_root / stage_rel
    if stage_path.exists():
        stage_code = mask_swift(strip_debug_blocks(stage_path.read_text(encoding="utf-8")), keep_strings=False)
        if "GeometryReader {" not in stage_code:
            violations.append(
                f"{stage_rel}: [PI5] ProductIntroStage must wrap its root in `GeometryReader` so fixed viewport frames never expand LaunchFlowCoordinatorView's safe-area ZStack"
            )

    app_container_path = repo_root / APP_CONTAINER_REL
    if app_container_path.exists():
        code = mask_swift(strip_debug_blocks(app_container_path.read_text(encoding="utf-8")), keep_strings=False)
        for token in ("productIntroLaunchGate.evaluate(", "markProductIntroSeen("):
            if token not in code:
                violations.append(f"{APP_CONTAINER_REL}: [PI5] missing `{token}` wiring")
    else:
        violations.append(f"{APP_CONTAINER_REL}: missing AppContainer.swift")

    login_screen_path = repo_root / LOGIN_SCREEN_REL
    if login_screen_path.exists():
        code = mask_swift(strip_debug_blocks(login_screen_path.read_text(encoding="utf-8")), keep_strings=False)
        for token in ("ProductIntroModel(", "ProductIntroStage("):
            if token not in code:
                violations.append(f"{LOGIN_SCREEN_REL}: [PI5] missing `{token}` integration")
    else:
        violations.append(f"{LOGIN_SCREEN_REL}: missing LoginScreen.swift")

    return violations


def main() -> int:
    return format_violations("product_intro", run())


if __name__ == "__main__":
    sys.exit(main())
