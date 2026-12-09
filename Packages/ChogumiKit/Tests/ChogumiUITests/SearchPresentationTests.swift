import ChogumiModel
@testable import ChogumiUI
import CoreGraphics
import SwiftUI
import XCTest

final class SearchPresentationTests: XCTestCase {
    private let forbiddenMiddleDots: [Character] = [
        "\u{00B7}", "\u{2022}", "\u{30FB}", "\u{22C5}", "\u{2219}", "\u{2027}", "\u{FF65}",
    ]

    func testConsoleScopeOptionsAndDisplayLabels() {
        XCTAssertEqual(
            SearchPresentation.consoleScopeOptions,
            [
                .subjects(nil),
                .subjects(.anime),
                .subjects(.book),
                .subjects(.music),
                .subjects(.game),
                .subjects(.real),
                .character,
                .person,
            ]
        )
        XCTAssertEqual(SearchScope.subjects(nil).consoleDisplayLabel, "全部作品")
        XCTAssertEqual(SearchScope.subjects(.anime).consoleDisplayLabel, "动画")
        XCTAssertEqual(SearchScope.subjects(.book).consoleDisplayLabel, "书籍")
        XCTAssertEqual(SearchScope.subjects(.music).consoleDisplayLabel, "音乐")
        XCTAssertEqual(SearchScope.subjects(.game).consoleDisplayLabel, "游戏")
        XCTAssertEqual(SearchScope.subjects(.real).consoleDisplayLabel, "三次元")
        XCTAssertEqual(SearchScope.character.consoleDisplayLabel, "角色")
        XCTAssertEqual(SearchScope.person.consoleDisplayLabel, "现实人物")

        XCTAssertEqual(
            SearchPresentation.subjectTypeFilterOptions(allowsAllSubjectTypes: true),
            [nil, .anime, .book, .music, .game, .real]
        )
        XCTAssertEqual(
            SearchPresentation.subjectTypeFilterOptions(allowsAllSubjectTypes: false),
            SubjectType.contentDomains.map { Optional($0) }
        )
        XCTAssertFalse(SearchPresentation.subjectTypeFilterOptions(allowsAllSubjectTypes: false).contains(nil))
    }

    func testFacetPresetsProduceValidActiveCriteriaAcrossScopes() {
        let presets = SearchFacetPreset.defaults
        XCTAssertEqual(presets.map(\.title), ["奇幻与冒险", "科幻与机战", "校园与青春", "推理与悬疑"])

        for preset in presets {
            for char in forbiddenMiddleDots {
                XCTAssertFalse(preset.title.contains(char))
                XCTAssertFalse(preset.subtitle.contains(char))
            }

            // 全部作品：落入用户标签检索且条件合法激活
            let globalCriteria = preset.criteria(for: nil)
            XCTAssertNil(globalCriteria.subjectType)
            XCTAssertTrue(globalCriteria.isActive)
            XCTAssertEqual(globalCriteria.filters.tags, [.user(preset.primaryTag)])
            if case .invalid(let errors) = normalizeSearchCriteria(globalCriteria) {
                XCTFail("Global preset \(preset.id) failed normalization: \(errors)")
            }

            // 动画：落入词典 `.genre` 维度，支持全部 5 种分类浏览排序
            let animeCriteria = preset.criteria(for: .anime)
            XCTAssertEqual(animeCriteria.subjectType, .anime)
            XCTAssertTrue(animeCriteria.isActive)
            XCTAssertTrue(animeCriteria.isCategoryBrowse)
            XCTAssertEqual(animeCriteria.filters.dimensions[.genre]?.map(\.label), [preset.primaryTag])
            XCTAssertEqual(animeCriteria.orderedAvailableSorts, SearchSort.allCases)

            // 书籍与三次元：落入词典 `.theme` 维度
            let bookCriteria = preset.criteria(for: .book)
            XCTAssertEqual(bookCriteria.filters.dimensions[.theme]?.map(\.label), [preset.primaryTag])
            let realCriteria = preset.criteria(for: .real)
            XCTAssertEqual(realCriteria.filters.dimensions[.theme]?.map(\.label), [preset.primaryTag])

            // 游戏与音乐：词典无该中文公共分类，平稳落入用户标签且校验通过
            let gameCriteria = preset.criteria(for: .game)
            XCTAssertEqual(gameCriteria.subjectType, .game)
            XCTAssertEqual(gameCriteria.filters.tags, [.user(preset.primaryTag)])
            if case .invalid(let errors) = normalizeSearchCriteria(gameCriteria) {
                XCTFail("Game preset \(preset.id) failed normalization: \(errors)")
            }
        }
    }

