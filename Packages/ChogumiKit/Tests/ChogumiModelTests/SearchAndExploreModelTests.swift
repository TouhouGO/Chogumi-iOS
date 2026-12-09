@testable import ChogumiModel
import Foundation
import XCTest

final class SearchAndExploreModelTests: XCTestCase {
    func testSearchCriteriaRoutingSortsAndNormalization() {
        // 空条件未激活，排序栏为空（默认 effectiveSort 回落为 .collects）
        let empty = SearchCriteria()
        XCTAssertFalse(empty.isActive)
        XCTAssertFalse(empty.isPinnable)
        XCTAssertFalse(empty.isTagBrowse)
        XCTAssertFalse(empty.isCategoryBrowse)
        XCTAssertEqual(empty.searchSource, .search)
        XCTAssertTrue(empty.availableSorts.isEmpty)
        XCTAssertTrue(empty.orderedAvailableSorts.isEmpty)
        XCTAssertEqual(empty.effectiveSort, .collects)

        // 带类型 + 维度 + 单年：纯分类浏览，选 .date/.trends/.title 时走 GET /p1/subjects
        let tvOption = searchDimensionOptionFor(type: .anime, metaTag: "TV")!.option
        let browseCriteria = SearchCriteria(
            subjectType: .anime,
            sort: .date,
            filters: SearchFilters(
                dimensions: [.category: [tvOption]],
                tags: [.publicTag("原创")],
                airtime: SearchAirtime(startYear: 2024, endYear: 2024, month: 10)
            )
        )
        XCTAssertTrue(browseCriteria.isActive)
        XCTAssertTrue(browseCriteria.isPinnable)
        XCTAssertFalse(browseCriteria.isTagBrowse)
        XCTAssertTrue(browseCriteria.isCategoryBrowse)
        XCTAssertEqual(browseCriteria.searchSource, .browse)
        XCTAssertEqual(browseCriteria.orderedAvailableSorts, [.rank, .trends, .collects, .date, .title])

        // 纯用户标签浏览（具体类型 + 单一 user 标签）：主站支持 rank/collects/date/title，无 trends；日期排序走 browse
        let tagBrowse = tagSearchCriteria(type: .anime, value: " 京阿尼 ", source: .user)!
        XCTAssertTrue(tagBrowse.isActive)
        XCTAssertTrue(tagBrowse.isTagBrowse)
        XCTAssertFalse(tagBrowse.isCategoryBrowse)
        XCTAssertEqual(tagBrowse.availableSorts, [.rank, .collects, .date, .title])
        // 默认 sort = .collects 走搜索；切为 .trends 回落 .collects 仍走搜索；切为 .date 走 browse
        XCTAssertEqual(tagBrowse.searchSource, .search)
        var tagTrends = tagBrowse
        tagTrends.sort = .trends
        XCTAssertEqual(tagTrends.effectiveSort, .collects)
        XCTAssertEqual(tagTrends.searchSource, .search)
        var tagDate = tagBrowse
        tagDate.sort = .date
        XCTAssertEqual(tagDate.effectiveSort, .date)
        XCTAssertEqual(tagDate.searchSource, .browse)

        // 多年份范围强制走带时间搜索且禁止 trends / date / title
        let multiYear = SearchCriteria(
            subjectType: .anime,
            sort: .date,
            filters: SearchFilters(airtime: SearchAirtime(startYear: 2010, endYear: 2019))
        )
        XCTAssertFalse(multiYear.isCategoryBrowse)
        XCTAssertEqual(multiYear.availableSorts, [.rank, .collects])
        XCTAssertEqual(multiYear.effectiveSort, .collects)
        XCTAssertEqual(multiYear.searchSource, .datedSearch)

        // 有关键词时排序栏为空，无时间条件走 /p1/search/subjects；带时间条件走 /v0/search/subjects
        let keywordSearch = SearchCriteria(query: "  Frieren ", subjectType: .anime, sort: .date)
        XCTAssertEqual(keywordSearch.searchSource, .search)
        var datedKeyword = keywordSearch
        datedKeyword.filters.airtime = SearchAirtime(startYear: 2023, endYear: 2023)
        XCTAssertEqual(datedKeyword.searchSource, .datedSearch)
        guard case .valid(let normalizedKeyword) = normalizeSearchCriteria(datedKeyword) else {
            return XCTFail("Expected valid normalized criteria")
        }
        XCTAssertEqual(normalizedKeyword.query, "Frieren")
        XCTAssertFalse(normalizedKeyword.isPinnable)
    }

