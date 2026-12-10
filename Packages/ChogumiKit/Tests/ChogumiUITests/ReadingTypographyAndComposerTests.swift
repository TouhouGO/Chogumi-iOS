import ChogumiModel
import ChogumiUI
import SwiftUI
import XCTest

final class ReadingTypographyAndComposerTests: XCTestCase {
    private let pollMarkerURL = "https://bgm.tv/dev/app/3792"

    func testReadingMetricsHierarchyAndSingleSourceAlignment() {
        XCTAssertEqual(ChogumiReadingMetrics.horizontalMargin, 20)
        XCTAssertEqual(CommentFloorMetrics.horizontalPadding, ChogumiReadingMetrics.horizontalMargin)
        XCTAssertEqual(CommentFloorMetrics.verticalPadding, ChogumiReadingMetrics.floorVerticalPadding)
        XCTAssertEqual(CommentFloorMetrics.replyVerticalPadding, ChogumiReadingMetrics.replyVerticalPadding)
        XCTAssertEqual(CommentFloorMetrics.bodyTopGap, ChogumiReadingMetrics.floorHeaderToBodyGap)
        XCTAssertEqual(CommentFloorMetrics.replyBodyTopGap, ChogumiReadingMetrics.replyHeaderToBodyGap)
        XCTAssertEqual(CommentFloorMetrics.replyIndent, ChogumiReadingMetrics.replyIndent)
        XCTAssertEqual(CommentFloorMetrics.mainAvatarSize, ChogumiReadingMetrics.floorMainAvatarSize)
        XCTAssertEqual(CommunityLayoutMetrics.horizontalMargin, ChogumiReadingMetrics.horizontalMargin)
        XCTAssertEqual(CommunityLayoutMetrics.topicRowVerticalPadding, ChogumiReadingMetrics.communityRowVerticalPadding)
        XCTAssertEqual(TimelineLayoutMetrics.horizontalMargin, ChogumiReadingMetrics.horizontalMargin)
        XCTAssertEqual(TimelineLayoutMetrics.authorAvatarSize, ChogumiReadingMetrics.floorMainAvatarSize)

        for size in ReadingTextSize.allCases {
            let articleLS = ChogumiReadingMetrics.lineSpacing(for: size, role: .article)
            let commentLS = ChogumiReadingMetrics.lineSpacing(for: size, role: .comment)
            let compactLS = ChogumiReadingMetrics.lineSpacing(for: size, role: .compact)
            XCTAssertGreaterThan(articleLS, commentLS)
            XCTAssertGreaterThan(commentLS, compactLS)
            XCTAssertGreaterThan(compactLS, 0)
        }

        XCTAssertGreaterThan(
            ChogumiReadingMetrics.paragraphSpacing(for: .article),
            ChogumiReadingMetrics.paragraphSpacing(for: .comment)
        )
        XCTAssertGreaterThan(
            ChogumiReadingMetrics.paragraphSpacing(for: .comment),
            ChogumiReadingMetrics.paragraphSpacing(for: .compact)
        )
    }

