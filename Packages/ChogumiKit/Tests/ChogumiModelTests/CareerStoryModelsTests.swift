import ChogumiModel
import Foundation
import Testing

struct CareerStoryModelsTests {
    private static func makeMillis(year: Int, month: Int, day: Int, hour: Int = 12) -> Int64 {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BangumiSite.displayTimeZone
        let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
        return Int64(date.timeIntervalSince1970 * 1000)
    }

    private static func makeSubject(
        id: Int,
        type: SubjectType,
        name: String,
        date: String? = "2020-04-01",
        cover: String? = "https://lain.bgm.tv/pic/cover/l/00/00/\(1).jpg",
        ratingScore: Double = 7.5,
        ratingRank: Int = 400,
        collectionTotal: Int = 2_000,
        eps: Int? = 12,
        volumes: Int? = nil,
        metaTags: [String] = [],
        tags: [String] = [],
        platform: String = ""
    ) -> SubjectBo {
        SubjectBo(
            id: id,
            type: type,
            name: name,
            nameCn: name,
            date: date,
            imageLarge: cover,
            ratingScore: ratingScore,
            ratingRank: ratingRank,
            collectionTotal: collectionTotal,
            eps: eps,
            volumes: volumes,
            metaTags: metaTags,
            tags: tags.map { TagBo(name: $0, count: 100) },
            platform: platform
        )
    }

    @Test
    func careerSpanComputesStartEndYearsAndInclusiveDays() {
        let c1 = UserCollectionBo(
            subjectId: 1,
            subjectType: .anime,
            type: .done,
            updatedAtMillis: Self.makeMillis(year: 2020, month: 1, day: 1)
        )
        let c2 = UserCollectionBo(
            subjectId: 2,
            subjectType: .anime,
            type: .done,
            updatedAtMillis: Self.makeMillis(year: 2020, month: 1, day: 10)
        )
        let cZero = UserCollectionBo(subjectId: 3, subjectType: .anime, type: .wish, updatedAtMillis: 0)

        let span = careerSpan(collections: [c2, cZero, c1])
        #expect(span == CareerSpan(startYear: 2020, endYear: 2020, days: 10))
        #expect(span?.yearRangeText == "2020")
        #expect(careerSpan(collections: [cZero]) == nil)

        let multiYear = careerSpan(collections: [
            c1,
            UserCollectionBo(
                subjectId: 4,
                subjectType: .anime,
                type: .done,
                updatedAtMillis: Self.makeMillis(year: 2026, month: 1, day: 1)
            ),
        ])
        #expect(multiYear?.startYear == 2020)
        #expect(multiYear?.endYear == 2026)
        #expect(multiYear?.yearRangeText == "2020 — 2026")
    }

    @Test
    func longestSeriesPicksBookWithMaximumVolumesAndIgnoresOtherDomains() {
        let anime = UserCollectionBo(
            subjectId: 1,
            subjectType: .anime,
            type: .done,
            volStatus: 99,
            subject: Self.makeSubject(id: 1, type: .anime, name: "航海王", volumes: 100)
        )
        let shortBook = UserCollectionBo(
            subjectId: 2,
            subjectType: .book,
            type: .done,
            volStatus: 12,
            subject: Self.makeSubject(id: 2, type: .book, name: "葬送的芙莉莲", volumes: 13)
        )
        let longBook = UserCollectionBo(
            subjectId: 3,
            subjectType: .book,
            type: .done,
            volStatus: 34,
            subject: Self.makeSubject(id: 3, type: .book, name: "进击的巨人", volumes: 34)
        )

        let result = longestSeries(collections: [anime, shortBook, longBook])
        #expect(result?.subject.id == 3)
        #expect(result?.volumes == 34)
        #expect(longestSeries(collections: [anime]) == nil)
    }

