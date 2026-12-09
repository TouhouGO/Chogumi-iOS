"""Static architecture and visual contract guards for Career Story (16 chapters)."""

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

STORY_ROOT_REL = "Chogumi/Features/Career/Story"
CHAPTERS_ROOT_REL = f"{STORY_ROOT_REL}/Chapters"

EXPECTED_CHAPTER_FILES = (
    "OpeningChapter.swift",
    "DoneCountChapter.swift",
    "WatchTimeChapter.swift",
    "BookshelfChapter.swift",
    "FinishRateChapter.swift",
    "YearRingChapter.swift",
    "WatchHoursChapter.swift",
    "ChaseLagChapter.swift",
    "RatingTasteChapter.swift",
    "TopRatedChapter.swift",
    "GenreMapChapter.swift",
    "FormStampsChapter.swift",
    "NicheChapter.swift",
    "TimeMachineChapter.swift",
    "LineupChapter.swift",
    "PersonaChapter.swift",
)

CHAPTER_FORBIDDEN_PATTERNS: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"\b(?:UI)?Color\(\s*red\s*:"), "chapter views must read colors exclusively from CareerStoryTheme"),
    (re.compile(r"\bColor\.(?:black|white|gray|red|blue|orange|yellow|green|purple|pink)\b"), "chapter views must read colors exclusively from CareerStoryTheme instead of raw Color literals"),
    (re.compile(r"\bFont\.system\(\s*size\s*:"), "chapter views must read fixed poster fonts exclusively from CareerStoryTheme.Fonts"),
    (re.compile(r"\bFont\.custom\("), "chapter views must read custom fonts exclusively from CareerStoryTheme.Fonts"),
    (re.compile(r"(?:\bdesign\s*:\s*\.rounded\b|\.fontDesign\(\s*\.rounded\s*\))"), "`.rounded` is restricted strictly to CareerStoryTheme.swift"),
    (re.compile(r"\bURLSession\.shared\b"), "chapters must load images exclusively via CareerStoryCover / CachedAsyncImage"),
)

STORY_GLOBAL_FORBIDDEN_PATTERNS: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"\.repeatForever\b"), "Career Story animations must be driven deterministically by TimelineView/elapsed, never repeatForever"),
    (re.compile(r"\bURLSession\.shared\b"), "Career Story must route all network/image access through injected AppContainer providers"),
    (re.compile(r"\.rotation3DEffect\s*\("), "forbid 3D cube projection in Career Story"),
    (re.compile(r"\.brightness\s*\("), "forbid offscreen Metal brightness filter on story chapters"),
    (re.compile(r"\.onChange\s*\(\s*of:\s*\w+\.date\b"), "forbid mutating state inside TimelineView date onChange"),
)

# Small thumbnail / darkroom still art treatments that intentionally apply localized
# brightness to compact cover images rather than full-screen chapter containers.
SMALL_THUMBNAIL_BRIGHTNESS_ALLOWLIST = frozenset(
    {
        f"{STORY_ROOT_REL}/CareerStoryCover.swift",
        f"{CHAPTERS_ROOT_REL}/NicheChapter.swift",
        f"{CHAPTERS_ROOT_REL}/TimeMachineChapter.swift",
    }
)

FORBIDDEN_TA_PRONOUN_RE = re.compile(r"(?<![A-Za-z])TA(?![A-Za-z])")

