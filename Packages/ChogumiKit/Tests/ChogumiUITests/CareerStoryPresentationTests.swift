import ChogumiModel
import ChogumiUI
import CoreGraphics
import Foundation
import Synchronization
import Testing

struct CareerStoryPresentationTests {
    private static func makeSampleCareer() -> CareerStatistics {
        let day = BangumiSite.CalendarDay(year: 2026, month: 8, day: 15, isoWeekday: 6)
        let subject = SubjectBo(
            id: 101,
            type: .anime,
            name: "药屋少女的呢喃",
            nameCn: "药屋少女的呢喃",
            date: "1994-04-01",
            imageLarge: "https://lain.bgm.tv/pic/cover/l/55/e2/568244_e64dA.jpg",
            ratingScore: 8.5,
            ratingRank: 88,
            collectionTotal: 1_200,
            eps: 24,
            platform: "TV"
        )
        let bookSubject = SubjectBo(
            id: 202,
            type: .book,
            name: "进击的巨人",
            nameCn: "进击的巨人",
            date: "2009-09-09",
            imageLarge: "https://lain.bgm.tv/pic/cover/l/ae/45/8491_cwCVC.jpg",
            ratingScore: 8.9,
            volumes: 34,
            platform: "漫画"
        )
        let rhythm = WatchRhythm(
            rings: [
                YearRing(
                    year: 2026,
                    days: [day: WatchDay(episodes: 26, titles: ["药屋少女的呢喃"])],
                    episodes: 1_146,
                    activeDays: 241,
                    longestStreak: 37,
                    busiestDay: day
                )
            ],
            hours: [62, 48, 21, 8, 3, 1, 1, 2, 4, 6, 9, 14, 22, 18, 15, 17, 20, 26, 34, 41, 55, 72, 96, 108],
            weekdays: [12, 15, 18, 20, 25, 42, 31],
            nightShare: 41,
            lagTiers: [38, 24, 11, 9, 18],
            chaseShare: 62,
            spans: [WatchSpan(subjectId: 101, title: "药屋", start: day, end: day, days: [day: 2])],
            medianSpanDays: 9
        )
        let lineup = Lineup(
            voiceActors: [LineupCount(name: LineupName(id: 1, name: "花泽香菜", avatarURL: nil), works: 41)],
            studios: [LineupCount(name: LineupName(id: 2, name: "京都动画", avatarURL: nil), works: 28)]
        )
        let animeStats = CollectionStatistics(
            totalCount: 842,
            ratedCount: 402,
            averageRating: 6.91,
            statusCounts: [.done: 538, .doing: 14, .wish: 212, .onHold: 31, .dropped: 47],
            scoreCounts: [10: 9, 7: 121],
            topRated: [RatedSubject(subject: subject, score: 10)],
            coverPicks: [subject],
            genreCounts: [RankedStatistic(label: "科幻", count: 142), RankedStatistic(label: "悬疑", count: 88)],
            formCounts: [RankedStatistic(label: "TV", count: 412), RankedStatistic(label: "剧场版", count: 63)],
            genreRatings: ["科幻": 7.2],
            timeMachine: TimeMachine(
                years: [2025, 2026],
                decades: [1990, 2000, 2020],
                cells: [TimeMachineCell(decade: 1990, year: 2025, subjects: [subject])],
                averageLag: 6.2
            ),
            popularity: Popularity(
                points: [PopularityPoint(subjectId: 101, title: "药屋", members: 3412, status: .done)],
                medianMembers: 3412,
                niche: [subject],
                rankTiers: [41, 118, 236, 517, 0]
            ),
            rhythm: rhythm,
            lineup: lineup,
            ratingVerdict: RatingVerdict(ratedCount: 402, myAverage: 6.91, publicAverage: 7.36, gap: -0.45),
            finishRate: 92,
            episodeProgress: 6_064,
            watchTime: WatchTime(minutes: 94_032, estimated: true),
            careerSpan: CareerSpan(startYear: 2014, endYear: 2026, days: 4_412),
            formCovers: ["TV": subject]
        )
        let bookStats = CollectionStatistics(
            totalCount: 318,
            ratedCount: 142,
            averageRating: 7.08,
            statusCounts: [.done: 187, .doing: 5, .wish: 96, .onHold: 12, .dropped: 18],
            scoreCounts: [10: 3],
            topRated: [RatedSubject(subject: bookSubject, score: 10)],
            coverPicks: [bookSubject],
            genreCounts: [RankedStatistic(label: "奇幻", count: 60)],
            formCounts: [RankedStatistic(label: "漫画", count: 112), RankedStatistic(label: "轻小说", count: 46)],
            timeMachine: TimeMachine(
                years: [2026],
                decades: [2000],
                cells: [TimeMachineCell(decade: 2000, year: 2026, subjects: [bookSubject])],
                averageLag: 9.4
            ),
            popularity: Popularity(
                points: [PopularityPoint(subjectId: 202, title: "进击的巨人", members: 1208, status: .done)],
                medianMembers: 1208,
                niche: [bookSubject],
                rankTiers: [10, 20, 30, 40, 0]
            ),
            ratingVerdict: RatingVerdict(ratedCount: 142, myAverage: 7.08, publicAverage: 7.05, gap: 0.03),
            finishRate: 91,
            volumeProgress: 734,
            chapterProgress: 2_180,
            careerSpan: CareerSpan(startYear: 2016, endYear: 2026, days: 3_620),
            longestBookSeries: LongestBookSeries(subject: bookSubject, volumes: 34),
            formCovers: ["漫画": bookSubject]
        )
        return CareerStatistics(byType: [.anime: animeStats, .book: bookStats], overall: animeStats)
    }

