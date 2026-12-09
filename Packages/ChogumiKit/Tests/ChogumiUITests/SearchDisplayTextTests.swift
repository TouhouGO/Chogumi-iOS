import ChogumiModel
import ChogumiUI
import XCTest

final class SearchDisplayTextTests: XCTestCase {
    func testSortLabelsAndAirtimeReadout() {
        XCTAssertEqual(SearchSort.collects.displayLabel(isTagBrowse: false), "收藏")
        XCTAssertEqual(SearchSort.collects.displayLabel(isTagBrowse: true), "标注数")
        XCTAssertEqual(SearchSort.rank.displayLabel(isTagBrowse: true), "排名")
        XCTAssertEqual(SearchSort.trends.displayLabel(), "热度")
        XCTAssertEqual(SearchSort.date.displayLabel(), "日期")
        XCTAssertEqual(SearchSort.title.displayLabel(), "名称")

        let nilTime: SearchAirtime? = nil
        XCTAssertEqual(nilTime.airtimeReadout(), "不限")
        XCTAssertEqual(SearchAirtime(startYear: 2024, endYear: 2024).airtimeReadout(), "2024 年")
        XCTAssertEqual(SearchAirtime(startYear: 2024, endYear: 2024, month: 10).airtimeReadout(), "2024 年 10 月")
        XCTAssertEqual(SearchAirtime(startYear: 1990, endYear: 1999).airtimeReadout(), "1990 年代")
        XCTAssertEqual(SearchAirtime(startYear: 2015, endYear: 2020).airtimeReadout(), "2015–2020 年")
        XCTAssertEqual(SearchAirtime(startYear: 2020, endYear: nil).airtimeReadout(), "2020 年及以后")
        XCTAssertEqual(SearchAirtime(startYear: nil, endYear: 1999).airtimeReadout(), "1999 年及以前")
    }

    func testConditionsSearchHintsAndExploreTitles() {
        let tvOption = searchDimensionOptionFor(type: .anime, metaTag: "TV")!.option
        let multiCriteria = SearchCriteria(
            subjectType: .anime,
            filters: SearchFilters(
                dimensions: [.category: [tvOption]],
                tags: [.publicTag("奇幻"), .user("奇幻"), .user("京阿尼")],
                airtime: SearchAirtime(startYear: 2020, endYear: 2029)
            )
        )
        let conditions = multiCriteria.activeConditions()
        XCTAssertEqual(conditions.count, 5)
        XCTAssertEqual(multiCriteria.conditionText(conditions[0]), "形式：TV")
        XCTAssertEqual(multiCriteria.conditionText(conditions[1]), "标签：奇幻")
        XCTAssertEqual(multiCriteria.conditionText(conditions[2]), "题材：奇幻")
        XCTAssertEqual(multiCriteria.conditionText(conditions[3]), "标签：京阿尼")
        XCTAssertEqual(multiCriteria.conditionText(conditions[4]), "时间：2020 年代")
        XCTAssertEqual(multiCriteria.defaultPinnedShelfTitle, "TV × 奇幻 × 奇幻 等")
        XCTAssertEqual(multiCriteria.searchHint(), SearchHint(text: "在 5 项条件下搜索"))

        let singleTagCriteria = SearchCriteria(subjectType: .anime, filters: SearchFilters(tags: [.publicTag("奇幻")]))
        XCTAssertEqual(singleTagCriteria.searchHint(), SearchHint(text: "在「奇幻」下搜索", value: "奇幻"))

        XCTAssertEqual(SearchCriteria(subjectType: .anime).searchHint().text, "搜索动画")
        XCTAssertEqual(SearchCriteria().searchHint().text, "搜索动画、书籍、游戏…")
        XCTAssertEqual(SearchForm(scope: .character).searchHint().text, "搜索角色")
        XCTAssertEqual(SearchForm(scope: .person).searchHint().text, "搜索人物")

        XCTAssertEqual(ExploreTitle.newSeason(month: 10).displayTitle, "10 月新番")
        XCTAssertEqual(ExploreTitle.thisMonth(.book).displayTitle, "本月新刊")
        XCTAssertEqual(ExploreTitle.companyBrowse(.game).displayTitle, "按游戏公司浏览")
        XCTAssertEqual(TileLabel.decade(startYear: 1990).displayTitle, "1990 年代")
        XCTAssertEqual(TileLabel.allOf("动画").displayTitle, "全部动画")
        XCTAssertEqual(combinationTitle(["TV", "奇幻"]).displayTitle, "TV × 奇幻")
        XCTAssertEqual(combinationTitle(["TV", "奇幻", "治愈", "日常"]).displayTitle, "TV × 奇幻 × 治愈 等")
    }
}
