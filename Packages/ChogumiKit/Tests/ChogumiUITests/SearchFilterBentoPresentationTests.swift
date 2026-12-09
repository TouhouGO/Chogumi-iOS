import ChogumiModel
@testable import ChogumiUI
import CoreGraphics
import XCTest

final class SearchFilterBentoPresentationTests: XCTestCase {
    private let forbiddenMiddleDots: [Character] = [
        "\u{00B7}", "\u{2022}", "\u{30FB}", "\u{22C5}", "\u{2219}", "\u{2027}", "\u{FF65}",
    ]

    func testDefaultSheetTitleAndAirtimeTitlesRespectNamingAndGuardRedlines() {
        XCTAssertEqual(SearchFilterBentoPresentation.defaultSheetTitle, "筛选")
        XCTAssertFalse(SearchFilterBentoPresentation.defaultSheetTitle.contains("一屏结构化筛选"))

        let titlesByType: [(SubjectType?, String)] = [
            (nil, "放送与发售时间"),
            (.anime, "放送时间"),
            (.real, "放送时间"),
            (.book, "发行时间"),
            (.game, "发行时间"),
            (.music, "发行时间"),
        ]
        for (type, expected) in titlesByType {
            let actual = SearchFilterBentoPresentation.airtimeTitle(for: type)
            XCTAssertEqual(actual, expected)
            XCTAssertFalse(actual.contains("年代"), "Airtime title must not contain '年代'")
            for dot in forbiddenMiddleDots {
                XCTAssertFalse(actual.contains(dot))
            }
        }
    }

    func testSingleOpenAccordionDrawerMutualExclusion() {
        var active: SearchFilterBentoDrawerID? = nil

        // 点按「形式」展开
        active = SearchFilterBentoPresentation.toggledDrawer(current: active, tapped: .dimension(.category))
        XCTAssertEqual(active, .dimension(.category))

        // 点按兄弟卡片「题材」：原地展开「题材」并自动收拢「形式」
        active = SearchFilterBentoPresentation.toggledDrawer(current: active, tapped: .themeWords)
        XCTAssertEqual(active, .themeWords)

        // 点按兄弟卡片「时间」：切换至 `.airtime`
        active = SearchFilterBentoPresentation.toggledDrawer(current: active, tapped: .airtime)
        XCTAssertEqual(active, .airtime)

        // 再次点按已展开的「时间」：平滑收拢为 `nil`
        active = SearchFilterBentoPresentation.toggledDrawer(current: active, tapped: .airtime)
        XCTAssertNil(active)
    }

    func testBentoSummaryFormattingUsesDoubleSpaceAndZeroMiddleDots() {
        XCTAssertEqual(
            SearchFilterBentoPresentation.formatLabelsSummary([]),
            SearchFilterBentoSummary(text: "不限", isActive: false)
        )
        XCTAssertEqual(
            SearchFilterBentoPresentation.formatLabelsSummary(["TV"]),
            SearchFilterBentoSummary(text: "TV", isActive: true)
        )
        XCTAssertEqual(
            SearchFilterBentoPresentation.formatLabelsSummary(["TV", "原创"]),
            SearchFilterBentoSummary(text: "TV  原创", isActive: true)
        )
        let overflowSummary = SearchFilterBentoPresentation.formatLabelsSummary(["科幻", "悬疑", "奇幻"])
        XCTAssertEqual(overflowSummary, SearchFilterBentoSummary(text: "科幻  悬疑 +1", isActive: true))
        for dot in forbiddenMiddleDots {
            XCTAssertFalse(overflowSummary.text.contains(dot))
        }

        // 维度摘要严格遵循词典规范顺序而非点击先后顺序
        let regionGroup = searchDimensionsFor(.anime).first { $0.dimension == .region }!
        let us = regionGroup.options.first { $0.label == "美国" }!
        let jp = regionGroup.options.first { $0.label == "日本" }!
        let eu = regionGroup.options.first { $0.label == "欧美" }!
        let kr = regionGroup.options.first { $0.label == "韩国" }!
        let dimSummary = SearchFilterBentoPresentation.dimensionSummary(
            in: regionGroup,
            selected: [kr, us, jp, eu]
        )
        XCTAssertEqual(dimSummary, SearchFilterBentoSummary(text: "日本  欧美 +2", isActive: true))

        // 题材词摘要同时覆盖词典维度题材词（如动画「科幻」「悬疑」）与精选用户标签题材词（如「异世界」）
        let animeCriteria = SearchCriteria(subjectType: .anime)
            .pickWord("悬疑", pick: .add)
            .pickWord("科幻", pick: .add)
            .pickWord("异世界", pick: .add)
            .pickWord("京都动画", pick: .add)
        XCTAssertEqual(
            SearchFilterBentoPresentation.selectedThemeWords(in: animeCriteria),
            ["异世界", "科幻", "悬疑"]
        )
        XCTAssertEqual(
            SearchFilterBentoPresentation.themeWordsSummary(in: animeCriteria),
            SearchFilterBentoSummary(text: "异世界  科幻 +1", isActive: true)
        )
        // 自定义标签输入井仅保留非题材词库标签（如「京都动画」），不与题材摘要卡重复展示「异世界」
        XCTAssertEqual(
            SearchFilterBentoPresentation.customTags(in: animeCriteria),
            [.user("京都动画")]
        )

        // 游戏的题材词全部属于 `.user` 标签，仍准确聚合进题材摘要且不混入自定义标签芯片
        let gameCriteria = SearchCriteria(subjectType: .game)
            .pickWord("魂系", pick: .add)
            .pickWord("科幻", pick: .add)
            .pickWord("FromSoftware", pick: .add)
        XCTAssertEqual(
            SearchFilterBentoPresentation.themeWordsSummary(in: gameCriteria),
            SearchFilterBentoSummary(text: "魂系  科幻", isActive: true)
        )
        XCTAssertEqual(
            SearchFilterBentoPresentation.customTags(in: gameCriteria),
            [.user("FromSoftware")]
        )
    }

