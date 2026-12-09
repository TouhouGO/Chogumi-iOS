import ChogumiModel
@testable import ChogumiUI
import XCTest

final class CollectionTagEditingTests: XCTestCase {
    func testCollectionInputNormalizationSplittingAndCodePointLength() {
        XCTAssertEqual(CollectionInput.tags(in: " 热血 冒险 "), ["热血", "冒险"])
        XCTAssertEqual(CollectionInput.tags(in: "热血\u{3000}冒险"), ["热血", "冒险"])
        XCTAssertEqual(CollectionInput.tags(in: "奇幻\t治愈\n公路片"), ["奇幻", "治愈", "公路片"])
        XCTAssertEqual(CollectionInput.tags(in: "ＯＮＥＰＩＥＣＥ"), ["ONEPIECE"])
        XCTAssertEqual(CollectionInput.tags(in: "２０２６年\u{3000}动画"), ["2026年", "动画"])
        XCTAssertEqual(CollectionInput.tags(in: "  \u{3000}\n\t "), [])

        XCTAssertEqual(CollectionInput.characterLength("神"), 1)
        XCTAssertEqual(CollectionInput.characterLength("神作"), 2)
        XCTAssertEqual(CollectionInput.characterLength("😀"), 1)
        XCTAssertEqual(CollectionInput.characterLength("看完😀"), 3)

        XCTAssertEqual(CollectionInput.normalizedSuggestionTag(" 奇幻 "), "奇幻")
        XCTAssertEqual(CollectionInput.normalizedSuggestionTag("ＯＶＡ"), "OVA")
        XCTAssertNil(CollectionInput.normalizedSuggestionTag("神"))
        XCTAssertNil(CollectionInput.normalizedSuggestionTag("带 空格"))
        XCTAssertNil(CollectionInput.normalizedSuggestionTag("   "))
    }

    func testCollectionInputTagProblemPriorityAndLimits() {
        XCTAssertEqual(CollectionInput.tagProblem(in: [], adding: "神"), .tooShort)
        XCTAssertEqual(CollectionInput.tagProblem(in: [], adding: "😀"), .tooShort)
        XCTAssertNil(CollectionInput.tagProblem(in: [], adding: "神作"))
        XCTAssertEqual(CollectionInput.tagProblem(in: ["神作"], adding: "神作"), .duplicate)
        XCTAssertEqual(CollectionInput.tagProblem(in: ["ＯＶＡ"], adding: "OVA"), .duplicate)
        XCTAssertEqual(CollectionInput.tagProblem(in: ["OVA"], adding: "ＯＶＡ"), .duplicate)

        let full = (1...CollectionInput.maxTags).map { "标签\($0)" }
        XCTAssertEqual(CollectionInput.tagProblem(in: full, adding: "再来一个"), .full)
        // 已满时先判重复（静默跳过）而非满额报错，再判满额而非过短
        XCTAssertEqual(CollectionInput.tagProblem(in: full, adding: "标签1"), .duplicate)
        XCTAssertEqual(CollectionInput.tagProblem(in: full, adding: "神"), .full)
    }

