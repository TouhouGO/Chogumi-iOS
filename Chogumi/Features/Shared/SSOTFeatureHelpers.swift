import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation
import SwiftUI

// MARK: - 3:4 竖版作品海报徽标卡（全应用唯一带角标海报卡原语）

private enum SubjectPosterBadgeCardMetrics {
    static let posterMaxPixelSize = 360
    static let currentSubjectBorderWidth: CGFloat = 1.5
}

/// 跨作品详情、单行本、系列、推荐与角色/人物参与作品复用的唯一 `3:4` 竖版海报卡：
/// - 统一经 `SubjectPoster` + `ChogumiCoverBadgeOverlay` 同心裁切左上角关系/职位徽标、右上角语义收藏圆标与右下角强门控评分角标；
/// - 仅在包裹不透明 `SubjectPoster` 的海报按钮外侧挂载全应用唯一 `.subjectCollectionContextMenu(...)`，外层容器承载 `.chogumiCardZoomTouchScope(...)`，避免下方透明标题区卷入长按浮起底板。
struct SubjectPosterBadgeCard: View {
    let subjectId: Int
    let subjectType: SubjectType
    let title: String
    let rawCoverURL: String?
    let badgeText: String?
    let ratingScore: Double?
    let ratingRank: Int?
    let collectionType: CollectionType?
    let hasPendingMark: Bool
    let isCurrentSubject: Bool
    let cardWidth: CGFloat?
    let aspectRatio: CGFloat
    let features: AppFeatures?
    let origin: MarkOrigin
    let container: AppContainer
    let zoomSurface: String
    let enablesCardZoom: Bool
    let onTap: @MainActor () -> Void
    let onEditCollection: @MainActor () -> Void

    init(
        subjectId: Int,
        subjectType: SubjectType,
        title: String,
        rawCoverURL: String?,
        badgeText: String? = nil,
        ratingScore: Double? = nil,
        ratingRank: Int? = nil,
        collectionType: CollectionType?,
        hasPendingMark: Bool = false,
        isCurrentSubject: Bool = false,
        cardWidth: CGFloat? = SubjectDetailMetrics.relationCardWidth,
        aspectRatio: CGFloat = SubjectDetailMetrics.relationPosterAspectRatio,
        features: AppFeatures? = nil,
        origin: MarkOrigin,
        container: AppContainer,
        zoomSurface: String = "posterBadgeCard",
        enablesCardZoom: Bool = true,
        onTap: @escaping @MainActor () -> Void,
        onEditCollection: @escaping @MainActor () -> Void
    ) {
        self.subjectId = subjectId
        self.subjectType = subjectType
        self.title = title
        self.rawCoverURL = rawCoverURL
        self.badgeText = badgeText
        self.ratingScore = ratingScore
        self.ratingRank = ratingRank
        self.collectionType = collectionType
        self.hasPendingMark = hasPendingMark
        self.isCurrentSubject = isCurrentSubject
        self.cardWidth = cardWidth
        self.aspectRatio = aspectRatio
        self.features = features
        self.origin = origin
        self.container = container
        self.zoomSurface = zoomSurface
        self.enablesCardZoom = enablesCardZoom
        self.onTap = onTap
        self.onEditCollection = onEditCollection
    }

    init(
        subjectId: Int,
        subjectType: SubjectType,
        title: String,
        rawCoverURL: String?,
        badgeText: String? = nil,
        ratingScore: Double? = nil,
        ratingRank: Int? = nil,
        isCurrentSubject: Bool = false,
        cardWidth: CGFloat? = SubjectDetailMetrics.relationCardWidth,
        aspectRatio: CGFloat = SubjectDetailMetrics.relationPosterAspectRatio,
        features: AppFeatures? = nil,
        marks: CollectionMarks,
        origin: MarkOrigin,
        container: AppContainer,
        zoomSurface: String = "posterBadgeCard",
        enablesCardZoom: Bool = true,
        onTap: @escaping @MainActor () -> Void,
        onEditCollection: @escaping @MainActor () -> Void
    ) {
        let pendingMark = marks.pending(for: subjectId)
        self.init(
            subjectId: subjectId,
            subjectType: subjectType,
            title: title,
            rawCoverURL: rawCoverURL,
            badgeText: badgeText,
            ratingScore: ratingScore,
            ratingRank: ratingRank,
            collectionType: pendingMark?.type ?? marks.types[subjectId],
            hasPendingMark: pendingMark != nil,
            isCurrentSubject: isCurrentSubject,
            cardWidth: cardWidth,
            aspectRatio: aspectRatio,
            features: features,
            origin: origin,
            container: container,
            zoomSurface: zoomSurface,
            enablesCardZoom: enablesCardZoom,
            onTap: onTap,
            onEditCollection: onEditCollection
        )
    }