    @Test
    func accessibilitySummaryIsNonEmptyAndNeverUsesForbiddenMiddleDotOrTA() {
        let career = Self.makeSampleCareer()
        let forbiddenDots = ["\u{00B7}", "\u{2022}", "\u{30FB}", "\u{22C5}", "\u{2219}", "\u{2027}", "\u{FF65}"]

        for chapter in CareerStoryChapterID.allCases {
            let domain: CareerStoryDomain = (chapter == .bookshelf || chapter == .finishRate) ? .book : .all
            for isSelf in [true, false] {
                let summary = CareerStoryPresentation.accessibilitySummary(
                    for: chapter,
                    domain: domain,
                    statistics: career,
                    displayName: "椎名",
                    isSelf: isSelf
                )
                #expect(!summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #expect(!summary.contains("TA"))
                for dot in forbiddenDots {
                    #expect(!summary.contains(dot))
                }
            }
        }
    }

    @Test
    func domainCopyUsesSubjectTypeVerbsAndFinishConclusions() {
        #expect(CareerStoryDomainCopy.of(.book).doneVerb == "读过")
        #expect(CareerStoryDomainCopy.of(.game).doneVerb == "玩过")
        #expect(CareerStoryDomainCopy.of(.music).doneVerb == "听过")
        #expect(CareerStoryDomainCopy.of(.anime).doneVerb == "看过")
        #expect(CareerStoryDomainCopy.of(.real).doneVerb == "看过")

        #expect(CareerStoryPresentation.finishConclusion(domain: .book, statusCounts: [.done: 187, .dropped: 18]) == "读到最后的，是半途放下的 10 倍")
        #expect(CareerStoryPresentation.finishConclusion(domain: .game, statusCounts: [.done: 96, .dropped: 19]) == "弃坑 19 款")
        #expect(CareerStoryPresentation.finishConclusion(domain: .game, statusCounts: [.done: 96, .dropped: 0]) == "目前还没有弃坑过")
    }