    @Test
    func formOfAndFormCoverReuseSameTaxonomyAndPreferHighestRatedCoveredWork() {
        let lowTv = Self.makeSubject(
            id: 10,
            type: .anime,
            name: "低分TV",
            cover: "https://lain.bgm.tv/pic/cover/l/a/b/10.jpg",
            ratingScore: 6.5,
            platform: "TV"
        )
        let highTv = Self.makeSubject(
            id: 11,
            type: .anime,
            name: "高分TV",
            cover: "https://lain.bgm.tv/pic/cover/l/a/b/11.jpg",
            ratingScore: 8.8,
            platform: "TV"
        )
        let noCoverTv = Self.makeSubject(
            id: 12,
            type: .anime,
            name: "无图高分TV",
            cover: nil,
            ratingScore: 9.5,
            platform: "TV"
        )
        let movie = Self.makeSubject(
            id: 13,
            type: .anime,
            name: "剧场版作品",
            cover: "https://lain.bgm.tv/pic/cover/l/a/b/13.jpg",
            ratingScore: 8.5,
            metaTags: ["剧场版"]
        )

        #expect(formOf(highTv) == "TV")
        #expect(formOf(movie) == "剧场版")

        let collections = [
            UserCollectionBo(subjectId: 10, subjectType: .anime, type: .done, rate: 7, subject: lowTv),
            UserCollectionBo(subjectId: 11, subjectType: .anime, type: .done, rate: 9, subject: highTv),
            UserCollectionBo(subjectId: 12, subjectType: .anime, type: .done, rate: 10, subject: noCoverTv),
            UserCollectionBo(subjectId: 13, subjectType: .anime, type: .done, rate: 8, subject: movie),
        ]

        #expect(formCover(collections: collections, form: "TV")?.id == 11)
        #expect(formCover(collections: collections, form: "剧场版")?.id == 13)
        #expect(formCover(collections: collections, form: "OVA") == nil)
    }

    @Test
    func oldestAndNewestSubjectPickExpectedTimeMachineEntries() {
        let old1994 = Self.makeSubject(id: 1, type: .anime, name: "旧番", date: "1994-04-01")
        let mid2008 = Self.makeSubject(id: 2, type: .anime, name: "中番", date: "2008-10-01")
        let new2025 = Self.makeSubject(id: 3, type: .anime, name: "新番", date: "2025-01-01")
        let tm = TimeMachine(
            years: [2024, 2025],
            decades: [1990, 2000, 2020],
            cells: [
                TimeMachineCell(decade: 1990, year: 2024, subjects: [old1994]),
                TimeMachineCell(decade: 2000, year: 2024, subjects: [mid2008]),
                TimeMachineCell(decade: 2020, year: 2025, subjects: [new2025]),
            ],
            averageLag: 6.2
        )

        let oldest = oldestSubject(timeMachine: tm)
        #expect(oldest?.year == 1994)
        #expect(oldest?.subject.id == 1)

        let newest = newestSubject(timeMachine: tm)
        #expect(newest?.year == 2025)
        #expect(newest?.subject.id == 3)

        #expect(oldestSubject(timeMachine: TimeMachine()) == nil)
    }

    @Test
    func finishRatioComputesRoundedMultipleAndHandlesEdgeCases() {
        #expect(finishRatio(statusCounts: [.done: 187, .dropped: 18]) == 10)
        #expect(finishRatio(statusCounts: [.done: 20, .dropped: 0]) == nil)
        #expect(finishRatio(statusCounts: [.done: 2, .dropped: 5]) == nil)
        #expect(finishRatio(statusCounts: [.done: 5, .dropped: 5]) == 1)
    }