    func testYearSpanRatiosAndMiniatureSparkSegmentStayWithinTrackBounds() {
        let scale = SearchAirtimeSliderScale(currentYear: 2026)

        // 未限定时间 -> 全宽静息态
        let unlimitedSpan = SearchFilterBentoPresentation.yearSpan(for: nil, scale: scale)
        XCTAssertFalse(unlimitedSpan.isActive)
        XCTAssertEqual(unlimitedSpan.startRatio, 0, accuracy: 0.0001)
        XCTAssertEqual(unlimitedSpan.endRatio, 1, accuracy: 0.0001)
        XCTAssertEqual(
            SearchFilterBentoPresentation.airtimeSummary(nil),
            SearchFilterBentoSummary(text: "不限", isActive: false)
        )

        // 单年 2024 年 4 月 -> 落点比例位于 0...1 且微缩条保留最小可见胶囊宽度并不越出右边界
        let spring2024 = SearchAirtime(startYear: 2024, endYear: 2024, month: 4)
        let singleSpan = SearchFilterBentoPresentation.yearSpan(for: spring2024, scale: scale)
        XCTAssertTrue(singleSpan.isActive)
        XCTAssertEqual(singleSpan.startRatio, singleSpan.endRatio, accuracy: 0.0001)
        XCTAssertGreaterThan(singleSpan.startRatio, 0.90)
        XCTAssertLessThan(singleSpan.endRatio, 1.0)
        XCTAssertEqual(
            SearchFilterBentoPresentation.airtimeSummary(spring2024),
            SearchFilterBentoSummary(text: "2024 年 4 月", isActive: true)
        )

        let singleSeg = singleSpan.resolvedSparkSegment(trackWidth: 72, minimumFillWidth: 8)
        XCTAssertGreaterThanOrEqual(singleSeg.offsetX, 0)
        XCTAssertEqual(singleSeg.width, 8, accuracy: 0.001)
        XCTAssertLessThanOrEqual(singleSeg.offsetX + singleSeg.width, 72.0001)

        // 最右边界单年 2027 -> 微缩光点严格钳制在轨道内部不溢出
        let maxYearSpan = SearchFilterBentoPresentation.yearSpan(
            for: SearchAirtime(startYear: 2027, endYear: 2027),
            scale: scale
        )
        let maxSeg = maxYearSpan.resolvedSparkSegment(trackWidth: 72, minimumFillWidth: 10)
        XCTAssertGreaterThanOrEqual(maxSeg.offsetX, 0)
        XCTAssertEqual(maxSeg.offsetX + maxSeg.width, 72, accuracy: 0.001)

        // 区间 2000–2020 年 -> 跨度宽度大于单年最小宽度
        let rangeSpan = SearchFilterBentoPresentation.yearSpan(
            for: SearchAirtime(startYear: 2000, endYear: 2020),
            scale: scale
        )
        let rangeSeg = rangeSpan.resolvedSparkSegment(trackWidth: 100, minimumFillWidth: 8)
        XCTAssertGreaterThan(rangeSeg.width, 20)
        XCTAssertLessThanOrEqual(rangeSeg.offsetX + rangeSeg.width, 100.0001)
    }

