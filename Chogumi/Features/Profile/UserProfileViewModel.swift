import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Observation

// MARK: - 资料编辑与举报面板状态模型

struct UserProfileEditDraft: Equatable, Sendable {
    var originalNickname: String
    var originalSign: String
    var originalBio: String
    var nickname: String
    var sign: String
    var bio: String
    var pendingAvatarJpeg: Data?
    var isSaving: Bool = false

    init(user: UserBo) {
        self.originalNickname = user.nickname
        self.originalSign = user.sign
        self.originalBio = user.bio
        self.nickname = user.nickname
        self.sign = user.sign
        self.bio = user.bio
    }

    var changesToSubmit: [ProfileChange] {
        var list: [ProfileChange] = []
        if let avatarData = pendingAvatarJpeg {
            list.append(.avatar(avatarData))
        }
        let nextNick = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if nextNick != originalNickname.trimmingCharacters(in: .whitespacesAndNewlines), !nextNick.isEmpty {
            list.append(.nickname(nextNick))
        }
        let nextSign = sign.trimmingCharacters(in: .whitespacesAndNewlines)
        if nextSign != originalSign.trimmingCharacters(in: .whitespacesAndNewlines) {
            list.append(.sign(nextSign))
        }
        let normOrigBio = originalBio.replacing("\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let normNextBio = bio.replacing("\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if normNextBio != normOrigBio {
            list.append(.bio(normNextBio))
        }
        return list
    }

    var canSubmit: Bool {
        !isSaving
            && !nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !changesToSubmit.isEmpty
    }
}

// MARK: - 个人主页状态机（方案 B 硬件背板 + 生涯大卡 + 社交写操作 + 四项资料编辑）

@Observable
@MainActor
final class UserProfileViewModel {
    let userKey: String
    let container: AppContainer
    let moderationController: CommentModerationController
    let editNotices = FailureNoticeCenter()

    private(set) var userLoad: Load<UserBo> = .pending
    private(set) var isRefreshingProfile = false

    // 生涯背板卡状态
    private(set) var ownCareerStats: CareerStatistics?
    private(set) var ownCareerSyncFailure: Failure?
    private(set) var otherOverallStats: CollectionStatistics?
    private(set) var otherByTypeStats: [SubjectType: CollectionStatistics] = [:]
    private(set) var otherCoverPicks: [SubjectBo] = []

    // 社交写操作状态（复用安卓乐观写 + 写世代防覆盖）
    private(set) var socialOps = ProfileSocialOpsState()

    // 资料编辑与详情面板
    private(set) var editProfileLoad: Load<UserProfileEditDraft> = .pending
    var editDraft: UserProfileEditDraft?
    var isEditSheetPresented = false
    var isWebSessionRequiredAlertPresented = false
    var isUnfriendConfirmPresented = false
    var isBlockConfirmPresented = false
    var isInfoSheetPresented = false

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var profileGeneration: UInt64 = 0
    @ObservationIgnored private var careerGeneration: UInt64 = 0
    @ObservationIgnored private var careerRecomputeGeneration: UInt64 = 0
    @ObservationIgnored private var isSyncingOwnCareer = false
    @ObservationIgnored private var editOpeningGeneration: UInt64 = 0
    @ObservationIgnored private var editInitiatingSession: AccountSession?
    @ObservationIgnored private var socialSessionGeneration: UInt64 = 0
    @ObservationIgnored private var observedRelationTargetId: Int?

    @ObservationIgnored private var profileLoadTask: Task<Void, Never>?
    @ObservationIgnored private var careerLoadTask: Task<Void, Never>?
    @ObservationIgnored private var careerRecomputeTask: Task<Void, Never>?
    @ObservationIgnored private var profileEditsTask: Task<Void, Never>?
    @ObservationIgnored private var indexWritesTask: Task<Void, Never>?
    @ObservationIgnored private var collectionsChangeTask: Task<Void, Never>?
    @ObservationIgnored private var selfFriendsChangeTask: Task<Void, Never>?
    @ObservationIgnored private var selfMonoChangeTask: Task<Void, Never>?
    @ObservationIgnored private var friendObserverTask: Task<Void, Never>?
    @ObservationIgnored private var blockedObserverTask: Task<Void, Never>?
    @ObservationIgnored private var editBaselineTask: Task<Void, Never>?
    @ObservationIgnored private var editSaveTask: Task<Void, Never>?
    @ObservationIgnored private var socialWriteTask: Task<Void, Never>?