    func testBBCodeBlockPluginClaimsTopLevelPollOnlyAndSkipsQuotedLists() {
        let pollSource = """
        正文前段

        [list]
        [*]投票：喜欢哪一话
        [*](bgm38) : 第十话
        [*](bgm124) : 第二十八话
        [*][url=\(pollMarkerURL)]投票组件[/url]
        [/list]

        [quote]
        [list]
        [*]投票：被引用投票不应被插件认领
        [*](bgm38) : 选项一
        [*](bgm124) : 选项二
        [*][url=\(pollMarkerURL)]投票组件[/url]
        [/list]
        [/quote]

        [list]
        [*]普通列表项 A
        [*]普通列表项 B
        [/list]
        """

        let plugin = AnyBBCodeBlockPlugin(
            ReactionPollBBCodePlugin(
                palette: commonReactions,
                reactions: [],
                markerURL: pollMarkerURL
            )
        )

        let docWithPlugin = BBCodeRenderDocument.build(from: pollSource, plugin: plugin)
        XCTAssertEqual(docWithPlugin.blocks.count, 4)

        if case .plugin(let block) = docWithPlugin.blocks[1] {
            XCTAssertTrue(block.id.hasPrefix("reaction-poll|"))
        } else {
            XCTFail("Expected top-level reaction poll list to be claimed by plugin, got \(docWithPlugin.blocks[1])")
        }

        if case .quote(let quoteChildren) = docWithPlugin.blocks[2],
           case .list = quoteChildren.first {
            // Expected: quoted list is NOT claimed by plugin.
        } else {
            XCTFail("Expected quoted poll list to stay a standard BBCode .list inside .quote")
        }

        if case .list = docWithPlugin.blocks[3] {
            // Expected: ordinary list falls back to .list.
        } else {
            XCTFail("Expected ordinary list to stay .list")
        }

        // Without plugin, even the poll list renders as a regular BBCode list.
        let docWithoutPlugin = BBCodeRenderDocument.build(from: pollSource, plugin: nil)
        if case .list = docWithoutPlugin.blocks[1] {
            // Expected.
        } else {
            XCTFail("Without plugin, poll markup must render as standard .list")
        }

        // Plugin block identity updates when reaction votes change.
        let votedPlugin = AnyBBCodeBlockPlugin(
            ReactionPollBBCodePlugin(
                palette: commonReactions,
                reactions: [CommentReactionBo(value: 54, others: [], selected: true)],
                markerURL: pollMarkerURL
            )
        )
        let votedDoc = BBCodeRenderDocument.build(from: pollSource, plugin: votedPlugin)
        XCTAssertNotEqual(docWithPlugin.blocks[1], votedDoc.blocks[1])
    }

    func testComposerValidationRulesAcrossAllModes() {
        let completePoll = ReactionPollDraft(
            question: "问题",
            options: [
                ReactionPollDraft.Option(reaction: 54, label: "甲"),
                ReactionPollDraft.Option(reaction: 140, label: "乙"),
            ]
        )
        let incompletePoll = ReactionPollDraft.makeNew(palette: commonReactions)

        XCTAssertFalse(
            ChogumiComposerValidation.canSubmit(
                title: "",
                titleMode: .none,
                body: "   ",
                pollDraft: nil,
                maxBodyLength: nil,
                isSending: false
            )
        )
        XCTAssertTrue(
            ChogumiComposerValidation.canSubmit(
                title: "",
                titleMode: .none,
                body: "你好 (bgm38)",
                pollDraft: nil,
                maxBodyLength: nil,
                isSending: false
            )
        )
        XCTAssertFalse(
            ChogumiComposerValidation.canSubmit(
                title: "",
                titleMode: .required(placeholder: "标题"),
                body: "有正文无标题",
                pollDraft: nil,
                maxBodyLength: nil,
                isSending: false
            )
        )
        XCTAssertTrue(
            ChogumiComposerValidation.canSubmit(
                title: "新帖标题",
                titleMode: .required(placeholder: "标题"),
                body: "",
                pollDraft: completePoll,
                maxBodyLength: nil,
                isSending: false
            )
        )
        XCTAssertFalse(
            ChogumiComposerValidation.canSubmit(
                title: "新帖标题",
                titleMode: .required(placeholder: "标题"),
                body: "有正文但投票选项未填完",
                pollDraft: incompletePoll,
                maxBodyLength: nil,
                isSending: false
            )
        )
        XCTAssertTrue(
            ChogumiComposerValidation.canSubmit(
                title: "",
                titleMode: .none,
                body: String(repeating: "あ", count: 380),
                pollDraft: nil,
                maxBodyLength: 380,
                isSending: false
            )
        )
        XCTAssertFalse(
            ChogumiComposerValidation.canSubmit(
                title: "",
                titleMode: .none,
                body: String(repeating: "あ", count: 381),
                pollDraft: nil,
                maxBodyLength: 380,
                isSending: false
            )
        )
        XCTAssertFalse(
            ChogumiComposerValidation.canSubmit(
                title: "标题",
                titleMode: .required(placeholder: "标题"),
                body: "发送中冻结",
                pollDraft: nil,
                maxBodyLength: nil,
                isSending: true
            )
        )
    }

