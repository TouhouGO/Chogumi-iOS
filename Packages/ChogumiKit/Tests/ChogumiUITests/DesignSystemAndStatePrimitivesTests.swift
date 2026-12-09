import ChogumiModel
import ChogumiUI
import Foundation
import SwiftUI
import Synchronization
import XCTest

private final class MutableTestClock: AppClock {
    private let current: Mutex<Int64>

    init(initialMillis: Int64) {
        self.current = Mutex(initialMillis)
    }

    func nowMillis() -> Int64 {
        current.withLock { $0 }
    }

    func set(_ millis: Int64) {
        current.withLock { $0 = millis }
    }
}

final class DesignSystemAndStatePrimitivesTests: XCTestCase {
    // MARK: - 1. Design Tokens

    func testChogumiTypographyAndControlMetricsTokens() {
        let allTypography: [Font] = [
            ChogumiTypography.heroTitle,
            ChogumiTypography.pageTitle,
            ChogumiTypography.sectionTitle,
            ChogumiTypography.cardTitle,
            ChogumiTypography.bodyReading,
            ChogumiTypography.body,
            ChogumiTypography.meta,
            ChogumiTypography.badge,
            ChogumiTypography.numericBadge,
            ChogumiTypography.numericStat,
            ChogumiTypography.actionPrimary,
            ChogumiTypography.actionSecondary,
            ChogumiTypography.actionCompact,
        ]
        XCTAssertEqual(allTypography.count, 13)
        XCTAssertEqual(ChogumiTypography.heroTitle, .system(.title, design: .default, weight: .bold))
        XCTAssertEqual(ChogumiTypography.pageTitle, .system(.title2, design: .default, weight: .semibold))
        XCTAssertEqual(ChogumiTypography.sectionTitle, .system(.title3, design: .default, weight: .semibold))
        XCTAssertEqual(ChogumiTypography.cardTitle, .system(.headline, design: .default, weight: .semibold))
        XCTAssertEqual(ChogumiTypography.bodyReading, .system(.body, design: .default, weight: .regular))
        XCTAssertEqual(ChogumiTypography.body, .system(.subheadline, design: .default, weight: .regular))
        XCTAssertEqual(ChogumiTypography.meta, .system(.footnote, design: .default, weight: .regular))
        XCTAssertEqual(ChogumiTypography.badge, .system(.caption, design: .default, weight: .medium))
        XCTAssertEqual(ChogumiTypography.actionPrimary, .system(.callout, design: .default, weight: .semibold))
        XCTAssertEqual(ChogumiTypography.actionSecondary, .system(.subheadline, design: .default, weight: .medium))

        XCTAssertEqual(ChogumiSpacing.xxs, 4)
        XCTAssertEqual(ChogumiSpacing.xs, 8)
        XCTAssertEqual(ChogumiSpacing.sm, 12)
        XCTAssertEqual(ChogumiSpacing.md, 16)
        XCTAssertEqual(ChogumiSpacing.lg, 20)
        XCTAssertEqual(ChogumiSpacing.xl, 24)
        XCTAssertEqual(ChogumiSpacing.xxl, 32)
        XCTAssertEqual(ChogumiSpacing.xxxl, 40)

        XCTAssertEqual(ChogumiControlMetrics.primaryButtonMinHeight, 44)
        XCTAssertEqual(ChogumiControlMetrics.primaryButtonMinWidth, 148)
        XCTAssertEqual(ChogumiControlMetrics.primaryButtonHorizontalPadding, 24)
        XCTAssertEqual(ChogumiControlMetrics.primaryButtonVerticalPadding, 8)
        XCTAssertEqual(ChogumiControlMetrics.secondaryButtonMinHeight, 36)
        XCTAssertEqual(ChogumiControlMetrics.secondaryButtonHitHeight, 44)
        XCTAssertEqual(ChogumiControlMetrics.secondaryButtonHorizontalPadding, 16)
        XCTAssertEqual(ChogumiControlMetrics.secondaryButtonVerticalPadding, 8)
        XCTAssertEqual(ChogumiControlMetrics.stateVisualCircleSize, 64)
        XCTAssertEqual(ChogumiControlMetrics.stateCopyMaxWidth, 280)
        XCTAssertEqual(ChogumiControlMetrics.circularIconSide, 44)
        XCTAssertEqual(ChogumiControlMetrics.searchCloseCircleSide, 48)
        XCTAssertEqual(ChogumiControlMetrics.wireframeSize, CGSize(width: 160, height: 120))
        XCTAssertEqual(ChogumiControlMetrics.noticeDefaultBottomInset, 12)
    }