    func testSearchFormFilterSheetTypeSwitchPresetAndQueryClearIntegration() {
        // 打开面板选择动画专属维度 TV，再在面板内切换到书籍：TV 自动转为合法公共标签，点击完成不报校验错
        let initial = SearchForm(applied: SearchCriteria(subjectType: .anime))
        let opened = reduceSearchForm(initial, intent: .filtersOpened).form
        let tvOption = searchDimensionOptionFor(type: .anime, metaTag: "TV")!.option
        let withTV = reduceSearchForm(opened, intent: .draftDimensionToggled(.category, tvOption)).form
        let withSciFi = reduceSearchForm(withTV, intent: .draftWordPicked("科幻", .toggle)).form

        let switched = applyFilterSheetSubjectType(.book, to: withSciFi)
        XCTAssertTrue(switched.errors.isEmpty)
        XCTAssertEqual(switched.form.scope, .subjects(.book))
        XCTAssertEqual(switched.form.applied.subjectType, .book)
        XCTAssertNotNil(switched.form.filterDraft)
        // 科幻在书籍中自动归入 .theme，而 TV 转为残留公共标签
        XCTAssertEqual(switched.form.filterDraft?.dimensions[.theme]?.map(\.label), ["科幻"])
        XCTAssertEqual(switched.form.filterDraft?.tags, [.publicTag("TV")])

        let saved = reduceSearchForm(switched.form, intent: .filtersSaved)
        XCTAssertTrue(saved.errors.isEmpty)
        XCTAssertTrue(saved.submit)
        XCTAssertNil(saved.form.filterDraft)
        XCTAssertEqual(saved.form.applied.filters.dimensions[.theme]?.map(\.label), ["科幻"])
        XCTAssertEqual(saved.form.applied.filters.tags, [.publicTag("TV")])

        // 应用 2×2 题材预设到空闲表单：立即提交且不写搜索历史
        let preset = SearchFacetPreset.defaults[0].criteria(for: .anime)
        let appliedPreset = applyPresetCriteria(preset, title: "奇幻与冒险", to: SearchForm())
        XCTAssertTrue(appliedPreset.submit)
        XCTAssertFalse(appliedPreset.writeHistory)
        XCTAssertEqual(appliedPreset.form.scope, .subjects(.anime))
        XCTAssertEqual(appliedPreset.form.title, "奇幻与冒险")
        XCTAssertTrue(appliedPreset.form.isActive)

        // 底栏 × 清空关键词：纯关键词搜索回到空闲态，带结构化筛选时保留筛选继续浏览
        let keywordSubmitted = reduceSearchForm(SearchForm(draftQuery: "芙莉莲"), intent: .searchSubmitted)
        XCTAssertTrue(keywordSubmitted.form.isActive)
        let clearedKeywordOnly = reduceSearchForm(keywordSubmitted.form, intent: .queryCleared)
        XCTAssertTrue(clearedKeywordOnly.submit)
        XCTAssertFalse(clearedKeywordOnly.form.isActive)
        XCTAssertTrue(clearedKeywordOnly.form.draftQuery.isEmpty)
        XCTAssertTrue(clearedKeywordOnly.form.applied.query.isEmpty)

        var presetWithQuery = appliedPreset.form
        presetWithQuery.draftQuery = "芙莉莲"
        let submittedFiltered = reduceSearchForm(presetWithQuery, intent: .searchSubmitted)
        let clearedFiltered = reduceSearchForm(submittedFiltered.form, intent: .queryCleared)
        XCTAssertTrue(clearedFiltered.submit)
        XCTAssertTrue(clearedFiltered.form.isActive)
        XCTAssertTrue(clearedFiltered.form.applied.query.isEmpty)
        XCTAssertEqual(clearedFiltered.form.applied.activeConditionCount, 1)
    }

    func testClearingAdditionalFiltersPreservesQueryAndSubjectType() {
        let tvOption = searchDimensionOptionFor(type: .anime, metaTag: "TV")!.option
        let jpOption = searchDimensionOptionFor(type: .anime, metaTag: "日本")!.option
        let criteria = SearchCriteria(
            query: "测试",
            subjectType: .anime,
            sort: .rank,
            filters: SearchFilters(
                dimensions: [.category: [tvOption], .region: [jpOption]],
                tags: [.user("奇幻"), .user("京阿尼")],
                airtime: SearchAirtime(startYear: 2020, endYear: 2029)
            )
        )
        XCTAssertEqual(criteria.activeConditionCount, 5)

        // 一键清空筛选保留关键词与条目类型
        let cleared = criteria.clearingAdditionalFilters()
        XCTAssertEqual(cleared.query, "测试")
        XCTAssertEqual(cleared.subjectType, .anime)
        XCTAssertEqual(cleared.activeConditionCount, 0)
    }

