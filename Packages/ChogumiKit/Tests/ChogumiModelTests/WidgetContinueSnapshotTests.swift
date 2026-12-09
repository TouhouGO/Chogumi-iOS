import ChogumiModel
import Foundation
import Testing

struct WidgetContinueSnapshotTests {
    private static let sampleFormatters = WidgetSnapshotBuilder.Formatters(
        subjectURL: { "https://example.invalid/subject/\(String($0))" },
        titleOf: { $0.displayName },
        episodeLabel: { sort in
            let rounded = Int(sort)
            return Double(rounded) == sort ? "第 \(String(rounded)) 集" : "第 \(String(sort)) 集"
        },
        weekdayLabel: { weekday in
            let names = ["", "周一", "周二", "周三", "周四", "周五", "周六", "周日"]
            return (1...7).contains(weekday) ? names[weekday] : ""
        },
        watchersLabel: { count in "\(String(count)) 在看" }
    )

    @Test
    func builderProducesActionableCompletedAndWaitingCandidatesWithPosterCovers() {
        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let nowMillis = today.startOfDayMillis + 20 * 3_600_000

        let actionableShow = makeSubject(id: 101, name: "在看番", eps: 12)
        let completedShow = makeSubject(id: 102, name: "刚看完最后一集", eps: 2)
        let waitingShow = makeSubject(id: 103, name: "连载追平番", eps: 12)
        let bookSubject = makeSubject(id: 104, type: .book, name: "漫画书", eps: 10)

        let epsActionable = [
            makeEpisode(id: 1011, subjectId: 101, sort: 1, airdate: "2026-11-24"),
            makeEpisode(id: 1012, subjectId: 101, sort: 2, airdate: "2026-12-01"),
        ]
        let epsCompleted = [
            makeEpisode(id: 1021, subjectId: 102, sort: 1, airdate: "2026-11-20"),
            makeEpisode(id: 1022, subjectId: 102, sort: 2, airdate: "2026-11-27"),
        ]
        let epsWaiting = [
            makeEpisode(id: 1031, subjectId: 103, sort: 1, airdate: "2026-11-24"),
            makeEpisode(id: 1032, subjectId: 103, sort: 2, airdate: "2026-12-08"),
        ]

        let snapshot = WidgetSnapshotBuilder.build(
            input: WidgetSnapshotBuilder.Input(
                nowMillis: nowMillis,
                account: .signedIn(userId: 7, generation: 1),
                allowNsfw: false,
                accent: .defaultCobalt,
                homeURL: WidgetShared.openAppURLString,
                calendarURL: WidgetShared.openAppURLString,
                homeItems: [
                    HomeProgressItemBo(subject: actionableShow, eps: epsActionable, updatedAtMillis: nowMillis - 3000),
                    HomeProgressItemBo(subject: completedShow, eps: epsCompleted, updatedAtMillis: nowMillis - 2000),
                    HomeProgressItemBo(subject: waitingShow, eps: epsWaiting, updatedAtMillis: nowMillis - 1000),
                ],
                collections: [
                    makeCollection(subject: actionableShow, epStatus: 1, updatedAtMillis: nowMillis - 3000),
                    makeCollection(subject: completedShow, epStatus: 2, updatedAtMillis: nowMillis - 2000),
                    makeCollection(subject: waitingShow, epStatus: 1, updatedAtMillis: nowMillis - 1000),
                    makeCollection(subject: bookSubject, epStatus: 3, updatedAtMillis: nowMillis - 500),
                ],
                watchStates: [
                    101: [1011: .done],
                    102: [1021: .done, 1022: .done],
                    103: [1031: .done],
                ],
                latestWatchedAt: [
                    102: nowMillis - 100,
                ],
                coverFilesBySubject: [
                    101: "101-aaa-thumb.jpg",
                    102: "102-bbb-thumb.jpg",
                    103: "103-ccc-thumb.jpg",
                ],
                posterCoverFilesBySubject: [
                    101: "101-aaa-poster.jpg",
                    102: "102-bbb-poster.jpg",
                ],
                pendingEpisodes: [
                    WidgetPendingEpisode(subjectId: 101, episodeId: 1012),
                    WidgetPendingEpisode(subjectId: 102, episodeId: 1022),
                    WidgetPendingEpisode(subjectId: 103, episodeId: 1032),
                ],
                failures: [
                    WidgetWriteFailure(subjectId: 101, episodeId: 1012, kind: .network, recordedAtMillis: nowMillis),
                    WidgetWriteFailure(subjectId: 102, episodeId: 1022, kind: .network, recordedAtMillis: nowMillis),
                    WidgetWriteFailure(subjectId: 103, episodeId: 1032, kind: .network, recordedAtMillis: nowMillis),
                ]
            ),
            formatters: Self.sampleFormatters
        )

        // Books are excluded; most recently active (102 via latestWatchedAt) comes first.
        #expect(snapshot.continueCandidates.map(\.subjectId) == [102, 103, 101])

        let completed = snapshot.continueCandidates[0]
        #expect(completed.state == .completed)
        #expect(!completed.isActionable)
        #expect(completed.episodeId == nil)
        #expect(completed.watchedCount == 2)
        #expect(completed.totalCount == 2)
        #expect(completed.coverFile == "102-bbb-poster.jpg")

        let waiting = snapshot.continueCandidates[1]
        #expect(waiting.state == .waiting)
        #expect(!waiting.isActionable)
        #expect(waiting.episodeId == nil)
        #expect(waiting.episodeLabel == "第 2 集")
        #expect(waiting.watchedCount == 1)
        #expect(waiting.totalCount == 2)
        // Falls back to coverFilesBySubject when posterCoverFilesBySubject has no entry.
        #expect(waiting.coverFile == "103-ccc-thumb.jpg")

        let actionable = snapshot.continueCandidates[2]
        #expect(actionable.state == .actionable)
        #expect(actionable.isActionable)
        #expect(actionable.episodeId == 1012)
        #expect(actionable.episodeLabel == "第 2 集")
        #expect(actionable.watchedCount == 1)
        #expect(actionable.totalCount == 2)
        #expect(actionable.coverFile == "101-aaa-poster.jpg")

        // Stale pending/failures on completed and waiting subjects are pruned; actionable subject keeps them.
        #expect(snapshot.pendingEpisodes == [WidgetPendingEpisode(subjectId: 101, episodeId: 1012)])
        #expect(snapshot.failures.map(\.subjectId) == [101])

        // Cover GC references keep both W1 thumbnails and W3 posters (including completed candidate poster).
        let referenced = snapshot.referencedCoverFiles()
        #expect(referenced.contains("101-aaa-thumb.jpg"))
        #expect(referenced.contains("101-aaa-poster.jpg"))
        #expect(referenced.contains("102-bbb-poster.jpg"))
        #expect(referenced.contains("103-ccc-thumb.jpg"))
    }

