import ChogumiData
import ChogumiModel
import Foundation
import Testing

struct PreferencesThemePresetTests {
    @Test
    func dollarsOptInSurvivesPreferencesRoundTrip() async throws {
        let legacy = try JSONDecoder().decode(AppPreferencesSnapshot.self, from: Data("{}".utf8))
        #expect(!legacy.showDollars)
        #expect(!legacy.features.dollars)
        let tempDir = FileManager.default.temporaryDirectory.appending(path: "Dollars-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appending(path: "prefs.json")
        let repo = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        try await repo.setShowDollars(true)
        let restarted = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        #expect(try await restarted.snapshot().features.dollars)
        try await restarted.setExperienceMode(.focus)
        let focused = try await restarted.snapshot()
        #expect(focused.showDollars && !focused.features.dollars)
        try await restarted.setExperienceMode(.full)
        #expect(try await restarted.snapshot().features.dollars)
        try await restarted.setShowDollars(false)
        #expect(try await !restarted.snapshot().features.dollars)
    }

    @Test
    func legacySnapshotWithoutThemePresetAndUnknownPresetFallBackToCobalt() throws {
        let legacyJSON = """
        {
          "themeMode": "DARK",
          "experienceMode": "FOCUS",
          "showPublicRatings": false,
          "showCoverScores": false,
          "showFriendMarks": false,
          "toWatchLimit": 12,
          "readingTextSize": "LARGE",
          "progressDefaultType": 2,
          "coverQuality": "ORIGINAL",
          "gestureTourShown": true
        }
        """
        let decodedLegacy = try JSONDecoder().decode(
            AppPreferencesSnapshot.self,
            from: Data(legacyJSON.utf8)
        )
        #expect(decodedLegacy.themeMode == .dark)
        #expect(decodedLegacy.themePreset == .cobalt)
        #expect(decodedLegacy.toWatchLimit == 12)
        #expect(decodedLegacy.progressDefaultType == .anime)
        #expect(decodedLegacy.coverQuality == .original)
        #expect(decodedLegacy.productIntroSeenVersion == 0)

        let unknownPresetJSON = """
        {
          "themePreset": "FUTURE_UNKNOWN_THEME",
          "toWatchLimit": 16,
          "productIntroSeenVersion": -3
        }
        """
        let decodedUnknown = try JSONDecoder().decode(
            AppPreferencesSnapshot.self,
            from: Data(unknownPresetJSON.utf8)
        )
        #expect(decodedUnknown.themePreset == .cobalt)
        #expect(decodedUnknown.toWatchLimit == 16)
        #expect(decodedUnknown.productIntroSeenVersion == 0)
    }

    @Test
    @MainActor
    func preferencesRepositoryAndCoordinatorPersistProductIntroSeenVersion() async throws {
        let backend = InMemoryPreferencesStorageBackend()
        let repo = PreferencesRepository(backend: backend)

        #expect(try await repo.snapshot().productIntroSeenVersion == 0)
        try await repo.setProductIntroSeenVersion(1)
        let persisted = try await repo.snapshot()
        #expect(persisted.productIntroSeenVersion == 1)

        let roundTripped = try JSONDecoder().decode(
            AppPreferencesSnapshot.self,
            from: JSONEncoder().encode(persisted)
        )
        #expect(roundTripped.productIntroSeenVersion == 1)

        var applied: [AppPreferencesSnapshot] = []
        let coordinator = PreferencesMutationCoordinator(
            repository: repo,
            initialConfirmedSnapshot: persisted,
            onApplySnapshot: { applied.append($0) },
            onFailure: { _, _ in }
        )
        let changed = coordinator.selectProductIntroSeenVersion(2, currentSnapshot: persisted)
        #expect(changed == true)
        await coordinator.flush()
        #expect(try await repo.snapshot().productIntroSeenVersion == 2)
        #expect(applied.last?.productIntroSeenVersion == 2)
    }

    @Test
    func preferencesRepositoryPersistsAndStreamsThemePreset() async throws {
        let backend = InMemoryPreferencesStorageBackend()
        let repo = PreferencesRepository(backend: backend)

        try await repo.setThemePreset(.pine)
        let saved = try await repo.snapshot()
        #expect(saved.themePreset == .pine)
        #expect(try backend.load()?.themePreset == .pine)

        try await repo.setThemePreset(.mono)
        #expect(try await repo.snapshot().themePreset == .mono)
    }

    @Test
    func groupMuteUnmuteRejectsStaleExpectedSession() async throws {
        let database = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(backend: InMemoryTokenStorageBackend())
        let repo = GroupMuteRepository(database: database, tokenStore: tokenStore)

        let firstPending = try await tokenStore.beginSession(accessToken: "token-a")
        let sessionA = try await tokenStore.completeSession(firstPending, userId: 101, username: "alice")
        let secondPending = try await tokenStore.beginSession(accessToken: "token-b")
        let sessionB = try await tokenStore.completeSession(secondPending, userId: 202, username: "bob")

        let group = GroupSummaryBo(name: "boring", title: "茶话会", members: 100)
        let muted = try await repo.mute(group)
        guard case .success = muted else {
            Issue.record("Expected mute to succeed, got \(muted)")
            return
        }

        let staleAttempt = try await repo.unmute(name: "boring", expectedSession: sessionA)
        guard case .failed(.sessionChanged) = staleAttempt else {
            Issue.record("Expected stale expectedSession unmute to fail with .sessionChanged, got \(staleAttempt)")
            return
        }

        let remaining = try await repo.list().valueOrNil
        #expect(remaining?.map(\.name) == ["boring"])

        let validAttempt = try await repo.unmute(name: "boring", expectedSession: sessionB)
        guard case .success = validAttempt else {
            Issue.record("Expected current session unmute to succeed, got \(validAttempt)")
            return
        }
        #expect(try await repo.list().valueOrNil?.isEmpty == true)
    }

    @Test
    @MainActor
    func mutationCoordinatorAppliesOptimisticSnapshotSynchronouslyAndPersistsFIFO() async throws {
        let backend = InMemoryPreferencesStorageBackend()
        let repo = PreferencesRepository(backend: backend)
        var appliedSnapshots: [AppPreferencesSnapshot] = []
        var failureCount = 0

        let coordinator = PreferencesMutationCoordinator(
            repository: repo,
            onApplySnapshot: { snapshot in
                appliedSnapshots.append(snapshot)
            },
            onFailure: { _, _ in
                failureCount += 1
            }
        )

        let submittedFirst = coordinator.submit(
            currentSnapshot: appliedSnapshots.last,
            optimistic: { snapshot in
                snapshot.toWatchLimit = 5
                return true
            },
            persist: { try await $0.setToWatchLimit(5) },
            retry: {}
        )
        // 必须在同一同步调用栈内即时发布乐观快照，零 await 滞后。
        #expect(submittedFirst == true)
        #expect(appliedSnapshots.last?.toWatchLimit == 5)
        #expect(coordinator.hasPendingMutations == true)

        // 同帧连续快速点按分段按钮时，始终保持最新乐观选中值且按 FIFO 串行落盘，不回跳中间值。
        _ = coordinator.submit(
            currentSnapshot: appliedSnapshots.last,
            optimistic: { snapshot in
                snapshot.toWatchLimit = 8
                return true
            },
            persist: { try await $0.setToWatchLimit(8) },
            retry: {}
        )
        _ = coordinator.submit(
            currentSnapshot: appliedSnapshots.last,
            optimistic: { snapshot in
                snapshot.toWatchLimit = 16
                return true
            },
            persist: { try await $0.setToWatchLimit(16) },
            retry: {}
        )
        #expect(appliedSnapshots.map(\.toWatchLimit) == [5, 8, 16])

        await coordinator.flush()

        #expect(coordinator.hasPendingMutations == false)
        #expect(failureCount == 0)
        #expect(appliedSnapshots.last?.toWatchLimit == 16)
        #expect(!appliedSnapshots.dropFirst(2).contains { $0.toWatchLimit != 16 })
        #expect(try await repo.snapshot().toWatchLimit == 16)
    }

    @Test
    @MainActor
    func mutationCoordinatorRollsBackToPersistedSnapshotOnSaveFailure() async throws {
        let backend = InMemoryPreferencesStorageBackend(
            initial: AppPreferencesSnapshot(toWatchLimit: 12)
        )
        let repo = PreferencesRepository(backend: backend)
        let baseline = try await repo.snapshot()

        var latestSnapshot = baseline
        var capturedFailures: [Failure] = []

        let coordinator = PreferencesMutationCoordinator(
            repository: repo,
            initialConfirmedSnapshot: baseline,
            onApplySnapshot: { snapshot in
                latestSnapshot = snapshot
            },
            onFailure: { failure, _ in
                capturedFailures.append(failure)
            }
        )

        backend.setErrors(saveError: Failure.storage)
        let submitted = coordinator.submit(
            currentSnapshot: latestSnapshot,
            optimistic: { snapshot in
                snapshot.toWatchLimit = 5
                return true
            },
            persist: { try await $0.setToWatchLimit(5) },
            retry: {}
        )
        #expect(submitted == true)
        #expect(latestSnapshot.toWatchLimit == 5)

        await coordinator.flush()

        #expect(coordinator.hasPendingMutations == false)
        #expect(capturedFailures == [.storage])
        #expect(latestSnapshot.toWatchLimit == 12)
    }

    @Test
    func progressDefaultTypeDefaultsToAnimeWhileExplicitAllWorksNullRoundTripsAcrossRestarts() async throws {
        // 1. 默认构造与缺失键 JSON 均默认落在 `.anime`（动画）
        #expect(AppPreferencesSnapshot().progressDefaultType == .anime)
        let missingKeyDecoded = try JSONDecoder().decode(
            AppPreferencesSnapshot.self,
            from: Data(#"{"toWatchLimit": 12}"#.utf8)
        )
        #expect(missingKeyDecoded.progressDefaultType == .anime)

        // 2. 非法数值或未知枚举字符串安全回落默认 `.anime`，合法数字与预设键名正常解析
        let invalidDecoded = try JSONDecoder().decode(
            AppPreferencesSnapshot.self,
            from: Data(#"{"progressDefaultType": 999}"#.utf8)
        )
        #expect(invalidDecoded.progressDefaultType == .anime)

        let stringDomainDecoded = try JSONDecoder().decode(
            AppPreferencesSnapshot.self,
            from: Data(#"{"progressDefaultType": "BOOK"}"#.utf8)
        )
        #expect(stringDomainDecoded.progressDefaultType == .book)

        // 3. 用户显式选择「全部作品」（`nil`）编码为显式 JSON `null`，重启解码后必须保持 `nil` 而绝不回跳 `.anime`
        let explicitAll = AppPreferencesSnapshot(progressDefaultType: nil)
        #expect(explicitAll.progressDefaultType == nil)
        let encodedAll = try JSONEncoder().encode(explicitAll)
        let encodedString = String(decoding: encodedAll, as: UTF8.self)
        #expect(encodedString.contains(#""progressDefaultType":null"#))
        let roundTrippedAll = try JSONDecoder().decode(AppPreferencesSnapshot.self, from: encodedAll)
        #expect(roundTrippedAll.progressDefaultType == nil)

        // 4. 经 FilePreferencesStorageBackend 写入 `nil` 后重建仓库读盘，仍持久保持 `nil`（「全部作品」）
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiProgressDefaultNull-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appending(path: "prefs.json")

        let firstRepo = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        #expect(try await firstRepo.snapshot().progressDefaultType == .anime)

        try await firstRepo.setProgressDefaultType(nil)
        #expect(try await firstRepo.snapshot().progressDefaultType == nil)

        let restartedRepo = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        #expect(try await restartedRepo.snapshot().progressDefaultType == nil)

        try await restartedRepo.setProgressDefaultType(.game)
        let thirdRepo = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        #expect(try await thirdRepo.snapshot().progressDefaultType == .game)
    }

    @Test
    @MainActor
    func exploreSearchAllDefaultsToFalseAndPersistsOptimisticallyAndAcrossRestarts() async throws {
        #expect(AppPreferencesSnapshot().exploreSearchAll == false)
        let missingKeyDecoded = try JSONDecoder().decode(
            AppPreferencesSnapshot.self,
            from: Data(#"{"themeMode":"DARK"}"#.utf8)
        )
        #expect(missingKeyDecoded.exploreSearchAll == false)

        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiExploreSearchAll-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appending(path: "prefs.json")

        let repo = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        var appliedSnapshots: [AppPreferencesSnapshot] = []
        let coordinator = PreferencesMutationCoordinator(
            repository: repo,
            onApplySnapshot: { appliedSnapshots.append($0) },
            onFailure: { _, _ in }
        )

        let submitted = coordinator.submit(
            currentSnapshot: appliedSnapshots.last,
            optimistic: { snapshot in
                guard snapshot.exploreSearchAll != true else { return false }
                snapshot.exploreSearchAll = true
                return true
            },
            persist: { try await $0.setExploreSearchAll(true) },
            retry: {}
        )
        #expect(submitted == true)
        #expect(appliedSnapshots.last?.exploreSearchAll == true)

        await coordinator.flush()
        #expect(try await repo.snapshot().exploreSearchAll == true)

        let restartedRepo = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        #expect(try await restartedRepo.snapshot().exploreSearchAll == true)
    }

    @Test
    @MainActor
    func showListCommentsDefaultsToTrueDecodesLegacyJSONAndPersistsOptimistically() async throws {
        #expect(AppPreferencesSnapshot().showListComments == true)

        let legacyWithoutKey = try JSONDecoder().decode(
            AppPreferencesSnapshot.self,
            from: Data(#"{"themeMode":"LIGHT","exploreSearchAll":true}"#.utf8)
        )
        #expect(legacyWithoutKey.showListComments == true)

        let disabledSnapshot = AppPreferencesSnapshot(showListComments: false)
        let encoded = try JSONEncoder().encode(disabledSnapshot)
        let roundTripped = try JSONDecoder().decode(AppPreferencesSnapshot.self, from: encoded)
        #expect(roundTripped.showListComments == false)

        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiShowListComments-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appending(path: "prefs.json")

        let repo = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        #expect(try await repo.snapshot().showListComments == true)

        var appliedSnapshots: [AppPreferencesSnapshot] = []
        let coordinator = PreferencesMutationCoordinator(
            repository: repo,
            onApplySnapshot: { appliedSnapshots.append($0) },
            onFailure: { _, _ in }
        )

        let changed = coordinator.selectShowListComments(false, currentSnapshot: nil)
        #expect(changed == true)
        #expect(appliedSnapshots.last?.showListComments == false)

        let redundant = coordinator.selectShowListComments(false, currentSnapshot: appliedSnapshots.last)
        #expect(redundant == false)

        await coordinator.flush()
        #expect(try await repo.snapshot().showListComments == false)

        let restartedRepo = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        #expect(try await restartedRepo.snapshot().showListComments == false)

        try await restartedRepo.setShowListComments(true)
        let reopenedRepo = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        #expect(try await reopenedRepo.snapshot().showListComments == true)
    }
}