    func testAirtimeSliderScaleAndSuggestionPresentations() {
        let scale = SearchAirtimeSliderScale(currentYear: 2026)
        XCTAssertEqual(scale.minYear, 1960)
        XCTAssertEqual(scale.maxYear, 2027)
        XCTAssertEqual(scale.indexForStartYear(nil), 0)
        XCTAssertEqual(scale.indexForEndYear(nil), scale.upperUnboundedIndex)

        // 单年保留月份，改为跨年范围自动剥离月份
        let oct2024 = SearchAirtime(startYear: 2024, endYear: 2024, month: 10)
        let idx2024 = scale.indexForStartYear(2024)
        XCTAssertEqual(
            scale.airtime(from: oct2024, lowerIndex: idx2024, upperIndex: idx2024),
            oct2024
        )
        let idx2020 = scale.indexForStartYear(2020)
        XCTAssertEqual(
            scale.airtime(from: oct2024, lowerIndex: idx2020, upperIndex: idx2024),
            SearchAirtime(startYear: 2020, endYear: 2024, month: nil)
        )
        XCTAssertNil(
            scale.airtime(
                from: oct2024,
                lowerIndex: scale.lowerUnboundedIndex,
                upperIndex: scale.upperUnboundedIndex
            )
        )

        let criteria = SearchCriteria(subjectType: .anime).pickWord("科幻", pick: .add)
        let rows = SearchPresentation.suggestionPresentations(
            criteria: criteria,
            rawQuery: "科幻",
            catalog: [TagCatalogEntry(name: "硬科幻", count: 12500, rank: 1)]
        )
        XCTAssertFalse(rows.isEmpty)
        XCTAssertTrue(rows.contains { $0.rawWord == "科幻" && $0.isSelected })
        XCTAssertTrue(rows.contains { $0.rawWord == "硬科幻" && $0.note.contains("1.2W 人标注") })
    }