    @Test
    func chapterAvailabilityRespectsBoundariesEmptyDataOtherModeAndDomainOrder() {
        let empty = CareerStatistics(byType: [:], overall: CollectionStatistics())
        for domain in CareerStoryDomain.allCases {
            #expect(CareerStoryPlanner.availableChapters(for: domain, statistics: empty, isSelf: true).isEmpty)
        }

        let day = BangumiSite.CalendarDay(year: 2026, month: 8, day: 15, isoWeekday: 6)
        let rhythm = WatchRhythm(
            rings: [YearRing(year: 2026, days: [day: WatchDay(episodes: 10, titles: ["药屋"])], episodes: 100, activeDays: 40, longestStreak: 12, busiestDay: day)],
            hours: Array(repeating: 2, count: 24),
            weekdays: Array(repeating: 4, count: 7),
            nightShare: 41,
            lagTiers: [10, 5, 3, 2, 1],
            chaseShare: 71,
            spans: [],
            medianSpanDays: 9
        )
        let subject = Self.makeSubject(id: 1, type: .anime, name: "药屋", tags: ["科幻"], platform: "TV")
        let animeStats = CollectionStatistics(
            totalCount: 20,
            ratedCount: 3, // < 5: ratingTaste still available (fallback poster), no verdict
            averageRating: 7.5,
            statusCounts: [.done: 15, .doing: 2, .dropped: 1],
            scoreCounts: [10: 2, 8: 1],
            topRated: [RatedSubject(subject: subject, score: 10)],
            coverPicks: [subject],
            genreCounts: [RankedStatistic(label: "科幻", count: 10)],
            formCounts: [RankedStatistic(label: "TV", count: 12), RankedStatistic(label: "剧场版", count: 4)],
            timeMachine: TimeMachine(years: [2026], decades: [2020], cells: [TimeMachineCell(decade: 2020, year: 2026, subjects: [subject])], averageLag: 4.0),
            popularity: Popularity(points: [PopularityPoint(subjectId: 1, title: "药屋", members: 1200, status: .done)], medianMembers: 1200, niche: [subject], rankTiers: [1, 2, 3, 4, 5]),
            rhythm: rhythm,
            lineup: nil, // empty lineup must skip .lineup
            ratingVerdict: nil,
            finishRate: 94,
            episodeProgress: 200,
            watchTime: WatchTime(minutes: 4800, estimated: true)
        )
        let bookStats = CollectionStatistics(
            totalCount: 6,
            ratedCount: 0,
            statusCounts: [.done: 3, .dropped: 1], // done + dropped == 4 < 5: skip finishRate
            formCounts: [RankedStatistic(label: "漫画", count: 6)], // < 2 forms: skip formStamps
            volumeProgress: 0,
            chapterProgress: 0 // both 0: skip bookshelf
        )
        let fullCareer = CareerStatistics(byType: [.anime: animeStats, .book: bookStats], overall: animeStats)

        let selfAnime = CareerStoryPlanner.availableChapters(for: .anime, statistics: fullCareer, isSelf: true)
        #expect(selfAnime.contains(.yearRing))
        #expect(selfAnime.contains(.watchHours))
        #expect(selfAnime.contains(.chaseLag))
        #expect(selfAnime.contains(.ratingTaste))
        #expect(!selfAnime.contains(.lineup))

        let otherAnime = CareerStoryPlanner.availableChapters(for: .anime, statistics: fullCareer, isSelf: false)
        #expect(!otherAnime.contains(.yearRing))
        #expect(!otherAnime.contains(.watchHours))
        #expect(!otherAnime.contains(.chaseLag))
        #expect(!otherAnime.contains(.lineup))
        #expect(otherAnime == [.opening, .doneCount, .watchTime, .ratingTaste, .topRated, .genreMap, .formStamps, .niche, .timeMachine, .persona])

        let bookChapters = CareerStoryPlanner.availableChapters(for: .book, statistics: fullCareer, isSelf: true)
        #expect(!bookChapters.contains(.bookshelf))
        #expect(!bookChapters.contains(.finishRate))
        #expect(!bookChapters.contains(.formStamps))
        #expect(!bookChapters.contains(.ratingTaste))
        #expect(bookChapters == [.opening, .doneCount, .persona])

        // Domain order specifics: real/game/music put formStamps before ratingTaste
        let realOrder = CareerStoryPlanner.chapterOrder(for: .real)
        #expect(realOrder.firstIndex(of: .formStamps)! < realOrder.firstIndex(of: .ratingTaste)!)
        let gameOrder = CareerStoryPlanner.chapterOrder(for: .game)
        #expect(gameOrder.firstIndex(of: .formStamps)! < gameOrder.firstIndex(of: .ratingTaste)!)
        let musicOrder = CareerStoryPlanner.chapterOrder(for: .music)
        #expect(musicOrder.firstIndex(of: .formStamps)! < musicOrder.firstIndex(of: .ratingTaste)!)
    }

    @Test
    func domainsToFetchPrunesOnlyOnFreshProfileAndFallsBackToAllOnStaleFailure() {
        let partialStats: [SubjectType: [CollectionType: Int]] = [
            .anime: [.done: 12],
            .book: [:],
            .game: [.doing: 2],
        ]
        #expect(
            CareerStoryPlanner.domainsToFetch(subjectStats: partialStats, profileRefreshFailed: false)
                == [.anime, .game]
        )
        #expect(
            CareerStoryPlanner.domainsToFetch(subjectStats: partialStats, profileRefreshFailed: true)
                == SubjectType.contentDomains
        )
        #expect(
            CareerStoryPlanner.domainsToFetch(subjectStats: [:], profileRefreshFailed: false)
                == SubjectType.contentDomains
        )
    }
}
