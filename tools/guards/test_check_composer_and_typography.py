"""Unit tests for tools.guards.check_composer_and_typography."""

from __future__ import annotations

import unittest

from tools.guards.check_composer_and_typography import check_file_content, run


class ComposerAndTypographyGuardTests(unittest.TestCase):
    def test_current_repository_passes(self) -> None:
        self.assertEqual(run(), [])

    def test_rejects_reaction_poll_coupling_in_bbcode_view(self) -> None:
        bad = """
        struct BBCodeView {
            let x = ReactionPoll.self
            let id = 3792
            let s = BBCodeInlineFlowLayout(horizontalSpacing: 0, lineSpacing: 4, alignment: .leading)
        }
        """
        violations = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift",
            bad,
        )
        joined = "\n".join(violations)
        self.assertIn("ReactionPoll", joined)
        self.assertIn("3792", joined)
        self.assertIn("lineSpacing", joined)

    def test_rejects_composer_clear_without_confirmation_dialog(self) -> None:
        missing = """
        public enum ChogumiComposerValidation {}
        public struct ChogumiComposerSheet<H: View> {}
        """
        violations = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/ChogumiComposerSheet.swift",
            missing,
        )
        joined = "\n".join(violations)
        self.assertIn("confirmationDialog(", joined)
        self.assertIn("role: .destructive", joined)
        self.assertIn("previewTitleTapAction(", joined)
        self.assertIn(".allowsHitTesting(tapAction == .passthrough)", joined)
        self.assertIn("exitPreview(focus: .title)", joined)

    def test_rejects_hardcoded_url_in_reaction_poll_model(self) -> None:
        bad = """
        public enum ReactionPollSpec { static let url = "https://bgm.tv/dev/app/3792" }
        public struct ReactionPoll: Sendable {}
        public struct ReactionPollDraft: Sendable {}
        let _ = BBCodeParser.interactiveLists("")
        """
        violations = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiModel/ReactionPoll.swift",
            bad,
        )
        self.assertTrue(any("https?://" in v for v in violations))

    def test_rejects_reintroducing_topic_edit_post_sheet(self) -> None:
        bad = """
        private struct TopicEditPostSheet {}
        """
        violations = check_file_content(
            "Chogumi/Features/Reader/TopicScreen.swift",
            bad,
        )
        self.assertTrue(any("TopicEditPostSheet" in v for v in violations))

    def test_rejects_turnstile_sheet_on_timeline_detail_outside_composer(self) -> None:
        bad = """
        struct TimelineDetailSheetView {
            var body: some View {
                EmptyView().sheet(isPresented: $a) { TurnstileChallengeSheet() }
            }
        }
        """
        violations = check_file_content(
            "Chogumi/Features/Community/TimelineDetailSheetView.swift",
            bad,
        )
        joined = "\n".join(violations)
        self.assertIn("TurnstileChallengeSheet", joined)
        self.assertIn("isTurnstilePresented: $model.isDetailReplyTurnstilePresented", joined)

    def test_rejects_fixed_pixel_max_height_collapsing_in_comment_floor(self) -> None:
        bad_floor = """
        struct CommentFloorBodySectionView {
            var body: some View {
                BBCodeView(source: "")
                    .frame(maxHeight: CommentFloorMetrics.collapsedBodyMaxHeight(basePointSize: 17))
            }
        }
        """
        floor_hits = check_file_content("Chogumi/Features/Shared/CommentFloorView.swift", bad_floor)
        joined_floor = "\n".join(floor_hits)
        self.assertIn("collapsedBodyMaxHeight", joined_floor)
        self.assertIn("maxHeight", joined_floor)
        self.assertIn("BBCodeCollapsePolicy.commentFloor", joined_floor)
        self.assertIn("CommentFloorCollapseTogglePresentation(", joined_floor)

        bad_pres = """
        public enum CommentFloorMetrics {
            public static func collapsedBodyMaxHeight(basePointSize: CGFloat) -> CGFloat { 100 }
        }
        """
        pres_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/CommentFloorPresentation.swift",
            bad_pres,
        )
        joined_pres = "\n".join(pres_hits)
        self.assertIn("collapsedBodyMaxHeight", joined_pres)
        self.assertIn("collapsedBodyMaxImages", joined_pres)
        self.assertIn("CommentFloorCollapseTogglePresentation", joined_pres)

        bad_bbcode = "struct BBCodeView {}\n"
        bb_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift",
            bad_bbcode,
        )
        joined_bb = "\n".join(bb_hits)
        self.assertIn("BBCodeCollapsePolicy", joined_bb)
        self.assertIn("BBCodeCollapseProjector", joined_bb)
        self.assertIn(".lineLimit(", joined_bb)
        self.assertIn("BBCodeImageLayout", joined_bb)
        self.assertIn("BBCodeFailedImageBar", joined_bb)
        self.assertIn("clearFailure", joined_bb)
        self.assertIn("defaultFailureRetentionInterval", joined_bb)

    def test_guards_popover_compact_anchor_and_sandboxed_svg_rasterizer(self) -> None:
        bad_floor = "struct CommentFloorItemView { var body: some View { EmptyView().popover(isPresented: .constant(false)) { EmptyView() } } }\n"
        floor_hits = check_file_content("Chogumi/Features/Shared/CommentFloorView.swift", bad_floor)
        joined_floor = "\n".join(floor_hits)
        self.assertIn("CommentFloorPopoverAnchor.resolve(", joined_floor)
        self.assertIn("attachmentAnchor: .rect(.rect(popoverAnchor.rect))", joined_floor)
        self.assertIn("arrowEdge: popoverAnchor.arrowEdge", joined_floor)

        bad_svg = "final class SVGRasterizer {}\n"
        svg_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiUI/SVGRasterizer.swift", bad_svg)
        joined_svg = "\n".join(svg_hits)
        self.assertIn("SVGDocumentMetadata", joined_svg)
        self.assertIn("allowsContentJavaScript = false", joined_svg)
        self.assertIn("default-src 'none'", joined_svg)
        self.assertIn("websiteDataStore = .nonPersistent()", joined_svg)

        bad_group = "struct GroupDetailScreen {}\n"
        group_hits = check_file_content("Chogumi/Features/Community/GroupDetailScreen.swift", bad_group)
        self.assertTrue(any("rendersBBCode: true" in h for h in group_hits), group_hits)

        bad_cached = "public enum DecodedImage {}\n"
        cached_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/CachedAsyncImage.swift",
            bad_cached,
        )
        joined_cached = "\n".join(cached_hits)
        self.assertIn("sourcePixelSize", joined_cached)
        self.assertIn("SVGRasterizer.shared.rasterize(", joined_cached)

    def test_rejects_empty_turnstile_tokens_competing_sheets_and_poll_context_menu(self) -> None:
        for vm_rel in (
            "Chogumi/Features/Reader/TopicViewModel.swift",
            "Chogumi/Features/Reader/BlogViewModel.swift",
            "Chogumi/Features/Reader/IndexViewModel.swift",
            "Chogumi/Features/SubjectDetail/EpisodeDiscussionSheet.swift",
            "Chogumi/Features/Mono/MonoSecondaryViewsAndSheets.swift",
        ):
            bad_vm = 'final class Dummy { func send() { repo.reply(turnstileToken: "") } }\n'
            hits = check_file_content(vm_rel, bad_vm)
            self.assertTrue(any("turnstileToken" in h for h in hits), (vm_rel, hits))

        bad_group_composer = """
        struct GroupTopicComposerSheet {
            var body: some View {
                ChogumiComposerSheet(pollPalette: commonReactions)
                    .sheet(isPresented: $model.isTurnstilePresented) {}
            }
        }
        """
        group_hits = check_file_content(
            "Chogumi/Features/Community/GroupTopicComposerSheet.swift",
            bad_group_composer,
        )
        joined_group = "\n".join(group_hits)
        self.assertIn(".sheet(item: activeNestedModal)", joined_group)
        self.assertIn("isPresented", joined_group)

        bad_poll = """
        public struct ReactionPollBBCodePlugin: BBCodeBlockPlugin {}
        public struct ChogumiReactionPollCard: View {
            public var body: some View { EmptyView().contextMenu {} }
        }
        public struct ChogumiReactionPollEditor: View {}
        """
        poll_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/ReactionPoll/ReactionPollPlugin.swift",
            bad_poll,
        )
        joined_poll = "\n".join(poll_hits)
        self.assertIn("ChogumiReactionTouchOverlay(", joined_poll)
        self.assertIn("contextMenu", joined_poll)

    def test_rejects_medium_detent_on_composer_sheets_and_requires_smiley_slot_compensation(self) -> None:
        bad_dock = """
        struct ChogumiReplyThumbDock {
            @Binding var isTurnstilePresented: Bool
            var body: some View {
                ChogumiComposerSheet()
                    .presentationDetents([.medium, .large])
            }
        }
        """
        dock_hits = check_file_content("Chogumi/Features/Shared/ReplyThumbDockView.swift", bad_dock)
        joined_dock = "\n".join(dock_hits)
        self.assertIn(".chogumiComposerSheetPresentation()", joined_dock)
        self.assertIn("presentationDetents", joined_dock)

        smiley_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/SmileyPickerView.swift",
            "public enum SmileyPickerLayoutMetrics {}",
        )
        joined_smiley = "\n".join(smiley_hits)
        self.assertIn("resolvedPanelHeight(", joined_smiley)
        self.assertIn("visibleSlotHeight(", joined_smiley)

    def test_guards_bbcode_spoiler_images_unclosed_tags_and_zero_shift_collapse(self) -> None:
        bad_bbcode = 'struct BBCodeView { let legacy = "[图片]" }\n'
        bb_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift",
            bad_bbcode,
        )
        joined_bb = "\n".join(bb_hits)
        self.assertIn("[图片]", joined_bb)
        self.assertIn("segmentsForCollapsedPureText(", joined_bb)
        self.assertIn("BBCodeMaskedImageOverlayTier", joined_bb)
        self.assertIn("visibleGalleryItems(", joined_bb)

        bad_parser = "public enum BBCodeParser {}\n"
        parser_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiModel/BBCodeParser.swift",
            bad_parser,
        )
        joined_parser = "\n".join(parser_hits)
        self.assertIn("pairedTags", joined_parser)
        self.assertIn("ImageBoundaries", joined_parser)

    def test_guards_continuous_mixed_mask_backdrop_and_rejects_isolated_smiley_mask_pills(self) -> None:
        bad_bbcode = """
        struct BBCodeSmileyView {
            var body: some View {
                ChogumiCornerShape(radius: ChogumiRadius.xs).fill(ChogumiColors.bbCodeMaskFill)
                    .background(ChogumiColors.surfaceRaised.opacity(0.6))
            }
        }
        """
        bb_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift",
            bad_bbcode,
        )
        joined_bb = "\n".join(bb_hits)
        self.assertIn("BBCodeMaskMetrics", joined_bb)
        self.assertIn("maskBackdropSlots(", joined_bb)
        self.assertIn("BBCodeInlineFlowRoleKey: LayoutValueKey", joined_bb)
        self.assertIn("BBCodeMaskMetrics.intraMaskBlockSpacing", joined_bb)
        self.assertIn("bbCodeMaskFill", joined_bb)
        self.assertIn("surfaceRaised", joined_bb)

    def test_composer_sheet_requires_teardown_input_session(self) -> None:
        hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/ChogumiComposerSheet.swift",
            "public struct ChogumiComposerSheet {}\n",
        )
        self.assertTrue(any("teardownInputSession(" in h for h in hits), hits)

    def test_guards_bbcode_tracking_pure_text_coalescing_and_overflow_wrapping(self) -> None:
        bad_bbcode = """
        struct BBCodeParagraphView {
            func render(_ lineMaxWidth: CGFloat) {
                let allowsLineWrapping = !lineMaxWidth.isFinite
                let _ = BBCodeInlineFlowLayout(horizontalSpacing: 0, lineSpacing: 6, alignment: .leading, expandsToFullWidth: true, allowsWrapping: false)
                let _ = allowsLineWrapping
            }
        }
        enum BBCodeInlineLineBreaker {
            static func attrs() -> [NSAttributedString.Key: Any] {
                [NSAttributedString.Key(kCTKernAttributeName as String): 0.2]
            }
        }
        """
        hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiUI/BBCodeView.swift",
            bad_bbcode,
        )
        joined = "\n".join(hits)
        self.assertIn("kCTKernAttributeName", joined)
        self.assertIn("allowsLineWrapping", joined)
        self.assertIn("allowsWrapping", joined)
        self.assertIn("kCTTrackingAttributeName", joined)
        self.assertIn("TextBoundaries(run.text)", joined)
        self.assertIn("span.textSlice(", joined)
        self.assertIn("static func layoutBlocks(", joined)
        self.assertIn("BBCodeInlineLineBreaker.layoutBlocks(", joined)
        self.assertIn("internal enum BBCodeInlineFlowPlanner", joined)


if __name__ == "__main__":
    unittest.main()