    @Test
    func watchTimeAndChaseLagSummariesHandleZeroAndShortEdgeCases() {
        let zeroWatch = CollectionStatistics(
            totalCount: 1,
            watchTime: WatchTime(minutes: 0, estimated: true)
        )
        let shortWatch = CollectionStatistics(
            totalCount: 2,
            watchTime: WatchTime(minutes: 144, estimated: true)
        )
        let zeroCareer = CareerStatistics(byType: [.anime: zeroWatch], overall: zeroWatch)
        let shortCareer = CareerStatistics(byType: [.anime: shortWatch], overall: shortWatch)

        let zeroSummary = CareerStoryPresentation.accessibilitySummary(
            for: .watchTime,
            domain: .anime,
            statistics: zeroCareer,
            displayName: "椎名",
            isSelf: true
        )
        #expect(zeroSummary.contains("暂无"))

        let shortSummary = CareerStoryPresentation.accessibilitySummary(
            for: .watchTime,
            domain: .anime,
            statistics: shortCareer,
            displayName: "椎名",
            isSelf: true
        )
        #expect(shortSummary.contains("2 小时 24 分钟"))
        #expect(!shortSummary.contains("不眠不休"))

        let day = BangumiSite.CalendarDay(year: 2026, month: 8, day: 15, isoWeekday: 6)
        let weekOnlyRhythm = WatchRhythm(
            rings: [],
            hours: Array(repeating: 0, count: 24),
            weekdays: Array(repeating: 0, count: 7),
            nightShare: 0,
            lagTiers: [0, 60, 20, 10, 10],
            chaseShare: 60,
            spans: [WatchSpan(subjectId: 1, title: "A", start: day, end: day, days: [day: 1])],
            medianSpanDays: nil
        )
        let weekOnlyStats = CollectionStatistics(totalCount: 10, rhythm: weekOnlyRhythm)
        let weekOnlyCareer = CareerStatistics(byType: [.anime: weekOnlyStats], overall: weekOnlyStats)
        let chaseSummary = CareerStoryPresentation.accessibilitySummary(
            for: .chaseLag,
            domain: .anime,
            statistics: weekOnlyCareer,
            displayName: "椎名",
            isSelf: true
        )
        #expect(chaseSummary.contains("60% 的集数在播出后一周内就看了"))
        #expect(!chaseSummary.contains("0 天"))
    }

    @Test
    func sealLinesSplitTraitAndNounCleanly() {
        let split = CareerStoryPresentation.sealLines(for: CareerPersona(type: .anime, genre: "科幻", trait: .strict))
        #expect(split.top == "挑剔的")
        #expect(split.bottom == "科幻迷")

        let bookSplit = CareerStoryPresentation.sealLines(for: CareerPersona(type: .book, genre: "奇幻", trait: .even))
        #expect(bookSplit.top == "随和的")
        #expect(bookSplit.bottom == "奇幻书虫")
    }

    @Test
    func loopRenderingPreservesFrozenPoseWhenPausedAndDisablesStaticModes() {
        #expect(CareerStoryPresentation.shouldRenderLoops(phase: .entering, reduceMotion: false, isShareExport: false))
        #expect(CareerStoryPresentation.shouldRenderLoops(phase: .paused, reduceMotion: false, isShareExport: false))
        #expect(!CareerStoryPresentation.shouldRenderLoops(phase: .idle, reduceMotion: false, isShareExport: false))
        #expect(!CareerStoryPresentation.shouldRenderLoops(phase: .settled, reduceMotion: false, isShareExport: false))
        #expect(!CareerStoryPresentation.shouldRenderLoops(phase: .paused, reduceMotion: true, isShareExport: false))
        #expect(!CareerStoryPresentation.shouldRenderLoops(phase: .entering, reduceMotion: false, isShareExport: true))
    }

    @Test
    func nichePopularityNoteDescribesMeasuredMedianWithoutSitePercentileClaim() {
        let underTenK = CareerStoryPresentation.nichePopularityNote(medianMembers: 3_412)
        let boundaryUnder = CareerStoryPresentation.nichePopularityNote(medianMembers: 9_999)
        let atTenK = CareerStoryPresentation.nichePopularityNote(medianMembers: 10_000)
        let overTenK = CareerStoryPresentation.nichePopularityNote(medianMembers: 24_500)

        #expect(underTenK == "过半藏品的收藏人数不足一万。")
        #expect(boundaryUnder == "过半藏品的收藏人数不足一万。")
        #expect(atTenK == "至少一半藏品的收藏人数过万。")
        #expect(overTenK == "至少一半藏品的收藏人数过万。")
        for text in [underTenK, boundaryUnder, atTenK, overTenK] {
            #expect(!text.contains("全站一半的人"))
        }
    }