    func testNormalizationValidationErrorsAndTagDeduplication() {
        let outOfRange = SearchCriteria(
            subjectType: .anime,
            filters: SearchFilters(airtime: SearchAirtime(startYear: 2025, endYear: 2020))
        )
        if case .invalid(let errors) = normalizeSearchCriteria(outOfRange) {
            XCTAssertTrue(errors.contains(SearchValidationError(reason: .outOfRange)))
        } else {
            XCTFail("Expected outOfRange validation error")
        }

        let excludedPublic = SearchCriteria(
            filters: SearchFilters(tags: [.publicTag("-nsfw")])
        )
        if case .invalid(let errors) = normalizeSearchCriteria(excludedPublic) {
            XCTAssertTrue(errors.contains(SearchValidationError(reason: .excludedPublicTag)))
        } else {
            XCTFail("Expected excludedPublicTag validation error")
        }

        let emptyTag = SearchCriteria(filters: SearchFilters(tags: [.user("   ")]))
        if case .invalid(let errors) = normalizeSearchCriteria(emptyTag) {
            XCTAssertTrue(errors.contains(SearchValidationError(reason: .emptyTag)))
        } else {
            XCTFail("Expected emptyTag validation error")
        }

        let dupTags = SearchCriteria(
            subjectType: .anime,
            filters: SearchFilters(tags: [.publicTag("科幻"), .publicTag(" 科幻 "), .user("科幻")])
        )
        guard case .valid(let normalized) = normalizeSearchCriteria(dupTags) else {
            return XCTFail("Expected valid deduplicated tags")
        }
        XCTAssertEqual(normalized.filters.tags, [.publicTag("科幻"), .user("科幻")])
    }

    func testPresetKeyCanonicalizationTypeSwitchAndWordPicking() {
        let tvOption = searchDimensionOptionFor(type: .anime, metaTag: "TV")!.option
        let jpOption = searchDimensionOptionFor(type: .anime, metaTag: "日本")!.option

        let a = SearchCriteria(
            query: "  测试  ",
            subjectType: .anime,
            sort: .rank,
            filters: SearchFilters(
                dimensions: [.region: [jpOption], .category: [tvOption]],
                tags: [.user("京阿尼"), .publicTag("奇幻")],
                airtime: SearchAirtime(startYear: 2020, endYear: 2029)
            )
        )
        let b = SearchCriteria(
            query: "另一关键词",
            subjectType: .anime,
            sort: .rank,
            filters: SearchFilters(
                dimensions: [.category: [tvOption], .region: [jpOption]],
                tags: [.publicTag("奇幻"), .user("京阿尼")],
                airtime: SearchAirtime(startYear: 2020, endYear: 2029)
            )
        )
        XCTAssertEqual(a.presetKey(), b.presetKey())

        // 切换类型：在两类型间共用维度/标签保留，独有维度清空
        let toGame = a.withSubjectType(.game)
        XCTAssertEqual(toGame.subjectType, .game)
        XCTAssertNil(toGame.filters.dimensions[.region])
        XCTAssertNil(toGame.filters.dimensions[.category])
        XCTAssertEqual(toGame.filters.airtime, a.filters.airtime)

        // toggle 题材词在 theme 表内会开关，add 对非词典词写入 user tag
        let pickedTheme = SearchCriteria(subjectType: .anime).pickWord("科幻", pick: .toggle)
        XCTAssertTrue(pickedTheme.isWordSelected("科幻"))
        let unpicked = pickedTheme.pickWord("科幻", pick: .toggle)
        XCTAssertFalse(unpicked.isWordSelected("科幻"))

        let withUserWord = SearchCriteria(subjectType: .anime).pickWord("京都动画", pick: .add)
        XCTAssertTrue(withUserWord.filters.tags.contains(.user("京都动画")))

        // resolveTagInput 优先命中维度 label 或 metaTag
        XCTAssertEqual(resolveTagInput(type: .anime, text: "TV"), .dimension(.category, tvOption))
        XCTAssertEqual(resolveTagInput(type: .anime, text: "京阿尼"), .userTag("京阿尼"))
    }