    func testComposerPreviewTitleTapActionPreventsDisabledDeadZoneLeak() {
        XCTAssertEqual(
            ChogumiComposerValidation.previewTitleTapAction(isPreviewing: false, isSending: false),
            .passthrough
        )
        XCTAssertEqual(
            ChogumiComposerValidation.previewTitleTapAction(isPreviewing: true, isSending: false),
            .exitPreviewAndFocusTitle
        )
        XCTAssertEqual(
            ChogumiComposerValidation.previewTitleTapAction(isPreviewing: false, isSending: true),
            .absorbOnly
        )
        XCTAssertEqual(
            ChogumiComposerValidation.previewTitleTapAction(isPreviewing: true, isSending: true),
            .absorbOnly
        )
    }

    func testSmileyPickerMetadataCoversAllSevenOfficialFamilies() {
        XCTAssertEqual(SmileyCatalog.Family.allCases.count, 7)
        for family in SmileyCatalog.Family.allCases {
            XCTAssertFalse(SmileyPickerLayoutMetrics.accessibilityTitle(for: family).isEmpty)
            if family == .kaomoji {
                XCTAssertNil(SmileyPickerLayoutMetrics.representativeCode(for: family))
            } else {
                let code = SmileyPickerLayoutMetrics.representativeCode(for: family)
                XCTAssertNotNil(code)
                XCTAssertNotNil(code.flatMap(SmileyCatalog.entry(of:)))
            }
        }
        XCTAssertEqual(SmileyPickerLayoutMetrics.clampedPanelHeight(0), SmileyPickerLayoutMetrics.defaultPanelHeight)
        XCTAssertEqual(SmileyPickerLayoutMetrics.clampedPanelHeight(120), SmileyPickerLayoutMetrics.minPanelHeight)
        XCTAssertEqual(SmileyPickerLayoutMetrics.clampedPanelHeight(600), SmileyPickerLayoutMetrics.maxPanelHeight)
    }

    func testSmileyPickerSlotLayoutMaintainsConstantStageAndPreservesEditorHeight() {
        let stageHeight: CGFloat = 808
        let panelHeight = SmileyPickerLayoutMetrics.resolvedPanelHeight(
            measuredKeyboardOverlap: 312,
            stageHeight: stageHeight
        )
        XCTAssertEqual(panelHeight, 312)

        // 键盘收起与重开全过程，(liveKeyboardOverlap + visibleSlotHeight) 恒等于 panelHeight，上方编辑区高度零抖动。
        for overlap: CGFloat in [0, 64, 156, 248, 312] {
            let openVisible = SmileyPickerLayoutMetrics.visibleSlotHeight(
                isOpen: true,
                isHandingOverToKeyboard: false,
                panelHeight: panelHeight,
                liveKeyboardOverlap: overlap
            )
            XCTAssertEqual(overlap + openVisible, panelHeight, accuracy: 0.001)

            let handoverVisible = SmileyPickerLayoutMetrics.visibleSlotHeight(
                isOpen: false,
                isHandingOverToKeyboard: true,
                panelHeight: panelHeight,
                liveKeyboardOverlap: overlap
            )
            XCTAssertEqual(overlap + handoverVisible, panelHeight, accuracy: 0.001)

            let closedVisible = SmileyPickerLayoutMetrics.visibleSlotHeight(
                isOpen: false,
                isHandingOverToKeyboard: false,
                panelHeight: panelHeight,
                liveKeyboardOverlap: overlap
            )
            XCTAssertEqual(closedVisible, 0)
        }

        // 矮视口（如横屏）下严格保留至少 minPreservedUpperHeight 编辑空间，绝不把正文框挤没。
        let compactStage: CGFloat = 360
        let compactPanel = SmileyPickerLayoutMetrics.resolvedPanelHeight(
            measuredKeyboardOverlap: 312,
            stageHeight: compactStage
        )
        XCTAssertEqual(compactStage - compactPanel, SmileyPickerLayoutMetrics.minPreservedUpperHeight, accuracy: 0.001)
    }
}
