import ChogumiModel
import Foundation
import SwiftUI

/// 「继续看」小组件视觉布局与渐变遮罩常量（集中收口，避免小组件视图散落魔法数字）。
public enum WidgetContinueLayoutMetrics {
    public static let topPadding: CGFloat = ChogumiSpacing.sm
    public static let leadingPadding: CGFloat = 14
    public static let trailingPadding: CGFloat = ChogumiSpacing.sm
    public static let bottomPadding: CGFloat = ChogumiSpacing.sm
    public static let bottomRowSpacing: CGFloat = ChogumiSpacing.xs
    public static let titleSubtitleSpacing: CGFloat = 2
    public static let checkCircleSide: CGFloat = 30
    public static let checkCircleStrokeWidth: CGFloat = 1.8
    /// 勾选圈命中热区扩张至 Apple HIG 44×44pt 最小触控尺寸，同时保持 30pt 视觉圆环几何位置与底边距零偏移。
    public static let checkHitSide: CGFloat = ChogumiControlMetrics.circularIconSide
    public static let checkHitInset: CGFloat = (checkHitSide - checkCircleSide) / 2
    public static let trailingHitAdjustedPadding: CGFloat = trailingPadding - checkHitInset
    public static let bottomHitAdjustedPadding: CGFloat = bottomPadding - checkHitInset
    public static let bottomRowHitAdjustedSpacing: CGFloat = bottomRowSpacing - checkHitInset
    public static let removedCapsuleHorizontalPadding: CGFloat = ChogumiSpacing.sm
    public static let removedCapsuleVerticalPadding: CGFloat = 5

    public static let topScrimOpacity: Double = 0.25
    public static let topScrimEndLocation: Double = 0.30
    public static let bottomScrimStartLocation: Double = 0.45
    public static let bottomScrimOpacity: Double = 0.75

    public static let accentedPosterTopMaskOpacity: Double = 0.65
    public static let accentedPosterMidMaskOpacity: Double = 0.88
    public static let accentedPosterBottomMaskOpacity: Double = 0.28

    public static let posterOverlayHeaderOpacity: Double = 0.95
    public static let posterOverlayPendingTitleOpacity: Double = 0.60
    public static let posterOverlaySubtitleOpacity: Double = 0.78
    public static let posterCheckIdleFillOpacity: Double = 0.14
    public static let posterCheckIdleStrokeOpacity: Double = 0.85
    public static let posterCheckCompletedFillOpacity: Double = 0.28
    public static let posterFallbackIconOpacity: Double = 0.35
    public static let posterTextShadowOpacity: Double = 0.28
    public static let posterTextShadowRadius: CGFloat = 2
}

/// 「继续看」小组件全套文案真源（零中点分隔符，统一中文标点与中西文空格）。
public enum WidgetContinueCopy {
    public static let displayName = "继续看"
    public static let description = "在主屏幕展示正在追看的单部作品海报，可长按编辑指定作品，轻点勾选圈直接标记看完下一话。"
    public static let headerLabel = "继续看"
    public static let removedFromDoingTitle = "这部作品已不在在看列表"
    public static let longPressToEditLabel = "长按编辑"
    public static let caughtUpSubtitle = "已追平"
    public static let removedEntityTitle = "已不在在看列表"
    public static let pinnedEntityFallbackTitle = "已指定的作品"

    public static func completedSubtitle(watchedCount: Int, totalCount: Int) -> String {
        let clampedWatched = max(0, watchedCount)
        if totalCount > 0 {
            return "\(String(clampedWatched)) / \(String(totalCount)) 看完了"
        }
        return "看完了"
    }

    public static func waitingSubtitle(nextEpisodeLabel: String) -> String {
        let trimmed = nextEpisodeLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return caughtUpSubtitle
        }
        return "待播 \(trimmed)"
    }

    public static func completedAccessibilityLabel(
        title: String,
        watchedCount: Int,
        totalCount: Int
    ) -> String {
        "\(title)，\(completedSubtitle(watchedCount: watchedCount, totalCount: totalCount))"
    }

    public static func waitingAccessibilityLabel(
        title: String,
        nextEpisodeLabel: String
    ) -> String {
        "\(title)，\(waitingSubtitle(nextEpisodeLabel: nextEpisodeLabel))"
    }
}