    func testDimensionsAndThemesCoverAllContentDomains() {
        for type in SubjectType.contentDomains {
            let dims = searchDimensionsFor(type)
            XCTAssertFalse(dims.isEmpty, "Missing dimensions for \(type)")
        }
        // 音乐无题材区，其余 4 类有题材区
        XCTAssertFalse(themeWordsFor(.anime).isEmpty)
        XCTAssertFalse(themeWordsFor(.book).isEmpty)
        XCTAssertFalse(themeWordsFor(.game).isEmpty)
        XCTAssertTrue(themeWordsFor(.music).isEmpty)
        XCTAssertFalse(themeWordsFor(.real).isEmpty)

        XCTAssertTrue(searchDimensionsFor(.unknown).isEmpty)
        XCTAssertEqual(dimensionSelectionMode(type: .anime, dimension: .category), .single)
        XCTAssertEqual(dimensionSelectionMode(type: .anime, dimension: .source), .single)
        XCTAssertEqual(dimensionSelectionMode(type: .music, dimension: .source), .multi)
        XCTAssertEqual(dimensionSelectionMode(type: .book, dimension: .theme), .multi)
        XCTAssertEqual(dimensionSelectionMode(type: .game, dimension: .platform), .multi)
    }

    func testSearchFormReducerAndFilterSuggestions() {
        let initial = SearchForm(
            draftQuery: "",
            applied: SearchCriteria(subjectType: .anime, sort: .rank)
        )
        let r1 = reduceSearchForm(initial, intent: .queryChanged("Bocchi"))
        XCTAssertEqual(r1.form.draftQuery, "Bocchi")
        XCTAssertFalse(r1.submit)

        let r2 = reduceSearchForm(r1.form, intent: .searchSubmitted)
        XCTAssertTrue(r2.submit)
        XCTAssertTrue(r2.writeHistory)
        XCTAssertEqual(r2.form.applied.query, "Bocchi")

        // 打开筛选面板修改草稿 -> 取消丢弃 -> 再打开修改后保存生效
        let rOpen = reduceSearchForm(r2.form, intent: .filtersOpened)
        XCTAssertNotNil(rOpen.form.filterDraft)
        let tvOption = searchDimensionOptionFor(type: .anime, metaTag: "TV")!.option
        let rDim = reduceSearchForm(rOpen.form, intent: .draftDimensionToggled(.category, tvOption))
        let rDismiss = reduceSearchForm(rDim.form, intent: .filtersDismissed)
        XCTAssertNil(rDismiss.form.filterDraft)
        XCTAssertTrue(rDismiss.form.applied.filters.dimensions.isEmpty)

        let rOpen2 = reduceSearchForm(rDismiss.form, intent: .filtersOpened)
        let rWord = reduceSearchForm(rOpen2.form, intent: .draftWordPicked("校园", .toggle))
        let rAirtime = reduceSearchForm(rWord.form, intent: .draftAirtimeChanged(SearchAirtime(startYear: 2022, endYear: 2022)))
        let rSave = reduceSearchForm(rAirtime.form, intent: .filtersSaved)
        XCTAssertTrue(rSave.submit)
        XCTAssertNil(rSave.form.filterDraft)
        XCTAssertEqual(rSave.form.applied.filters.airtime?.startYear, 2022)
        XCTAssertTrue(rSave.form.applied.isWordSelected("校园"))

        // 历史点击仅触发 submit 不重复写历史；切换作用域
        let rHist = reduceSearchForm(rSave.form, intent: .historyClicked("孤独摇滚"))
        XCTAssertTrue(rHist.submit)
        XCTAssertFalse(rHist.writeHistory)
        XCTAssertEqual(rHist.form.applied.query, "孤独摇滚")

        let rScope = reduceSearchForm(rHist.form, intent: .scopeChanged(.character))
        XCTAssertTrue(rScope.submit)
        XCTAssertEqual(rScope.form.scope, .character)

        let rClear = reduceSearchForm(rScope.form, intent: .queryCleared)
        XCTAssertEqual(rClear.form.draftQuery, "")
        XCTAssertEqual(rClear.form.applied.query, "")

        // filterSuggestions: 精确匹配排前，最多 8 条，目录词跳过重名
        let catalog = (1...20).map { TagCatalogEntry(name: "科幻\($0)", count: 100 - $0, rank: $0) }
            + [TagCatalogEntry(name: "科幻", count: 9999, rank: 0)]
        let suggestions = filterSuggestions(subjectType: .anime, raw: "科幻", catalog: catalog) ?? []
        XCTAssertLessThanOrEqual(suggestions.count, filterSuggestionLimit)
        XCTAssertEqual(suggestions.first?.label, "科幻")
        XCTAssertEqual(suggestions.filter { $0.label == "科幻" }.count, 1)
    }