    func testTagEditorCustomInputWhitespaceCommitRejectedRetentionAndPaste() {
        var state = CollectionTagEditorState(baselineTags: ["原标签"])

        // 半角空格触发提交
        state.updateInputText("热血 ")
        XCTAssertEqual(state.selectedTags, ["原标签", "热血"])
        XCTAssertEqual(state.inputText, "")
        XCTAssertNil(state.problem)
        XCTAssertTrue(state.hasUserEdited)

        // iOS 中文拼音输入法组词分隔符 U+2006（SIX-PER-EM SPACE）不得触发切词提交
        state.updateInputText("qi\u{2006}huan")
        XCTAssertEqual(state.selectedTags, ["原标签", "热血"])
        XCTAssertEqual(state.inputText, "qi\u{2006}huan")
        XCTAssertNil(state.problem)
        state.updateInputText("")

        // 全角空格同样触发提交并执行 NFKC 归一
        state.updateInputText("ＯＶＡ\u{3000}")
        XCTAssertEqual(state.selectedTags, ["原标签", "热血", "OVA"])
        XCTAssertEqual(state.inputText, "")

        // 单字标签被拒并保留回输入框，程序回写回声不得清除刚产生的错误提示
        state.updateInputText("神 ")
        XCTAssertEqual(state.selectedTags, ["原标签", "热血", "OVA"])
        XCTAssertEqual(state.inputText, "神")
        XCTAssertEqual(state.problem, .tooShort)
        XCTAssertEqual(state.problemMessage, "标签至少 2 个字")

        state.updateInputText("神")
        XCTAssertEqual(state.problem, .tooShort)

        // 用户继续输入时清除错误提示并经回车提交
        state.updateInputText("神作")
        XCTAssertNil(state.problem)
        XCTAssertTrue(state.commitInput())
        XCTAssertEqual(state.selectedTags, ["原标签", "热血", "OVA", "神作"])
        XCTAssertEqual(state.inputText, "")

        // 重复标签静默去重、不报错
        state.updateInputText("ＯＶＡ")
        XCTAssertTrue(state.commitInput())
        XCTAssertEqual(state.selectedTags, ["原标签", "热血", "OVA", "神作"])
        XCTAssertEqual(state.inputText, "")
        XCTAssertNil(state.problem)

        // 混合有效与过短标签：有效入列，过短留在输入框并返回 false 阻止误存
        state.updateInputText("治愈 神")
        XCTAssertEqual(state.selectedTags, ["原标签", "热血", "OVA", "神作", "治愈"])
        XCTAssertEqual(state.inputText, "神")
        XCTAssertFalse(state.commitInput())
        XCTAssertEqual(state.inputText, "神")
        XCTAssertEqual(state.problem, .tooShort)

        // 粘贴含过短前项的多词文本不得将前后词粘连成新词
        state.updateInputText("")
        state.updateInputText("神 旅途")
        XCTAssertEqual(state.inputText, "神 旅途")
        XCTAssertEqual(state.problem, .tooShort)
        XCTAssertFalse(state.commitInput())
        XCTAssertEqual(state.selectedTags, ["原标签", "热血", "OVA", "神作", "治愈", "旅途"])
        XCTAssertEqual(state.inputText, "神")
        XCTAssertEqual(state.problem, .tooShort)

        // 触达 10 个上限：第 10 个收下，第 11 个留回输入框并保持输入框可见
        state.updateInputText("")
        state.updateInputText("七号 八号 九号 第十 第十一 ")
        XCTAssertEqual(state.selectedTags.count, CollectionInput.maxTags)
        XCTAssertTrue(state.isFull)
        XCTAssertEqual(state.inputText, "第十一")
        XCTAssertEqual(state.problem, .full)
        XCTAssertEqual(state.problemMessage, "最多 10 个标签")
        XCTAssertTrue(state.showsInputField)

        // 移除任意标签后自动解除满额错误，清空后隐藏输入框仅在满额且无残留时生效
        state.removeTag("原标签")
        XCTAssertFalse(state.isFull)
        XCTAssertNil(state.problem)
        XCTAssertTrue(state.commitInput())
        XCTAssertTrue(state.isFull)
        XCTAssertEqual(state.inputText, "")
        XCTAssertFalse(state.showsInputField)
    }