    @Test
    func timeMachineLeadTextDistinguishesMissingLagFromImmediateViewing() {
        let missing = CareerStoryPresentation.timeMachineLeadText(
            averageLag: nil,
            domain: .anime,
            isSelf: true,
            displayName: "椎名"
        )
        #expect(!missing.isImmediate)
        #expect(missing.headline == "收藏年代分布")
        #expect(!missing.headline.contains("当季"))
        #expect(!missing.description.contains("紧跟着"))

        let immediate = CareerStoryPresentation.timeMachineLeadText(
            averageLag: 0.4,
            domain: .anime,
            isSelf: true,
            displayName: "椎名"
        )
        #expect(immediate.isImmediate)
        #expect(immediate.headline == "几乎都是当季就看")

        let lagged = CareerStoryPresentation.timeMachineLeadText(
            averageLag: 6.2,
            domain: .anime,
            isSelf: true,
            displayName: "椎名"
        )
        #expect(!lagged.isImmediate)
        #expect(lagged.headline == "平均晚 6.2 年")
    }

    @Test
    func boundedPreloaderCancelsSlowLoadsImmediatelyWhenDeadlineFires() async {
        final class SignalBox: @unchecked Sendable {
            private let state = Mutex<(fired: Bool, continuation: CheckedContinuation<Void, Never>?)>((false, nil))

            func wait() async {
                await withCheckedContinuation { cont in
                    let shouldResumeNow = state.withLock { box -> Bool in
                        if box.fired { return true }
                        box.continuation = cont
                        return false
                    }
                    if shouldResumeNow {
                        cont.resume()
                    }
                }
            }

            func fire() {
                let cont = state.withLock { box -> CheckedContinuation<Void, Never>? in
                    guard !box.fired else { return nil }
                    box.fired = true
                    let existing = box.continuation
                    box.continuation = nil
                    return existing
                }
                cont?.resume()
            }
        }

        // 1. 全部请求慢阻时，独立 deadline 一到立即取消所有挂起请求并返回，不被 group.next() 死等。
        let deadlineSignal = SignalBox()
        let startedSlow = Mutex<Int>(0)
        let cancelledSlow = Mutex<Int>(0)

        let timedOutResults = await CareerStoryBoundedPreloader.run(
            keys: ["slow1", "slow2", "slow3", "slow4"],
            maxConcurrent: 4,
            waitDeadline: {
                await deadlineSignal.wait()
            },
            load: { _ in
                let cancelState = Mutex<(cancelled: Bool, continuation: CheckedContinuation<String?, Never>?)>((false, nil))
                return await withTaskCancellationHandler {
                    await withCheckedContinuation { cont in
                        let resumeImmediately = cancelState.withLock { box -> Bool in
                            if box.cancelled { return true }
                            box.continuation = cont
                            return false
                        }
                        if resumeImmediately {
                            cont.resume(returning: nil)
                        } else {
                            let count = startedSlow.withLock { value -> Int in
                                value += 1
                                return value
                            }
                            if count == 4 {
                                deadlineSignal.fire()
                            }
                        }
                    }
                } onCancel: {
                    cancelledSlow.withLock { $0 += 1 }
                    let cont = cancelState.withLock { box -> CheckedContinuation<String?, Never>? in
                        box.cancelled = true
                        let existing = box.continuation
                        box.continuation = nil
                        return existing
                    }
                    cont?.resume(returning: nil)
                }
            }
        )

        #expect(timedOutResults.isEmpty)
        #expect(cancelledSlow.withLock { $0 } == 4)

        // 2. 全部请求在预算内完成时，立即取消挂起的 deadline 任务并返回全量结果。
        let deadlineCancelled = Mutex<Bool>(false)
        let fastResults = await CareerStoryBoundedPreloader.run(
            keys: ["fast1", "fast2"],
            maxConcurrent: 4,
            waitDeadline: {
                let cancelState = Mutex<(cancelled: Bool, continuation: CheckedContinuation<Void, Never>?)>((false, nil))
                await withTaskCancellationHandler {
                    await withCheckedContinuation { cont in
                        let resumeImmediately = cancelState.withLock { box -> Bool in
                            if box.cancelled { return true }
                            box.continuation = cont
                            return false
                        }
                        if resumeImmediately {
                            cont.resume()
                        }
                    }
                } onCancel: {
                    deadlineCancelled.withLock { $0 = true }
                    let cont = cancelState.withLock { box -> CheckedContinuation<Void, Never>? in
                        box.cancelled = true
                        let existing = box.continuation
                        box.continuation = nil
                        return existing
                    }
                    cont?.resume()
                }
            },
            load: { key in
                "img-\(key)"
            }
        )

        #expect(fastResults == ["fast1": "img-fast1", "fast2": "img-fast2"])
        #expect(deadlineCancelled.withLock { $0 })
    }