    func testSubjectHelpersExplicitAdultTagAndFormatting() {
        XCTAssertTrue(isExplicitAdultTag("里番"))
        XCTAssertTrue(isExplicitAdultTag("eroge"))
        XCTAssertTrue(isExplicitAdultTag("ero-manga"))
        XCTAssertFalse(isExplicitAdultTag("hero"))
        XCTAssertFalse(isExplicitAdultTag("zero"))
        XCTAssertTrue(isSubjectVisible(nsfw: false, showNsfw: false))
        XCTAssertFalse(isSubjectVisible(nsfw: true, showNsfw: false))
        XCTAssertTrue(isSubjectVisible(nsfw: true, showNsfw: true))

        // 1 位小数截断，不四舍五入
        XCTAssertEqual(formatAbbreviatedCount(999, languageCode: "zh"), "999")
        XCTAssertEqual(formatAbbreviatedCount(9_999, languageCode: "zh"), "9.9K")
        XCTAssertEqual(formatAbbreviatedCount(10_000, languageCode: "zh"), "1.0W")
        XCTAssertEqual(formatAbbreviatedCount(19_999, languageCode: "zh"), "1.9W")
        XCTAssertEqual(formatAbbreviatedCount(19_999, languageCode: "en"), "19.9K")

        XCTAssertEqual(parseSubjectYearMonth("2024年10月1日"), SubjectYearMonth(year: 2024, month: 10))
        XCTAssertEqual(parseSubjectYearMonth("2023-04-02"), SubjectYearMonth(year: 2023, month: 4))
        XCTAssertEqual(parseSubjectYearMonth("1998年"), SubjectYearMonth(year: 1998, month: nil))
        XCTAssertNil(parseSubjectYearMonth("1998"))
        XCTAssertNil(parseSubjectYearMonth("12345年"))
    }