    func testSeasonQuickSnapMonthToggleAndSingleYearControls() {
        XCTAssertEqual(
            SearchFilterBentoPresentation.seasonPresets,
            [
                SearchAirtimeSeasonPreset(month: 1, title: "冬 1 月"),
                SearchAirtimeSeasonPreset(month: 4, title: "春 4 月"),
                SearchAirtimeSeasonPreset(month: 7, title: "夏 7 月"),
                SearchAirtimeSeasonPreset(month: 10, title: "秋 10 月"),
            ]
        )

        let scale = SearchAirtimeSliderScale(currentYear: 2026)

        // 从不限或跨年区间一键锁定单年：优先取 endYear，否则取 currentYear
        XCTAssertEqual(
            SearchFilterBentoPresentation.lockedSingleYear(from: nil, currentYear: 2026, scale: scale),
            SearchAirtime(startYear: 2026, endYear: 2026, month: nil)
        )
        XCTAssertEqual(
            SearchFilterBentoPresentation.lockedSingleYear(
                from: SearchAirtime(startYear: 2018, endYear: 2024),
                currentYear: 2026,
                scale: scale
            ),
            SearchAirtime(startYear: 2024, endYear: 2024, month: nil)
        )

        // 四季直达与 12 月矩阵共享同一月份状态：点选设值、再点取消，跨年区间忽略月份点击
        let locked2024 = SearchAirtime(startYear: 2024, endYear: 2024, month: nil)
        let pickedApr = SearchFilterBentoPresentation.toggledMonth(4, in: locked2024)
        XCTAssertEqual(pickedApr, SearchAirtime(startYear: 2024, endYear: 2024, month: 4))
        let unpickedApr = SearchFilterBentoPresentation.toggledMonth(4, in: pickedApr)
        XCTAssertEqual(unpickedApr, locked2024)

        let multiYear = SearchAirtime(startYear: 2020, endYear: 2024)
        XCTAssertEqual(SearchFilterBentoPresentation.toggledMonth(10, in: multiYear), multiYear)

        // 单年步进微调保留已选月份并在滑轨首尾年份边界钳制
        let steppedNext = SearchFilterBentoPresentation.steppedSingleYear(in: pickedApr, delta: 1, scale: scale)
        XCTAssertEqual(steppedNext, SearchAirtime(startYear: 2025, endYear: 2025, month: 4))
        let clampedTop = SearchFilterBentoPresentation.steppedSingleYear(
            in: SearchAirtime(startYear: 2027, endYear: 2027, month: 7),
            delta: 5,
            scale: scale
        )
        XCTAssertEqual(clampedTop, SearchAirtime(startYear: 2027, endYear: 2027, month: 7))
        let clampedBottom = SearchFilterBentoPresentation.steppedSingleYear(
            in: SearchAirtime(startYear: 1960, endYear: 1960, month: 1),
            delta: -5,
            scale: scale
        )
        XCTAssertEqual(clampedBottom, SearchAirtime(startYear: 1960, endYear: 1960, month: 1))
    }

    func testTagInputValidationControlStyleAndThemeOverflowPreservation() {
        XCTAssertEqual(SearchFilterBentoPresentation.validateTagInput("   "), .emptyTag)
        XCTAssertEqual(SearchFilterBentoPresentation.validateTagInput("-搞笑"), .excludedPublicTag)
        XCTAssertEqual(SearchFilterBentoPresentation.validateTagInput(" -TV "), .excludedPublicTag)
        XCTAssertNil(SearchFilterBentoPresentation.validateTagInput("京都动画"))

        let animeGroups = searchDimensionsFor(.anime)
        let categoryGroup = animeGroups.first { $0.dimension == .category }!
        let sourceGroup = animeGroups.first { $0.dimension == .source }!
        let regionGroup = animeGroups.first { $0.dimension == .region }!
        XCTAssertEqual(
            SearchFilterBentoPresentation.controlStyle(for: categoryGroup, subjectType: .anime),
            .keycapStrip
        )
        XCTAssertEqual(
            SearchFilterBentoPresentation.controlStyle(for: sourceGroup, subjectType: .anime),
            .hairlineMatrix
        )
        XCTAssertEqual(
            SearchFilterBentoPresentation.controlStyle(for: regionGroup, subjectType: .anime),
            .hairlineMatrix
        )

        // 动画 41 项题材词默认收拢前 18 项，但尾部已选词（如「职场」）保持可见，展开后展示全量
        let allAnimeThemes = themeWordsFor(.anime)
        XCTAssertGreaterThan(allAnimeThemes.count, SearchFilterBentoPresentation.collapsedThemeWordLimit)
        let criteriaWithTailTheme = SearchCriteria(subjectType: .anime).pickWord("职场", pick: .add)
        let collapsed = SearchFilterBentoPresentation.visibleThemeWords(
            words: allAnimeThemes,
            in: criteriaWithTailTheme,
            isExpanded: false
        )
        XCTAssertTrue(collapsed.canToggleExpansion)
        XCTAssertTrue(collapsed.words.contains("职场"))
        XCTAssertEqual(collapsed.words.count, SearchFilterBentoPresentation.collapsedThemeWordLimit + 1)

        let expanded = SearchFilterBentoPresentation.visibleThemeWords(
            words: allAnimeThemes,
            in: criteriaWithTailTheme,
            isExpanded: true
        )
        XCTAssertTrue(expanded.canToggleExpansion)
        XCTAssertEqual(expanded.words, allAnimeThemes)
    }