    @Test
    func parallaxMathComputesFlatOffsetsBackdropVeilAndLiveIncomingElapsed() {
        let width: CGFloat = 400

        let start = CareerStoryParallaxMath.resolve(
            direction: 1,
            progress: 0.0,
            width: width,
            reducedMotion: false
        )
        #expect(abs(start.outgoingOffsetX - 0) < 1e-6)
        #expect(abs(start.outgoingBackdropVeilOpacity - 0) < 1e-6)
        #expect(abs(start.incomingOffsetX - 400) < 1e-6)
        #expect(abs(start.incomingElapsedOverride - 0) < 1e-6)
        #expect(start.outgoingOpacity == 1.0)
        #expect(start.incomingOpacity == 1.0)

        let midForward = CareerStoryParallaxMath.resolve(
            direction: 1,
            progress: 0.5,
            width: width,
            reducedMotion: false
        )
        #expect(abs(midForward.outgoingOffsetX - (-56.0)) < 1e-6)
        #expect(abs(midForward.outgoingBackdropVeilOpacity - 0.14) < 1e-6)
        #expect(abs(midForward.incomingOffsetX - 200.0) < 1e-6)
        #expect(abs(midForward.incomingElapsedOverride - 0.125) < 1e-6)

        let midBackward = CareerStoryParallaxMath.resolve(
            direction: -1,
            progress: 0.5,
            width: width,
            reducedMotion: false
        )
        #expect(abs(midBackward.outgoingOffsetX - 56.0) < 1e-6)
        #expect(abs(midBackward.outgoingBackdropVeilOpacity - 0.14) < 1e-6)
        #expect(abs(midBackward.incomingOffsetX - (-200.0)) < 1e-6)

        let tapCommit = CareerStoryParallaxMath.resolve(
            direction: 1,
            progress: 1.0,
            width: width,
            reducedMotion: false,
            isInteractive: false,
            isCancelling: false,
            commitBaseElapsed: CareerStoryParallaxMath.idleNeighborPreviewElapsed,
            animElapsed: 0.34
        )
        #expect(abs(tapCommit.outgoingOffsetX - (-112.0)) < 1e-6)
        #expect(abs(tapCommit.outgoingBackdropVeilOpacity - 0.28) < 1e-6)
        #expect(abs(tapCommit.incomingOffsetX - 0.0) < 1e-6)
        #expect(abs(tapCommit.incomingElapsedOverride - 0.59) < 1e-6)

        let cancelling = CareerStoryParallaxMath.resolve(
            direction: 1,
            progress: 0.2,
            width: width,
            reducedMotion: false,
            isInteractive: false,
            isCancelling: true,
            commitBaseElapsed: 0.1,
            animElapsed: 0.08
        )
        #expect(abs(cancelling.incomingElapsedOverride - 0.05) < 1e-6)

        let clampedLow = CareerStoryParallaxMath.resolve(
            direction: 1,
            progress: -0.4,
            width: width,
            reducedMotion: false
        )
        #expect(clampedLow.clampedProgress == 0.0)
        #expect(abs(clampedLow.incomingOffsetX - 400.0) < 1e-6)

        let clampedHigh = CareerStoryParallaxMath.resolve(
            direction: 1,
            progress: 1.5,
            width: width,
            reducedMotion: false
        )
        #expect(clampedHigh.clampedProgress == 1.0)
        #expect(abs(clampedHigh.incomingOffsetX - 0.0) < 1e-6)
    }