    func testExploreCatalogsAndLayoutEditing() {
        // 5 类内容共 135 个预设且全部合法
        let allPresets = SubjectType.contentDomains.flatMap { shelfPresetsFor(type: $0) }
        XCTAssertEqual(allPresets.count, 135)
        for preset in allPresets {
            XCTAssertTrue(preset.criteria.isActive, "Preset \(preset.id) should be active")
            if case .invalid(let errors) = normalizeSearchCriteria(preset.criteria) {
                XCTFail("Preset \(preset.id) invalid: \(errors)")
            }
        }

        // 季度换算与跨年上季
        XCTAssertEqual(seasonFor(today: BangumiSite.CalendarDay(year: 2026, month: 1, day: 15)).month, 1)
        let prev = previousSeasonFor(today: BangumiSite.CalendarDay(year: 2026, month: 2, day: 1))
        XCTAssertEqual(prev.year, 2025)
        XCTAssertEqual(prev.month, 10)

        // 布局编辑与图钉查找
        var layout = defaultShelfLayout(for: .anime)
        let custom = SearchCriteria(subjectType: .anime, filters: SearchFilters(tags: [.user("原创音乐")]))
        layout = layout.pinned(type: .anime, criteria: custom, name: "原创音乐")
        XCTAssertNotNil(pinnedShelfOf(type: .anime, layout: layout, criteria: custom))

        let pinID = pinnedShelfOf(type: .anime, layout: layout, criteria: custom)!.id
        layout = layout.withShelfName(id: pinID, name: "私藏歌单")
        XCTAssertEqual(pinnedShelfOf(type: .anime, layout: layout, criteria: custom)?.name, "私藏歌单")

        layout = layout.withHidden(pinID)
        XCTAssertNil(pinnedShelfOf(type: .anime, layout: layout, criteria: custom))
        let hiddenEntry = layout.first(where: { $0.id == pinID })!
        layout = layout.withShown(hiddenEntry)
        XCTAssertEqual(pinnedShelfOf(type: .anime, layout: layout, criteria: custom)?.id, pinID)

        let lastID = layout.last!.id
        let moved = layout.reordered(ids: [lastID])
        XCTAssertEqual(moved.first?.id, lastID)
    }