    func testChogumiColorsDynamicResolutionAndRestrainedPalette() {
        var lightEnv = EnvironmentValues()
        lightEnv.colorScheme = .light
        var darkEnv = EnvironmentValues()
        darkEnv.colorScheme = .dark

        let lightCanvas = ChogumiColors.canvas.resolve(in: lightEnv)
        let darkCanvas = ChogumiColors.canvas.resolve(in: darkEnv)
        XCTAssertNotEqual(lightCanvas, darkCanvas)

        // 浅色为暖中性高亮画布。
        XCTAssertGreaterThan(lightCanvas.red, 0.90)
        XCTAssertGreaterThan(lightCanvas.green, 0.90)
        XCTAssertGreaterThan(lightCanvas.blue, 0.90)

        // 深色模式严禁深蓝灰底，主画布采用纯黑 #000000，抬升与次级表面采用无蓝偏的中性炭黑灰阶。
        XCTAssertEqual(darkCanvas.red, 0, accuracy: 0.0001)
        XCTAssertEqual(darkCanvas.green, 0, accuracy: 0.0001)
        XCTAssertEqual(darkCanvas.blue, 0, accuracy: 0.0001)

        for neutralSurface in [
            ChogumiColors.elevated.resolve(in: darkEnv),
            ChogumiColors.surface.resolve(in: darkEnv),
            ChogumiColors.surfaceRaised.resolve(in: darkEnv),
            ChogumiColors.inkPrimary.resolve(in: darkEnv),
            ChogumiColors.inkSecondary.resolve(in: darkEnv),
            ChogumiColors.inkTertiary.resolve(in: darkEnv),
        ] {
            XCTAssertLessThanOrEqual(abs(neutralSurface.blue - neutralSurface.red), 0.025)
        }

        // 强调色克制沉稳（钴蓝灰），非高饱和粉红。
        let lightAccent = ChogumiColors.accent.resolve(in: lightEnv)
        let darkAccent = ChogumiColors.accent.resolve(in: darkEnv)
        XCTAssertGreaterThan(lightAccent.blue, lightAccent.red)
        XCTAssertGreaterThan(darkAccent.blue, darkAccent.red)

        // 封面兜底暗色余晖收拢至纯黑，顶部灵动岛环境微光在 1/2 处完全归零。
        XCTAssertEqual(CoverAmbientPalette.fallback.darkAfterglow, AmbientRGB(r: 0, g: 0, b: 0))
        XCTAssertEqual(ChogumiDarkAmbientHalo.washEndLocation, 0.50, accuracy: 0.0001)
        XCTAssertEqual(ChogumiDarkAmbientHalo.islandCenter, UnitPoint(x: 0.5, y: 0.02))
        XCTAssertEqual(ChogumiDarkAmbientHalo.islandEndRadiusFraction, 0.44, accuracy: 0.0001)
        XCTAssertGreaterThan(ChogumiDarkAmbientHalo.islandPeakOpacity, ChogumiDarkAmbientHalo.washTopOpacity)
    }

    func testChogumiRadiusConcentricAndCornerShape() {
        XCTAssertEqual(ChogumiRadius.concentric(outer: 20, padding: 8), 12)
        XCTAssertEqual(ChogumiRadius.concentric(outer: 16, padding: 12), 4)
        XCTAssertEqual(ChogumiRadius.concentric(outer: 12, padding: 12), 4)
        XCTAssertEqual(ChogumiRadius.concentric(outer: 8, padding: 20), 4)
        XCTAssertEqual(ChogumiRadius.concentric(outer: .nan, padding: 8), 4)
        XCTAssertEqual(ChogumiRadius.concentric(outer: 20, padding: .infinity), 4)

        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let insetPath = shape.inset(by: 2).path(in: CGRect(x: 0, y: 0, width: 120, height: 80))
        XCTAssertFalse(insetPath.isEmpty)
    }