    @Test
    func continueCandidateDecodesLegacyV1PayloadWithoutStateFieldAndRoundTripsDeterministically() throws {
        let legacyJSON = """
        {
          "coverFile": "400602-abc-poster.jpg",
          "episodeId": 120001,
          "episodeLabel": "第 12 集",
          "isNsfw": false,
          "routeURL": "chogumi://open",
          "subjectId": 400602,
          "title": "葬送的芙莉莲",
          "totalCount": 28,
          "watchedCount": 11
        }
        """
        let decodedLegacy = try JSONDecoder().decode(
            WidgetContinueCandidate.self,
            from: Data(legacyJSON.utf8)
        )
        #expect(decodedLegacy.state == .actionable)
        #expect(decodedLegacy.isActionable)
        #expect(decodedLegacy.episodeId == 120001)
        #expect(decodedLegacy.coverFile == "400602-abc-poster.jpg")

        let completedCandidate = WidgetContinueCandidate(
            subjectId: 400602,
            title: "葬送的芙莉莲",
            episodeId: nil,
            episodeLabel: "",
            watchedCount: 28,
            totalCount: 28,
            coverFile: "400602-abc-poster.jpg",
            isNsfw: false,
            routeURL: WidgetShared.openAppURLString,
            state: .completed
        )
        let snapshot = WidgetSnapshot(
            generatedAtMillis: 1_764_590_400_000,
            account: .signedIn(userId: 1, generation: 1),
            accent: .defaultCobalt,
            homeURL: WidgetShared.openAppURLString,
            calendarURL: WidgetShared.openAppURLString,
            toWatchFrames: [],
            airingDays: [],
            continueCandidates: [completedCandidate],
            pendingEpisodes: [],
            failures: []
        )
        let bytes1 = try WidgetSnapshotCodec.encode(snapshot)
        let bytes2 = try WidgetSnapshotCodec.encode(snapshot)
        #expect(bytes1 == bytes2)
        guard case .loaded(let roundTripped) = WidgetSnapshotCodec.decode(bytes1) else {
            Issue.record("Expected WidgetSnapshotCodec to decode round-tripped completed candidate")
            return
        }
        #expect(roundTripped == snapshot)
        #expect(roundTripped.continueCandidates.first?.state == .completed)
        #expect(roundTripped.continueCandidates.first?.episodeId == nil)
    }