    func testLegacyExploreStylesAndDrawingsMigrateCleanlyToMediaLibraryVariants() throws {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()

        // 1. 全部新版 WorkShelfStyle / TileDrawing 编解码无损往返
        for style in WorkShelfStyle.allCases {
            let encoded = try encoder.encode(style)
            let decoded = try decoder.decode(WorkShelfStyle.self, from: encoded)
            XCTAssertEqual(decoded, style)
        }
        for drawing in TileDrawing.allCases {
            let encoded = try encoder.encode(drawing)
            let decoded = try decoder.decode(TileDrawing.self, from: encoded)
            XCTAssertEqual(decoded, drawing)
        }

        // 2. 旧版持久化 WorkShelfStyle 字符串无损映射到新版媒体库样式
        let legacyStyleMap: [(String, WorkShelfStyle)] = [
            ("POSTER_ROW", .posterRow),
            ("FOCUS", .featurePoster),
            ("CHART", .rankingCard),
            ("BENTO", .curatedHero),
            ("DECK", .laureateCard),
            ("SPINE", .laureateCard),
            ("COVER_FLOW", .posterCollage),
            ("TIMELINE", .posterCollage),
        ]
        for (raw, expected) in legacyStyleMap {
            let decoded = try decoder.decode(WorkShelfStyle.self, from: Data("\"\(raw)\"".utf8))
            XCTAssertEqual(decoded, expected, "Failed legacy WorkShelfStyle migration for \(raw)")
        }
        XCTAssertThrowsError(try decoder.decode(WorkShelfStyle.self, from: Data("\"UNKNOWN_STYLE\"".utf8)))

        // 3. 旧版持久化 TileDrawing 字符串无损映射到新版媒体库画法
        let legacyDrawingMap: [(String, TileDrawing)] = [
            ("STACK", .cascadeWide),
            ("COLOR", .stackedTile),
            ("COVER", .coverTile),
            ("RULER", .eraStrip),
            ("LOGO", .logoPlate),
        ]
        for (raw, expected) in legacyDrawingMap {
            let decoded = try decoder.decode(TileDrawing.self, from: Data("\"\(raw)\"".utf8))
            XCTAssertEqual(decoded, expected, "Failed legacy TileDrawing migration for \(raw)")
        }
        XCTAssertThrowsError(try decoder.decode(TileDrawing.self, from: Data("\"UNKNOWN_DRAWING\"".utf8)))

        // 4. 含旧版 style / drawing 的完整 ShelfEntry JSON 可直接平滑升级解码
        let legacyWorkEntryJSON = """
        {"type":"works","id":"fixed:RANKING","source":{"type":"fixed","shelf":"RANKING"},"style":"CHART","hidden":false}
        """
        let decodedWorkEntry = try decoder.decode(ShelfEntry.self, from: Data(legacyWorkEntryJSON.utf8))
        guard case .works(let workEntry) = decodedWorkEntry else {
            return XCTFail("Expected decoded works entry")
        }
        XCTAssertEqual(workEntry.style, .rankingCard)

        let legacyTileEntryJSON = """
        {"type":"tiles","id":"tiles:DECADE","source":{"type":"fixed","set":"DECADE"},"drawing":"RULER","hidden":false}
        """
        let decodedTileEntry = try decoder.decode(ShelfEntry.self, from: Data(legacyTileEntryJSON.utf8))
        guard case .tiles(let tileEntry) = decodedTileEntry else {
            return XCTFail("Expected decoded tiles entry")
        }
        XCTAssertEqual(tileEntry.drawing, .eraStrip)

        // 5. 五类内容默认模块清单与顺序与安卓版严格一致
        XCTAssertEqual(defaultShelfLayout(for: .anime).map(\.id), [
            "fixed:TODAY_ON_AIR",
            "fixed:RANKING",
            "preset:奇幻",
            "preset:恋爱",
            "tiles:THEME",
            "preset:战斗",
            "preset:校园",
            "preset:日常",
            "tiles:DECADE",
            "preset:搞笑",
            "preset:剧场版",
            "tiles:COMPANY",
            "preset:科幻",
            "preset:悬疑",
            "preset:百合",
            "fixed:CATCH_UP_SEASON",
        ])
        XCTAssertEqual(defaultShelfLayout(for: .book).map(\.id), [
            "fixed:RANKING",
            "preset:漫画+少年",
            "preset:漫画+少女",
            "tiles:THEME",
            "preset:轻小说",
            "preset:漫画+青年",
            "preset:漫画+奇幻",
            "preset:漫画+连载中",
            "preset:小说+推理",
            "preset:小说+科幻",
            "preset:漫画+百合",
            "preset:漫画+搞笑",
            "tiles:DECADE",
        ])
        XCTAssertEqual(defaultShelfLayout(for: .game).map(\.id), [
            "fixed:RANKING",
            "tiles:PLATFORM",
            "preset:RPG",
            "preset:ACT",
            "tiles:GENRE",
            "preset:AVG",
            "preset:Galgame",
            "preset:独立游戏",
            "tiles:COMPANY",
            "preset:解谜",
            "preset:FPS",
            "preset:SLG",
            "preset:恐怖",
            "preset:MUG",
            "tiles:THEME",
            "tiles:DECADE",
        ])
        XCTAssertEqual(defaultShelfLayout(for: .music).map(\.id), [
            "fixed:RANKING",
            "tiles:FORMAT",
            "preset:OP",
            "preset:ED",
            "preset:OST",
            "preset:游戏",
            "preset:galgame",
            "preset:Vocaloid",
            "preset:同人音乐",
            "tiles:DECADE",
        ])
        XCTAssertEqual(defaultShelfLayout(for: .real).map(\.id), [
            "fixed:RANKING",
            "tiles:FORMAT",
            "tiles:REGION",
            "preset:电视剧+日本",
            "preset:电视剧+美国",
            "preset:电影+欧美",
            "preset:电影+日本",
            "preset:特摄",
            "preset:电视剧+英国",
            "preset:华语",
            "preset:电视剧+韩国",
            "tiles:THEME",
            "tiles:DECADE",
        ])
    }
}