    @Test
    func parallaxMathFallsBackToZeroOffsetCrossfadeUnderReduceMotion() {
        let crossfade = CareerStoryParallaxMath.resolve(
            direction: 1,
            progress: 0.4,
            width: 400,
            reducedMotion: true
        )
        #expect(crossfade.outgoingOffsetX == 0)
        #expect(crossfade.incomingOffsetX == 0)
        #expect(crossfade.outgoingBackdropVeilOpacity == 0)
        #expect(abs(crossfade.outgoingOpacity - 0.6) < 1e-6)
        #expect(abs(crossfade.incomingOpacity - 0.4) < 1e-6)
        #expect(crossfade.incomingElapsedOverride == 60.0)
    }

    @Test
    func parallaxDeckIndicesAndReleaseDurationsMatchSpec() {
        #expect(CareerStoryParallaxMath.deckIndices(around: 0, chapterCount: 16) == [0, 1])
        #expect(CareerStoryParallaxMath.deckIndices(around: 5, chapterCount: 16) == [4, 5, 6])
        #expect(CareerStoryParallaxMath.deckIndices(around: 15, chapterCount: 16) == [14, 15])
        #expect(CareerStoryParallaxMath.deckIndices(around: 0, chapterCount: 1) == [0])
        #expect(CareerStoryParallaxMath.deckIndices(around: 0, chapterCount: 0).isEmpty)

        #expect(abs(CareerStoryParallaxMath.releaseCommitDuration(fromProgress: 0.0) - 0.32) < 1e-6)
        #expect(abs(CareerStoryParallaxMath.releaseCommitDuration(fromProgress: 0.25) - 0.24) < 1e-6)
        #expect(abs(CareerStoryParallaxMath.releaseCommitDuration(fromProgress: 0.9) - 0.16) < 1e-6)

        #expect(abs(CareerStoryParallaxMath.releaseCancelDuration(fromProgress: 1.0) - 0.26) < 1e-6)
        #expect(abs(CareerStoryParallaxMath.releaseCancelDuration(fromProgress: 0.2) - 0.15) < 1e-6)

        #expect(CareerStoryParallaxMath.shouldCommitDrag(dx: -100, velocityX: 0, width: 400, hasTargetChapter: true))
        #expect(CareerStoryParallaxMath.shouldCommitDrag(dx: -120, velocityX: 120, width: 400, hasTargetChapter: true))
        #expect(!CareerStoryParallaxMath.shouldCommitDrag(dx: -60, velocityX: -200, width: 400, hasTargetChapter: true))
        #expect(CareerStoryParallaxMath.shouldCommitDrag(dx: -16, velocityX: -500, width: 400, hasTargetChapter: true))
        #expect(CareerStoryParallaxMath.shouldCommitDrag(dx: 16, velocityX: 500, width: 400, hasTargetChapter: true))
        #expect(CareerStoryParallaxMath.shouldCommitDrag(dx: -20, velocityX: -500, width: 400, hasTargetChapter: true))
        #expect(CareerStoryParallaxMath.shouldCommitDrag(dx: 20, velocityX: 500, width: 400, hasTargetChapter: true))
        #expect(!CareerStoryParallaxMath.shouldCommitDrag(dx: -150, velocityX: -900, width: 400, hasTargetChapter: false))

        // 反向回甩取消：即便位移已超 22% 屏宽，松手反向速度达 300pt/s 及以上必须取消翻页
        #expect(!CareerStoryParallaxMath.shouldCommitDrag(dx: -100, velocityX: 300, width: 400, hasTargetChapter: true))
        #expect(!CareerStoryParallaxMath.shouldCommitDrag(dx: -130, velocityX: 700, width: 400, hasTargetChapter: true))
        #expect(!CareerStoryParallaxMath.shouldCommitDrag(dx: 100, velocityX: -300, width: 400, hasTargetChapter: true))
        #expect(!CareerStoryParallaxMath.shouldCommitDrag(dx: 130, velocityX: -700, width: 400, hasTargetChapter: true))

        // 回甩过零点保护：穿过 x = 0 后微小位移（abs(dx) < 16）伴随高速不得误判向反方向翻章
        #expect(!CareerStoryParallaxMath.shouldCommitDrag(dx: 0, velocityX: 800, width: 400, hasTargetChapter: true))
        #expect(!CareerStoryParallaxMath.shouldCommitDrag(dx: 2, velocityX: 700, width: 400, hasTargetChapter: true))
        #expect(!CareerStoryParallaxMath.shouldCommitDrag(dx: 15, velocityX: 600, width: 400, hasTargetChapter: true))
        #expect(!CareerStoryParallaxMath.shouldCommitDrag(dx: -2, velocityX: -700, width: 400, hasTargetChapter: true))
        #expect(!CareerStoryParallaxMath.shouldCommitDrag(dx: -15, velocityX: -600, width: 400, hasTargetChapter: true))
    }