    var body: some View {
        let coverQuality = container.preferences?.coverQuality ?? .default
        let effectiveFeatures = features ?? container.resolvedFeatures
        let trimmedBadge = badgeText?.trimmingCharacters(in: .whitespacesAndNewlines)

        let posterAccessibilityLabel = buildPosterAccessibilityLabel(
            trimmedBadge: trimmedBadge,
            features: effectiveFeatures
        )

        VStack(alignment: .leading, spacing: 0) {
            Button(action: onTap) {
                SubjectPoster(
                    rawURL: rawCoverURL,
                    quality: coverQuality,
                    cornerRadius: ChogumiRadius.md,
                    aspectRatio: aspectRatio,
                    maxPixelSize: SubjectPosterBadgeCardMetrics.posterMaxPixelSize
                ) {
                    ZStack {
                        ChogumiCoverBadgeOverlay(
                            posterCornerRadius: ChogumiRadius.md,
                            topLeading: {
                                if let trimmedBadge, !trimmedBadge.isEmpty {
                                    ChogumiCoverTagBadge(
                                        text: trimmedBadge,
                                        highlighted: isCurrentSubject
                                    )
                                }
                            },
                            topTrailing: {
                                if let collectionType, collectionType != .unknown {
                                    ChogumiCoverCollectionOrb(
                                        collectionType: collectionType,
                                        subjectType: subjectType,
                                        isPending: hasPendingMark
                                    )
                                }
                            },
                            bottomTrailing: {
                                ChogumiCoverScoreBadge(
                                    score: ratingScore ?? 0,
                                    rank: ratingRank ?? 0,
                                    features: effectiveFeatures
                                )
                            }
                        )

                        if isCurrentSubject {
                            ChogumiCornerShape(radius: ChogumiRadius.md)
                                .strokeBorder(
                                    ChogumiColors.accent,
                                    lineWidth: SubjectPosterBadgeCardMetrics.currentSubjectBorderWidth
                                )
                        }
                    }
                    .allowsHitTesting(false)
                }
                .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)
                .contentShape(ChogumiCornerShape(radius: ChogumiRadius.md))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: posterAccessibilityLabel))
            .subjectCollectionContextMenu(
                subjectId: subjectId,
                subjectType: subjectType,
                currentCollectionType: collectionType,
                hasPendingMark: hasPendingMark,
                origin: origin,
                cornerRadius: ChogumiRadius.md,
                showsOpenDetail: !isCurrentSubject,
                container: container,
                onOpenDetail: onTap,
                onEditCollection: onEditCollection
            )

            Button(action: onTap) {
                Text(verbatim: title)
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(isCurrentSubject ? ChogumiColors.accent : ChogumiColors.inkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, ChogumiSpacing.xs)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .frame(width: cardWidth)
        .chogumiCardZoomTouchScope(
            target: (isCurrentSubject || !enablesCardZoom) ? nil : .subject(id: subjectId),
            surface: zoomSurface
        )
    }

    private func buildPosterAccessibilityLabel(
        trimmedBadge: String?,
        features: AppFeatures
    ) -> String {
        var parts = [title]
        if let trimmedBadge, !trimmedBadge.isEmpty {
            parts.append(trimmedBadge)
        }
        if let collectionType, collectionType != .unknown {
            let statusLabel = collectionType.displayLabel(for: subjectType)
            parts.append(hasPendingMark ? "\(statusLabel)，待提交" : statusLabel)
        }
        if let resolvedScore = ChogumiCoverScoreBadge.resolvedBadge(
            score: ratingScore ?? 0,
            rank: ratingRank ?? 0,
            features: features
        ) {
            switch resolvedScore {
            case .score(let value):
                parts.append("评分 \(value)")
            case .rank(let value):
                parts.append("排名 \(value)")
            }
        }
        return parts.joined(separator: "，")
    }
}

