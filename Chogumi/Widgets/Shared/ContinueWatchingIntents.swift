import AppIntents
import ChogumiModel
import ChogumiUI
import Foundation
import WidgetKit

/// 「继续看」小组件的可配置作品实体（扩展只读 App Group 快照，零数据库与网络访问）。
struct SubjectEntity: AppEntity, Hashable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "在看作品")
    static let defaultQuery = SubjectEntityQuery()

    let id: Int
    let title: String
    let subtitle: String?

    var displayRepresentation: DisplayRepresentation {
        if let subtitle, !subtitle.isEmpty {
            DisplayRepresentation(
                title: LocalizedStringResource(stringLiteral: title),
                subtitle: LocalizedStringResource(stringLiteral: subtitle)
            )
        } else {
            DisplayRepresentation(
                title: LocalizedStringResource(stringLiteral: title)
            )
        }
    }

    init(summary: WidgetContinueEntitySummary) {
        self.id = summary.id
        self.title = summary.title
        self.subtitle = summary.subtitle
    }
}

/// 仅从 App Group 快照读取「继续看」候选列表的实体查询器（跨主 App 与扩展共享以便主 App 读取已固定配置，零数据库与网络访问）。
struct SubjectEntityQuery: EntityQuery {
    init() {}

    func entities(for identifiers: [SubjectEntity.ID]) async throws -> [SubjectEntity] {
        guard !identifiers.isEmpty else { return [] }
        let widgetsDir = WidgetAppGroupResolver.resolveWidgetsDirectoryURL(createIfMissing: false)
        let loadResult = WidgetSnapshotCodec.read(from: widgetsDir)
        let nowMillis = Int64(Date().timeIntervalSince1970 * 1000)
        return WidgetContinueResolver.resolveEntities(
            for: identifiers,
            loadResult: loadResult,
            atMillis: nowMillis
        ).map(SubjectEntity.init(summary:))
    }

    func suggestedEntities() async throws -> [SubjectEntity] {
        let widgetsDir = WidgetAppGroupResolver.resolveWidgetsDirectoryURL(createIfMissing: false)
        guard case .loaded(let snapshot) = WidgetSnapshotCodec.read(from: widgetsDir),
              snapshot.account.isSignedIn else {
            return []
        }
        return WidgetContinueResolver.selectableCandidates(from: snapshot)
            .map(WidgetContinueResolver.entitySummary(for:))
            .map(SubjectEntity.init(summary:))
    }

    func defaultResult() async -> SubjectEntity? {
        nil
    }
}

/// 「继续看」小组件编辑面板配置意图：参数留空时自动跟随待看首位，选定作品后锁定该作品。
struct ContinueWatchingConfigurationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "继续看"
    static let description = IntentDescription("留空时自动跟随待看首位，也可指定一部在看作品。")

    @Parameter(title: "作品")
    var subject: SubjectEntity?

    init() {}
}