    @Test
    func playbackMathDerivesReadOnlyAnchorElapsedAndRemainingMilestones() {
        let anchor = Date(timeIntervalSinceReferenceDate: 1_000)
        let pausedElapsed = CareerStoryPlaybackMath.currentElapsed(
            accumulatedElapsed: 1.25,
            runAnchorDate: nil,
            at: anchor.addingTimeInterval(10.0)
        )
        #expect(abs(pausedElapsed - 1.25) < 1e-6)

        let runningElapsed = CareerStoryPlaybackMath.currentElapsed(
            accumulatedElapsed: 0.59,
            runAnchorDate: anchor,
            at: anchor.addingTimeInterval(2.35)
        )
        #expect(abs(runningElapsed - 2.94) < 1e-6)

        let clockSkewElapsed = CareerStoryPlaybackMath.currentElapsed(
            accumulatedElapsed: 0.59,
            runAnchorDate: anchor,
            at: anchor.addingTimeInterval(-0.5)
        )
        #expect(abs(clockSkewElapsed - 0.59) < 1e-6)

        let postmarkDue = CareerStoryPlaybackMath.nextMilestone(
            for: .formStamps,
            elapsed: 0.59,
            hasFiredPostmark: false,
            hasFiredSeal: false,
            autoAdvanceEnabled: true,
            hasNextChapter: true
        )
        #expect(postmarkDue?.kind == .postmarkHaptic)
        #expect(abs((postmarkDue?.delaySeconds ?? 0) - 0.86) < 1e-6)

        let afterPostmarkResumed = CareerStoryPlaybackMath.nextMilestone(
            for: .formStamps,
            elapsed: 3.0,
            hasFiredPostmark: true,
            hasFiredSeal: false,
            autoAdvanceEnabled: true,
            hasNextChapter: true
        )
        #expect(afterPostmarkResumed?.kind == .autoAdvance)
        #expect(abs((afterPostmarkResumed?.delaySeconds ?? 0) - 4.5) < 1e-6)

        let sealDue = CareerStoryPlaybackMath.nextMilestone(
            for: .persona,
            elapsed: 0.5,
            hasFiredPostmark: false,
            hasFiredSeal: false,
            autoAdvanceEnabled: true,
            hasNextChapter: false
        )
        #expect(sealDue?.kind == .sealHaptic)
        #expect(abs((sealDue?.delaySeconds ?? 0) - 1.22) < 1e-6)

        let personaAfterSeal = CareerStoryPlaybackMath.nextMilestone(
            for: .persona,
            elapsed: 1.8,
            hasFiredPostmark: false,
            hasFiredSeal: true,
            autoAdvanceEnabled: true,
            hasNextChapter: false
        )
        #expect(personaAfterSeal == nil)

        let voiceOverFreeze = CareerStoryPlaybackMath.nextMilestone(
            for: .opening,
            elapsed: 1.2,
            hasFiredPostmark: false,
            hasFiredSeal: false,
            autoAdvanceEnabled: false,
            hasNextChapter: true
        )
        #expect(voiceOverFreeze?.kind == .freezeLoopAtEnd)
        #expect(abs((voiceOverFreeze?.delaySeconds ?? 0) - 3.8) < 1e-6)
    }
}
