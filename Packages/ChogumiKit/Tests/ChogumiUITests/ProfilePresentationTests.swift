import ChogumiModel
import ChogumiUI
import CoreGraphics
import Foundation
import SwiftUI
import Testing
import XCTest

struct ProfilePresentationTests {
    @Test
    func visibleShortcutsAdaptBetweenFullAndFocusModes() {
        let full = AppFeatures(community: true, publicRatings: true, coverScores: true, friendMarks: true)
        let focus = AppFeatures(community: false, publicRatings: true, coverScores: true, friendMarks: false)

        #expect(ProfileShortcutKind.visibleShortcuts(for: full) == [.collections, .timeline, .friends, .blogs, .indexes])
        #expect(ProfileShortcutKind.visibleShortcuts(for: focus) == [.collections, .timeline, .indexes, .mono])
    }

    @Test
    func identityProjectionFormatsJoinedDateAndDetectsInfoSheetVisibility() {
        let joinedMillis: Int64 = 1_555_545_600_000 // 2019-04-18 08:00:00 UTC+8
        let fullUser = UserBo(
            id: 42,
            username: "sayo",
            nickname: "月咏小夜",
            sign: "  偏爱冷调科幻  ",
            site: "sayo.example.com",
            location: "东京",
            bio: "记录看过的动画。",
            joinedAtMillis: joinedMillis
        )
        let projected = ProfileIdentityPresentation.project(user: fullUser, timeZone: BangumiSite.displayTimeZone)

        #expect(projected.displayName == "月咏小夜")
        #expect(projected.handleText == "@sayo")
        #expect(projected.sign == "偏爱冷调科幻")
        #expect(projected.joinedDateText == "2019 年 4 月 18 日")
        #expect(projected.siteURL?.absoluteString == "https://sayo.example.com")
        #expect(projected.hasInfoSheetContent)

        let minimalUser = UserBo(id: 7, username: "blank", nickname: "Blank")
        let minimal = ProfileIdentityPresentation.project(user: minimalUser, timeZone: BangumiSite.displayTimeZone)
        #expect(!minimal.hasInfoSheetContent)
        #expect(minimal.joinedDateText == nil)
    }

    @Test
    func socialOpsStateTracksWriteGenerationAndCommunityGating() {
        let full = AppFeatures(community: true, publicRatings: true, coverScores: true, friendMarks: true)
        let focus = AppFeatures(community: false, publicRatings: true, coverScores: true, friendMarks: false)

        #expect(!ProfileSocialOpsState.showsOtherSocialControls(isSelf: true, features: full))
        #expect(!ProfileSocialOpsState.showsOtherSocialControls(isSelf: false, features: focus))
        #expect(ProfileSocialOpsState.showsOtherSocialControls(isSelf: false, features: full))

        var ops = ProfileSocialOpsState()
        let v1 = ops.beginWrite()
        #expect(ops.isPending)
        let v2 = ops.beginWrite()
        ops.completeWrite(version: v1)
        #expect(ops.isPending)
        ops.completeWrite(version: v2)
        #expect(!ops.isPending)
    }