/// 「继续看」单部作品卡片的勾选与进度状态机。
public enum WidgetContinueCardActionState: Sendable, Equatable, Hashable {
    case idle(episodeId: Int, episodeLabel: String)
    case pending(episodeId: Int, episodeLabel: String)
    case failed(episodeId: Int, episodeLabel: String, kind: WidgetWriteFailureKind)
    case completed(watchedCount: Int, totalCount: Int)
    case waiting(nextEpisodeLabel: String)

    public var isPending: Bool {
        if case .pending = self {
            return true
        }
        return false
    }

    public var isAuthExpired: Bool {
        if case .failed(_, _, .authExpired) = self {
            return true
        }
        return false
    }

    public var isErrorSubtitle: Bool {
        if case .failed = self {
            return true
        }
        return false
    }

    public var subtitle: String {
        switch self {
        case .idle(_, let episodeLabel),
             .pending(_, let episodeLabel):
            episodeLabel
        case .failed(_, let episodeLabel, let kind):
            WidgetCopy.failureSubtitle(episodeLabel: episodeLabel, kind: kind)
        case .completed(let watchedCount, let totalCount):
            WidgetContinueCopy.completedSubtitle(watchedCount: watchedCount, totalCount: totalCount)
        case .waiting(let nextEpisodeLabel):
            WidgetContinueCopy.waitingSubtitle(nextEpisodeLabel: nextEpisodeLabel)
        }
    }
}

/// 已解析完成的「继续看」单部作品展示载荷。
public struct WidgetContinueResolvedSubject: Sendable, Equatable, Hashable {
    public let subjectId: Int
    public let title: String
    public let coverFile: String?
    public let isNsfw: Bool
    public let routeURL: String
    public let actionState: WidgetContinueCardActionState

    public init(
        subjectId: Int,
        title: String,
        coverFile: String?,
        isNsfw: Bool,
        routeURL: String,
        actionState: WidgetContinueCardActionState
    ) {
        self.subjectId = subjectId
        self.title = title
        self.coverFile = coverFile
        self.isNsfw = isNsfw
        self.routeURL = routeURL
        self.actionState = actionState
    }

    public func effectiveDestinationURLString(loginURLString: String) -> String {
        actionState.isAuthExpired ? loginURLString : routeURL
    }
}

/// 「继续看」小组件全状态解析结果（覆盖未登录、读盘失败、正常/完成/等待海报、无在看、全追平、指定已移出）。
public enum WidgetContinueResolution: Sendable, Equatable, Hashable {
    case signedOut(accent: WidgetAccentPair)
    case unreadable(accent: WidgetAccentPair)
    case subject(
        userId: Int,
        accent: WidgetAccentPair,
        homeURL: String,
        loginURL: String,
        subject: WidgetContinueResolvedSubject
    )
    case empty(accent: WidgetAccentPair, homeURL: String)
    case caughtUp(accent: WidgetAccentPair, homeURL: String, nextPreview: WidgetAiringPreview?)
    case removedFromDoing(accent: WidgetAccentPair, homeURL: String)

    public var coverFile: String? {
        if case .subject(_, _, _, _, let subject) = self {
            return subject.coverFile
        }
        return nil
    }
}

/// 供 `EntityQuery` 展示与水合已保存配置 ID 的纯投影结构，避免作品移出在看或快照暂不可用时退回自动模式。
public struct WidgetContinueEntitySummary: Sendable, Equatable, Hashable {
    public let id: Int
    public let title: String
    public let subtitle: String?

    public init(id: Int, title: String, subtitle: String?) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
    }
}

/// 「继续看」小组件纯函数解析器：统一处理自动跟随与指定作品匹配、海报优先级、待提交与失败态叠加。
public enum WidgetContinueResolver {
    public static func resolve(
        loadResult: WidgetSnapshotLoadResult,
        pinnedSubjectId: Int?,
        atMillis nowMillis: Int64
    ) -> WidgetContinueResolution {
        switch loadResult {
        case .missing:
            return .signedOut(accent: .defaultCobalt)
        case .unreadable:
            return .unreadable(accent: .defaultCobalt)
        case .loaded(let snapshot):
            return resolve(
                snapshot: snapshot,
                frame: snapshot.activeToWatchFrame(atMillis: nowMillis),
                pinnedSubjectId: pinnedSubjectId
            )
        }
    }

