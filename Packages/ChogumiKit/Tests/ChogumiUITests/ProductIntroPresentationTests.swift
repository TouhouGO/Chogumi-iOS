import ChogumiModel
import ChogumiUI
import CoreGraphics
import Foundation
import Testing

struct ProductIntroPresentationTests {
    @Test
    func visibilityPolicyOnlyShowsForConfirmedGuestWithUnseenVersion() {
        #expect(
            ProductIntroPolicy.shouldShowIntro(
                sessionState: .unauthenticated,
                seenVersion: 0
            ) == true
        )
        #expect(
            ProductIntroPolicy.shouldShowIntro(
                sessionState: .unauthenticated,
                seenVersion: ProductIntroPolicy.currentVersion
            ) == false
        )
        #expect(
            ProductIntroPolicy.shouldShowIntro(
                sessionState: .initializing,
                seenVersion: 0
            ) == false
        )
        #expect(
            ProductIntroPolicy.shouldShowIntro(
                sessionState: .initializationError,
                seenVersion: 0
            ) == false
        )
        #expect(
            ProductIntroPolicy.shouldShowIntro(
                sessionState: .authenticated(SignedInAccount(userId: 1001, username: "chogumi")),
                seenVersion: 0
            ) == false
        )
    }

    @Test
    func persistencePolicyOnlyWritesOnLandingCompletedOrAuthenticated() {
        #expect(ProductIntroPolicy.shouldPersistSeen(for: .landingCompleted) == true)
        #expect(ProductIntroPolicy.shouldPersistSeen(for: .authenticated) == true)
        #expect(ProductIntroPolicy.shouldPersistSeen(for: .interrupted) == false)
    }

    @Test
    func launchGatePreventsUnboundedRetryLoopWhenAuthenticatedPersistenceRollsBack() {
        let account = SignedInAccount(userId: 7, username: "demo")
        var gate = ProductIntroLaunchGate()

        // 1. 初始化阶段保持静止
        #expect(gate.evaluate(sessionState: .initializing, seenVersion: 0) == .none)

        // 2. 已登录但本地版本号仍为 0 时仅触发一次自动补写
        #expect(gate.evaluate(sessionState: .authenticated(account), seenVersion: 0) == .markSeen)

        // 3. 即使落盘失败回滚导致 seenVersion 仍为 0 并反复回调评估，也不得再次自动入队
        #expect(gate.evaluate(sessionState: .authenticated(account), seenVersion: 0) == .none)
        #expect(gate.evaluate(sessionState: .authenticated(account), seenVersion: 0) == .none)

        // 4. 随后退出登录也不会突然重播冷启介绍
        #expect(gate.evaluate(sessionState: .unauthenticated, seenVersion: 0) == .none)

        // 5. 游客冷启展示介绍后，显式标记已看过若失败回滚亦不会在登录态反复触发自动补写
        var guestGate = ProductIntroLaunchGate()
        #expect(guestGate.evaluate(sessionState: .unauthenticated, seenVersion: 0) == .showIntro)
        #expect(guestGate.evaluate(sessionState: .unauthenticated, seenVersion: 0) == .none)
        guestGate.recordExplicitMarkAttempt()
        #expect(guestGate.evaluate(sessionState: .authenticated(account), seenVersion: 0) == .none)
    }

    @Test
    func stateMachineHandlesAutoAdvancePauseResumeSwipeSkipAndLandingLock() {
        var sm = ProductIntroStateMachine(startsWithIntro: true)
        #expect(sm.phase == .intro(page: 0))
        #expect(sm.shouldPlayGenesis == true)

        // Page 0 right swipe / goBack is a no-op; rubber-band dampens positive drag.
        #expect(sm.dampedDragTranslationX(100) == 30)
        #expect(sm.goBack().isEmpty)
        #expect(sm.phase == .intro(page: 0))

        // Auto-advance respects hold pause, reduced motion, and VoiceOver.
        sm.setPausedByHold(true)
        #expect(sm.tick(delta: 10, reducedMotion: false, voiceOverRunning: false).isEmpty)
        #expect(sm.phase == .intro(page: 0))

        sm.setPausedByHold(false)
        #expect(sm.tick(delta: 10, reducedMotion: true, voiceOverRunning: false).isEmpty)
        #expect(sm.tick(delta: 10, reducedMotion: false, voiceOverRunning: true).isEmpty)
        #expect(sm.phase == .intro(page: 0))

        // Partial tick fills progress bar without advancing; completing duration advances to page 1.
        _ = sm.tick(delta: 3.7, reducedMotion: false, voiceOverRunning: false)
        #expect(abs(sm.segmentFillFraction(for: 0) - 0.5) < 0.001)
        let advanced = sm.tick(delta: 3.8, reducedMotion: false, voiceOverRunning: false)
        #expect(advanced == [.enteredPage(1, direction: 1)])
        #expect(sm.phase == .intro(page: 1))
        #expect(sm.segmentFillFraction(for: 0) == 1.0)

        // Swiping right returns to page 0 without replaying genesis.
        let swipeBack = sm.resolveSwipeEnd(translationX: 85, velocityX: 0)
        #expect(swipeBack.resolution == .wentBack)
        #expect(sm.phase == .intro(page: 0))
        #expect(sm.shouldPlayGenesis == false)

        // Small drag rebounds without changing page.
        let rebound = sm.resolveSwipeEnd(translationX: -20, velocityX: -50)
        #expect(rebound.resolution == .rebounded)
        #expect(sm.phase == .intro(page: 0))

        // Fast flick left advances.
        let flickForward = sm.resolveSwipeEnd(translationX: -12, velocityX: -420)
        #expect(flickForward.resolution == .advanced)
        #expect(sm.phase == .intro(page: 1))

        // Skip jumps directly to landing; landing locks against going back or skipping again.
        let skipped = sm.skipToLanding()
        #expect(skipped == [.beganLanding])
        #expect(sm.phase == .landing)
        #expect(sm.goBack().isEmpty)
        #expect(sm.advanceNext().isEmpty)
        #expect(sm.skipToLanding().isEmpty)
        #expect(sm.resolveSwipeEnd(translationX: 200, velocityX: 800).resolution == .ignored)

        // Settling landing moves to login and triggers seen persistence exactly once.
        let midLanding = sm.tick(delta: 1.0, reducedMotion: false, voiceOverRunning: false)
        #expect(midLanding.isEmpty)
        #expect(sm.phase == .landing)
        #expect(sm.hasPersistedSeen == false)

        let settled = sm.tick(delta: 1.1, reducedMotion: false, voiceOverRunning: false)
        #expect(settled == [.completedLandingAndPersistSeen])
        #expect(sm.phase == .login)
        #expect(sm.hasPersistedSeen == true)

        // Login phase cannot go back to intro and never double-persists.
        #expect(sm.goBack().isEmpty)
        #expect(sm.advanceNext().isEmpty)
        #expect(sm.recordAuthenticated() == false)
    }

    @Test
    func heroKeyframeInterpolationHandlesEndpointsMidpointClampingAndRotation() {
        let start = ProductIntroHeroKeyframe(
            centerX: 100,
            centerY: 200,
            width: 80,
            height: 120,
            cornerRadius: 8,
            rotationDegrees: 0
        )
        let end = ProductIntroHeroKeyframe(
            centerX: 300,
            centerY: 400,
            width: 200,
            height: 280,
            cornerRadius: 20,
            rotationDegrees: -14
        )

        #expect(ProductIntroHeroKeyframe.interpolate(from: start, to: end, progress: 0) == start)
        #expect(ProductIntroHeroKeyframe.interpolate(from: start, to: end, progress: 1) == end)
        #expect(ProductIntroHeroKeyframe.interpolate(from: start, to: end, progress: -0.5) == start)
        #expect(ProductIntroHeroKeyframe.interpolate(from: start, to: end, progress: 1.5) == end)

        let mid = ProductIntroHeroKeyframe.interpolate(from: start, to: end, progress: 0.5)
        #expect(abs(mid.centerX - 200) < 0.001)
        #expect(abs(mid.centerY - 300) < 0.001)
        #expect(abs(mid.width - 140) < 0.001)
        #expect(abs(mid.height - 200) < 0.001)
        #expect(abs(mid.cornerRadius - 14) < 0.001)
        #expect(abs(mid.rotationDegrees - (-7)) < 0.001)
    }

    @Test
    func phyllotaxisCoordinatesMatchGoldenAngleFormulaAt3_50_95() {
        #expect(ProductIntroPhyllotaxis.seeds.count == 93)
        for index in [3, 50, 95] {
            let seed = ProductIntroPhyllotaxis.seed(at: index)
            let expectedAngle = Double(index) * 137.508
            let expectedRadius = 18.5 * sqrt(Double(index))
            let expectedWidth = 18.0 + min(22.0, expectedRadius * 0.12)
            let expectedHeight = expectedWidth * 1.42

            #expect(abs(seed.angleDegrees - expectedAngle) < 0.0001)
            #expect(abs(Double(seed.radius) - expectedRadius) < 0.001)
            #expect(abs(Double(seed.width) - expectedWidth) < 0.001)
            #expect(abs(Double(seed.height) - expectedHeight) < 0.001)
            #expect(abs(seed.burstX - seed.x * 1.4) < 0.01)
            #expect(abs(seed.burstY - seed.y * 1.4) < 0.01)
        }
    }

    @Test
    func exploreTemplatesGeometryCoversAllSixTemplatesAndCoprimeCoverSelection() {
        let expectedVisible: [(ProductIntroExploreTemplates.Template, Int)] = [
            (.posterRow, 12),
            (.posterWall, 8),
            (.cascadeWide, 4),
            (.stackedTile, 6),
            (.rankingCard, 3),
            (.posterCollage, 12),
        ]

        for (template, expectedCount) in expectedVisible {
            let layouts = (0..<ProductIntroExploreTemplates.itemCount).map {
                ProductIntroExploreTemplates.itemLayout(slot: $0, in: template)
            }
            let visibleCount = layouts.filter { $0.opacity > 0.5 }.count
            #expect(visibleCount == expectedCount)
            #expect(template.visibleItemCount == expectedCount)

            let lead = layouts[0]
            let hero = ProductIntroExploreTemplates.heroKeyframe(for: template)
            #expect(abs(hero.centerX - lead.centerX) < 0.001)
            #expect(abs(hero.centerY - lead.centerY) < 0.001)
            #expect(abs(hero.width - lead.width) < 0.001)
            #expect(abs(hero.height - lead.height) < 0.001)
            #expect(abs(hero.rotationDegrees - lead.rotationDegrees) < 0.001)
        }

        // Cascade wide rotates visible 2x2 posters by -14 degrees.
        for slot in 0..<4 {
            let item = ProductIntroExploreTemplates.itemLayout(slot: slot, in: .cascadeWide)
            #expect(item.rotationDegrees == -14)
            #expect(item.opacity == 1)
        }

        // Only ranking card shows rank overlays.
        for template in ProductIntroExploreTemplates.Template.allCases {
            #expect(template.showsRanks == (template == .rankingCard))
        }

        // Reduced motion rests on cascadeWide; full motion steps every 1.05s from 0.30s.
        #expect(ProductIntroExploreTemplates.template(atPageElapsed: 0, reducedMotion: true) == .cascadeWide)
        #expect(ProductIntroExploreTemplates.template(atPageElapsed: 0.2, reducedMotion: false) == .posterRow)
        #expect(ProductIntroExploreTemplates.template(atPageElapsed: 1.4, reducedMotion: false) == .posterWall)
        #expect(ProductIntroExploreTemplates.template(atPageElapsed: 5.7, reducedMotion: false) == .posterCollage)

        // Coprime mapping keeps hero at slot 0 and avoids duplicates among 12 visible slots when 24 covers exist.
        let mapped = (0..<12).compactMap { ProductIntroExploreTemplates.coverIndex(forSlot: $0, coverCount: 24) }
        #expect(mapped.first == 0)
        #expect(Set(mapped).count == 12)
    }

    @Test
    func coverWallTileScreenCenterAndAssemblyDelayAreMonotonicFromCenterAndCapped() {
        let engine = CoverWallLayoutEngine(
            columnCount: 3,
            columnSpacing: ChogumiSpacing.sm,
            tileSpacing: ChogumiSpacing.sm,
            tileAspectRatio: 1.42,
            tiltDegrees: -8
        )
        let containerSize = CGSize(width: 440, height: 956)
        let itemsPerColumn = 8

        var minDistance = CGFloat.greatestFiniteMagnitude
        var maxDistance: CGFloat = 0
        var closestDelay: Double = 0
        var farthestDelay: Double = 0

        for col in 0..<3 {
            for row in 0..<12 {
                let center = engine.tileScreenCenter(
                    columnIndex: col,
                    row: row,
                    itemsPerColumn: itemsPerColumn,
                    containerSize: containerSize
                )
                let delay = engine.assemblyDelay(
                    columnIndex: col,
                    row: row,
                    itemsPerColumn: itemsPerColumn,
                    containerSize: containerSize
                )
                #expect(center.x.isFinite && center.y.isFinite)
                #expect(delay >= 0.15 - 0.0001)
                #expect(delay <= 0.85 + 0.0001)

                let dist = hypot(center.x - containerSize.width * 0.5, center.y - containerSize.height * 0.5)
                if dist < minDistance {
                    minDistance = dist
                    closestDelay = delay
                }
                if dist > maxDistance {
                    maxDistance = dist
                    farthestDelay = delay
                }
            }
        }

        #expect(closestDelay < farthestDelay)
        #expect(
            engine.assemblyDelay(
                columnIndex: 1,
                row: 2,
                itemsPerColumn: itemsPerColumn,
                containerSize: containerSize,
                reducedMotion: true
            ) == 0
        )
    }

    @Test
    func weekSkylineMapsWeekdayAndKeycapsAndWordmarkDotMetricsBehaveDeterministically() {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let monday = gregorian.date(from: DateComponents(year: 2026, month: 12, day: 7))!
        let wednesday = gregorian.date(from: DateComponents(year: 2026, month: 12, day: 9))!
        let sunday = gregorian.date(from: DateComponents(year: 2026, month: 12, day: 13))!

        #expect(ProductIntroWeekSkyline.todayColumnIndex(for: monday, calendar: gregorian) == 0)
        #expect(ProductIntroWeekSkyline.todayColumnIndex(for: wednesday, calendar: gregorian) == 2)
        #expect(ProductIntroWeekSkyline.todayColumnIndex(for: sunday, calendar: gregorian) == 6)

        let heroWed = ProductIntroWeekSkyline.heroKeyframe(todayColumnIndex: 2)
        #expect(abs(heroWed.centerX - 164) < 0.001)
        #expect(abs(heroWed.centerY - 249) < 0.001)

        // Keycaps: slow first 3 (0.26s), faster next 4 (0.15s); reduced motion settles at 7 lit.
        #expect(ProductIntroKeycaps.pressStartTimes.count == 7)
        #expect(abs((ProductIntroKeycaps.pressStartTimes[1] - ProductIntroKeycaps.pressStartTimes[0]) - 0.26) < 0.001)
        #expect(abs((ProductIntroKeycaps.pressStartTimes[4] - ProductIntroKeycaps.pressStartTimes[3]) - 0.15) < 0.001)
        #expect(ProductIntroKeycaps.litCount(atElapsed: 0, reducedMotion: true) == 7)
        #expect(ProductIntroKeycaps.state(forIndex: 7, elapsed: 0, reducedMotion: true).category == .next)

        // Wordmark dot Core Text measurement scales with Dynamic Type and positions dot above baseline.
        let baseDot = ProductIntroWordmarkDotMetrics.measure(fontSize: 44, tracking: 0)
        let largeDot = ProductIntroWordmarkDotMetrics.measure(fontSize: 56, tracking: 0)
        #expect(baseDot.letters.count == 7)
        #expect(baseDot.dotDiameter > 2)
        #expect(baseDot.dotCenterY < baseDot.baselineY)
        #expect(largeDot.dotDiameter > baseDot.dotDiameter)
        #expect(largeDot.totalWidth > baseDot.totalWidth)
    }
}