    func testMigratedDictionaryThemeUserTagRemainsIndividuallyRemovable() {
        // 在「全部」分类下输入「恋爱」与「异世界」均落入 `.user` 标签，随后切换至「动画」分类：
        // - 「恋爱」在动画中属于 `.genre` 词典维度（题材抽屉未选中它，点题材抽屉也无法移除 `.user("恋爱")`），必须保留在可移除芯片列表；
        // - 「异世界」在动画中仍解析为 `.userTag("异世界")`，由题材抽屉直接呈现与切换，故不重复进入自定义标签芯片列表。
        let migratedToAnime = SearchCriteria(subjectType: nil)
            .pickWord("恋爱", pick: .add)
            .pickWord("异世界", pick: .add)
            .withSubjectType(.anime)

        XCTAssertEqual(
            SearchFilterBentoPresentation.selectedThemeWords(in: migratedToAnime),
            ["异世界"]
        )
        XCTAssertEqual(
            SearchFilterBentoPresentation.customTags(in: migratedToAnime),
            [.user("恋爱")]
        )
    }

    func testSingleYearLockedRulerHandleDefersLockUntilDirectionResolvesAndDragsBothWays() {
        // 单年锁定（lowerIndex == upperIndex == 65）：手指按下把手原位（targetIndex == 65）时不得抢锁 `.lower`，
        // 否则向右拖动至 66 时会被 `min(targetIndex, upperIndex)` 卡死无法右移。
        let onTouchDown = SearchFilterBentoPresentation.resolveRulerActiveHandle(
            activeHandle: nil,
            lowerIndex: 65,
            upperIndex: 65,
            targetIndex: 65,
            distanceToLower: 0,
            distanceToUpper: 0
        )
        XCTAssertNil(onTouchDown)

        let draggedRight = SearchFilterBentoPresentation.resolveRulerActiveHandle(
            activeHandle: onTouchDown,
            lowerIndex: 65,
            upperIndex: 65,
            targetIndex: 66,
            distanceToLower: 0,
            distanceToUpper: 0
        )
        XCTAssertEqual(draggedRight, .upper)

        let draggedLeft = SearchFilterBentoPresentation.resolveRulerActiveHandle(
            activeHandle: onTouchDown,
            lowerIndex: 65,
            upperIndex: 65,
            targetIndex: 64,
            distanceToLower: 0,
            distanceToUpper: 0
        )
        XCTAssertEqual(draggedLeft, .lower)
    }

    func testThemeWordsDrawerSitsFirstDirectlyBelowTagSearchWellAcrossAllConcreteTypes() {
        // 凡具备题材词库的四类作品（动画、书籍、游戏、三次元），「题材」（.themeWords）必须排在所有分类维度与时间之前（index 0）
        XCTAssertEqual(
            SearchFilterBentoPresentation.orderedDrawers(for: .anime),
            [
                .themeWords,
                .dimension(.category),
                .dimension(.source),
                .dimension(.region),
                .dimension(.audience),
                .airtime,
            ]
        )
        XCTAssertEqual(
            SearchFilterBentoPresentation.orderedDrawers(for: .book),
            [
                .themeWords,
                .dimension(.category),
                .dimension(.series),
                .dimension(.source),
                .dimension(.audience),
                .dimension(.region),
                .dimension(.publicationStatus),
                .airtime,
            ]
        )
        XCTAssertEqual(
            SearchFilterBentoPresentation.orderedDrawers(for: .game),
            [
                .themeWords,
                .dimension(.category),
                .dimension(.platform),
                .dimension(.genre),
                .dimension(.audience),
                .dimension(.contentRating),
                .airtime,
            ]
        )
        XCTAssertEqual(
            SearchFilterBentoPresentation.orderedDrawers(for: .real),
            [
                .themeWords,
                .dimension(.category),
                .dimension(.region),
                .airtime,
            ]
        )

        // 音乐无题材词库：不展示空题材卡，依次为形式、来源、受众、发行时间
        XCTAssertEqual(
            SearchFilterBentoPresentation.orderedDrawers(for: .music),
            [
                .dimension(.genre),
                .dimension(.source),
                .dimension(.audience),
                .airtime,
            ]
        )

        // 全部作品（nil / .unknown）：仅保留时间抽屉（上方由类型传送门卡片引导）
        XCTAssertEqual(SearchFilterBentoPresentation.orderedDrawers(for: nil), [.airtime])
        XCTAssertEqual(SearchFilterBentoPresentation.orderedDrawers(for: .unknown), [.airtime])
    }
}