    public static func resolve(
        snapshot: WidgetSnapshot,
        frame: WidgetToWatchFrame?,
        pinnedSubjectId: Int?
    ) -> WidgetContinueResolution {
        guard case .signedIn(let userId, _) = snapshot.account else {
            return .signedOut(accent: snapshot.accent)
        }

        var posterBySubject: [Int: String] = [:]
        posterBySubject.reserveCapacity(snapshot.continueCandidates.count)
        for candidate in snapshot.continueCandidates {
            if let file = candidate.coverFile, !file.isEmpty {
                posterBySubject[candidate.subjectId] = file
            }
        }

        if let pinnedSubjectId {
            return resolvePinned(
                pinnedSubjectId: pinnedSubjectId,
                userId: userId,
                snapshot: snapshot,
                frame: frame,
                posterBySubject: posterBySubject
            )
        }
        return resolveAuto(
            userId: userId,
            snapshot: snapshot,
            frame: frame,
            posterBySubject: posterBySubject
        )
    }

    /// 供「长按编辑 > 作品」下拉列表展示的可选在看作品（仅保留有下一话的在看条目）。
    public static func selectableCandidates(from snapshot: WidgetSnapshot) -> [WidgetContinueCandidate] {
        guard snapshot.account.isSignedIn else { return [] }
        return snapshot.continueCandidates.filter(\.isActionable)
    }

    /// 组装 510px 海报导出目标作品 ID（去重保序）：
    /// 1. 用户已安装「继续看」小组件显式指定且仍在当前快照候选/待看范围内的作品（不受 `candidateLimit` 截断，且绝不为已移出或隐藏 NSFW 条目拉图）；
    /// 2. 待看首帧前 `toWatchLimit` 条与未来帧首位；
    /// 3. 其余在看候选前 `candidateLimit` 条。
    public static func posterExportSubjectIds(
        pinnedSubjectIds: [Int],
        toWatchFrames: [WidgetToWatchFrame],
        continueCandidates: [WidgetContinueCandidate],
        toWatchLimit: Int,
        candidateLimit: Int
    ) -> [Int] {
        var eligibleIds = Set<Int>()
        eligibleIds.reserveCapacity(continueCandidates.count + (toWatchFrames.first?.items.count ?? 0))
        for candidate in continueCandidates {
            eligibleIds.insert(candidate.subjectId)
        }
        for frame in toWatchFrames {
            for item in frame.items {
                eligibleIds.insert(item.subjectId)
            }
        }

        var result: [Int] = []
        var seen = Set<Int>()

        for pinnedId in pinnedSubjectIds where pinnedId > 0 && eligibleIds.contains(pinnedId) {
            if seen.insert(pinnedId).inserted {
                result.append(pinnedId)
            }
        }
        if toWatchLimit > 0 {
            for item in toWatchFrames.first?.items.prefix(toWatchLimit) ?? [] {
                if seen.insert(item.subjectId).inserted {
                    result.append(item.subjectId)
                }
            }
        }
        for futureFrame in toWatchFrames.dropFirst() {
            if let head = futureFrame.items.first, seen.insert(head.subjectId).inserted {
                result.append(head.subjectId)
            }
        }
        if candidateLimit > 0 {
            for candidate in continueCandidates.prefix(candidateLimit) {
                if seen.insert(candidate.subjectId).inserted {
                    result.append(candidate.subjectId)
                }
            }
        }
        return result
    }

    /// 将单个候选转换为实体列表摘要（单一真源，供候选列表与按 ID 水合共用）。
    public static func entitySummary(for candidate: WidgetContinueCandidate) -> WidgetContinueEntitySummary {
        let subtitle: String?
        switch candidate.state {
        case .actionable:
            subtitle = candidate.episodeLabel.isEmpty ? nil : candidate.episodeLabel
        case .completed:
            subtitle = WidgetContinueCopy.completedSubtitle(
                watchedCount: candidate.watchedCount,
                totalCount: candidate.totalCount
            )
        case .waiting:
            subtitle = WidgetContinueCopy.waitingSubtitle(
                nextEpisodeLabel: candidate.episodeLabel
            )
        }
        return WidgetContinueEntitySummary(
            id: candidate.subjectId,
            title: candidate.title,
            subtitle: subtitle
        )
    }