    @Test
    func careerCardContentRespectsPublicRatingsGateAndPersonaRules() {
        let animeStats = CollectionStatistics(
            totalCount: 40,
            ratedCount: 20,
            averageRating: 7.4,
            statusCounts: [.done: 30, .doing: 5, .wish: 5],
            genreCounts: [RankedStatistic(label: "科幻", count: 18), RankedStatistic(label: "悬疑", count: 10)],
            ratingVerdict: RatingVerdict(ratedCount: 20, myAverage: 7.4, publicAverage: 7.9, gap: -0.5)
        )
        let bookStats = CollectionStatistics(
            totalCount: 12,
            statusCounts: [.done: 10, .doing: 2]
        )
        let overall = CollectionStatistics(
            totalCount: 52,
            ratedCount: 20,
            averageRating: 7.4,
            statusCounts: [.done: 40, .doing: 7, .wish: 5],
            genreCounts: [
                RankedStatistic(label: "科幻", count: 18),
                RankedStatistic(label: "悬疑", count: 10),
                RankedStatistic(label: "治愈", count: 6),
                RankedStatistic(label: "日常", count: 4),
            ],
            ratingVerdict: RatingVerdict(ratedCount: 20, myAverage: 7.4, publicAverage: 7.9, gap: -0.5)
        )
        let career = CareerStatistics(byType: [.anime: animeStats, .book: bookStats], overall: overall)

        let withPublic = CareerCardPresentation.content(
            isSelf: true,
            ownStats: career,
            serverCounts: .pending,
            otherOverall: nil,
            otherByType: [:],
            otherCovers: [],
            publicRatings: true
        )
        guard case .ready(let portraitPublic, let openType) = withPublic else {
            Issue.record("Expected ready career portrait")
            return
        }
        #expect(openType == .anime)
        #expect(portraitPublic.done == 40)
        #expect(portraitPublic.doing == 7)
        #expect(portraitPublic.publicGap == -0.5)
        #expect(CareerCardPresentation.personaText(portraitPublic.persona) == "挑剔的科幻迷")
        #expect(portraitPublic.likes == ["科幻", "悬疑", "治愈"])
        #expect(CareerCardPresentation.averageCaption(publicGap: portraitPublic.publicGap) == "均分，比大众严 0.5")

        let withoutPublic = CareerCardPresentation.content(
            isSelf: true,
            ownStats: career,
            serverCounts: .pending,
            otherOverall: nil,
            otherByType: [:],
            otherCovers: [],
            publicRatings: false
        )
        guard case .ready(let portraitHidden, _) = withoutPublic else {
            Issue.record("Expected ready career portrait with publicRatings=false")
            return
        }
        #expect(portraitHidden.publicGap == nil)
        #expect(portraitHidden.average == 7.4)
        #expect(CareerCardPresentation.personaText(portraitHidden.persona) == "科幻迷")
        #expect(CareerCardPresentation.averageCaption(publicGap: portraitHidden.publicGap) == "均分")

        let failedOwnSync = CareerCardPresentation.content(
            isSelf: true,
            ownStats: nil,
            ownSyncFailure: .offline,
            serverCounts: .pending,
            otherOverall: nil,
            otherByType: [:],
            otherCovers: [],
            publicRatings: true
        )
        #expect(failedOwnSync == .unavailable(.offline))
    }

    @Test
    func careerCollageLayoutProducesFullHeroAndPartialRowSplits() {
        let cap = CareerCollageLayout.capacity(width: 360, height: 420)
        #expect(cap >= 12)

        let full = CareerCollageLayout.collage(count: cap + 4, width: 360, height: 420)
        #expect(full.isFull)
        #expect(full.cells.count == cap)
        #expect(full.cells[0].x == 0)
        #expect(full.cells[0].y == 0)
        #expect(full.cells[0].width > full.cells[1].width * 1.9)

        let partial = CareerCollageLayout.collage(count: 5, width: 360, height: 420)
        #expect(!partial.isFull)
        #expect(partial.cells.count == 5)
        for cell in partial.cells {
            #expect(cell.width > 0)
            #expect(cell.height > 0)
        }
    }