// MARK: - 评论贴贴乐观写入协调器（作品吐槽与单集讨论共用唯一状态机）

/// 统一管理评论贴贴的防重入锁、代际防旧回滚、写世代合并与取消清理，供作品详情与单集讨论复用。
@Observable
@MainActor
final class CommentReactionCoordinator {
    private(set) var mutatingReactionIds: Set<Int> = []

    @ObservationIgnored private(set) var reactionMutationEpoch: UInt64 = 0
    @ObservationIgnored private var localReactionOverrides: [Int: (epoch: UInt64, reactions: [CommentReactionBo])] = [:]
    @ObservationIgnored private var reactionGenerations: [Int: UInt64] = [:]
    @ObservationIgnored private var reactionTasks: [Int: Task<Void, Never>] = [:]

    isolated deinit {
        for task in reactionTasks.values {
            task.cancel()
        }
    }

    func toggle(
        commentId: Int,
        value: Int?,
        previousReactions: [CommentReactionBo],
        container: AppContainer,
        applyReactions: @escaping @MainActor ([CommentReactionBo]) -> Void,
        performMutation: @escaping @Sendable (AccountSession) async throws -> Outcome<Void>
    ) {
        guard !mutatingReactionIds.contains(commentId) else { return }
        guard let actionSession = container.accountSession, actionSession.isAuthenticated else {
            container.requestLogin()
            return
        }

        let optimistic = previousReactions.withMyReaction(value)
        let generation = (reactionGenerations[commentId] ?? 0) &+ 1
        reactionGenerations[commentId] = generation
        reactionMutationEpoch &+= 1
        localReactionOverrides[commentId] = (epoch: reactionMutationEpoch, reactions: optimistic)
        mutatingReactionIds.insert(commentId)
        applyReactions(optimistic)

        let task = Task<Void, Never> { [weak self] in
            do {
                let outcome = try await performMutation(actionSession)
                guard let self, self.reactionGenerations[commentId] == generation else { return }
                self.mutatingReactionIds.remove(commentId)
                self.reactionTasks.removeValue(forKey: commentId)
                switch outcome {
                case .success:
                    self.reactionMutationEpoch &+= 1
                    self.localReactionOverrides[commentId] = (
                        epoch: self.reactionMutationEpoch,
                        reactions: optimistic
                    )
                    applyReactions(optimistic)
                case .failed(let failure):
                    self.reactionMutationEpoch &+= 1
                    self.localReactionOverrides.removeValue(forKey: commentId)
                    applyReactions(previousReactions)
                    if failure == .notLoggedIn {
                        container.requestLogin()
                    } else if failure != .sessionChanged {
                        container.failureNotices.post(failure: failure)
                    }
                }
            } catch {
                guard let self, self.reactionGenerations[commentId] == generation else { return }
                self.mutatingReactionIds.remove(commentId)
                self.reactionTasks.removeValue(forKey: commentId)
                self.localReactionOverrides.removeValue(forKey: commentId)
            }
        }
        reactionTasks[commentId] = task
    }

    func reconcile(
        threads: [CommentThreadBo],
        readStartEpoch: UInt64
    ) -> [CommentThreadBo] {
        guard !localReactionOverrides.isEmpty else { return threads }
        var updated = threads
        for (commentId, entry) in Array(localReactionOverrides) {
            guard threads.findItem(id: commentId) != nil else { continue }
            if mutatingReactionIds.contains(commentId) || entry.epoch > readStartEpoch {
                updated = updated.withReactions(itemId: commentId, reactions: entry.reactions)
            } else {
                localReactionOverrides.removeValue(forKey: commentId)
            }
        }
        return updated
    }