REQUIRED_TOKENS_BY_FILE: dict[str, list[tuple[str, str]]] = {
    "Packages/ChogumiKit/Sources/ChogumiModel/CareerStoryModels.swift": [
        ("public enum CareerStoryDomain:", "Career Story domain enum must live in ChogumiModel"),
        ("public enum CareerStoryChapterID:", "Career Story 16-chapter enum must live in ChogumiModel"),
        ("public enum CareerStoryPlanner", "Career Story chapter ordering and availability logic must live in ChogumiModel"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/CareerStoryPresentation.swift": [
        ("public struct CareerStoryDomainCopy:", "Career Story domain copy must live in ChogumiUI"),
        ("public enum CareerStoryPresentation", "Career Story copy and accessibility derivation must live in ChogumiUI"),
        ("func accessibilitySummary(", "Career Story must provide full 16-chapter VoiceOver summary derivation"),
    ],
    f"{STORY_ROOT_REL}/CareerStoryTheme.swift": [
        ("enum CareerStoryTheme", "Career Story fixed palettes and fonts must be centralized in CareerStoryTheme"),
        ("struct CareerStoryScale", "Career Story 402x874 reference scaler must live in CareerStoryTheme"),
    ],
    f"{STORY_ROOT_REL}/CareerStoryCover.swift": [
        ("CachedAsyncImage(", "CareerStoryCover must reuse CachedAsyncImage rather than direct URL fetching"),
        ("aspectRatio", "CareerStoryCover must enforce 3:4 portrait aspect ratio container"),
    ],
    f"{STORY_ROOT_REL}/CareerStoryShareCard.swift": [
        ("ImageRenderer(", "CareerStoryShareCard must render offscreen via SwiftUI ImageRenderer"),
        ("PersonaChapter(", "CareerStoryShareCard must reuse PersonaChapter layout for 1080x1920 export"),
    ],
    f"{STORY_ROOT_REL}/CareerStoryScreen.swift": [
        ("TimelineView(", "CareerStoryScreen must drive playback and parallax transitions via TimelineView"),
        ("GlassEffectContainer(", "CareerStoryScreen top chrome icon buttons must be grouped in GlassEffectContainer"),
        (".glassEffect(.regular.interactive()", "CareerStoryScreen top chrome must use native interactive Liquid Glass"),
        ("ParallaxTransition", "CareerStoryScreen must drive flat horizontal parallax chapter transitions"),
        (".sensoryFeedback(", "CareerStoryScreen must emit native sensoryFeedback haptics"),
        (".accessibilityAdjustableAction", "CareerStoryScreen must support VoiceOver adjustable chapter stepping"),
        ("model.cancelActiveTasks()", "CareerStoryScreen must cancel in-flight model tasks on disappear"),
        ("usesSystemZoomDismiss", "CareerStoryScreen must expose usesSystemZoomDismiss to avoid double vertical-dismiss conflict with system zoom fullScreenCover"),
    ],
    f"{STORY_ROOT_REL}/CareerStoryPrimitives.swift": [
        ("CareerStoryPresentation.shouldRenderLoops(", "CareerStoryChapterContext must delegate loop pose preservation on pause to CareerStoryPresentation.shouldRenderLoops"),
    ],
    f"{STORY_ROOT_REL}/CareerStoryViewModel.swift": [
        ("CareerStoryBoundedPreloader.run(", "CareerStoryViewModel cover preloading must race an independent deadline via CareerStoryBoundedPreloader"),
        ("func cancelActiveTasks()", "CareerStoryViewModel must expose explicit task cancellation and generation invalidation for view dismissal"),
    ],
    f"{CHAPTERS_ROOT_REL}/NicheChapter.swift": [
        ("CareerStoryPresentation.nichePopularityNote(", "NicheChapter must use measured median description via CareerStoryPresentation.nichePopularityNote"),
    ],
    "Chogumi/Navigation/AppRouter.swift": [
        ("struct CareerStoryLaunchContext:", "AppRouter must model full-screen Career Story presentation context"),
        ("func presentCareerStory(", "AppRouter must expose presentCareerStory for fullScreenCover presentation"),
        ("private(set) var activeCareerStoryContext:", "AppRouter must own one Career Story presentation state"),
        ("func dismissCareerStory(matching", "AppRouter must dismiss the originating presentation without clearing a newer one"),
    ],
    "Chogumi/Features/Profile/UserProfileScreen.swift": [
        (".chogumiZoomSource(", "UserProfileScreen must bind CareerPortraitMonolithView as a zoom transition source via chogumiZoomSource"),
        (".careerMonolith(", "UserProfileScreen must key its Career monolith transition source with ChogumiTransitionSourceID.careerMonolith"),
        (".chogumiAnchoredSheetTransition(", "UserProfileScreen fullScreenCover must apply unified chogumiAnchoredSheetTransition"),
        ("kind: .fullScreenCard", "UserProfileScreen Career Story fullScreenCover transition must resolve via .fullScreenCard policy kind"),
        (".fullScreenCover(item: presentedCareerStory)", "UserProfileScreen must present Career Story at the Career monolith source"),
        ("router.presentCareerStory(", "Profile must start Career Story through AppRouter"),
        ("router.activeCareerStoryContext", "Profile must read Career Story presentation state from AppRouter"),
        ("CareerStoryScreen(", "Profile must mount Career Story"),
    ],
}


def check_story_file(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_text = strip_debug_blocks(text)
    in_chapters = rel.startswith(f"{CHAPTERS_ROOT_REL}/")

    for line_no, line in iter_code_lines(prod_text):
        for pattern, reason in STORY_GLOBAL_FORBIDDEN_PATTERNS:
            if (
                pattern.pattern == r"\.brightness\s*\("
                and rel in SMALL_THUMBNAIL_BRIGHTNESS_ALLOWLIST
            ):
                continue
            if pattern.search(line):
                violations.append(f"{rel}:{line_no}: forbidden `{pattern.pattern}` ({reason})")
        if in_chapters:
            for pattern, reason in CHAPTER_FORBIDDEN_PATTERNS:
                if pattern.search(line):
                    violations.append(f"{rel}:{line_no}: forbidden `{pattern.pattern}` ({reason})")

    for line_no, literal in extract_string_literals(prod_text):
        if FORBIDDEN_TA_PRONOUN_RE.search(literal):
            violations.append(
                f"{rel}:{line_no}: forbidden `TA` pronoun in Career Story UI copy (use target nickname or 你)"
            )

    return violations


def check_required_tokens(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_code = mask_swift(strip_debug_blocks(text), keep_strings=True)

    for token, reason in REQUIRED_TOKENS_BY_FILE.get(rel, []):
        if token not in prod_code:
            violations.append(f"{rel}: missing required `{token}` ({reason})")

    if rel in {"Chogumi/Navigation/AppDestinationRegistry.swift", "Chogumi/Shell/MainShellView.swift"}:
        if re.search(r"\bCareerStoryScreen\s*\(|case\s+\.userCareer\b", prod_code):
            violations.append(f"{rel}: Career Story presentation belongs to the profile cover")

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []

    chapters_dir = repo_root / CHAPTERS_ROOT_REL
    for filename in EXPECTED_CHAPTER_FILES:
        chapter_path = chapters_dir / filename
        if not chapter_path.exists():
            violations.append(f"{CHAPTERS_ROOT_REL}/{filename}: required Career Story chapter file is missing")

    story_dir = repo_root / STORY_ROOT_REL
    if story_dir.exists():
        for path in swift_files(story_dir):
            rel = rel_path(path, repo_root)
            violations.extend(check_story_file(rel, path.read_text(encoding="utf-8")))

    presentation_path = repo_root / "Packages/ChogumiKit/Sources/ChogumiUI/CareerStoryPresentation.swift"
    if presentation_path.exists():
        violations.extend(
            check_story_file(
                rel_path(presentation_path, repo_root),
                presentation_path.read_text(encoding="utf-8"),
            )
        )

    host_files = {"Chogumi/Navigation/AppDestinationRegistry.swift", "Chogumi/Shell/MainShellView.swift"}
    for rel in sorted(set(REQUIRED_TOKENS_BY_FILE) | host_files):
        path = repo_root / rel
        if not path.exists():
            violations.append(f"{rel}: required Career Story contract file is missing")
            continue
        violations.extend(check_required_tokens(rel, path.read_text(encoding="utf-8")))

    return violations


def main() -> int:
    return format_violations("career_story", run())


if __name__ == "__main__":
    sys.exit(main())
