import ChogumiModel
import ChogumiUI
import Foundation
import Testing

struct WidgetContinuePresentationTests {
    private static let forbiddenMiddleDots: [Character] = [
        "\u{00B7}", "\u{2022}", "\u{30FB}", "\u{22C5}", "\u{2219}", "\u{2027}", "\u{FF65}",
    ]

    @Test
    func autoModePrefersFirstToWatchWithPosterEnrichmentAndFallsBackToActionableCandidate() {
        let nowMillis: Int64 = 1_764_590_400_000
        let toWatchItem = WidgetToWatchItem(
            subjectId: 101,
            title: "葬送的芙莉莲",
            episodeId: 1012,
            episodeLabel: "第 12 集",
            group: .airedToday,
            airedAtMillis: nowMillis - 1000,
            backlogCount: 1,
            watchedCount: 11,
            totalCount: 28,
            coverFile: "101-aaa-thumb.jpg",
            isNsfw: false,
            routeURL: "chogumi://subject/101"
        )
        let candidatePoster = WidgetContinueCandidate(
            subjectId: 101,
            title: "葬送的芙莉莲",
            episodeId: 1012,
            episodeLabel: "第 12 集",
            watchedCount: 11,
            totalCount: 28,
            coverFile: "101-bbb-poster.jpg",
            isNsfw: false,
            routeURL: "chogumi://subject/101",
            state: .actionable
        )
        let fallbackActionable = WidgetContinueCandidate(
            subjectId: 202,
            title: "药屋少女的呢喃",
            episodeId: 2026,
            episodeLabel: "第 6 集",
            watchedCount: 5,
            totalCount: 24,
            coverFile: "202-ccc-poster.jpg",
            isNsfw: true,
            routeURL: "chogumi://subject/202",
            state: .actionable
        )
        let completedFirst = WidgetContinueCandidate(
            subjectId: 303,
            title: "已完结作品",
            episodeId: nil,
            episodeLabel: "",
            watchedCount: 12,
            totalCount: 12,
            coverFile: "303-ddd-poster.jpg",
            isNsfw: false,
            routeURL: "chogumi://subject/303",
            state: .completed
        )

        // 1. Auto mode picks current toWatch frame first item and upgrades coverFile to 510px poster.
        let withToWatch = makeSnapshot(
            nowMillis: nowMillis,
            toWatchItems: [toWatchItem],
            hasAnyDoingSubjects: true,
            continueCandidates: [completedFirst, candidatePoster, fallbackActionable]
        )
        let res1 = WidgetContinueResolver.resolve(
            loadResult: .loaded(withToWatch),
            pinnedSubjectId: nil,
            atMillis: nowMillis
        )
        guard case .subject(let userId, _, _, _, let subject1) = res1 else {
            Issue.record("Expected auto mode to resolve toWatch first item")
            return
        }
        #expect(userId == 42)
        #expect(subject1.subjectId == 101)
        #expect(subject1.coverFile == "101-bbb-poster.jpg")
        #expect(subject1.actionState == .idle(episodeId: 1012, episodeLabel: "第 12 集"))
        #expect(subject1.actionState.subtitle == "第 12 集")

        // 2. When toWatch frame is empty, auto mode skips completed candidates and picks first actionable candidate.
        let withoutToWatch = makeSnapshot(
            nowMillis: nowMillis,
            toWatchItems: [],
            hasAnyDoingSubjects: true,
            continueCandidates: [completedFirst, fallbackActionable]
        )
        let res2 = WidgetContinueResolver.resolve(
            loadResult: .loaded(withoutToWatch),
            pinnedSubjectId: nil,
            atMillis: nowMillis
        )
        guard case .subject(_, _, _, _, let subject2) = res2 else {
            Issue.record("Expected auto mode to fall back to first actionable continueCandidate")
            return
        }
        #expect(subject2.subjectId == 202)
        #expect(subject2.isNsfw)
        #expect(subject2.coverFile == "202-ccc-poster.jpg")
        #expect(subject2.actionState == .idle(episodeId: 2026, episodeLabel: "第 6 集"))
    }