    func testCollectionSearchMatchingAcrossTitleOriginalNameTagsAndComment() {
        let frieren = UserCollectionBo(
            subjectId: 425998,
            subjectType: .anime,
            type: .doing,
            rate: 9,
            tags: ["奇幻", "公路片", "MADHOUSE"],
            epStatus: 14,
            comment: "配乐与旅途氛围极佳的慢热佳作",
            updatedAtMillis: 2_000,
            subject: SubjectBo(
                id: 425998,
                type: .anime,
                name: "葬送のフリーレン",
                nameCn: "葬送的芙莉莲",
                date: "2023-09-29",
                eps: 28
            )
        )
        let dungeonMeshi = UserCollectionBo(
            subjectId: 400602,
            subjectType: .book,
            type: .done,
            rate: 10,
            tags: ["美食", "迷宫饭", "九井谅子"],
            epStatus: 97,
            volStatus: 14,
            comment: "世界观生态闭环超神作",
            updatedAtMillis: 3_000,
            subject: SubjectBo(
                id: 400602,
                type: .book,
                name: "ダンジョン飯",
                nameCn: "迷宫饭",
                date: "2014-02-15",
                eps: 97,
                volumes: 14
            )
        )
        let bocchi = UserCollectionBo(
            subjectId: 328609,
            subjectType: .anime,
            type: .wish,
            tags: ["乐队", "芳文社"],
            comment: "待补番",
            updatedAtMillis: 1_000,
            subject: SubjectBo(
                id: 328609,
                type: .anime,
                name: "ぼっち・ざ・ろっく！",
                nameCn: "孤独摇滚！",
                date: "2022-10-08",
                eps: 12
            )
        )
        let items = [frieren, dungeonMeshi, bocchi]
        let today = BangumiSite.CalendarDay(year: 2026, month: 11, day: 25)

        // 1. 中文显示名匹配
        XCTAssertEqual(
            CollectionSearchMatcher.filterAndSort(
                items: items,
                filter: CollectionSearchFilter(query: "芙莉莲"),
                today: today
            ).map(\.subjectId),
            [425998]
        )

        // 2. 日文原名匹配（即便存在中文名仍可按原名检索）
        XCTAssertEqual(
            CollectionSearchMatcher.filterAndSort(
                items: items,
                filter: CollectionSearchFilter(query: "フリーレン"),
                today: today
            ).map(\.subjectId),
            [425998]
        )

        // 3. 用户标签匹配（不区分大小写）
        XCTAssertEqual(
            CollectionSearchMatcher.filterAndSort(
                items: items,
                filter: CollectionSearchFilter(query: "madhouse"),
                today: today
            ).map(\.subjectId),
            [425998]
        )

        // 4. 短评吐槽匹配
        XCTAssertEqual(
            CollectionSearchMatcher.filterAndSort(
                items: items,
                filter: CollectionSearchFilter(query: "生态闭环"),
                today: today
            ).map(\.subjectId),
            [400602]
        )

        // 5. 跨字段多词组合匹配（标题 + 标签）
        XCTAssertEqual(
            CollectionSearchMatcher.filterAndSort(
                items: items,
                filter: CollectionSearchFilter(query: "芙莉莲 公路片"),
                today: today
            ).map(\.subjectId),
            [425998]
        )

        // 6. 收藏状态与条目类型二级筛选组合 + 最近活跃排序
        XCTAssertEqual(
            CollectionSearchMatcher.filterAndSort(
                items: items,
                filter: CollectionSearchFilter(collectionType: .doing, subjectType: .anime),
                today: today
            ).map(\.subjectId),
            [425998]
        )
        XCTAssertEqual(
            CollectionSearchMatcher.filterAndSort(
                items: items,
                filter: CollectionSearchFilter(),
                today: today
            ).map(\.subjectId),
            [400602, 425998, 328609]
        )

        // 7. 原位锚定（anchoredIds）：列表中某条目 +1 打卡令 latestWatchedAt 变为最新时仍留在原位不跳顶；清空锚定才重排
        let initialAnchor = [400602, 425998, 328609]
        XCTAssertEqual(
            CollectionSearchMatcher.filterAndSort(
                items: items,
                filter: CollectionSearchFilter(),
                today: today,
                latestWatchedAt: [328609: 9_999],
                anchoredIds: initialAnchor
            ).map(\.subjectId),
            initialAnchor
        )
        XCTAssertEqual(
            CollectionSearchMatcher.filterAndSort(
                items: items,
                filter: CollectionSearchFilter(),
                today: today,
                latestWatchedAt: [328609: 9_999],
                anchoredIds: nil
            ).map(\.subjectId),
            [328609, 400602, 425998]
        )
    }

    func testCanReuseCachedEpisodeHistoryChecksStalenessCompletenessAndForceRefresh() {
        let cachedTwelve = (1...12).map { index in
            EpisodeBo(
                id: index,
                subjectId: 88,
                type: EpisodeType.normal,
                sort: Double(index),
                ep: Double(index),
                airdate: "2026-11-01"
            )
        }

        // 账本一致、缓存新鲜且集数完整 -> 可直接复用
        XCTAssertTrue(
            ProgressPresentation.canReuseCachedEpisodeHistory(
                forceRefresh: false,
                isLedgerCurrent: true,
                cachedEpisodes: cachedTwelve,
                expectedMainEpisodes: 12,
                isChapterCacheStale: false
            )
        )

        // 1. 显式下拉强制刷新 -> 即使账本一致且未过期也必须重拉，确保发现连载新增章节
        XCTAssertFalse(
            ProgressPresentation.canReuseCachedEpisodeHistory(
                forceRefresh: true,
                isLedgerCurrent: true,
                cachedEpisodes: cachedTwelve,
                expectedMainEpisodes: 12,
                isChapterCacheStale: false
            )
        )

        // 2. 章节缓存已超 TTL 过期 -> 即使账本计数一致也必须重拉，避免把已追平旧章节误判为完结 `.finished`
        XCTAssertFalse(
            ProgressPresentation.canReuseCachedEpisodeHistory(
                forceRefresh: false,
                isLedgerCurrent: true,
                cachedEpisodes: cachedTwelve,
                expectedMainEpisodes: 0,
                isChapterCacheStale: true
            )
        )

        // 3. 条目总话数已增长（例如服务端更新为 13 集而本地仅缓存 12 集） -> 必须重拉
        XCTAssertFalse(
            ProgressPresentation.canReuseCachedEpisodeHistory(
                forceRefresh: false,
                isLedgerCurrent: true,
                cachedEpisodes: cachedTwelve,
                expectedMainEpisodes: 13,
                isChapterCacheStale: false
            )
        )

        // 4. 本地章节为空或缺失 -> 不可复用
        XCTAssertFalse(
            ProgressPresentation.canReuseCachedEpisodeHistory(
                forceRefresh: false,
                isLedgerCurrent: true,
                cachedEpisodes: [],
                expectedMainEpisodes: 0,
                isChapterCacheStale: false
            )
        )
        XCTAssertFalse(
            ProgressPresentation.canReuseCachedEpisodeHistory(
                forceRefresh: false,
                isLedgerCurrent: false,
                cachedEpisodes: cachedTwelve,
                expectedMainEpisodes: 12,
                isChapterCacheStale: false
            )
        )
    }