    func testTagEditorSuggestionTogglingAndCapacityEnforcement() {
        var state = CollectionTagEditorState(baselineTags: ["奇幻"])
        XCTAssertTrue(state.containsTag("奇幻"))
        XCTAssertFalse(state.containsTag("冒险"))

        // 点选未选中建议 -> 加入
        state.toggleSuggestion("冒险")
        XCTAssertEqual(state.selectedTags, ["奇幻", "冒险"])
        XCTAssertTrue(state.containsTag("冒险"))

        // 再次点选已选中建议 -> 取消选中
        state.toggleSuggestion("奇幻")
        XCTAssertEqual(state.selectedTags, ["冒险"])
        XCTAssertFalse(state.containsTag("奇幻"))

        // NFKC 等价建议匹配并反选
        state.toggleSuggestion("ＯＶＡ")
        XCTAssertEqual(state.selectedTags, ["冒险", "OVA"])
        XCTAssertTrue(state.containsTag("ＯＶＡ"))
        state.toggleSuggestion("ＯＶＡ")
        XCTAssertEqual(state.selectedTags, ["冒险"])

        // 满额 10 个时：点未选建议提示满额，点已选建议仍可正常取消选中并清掉满额提示
        let initialTen = (1...CollectionInput.maxTags).map { "常用\($0)" }
        var fullState = CollectionTagEditorState(baselineTags: initialTen)
        fullState.toggleSuggestion("额外标签")
        XCTAssertEqual(fullState.selectedTags, initialTen)
        XCTAssertEqual(fullState.problem, .full)

        fullState.toggleSuggestion("常用3")
        XCTAssertEqual(fullState.selectedTags.count, CollectionInput.maxTags - 1)
        XCTAssertFalse(fullState.containsTag("常用3"))
        XCTAssertNil(fullState.problem)
    }

    func testTagEditorBaselineHydrationAndIndependentDirtyState() {
        var state = CollectionTagEditorState()
        func diffFor(_ tags: [String], against baselineTags: [String]) -> CollectionModify {
            let baseline = UserCollectionBo(
                subjectId: 1,
                subjectType: .anime,
                type: .doing,
                tags: baselineTags
            )
            return CollectionTagEditorState.buildSaveDiff(
                baseline: baseline,
                selectedType: .doing,
                score: 0,
                isBook: false,
                bookEpStatus: 0,
                bookVolStatus: 0,
                comment: "",
                isPrivate: false,
                tags: tags
            )
        }

        // 1. 本地缓存首包到达：同步基线与当前选中，保持未编辑且无保存差异
        state.applyBaseline(["奇幻"])
        XCTAssertEqual(state.baselineTags, ["奇幻"])
        XCTAssertEqual(state.selectedTags, ["奇幻"])
        XCTAssertFalse(state.hasUserEdited)
        XCTAssertTrue(diffFor(state.selectedTags, against: state.baselineTags).isEmpty)

        // 2. 用户尚未编辑标签时，网络刷新回包自动更新最新服务端标签
        state.applyBaseline(["奇幻", "公路片"])
        XCTAssertEqual(state.baselineTags, ["奇幻", "公路片"])
        XCTAssertEqual(state.selectedTags, ["奇幻", "公路片"])
        XCTAssertTrue(diffFor(state.selectedTags, against: state.baselineTags).isEmpty)

        // 3. 用户编辑标签后，迟到的网络刷新仅更新 baselineTags，绝不覆盖用户输入
        state.toggleSuggestion("治愈")
        XCTAssertTrue(state.hasUserEdited)
        XCTAssertFalse(diffFor(state.selectedTags, against: state.baselineTags).isEmpty)

        state.applyBaseline(["奇幻", "网页端新增"])
        XCTAssertEqual(state.baselineTags, ["奇幻", "网页端新增"])
        XCTAssertEqual(state.selectedTags, ["奇幻", "公路片", "治愈"])
        XCTAssertFalse(diffFor(state.selectedTags, against: state.baselineTags).isEmpty)

        // 4. 分步保存收藏成功但进度失败后，对账已提交基线
        state.reconcileCommittedBaseline(["奇幻", "公路片", "治愈"])
        XCTAssertEqual(state.baselineTags, ["奇幻", "公路片", "治愈"])
        XCTAssertTrue(diffFor(state.selectedTags, against: state.baselineTags).isEmpty)

        // 5. 未提交的非空输入文本由 hasPendingInput 追踪并在提交后进入保存差异
        state.updateInputText("待提交")
        XCTAssertTrue(state.hasPendingInput)
        XCTAssertTrue(state.commitInput())
        XCTAssertFalse(state.hasPendingInput)
        XCTAssertEqual(
            diffFor(state.selectedTags, against: state.baselineTags).tags,
            ["奇幻", "公路片", "治愈", "待提交"]
        )

        // 6. 服务端遗留单字标签原样保留直至用户显式删除
        var legacy = CollectionTagEditorState()
        legacy.applyBaseline(["神", "奇幻"])
        XCTAssertEqual(legacy.selectedTags, ["神", "奇幻"])
        XCTAssertTrue(diffFor(legacy.selectedTags, against: legacy.baselineTags).isEmpty)
        legacy.removeTag("神")
        XCTAssertEqual(legacy.selectedTags, ["奇幻"])
        XCTAssertEqual(diffFor(legacy.selectedTags, against: legacy.baselineTags).tags, ["奇幻"])
    }