    #if DEBUG
    @ObservationIgnored let isPreviewFixture: Bool
    #endif

    init(userKey: String, container: AppContainer) {
        self.userKey = userKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.container = container
        self.moderationController = CommentModerationController(container: container)
        #if DEBUG
        self.isPreviewFixture = false
        #endif
    }

    #if DEBUG
    init(
        previewUser: UserBo,
        ownCareerStats: CareerStatistics? = nil,
        socialOps: ProfileSocialOpsState = ProfileSocialOpsState(),
        container: AppContainer
    ) {
        self.userKey = previewUser.username
        self.container = container
        self.moderationController = CommentModerationController(container: container)
        self.userLoad = .ready(previewUser, fromCache: false)
        self.ownCareerStats = ownCareerStats
        self.socialOps = socialOps
        self.isPreviewFixture = true
    }
    #endif

    isolated deinit {
        profileLoadTask?.cancel()
        careerLoadTask?.cancel()
        careerRecomputeTask?.cancel()
        profileEditsTask?.cancel()
        indexWritesTask?.cancel()
        collectionsChangeTask?.cancel()
        selfFriendsChangeTask?.cancel()
        selfMonoChangeTask?.cancel()
        friendObserverTask?.cancel()
        blockedObserverTask?.cancel()
        editBaselineTask?.cancel()
        editSaveTask?.cancel()
        socialWriteTask?.cancel()
    }

    // MARK: - 派生状态

    var user: UserBo? {
        userLoad.valueOrNil
    }

    var features: AppFeatures {
        container.resolvedFeatures
    }

    var isSelf: Bool {
        guard case .authenticated(let account) = container.sessionState else { return false }
        if !userKey.isEmpty, userKey.caseInsensitiveCompare(account.username) == .orderedSame {
            return true
        }
        if let uid = Int(userKey), uid > 0, uid == account.userId {
            return true
        }
        if let loaded = user, loaded.id == account.userId {
            return true
        }
        return false
    }

    var effectiveUsername: String {
        let loadedName = user?.username.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return loadedName.isEmpty ? userKey : loadedName
    }

    var effectiveDisplayName: String {
        user?.displayName ?? (userKey.isEmpty ? "用户" : userKey)
    }

    var identity: ProfileIdentityPresentation? {
        guard let user else { return nil }
        return ProfileIdentityPresentation.project(user: user, timeZone: BangumiSite.displayTimeZone)
    }

    var visibleShortcuts: [ProfileShortcutKind] {
        ProfileShortcutKind.visibleShortcuts(for: features)
    }

    var showsOtherSocialControls: Bool {
        ProfileSocialOpsState.showsOtherSocialControls(
            isSelf: isSelf,
            features: features
        )
    }

    var careerCardContent: CareerCardContent {
        let serverCounts: Load<[SubjectType: [CollectionType: Int]]> = switch userLoad {
        case .pending:
            .pending
        case .failed(let failure):
            .failed(failure)
        case .ready(let loaded, let fromCache):
            .ready(loaded.subjectStats, fromCache: fromCache)
        }
        return CareerCardPresentation.content(
            isSelf: isSelf,
            ownStats: ownCareerStats,
            ownSyncFailure: ownCareerSyncFailure,
            serverCounts: serverCounts,
            otherOverall: otherOverallStats,
            otherByType: otherByTypeStats,
            otherCovers: otherCoverPicks,
            publicRatings: features.publicRatings
        )
    }

    var profileWebURL: URL? {
        URL(string: BgmWeb.userURL(userKey: effectiveUsername))
    }

    // MARK: - 生命周期与流观察

    func startIfNeeded() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard !hasStarted else { return }
        hasStarted = true
        startReactiveObservers()
        loadProfile(userInitiated: false)
        if isSelf {
            loadOwnCareerStatistics()
        }
    }