    /// 供 `EntityQuery.entities(for:)` 按 ID 水合已保存的配置实体：
    /// - 在看快照中命中时返回真实标题与进度副标题（含刚看完最后一话与待播条目）；
    /// - 已移出在看列表、NSFW 隐藏或快照暂不可用时仍保留原 `id` 并回落占位标题，
    ///   防止 WidgetKit 将 `configuration.subject` 置为 `nil` 而静默退回自动模式，且绝不泄漏敏感标题。
    public static func resolveEntities(
        for identifiers: [Int],
        loadResult: WidgetSnapshotLoadResult,
        atMillis nowMillis: Int64
    ) -> [WidgetContinueEntitySummary] {
        var seen = Set<Int>()
        let validIds = identifiers.filter { $0 > 0 && seen.insert($0).inserted }
        guard !validIds.isEmpty else { return [] }

        guard case .loaded(let snapshot) = loadResult, snapshot.account.isSignedIn else {
            return validIds.map { identifier in
                WidgetContinueEntitySummary(
                    id: identifier,
                    title: WidgetContinueCopy.pinnedEntityFallbackTitle,
                    subtitle: nil
                )
            }
        }

        let activeFrame = snapshot.activeToWatchFrame(atMillis: nowMillis)
        return validIds.map { identifier in
            if let candidate = snapshot.continueCandidates.first(where: { $0.subjectId == identifier }) {
                return entitySummary(for: candidate)
            }
            if let toWatchItem = activeFrame?.items.first(where: { $0.subjectId == identifier }) {
                return WidgetContinueEntitySummary(
                    id: toWatchItem.subjectId,
                    title: toWatchItem.title,
                    subtitle: toWatchItem.episodeLabel.isEmpty ? nil : toWatchItem.episodeLabel
                )
            }
            return WidgetContinueEntitySummary(
                id: identifier,
                title: WidgetContinueCopy.removedEntityTitle,
                subtitle: nil
            )
        }
    }

    private static func resolveAuto(
        userId: Int,
        snapshot: WidgetSnapshot,
        frame: WidgetToWatchFrame?,
        posterBySubject: [Int: String]
    ) -> WidgetContinueResolution {
        if let firstToWatch = frame?.items.first {
            let resolved = makeActionableSubject(
                subjectId: firstToWatch.subjectId,
                title: firstToWatch.title,
                episodeId: firstToWatch.episodeId,
                episodeLabel: firstToWatch.episodeLabel,
                coverFile: posterBySubject[firstToWatch.subjectId] ?? firstToWatch.coverFile,
                isNsfw: firstToWatch.isNsfw,
                routeURL: firstToWatch.routeURL,
                snapshot: snapshot
            )
            return .subject(
                userId: userId,
                accent: snapshot.accent,
                homeURL: snapshot.homeURL,
                loginURL: WidgetShared.openAppLoginURLString,
                subject: resolved
            )
        }

        if let firstActionable = snapshot.continueCandidates.first(where: \.isActionable),
           let episodeId = firstActionable.episodeId {
            let resolved = makeActionableSubject(
                subjectId: firstActionable.subjectId,
                title: firstActionable.title,
                episodeId: episodeId,
                episodeLabel: firstActionable.episodeLabel,
                coverFile: firstActionable.coverFile,
                isNsfw: firstActionable.isNsfw,
                routeURL: firstActionable.routeURL,
                snapshot: snapshot
            )
            return .subject(
                userId: userId,
                accent: snapshot.accent,
                homeURL: snapshot.homeURL,
                loginURL: WidgetShared.openAppLoginURLString,
                subject: resolved
            )
        }

        let hasAnyDoing = (frame?.hasAnyDoingSubjects ?? false) || !snapshot.continueCandidates.isEmpty
        if hasAnyDoing {
            return .caughtUp(
                accent: snapshot.accent,
                homeURL: snapshot.homeURL,
                nextPreview: frame?.caughtUpNext
            )
        }
        return .empty(accent: snapshot.accent, homeURL: snapshot.homeURL)
    }