    func reset() {
        for key in Array(reactionGenerations.keys) {
            reactionGenerations[key, default: 0] &+= 1
        }
        for task in reactionTasks.values {
            task.cancel()
        }
        reactionTasks.removeAll()
        mutatingReactionIds.removeAll()
        localReactionOverrides.removeAll()
        reactionMutationEpoch &+= 1
    }
}

// MARK: - 评论回复草稿与引用拼装协调器

/// 子回复外发引用目标描述。
nonisolated struct CommentReplyQuoteTarget: Equatable, Sendable {
    let postId: Int
    let replyToId: Int
    let authorName: String
    let rawQuoteContent: String
}

/// 统一封装 `DraftRepository` 归属绑定、发送前 `checkCurrent` 校验、防抖落盘、未绑定前编辑缓冲与 `[quote]` 剧透安全拼装。
@MainActor
final class CommentReplyDraftHelper {
    private static let debounceInterval: Duration = .milliseconds(350)

    private let draftRepository: DraftRepository
    private let kind: PostDraftKind
    private(set) var draftOwner: DraftOwner?
    private var ownerGeneration: UInt64 = 0
    private var unboundPendingDrafts: [String: (seq: UInt64, text: String)] = [:]
    private var latestKeySeq: [String: UInt64] = [:]
    private var editSeq: UInt64 = 0
    private var unboundSession: SessionState?
    private var debouncedFlushTask: Task<Void, Never>?
    private var unboundBindTask: Task<Void, Never>?
    private var unboundBindToken: UInt64 = 0

    init(
        draftRepository: DraftRepository,
        kind: PostDraftKind = .commentReply
    ) {
        self.draftRepository = draftRepository
        self.kind = kind
    }

    isolated deinit {
        debouncedFlushTask?.cancel()
        unboundBindTask?.cancel()
    }

    func resetOwner() {
        ownerGeneration &+= 1
        unboundBindToken &+= 1
        draftOwner = nil
        debouncedFlushTask?.cancel()
        debouncedFlushTask = nil
        unboundBindTask?.cancel()
        unboundBindTask = nil
        unboundPendingDrafts.removeAll()
        latestKeySeq.removeAll()
        unboundSession = nil
    }

    /// 拼装最终外发回复正文：仅在回复楼中楼子楼层且 `quoteExcerptOf` 非空时前置保留闭合 `[mask]` 标签的 `[quote]` 块。
    nonisolated static func composeReplyContent(
        trimmed: String,
        replyTarget: CommentReplyQuoteTarget?
    ) -> String {
        guard let replyTarget, replyTarget.postId != replyTarget.replyToId else {
            return trimmed
        }
        let snippet = quoteExcerptOf(replyTarget.rawQuoteContent)
        guard !snippet.isEmpty else {
            return trimmed
        }
        return quoteOf(author: replyTarget.authorName, content: replyTarget.rawQuoteContent) + trimmed
    }

    /// 捕获的会话仍有效时绑定草稿。已经绑定的草稿可随同账号更新凭据。
    func bindIfNeeded(expectedSession: AccountSession) async throws -> Outcome<DraftOwner> {
        let expectedGen = ownerGeneration
        let outcome = try await draftRepository.bind(reusing: draftOwner, expectedSession: expectedSession)
        guard ownerGeneration == expectedGen, !Task.isCancelled else {
            return .failed(.sessionChanged)
        }
        if case .success(let bound) = outcome {
            draftOwner = bound
            if unboundSession == bound.session.sessionState {
                promoteUnboundDrafts(owner: bound)
            }
        }
        return outcome
    }