    @Test
    func groupUserTimelineByDayMergesConsecutiveEpisodesAndBucketsDates() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BangumiSite.displayTimeZone
        let nowDate = calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 20, minute: 0))!
        let todayEp2 = calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 19, minute: 30))!
        let todayEp1 = calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 19, minute: 25))!
        let yesterday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 15, minute: 0))!
        let lastYear = calendar.date(from: DateComponents(year: 2025, month: 12, day: 23, hour: 10, minute: 0))!

        func ms(_ d: Date) -> Int64 { Int64(d.timeIntervalSince1970 * 1000) }
        let subject = SubjectBo(id: 100, type: .anime, name: "芙莉莲", nameCn: "葬送的芙莉莲")
        let items: [TimelineItemBo] = [
            TimelineItemBo(
                id: 30,
                uid: 1,
                user: nil,
                cat: TimelineCategory.progress.rawValue,
                type: 0,
                createdAtMillis: ms(todayEp2),
                text: "",
                targets: [TimelineTargetBo(title: "芙莉莲", url: "/subject/100", subject: subject, segments: [.episodeProgress(sort: 2, name: "")])]
            ),
            TimelineItemBo(
                id: 29,
                uid: 1,
                user: nil,
                cat: TimelineCategory.progress.rawValue,
                type: 0,
                createdAtMillis: ms(todayEp1),
                text: "",
                targets: [TimelineTargetBo(title: "芙莉莲", url: "/subject/100", subject: subject, segments: [.episodeProgress(sort: 1, name: "")])]
            ),
            TimelineItemBo(
                id: 20,
                uid: 1,
                user: nil,
                cat: TimelineCategory.status.rawValue,
                type: 1,
                createdAtMillis: ms(yesterday),
                text: "昨天发的吐槽"
            ),
            TimelineItemBo(
                id: 10,
                uid: 1,
                user: nil,
                cat: TimelineCategory.status.rawValue,
                type: 1,
                createdAtMillis: ms(lastYear),
                text: "去年底的吐槽"
            ),
        ]

        let groups = groupUserTimelineByDay(items, nowMillis: ms(nowDate), timeZone: BangumiSite.displayTimeZone)
        #expect(groups.map(\.headerTitle) == ["今天", "昨天", "2025 年 12 月 23 日"])
        #expect(groups[0].entries.count == 1)
    }

    @Test
    func reportReasonsExposeNonEmptyLabelsForAllModelCases() {
        #expect(UserReportReason.allCases.map(\.rawValue) == [1, 2, 3, 4, 5, 6, 7, 8, 9, 99])
        #expect(UserReportReason.allCases.allSatisfy { !$0.label.isEmpty })
    }

    @Test
    func shortcutKindsExposeIconAndTitleOnlyMetadata() {
        for kind in ProfileShortcutKind.allCases {
            #expect(!kind.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!kind.systemImage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        #expect(ProfileLayoutMetrics.shortcutTileIconHeight > 0)
        #expect(ProfileLayoutMetrics.shortcutTileMinHeight >= ChogumiControlMetrics.primaryButtonMinHeight)
        #expect(ProfileLayoutMetrics.inlineInfoButtonSide > 0)
    }

    @Test
    func personaTextMatchesAndroidTraitAndFiveDomainRules() {
        #expect(CareerCardPresentation.personaText(CareerPersona(type: .anime, genre: "科幻", trait: .strict)) == "挑剔的科幻迷")
        #expect(CareerCardPresentation.personaText(CareerPersona(type: .anime, genre: nil, trait: .newcomer)) == "刚入场的动画迷")
        #expect(CareerCardPresentation.personaText(CareerPersona(type: .book, genre: "奇幻", trait: .even)) == "随和的奇幻书虫")
        #expect(CareerCardPresentation.personaText(CareerPersona(type: .book, genre: nil, trait: .even)) == "随和的书虫")
        #expect(CareerCardPresentation.personaText(CareerPersona(type: .game, genre: nil, trait: .lenient)) == "心软的玩家")
        #expect(CareerCardPresentation.personaText(CareerPersona(type: .game, genre: "科幻", trait: .lenient)) == "心软的科幻玩家")
        #expect(CareerCardPresentation.personaText(CareerPersona(type: .music, genre: nil, trait: .strict)) == "挑剔的乐迷")
        #expect(CareerCardPresentation.personaText(CareerPersona(type: .music, genre: "摇滚", trait: .strict)) == "挑剔的摇滚乐迷")
        #expect(CareerCardPresentation.personaText(CareerPersona(type: .real, genre: "悬疑", trait: .strict)) == "挑剔的悬疑剧迷")
        #expect(CareerCardPresentation.personaText(CareerPersona(type: .real, genre: nil, trait: .newcomer)) == "刚入场的剧迷")
    }

    @Test
    func userCollectionsViewModeAndEditorialMetricsMatchOption3Contract() {
        #expect(UserCollectionsViewMode.grid.toggleSymbolName == "list.bullet")
        #expect(UserCollectionsViewMode.list.toggleSymbolName == "square.grid.2x2")
        #expect(UserCollectionsViewMode.grid.toggled == .list)
        #expect(UserCollectionsViewMode.list.toggled == .grid)
        #expect(UserCollectionsViewMode.grid.wireframeStyle == .grid)
        #expect(UserCollectionsViewMode.list.wireframeStyle == .list)
        #expect(!UserCollectionsViewMode.grid.toggleAccessibilityLabel.isEmpty)
        #expect(!UserCollectionsViewMode.list.toggleAccessibilityLabel.isEmpty)

        #expect(ProfileLayoutMetrics.collectionListPosterSize == CGSize(width: 56, height: 75))
        #expect(ProfileLayoutMetrics.collectionListPosterCornerRadius == ChogumiRadius.sm)
        #expect(ProfileLayoutMetrics.collectionListCommentFoldLineLimit == 3)
        #expect(ProfileLayoutMetrics.collectionListMaxTags == 3)
    }

    @Test
    func userCollectionListRowProjectsMetadataTagCapAndFoldDetectionWithoutMiddleDots() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BangumiSite.displayTimeZone
        let nowDate = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 12, minute: 0))!
        let oldDate = calendar.date(from: DateComponents(year: 2025, month: 11, day: 20, hour: 10, minute: 0))!
        let nowMillis = Int64(nowDate.timeIntervalSince1970 * 1000)
        let oldMillis = Int64(oldDate.timeIntervalSince1970 * 1000)

        let longComment = "每隔两三年重看都会有新的共鸣。年轻时只盯着星野裕的狂气与天赋看，后来反而更心疼佐久间在屋顶说自己没有才能的那一幕，也更懂月本诚为什么把球拍递回去。十一集一气呵成，线条越粗粝情绪越直击心脏，圣诞夜的回音与最后那场对决至今挥之不去。"
        let pingPong = UserCollectionBo(
            subjectId: 97920,
            subjectType: .anime,
            type: .done,
            rate: 10,
            tags: ["  汤浅政明 ", "", "运动", "热血", "第四个超限标签"],
            comment: "  \(longComment)  ",
            updatedAtMillis: oldMillis,
            subject: SubjectBo(
                id: 97920,
                type: .anime,
                name: "ピンポン THE ANIMATION",
                nameCn: "乒乓"
            )
        )

        let row = UserCollectionListRowPresentation.project(
            pingPong,
            nowMillis: nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )
        #expect(row.title == "乒乓")
        #expect(row.originalTitle == "ピンポン THE ANIMATION")
        #expect(row.ratingText == "★ 10")
        #expect(row.dateText == "2025-11-20")
        #expect(row.tags == ["汤浅政明", "运动", "热血"])
        #expect(row.tagsText == "汤浅政明 运动 热血")
        #expect(row.comment == longComment)
        #expect(UserCollectionListRowPresentation.displayedComment(from: row, showListComments: true) == longComment)
        #expect(UserCollectionListRowPresentation.displayedComment(from: row, showListComments: false) == nil)

        let middleDots: [Character] = ["\u{00B7}", "\u{2022}", "\u{30FB}"]
        for text in [row.ratingText, row.dateText, row.tagsText].compactMap({ $0 }) {
            #expect(!text.contains(where: { middleDots.contains($0) }))
        }

        // 无短评、无评分且原名与展示名相同：省略原名、省略评分、短评为 nil
        let blankItem = UserCollectionBo(
            subjectId: 876,
            subjectType: .anime,
            type: .done,
            rate: 0,
            tags: [],
            comment: "   \n  ",
            updatedAtMillis: 0,
            subject: SubjectBo(
                id: 876,
                type: .anime,
                name: "CLANNAD",
                nameCn: "CLANNAD"
            )
        )
        let blankRow = UserCollectionListRowPresentation.project(
            blankItem,
            nowMillis: nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )
        #expect(blankRow.title == "CLANNAD")
        #expect(blankRow.originalTitle == nil)
        #expect(blankRow.ratingText == nil)
        #expect(blankRow.dateText == nil)
        #expect(blankRow.tags.isEmpty)
        #expect(blankRow.tagsText == nil)
        #expect(blankRow.comment == nil)
    }

    @Test
    func userCollectionListCommentFoldUsesRenderedGeometryAcrossDynamicTypeAndWidth() {
        let sixtyCharComment = String(repeating: "评", count: 60)

        // 标准字号下 60 字恰好 3 行：折叠态与完整态高度一致，不展示展开按钮
        #expect(
            UserCollectionListRowPresentation.showsCommentFoldToggle(
                text: sixtyCharComment,
                isExpanded: false,
                dynamicTypeSize: .large,
                collapsed: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .large,
                    width: 361,
                    height: 68
                ),
                full: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .large,
                    width: 361,
                    height: 68
                )
            ) == false
        )

        // 辅助功能大字号下同样 60 字超过 3 行：按实测完整高度触发「展开」按钮，无隐藏截断
        #expect(
            UserCollectionListRowPresentation.showsCommentFoldToggle(
                text: sixtyCharComment,
                isExpanded: false,
                dynamicTypeSize: .accessibility3,
                collapsed: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .accessibility3,
                    width: 361,
                    height: 112
                ),
                full: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .accessibility3,
                    width: 361,
                    height: 224
                )
            ) == true
        )

        // 窄屏宽度导致折行超出 3 行：同样触发「展开」按钮
        #expect(
            UserCollectionListRowPresentation.showsCommentFoldToggle(
                text: sixtyCharComment,
                isExpanded: false,
                dynamicTypeSize: .large,
                collapsed: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .large,
                    width: 280,
                    height: 68
                ),
                full: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .large,
                    width: 280,
                    height: 92
                )
            ) == true
        )

        // 已展开态即使尚未完成新测量也始终保留「收起」入口
        #expect(
            UserCollectionListRowPresentation.showsCommentFoldToggle(
                text: sixtyCharComment,
                isExpanded: true,
                dynamicTypeSize: .accessibility3,
                collapsed: nil,
                full: nil
            ) == true
        )

        // 跨字号、跨文本、跨宽度或未超容差的错配测量一律拒绝，杜绝误判
        #expect(
            UserCollectionListRowPresentation.showsCommentFoldToggle(
                text: sixtyCharComment,
                isExpanded: false,
                dynamicTypeSize: .accessibility3,
                collapsed: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .accessibility3,
                    width: 361,
                    height: 112
                ),
                full: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .large,
                    width: 361,
                    height: 224
                )
            ) == false
        )
        #expect(
            UserCollectionListRowPresentation.showsCommentFoldToggle(
                text: sixtyCharComment,
                isExpanded: false,
                dynamicTypeSize: .large,
                collapsed: UserCollectionCommentMeasurement(
                    text: "旧短评",
                    isExpanded: false,
                    dynamicTypeSize: .large,
                    width: 361,
                    height: 68
                ),
                full: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .large,
                    width: 361,
                    height: 120
                )
            ) == false
        )
        #expect(
            UserCollectionListRowPresentation.showsCommentFoldToggle(
                text: sixtyCharComment,
                isExpanded: false,
                dynamicTypeSize: .large,
                collapsed: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .large,
                    width: 361,
                    height: 68
                ),
                full: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .large,
                    width: 280,
                    height: 120
                )
            ) == false
        )
        #expect(
            UserCollectionListRowPresentation.showsCommentFoldToggle(
                text: sixtyCharComment,
                isExpanded: false,
                dynamicTypeSize: .large,
                collapsed: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .large,
                    width: 361,
                    height: 68
                ),
                full: UserCollectionCommentMeasurement(
                    text: sixtyCharComment,
                    isExpanded: false,
                    dynamicTypeSize: .large,
                    width: 361,
                    height: 69.5
                )
            ) == false
        )
    }

    @Test
    func subjectCollectionCommentPreviewReturnsNilForEmptyCommentsAndProjectsRichCard() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BangumiSite.displayTimeZone
        let nowDate = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 12, minute: 0))!
        let twoDaysAgo = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 12, minute: 0))!
        let nowMillis = Int64(nowDate.timeIntervalSince1970 * 1000)
        let twoDaysAgoMillis = Int64(twoDaysAgo.timeIntervalSince1970 * 1000)

        let emptyCommentItem = UserCollectionBo(
            subjectId: 110467,
            subjectType: .anime,
            type: .done,
            rate: 8,
            comment: "   ",
            updatedAtMillis: twoDaysAgoMillis,
            subject: SubjectBo(id: 110467, type: .anime, name: "SHIROBAKO", nameCn: "白箱")
        )
        #expect(
            SubjectCollectionCommentPreview.make(
                for: emptyCommentItem,
                nowMillis: nowMillis,
                timeZone: BangumiSite.displayTimeZone
            ) == nil
        )

        let commentedItem = UserCollectionBo(
            subjectId: 400602,
            subjectType: .anime,
            type: .doing,
            rate: 9,
            tags: ["奇幻", "公路片", "治愈", "隐藏第四标"],
            comment: "  配乐与留白都克制得恰到好处。  ",
            updatedAtMillis: twoDaysAgoMillis,
            subject: SubjectBo(
                id: 400602,
                type: .anime,
                name: "葬送のフリーレン",
                nameCn: "葬送的芙莉莲",
                imageLarge: "https://lain.bgm.tv/pic/cover/l/frieren.jpg"
            )
        )
        let preview = SubjectCollectionCommentPreview.make(
            for: commentedItem,
            coverQuality: .large,
            nowMillis: nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )
        #expect(preview != nil)
        #expect(preview?.title == "葬送的芙莉莲")
        #expect(preview?.originalTitle == "葬送のフリーレン")
        #expect(preview?.coverURL == "https://lain.bgm.tv/pic/cover/l/frieren.jpg")
        #expect(preview?.coverQuality == .large)
        #expect(preview?.ratingText == "★ 9")
        #expect(preview?.dateText == "2 天前")
        #expect(preview?.tagsText == "奇幻 公路片 治愈")
        #expect(preview?.comment == "配乐与留白都克制得恰到好处。")
    }
}

