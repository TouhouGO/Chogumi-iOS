"""Static contract guards for unified BBCode composer, independent ReactionPoll plugin, and HIG reading typography."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from tools.guards.sources import (
    REPO_ROOT,
    format_violations,
    mask_swift,
    strip_debug_blocks,
)

REQUIRED_TOKENS_BY_FILE: dict[str, list[tuple[str, str]]] = {
    "Packages/ChogumiKit/Sources/ChogumiModel/ReactionPoll.swift": [
        ("public enum ReactionPollSpec", "ReactionPoll gadget constants must live in isolated ChogumiModel/ReactionPoll.swift"),
        ("public struct ReactionPoll:", "ReactionPoll read model must live in isolated ReactionPoll.swift"),
        ("public struct ReactionPollDraft:", "ReactionPollDraft editor model must live in isolated ReactionPoll.swift"),
        ("BBCodeParser.interactiveLists(", "ReactionPollDraft.split must scan only top-level non-quoted lists"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiNetwork/BgmWeb.swift": [
        ("public static func devAppURL(id: Int)", "dev/app URL assembly must live exclusively in ChogumiNetwork/BgmWeb.swift"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/ReadingTypographyMetrics.swift": [
        ("public enum ChogumiReadingRole:", "semantic reading roles (.article/.comment/.compact) must live in ReadingTypographyMetrics.swift"),
        ("public enum ChogumiReadingMetrics", "centralized community & reader typography metrics must live in ReadingTypographyMetrics.swift"),
        ("public nonisolated static let horizontalMargin:", "unified 20pt horizontalMargin must be defined in ChogumiReadingMetrics"),
        ("public nonisolated static func lineSpacing(", "unified Dynamic Type lineSpacing must be defined in ChogumiReadingMetrics"),
        ("public nonisolated static func paragraphSpacing(", "unified paragraphSpacing must be defined in ChogumiReadingMetrics"),
        ("public static let floorAuthorFont:", "corrected 15pt floorAuthorFont must be defined in ChogumiReadingMetrics"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/BBCodeBlockPlugin.swift": [
        ("public protocol BBCodeBlockPlugin:", "BBCode block plugin contract must be decoupled in BBCodeBlockPlugin.swift"),
        ("public struct AnyBBCodeBlockPlugin:", "type-erased BBCode block plugin wrapper must live in BBCodeBlockPlugin.swift"),
        ("chogumiBBCodeBlockPlugin", "BBCode block plugin must be injectable via EnvironmentValues"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/ReactionPoll/ReactionPollPlugin.swift": [
        ("public struct ReactionPollBBCodePlugin: BBCodeBlockPlugin", "ReactionPoll must plug into BBCodeView as an independent BBCodeBlockPlugin module"),
        ("public struct ChogumiReactionPollCard:", "ReactionPoll card view must live in independent ReactionPoll plugin module"),
        ("public struct ChogumiReactionPollEditor:", "ReactionPoll editor card must live in independent ReactionPoll plugin module"),
        ("ChogumiReactionTouchOverlay(", "ReactionPollOptionRow must use ChogumiReactionTouchOverlay so long-press opens ReactionUsersSheet directly without floor popover conflict"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift": [
        ("ChogumiReadingMetrics.lineSpacing(", "BBCodeView must apply unified ChogumiReadingMetrics.lineSpacing to both text and inline smiley rows"),
        ("ChogumiReadingMetrics.bodyTracking(", "BBCodeView must apply unified ChogumiReadingMetrics.bodyTracking"),
        ("ChogumiReadingMetrics.paragraphSpacing(", "BBCodeView must apply unified ChogumiReadingMetrics.paragraphSpacing"),
        ("ChogumiReadingMetrics.richBlockSpacing", "BBCodeView must apply unified ChogumiReadingMetrics.richBlockSpacing"),
        ("case plugin(BBCodePluginBlock)", "BBCodeView must render claimed blocks via generic BBCodePluginBlock"),
        ("allowPlugins: false", "BBCodeView must suppress block plugins inside quoted blocks"),
        ("public struct BBCodeCollapsePolicy:", "BBCode whole-line and single-intact-image collapse policy must live in BBCodeView.swift"),
        ("public enum BBCodeCollapseProjector", "BBCode AST/visual-line collapse projector must live in BBCodeView.swift"),
        (".lineLimit(", "BBCode collapsed text paragraphs must truncate at whole visual line boundaries via native .lineLimit(...)"),
        ("public enum BBCodeImageLayout", "BBCode images must size via natural-dimension and badge-aware BBCodeImageLayout without upscaling badges"),
        ("struct BBCodeFailedImageBar", "single failed BBCode images must collapse into compact BBCodeFailedImageBar instead of leaving a 16:9 gray box"),
        ("func clearFailure(forKey", "BBCodeImageAspectRatioCache must allow explicit failure invalidation for in-place retry"),
        ("defaultFailureRetentionInterval", "BBCodeImageAspectRatioCache failure entries must expire after a short TTL so transient offline errors recover"),
        ("segmentsForCollapsedPureText(", "BBCodeParagraphView must pre-trim hard-newline collapsed text to prevent CoreText CJK punctuation push-in glyph shift on expand"),
        ("public enum BBCodeMaskedImageOverlayTier:", "BBCode spoiler images must adapt overlay tiers (.full/.compact/.iconOnly) across cell sizes without clipping"),
        ("func visibleGalleryItems(", "BBCodeRenderDocument must exclude unrevealed [mask][img] spoiler images from fullscreen gallery items"),
        ("internal enum BBCodeMaskMetrics", "BBCode inline continuous mask radius and intra-mask block spacing must be centralized in BBCodeMaskMetrics"),
        ("static func maskBackdropSlots(", "BBCodeParagraphView inline smiley rows must compute unified contiguous maskBackdropSlots per maskIndex span"),
        ("private struct BBCodeInlineFlowRoleKey: LayoutValueKey", "BBCodeInlineFlowLayout must fuse contiguous masked text and smileys via BBCodeInlineFlowRoleKey backdrop spans"),
        ("BBCodeMaskMetrics.intraMaskBlockSpacing", "BBCodeBlocksStackView must apply tight intraMaskBlockSpacing between adjacent blocks sharing the same maskIndex"),
        ("kCTTrackingAttributeName", "BBCodeInlineLineBreaker must apply kCTTrackingAttributeName to match SwiftUI .tracking(...) without overriding font kerning tables"),
        ("TextBoundaries(run.text)", "文本度量时须一次建立字素边界索引，逐行断行与切片共用"),
        ("span.textSlice(", "行宽补偿与文字切片共用已索引的文本区间"),
        ("static func layoutBlocks(", "BBCodeInlineLineBreaker must coalesce contiguous pure-text runs in mixed-smiley paragraphs via layoutBlocks instead of hard-slicing pure-text lines into VStack rows"),
        ("BBCodeInlineLineBreaker.layoutBlocks(", "BBCodeParagraphView must render mixed-smiley paragraphs through coalesced layoutBlocks"),
        ("internal enum BBCodeInlineFlowPlanner", "BBCodeInlineFlowLayout must wrap overflowing smiley-line tokens via BBCodeInlineFlowPlanner so tokens never clip past bounds.maxX"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/SVGRasterizer.swift": [
        ("public struct SVGDocumentMetadata:", "SVG sniffing and intrinsic dimension parsing must live in SVGRasterizer.swift"),
        ("allowsContentJavaScript = false", "sandboxed SVG WKWebView rasterizer must disable page JavaScript"),
        ("default-src 'none'", "sandboxed SVG HTML wrapper must enforce strict CSP blocking external subresources"),
        ("websiteDataStore = .nonPersistent()", "sandboxed SVG WKWebView rasterizer must use a non-persistent data store"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/CachedAsyncImage.swift": [
        ("SVGRasterizer.shared.rasterize(", "DecodedImage.decodeAsync must support sandboxed SVG rasterization fallback"),
        ("case vectorImage(cgImage: CGImage, logicalSize: CGSize)", "DecodedImage must preserve logical point size for rasterized vector SVGs"),
        ("public var sourcePixelSize: CGSize", "DecodedImage must preserve orientation-corrected source pixel dimensions separately from downsampled pixelSize"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/SmileyPickerView.swift": [
        ("public enum SmileyPickerLayoutMetrics", "7-family Bangumi SmileyPicker metrics must live in SmileyPickerView.swift"),
        ("public struct ChogumiSmileyPicker:", "shared 7-family Bangumi SmileyPicker must live in SmileyPickerView.swift"),
        ("SmileyCatalog.Family.allCases", "ChogumiSmileyPicker must cover all 7 official Bangumi smiley families"),
        ("public nonisolated static func resolvedPanelHeight(", "SmileyPickerLayoutMetrics must clamp panel height to preserve upper editor stage"),
        ("public nonisolated static func visibleSlotHeight(", "SmileyPickerLayoutMetrics must compensate live keyboard overlap so toolbar and editor never jump or crush"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/ChogumiComposerSheet.swift": [
        ("public enum ChogumiComposerValidation", "composer submit & length validation must be centralized in ChogumiComposerValidation"),
        ("public struct ChogumiComposerSheet<", "unified iOS 26 BBCode composer sheet must live in ChogumiComposerSheet.swift"),
        ("TextEditor(text: $bodyText, selection: $textSelection)", "unified composer must use native SwiftUI TextEditor with TextSelection"),
        ("ChogumiSmileyPicker(", "unified composer must embed shared 7-family ChogumiSmileyPicker"),
        ("SmileyPickerLayoutMetrics.visibleSlotHeight(", "ChogumiComposerSheet must drive smiley slot height via SmileyPickerLayoutMetrics.visibleSlotHeight"),
        ("func chogumiComposerSheetPresentation()", "ChogumiComposerSheet must provide shared .large composer sheet presentation modifier"),
        ("ChogumiReactionPollEditor(", "unified composer must delegate reaction poll editing to independent ChogumiReactionPollEditor"),
        ("ReactionPollBBCodePlugin(", "unified composer live preview must plug in ReactionPollBBCodePlugin"),
        ("confirmationDialog(", "unified composer clear/trash button must require destructive confirmationDialog"),
        ("role: .destructive", "unified composer clear confirmation must use destructive button role"),
        ("BBCodeTextEdit(", "unified composer must wrap tags and insert smileys via ChogumiModel BBCodeTextEdit"),
        ("ChogumiComposerValidation.previewTitleTapAction(", "ChogumiComposerSheet titleFieldRow must route preview/sending taps via previewTitleTapAction to prevent disabled TextField dead zones from leaking taps into headerAccessory"),
        (".allowsHitTesting(tapAction == .passthrough)", "ChogumiComposerSheet titleFieldRow must hand off hit-testing from disabled TextField to its full-row tap overlay in preview/sending states"),
        ("exitPreview(focus: .title)", "ChogumiComposerSheet titleFieldRow tap during preview must exit preview and focus .title instead of leaking into adjacent header buttons"),
        ("teardownInputSession(", "ChogumiComposerSheet cancel and submit actions must resign focus cleanly via teardownInputSession before dismissing"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/CommentFloorPresentation.swift": [
        ("ChogumiReadingMetrics.horizontalMargin", "CommentFloorMetrics.horizontalPadding must reference ChogumiReadingMetrics.horizontalMargin"),
        ("ChogumiReadingMetrics.floorVerticalPadding", "CommentFloorMetrics.verticalPadding must reference ChogumiReadingMetrics.floorVerticalPadding"),
        ("ChogumiReadingMetrics.floorHeaderToBodyGap", "CommentFloorMetrics.bodyTopGap must reference ChogumiReadingMetrics.floorHeaderToBodyGap"),
        ("ChogumiReadingMetrics.replyIndent", "CommentFloorMetrics.replyIndent must reference ChogumiReadingMetrics.replyIndent"),
        ("collapsedBodyMaxImages", "CommentFloorMetrics must declare single-intact-image collapsedBodyMaxImages limit"),
        ("public struct CommentFloorCollapseTogglePresentation:", "CommentFloorPresentation must provide CommentFloorCollapseTogglePresentation for expand/collapse and hidden-image indicator"),
        ("public struct CommentFloorPopoverAnchor:", "CommentFloorPresentation must provide compact 1x1 vertical-arrow CommentFloorPopoverAnchor to prevent tall-floor popover clipping"),
    ],
    "Chogumi/Features/Shared/CommentFloorView.swift": [
        ("ChogumiReadingMetrics.floorAuthorFont", "CommentFloorView author name must use ChogumiReadingMetrics.floorAuthorFont"),
        ("ReactionPollBBCodePlugin(", "CommentFloorView must inject independent ReactionPollBBCodePlugin into BBCodeView"),
        ("readingRole: isOpeningPost ? .article : .comment", "CommentFloorView must apply .article role to opening posts and .comment to replies"),
        ("BBCodeCollapsePolicy.commentFloor", "CommentFloorView must delegate collapsing to whole-line & single-intact-image BBCodeCollapsePolicy.commentFloor"),
        ("CommentFloorCollapseTogglePresentation(", "CommentFloorView must format expand/collapse & hidden-image trigger via CommentFloorCollapseTogglePresentation"),
        ("CommentFloorPopoverAnchor.resolve(", "CommentFloorView must anchor long-press popover via compact CommentFloorPopoverAnchor.resolve"),
        ("attachmentAnchor: .rect(.rect(popoverAnchor.rect))", "CommentFloorView .popover must attach to compact 1x1 rect instead of full floor bounds"),
        ("arrowEdge: popoverAnchor.arrowEdge", "CommentFloorView .popover must specify explicit vertical arrowEdge to prevent side-arrow clipping"),
    ],
    "Chogumi/Features/Community/GroupDetailScreen.swift": [
        ("rendersBBCode: true", "GroupDetailScreen intro CollapsibleTextBlock must render BBCode markup"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiModel/BBCodeParser.swift": [
        ("childResult.closed, open.isEmpty", "BBCodeParser.interactiveLists must only collect truly top-level closed [list] blocks (never inside [mask]/[quote]/[b]/containers)"),
        ("private static let pairedTags: Set<String>", "BBCodeParser must guard paired tags ([mask]/[url]/[user]/[subject]) against swallowing trailing content when unclosed"),
        ("private struct ImageBoundaries", "BBCodeParser must validate [img]/[photo] leaf boundaries in O(log N) via lazy ImageBoundaries without quadratic substring slicing"),
    ],
    "Chogumi/Features/Shared/ReplyThumbDockView.swift": [
        ("ChogumiComposerSheet(", "ChogumiReplyThumbDock must present unified ChogumiComposerSheet when expanded"),
        (".chogumiComposerSheetPresentation()", "ChogumiReplyThumbDock composer sheet must lock .large detent via chogumiComposerSheetPresentation()"),
        ("ChogumiReadingMetrics.horizontalMargin", "ChogumiReplyThumbDock must align to ChogumiReadingMetrics.horizontalMargin"),
        ("TurnstileChallengeSheet(", "ChogumiReplyThumbDock must present TurnstileChallengeSheet inside the composer sheet so nested sheet presentation never stalls"),
        ("@Binding var isTurnstilePresented: Bool", "ChogumiReplyThumbDock must require non-optional Turnstile binding so no reply surface can omit verification"),
    ],
    "Chogumi/Features/Community/TimelineDetailSheetView.swift": [
        ("isTurnstilePresented: $model.isDetailReplyTurnstilePresented", "TimelineDetailSheetView must pass Turnstile presentation into ChogumiReplyThumbDock composer sheet"),
    ],
    "Chogumi/Features/Reader/TopicScreen.swift": [
        ("ChogumiComposerSheet(", "TopicScreen own-post editing must reuse unified ChogumiComposerSheet"),
        (".chogumiComposerSheetPresentation()", "TopicScreen own-post editor sheet must lock .large detent via chogumiComposerSheetPresentation()"),
        ("ChogumiReadingMetrics.horizontalMargin", "TopicScreen must use unified ChogumiReadingMetrics.horizontalMargin"),
        ("ChogumiReadingMetrics.articleTitleLineSpacing", "TopicScreen title must apply unified articleTitleLineSpacing"),
        ("isTurnstilePresented: $model.isTurnstilePresented", "TopicScreen replies must wire visible Turnstile verification"),
    ],
    "Chogumi/Features/Reader/BlogScreen.swift": [
        ("readingRole: .article", "BlogScreen body must use .article reading role"),
        ("ChogumiReadingMetrics.horizontalMargin", "BlogScreen must use unified ChogumiReadingMetrics.horizontalMargin"),
        ("ChogumiReadingMetrics.floorAuthorFont", "BlogScreen author masthead must use unified floorAuthorFont"),
        ("isTurnstilePresented: $model.isTurnstilePresented", "BlogScreen replies must wire visible Turnstile verification"),
    ],
    "Chogumi/Features/Reader/IndexScreen.swift": [
        ("rendersBBCode: true", "IndexScreen description CollapsibleTextBlock must render BBCode markup"),
        ("isTurnstilePresented: $model.isTurnstilePresented", "IndexScreen comment replies must wire visible Turnstile verification"),
    ],
    "Chogumi/Features/SubjectDetail/EpisodeDiscussionSheet.swift": [
        ("isTurnstilePresented: $model.isTurnstilePresented", "EpisodeDiscussionSheet replies must wire visible Turnstile verification"),
        ("func completeTurnstile(", "EpisodeDiscussionModel must submit replies only after Turnstile completes"),
    ],
    "Chogumi/Features/Reader/TopicViewModel.swift": [
        ("func completeTurnstile(", "TopicViewModel must submit replies only after Turnstile completes"),
    ],
    "Chogumi/Features/Reader/BlogViewModel.swift": [
        ("func completeTurnstile(", "BlogViewModel must submit replies only after Turnstile completes"),
    ],
    "Chogumi/Features/Reader/IndexViewModel.swift": [
        ("func completeTurnstile(", "IndexViewModel must submit replies only after Turnstile completes"),
    ],
    "Chogumi/Features/Community/GroupTopicComposerSheet.swift": [
        ("ChogumiComposerSheet(", "GroupTopicComposerSheet must reuse unified ChogumiComposerSheet"),
        (".chogumiComposerSheetPresentation()", "GroupTopicComposerSheet must lock .large detent via chogumiComposerSheetPresentation()"),
        ("pollPalette: commonReactions", "GroupTopicComposerSheet must enable reaction poll creation on group topics"),
        (".sheet(item: activeNestedModal)", "GroupTopicComposerSheet must consolidate group picker and Turnstile into a single .sheet(item:) modifier to prevent ancestor/descendant sheet collision"),
    ],
    "Chogumi/Features/Community/TimelineStatusComposerSheet.swift": [
        ("ChogumiComposerSheet(", "TimelineStatusComposerSheet must reuse unified ChogumiComposerSheet"),
        (".chogumiComposerSheetPresentation()", "TimelineStatusComposerSheet must lock .large detent via chogumiComposerSheetPresentation()"),
        ("maxBodyLength: timelineTextLimit", "TimelineStatusComposerSheet must enforce timeline 380-char limit in ChogumiComposerSheet"),
    ],
    "Chogumi/Features/Mono/MonoSecondaryViewsAndSheets.swift": [
        ("ChogumiComposerSheet(", "MonoReplyComposerSheet must reuse unified ChogumiComposerSheet"),
        (".chogumiComposerSheetPresentation()", "MonoReplyComposerSheet must lock .large detent via chogumiComposerSheetPresentation()"),
        ("TurnstileChallengeSheet(", "MonoReplyComposerSheet must present TurnstileChallengeSheet before submitting"),
    ],
    "Chogumi/Features/Messages/ChatBubble.swift": [
        ("readingRole: .compact", "Both chat surfaces must use .compact reading role"),
    ],
    "Chogumi/Features/Messages/ChatComposerRow.swift": [
        ("ChogumiSmileyPicker(", "The shared quick dock must embed ChogumiSmileyPicker"),
    ],
    "Chogumi/Features/Messages/PmConversationScreen.swift": [
        ("ChatSmileys(", "The quick dock must keep the shared smiley panel"),
        ("ChogumiComposerSheet(", "PmConversationScreen must support expanding into unified ChogumiComposerSheet"),
        (".chogumiComposerSheetPresentation()", "PmConversationScreen expanded composer sheet must lock .large detent via chogumiComposerSheetPresentation()"),
    ],
    "Chogumi/Features/Community/CommunityTopicRowView.swift": [
        ("CommunityLayoutMetrics.horizontalMargin", "CommunityTopicRowView must reference unified horizontalMargin"),
        ("CommunityLayoutMetrics.topicRowVerticalPadding", "CommunityTopicRowView must reference unified topicRowVerticalPadding"),
        ("ChogumiReadingMetrics.feedTitleLineSpacing", "CommunityTopicRowView title must apply unified feedTitleLineSpacing"),
    ],
    "Chogumi/Features/Community/TimelineRowView.swift": [
        ("TimelineLayoutMetrics.horizontalMargin", "TimelineRowView must reference unified horizontalMargin"),
        ("TimelineLayoutMetrics.groupVerticalPadding", "TimelineRowView must reference unified groupVerticalPadding"),
    ],
}

FORBIDDEN_PATTERNS_BY_FILE: dict[str, list[tuple[re.Pattern[str], str]]] = {
    "Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift": [
        (re.compile(r"\bReactionPoll\b"), "BBCodeView core renderer must stay gadget-agnostic; plug ReactionPoll via BBCodeBlockPlugin only"),
        (re.compile(r"\b3792\b"), "BBCodeView core renderer must never hardcode third-party gadget app IDs"),
        (re.compile(r"lineSpacing\s*:\s*4\b"), "BBCodeView inline smiley rows must derive lineSpacing from ChogumiReadingMetrics, never hardcode 4"),
        (re.compile(r'"\[图片\]"'), "BBCodeView must render [mask][img] as masked image blocks instead of degrading to literal [图片] placeholder text"),
        (
            re.compile(r"ChogumiCornerShape\s*\(\s*radius\s*:\s*ChogumiRadius\.xs\s*\)\s*\.fill\s*\(\s*ChogumiColors\.bbCodeMaskFill\s*\)"),
            "BBCodeSmileyView must never draw isolated per-smiley rounded mask pills (causes gaps between masked text and smileys); delegate to unified row maskBackdropSlots",
        ),
        (
            re.compile(r"\bsurfaceRaised\b"),
            "BBCodeSmileyView revealed masks must share unified row maskRevealedBackground instead of isolated surfaceRaised boxes",
        ),
        (
            re.compile(r"\bkCTKernAttributeName\b"),
            "BBCodeInlineLineBreaker must never use kCTKernAttributeName (overrides GPOS/CJK punctuation kerning); use kCTTrackingAttributeName",
        ),
        (
            re.compile(r"\ballowsLineWrapping\s*=\s*!lineMaxWidth\.isFinite\b"),
            "BBCodeParagraphView must never disable BBCodeInlineFlowLayout overflow wrapping when width is finite",
        ),
        (
            re.compile(r"\ballowsWrapping\s*:\s*false\b"),
            "BBCodeInlineFlowLayout must keep overflow wrapping enabled to prevent right-edge token clipping",
        ),
    ],
    "Chogumi/Features/Reader/TopicScreen.swift": [
        (re.compile(r"\bstruct\s+TopicEditPostSheet\b"), "TopicEditPostSheet must stay deleted; reuse unified ChogumiComposerSheet"),
        (re.compile(r"\.presentationDetents\s*\(\s*\[\s*\.medium\b"), "TopicScreen composer sheet must never use .medium detent (collapses and crushes editor when opening smiley picker)"),
    ],
    "Chogumi/Features/Shared/ReplyThumbDockView.swift": [
        (re.compile(r"\.presentationDetents\s*\(\s*\[\s*\.medium\b"), "ChogumiReplyThumbDock composer sheet must never use .medium detent (collapses and crushes editor when opening smiley picker)"),
    ],
    "Chogumi/Features/Community/TimelineStatusComposerSheet.swift": [
        (re.compile(r"\.presentationDetents\s*\(\s*\[\s*\.medium\b"), "TimelineStatusComposerSheet must never use .medium detent"),
    ],
    "Chogumi/Features/Messages/PmConversationScreen.swift": [
        (re.compile(r"\.presentationDetents\s*\(\s*\[\s*\.medium\b"), "PmConversationScreen expanded composer sheet must never use .medium detent"),
    ],
    "Chogumi/Features/Community/TimelineDetailSheetView.swift": [
        (re.compile(r"\bTurnstileChallengeSheet\s*\("), "TimelineDetailSheetView must not attach TurnstileChallengeSheet on the parent sheet underneath an open composer sheet"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiModel/ReactionPoll.swift": [
        (re.compile(r"https?://"), "ReactionPoll model must not hardcode site URLs; inject markerURL from ChogumiNetwork/BgmWeb"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/CommentFloorPresentation.swift": [
        (re.compile(r"\bfunc\s+collapsedBodyMaxHeight\b"), "CommentFloorMetrics must remove obsolete fixed-pixel collapsedBodyMaxHeight helper"),
    ],
    "Chogumi/Features/Shared/CommentFloorView.swift": [
        (re.compile(r"\bcollapsedBodyMaxHeight\b"), "CommentFloorView must never clip floors by fixed pixel collapsedBodyMaxHeight"),
        (re.compile(r"\.frame\s*\(\s*maxHeight\s*:"), "CommentFloorView must never clip BBCode body with fixed pixel .frame(maxHeight:)"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/ReactionPoll/ReactionPollPlugin.swift": [
        (re.compile(r"\.contextMenu\b"), "ReactionPollOptionRow must open ReactionUsersSheet directly on long-press instead of presenting a .contextMenu"),
    ],
    "Chogumi/Features/Community/GroupTopicComposerSheet.swift": [
        (re.compile(r"\.sheet\s*\(\s*isPresented\s*:"), "GroupTopicComposerSheet must not attach competing .sheet(isPresented:) modifiers; use single .sheet(item: activeNestedModal)"),
    ],
    "Chogumi/Features/Reader/TopicViewModel.swift": [
        (re.compile(r'turnstileToken\s*:\s*""'), "TopicViewModel must never submit replies with an empty turnstileToken"),
    ],
    "Chogumi/Features/Reader/BlogViewModel.swift": [
        (re.compile(r'turnstileToken\s*:\s*""'), "BlogViewModel must never submit replies with an empty turnstileToken"),
    ],
    "Chogumi/Features/Reader/IndexViewModel.swift": [
        (re.compile(r'turnstileToken\s*:\s*""'), "IndexViewModel must never submit replies with an empty turnstileToken"),
    ],
    "Chogumi/Features/SubjectDetail/EpisodeDiscussionSheet.swift": [
        (re.compile(r'turnstileToken\s*:\s*""'), "EpisodeDiscussionModel must never submit replies with an empty turnstileToken"),
    ],
    "Chogumi/Features/Mono/MonoSecondaryViewsAndSheets.swift": [
        (re.compile(r'turnstileToken\s*:\s*""'), "MonoReplyComposerSheet must never submit replies with an empty turnstileToken"),
    ],
}


def check_file_content(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_code = mask_swift(strip_debug_blocks(text), keep_strings=True)
    code_only = mask_swift(strip_debug_blocks(text), keep_strings=False)

    for token, reason in REQUIRED_TOKENS_BY_FILE.get(rel, []):
        if token not in prod_code:
            violations.append(f"{rel}: missing required `{token}` ({reason})")

    for pattern, reason in FORBIDDEN_PATTERNS_BY_FILE.get(rel, []):
        haystack = prod_code if ("http" in pattern.pattern or '"' in pattern.pattern) else code_only
        if pattern.search(haystack):
            violations.append(f"{rel}: forbidden pattern `{pattern.pattern}` ({reason})")

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []
    targets = sorted(set(REQUIRED_TOKENS_BY_FILE) | set(FORBIDDEN_PATTERNS_BY_FILE))
    for rel in targets:
        path = repo_root / rel
        if not path.exists():
            violations.append(f"{rel}: required composer/typography contract file is missing")
            continue
        violations.extend(check_file_content(rel, path.read_text(encoding="utf-8")))
    return violations


def main() -> int:
    return format_violations("composer_and_typography", run())


if __name__ == "__main__":
    sys.exit(main())