    private static func resolvePinned(
        pinnedSubjectId: Int,
        userId: Int,
        snapshot: WidgetSnapshot,
        frame: WidgetToWatchFrame?,
        posterBySubject: [Int: String]
    ) -> WidgetContinueResolution {
        if let toWatchMatch = frame?.items.first(where: { $0.subjectId == pinnedSubjectId }) {
            let resolved = makeActionableSubject(
                subjectId: toWatchMatch.subjectId,
                title: toWatchMatch.title,
                episodeId: toWatchMatch.episodeId,
                episodeLabel: toWatchMatch.episodeLabel,
                coverFile: posterBySubject[pinnedSubjectId] ?? toWatchMatch.coverFile,
                isNsfw: toWatchMatch.isNsfw,
                routeURL: toWatchMatch.routeURL,
                snapshot: snapshot
            )
            return .subject(
                userId: userId,
                accent: snapshot.accent,
                homeURL: snapshot.homeURL,
                loginURL: WidgetShared.openAppLoginURLString,
                subject: resolved
            )
        }

        if let candidate = snapshot.continueCandidates.first(where: { $0.subjectId == pinnedSubjectId }) {
            let resolved: WidgetContinueResolvedSubject
            switch candidate.state {
            case .actionable:
                if let episodeId = candidate.episodeId {
                    resolved = makeActionableSubject(
                        subjectId: candidate.subjectId,
                        title: candidate.title,
                        episodeId: episodeId,
                        episodeLabel: candidate.episodeLabel,
                        coverFile: candidate.coverFile,
                        isNsfw: candidate.isNsfw,
                        routeURL: candidate.routeURL,
                        snapshot: snapshot
                    )
                } else {
                    resolved = WidgetContinueResolvedSubject(
                        subjectId: candidate.subjectId,
                        title: candidate.title,
                        coverFile: candidate.coverFile,
                        isNsfw: candidate.isNsfw,
                        routeURL: candidate.routeURL,
                        actionState: .completed(
                            watchedCount: candidate.watchedCount,
                            totalCount: candidate.totalCount
                        )
                    )
                }
            case .completed:
                resolved = WidgetContinueResolvedSubject(
                    subjectId: candidate.subjectId,
                    title: candidate.title,
                    coverFile: candidate.coverFile,
                    isNsfw: candidate.isNsfw,
                    routeURL: candidate.routeURL,
                    actionState: .completed(
                        watchedCount: candidate.watchedCount,
                        totalCount: candidate.totalCount
                    )
                )
            case .waiting:
                resolved = WidgetContinueResolvedSubject(
                    subjectId: candidate.subjectId,
                    title: candidate.title,
                    coverFile: candidate.coverFile,
                    isNsfw: candidate.isNsfw,
                    routeURL: candidate.routeURL,
                    actionState: .waiting(nextEpisodeLabel: candidate.episodeLabel)
                )
            }
            return .subject(
                userId: userId,
                accent: snapshot.accent,
                homeURL: snapshot.homeURL,
                loginURL: WidgetShared.openAppLoginURLString,
                subject: resolved
            )
        }

        return .removedFromDoing(accent: snapshot.accent, homeURL: snapshot.homeURL)
    }

    private static func makeActionableSubject(
        subjectId: Int,
        title: String,
        episodeId: Int,
        episodeLabel: String,
        coverFile: String?,
        isNsfw: Bool,
        routeURL: String,
        snapshot: WidgetSnapshot
    ) -> WidgetContinueResolvedSubject {
        let actionState: WidgetContinueCardActionState
        if snapshot.isPending(subjectId: subjectId, episodeId: episodeId) {
            actionState = .pending(episodeId: episodeId, episodeLabel: episodeLabel)
        } else if let failure = snapshot.failure(for: subjectId, episodeId: episodeId) {
            actionState = .failed(
                episodeId: episodeId,
                episodeLabel: episodeLabel,
                kind: failure.kind
            )
        } else {
            actionState = .idle(episodeId: episodeId, episodeLabel: episodeLabel)
        }
        return WidgetContinueResolvedSubject(
            subjectId: subjectId,
            title: title,
            coverFile: coverFile,
            isNsfw: isNsfw,
            routeURL: routeURL,
            actionState: actionState
        )
    }
}

/// 供小组件库预览与首次占位使用的静态样例载荷（不含真实用户数据）。
public enum WidgetContinuePlaceholderFixture {
    public static func resolution(
        accent: WidgetAccentPair = .defaultCobalt,
        actionState: WidgetContinueCardActionState = .idle(episodeId: 120001, episodeLabel: "第 12 集"),
        isNsfw: Bool = false
    ) -> WidgetContinueResolution {
        .subject(
            userId: 0,
            accent: accent,
            homeURL: WidgetShared.openAppURLString,
            loginURL: WidgetShared.openAppLoginURLString,
            subject: WidgetContinueResolvedSubject(
                subjectId: 400602,
                title: "葬送的芙莉莲 第二季",
                coverFile: nil,
                isNsfw: isNsfw,
                routeURL: WidgetShared.openAppURLString,
                actionState: actionState
            )
        )
    }
}