final class CollectionCommentTests: XCTestCase {
    func testCollectionExpansionTracksCommentChangesWhileRowIsAbsent() {
        func item(_ text: String, id: Int = 1) -> UserCollectionBo {
            UserCollectionBo(subjectId: id, subjectType: .anime, type: .done, comment: text)
        }
        var expansion = UserCollectionCommentExpansion()
        let original = item("原短评")
        let other = item("其他作品", id: 2)
        expansion.toggle(original)
        expansion.toggle(other)
        expansion.reconcile(with: [other, original])
        XCTAssertTrue(expansion.isExpanded(original))
        expansion.reconcile(with: [item("  "), other])
        expansion.reconcile(with: [original, other])
        XCTAssertFalse(expansion.isExpanded(original))
        XCTAssertTrue(expansion.isExpanded(other))
        expansion.toggle(original)
        expansion.reconcile(with: [item("新短评"), other])
        XCTAssertFalse(expansion.isExpanded(item("新短评")))
        expansion.toggle(other)
        XCTAssertFalse(expansion.isExpanded(other))
    }

    func testCollectionCommentPreviewMatchesListWithoutSubjectMetadata() {
        let item = UserCollectionBo(
            subjectId: 123, subjectType: .anime, type: .done, rate: 8,
            tags: [" 一个 ", "", "两个", "三个", "四个"], comment: "  文本 "
        )
        let row = UserCollectionListRowPresentation.project(item, nowMillis: 0)
        let preview = SubjectCollectionCommentPreview.make(for: item, nowMillis: 0)
        XCTAssertEqual(row.title, "#123")
        XCTAssertEqual(preview?.title, row.title)
        XCTAssertEqual(preview?.originalTitle, row.originalTitle)
        XCTAssertEqual(preview?.comment, row.comment)
        XCTAssertEqual(preview?.tagsText, row.tagsText)
        XCTAssertEqual(preview?.ratingText, row.ratingText)
        XCTAssertEqual(preview?.dateText, row.dateText)
    }
}