    @Test
    func changedReloadKindsIncludesContinueKindForAllW3RelevantMutations() {
        let baseCandidate = WidgetContinueCandidate(
            subjectId: 400602,
            title: "葬送的芙莉莲",
            episodeId: 120001,
            episodeLabel: "第 12 集",
            watchedCount: 11,
            totalCount: 12,
            coverFile: "400602-aaa-poster.jpg",
            isNsfw: false,
            routeURL: WidgetShared.openAppURLString,
            state: .actionable
        )
        let base = WidgetSnapshot(
            generatedAtMillis: 1_764_590_400_000,
            account: .signedIn(userId: 1, generation: 1),
            accent: .defaultCobalt,
            homeURL: WidgetShared.openAppURLString,
            calendarURL: WidgetShared.openAppURLString,
            toWatchFrames: [],
            airingDays: [],
            continueCandidates: [baseCandidate],
            pendingEpisodes: [],
            failures: []
        )

        // 1. Candidate transitions from actionable to completed -> reloads continueKind only.
        var completedSnap = base
        completedSnap.continueCandidates = [
            WidgetContinueCandidate(
                subjectId: 400602,
                title: "葬送的芙莉莲",
                episodeId: nil,
                episodeLabel: "",
                watchedCount: 12,
                totalCount: 12,
                coverFile: "400602-aaa-poster.jpg",
                isNsfw: false,
                routeURL: WidgetShared.openAppURLString,
                state: .completed
            ),
        ]
        #expect(completedSnap.changedReloadKinds(comparedTo: base) == [WidgetShared.continueKind])

        // 2. Poster cover file updates -> reloads continueKind.
        var updatedPosterSnap = base
        updatedPosterSnap.continueCandidates[0].coverFile = "400602-bbb-poster.jpg"
        #expect(updatedPosterSnap.changedReloadKinds(comparedTo: base) == [WidgetShared.continueKind])

        // 3. Pending episode change -> reloads both toWatchKind and continueKind.
        let pendingSnap = base.markingPending(subjectId: 400602, episodeId: 120001)
        #expect(pendingSnap.changedReloadKinds(comparedTo: base).contains(WidgetShared.continueKind))

        // 4. Failure change -> reloads continueKind.
        var failedSnap = base
        failedSnap.failures = [
            WidgetWriteFailure(
                subjectId: 400602,
                episodeId: 120001,
                kind: .network,
                recordedAtMillis: 1_764_590_450_000
            ),
        ]
        #expect(failedSnap.changedReloadKinds(comparedTo: base).contains(WidgetShared.continueKind))

        // 5. Account or accent change -> reloads continueKind.
        var signedOutSnap = base
        signedOutSnap.account = .signedOut
        #expect(signedOutSnap.changedReloadKinds(comparedTo: base).contains(WidgetShared.continueKind))

        var accentSnap = base
        accentSnap.accent = WidgetAccentPair(
            light: WidgetRGBA(red: 0.7, green: 0.2, blue: 0.2, opacity: 1),
            dark: WidgetRGBA(red: 0.9, green: 0.4, blue: 0.4, opacity: 1),
            onLight: WidgetRGBA(red: 1, green: 1, blue: 1, opacity: 1),
            onDark: WidgetRGBA(red: 0.1, green: 0.1, blue: 0.1, opacity: 1)
        )
        #expect(accentSnap.changedReloadKinds(comparedTo: base).contains(WidgetShared.continueKind))
    }

    // MARK: - Fixtures

    private func makeSubject(
        id: Int,
        type: SubjectType = .anime,
        name: String,
        eps: Int? = 12,
        nsfw: Bool = false
    ) -> SubjectBo {
        SubjectBo(
            id: id,
            type: type,
            name: name,
            nameCn: name,
            nsfw: nsfw,
            eps: eps
        )
    }

    private func makeCollection(
        subject: SubjectBo,
        type: CollectionType = .doing,
        epStatus: Int = 0,
        updatedAtMillis: Int64 = 1_764_000_000_000
    ) -> UserCollectionBo {
        UserCollectionBo(
            subjectId: subject.id,
            subjectType: subject.type,
            type: type,
            epStatus: epStatus,
            updatedAtMillis: updatedAtMillis,
            subject: subject
        )
    }

    private func makeEpisode(
        id: Int,
        subjectId: Int,
        sort: Double,
        airdate: String
    ) -> EpisodeBo {
        EpisodeBo(
            id: id,
            subjectId: subjectId,
            type: EpisodeType.normal,
            name: "EP \(Int(sort))",
            nameCn: "",
            sort: sort,
            ep: sort,
            airdate: airdate
        )
    }
}