    func testResolveSubjectSortSlotActionDistinguishesSortNavigationFromExplicitResubmission() {
        // 1. 排序导航切回已加载（含已确认空态）或在途同条件槽位 -> 复用缓存跳过重拉
        XCTAssertEqual(
            SearchPresentation.resolveSubjectSortSlotAction(
                isSortNavigation: true,
                sameBaseQuery: true,
                hasExistingPagerForSort: true,
                sameCriteriaForSort: true,
                isSlotLoading: false,
                hasSlotError: false,
                hasSlotItemsOrConfirmedEmpty: true
            ),
            .reuseCachedSlot
        )
        XCTAssertEqual(
            SearchPresentation.resolveSubjectSortSlotAction(
                isSortNavigation: true,
                sameBaseQuery: true,
                hasExistingPagerForSort: true,
                sameCriteriaForSort: true,
                isSlotLoading: true,
                hasSlotError: false,
                hasSlotItemsOrConfirmedEmpty: false
            ),
            .reuseCachedSlot
        )

        // 2. 排序导航切向未访问或上次失败的槽位 -> 保留兄弟排序缓存，仅拉取目标槽位
        XCTAssertEqual(
            SearchPresentation.resolveSubjectSortSlotAction(
                isSortNavigation: true,
                sameBaseQuery: true,
                hasExistingPagerForSort: false,
                sameCriteriaForSort: false,
                isSlotLoading: false,
                hasSlotError: false,
                hasSlotItemsOrConfirmedEmpty: false
            ),
            .loadSortSlotKeepingSiblings
        )
        XCTAssertEqual(
            SearchPresentation.resolveSubjectSortSlotAction(
                isSortNavigation: true,
                sameBaseQuery: true,
                hasExistingPagerForSort: true,
                sameCriteriaForSort: true,
                isSlotLoading: false,
                hasSlotError: true,
                hasSlotItemsOrConfirmedEmpty: false
            ),
            .loadSortSlotKeepingSiblings
        )

        // 3. 显式重提交相同条件（如再次按搜索或点历史记录，即使已有结果或确认空态）-> 严禁复用排序缓存，清兄弟槽并原地刷新当前 Pager
        XCTAssertEqual(
            SearchPresentation.resolveSubjectSortSlotAction(
                isSortNavigation: false,
                sameBaseQuery: true,
                hasExistingPagerForSort: true,
                sameCriteriaForSort: true,
                isSlotLoading: false,
                hasSlotError: false,
                hasSlotItemsOrConfirmedEmpty: true
            ),
            .refreshActiveSlotClearingSiblings
        )

        // 4. 基准条件变更或首次无既有 Pager -> 清空全部排序槽从头加载
        XCTAssertEqual(
            SearchPresentation.resolveSubjectSortSlotAction(
                isSortNavigation: false,
                sameBaseQuery: false,
                hasExistingPagerForSort: true,
                sameCriteriaForSort: false,
                isSlotLoading: false,
                hasSlotError: false,
                hasSlotItemsOrConfirmedEmpty: true
            ),
            .resetAllSlotsAndLoad
        )
        XCTAssertEqual(
            SearchPresentation.resolveSubjectSortSlotAction(
                isSortNavigation: false,
                sameBaseQuery: true,
                hasExistingPagerForSort: false,
                sameCriteriaForSort: false,
                isSlotLoading: false,
                hasSlotError: false,
                hasSlotItemsOrConfirmedEmpty: false
            ),
            .resetAllSlotsAndLoad
        )
    }