    func testChogumiMotionStaggerAndReducedMotionFallback() {
        XCTAssertEqual(ChogumiMotion.staggerDelay(index: 0, reducedMotion: false), 0, accuracy: 0.0001)
        XCTAssertEqual(ChogumiMotion.staggerDelay(index: -2, reducedMotion: false), 0, accuracy: 0.0001)
        XCTAssertEqual(ChogumiMotion.staggerDelay(index: 1, reducedMotion: false), 0.03, accuracy: 0.0001)
        XCTAssertEqual(ChogumiMotion.staggerDelay(index: 3, reducedMotion: false), 0.09, accuracy: 0.0001)
        XCTAssertEqual(ChogumiMotion.staggerDelay(index: 50, reducedMotion: false), 0.30, accuracy: 0.0001)

        // 减弱动态开启时错峰延迟一律归零。
        XCTAssertEqual(ChogumiMotion.staggerDelay(index: 1, reducedMotion: true), 0, accuracy: 0.0001)
        XCTAssertEqual(ChogumiMotion.staggerDelay(index: 10, reducedMotion: true), 0, accuracy: 0.0001)

        // 动效解析在正常与减弱动态下表现准确。
        XCTAssertEqual(ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: false), ChogumiMotion.enter)
        XCTAssertEqual(
            ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: true),
            ChogumiMotion.reducedCrossFade
        )
        XCTAssertNil(ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: true, allowCrossFade: false))
        XCTAssertNil(ChogumiMotion.resolved(nil, reducedMotion: false))
        XCTAssertNil(ChogumiMotion.resolved(nil, reducedMotion: true))
    }

    // MARK: - 2. MetaText & Text/Date Formatting

    func testMetaTextJoinedUsesWideSpaceAndZeroDots() {
        let joined = MetaText.joined(["TV", "2026 年 7 月", "12 话"])
        XCTAssertEqual(joined, "TV\u{2003}2026 年 7 月\u{2003}12 话")
        for forbidden in ["·", "•", "・", "∙"] {
            XCTAssertFalse(joined.contains(forbidden), "Unexpected separator \(forbidden) in \(joined)")
        }

        // 跳过空串与纯空白段，不留首尾或双倍空白。
        XCTAssertEqual(MetaText.joined(["", "TV", "   ", "12 话", "\n"]), "TV\u{2003}12 话")
        XCTAssertEqual(MetaText.joined([]), "")
        XCTAssertEqual(MetaText.joined(["", "  "]), "")
        XCTAssertEqual(MetaText.joined(["单段"]), "单段")
    }

    func testSpacedCJKAndNoCommaEpisodeNumbers() {
        XCTAssertEqual(ChogumiTextFormatting.spacedCJK("第12集"), "第 12 集")
        XCTAssertEqual(ChogumiTextFormatting.spacedCJK("第 12 集"), "第 12 集")
        XCTAssertEqual(ChogumiTextFormatting.spacedCJK("TV特别版"), "TV 特别版")
        XCTAssertEqual(ChogumiTextFormatting.spacedCJK("登录bgm.tv账号"), "登录 bgm.tv 账号")
        XCTAssertEqual(ChogumiTextFormatting.spacedCJK("（共24话）"), "（共 24 话）")
        XCTAssertEqual(ChogumiTextFormatting.spacedCJK(""), "")

        // 大于等于 1000 的数字绝不含千分位逗号。
        let countLarge = ChogumiTextFormatting.episodeCountText(current: 1024, total: 1200)
        XCTAssertEqual(countLarge, "1024 / 1200")
        XCTAssertFalse(countLarge.contains(","))

        let countUnknownTotal = ChogumiTextFormatting.episodeCountText(current: 1024, total: 0)
        XCTAssertEqual(countUnknownTotal, "1024")
        XCTAssertFalse(countUnknownTotal.contains(","))

        XCTAssertEqual(ChogumiTextFormatting.episodeBadgeText(12.0), "12")
        XCTAssertEqual(ChogumiTextFormatting.episodeBadgeText(12.5), "12.5")
        let badgeLarge = ChogumiTextFormatting.episodeBadgeText(1024.0)
        XCTAssertEqual(badgeLarge, "1024")
        XCTAssertFalse(badgeLarge.contains(","))
        XCTAssertEqual(ChogumiTextFormatting.episodeBadgeText(.nan), "")
    }

    func testDateFormattingAcrossYearBoundaries() {
        let day = BangumiSite.CalendarDay(year: 2026, month: 9, day: 30)
        XCTAssertEqual(ChogumiTextFormatting.formatMonthDay(day: day), "9 月 30 日 周三")
        XCTAssertEqual(
            ChogumiTextFormatting.formatIsoDate(day: BangumiSite.CalendarDay(year: 2026, month: 9, day: 3)),
            "2026-09-03"
        )

        let shanghai = BangumiSite.bangumiTimeZone
        let oct10 = epochMillis(year: 2026, month: 10, day: 10, hour: 12, minute: 0, timeZone: shanghai)
        let oct2 = epochMillis(year: 2026, month: 10, day: 2, hour: 9, minute: 30, timeZone: shanghai)
        XCTAssertEqual(
            ChogumiTextFormatting.formatPastDate(millis: oct2, nowMillis: oct10, timeZone: shanghai),
            "10 月 2 日"
        )

        // 跨年边界（2026-01-01 回看 2025-12-31）：带年份且无千分位逗号。
        let jan1 = epochMillis(year: 2026, month: 1, day: 1, hour: 0, minute: 5, timeZone: shanghai)
        let dec31 = epochMillis(year: 2025, month: 12, day: 31, hour: 23, minute: 50, timeZone: shanghai)
        let crossYear = ChogumiTextFormatting.formatPastDate(millis: dec31, nowMillis: jan1, timeZone: shanghai)
        XCTAssertEqual(crossYear, "2025 年 12 月 31 日")
        XCTAssertFalse(crossYear.contains(","))

        XCTAssertEqual(ChogumiTextFormatting.formatPastDate(millis: 0, nowMillis: oct10, timeZone: shanghai), "")
    }

    func testRelativeTimeTextAcrossRangesYearBoundaryAndDST() throws {
        let shanghai = BangumiSite.bangumiTimeZone
        let now = epochMillis(year: 2026, month: 10, day: 10, hour: 12, minute: 0, timeZone: shanghai)

        XCTAssertEqual(ChogumiTextFormatting.relativeTimeText(millis: 0, nowMillis: now, timeZone: shanghai), "")
        XCTAssertEqual(ChogumiTextFormatting.relativeTimeText(millis: now + 5_000, nowMillis: now, timeZone: shanghai), "刚刚")
        XCTAssertEqual(ChogumiTextFormatting.relativeTimeText(millis: now - 59_999, nowMillis: now, timeZone: shanghai), "刚刚")
        XCTAssertEqual(ChogumiTextFormatting.relativeTimeText(millis: now - 60_000, nowMillis: now, timeZone: shanghai), "1 分钟前")
        XCTAssertEqual(ChogumiTextFormatting.relativeTimeText(millis: now - 3_599_999, nowMillis: now, timeZone: shanghai), "59 分钟前")
        XCTAssertEqual(ChogumiTextFormatting.relativeTimeText(millis: now - 3_600_000, nowMillis: now, timeZone: shanghai), "1 小时前")
        XCTAssertEqual(ChogumiTextFormatting.relativeTimeText(millis: now - 86_399_999, nowMillis: now, timeZone: shanghai), "23 小时前")
        XCTAssertEqual(ChogumiTextFormatting.relativeTimeText(millis: now - 86_400_000, nowMillis: now, timeZone: shanghai), "昨天")
        XCTAssertEqual(ChogumiTextFormatting.relativeTimeText(millis: now - 2 * 86_400_000, nowMillis: now, timeZone: shanghai), "2 天前")
        XCTAssertEqual(ChogumiTextFormatting.relativeTimeText(millis: now - 6 * 86_400_000, nowMillis: now, timeZone: shanghai), "6 天前")
        XCTAssertEqual(ChogumiTextFormatting.relativeTimeText(millis: now - 7 * 86_400_000, nowMillis: now, timeZone: shanghai), "10 月 3 日")

        // 跨年超过 7 天落回带年份日期。
        let jan2 = epochMillis(year: 2026, month: 1, day: 2, hour: 10, minute: 0, timeZone: shanghai)
        let dec23 = epochMillis(year: 2025, month: 12, day: 23, hour: 10, minute: 0, timeZone: shanghai)
        XCTAssertEqual(
            ChogumiTextFormatting.relativeTimeText(millis: dec23, nowMillis: jan2, timeZone: shanghai),
            "2025 年 12 月 23 日"
        )

        // 夏令时回拨（America/New_York 2026-11-01 为 25 小时日）：满 24h 仍在同一自然日时不误报 "0 天前"。
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let fallBackStart = epochMillis(year: 2026, month: 11, day: 1, hour: 0, minute: 15, timeZone: newYork)
        let fallBackSameDay = epochMillis(year: 2026, month: 11, day: 1, hour: 23, minute: 30, timeZone: newYork)
        XCTAssertEqual(
            ChogumiTextFormatting.relativeTimeText(millis: fallBackStart, nowMillis: fallBackSameDay, timeZone: newYork),
            "24 小时前"
        )
        let fallBackNextDay = epochMillis(year: 2026, month: 11, day: 2, hour: 0, minute: 30, timeZone: newYork)
        XCTAssertEqual(
            ChogumiTextFormatting.relativeTimeText(millis: fallBackStart, nowMillis: fallBackNextDay, timeZone: newYork),
            "昨天"
        )

        // 夏令时拨快（America/New_York 2026-03-08 为 23 小时日）。
        let springTarget23h = epochMillis(year: 2026, month: 3, day: 7, hour: 23, minute: 0, timeZone: newYork)
        let springTarget24h = epochMillis(year: 2026, month: 3, day: 7, hour: 22, minute: 0, timeZone: newYork)
        let springNow = epochMillis(year: 2026, month: 3, day: 8, hour: 23, minute: 0, timeZone: newYork)
        XCTAssertEqual(
            ChogumiTextFormatting.relativeTimeText(millis: springTarget23h, nowMillis: springNow, timeZone: newYork),
            "23 小时前"
        )
        XCTAssertEqual(
            ChogumiTextFormatting.relativeTimeText(millis: springTarget24h, nowMillis: springNow, timeZone: newYork),
            "昨天"
        )
    }

    // MARK: - 3. AppTime

    @MainActor
    func testAppTimeBusinessDayAndAiringBoundaryRollover() {
        let shanghai = BangumiSite.bangumiTimeZone
        let beforeMidnight = epochMillis(year: 2026, month: 9, day: 30, hour: 23, minute: 59, second: 59, timeZone: shanghai)
        let clock = MutableTestClock(initialMillis: beforeMidnight)
        let appTime = AppTime(clock: clock)

        XCTAssertEqual(appTime.nowMillis, beforeMidnight)
        XCTAssertEqual(appTime.today, BangumiSite.CalendarDay(year: 2026, month: 9, day: 30, isoWeekday: 3))
        XCTAssertEqual(appTime.airingNow, AiringNow(weekday: 3, minute: AiringMinute(minutes: 23 * 60 + 59)))

        // UTC+8 过零点：业务日切换至 10-01（周四），但放送日（UTC+4）仍在 09-30（周三 24:00）。
        let atMidnight = epochMillis(year: 2026, month: 10, day: 1, hour: 0, minute: 0, second: 0, timeZone: shanghai)
        clock.set(atMidnight)
        appTime.refreshNow()
        XCTAssertEqual(appTime.today, BangumiSite.CalendarDay(year: 2026, month: 10, day: 1, isoWeekday: 4))
        XCTAssertEqual(appTime.airingNow, AiringNow(weekday: 3, minute: AiringMinute(minutes: 24 * 60)))
        XCTAssertEqual(appTime.airingDate, BangumiSite.CalendarDay(year: 2026, month: 9, day: 30, isoWeekday: 3))

        // 北京时间 03:59：仍属周三 27:59。
        let beforeAiringRollover = epochMillis(year: 2026, month: 10, day: 1, hour: 3, minute: 59, second: 0, timeZone: shanghai)
        clock.set(beforeAiringRollover)
        appTime.refreshNow()
        XCTAssertEqual(appTime.airingNow, AiringNow(weekday: 3, minute: AiringMinute(minutes: 27 * 60 + 59)))
        XCTAssertEqual(appTime.airingDate, BangumiSite.CalendarDay(year: 2026, month: 9, day: 30, isoWeekday: 3))

        // 北京时间 04:00：放送日切换至周四 4:00。
        let atAiringRollover = epochMillis(year: 2026, month: 10, day: 1, hour: 4, minute: 0, second: 0, timeZone: shanghai)
        clock.set(atAiringRollover)
        appTime.refreshNow()
        XCTAssertEqual(appTime.airingNow, AiringNow(weekday: 4, minute: AiringMinute(minutes: 4 * 60)))
        XCTAssertEqual(appTime.airingDate, BangumiSite.CalendarDay(year: 2026, month: 10, day: 1, isoWeekday: 4))

        // 整分钟边界计算。
        XCTAssertEqual(AppTime.millisUntilNextMinute(from: 0), 60_000)
        XCTAssertEqual(AppTime.millisUntilNextMinute(from: 15_000), 45_000)
        XCTAssertEqual(AppTime.millisUntilNextMinute(from: 59_999), 1)
        XCTAssertEqual(AppTime.millisUntilNextMinute(from: -1), 1)

        // 启动与停止前台计时（同步立即校时并可干净取消，零 sleep）。
        let later = atAiringRollover + 12_345
        clock.set(later)
        appTime.startForegroundTicks()
        XCTAssertTrue(appTime.isTicking)
        XCTAssertEqual(appTime.nowMillis, later)
        appTime.stopForegroundTicks()
        XCTAssertFalse(appTime.isTicking)
    }

    @MainActor
    func testAppTimeDeallocatesWhileForegroundTicksAreSleeping() async {
        let clock = MutableTestClock(initialMillis: 1_700_000_015_000)
        var appTime: AppTime? = AppTime(clock: clock)
        weak let weakAppTime = appTime

        appTime?.startForegroundTicks()
        XCTAssertEqual(appTime?.isTicking, true)
        await Task.yield()

        appTime = nil
        await Task.yield()
        XCTAssertNil(weakAppTime, "AppTime must not be strongly retained while tick task is sleeping")
    }

    // MARK: - 4. SectionLoadState & FailureNoticeCenter

    @MainActor
    func testSectionLoadStateMappingAndHiddenFailureRetention() {
        let pending: Load<[String]> = .pending
        let pendingState = sectionLoadState(from: pending, isEmpty: \.isEmpty)
        XCTAssertEqual(pendingState, .skeleton)
        if case .content = pendingState {
            XCTFail(".pending must never resolve to .content")
        }

        let cachedReady: Load<[String]> = .ready(["Item A"], fromCache: true)
        XCTAssertEqual(
            sectionLoadState(from: cachedReady, isRefreshing: true, isEmpty: \.isEmpty),
            .content(["Item A"], fromCache: true, isRefreshing: true)
        )

        let freshReady: Load<[String]> = .ready(["Item A"], fromCache: false)
        XCTAssertEqual(
            sectionLoadState(from: freshReady),
            .content(["Item A"], fromCache: false, isRefreshing: false)
        )

        let cachedEmpty: Load<[String]> = .ready([], fromCache: true)
        XCTAssertEqual(sectionLoadState(from: cachedEmpty), .empty(fromCache: true))

        let freshEmpty: Load<[String]> = .ready([], fromCache: false)
        XCTAssertEqual(sectionLoadState(from: freshEmpty), .empty(fromCache: false))

        let failed: Load<[String]> = .failed(.offline)
        XCTAssertEqual(sectionLoadState(from: failed), .error(.offline))

        // 缓存内容在场时刷新失败：保留已有内容，隐藏失败转交 FailureNoticeCenter。
        let networkFailure: Load<[String]> = .failed(.timeout)
        let retainedLoad = cachedReady.advance(to: networkFailure)
        XCTAssertEqual(
            sectionLoadState(from: retainedLoad),
            .content(["Item A"], fromCache: true, isRefreshing: false)
        )
        let hidden = cachedReady.hiddenFailure(of: networkFailure)
        XCTAssertEqual(hidden, .timeout)

        let center = FailureNoticeCenter()
        if let hidden {
            center.post(failure: hidden)
        }
        XCTAssertEqual(center.current?.failure, .timeout)
        XCTAssertEqual(center.current?.message, Failure.timeout.userMessage)
    }

    @MainActor
    func testFailureNoticeCenterDeduplicationQueueAndClearAll() {
        let center = FailureNoticeCenter()
        XCTAssertNil(center.current)
        XCTAssertTrue(center.queued.isEmpty)

        var firstRetryCount = 0
        var updatedRetryCount = 0

        let offlineId = center.post(failure: .offline) {
            firstRetryCount += 1
        }
        XCTAssertEqual(center.current?.id, offlineId)
        XCTAssertEqual(center.current?.message, Failure.offline.userMessage)
        XCTAssertTrue(center.queued.isEmpty)

        // 同失败去重：不入队，保留原 id，并更新重试动作。
        let duplicateOfflineId = center.post(failure: .offline) {
            updatedRetryCount += 1
        }
        XCTAssertEqual(duplicateOfflineId, offlineId)
        XCTAssertTrue(center.queued.isEmpty)
        center.current?.retryAction?()
        XCTAssertEqual(firstRetryCount, 0)
        XCTAssertEqual(updatedRetryCount, 1)

        // 不同失败入队，队列中同失败同样去重。
        let timeoutId = center.post(failure: .timeout)
        let duplicateTimeoutId = center.post(failure: .timeout)
        let httpId = center.post(failure: .http(status: 500))
        XCTAssertEqual(duplicateTimeoutId, timeoutId)
        XCTAssertEqual(center.queued.map(\.id), [timeoutId, httpId])

        // 移除队列中某条不影响当前展示。
        center.dismiss(id: httpId)
        XCTAssertEqual(center.current?.id, offlineId)
        XCTAssertEqual(center.queued.map(\.id), [timeoutId])

        // 关闭当前展示自动推进队列下一条。
        center.dismiss(id: offlineId)
        XCTAssertEqual(center.current?.id, timeoutId)
        XCTAssertTrue(center.queued.isEmpty)

        // clearAll 清空全部。
        center.post(failure: .badResponse)
        XCTAssertEqual(center.queued.count, 1)
        center.clearAll()
        XCTAssertNil(center.current)
        XCTAssertTrue(center.queued.isEmpty)
    }

    // MARK: - 5. LoginGate & SignInPrompt

    @MainActor
    func testLoginGateRedirectsWhenLoggedOutAndRunsWhenLoggedIn() {
        var loginRequests = 0
        var actionRuns = 0

        let loggedOutGate = LoginGate(isLoggedIn: false) {
            loginRequests += 1
        }
        loggedOutGate.run {
            actionRuns += 1
        }
        let gatedWhenOut = loggedOutGate.guardAction {
            actionRuns += 1
        }
        gatedWhenOut.perform()
        gatedWhenOut()

        XCTAssertEqual(actionRuns, 0)
        XCTAssertEqual(loginRequests, 3)

        let loggedInGate = LoginGate(isLoggedIn: true) {
            loginRequests += 1
        }
        loggedInGate.run {
            actionRuns += 1
        }
        let gatedWhenIn = loggedInGate.guardAction {
            actionRuns += 1
        }
        gatedWhenIn.perform()
        gatedWhenIn()

        XCTAssertEqual(actionRuns, 3)
        XCTAssertEqual(loginRequests, 3)

        // 未登录引导文案保持克制，不强制登录、不含中点。
        let copy = "\(SignInPrompt.defaultTitle) \(SignInPrompt.defaultMessage) \(SignInPrompt.defaultActionTitle)"
        XCTAssertFalse(SignInPrompt.defaultMessage.isEmpty)
        for forbidden in ["必须", "强制", "·", "•"] {
            XCTAssertFalse(copy.contains(forbidden), "Unexpected copy token \(forbidden)")
        }

        // EnvironmentValues 默认值与注入行为。
        var env = EnvironmentValues()
        XCTAssertFalse(env.chogumiLoginGate.isLoggedIn)
        XCTAssertNil(env.chogumiAppTime)
        XCTAssertNil(env.chogumiFailureNotices)

        let injectedTime = AppTime(clock: MutableTestClock(initialMillis: 1_700_000_000_000))
        let injectedNotices = FailureNoticeCenter()
        env.chogumiAppTime = injectedTime
        env.chogumiFailureNotices = injectedNotices
        env.chogumiLoginGate = loggedInGate
        XCTAssertTrue(env.chogumiLoginGate.isLoggedIn)
        XCTAssertEqual(env.chogumiAppTime?.nowMillis, 1_700_000_000_000)
        XCTAssertTrue(env.chogumiFailureNotices === injectedNotices)
    }

    @MainActor
    func testPublicSwiftUIViewInitializersCompileCleanly() {
        let center = FailureNoticeCenter()
        _ = MetaText(["TV", "12 话"])
        _ = SectionLoadView(
            load: Load<[String]>.pending,
            isEmpty: \.isEmpty,
            onRetry: {},
            content: { items in Text(verbatim: "\(items.count)") },
            skeleton: { Text("loading") },
            empty: { EmptyWireframeView(message: "暂无内容") }
        )
        _ = SectionFailureView(failure: .offline, style: .section, onRetry: {})
        _ = SectionFailureView(failure: .storage, style: .fullPage, onRetry: {})
        _ = EmptyWireframeArtwork(style: .card)
        _ = EmptyWireframeView(
            style: .grid,
            title: "尚无记录",
            message: "还没有添加任何条目",
            actionTitle: "去看看",
            action: {}
        )
        _ = ChogumiPrimaryButton("登录账号", systemImage: "person.crop.circle", variant: .glassProminent, expands: false, action: {})
        _ = ChogumiPrimaryButton("提交", systemImage: "checkmark", variant: .solidAccent, expands: true, action: {})
        _ = ChogumiPrimaryButton("刷新", systemImage: "arrow.clockwise", variant: .solidInk, action: {})
        _ = ChogumiSecondaryButton("重试", systemImage: "arrow.clockwise", variant: .glass, action: {})
        _ = ChogumiSecondaryButton("取消", systemImage: "xmark", variant: .surfacePill, action: {})
        _ = Button("Styled Primary") {}
            .buttonStyle(ChogumiPrimaryButtonStyle(variant: .solidAccent, expands: true))
        _ = Button("Styled Secondary") {}
            .buttonStyle(ChogumiSecondaryButtonStyle(variant: .surfacePill))
        _ = SignInPrompt(onSignIn: {})
            .chogumiNoticeBottomInset(86)
            .failureNoticeHost(center)
    }

    // MARK: - Helpers

    private func epochMillis(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int = 0,
        timeZone: TimeZone
    ) -> Int64 {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let date = calendar.date(
            from: DateComponents(
                year: year,
                month: month,
                day: day,
                hour: hour,
                minute: minute,
                second: second
            )
        )!
        return Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }
}