    @Test
    func pinnedModeDistinguishesActionableCompletedWaitingAndRemovedFromDoing() {
        let nowMillis: Int64 = 1_764_590_400_000
        let completed = WidgetContinueCandidate(
            subjectId: 301,
            title: "孤独摇滚！",
            episodeId: nil,
            episodeLabel: "",
            watchedCount: 12,
            totalCount: 12,
            coverFile: "301-poster.jpg",
            isNsfw: false,
            routeURL: "chogumi://subject/301",
            state: .completed
        )
        let waiting = WidgetContinueCandidate(
            subjectId: 302,
            title: "连载追平",
            episodeId: nil,
            episodeLabel: "第 13 集",
            watchedCount: 12,
            totalCount: 24,
            coverFile: "302-poster.jpg",
            isNsfw: false,
            routeURL: "chogumi://subject/302",
            state: .waiting
        )
        let actionable = WidgetContinueCandidate(
            subjectId: 303,
            title: "迷宫饭",
            episodeId: 30321,
            episodeLabel: "第 21 集",
            watchedCount: 20,
            totalCount: 24,
            coverFile: "303-poster.jpg",
            isNsfw: false,
            routeURL: "chogumi://subject/303",
            state: .actionable
        )
        let snapshot = makeSnapshot(
            nowMillis: nowMillis,
            toWatchItems: [],
            hasAnyDoingSubjects: true,
            continueCandidates: [completed, waiting, actionable]
        )

        // Completed last episode -> non-interactive checkmark + "12 / 12 看完了".
        let completedRes = WidgetContinueResolver.resolve(
            loadResult: .loaded(snapshot),
            pinnedSubjectId: 301,
            atMillis: nowMillis
        )
        guard case .subject(_, _, _, _, let completedSubject) = completedRes else {
            Issue.record("Expected completed pinned subject")
            return
        }
        #expect(completedSubject.actionState == .completed(watchedCount: 12, totalCount: 12))
        #expect(completedSubject.actionState.subtitle == "12 / 12 看完了")
        #expect(completedSubject.coverFile == "301-poster.jpg")

        // Waiting ongoing show -> non-interactive checkmark + "待播 第 13 集".
        let waitingRes = WidgetContinueResolver.resolve(
            loadResult: .loaded(snapshot),
            pinnedSubjectId: 302,
            atMillis: nowMillis
        )
        guard case .subject(_, _, _, _, let waitingSubject) = waitingRes else {
            Issue.record("Expected waiting pinned subject")
            return
        }
        #expect(waitingSubject.actionState == .waiting(nextEpisodeLabel: "第 13 集"))
        #expect(waitingSubject.actionState.subtitle == "待播 第 13 集")

        // Removed from doing list -> removedFromDoing state.
        let removedRes = WidgetContinueResolver.resolve(
            loadResult: .loaded(snapshot),
            pinnedSubjectId: 999,
            atMillis: nowMillis
        )
        #expect(removedRes == .removedFromDoing(accent: .defaultCobalt, homeURL: WidgetShared.openAppURLString))

        // Picker selectable list only includes actionable candidates, while entity hydration preserves
        // completed, waiting, and removed-from-doing pinned IDs without silently falling back to Auto mode.
        #expect(WidgetContinueResolver.selectableCandidates(from: snapshot).map(\.subjectId) == [303])

        let hydrated = WidgetContinueResolver.resolveEntities(
            for: [301, 302, 303, 999, 999, 0, -5],
            loadResult: .loaded(snapshot),
            atMillis: nowMillis
        )
        #expect(hydrated == [
            WidgetContinueEntitySummary(id: 301, title: "孤独摇滚！", subtitle: "12 / 12 看完了"),
            WidgetContinueEntitySummary(id: 302, title: "连载追平", subtitle: "待播 第 13 集"),
            WidgetContinueEntitySummary(id: 303, title: "迷宫饭", subtitle: "第 21 集"),
            WidgetContinueEntitySummary(id: 999, title: WidgetContinueCopy.removedEntityTitle, subtitle: nil),
        ])

        // Passing the hydrated removed-from-doing ID back into resolver renders `.removedFromDoing`.
        let preservedRemovedId = hydrated.last?.id
        #expect(preservedRemovedId == 999)
        #expect(
            WidgetContinueResolver.resolve(
                loadResult: .loaded(snapshot),
                pinnedSubjectId: preservedRemovedId,
                atMillis: nowMillis
            ) == .removedFromDoing(accent: .defaultCobalt, homeURL: WidgetShared.openAppURLString)
        )
    }

    @Test
    func entityHydrationPreservesPinnedIdsAcrossMissingUnreadableAndSignedOutSnapshots() {
        let nowMillis: Int64 = 1_764_590_400_000
        let signedOutSnap = makeSnapshot(
            nowMillis: nowMillis,
            account: .signedOut,
            toWatchItems: [],
            hasAnyDoingSubjects: false,
            continueCandidates: []
        )

        for loadResult in [
            WidgetSnapshotLoadResult.missing,
            WidgetSnapshotLoadResult.unreadable,
            WidgetSnapshotLoadResult.loaded(signedOutSnap),
        ] {
            let hydrated = WidgetContinueResolver.resolveEntities(
                for: [42, 0, 42],
                loadResult: loadResult,
                atMillis: nowMillis
            )
            #expect(hydrated == [
                WidgetContinueEntitySummary(
                    id: 42,
                    title: WidgetContinueCopy.pinnedEntityFallbackTitle,
                    subtitle: nil
                ),
            ])
        }
    }

    @Test
    func pendingFailedAuthExpiredSignedOutEmptyCaughtUpAndUnreadableStatesResolveAccurately() {
        let nowMillis: Int64 = 1_764_590_400_000
        let candidate = WidgetContinueCandidate(
            subjectId: 401,
            title: "葬送的芙莉莲",
            episodeId: 40112,
            episodeLabel: "第 12 集",
            watchedCount: 11,
            totalCount: 28,
            coverFile: nil,
            isNsfw: false,
            routeURL: "chogumi://subject/401",
            state: .actionable
        )

        // Pending write.
        let pendingSnap = makeSnapshot(
            nowMillis: nowMillis,
            toWatchItems: [],
            hasAnyDoingSubjects: true,
            continueCandidates: [candidate],
            pendingEpisodes: [WidgetPendingEpisode(subjectId: 401, episodeId: 40112)]
        )
        guard case .subject(_, _, _, _, let pendingSubject) = WidgetContinueResolver.resolve(
            loadResult: .loaded(pendingSnap),
            pinnedSubjectId: 401,
            atMillis: nowMillis
        ) else {
            Issue.record("Expected pending subject")
            return
        }
        #expect(pendingSubject.actionState.isPending)
        #expect(pendingSubject.actionState.subtitle == "第 12 集")

        // Network write failure.
        let failedSnap = makeSnapshot(
            nowMillis: nowMillis,
            toWatchItems: [],
            hasAnyDoingSubjects: true,
            continueCandidates: [candidate],
            failures: [
                WidgetWriteFailure(subjectId: 401, episodeId: 40112, kind: .network, recordedAtMillis: nowMillis),
            ]
        )
        guard case .subject(_, _, _, _, let failedSubject) = WidgetContinueResolver.resolve(
            loadResult: .loaded(failedSnap),
            pinnedSubjectId: 401,
            atMillis: nowMillis
        ) else {
            Issue.record("Expected failed subject")
            return
        }
        #expect(failedSubject.actionState == .failed(episodeId: 40112, episodeLabel: "第 12 集", kind: .network))
        #expect(failedSubject.actionState.isErrorSubtitle)
        #expect(failedSubject.actionState.subtitle == "第 12 集没同步上，点圈重试")
        #expect(
            failedSubject.effectiveDestinationURLString(loginURLString: WidgetShared.openAppLoginURLString)
                == "chogumi://subject/401"
        )

        // Auth expired failure redirects card tap to chogumi://login.
        let authExpiredSnap = makeSnapshot(
            nowMillis: nowMillis,
            toWatchItems: [],
            hasAnyDoingSubjects: true,
            continueCandidates: [candidate],
            failures: [
                WidgetWriteFailure(subjectId: 401, episodeId: 40112, kind: .authExpired, recordedAtMillis: nowMillis),
            ]
        )
        guard case .subject(_, _, _, let loginURL, let expiredSubject) = WidgetContinueResolver.resolve(
            loadResult: .loaded(authExpiredSnap),
            pinnedSubjectId: 401,
            atMillis: nowMillis
        ) else {
            Issue.record("Expected authExpired subject")
            return
        }
        #expect(expiredSubject.actionState.isAuthExpired)
        #expect(expiredSubject.actionState.subtitle == "登录已过期，打开 Chogumi")
        #expect(expiredSubject.effectiveDestinationURLString(loginURLString: loginURL) == WidgetShared.openAppLoginURLString)

        // Missing & signed out & unreadable.
        #expect(
            WidgetContinueResolver.resolve(loadResult: .missing, pinnedSubjectId: nil, atMillis: nowMillis)
                == .signedOut(accent: .defaultCobalt)
        )
        #expect(
            WidgetContinueResolver.resolve(loadResult: .unreadable, pinnedSubjectId: 401, atMillis: nowMillis)
                == .unreadable(accent: .defaultCobalt)
        )
        let signedOutSnap = makeSnapshot(
            nowMillis: nowMillis,
            account: .signedOut,
            toWatchItems: [],
            hasAnyDoingSubjects: false,
            continueCandidates: []
        )
        #expect(
            WidgetContinueResolver.resolve(loadResult: .loaded(signedOutSnap), pinnedSubjectId: 401, atMillis: nowMillis)
                == .signedOut(accent: .defaultCobalt)
        )

        // Empty (no doing subjects & no continue candidates) vs Caught up (doing subjects exist, none actionable).
        let emptySnap = makeSnapshot(
            nowMillis: nowMillis,
            toWatchItems: [],
            hasAnyDoingSubjects: false,
            continueCandidates: []
        )
        #expect(
            WidgetContinueResolver.resolve(loadResult: .loaded(emptySnap), pinnedSubjectId: nil, atMillis: nowMillis)
                == .empty(accent: .defaultCobalt, homeURL: WidgetShared.openAppURLString)
        )

        let preview = WidgetAiringPreview(
            subjectId: 401,
            title: "葬送的芙莉莲",
            airAtMillis: nowMillis + 3_600_000,
            timeLabel: "23:00",
            episodeLabel: "第 13 集",
            isNsfw: false,
            routeURL: "chogumi://subject/401"
        )
        let caughtUpSnap = makeSnapshot(
            nowMillis: nowMillis,
            toWatchItems: [],
            hasAnyDoingSubjects: true,
            caughtUpNext: preview,
            continueCandidates: []
        )
        #expect(
            WidgetContinueResolver.resolve(loadResult: .loaded(caughtUpSnap), pinnedSubjectId: nil, atMillis: nowMillis)
                == .caughtUp(accent: .defaultCobalt, homeURL: WidgetShared.openAppURLString, nextPreview: preview)
        )
    }

    @Test
    func continueCopyMatchesHandoffSpecAndHasZeroMiddleDots() {
        let strings = [
            WidgetContinueCopy.displayName,
            WidgetContinueCopy.description,
            WidgetContinueCopy.headerLabel,
            WidgetContinueCopy.removedFromDoingTitle,
            WidgetContinueCopy.longPressToEditLabel,
            WidgetContinueCopy.caughtUpSubtitle,
            WidgetContinueCopy.removedEntityTitle,
            WidgetContinueCopy.pinnedEntityFallbackTitle,
            WidgetContinueCopy.completedSubtitle(watchedCount: 12, totalCount: 12),
            WidgetContinueCopy.completedSubtitle(watchedCount: 0, totalCount: 0),
            WidgetContinueCopy.waitingSubtitle(nextEpisodeLabel: "第 13 集"),
            WidgetContinueCopy.waitingSubtitle(nextEpisodeLabel: ""),
            WidgetContinueCopy.completedAccessibilityLabel(title: "芙莉莲", watchedCount: 12, totalCount: 12),
            WidgetContinueCopy.waitingAccessibilityLabel(title: "芙莉莲", nextEpisodeLabel: "第 13 集"),
        ]
        for text in strings {
            #expect(!text.isEmpty)
            for dot in Self.forbiddenMiddleDots {
                #expect(!text.contains(dot))
            }
        }
        #expect(WidgetContinueCopy.headerLabel == "继续看")
        #expect(WidgetContinueCopy.removedFromDoingTitle == "这部作品已不在在看列表")
        #expect(WidgetContinueCopy.longPressToEditLabel == "长按编辑")
        #expect(WidgetContinueCopy.completedSubtitle(watchedCount: 12, totalCount: 12) == "12 / 12 看完了")
        #expect(WidgetContinueCopy.completedSubtitle(watchedCount: 1000, totalCount: 1000) == "1000 / 1000 看完了")
    }

    @Test
    func posterExportTargetsPrioritizeEligiblePinnedSubjectsBeyondCandidateLimit() {
        let nowMillis: Int64 = 1_764_590_400_000
        let candidates: [WidgetContinueCandidate] = (1...35).map { idx in
            WidgetContinueCandidate(
                subjectId: idx,
                title: "作品 \(String(idx))",
                episodeId: idx * 100,
                episodeLabel: "第 1 集",
                watchedCount: 0,
                totalCount: 12,
                coverFile: nil,
                isNsfw: false,
                routeURL: "chogumi://subject/\(String(idx))",
                state: .actionable
            )
        }
        let firstFrameItems: [WidgetToWatchItem] = (1...12).map { idx in
            WidgetToWatchItem(
                subjectId: idx,
                title: "作品 \(String(idx))",
                episodeId: idx * 100,
                episodeLabel: "第 1 集",
                group: .backlog,
                backlogCount: 1,
                watchedCount: 0,
                totalCount: 12,
                coverFile: nil,
                isNsfw: false,
                routeURL: "chogumi://subject/\(String(idx))"
            )
        }
        let futureFrame = WidgetToWatchFrame(
            validFromMillis: nowMillis + 3_600_000,
            items: [
                WidgetToWatchItem(
                    subjectId: 28,
                    title: "作品 28",
                    episodeId: 2800,
                    episodeLabel: "第 1 集",
                    group: .airedToday,
                    backlogCount: 1,
                    watchedCount: 0,
                    totalCount: 12,
                    coverFile: nil,
                    isNsfw: false,
                    routeURL: "chogumi://subject/28"
                ),
            ],
            remainingEpisodes: 1,
            watchedTodayCount: 0,
            hasAnyDoingSubjects: true,
            caughtUpNext: nil
        )
        let frames = [
            WidgetToWatchFrame(
                validFromMillis: nowMillis,
                items: firstFrameItems,
                remainingEpisodes: 12,
                watchedTodayCount: 0,
                hasAnyDoingSubjects: true,
                caughtUpNext: nil
            ),
            futureFrame,
        ]

        // Pinned subjects 33 and 35 are beyond both top-10 toWatch and top-24 candidates; 999 is removed/hidden.
        let targets = WidgetContinueResolver.posterExportSubjectIds(
            pinnedSubjectIds: [33, 999, 35, 33, 0],
            toWatchFrames: frames,
            continueCandidates: candidates,
            toWatchLimit: 10,
            candidateLimit: 24
        )

        #expect(targets.prefix(2) == [33, 35])
        #expect(targets.contains(28))
        #expect(!targets.contains(999))
        #expect(!targets.contains(0))
        #expect(!targets.contains(34))
        #expect(targets.count == 27) // 2 pinned (33, 35) + 1 future head (28) + 24 candidates (1...24)
    }

    @Test
    func checkHitTargetExpandsTo44ptWithZeroVisualShiftOrNegativePadding() {
        #expect(WidgetContinueLayoutMetrics.checkCircleSide == 30)
        #expect(WidgetContinueLayoutMetrics.checkHitSide == ChogumiControlMetrics.circularIconSide)
        #expect(WidgetContinueLayoutMetrics.checkHitSide == 44)
        #expect(WidgetContinueLayoutMetrics.checkHitInset == 7)

        // Adjusted edge paddings and row spacing remain strictly non-negative and sum back to exact visual constants.
        #expect(WidgetContinueLayoutMetrics.trailingHitAdjustedPadding >= 0)
        #expect(WidgetContinueLayoutMetrics.bottomHitAdjustedPadding >= 0)
        #expect(WidgetContinueLayoutMetrics.bottomRowHitAdjustedSpacing >= 0)
        #expect(
            WidgetContinueLayoutMetrics.trailingHitAdjustedPadding + WidgetContinueLayoutMetrics.checkHitInset
                == WidgetContinueLayoutMetrics.trailingPadding
        )
        #expect(
            WidgetContinueLayoutMetrics.bottomHitAdjustedPadding + WidgetContinueLayoutMetrics.checkHitInset
                == WidgetContinueLayoutMetrics.bottomPadding
        )
        #expect(
            WidgetContinueLayoutMetrics.bottomRowHitAdjustedSpacing + WidgetContinueLayoutMetrics.checkHitInset
                == WidgetContinueLayoutMetrics.bottomRowSpacing
        )

        // 6.1" systemSmall width (158pt) still preserves the exact 94pt text column width.
        let smallWidth: CGFloat = 158
        let textWidth = smallWidth
            - WidgetContinueLayoutMetrics.leadingPadding
            - WidgetContinueLayoutMetrics.bottomRowHitAdjustedSpacing
            - WidgetContinueLayoutMetrics.checkHitSide
            - WidgetContinueLayoutMetrics.trailingHitAdjustedPadding
        #expect(textWidth == 94)
    }

    // MARK: - Helper

    private func makeSnapshot(
        nowMillis: Int64,
        account: WidgetSnapshotAccount = .signedIn(userId: 42, generation: 1),
        toWatchItems: [WidgetToWatchItem],
        hasAnyDoingSubjects: Bool,
        caughtUpNext: WidgetAiringPreview? = nil,
        continueCandidates: [WidgetContinueCandidate],
        pendingEpisodes: [WidgetPendingEpisode] = [],
        failures: [WidgetWriteFailure] = []
    ) -> WidgetSnapshot {
        WidgetSnapshot(
            generatedAtMillis: nowMillis,
            account: account,
            accent: .defaultCobalt,
            homeURL: WidgetShared.openAppURLString,
            calendarURL: WidgetShared.openAppURLString,
            toWatchFrames: [
                WidgetToWatchFrame(
                    validFromMillis: nowMillis,
                    items: toWatchItems,
                    remainingEpisodes: toWatchItems.reduce(0) { $0 + $1.backlogCount },
                    watchedTodayCount: 1,
                    hasAnyDoingSubjects: hasAnyDoingSubjects,
                    caughtUpNext: caughtUpNext
                ),
            ],
            airingDays: [],
            continueCandidates: continueCandidates,
            pendingEpisodes: pendingEpisodes,
            failures: failures
        )
    }
}