    /// 记录一次编辑输入：已绑定时立刻暂存并启动 350ms 防抖落盘；尚未绑定时缓存在内存并异步绑定后提升落盘。
    func recordEdit(
        key: String,
        text: String,
        expectedSession: AccountSession
    ) {
        let editingSession = expectedSession.sessionState
        editSeq &+= 1
        let seq = editSeq
        latestKeySeq[key] = seq

        if let owner = draftOwner {
            guard owner.accountId == expectedSession.viewerId else { return }
            unboundPendingDrafts.removeValue(forKey: key)
            try? draftRepository.stagePostDraft(
                owner: owner,
                kind: kind,
                key: key,
                draft: ComposerDraft(text: text)
            )
            scheduleDebouncedFlush()
            return
        }

        if let previousSession = unboundSession, previousSession != editingSession {
            unboundPendingDrafts.removeAll()
            unboundBindToken &+= 1
            unboundBindTask?.cancel()
            unboundBindTask = nil
        }
        unboundSession = editingSession
        unboundPendingDrafts[key] = (seq: seq, text: text)

        if unboundBindTask == nil {
            unboundBindToken &+= 1
            let token = unboundBindToken
            unboundBindTask = Task { [weak self] in
                guard let self else { return }
                defer {
                    if self.unboundBindToken == token {
                        self.unboundBindTask = nil
                    }
                }
                _ = try? await self.bindIfNeeded(expectedSession: expectedSession)
            }
        }
    }

    /// 供显式冲刷前同步暂存快照（已绑定写入仓库暂存区，未绑定写入缓冲队列），不重复排期防抖任务。
    func stageForFlush(
        key: String,
        text: String,
        expectedSession: SessionState
    ) {
        editSeq &+= 1
        let seq = editSeq
        latestKeySeq[key] = seq

        if let owner = draftOwner {
            unboundPendingDrafts.removeValue(forKey: key)
            try? draftRepository.stagePostDraft(
                owner: owner,
                kind: kind,
                key: key,
                draft: ComposerDraft(text: text)
            )
            return
        }

        if let previousSession = unboundSession, previousSession != expectedSession {
            unboundPendingDrafts.removeAll()
            unboundBindToken &+= 1
            unboundBindTask?.cancel()
            unboundBindTask = nil
        }
        unboundSession = expectedSession
        unboundPendingDrafts[key] = (seq: seq, text: text)
    }

    func loadPostDraft(owner: DraftOwner, key: String) async throws -> Outcome<ComposerDraft?> {
        try await draftRepository.loadPostDraft(
            owner: owner,
            kind: kind,
            key: key
        )
    }

    func discardPostDraft(owner: DraftOwner, key: String) async {
        editSeq &+= 1
        latestKeySeq[key] = editSeq
        unboundPendingDrafts.removeValue(forKey: key)
        _ = try? await draftRepository.discardPostDraft(
            owner: owner,
            kind: kind,
            key: key
        )
    }

    /// 将当前暂存区与尚未绑定归属的缓冲草稿可靠冲刷至 SQLite（脱离视图/模型生命周期，防止退出页丢字）。
    @discardableResult
    func flushPending(
        expectedSession: SessionState? = nil,
        currentSession: (@MainActor () -> SessionState)? = nil,
        after previousTask: Task<Void, Never>? = nil
    ) -> Task<Void, Never> {
        debouncedFlushTask?.cancel()
        debouncedFlushTask = nil
        let pendingUnbound = unboundPendingDrafts
        let targetSession = unboundSession ?? expectedSession
        unboundPendingDrafts.removeAll()
        unboundSession = nil
        let existingOwner = draftOwner
        let repo = draftRepository
        let draftKind = kind
        return Task<Void, Never> { [weak self] in
            await previousTask?.value
            if !pendingUnbound.isEmpty {
                let ownerForUnbound: DraftOwner?
                if let existingOwner {
                    ownerForUnbound = existingOwner
                } else if let targetSession, let currentSession, currentSession() != targetSession {
                    ownerForUnbound = nil
                } else if case .success(let bound) = try? await repo.bind() {
                    if let targetSession, bound.session.sessionState != targetSession {
                        ownerForUnbound = nil
                    } else {
                        ownerForUnbound = bound
                    }
                } else {
                    ownerForUnbound = nil
                }
                if let ownerForUnbound {
                    for (key, entry) in pendingUnbound {
                        if let self, self.latestKeySeq[key] != entry.seq {
                            continue
                        }
                        try? repo.stagePostDraft(
                            owner: ownerForUnbound,
                            kind: draftKind,
                            key: key,
                            draft: ComposerDraft(text: entry.text)
                        )
                    }
                }
            }
            _ = try? await repo.flushPending()
        }
    }