    func testSubjectReplacementPreservesFullDetailAndSlimMetaTagSuggestions() {
        let full = SubjectBo(
            id: 425_998,
            type: .anime,
            name: "Frieren",
            nameCn: "葬送的芙莉莲",
            tags: [TagBo(name: "奇幻", count: 4_250)],
            hasFullDetail: true
        )
        let slimWithMeta = SubjectBo(
            id: 425_998,
            type: .anime,
            name: "Frieren",
            nameCn: "葬送的芙莉莲",
            metaTags: ["TV", "漫改"],
            tags: [],
            hasFullDetail: false
        )
        let slimEmpty = SubjectBo(
            id: 425_998,
            type: .anime,
            name: "Frieren",
            nameCn: "葬送的芙莉莲",
            metaTags: [],
            tags: [],
            hasFullDetail: false
        )
        let slimWithTags = SubjectBo(
            id: 425_998,
            type: .anime,
            name: "Frieren",
            nameCn: "葬送的芙莉莲",
            tags: [TagBo(name: "奇幻", count: 4_250)],
            hasFullDetail: false
        )

        XCTAssertTrue(
            CollectionTagEditorState.shouldReplaceSubject(current: nil, incoming: slimEmpty, preferIncoming: false)
        )
        // 已有完整详情时，绝不被简要快照降级
        XCTAssertFalse(
            CollectionTagEditorState.shouldReplaceSubject(current: full, incoming: slimWithTags, preferIncoming: false)
        )
        XCTAssertFalse(
            CollectionTagEditorState.shouldReplaceSubject(current: full, incoming: slimWithTags, preferIncoming: true)
        )
        // 完整详情可被来自主详情流的新完整详情刷新
        XCTAssertTrue(
            CollectionTagEditorState.shouldReplaceSubject(current: full, incoming: full, preferIncoming: true)
        )
        XCTAssertFalse(
            CollectionTagEditorState.shouldReplaceSubject(current: full, incoming: full, preferIncoming: false)
        )
        // 已有 metaTags 建议的简要快照不得被无标签的简要快照抹掉
        XCTAssertFalse(
            CollectionTagEditorState.shouldReplaceSubject(current: slimWithMeta, incoming: slimEmpty, preferIncoming: false)
        )
        XCTAssertFalse(
            CollectionTagEditorState.shouldReplaceSubject(current: slimWithMeta, incoming: slimEmpty, preferIncoming: true)
        )
        // 带标签的简要快照或完整详情可正常升级
        XCTAssertTrue(
            CollectionTagEditorState.shouldReplaceSubject(current: slimWithMeta, incoming: slimWithTags, preferIncoming: false)
        )
        XCTAssertTrue(
            CollectionTagEditorState.shouldReplaceSubject(current: slimWithMeta, incoming: full, preferIncoming: true)
        )
    }