    func testSearchThumbDockSpacingAndReducedMotionTokensMaintainDetachedRestClearance() {
        // 液态玻璃融合阈值 ChogumiSpacing.xs (8pt) 必须严格小于静息态 HStack 间距 ChogumiSpacing.sm (12pt)，
        // 并保留至少 ChogumiSpacing.xxs (4pt) 安全余量抵消 @3x 亚像素舍入与按压膨胀。
        XCTAssertEqual(ChogumiSpacing.xs, 8)
        XCTAssertEqual(ChogumiSpacing.sm, 12)
        XCTAssertLessThan(ChogumiSpacing.xs, ChogumiSpacing.sm)
        XCTAssertGreaterThanOrEqual(ChogumiSpacing.sm - ChogumiSpacing.xs, ChogumiSpacing.xxs)
        XCTAssertEqual(ChogumiControlMetrics.searchCloseCircleSide, 48)

        // 展开、收起与入场动画在开启减弱动态效果时统一回退至 150ms 克制淡变
        XCTAssertEqual(
            ChogumiMotion.resolved(ChogumiMotion.glassExpandSpring, reducedMotion: true),
            ChogumiMotion.reducedCrossFade
        )
        XCTAssertEqual(
            ChogumiMotion.resolved(ChogumiMotion.exit, reducedMotion: true),
            ChogumiMotion.reducedCrossFade
        )
        XCTAssertNil(
            ChogumiMotion.resolved(
                ChogumiMotion.exit,
                reducedMotion: true,
                allowCrossFade: false
            )
        )
        XCTAssertNil(
            ChogumiMotion.resolved(
                ChogumiMotion.tapPlace,
                reducedMotion: true,
                allowCrossFade: false
            )
        )
    }