    private func promoteUnboundDrafts(owner: DraftOwner) {
        guard !unboundPendingDrafts.isEmpty else { return }
        let entries = unboundPendingDrafts
        unboundPendingDrafts.removeAll()
        unboundSession = nil
        for (key, entry) in entries {
            try? draftRepository.stagePostDraft(
                owner: owner,
                kind: kind,
                key: key,
                draft: ComposerDraft(text: entry.text)
            )
        }
        scheduleDebouncedFlush()
    }

    private func scheduleDebouncedFlush() {
        debouncedFlushTask?.cancel()
        let repo = draftRepository
        debouncedFlushTask = Task<Void, Never> {
            try? await Task.sleep(for: Self.debounceInterval)
            guard !Task.isCancelled else { return }
            _ = try? await repo.flushPending()
        }
    }
}

// MARK: - 章节进度写入前双基线就绪守卫（详情页与全量章节页共用唯一规则）

@MainActor
enum EpisodeMutationReadiness {
    static func ensureCollectionBaselineReady(
        collectionLoad: Load<UserCollectionBo?>,
        container: AppContainer,
        onRetryLoad: @MainActor () -> Void
    ) -> Bool {
        switch collectionLoad {
        case .ready:
            return true
        case .pending:
            return false
        case .failed(let failure):
            if failure == .notLoggedIn {
                container.requestLogin()
            } else {
                if failure != .sessionChanged {
                    container.failureNotices.post(failure: failure)
                }
                onRetryLoad()
            }
            return false
        }
    }

    static func ensureWatchStatesBaselineReady(
        subjectType: SubjectType?,
        watchStatesLoad: Load<[Int: EpisodeStatus]>,
        container: AppContainer,
        onRetryLoad: @MainActor () -> Void
    ) -> Bool {
        guard subjectTypeSpec(subjectType).secondTab == .episodes else {
            return true
        }
        switch watchStatesLoad {
        case .ready:
            return true
        case .pending:
            return false
        case .failed(let failure):
            if failure == .notLoggedIn {
                container.requestLogin()
            } else {
                if failure != .sessionChanged {
                    container.failureNotices.post(failure: failure)
                }
                onRetryLoad()
            }
            return false
        }
    }

    static func ensureReady(
        subjectType: SubjectType?,
        collectionLoad: Load<UserCollectionBo?>,
        watchStatesLoad: Load<[Int: EpisodeStatus]>,
        container: AppContainer,
        onRetryCollection: @MainActor () -> Void,
        onRetryWatchStates: @MainActor () -> Void
    ) -> Bool {
        guard ensureCollectionBaselineReady(
            collectionLoad: collectionLoad,
            container: container,
            onRetryLoad: onRetryCollection
        ) else {
            return false
        }
        return ensureWatchStatesBaselineReady(
            subjectType: subjectType,
            watchStatesLoad: watchStatesLoad,
            container: container,
            onRetryLoad: onRetryWatchStates
        )
    }

    static func makeProgressSubject(
        subject: SubjectBo?,
        collectionLoad: Load<UserCollectionBo?>,
        episodesLoad: Load<[EpisodeBo]>,
        watchStatesLoad: Load<[Int: EpisodeStatus]>,
        container: AppContainer,
        onRetryCollection: @MainActor () -> Void,
        onRetryWatchStates: @MainActor () -> Void
    ) -> ProgressSubject? {
        guard let subject,
              ensureReady(
                  subjectType: subject.type,
                  collectionLoad: collectionLoad,
                  watchStatesLoad: watchStatesLoad,
                  container: container,
                  onRetryCollection: onRetryCollection,
                  onRetryWatchStates: onRetryWatchStates
              ),
              case .ready(let existingCollection, _) = collectionLoad else {
            return nil
        }
        return ProgressSubject(
            subjectId: subject.id,
            subjectType: subject.type,
            episodes: episodesLoad.valueOrNil ?? [],
            totalEps: subject.eps ?? 0,
            totalVols: subject.volumes ?? 0,
            hasCollection: existingCollection != nil
        )
    }
}