    func testSuggestionBuildersPopularFallbackAndPersonalAggregation() {
        let subject = SubjectBo(
            id: 425_998,
            type: .anime,
            name: "Sousou no Frieren",
            nameCn: "葬送的芙莉莲",
            metaTags: ["TV", "漫改"],
            tags: [
                TagBo(name: "奇幻", count: 4_250),
                TagBo(name: "神", count: 9_999),
                TagBo(name: "ＯＶＡ", count: 120),
                TagBo(name: "OVA", count: 100),
                TagBo(name: "带 空格", count: 50),
                TagBo(name: "治愈", count: 2_100),
            ]
        )

        let popular = CollectionTagEditorState.popularSuggestions(for: subject, limit: 10)
        XCTAssertEqual(
            popular,
            [
                CollectionTagSuggestion(name: "奇幻", count: 4_250),
                CollectionTagSuggestion(name: "OVA", count: 120),
                CollectionTagSuggestion(name: "治愈", count: 2_100),
            ]
        )
        XCTAssertEqual(popular.first?.formattedCount, "4.2K")

        // subject.tags 为空时平滑回退至 metaTags（过滤不足 2 字与空白项）
        let freshSubject = SubjectBo(
            id: 999,
            type: .anime,
            name: "New Anime",
            nameCn: "新番",
            metaTags: ["TV", "燃", "原创", "TV", "2026年"],
            tags: []
        )
        let fallbackPopular = CollectionTagEditorState.popularSuggestions(for: freshSubject, limit: 10)
        XCTAssertEqual(
            fallbackPopular,
            [
                CollectionTagSuggestion(name: "TV", count: 0),
                CollectionTagSuggestion(name: "原创", count: 0),
                CollectionTagSuggestion(name: "2026年", count: 0),
            ]
        )
        XCTAssertNil(fallbackPopular.first?.formattedCount)

        // 我的常用：按部数聚合降序、NFKC 同义合并计数、过滤非法单字标签
        let collections = [
            UserCollectionBo(subjectId: 1, subjectType: .anime, type: .done, tags: ["二刷", "ＯＶＡ", "神"]),
            UserCollectionBo(subjectId: 2, subjectType: .anime, type: .done, tags: ["二刷", "OVA"]),
            UserCollectionBo(subjectId: 3, subjectType: .anime, type: .doing, tags: ["OVA", "追番"]),
        ]
        let personal = CollectionTagEditorState.personalSuggestions(from: collections, limit: 10)
        XCTAssertEqual(
            personal,
            [
                CollectionTagSuggestion(name: "OVA", count: 3),
                CollectionTagSuggestion(name: "二刷", count: 2),
                CollectionTagSuggestion(name: "追番", count: 1),
            ]
        )

        // 来源回落裁决
        XCTAssertNil(
            CollectionTagEditorState.resolvedSuggestionSource(preferred: .popular, popular: [], personal: [])
        )
        XCTAssertEqual(
            CollectionTagEditorState.resolvedSuggestionSource(preferred: .popular, popular: popular, personal: []),
            .popular
        )
        XCTAssertEqual(
            CollectionTagEditorState.resolvedSuggestionSource(preferred: .popular, popular: [], personal: personal),
            .personal
        )
        XCTAssertEqual(
            CollectionTagEditorState.resolvedSuggestionSource(preferred: .personal, popular: popular, personal: personal),
            .personal
        )
    }