    func handleSessionChange() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard hasStarted else { return }
        observedRelationTargetId = nil
        friendObserverTask?.cancel()
        blockedObserverTask?.cancel()
        careerLoadTask?.cancel()
        careerLoadTask = nil
        careerRecomputeTask?.cancel()
        careerRecomputeTask = nil
        isSyncingOwnCareer = false

        // 账号切换或退出登录时，立即作废所有在途资料编辑、举报与社交写操作及草稿，防止跨账号误提交。
        editOpeningGeneration &+= 1
        editBaselineTask?.cancel()
        editBaselineTask = nil
        editSaveTask?.cancel()
        editSaveTask = nil
        editInitiatingSession = nil
        editDraft = nil
        editProfileLoad = .pending
        isEditSheetPresented = false
        isWebSessionRequiredAlertPresented = false

        moderationController.handleSessionChange()

        isUnfriendConfirmPresented = false
        isBlockConfirmPresented = false
        socialSessionGeneration &+= 1
        socialWriteTask?.cancel()
        socialWriteTask = nil
        socialOps = ProfileSocialOpsState()

        ownCareerStats = nil
        ownCareerSyncFailure = nil
        otherOverallStats = nil
        otherByTypeStats = [:]
        otherCoverPicks = []
        loadProfile(userInitiated: false)
        if isSelf {
            loadOwnCareerStatistics(forceSync: false)
        }
    }

    func refresh() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        loadProfile(userInitiated: true)
        if isSelf {
            loadOwnCareerStatistics(forceSync: true)
        }
    }

    // MARK: - 资料与生涯加载

    private func loadProfile(userInitiated: Bool) {
        profileLoadTask?.cancel()
        profileGeneration &+= 1
        let gen = profileGeneration
        let targetIsSelf = isSelf
        let targetKey = userKey

        if userInitiated, user != nil {
            isRefreshingProfile = true
        } else if user == nil {
            userLoad = .pending
        }

        let userRepo = container.userRepository
        profileLoadTask = Task { [weak self] in
            let stream: AsyncStream<Load<UserBo>> = if targetIsSelf {
                await userRepo.getMe(refresh: true)
            } else {
                await userRepo.getUser(username: targetKey, refresh: true)
            }
            for await next in stream {
                guard let self, !Task.isCancelled, gen == self.profileGeneration else { break }
                switch next {
                case .pending:
                    if self.user == nil {
                        self.userLoad = .pending
                    }
                case .ready(let loaded, let fromCache):
                    self.userLoad = .ready(loaded, fromCache: fromCache)
                    if !fromCache {
                        self.isRefreshingProfile = false
                    }
                    self.bindRelationsIfNeeded(for: loaded)
                    if self.isSelf {
                        if self.ownCareerStats == nil, self.careerLoadTask == nil {
                            self.loadOwnCareerStatistics(forceSync: false)
                        }
                    } else if !fromCache || self.otherCoverPicks.isEmpty {
                        self.loadOtherCareerPortrait(
                            for: loaded,
                            forceRefreshCovers: userInitiated && !fromCache
                        )
                    }
                case .failed(let failure):
                    self.isRefreshingProfile = false
                    if let existing = self.user {
                        self.userLoad = .ready(existing, fromCache: true)
                        if failure != .sessionChanged, failure != .notLoggedIn {
                            self.container.failureNotices.post(failure: failure)
                        }
                    } else {
                        self.userLoad = .failed(failure)
                    }
                }
            }
            if let self, gen == self.profileGeneration {
                self.isRefreshingProfile = false
            }
        }
    }

    private func loadOwnCareerStatistics(forceSync: Bool = false) {
        careerRecomputeTask?.cancel()
        careerRecomputeTask = nil
        careerRecomputeGeneration &+= 1
        careerLoadTask?.cancel()
        careerGeneration &+= 1
        let gen = careerGeneration
        let currentYear = currentDisplayYear()
        let collectionStore = container.collectionStore
        let statsRepo = container.localCareerStatistics
        isSyncingOwnCareer = true
        if ownCareerStats == nil {
            ownCareerSyncFailure = nil
        }

        careerLoadTask = Task { [weak self] in
            defer {
                if let self, gen == self.careerGeneration {
                    self.careerLoadTask = nil
                    self.isSyncingOwnCareer = false
                }
            }
            do {
                let syncOutcome = try await collectionStore.syncAllUserCollections(force: forceSync)
                guard let self, !Task.isCancelled, gen == self.careerGeneration else { return }
                if case .failed(let failure) = syncOutcome {
                    if self.ownCareerStats == nil {
                        self.ownCareerSyncFailure = failure
                    } else {
                        self.handleWriteFailure(failure)
                    }
                    return
                }

                let outcome = try await statsRepo.compute(
                    currentYear: currentYear,
                    displayTimeZone: BangumiSite.displayTimeZone
                )
                guard !Task.isCancelled, gen == self.careerGeneration else { return }
                switch outcome {
                case .success(let stats):
                    self.ownCareerSyncFailure = nil
                    self.ownCareerStats = stats
                case .failed(let failure):
                    if self.ownCareerStats == nil {
                        self.ownCareerSyncFailure = failure
                    } else {
                        self.handleWriteFailure(failure)
                    }
                }
            } catch {
                // Cancelled
            }
        }
    }

    private func recomputeOwnCareerFromLocalIfComplete() {
        // 全量同步进行期间由 `loadOwnCareerStatistics` 在同步结束后统一重算，绝不打断正在拉取的分页同步任务。
        guard !isSyncingOwnCareer else { return }
        careerRecomputeTask?.cancel()
        careerRecomputeGeneration &+= 1
        let recomputeGen = careerRecomputeGeneration
        let currentYear = currentDisplayYear()
        let collectionStore = container.collectionStore
        let statsRepo = container.localCareerStatistics

        careerRecomputeTask = Task { [weak self] in
            defer {
                if let self, recomputeGen == self.careerRecomputeGeneration {
                    self.careerRecomputeTask = nil
                }
            }
            guard await collectionStore.hasCompletedFullSync() else { return }
            do {
                let outcome = try await statsRepo.compute(
                    currentYear: currentYear,
                    displayTimeZone: BangumiSite.displayTimeZone
                )
                guard let self,
                      !Task.isCancelled,
                      recomputeGen == self.careerRecomputeGeneration,
                      !self.isSyncingOwnCareer else { return }
                if case .success(let stats) = outcome {
                    self.ownCareerSyncFailure = nil
                    self.ownCareerStats = stats
                }
            } catch {
                // Cancelled
            }
        }
    }

    private func loadOtherCareerPortrait(for loaded: UserBo, forceRefreshCovers: Bool) {
        let username = loaded.username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty else { return }
        guard let mainType = CareerCardPresentation.mainType(from: loaded.subjectStats) else {
            otherCoverPicks = []
            otherOverallStats = nil
            otherByTypeStats = [:]
            return
        }

        careerLoadTask?.cancel()
        careerGeneration &+= 1
        let gen = careerGeneration
        let currentYear = currentDisplayYear()
        let cache = container.otherUserCollectionsCache
        let autoDomains = SubjectType.contentDomains.filter { type in
            shouldAutoSummarize(count: StatusLadder.of(loaded.subjectStats[type] ?? [:]).total)
        }

        careerLoadTask = Task { [weak self] in
            // 第一拍：先取主分类第 1 页封面，让生涯背板卡立即呈现封面拼图。
            if forceRefreshCovers || (self?.otherCoverPicks.isEmpty ?? true) {
                if let covers = try? await cache.coverPicks(
                    for: username,
                    subjectType: mainType,
                    currentYear: currentYear,
                    refresh: forceRefreshCovers
                ).valueOrNil {
                    guard let self, !Task.isCancelled, gen == self.careerGeneration else { return }
                    self.otherCoverPicks = covers
                }
            }

            // 第二拍：对不超过自动汇总上限（1,000 条）的分类汇总均分、称号与题材偏好。
            guard !autoDomains.isEmpty else { return }
            var loadedByType: [SubjectType: CollectionStatistics] = [:]
            for domain in autoDomains {
                guard !Task.isCancelled else { return }
                if let stats = try? await cache.statistics(
                    for: username,
                    subjectType: domain,
                    currentYear: currentYear,
                    refresh: forceRefreshCovers
                ).valueOrNil {
                    loadedByType[domain] = stats
                }
            }
            guard let self, !Task.isCancelled, gen == self.careerGeneration else { return }
            self.otherByTypeStats = loadedByType

            if !loadedByType.isEmpty,
               let overall = try? await cache.overallStatistics(
                   for: username,
                   subjectTypes: Array(loadedByType.keys),
                   currentYear: currentYear
               ).valueOrNil {
                guard !Task.isCancelled, gen == self.careerGeneration else { return }
                self.otherOverallStats = overall
                if !overall.coverPicks.isEmpty {
                    self.otherCoverPicks = overall.coverPicks
                }
            }
        }
    }

    // MARK: - 社交操作（加好友 / 解除好友 / 绝交 / 取消绝交 / 举报；统一经 LoginGate 门控）

    func addFriend() {
        guard !isSelf else { return }
        container.makeLoginGate().run { [weak self] in
            self?.performAddFriend()
        }
    }

    private func performAddFriend() {
        guard !isSelf, !socialOps.isPending, !socialOps.isBlocked else { return }
        let username = effectiveUsername
        guard !username.isEmpty, let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let previousFriend = socialOps.isFriend
        let version = socialOps.beginWrite()
        let sessionGen = socialSessionGeneration
        socialOps.isFriend = true
        let repo = container.userRepository

        socialWriteTask?.cancel()
        socialWriteTask = Task { [weak self] in
            defer {
                if let self, self.socialSessionGeneration == sessionGen {
                    self.socialOps.completeWrite(version: version)
                }
            }
            do {
                let outcome = try await repo.addFriend(username: username, expectedSession: actionSession)
                guard let self,
                      !Task.isCancelled,
                      self.socialSessionGeneration == sessionGen,
                      self.socialOps.writeVersion == version else { return }
                if case .failed(let failure) = outcome {
                    self.socialOps.isFriend = previousFriend
                    self.handleWriteFailure(failure)
                }
            } catch {
                if let self,
                   self.socialSessionGeneration == sessionGen,
                   self.socialOps.writeVersion == version {
                    self.socialOps.isFriend = previousFriend
                }
            }
        }
    }

    func requestRemoveFriend() {
        guard !isSelf else { return }
        container.makeLoginGate().run { [weak self] in
            self?.isUnfriendConfirmPresented = true
        }
    }

    func confirmRemoveFriend() {
        guard !isSelf else { return }
        container.makeLoginGate().run { [weak self] in
            self?.performRemoveFriend()
        }
    }

    private func performRemoveFriend() {
        guard !isSelf, !socialOps.isPending else { return }
        let username = effectiveUsername
        guard !username.isEmpty, let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let previousFriend = socialOps.isFriend
        let version = socialOps.beginWrite()
        let sessionGen = socialSessionGeneration
        socialOps.isFriend = false
        let repo = container.userRepository

        socialWriteTask?.cancel()
        socialWriteTask = Task { [weak self] in
            defer {
                if let self, self.socialSessionGeneration == sessionGen {
                    self.socialOps.completeWrite(version: version)
                }
            }
            do {
                let outcome = try await repo.removeFriend(username: username, expectedSession: actionSession)
                guard let self,
                      !Task.isCancelled,
                      self.socialSessionGeneration == sessionGen,
                      self.socialOps.writeVersion == version else { return }
                if case .failed(let failure) = outcome {
                    self.socialOps.isFriend = previousFriend
                    self.handleWriteFailure(failure)
                }
            } catch {
                if let self,
                   self.socialSessionGeneration == sessionGen,
                   self.socialOps.writeVersion == version {
                    self.socialOps.isFriend = previousFriend
                }
            }
        }
    }

    func requestBlockUser() {
        guard !isSelf else { return }
        container.makeLoginGate().run { [weak self] in
            self?.isBlockConfirmPresented = true
        }
    }

    func confirmBlockUser() {
        guard !isSelf else { return }
        container.makeLoginGate().run { [weak self] in
            self?.performBlockUser()
        }
    }

    private func performBlockUser() {
        guard !isSelf, !socialOps.isPending else { return }
        let username = effectiveUsername
        guard !username.isEmpty, let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let previousBlocked = socialOps.isBlocked
        let version = socialOps.beginWrite()
        let sessionGen = socialSessionGeneration
        socialOps.isBlocked = true
        let repo = container.userRepository

        socialWriteTask?.cancel()
        socialWriteTask = Task { [weak self] in
            defer {
                if let self, self.socialSessionGeneration == sessionGen {
                    self.socialOps.completeWrite(version: version)
                }
            }
            do {
                let outcome = try await repo.addUserToBlocklist(username: username, expectedSession: actionSession)
                guard let self,
                      !Task.isCancelled,
                      self.socialSessionGeneration == sessionGen,
                      self.socialOps.writeVersion == version else { return }
                if case .failed(let failure) = outcome {
                    self.socialOps.isBlocked = previousBlocked
                    self.handleWriteFailure(failure)
                }
            } catch {
                if let self,
                   self.socialSessionGeneration == sessionGen,
                   self.socialOps.writeVersion == version {
                    self.socialOps.isBlocked = previousBlocked
                }
            }
        }
    }

    func unblockUser() {
        guard !isSelf else { return }
        container.makeLoginGate().run { [weak self] in
            self?.performUnblockUser()
        }
    }

    private func performUnblockUser() {
        guard !isSelf, !socialOps.isPending else { return }
        let username = effectiveUsername
        guard !username.isEmpty, let actionSession = container.accountSession, actionSession.isAuthenticated else { return }
        let previousBlocked = socialOps.isBlocked
        let version = socialOps.beginWrite()
        let sessionGen = socialSessionGeneration
        socialOps.isBlocked = false
        let repo = container.userRepository

        socialWriteTask?.cancel()
        socialWriteTask = Task { [weak self] in
            defer {
                if let self, self.socialSessionGeneration == sessionGen {
                    self.socialOps.completeWrite(version: version)
                }
            }
            do {
                let outcome = try await repo.removeUserFromBlocklist(username: username, expectedSession: actionSession)
                guard let self,
                      !Task.isCancelled,
                      self.socialSessionGeneration == sessionGen,
                      self.socialOps.writeVersion == version else { return }
                if case .failed(let failure) = outcome {
                    self.socialOps.isBlocked = previousBlocked
                    self.handleWriteFailure(failure)
                }
            } catch {
                if let self,
                   self.socialSessionGeneration == sessionGen,
                   self.socialOps.writeVersion == version {
                    self.socialOps.isBlocked = previousBlocked
                }
            }
        }
    }

    func openReportSheet() {
        guard let loaded = user, loaded.id > 0, !isSelf else { return }
        moderationController.perform(
            .report(
                target: userReportTargetOf(userId: loaded.id),
                displayName: loaded.displayName
            )
        )
    }

    // MARK: - 个人资料编辑（四项：头像 / 昵称 / 签名 / 自我介绍）

    func openEditProfile() {
        guard isSelf, let capturedSession = container.accountSession, capturedSession.isAuthenticated else { return }
        editOpeningGeneration &+= 1
        let openingGen = editOpeningGeneration
        editInitiatingSession = nil
        editBaselineTask?.cancel()
        editSaveTask?.cancel()
        editSaveTask = nil
        let repo = container.userRepository
        editBaselineTask = Task { [weak self] in
            let available = await repo.canEditProfile(expectedSession: capturedSession)
            guard let self, !Task.isCancelled, openingGen == self.editOpeningGeneration,
                  self.isSelf, self.container.accountSession == capturedSession else { return }
            guard available else {
                self.isWebSessionRequiredAlertPresented = true
                return
            }
            self.editInitiatingSession = capturedSession
            self.editDraft = nil
            self.editProfileLoad = .pending
            self.isEditSheetPresented = true
            await self.loadEditableProfileBaseline(
                openingGeneration: openingGen,
                expectedSession: capturedSession
            )
        }
    }

    func renewEditSession(_ session: AccountSession) {
        guard isEditSheetPresented, editInitiatingSession?.userId == session.userId else { return }
        editOpeningGeneration &+= 1
        editSaveTask?.cancel()
        editBaselineTask?.cancel()
        editInitiatingSession = session
        if editDraft != nil {
            editDraft?.isSaving = false
        } else {
            retryLoadEditableProfile()
        }
    }

    func handleEditSheetDismissed() {
        editNotices.clearAll()
        editOpeningGeneration &+= 1
        editInitiatingSession = nil
        editDraft = nil
        editProfileLoad = .pending
        editBaselineTask?.cancel()
        editBaselineTask = nil
        editSaveTask?.cancel()
        editSaveTask = nil
    }

    func retryLoadEditableProfile() {
        guard isEditSheetPresented,
              isSelf,
              let initiatingSession = editInitiatingSession,
              case .authenticated(let currentAccount) = container.sessionState,
              currentAccount.userId == initiatingSession.userId else { return }
        editOpeningGeneration &+= 1
        let openingGen = editOpeningGeneration
        editBaselineTask?.cancel()
        editBaselineTask = Task { [weak self] in
            await self?.loadEditableProfileBaseline(
                openingGeneration: openingGen,
                expectedSession: initiatingSession
            )
        }
    }

    private func loadEditableProfileBaseline(
        openingGeneration: UInt64,
        expectedSession: AccountSession
    ) async {
        editProfileLoad = .pending
        do {
            let outcome = try await container.userRepository.getEditableProfile(expectedSession: expectedSession)
            guard !Task.isCancelled,
                  openingGeneration == editOpeningGeneration,
                  isEditSheetPresented,
                  editInitiatingSession == expectedSession, container.accountSession == expectedSession,
                  isSelf else { return }
            switch outcome {
            case .success(let editableUser):
                let draft = UserProfileEditDraft(user: editableUser)
                editDraft = draft
                editProfileLoad = .ready(draft, fromCache: false)
            case .failed(let failure):
                editProfileLoad = .failed(failure)
            }
        } catch {
            // Cancelled
        }
    }

    func saveProfileEdits() {
        guard var draft = editDraft,
              draft.canSubmit,
              isSelf,
              let initiatingSession = editInitiatingSession,
              initiatingSession.isAuthenticated,
              case .authenticated(let currentAccount) = container.sessionState,
              currentAccount.userId == initiatingSession.userId else { return }
        let changes = draft.changesToSubmit
        draft.isSaving = true
        editDraft = draft
        let openingGen = editOpeningGeneration
        let repo = container.userRepository

        editSaveTask?.cancel()
        editSaveTask = Task { [weak self] in
            for change in changes {
                guard let self,
                      !Task.isCancelled,
                      openingGen == self.editOpeningGeneration,
                      self.editInitiatingSession == initiatingSession,
                      self.isSelf,
                      case .authenticated(let activeAccount) = self.container.sessionState,
                      activeAccount.userId == initiatingSession.userId else { return }
                do {
                    let outcome = try await repo.editProfile(change, expectedSession: initiatingSession)
                    guard !Task.isCancelled,
                          openingGen == self.editOpeningGeneration,
                          self.editInitiatingSession == initiatingSession, self.container.accountSession == initiatingSession,
                          self.isSelf else { return }
                    switch outcome {
                    case .success(let updated):
                        self.applyEditedProfile(updated)
                    case .failed(let failure):
                        self.editDraft?.isSaving = false
                        if failure != .sessionChanged {
                            self.editNotices.post(failure: failure)
                        }
                        return
                    }
                } catch {
                    guard openingGen == self.editOpeningGeneration else { return }
                    self.editDraft?.isSaving = false
                    return
                }
            }
            guard let self,
                  !Task.isCancelled,
                  openingGen == self.editOpeningGeneration,
                  self.editInitiatingSession == initiatingSession, self.container.accountSession == initiatingSession,
                  self.isSelf else { return }
            self.editDraft?.isSaving = false
            self.isEditSheetPresented = false
            self.loadProfile(userInitiated: false)
        }
    }

    private func applyEditedProfile(_ updated: UserBo) {
        if let existing = user {
            userLoad = .ready(existing.withProfile(of: updated), fromCache: false)
        }
        if var draft = editDraft {
            draft.originalNickname = updated.nickname
            draft.originalSign = updated.sign
            draft.originalBio = updated.bio
            draft.pendingAvatarJpeg = nil
            editDraft = draft
        }
    }

    // MARK: - 私有观察与辅助

    private func startReactiveObservers() {
        let userRepo = container.userRepository
        let indexRepo = container.indexRepository
        let collectionStore = container.collectionStore

        profileEditsTask = Task { [weak self] in
            let stream = await userRepo.profileEdits()
            var isFirst = true
            for await _ in stream {
                guard let self, !Task.isCancelled else { break }
                if isFirst {
                    isFirst = false
                    continue
                }
                if self.isSelf {
                    self.loadProfile(userInitiated: false)
                }
            }
        }

        indexWritesTask = Task { [weak self] in
            let stream = await indexRepo.writes()
            var isFirst = true
            for await _ in stream {
                guard let self, !Task.isCancelled else { break }
                if isFirst {
                    isFirst = false
                    continue
                }
                if self.isSelf {
                    self.loadProfile(userInitiated: false)
                }
            }
        }

        collectionsChangeTask = Task { [weak self] in
            let stream = collectionStore.observeLocalChanges()
            for await _ in stream {
                guard let self, !Task.isCancelled else { break }
                guard self.isSelf, !self.isSyncingOwnCareer else { continue }
                if await collectionStore.hasCompletedFullSync() {
                    self.recomputeOwnCareerFromLocalIfComplete()
                }
                self.loadProfile(userInitiated: false)
            }
        }

        let monoRepo = container.monoRepository
        selfMonoChangeTask = Task { [weak self] in
            let stream = monoRepo.observeCollectionChanges()
            for await change in stream {
                guard let self, !Task.isCancelled else { break }
                guard self.isSelf,
                      case .authenticated(let account) = self.container.sessionState,
                      change.userId == account.userId else {
                    continue
                }
                self.loadProfile(userInitiated: false)
            }
        }

        selfFriendsChangeTask = Task { [weak self] in
            let stream = userRepo.friendsChanges()
            var isFirst = true
            for await _ in stream {
                guard let self, !Task.isCancelled else { break }
                if isFirst {
                    isFirst = false
                    continue
                }
                if self.isSelf {
                    self.loadProfile(userInitiated: false)
                }
            }
        }
    }

    private func bindRelationsIfNeeded(for loaded: UserBo) {
        guard !isSelf, loaded.id > 0 else {
            observedRelationTargetId = nil
            friendObserverTask?.cancel()
            blockedObserverTask?.cancel()
            return
        }
        guard observedRelationTargetId != loaded.id else { return }
        observedRelationTargetId = loaded.id
        let targetId = loaded.id
        let userRepo = container.userRepository

        friendObserverTask?.cancel()
        friendObserverTask = Task { [weak self] in
            let stream = userRepo.friendChanges(userId: targetId)
            for await included in stream {
                guard let self, !Task.isCancelled else { break }
                if !self.socialOps.isPending {
                    self.socialOps.isFriend = included
                }
            }
        }

        blockedObserverTask?.cancel()
        blockedObserverTask = Task { [weak self] in
            let stream = userRepo.blockedChanges(userId: targetId)
            for await hidden in stream {
                guard let self, !Task.isCancelled else { break }
                if !self.socialOps.isPending {
                    self.socialOps.isBlocked = hidden
                }
            }
        }
    }

    private func currentDisplayYear() -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BangumiSite.displayTimeZone
        let date = Date(timeIntervalSince1970: TimeInterval(container.appTime.nowMillis) / 1000.0)
        return calendar.component(.year, from: date)
    }

    private func handleWriteFailure(_ failure: Failure) {
        if failure == .notLoggedIn {
            container.requestLogin()
        } else if failure != .sessionChanged {
            container.failureNotices.post(failure: failure)
        }
    }
}