    @MainActor
    func testCountBadgeCutoutBorderEliminatesOuterAccentFringe() throws {
        // 当 ChogumiCountBadge 叠加在强调色圆形按钮边缘并以纯白画布色描边镂空时，
        // 强调色底填充必须内缩于描边中线之内，外边缘与纯白背景交界处不得漏出蓝色/品红毛边像素。
        let renderer = ImageRenderer(
            content: ChogumiCountBadge(
                text: "1",
                borderColor: .white,
                borderWidth: 2
            )
            .padding(6)
            .background(Color.white)
            .environment(\.colorScheme, .light)
        )
        renderer.scale = 3.0
        let cgImage = try XCTUnwrap(renderer.cgImage)
        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("Failed to allocate bitmap context")
            return
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // 找到所有非纯白（存在强调色分量）的像素包围盒，再检查紧贴外侧一圈镂空描边外沿不得残留强调色渗色
        var minNonWhiteX = width
        var maxNonWhiteX = -1
        var minNonWhiteY = height
        var maxNonWhiteY = -1
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let r = Double(pixels[offset]) / 255.0
                let g = Double(pixels[offset + 1]) / 255.0
                let b = Double(pixels[offset + 2]) / 255.0
                if r < 0.98 || g < 0.98 || b < 0.98 {
                    minNonWhiteX = min(minNonWhiteX, x)
                    maxNonWhiteX = max(maxNonWhiteX, x)
                    minNonWhiteY = min(minNonWhiteY, y)
                    maxNonWhiteY = max(maxNonWhiteY, y)
                }
            }
        }
        XCTAssertLessThan(minNonWhiteX, maxNonWhiteX)
        // padding(6pt) * 3x = 18px，加上 2pt * 3x = 6px 白色描边的一半（>= 2px 内缩），非白像素起点必须严格大于 18px
        XCTAssertGreaterThanOrEqual(
            minNonWhiteX,
            20,
            "Expected zero accent bleed in outer cutout border ring, but non-white pixel appeared at x=\(minNonWhiteX)"
        )
        XCTAssertLessThanOrEqual(
            maxNonWhiteX,
            width - 1 - 20,
            "Expected zero accent bleed on right outer cutout border ring, but non-white pixel appeared at x=\(maxNonWhiteX) of width=\(width)"
        )
        XCTAssertGreaterThanOrEqual(
            minNonWhiteY,
            20,
            "Expected zero accent bleed on top outer cutout border ring, but non-white pixel appeared at y=\(minNonWhiteY)"
        )
        XCTAssertLessThanOrEqual(
            maxNonWhiteY,
            height - 1 - 20,
            "Expected zero accent bleed on bottom outer cutout border ring, but non-white pixel appeared at y=\(maxNonWhiteY) of height=\(height)"
        )
    }

    @MainActor
    func testBadgedOrbButtonRendersProtrudingCountBadgeUncroppedAcrossThemes() throws {
        let sakuraPalette = ChogumiThemePalette.withAccent(
            light: ChogumiThemeColorRamp.srgb(red: 168, green: 24, blue: 94),
            dark: ChogumiThemeColorRamp.srgb(red: 236, green: 98, blue: 158)
        )

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let bgColor: Color = scheme == .dark ? .black : .white
            let renderer = ImageRenderer(
                content: ChogumiBadgedOrbButton(
                    systemImage: "slider.horizontal.3",
                    isActive: true,
                    badgeText: "12",
                    accessibilityLabel: "结构化筛选，已生效 12 项条件",
                    badgeBorderColor: bgColor,
                    action: {}
                )
                .padding(12)
                .background(bgColor)
                .environment(\.colorScheme, scheme)
                .environment(\.chogumiThemePalette, sakuraPalette)
            )
            renderer.scale = 2.0
            let cgImage = try XCTUnwrap(renderer.cgImage)
            let width = cgImage.width
            let height = cgImage.height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            guard let ctx = CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                XCTFail("Failed to create bitmap context")
                return
            }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

            let bgRef = scheme == .dark ? 0.0 : 1.0
            var minForegroundY = height
            var maxForegroundX = -1
            for y in 0..<height {
                for x in 0..<width {
                    let offset = (y * width + x) * 4
                    let r = Double(pixels[offset]) / 255.0
                    let g = Double(pixels[offset + 1]) / 255.0
                    let b = Double(pixels[offset + 2]) / 255.0
                    if abs(r - bgRef) > 0.15 || abs(g - bgRef) > 0.15 || abs(b - bgRef) > 0.15 {
                        minForegroundY = min(minForegroundY, y)
                        maxForegroundX = max(maxForegroundX, x)
                    }
                }
            }

            // 44pt 圆钮外包 12pt padding（2x 下圆钮本体范围为 24..<112px）；
            // 右上角 +4pt/-4pt 角标必须完整延伸至圆钮上缘（< 24px）与右缘（> 112px）之外，同时绝不触碰画布边界（> 4px 且 < width - 4px）。
            XCTAssertLessThan(minForegroundY, 24, "Badge top arc should protrude above 44pt orb top edge in \(scheme)")
            XCTAssertGreaterThan(minForegroundY, 4, "Badge top arc must not be clipped at outer frame top in \(scheme)")
            XCTAssertGreaterThan(maxForegroundX, 112, "Badge trailing arc should protrude past 44pt orb right edge in \(scheme)")
            XCTAssertLessThan(maxForegroundX, width - 4, "Badge trailing arc must not be clipped at outer frame right in \(scheme)")
        }
    }

    func testResolveExplorePinStateGuardsKeywordMonoAllTypesAndStaleTitle() {
        let gambleFilter = SearchFilters(tags: [.user("赌博")])
        let appliedGamble = SearchCriteria(
            subjectType: .anime,
            sort: .collects,
            filters: gambleFilter
        )
        let layoutWithPinnedGamble: [ShelfEntry] = [].pinned(
            type: .anime,
            criteria: appliedGamble,
            name: "智斗精选"
        )

        // 1. 已固定的无关键词单类型筛选 -> 识别已固定并保留已保存模块名
        let pinnedState = SearchPresentation.resolveExplorePinState(
            scope: .subjects(.anime),
            query: "",
            subjectType: .anime,
            sort: .collects,
            draftFilters: gambleFilter,
            appliedCriteria: appliedGamble,
            title: "预设标题",
            exploreLayout: layoutWithPinnedGamble
        )
        XCTAssertTrue(pinnedState.canTogglePin)
        XCTAssertTrue(pinnedState.isPinned)
        XCTAssertEqual(pinnedState.resolvedShelfName, "智斗精选")

        // 2. 带关键词搜索同一组标签 -> 严禁因 presetKey() 忽略 query 而误判为可固定或已固定
        let keywordWithSameFilter = SearchPresentation.resolveExplorePinState(
            scope: .subjects(.anime),
            query: "开司",
            subjectType: .anime,
            sort: .collects,
            draftFilters: gambleFilter,
            appliedCriteria: SearchCriteria(query: "开司", subjectType: .anime, filters: gambleFilter),
            title: nil,
            exploreLayout: layoutWithPinnedGamble
        )
        XCTAssertFalse(keywordWithSameFilter.canTogglePin)
        XCTAssertFalse(keywordWithSameFilter.isPinned)

        // 3. 角色/人物范围、全部作品类型或零附加筛选条件 -> 不可固定
        XCTAssertFalse(
            SearchPresentation.resolveExplorePinState(
                scope: .character,
                query: "",
                subjectType: .anime,
                sort: .collects,
                draftFilters: gambleFilter,
                appliedCriteria: appliedGamble,
                title: nil,
                exploreLayout: []
            ).canTogglePin
        )
        XCTAssertFalse(
            SearchPresentation.resolveExplorePinState(
                scope: .subjects(nil),
                query: "",
                subjectType: nil,
                sort: .collects,
                draftFilters: gambleFilter,
                appliedCriteria: SearchCriteria(filters: gambleFilter),
                title: nil,
                exploreLayout: []
            ).canTogglePin
        )
        XCTAssertFalse(
            SearchPresentation.resolveExplorePinState(
                scope: .subjects(.anime),
                query: "",
                subjectType: .anime,
                sort: .collects,
                draftFilters: SearchFilters(),
                appliedCriteria: SearchCriteria(subjectType: .anime),
                title: nil,
                exploreLayout: []
            ).canTogglePin
        )

        // 4. 草稿未改动时复用传入的预设标题，草稿在面板内改动后丢弃过期标题并回落 defaultPinnedShelfTitle
        let unchangedPreset = SearchPresentation.resolveExplorePinState(
            scope: .subjects(.anime),
            query: "",
            subjectType: .anime,
            sort: .collects,
            draftFilters: gambleFilter,
            appliedCriteria: appliedGamble,
            title: "我的专题",
            exploreLayout: []
        )
        XCTAssertTrue(unchangedPreset.canTogglePin)
        XCTAssertFalse(unchangedPreset.isPinned)
        XCTAssertEqual(unchangedPreset.resolvedShelfName, "我的专题")

        let modifiedDraft = SearchFilters(tags: [.user("科幻")])
        let modifiedPreset = SearchPresentation.resolveExplorePinState(
            scope: .subjects(.anime),
            query: "",
            subjectType: .anime,
            sort: .collects,
            draftFilters: modifiedDraft,
            appliedCriteria: appliedGamble,
            title: "我的专题",
            exploreLayout: []
        )
        XCTAssertTrue(modifiedPreset.canTogglePin)
        XCTAssertFalse(modifiedPreset.isPinned)
        XCTAssertEqual(
            modifiedPreset.resolvedShelfName,
            SearchCriteria(subjectType: .anime, sort: .collects, filters: modifiedDraft).defaultPinnedShelfTitle
        )
    }

    func testToolbarSortWheelCenteringBudgetAcrossCompactRegularAndProMaxWidths() {
        // 3 字「标注数」三槽波轮理想外宽 = (56 + 6) * 3 + 4 * 2 = 194pt；2 字波轮理想外宽 = 56 * 3 + 8 = 176pt
        let threeCharWheelWidth: CGFloat = 194
        let twoCharWheelWidth: CGFloat = 176

        // 左右各 1 枚圆钮（1:1 对称布局）：在 375pt、393pt 与 440pt 全屏宽下均严格无碰撞居中
        for width: CGFloat in [375, 393, 440] {
            let margin: CGFloat = width >= 430 ? ChogumiSpacing.lg : ChogumiSpacing.md
            XCTAssertTrue(
                SearchPresentation.canCenterSortWheelWithoutCollision(
                    screenWidth: width,
                    wheelWidth: threeCharWheelWidth,
                    leadingItemCount: 1,
                    trailingItemCount: 1,
                    horizontalMargin: margin
                ),
                "1-leading / 1-trailing toolbar must center 194pt 3-char sort wheel cleanly at width=\(width)"
            )
            XCTAssertTrue(
                SearchPresentation.canCenterSortWheelWithoutCollision(
                    screenWidth: width,
                    wheelWidth: twoCharWheelWidth,
                    leadingItemCount: 1,
                    trailingItemCount: 1,
                    horizontalMargin: margin
                )
            )
        }

        // 右侧若堆放 2 枚圆钮：在 375pt、393pt 与 440pt（20pt 边距）下均与 194pt 居中波轮发生碰撞导致导航栏左推偏移
        XCTAssertFalse(
            SearchPresentation.canCenterSortWheelWithoutCollision(
                screenWidth: 375,
                wheelWidth: threeCharWheelWidth,
                leadingItemCount: 1,
                trailingItemCount: 2,
                horizontalMargin: ChogumiSpacing.md
            )
        )
        XCTAssertFalse(
            SearchPresentation.canCenterSortWheelWithoutCollision(
                screenWidth: 393,
                wheelWidth: threeCharWheelWidth,
                leadingItemCount: 1,
                trailingItemCount: 2,
                horizontalMargin: ChogumiSpacing.md
            )
        )
        XCTAssertFalse(
            SearchPresentation.canCenterSortWheelWithoutCollision(
                screenWidth: 440,
                wheelWidth: threeCharWheelWidth,
                leadingItemCount: 1,
                trailingItemCount: 2,
                horizontalMargin: ChogumiSpacing.lg
            )
        )
    }
}