    func testSaveDiffPayloadPreservesUpdatesAndClearsTags() {
        // 1. 新建收藏且未选标签：不附带多余 tags
        let newNoTags = CollectionTagEditorState.buildSaveDiff(
            baseline: nil,
            selectedType: .doing,
            score: 0,
            isBook: false,
            bookEpStatus: 0,
            bookVolStatus: 0,
            comment: "",
            isPrivate: false,
            tags: []
        )
        XCTAssertEqual(newNoTags, CollectionModify(type: .doing))

        // 2. 新建收藏且选了标签：随 POST 一并写入
        let newWithTags = CollectionTagEditorState.buildSaveDiff(
            baseline: nil,
            selectedType: .wish,
            score: 8,
            isBook: false,
            bookEpStatus: 0,
            bookVolStatus: 0,
            comment: "",
            isPrivate: false,
            tags: ["奇幻", "治愈"]
        )
        XCTAssertEqual(newWithTags, CollectionModify(type: .wish, rate: 8, tags: ["奇幻", "治愈"]))

        // 3. 已有收藏仅改评分：保留原标签且 PATCH 中 tags 为 nil（绝不重复发旧标签）
        let baseline = UserCollectionBo(
            subjectId: 425_998,
            subjectType: .anime,
            type: .doing,
            rate: 7,
            tags: ["奇幻", "原标签"],
            comment: "好看",
            isPrivate: false
        )
        let rateOnly = CollectionTagEditorState.buildSaveDiff(
            baseline: baseline,
            selectedType: .doing,
            score: 9,
            isBook: false,
            bookEpStatus: 0,
            bookVolStatus: 0,
            comment: "好看",
            isPrivate: false,
            tags: ["奇幻", "原标签"]
        )
        XCTAssertEqual(rateOnly, CollectionModify(rate: 9))
        XCTAssertNil(rateOnly.tags)

        // 4. 已有收藏仅新增标签：PATCH 只发 tags，不带 type / rate / comment
        let tagsOnly = CollectionTagEditorState.buildSaveDiff(
            baseline: baseline,
            selectedType: .doing,
            score: 7,
            isBook: false,
            bookEpStatus: 0,
            bookVolStatus: 0,
            comment: "好看",
            isPrivate: false,
            tags: ["奇幻", "原标签", "治愈"]
        )
        XCTAssertEqual(tagsOnly, CollectionModify(tags: ["奇幻", "原标签", "治愈"]))
        XCTAssertFalse(tagsOnly.isEmpty)

        // 5. 已有收藏清空全部标签：显式发送空数组 `[]` 通知服务端清空
        let cleared = CollectionTagEditorState.buildSaveDiff(
            baseline: baseline,
            selectedType: .doing,
            score: 7,
            isBook: false,
            bookEpStatus: 0,
            bookVolStatus: 0,
            comment: "好看",
            isPrivate: false,
            tags: []
        )
        XCTAssertEqual(cleared, CollectionModify(tags: []))
        XCTAssertFalse(cleared.isEmpty)

        // 6. 添加后又撤销回基线：无改动，不发空请求
        let reverted = CollectionTagEditorState.buildSaveDiff(
            baseline: baseline,
            selectedType: .doing,
            score: 7,
            isBook: false,
            bookEpStatus: 0,
            bookVolStatus: 0,
            comment: "好看",
            isPrivate: false,
            tags: ["奇幻", "原标签"]
        )
        XCTAssertTrue(reverted.isEmpty)
    }

    func testCopyAndCountFormattingHaveNoMiddleDotsAndPreserveCJKSpacing() {
        let forbiddenMiddleDots: [Character] = ["·", "•", "・", "⋅", "∙", "‧", "･"]
        var state = CollectionTagEditorState(baselineTags: ["奇幻", "治愈"])
        XCTAssertEqual(state.countText, "2 / 10")

        state.updateInputText("神 ")
        let texts = [
            state.countText,
            state.problemMessage ?? "",
            CollectionTagSuggestionSource.popular.displayTitle,
            CollectionTagSuggestionSource.personal.displayTitle,
        ]
        for text in texts {
            for dot in forbiddenMiddleDots {
                XCTAssertFalse(text.contains(dot), "Forbidden middle dot in \(text)")
            }
        }
    }
}
