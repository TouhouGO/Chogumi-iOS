import AppIntents
import ChogumiModel
import Foundation
import WidgetKit

/// 主屏幕交互式小组件「勾选下一话」意图（iOS 27+ 主路径）：
/// - 仅遵循 `AppIntent`（严禁附加 `LiveActivityIntent`，避免系统注入 `SessionStartingAction` 触发 3 秒 `SessionKit` 超时锁死时间线）；
/// - 声明 `supportedModes = .background` 与 `allowedExecutionTargets = .main`，确保在主 App 进程后台静默执行而不拉起前台；
/// - 经 `WidgetIntentActionBridge` 解耦主 App 容器依赖，在 `Chogumi` 与 `ChogumiWidgetsExtension` 两个 target 中原样编译；
/// - 不向系统抛出错误（所有业务与网络失败均落入快照失败表并在行内呈现重试），返回前保证乐观快照已落盘。
@available(iOS 27.0, *)
struct MarkEpisodeWatchedIntent: AppIntent {
    static let title: LocalizedStringResource = "标记看完"
    static let isDiscoverable = false
    static var supportedModes: IntentModes { .background }
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @Parameter(title: "条目 ID")
    var subjectId: Int

    @Parameter(title: "章节 ID")
    var episodeId: Int

    @Parameter(title: "用户 ID")
    var userId: Int

    @Parameter(title: "来源组件")
    var sourceKind: String

    init() {
        self.subjectId = 0
        self.episodeId = 0
        self.userId = 0
        self.sourceKind = ""
    }

    init(subjectId: Int, episodeId: Int, userId: Int, sourceKind: String = "") {
        self.subjectId = subjectId
        self.episodeId = episodeId
        self.userId = userId
        self.sourceKind = sourceKind
    }

    func perform() async throws -> some IntentResult {
        await performMarkEpisodeWatched(
            subjectId: subjectId,
            episodeId: episodeId,
            userId: userId,
            sourceKind: sourceKind
        )
        return .result()
    }
}

/// 主屏幕交互式小组件「勾选下一话」意图（iOS 26 兼容回退路径）：
/// - iOS 26 尚无 `allowedExecutionTargets = .main`，须借助 `LiveActivityIntent` 路由至主 App 进程后台执行；
/// - 与 `MarkEpisodeWatchedIntent` 共用同一桥接分发函数，不复制任何业务逻辑。
struct MarkEpisodeWatchedLegacyIntent: AppIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "标记看完"
    static let isDiscoverable = false
    static var supportedModes: IntentModes { .background }

    @Parameter(title: "条目 ID")
    var subjectId: Int

    @Parameter(title: "章节 ID")
    var episodeId: Int

    @Parameter(title: "用户 ID")
    var userId: Int

    @Parameter(title: "来源组件")
    var sourceKind: String

    init() {
        self.subjectId = 0
        self.episodeId = 0
        self.userId = 0
        self.sourceKind = ""
    }

    init(subjectId: Int, episodeId: Int, userId: Int, sourceKind: String = "") {
        self.subjectId = subjectId
        self.episodeId = episodeId
        self.userId = userId
        self.sourceKind = sourceKind
    }

    func perform() async throws -> some IntentResult {
        await performMarkEpisodeWatched(
            subjectId: subjectId,
            episodeId: episodeId,
            userId: userId,
            sourceKind: sourceKind
        )
        return .result()
    }
}

private func performMarkEpisodeWatched(
    subjectId: Int,
    episodeId: Int,
    userId: Int,
    sourceKind: String
) async {
    let normalizedSource = sourceKind.isEmpty ? nil : sourceKind
    if let handler = WidgetIntentActionBridge.shared.currentHandler() {
        await handler.markEpisodeWatched(
            subjectId: subjectId,
            episodeId: episodeId,
            userId: userId,
            sourceKind: normalizedSource
        )
    } else {
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetShared.toWatchKind)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetShared.continueKind)
    }
}
