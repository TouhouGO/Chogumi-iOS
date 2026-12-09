import ChogumiModel
import ChogumiUI
import Foundation
import Testing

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
}
