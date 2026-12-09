import Foundation
import Synchronization

/// 小组件与主 App 共享的唯一标识符常量（单一真源）。
public enum WidgetShared {
    public static let defaultAppGroupId = "group.io.github.touhougo.chogumi"
    public static let mainBundleIdentifier = "io.github.touhougo.chogumi"
    public static let widgetsBundleSuffix = ".widgets"

    public static let toWatchKind = "io.github.touhougo.chogumi.widget.towatch"
    public static let airingKind = "io.github.touhougo.chogumi.widget.airing"
    public static let continueKind = "io.github.touhougo.chogumi.widget.continue"

    public static let allKinds: [String] = [
        toWatchKind,
        airingKind,
        continueKind,
    ]

    public static let storageDirectoryName = "Widgets"
    public static let snapshotFileName = "snapshot.json"
    public static let coversDirectoryName = "covers"
    public static let openAppURLString = "chogumi://open"
    public static let openAppLoginURLString = "chogumi://login"
    public static let backgroundRefreshTaskId = "io.github.touhougo.chogumi.widgets.refresh"
}

/// 兼容模拟器、正式签名与重签侧载的 App Group 容器解析器。
///
/// 解析优先级：
/// 1. 当前签名包内 `embedded.mobileprovision` 实际签发的 `com.apple.security.application-groups`；
/// 2. `Info.plist` 中由重签工具写入的 `ALTAppGroups` / `ChogumiAppGroupID`；
/// 3. 由当前 `CFBundleIdentifier`（扩展自动剥离 `.widgets` 后缀）推导的 `group.<mainBundleId>`；
/// 4. 默认 `WidgetShared.defaultAppGroupId`。
public enum WidgetAppGroupResolver {
    public static func extractProvisioningAppGroups(from profileData: Data) -> [String] {
        guard let startRange = profileData.range(of: Data("<plist".utf8)),
              let endRange = profileData.range(of: Data("</plist>".utf8), options: [], in: startRange.lowerBound..<profileData.endIndex) else {
            return []
        }
        let plistData = profileData.subdata(in: startRange.lowerBound..<endRange.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else {
            return []
        }
        return groups.filter { isValidGroupIdentifier($0) }
    }

    public static func candidateGroupIdentifiers(
        provisioningProfileData: Data?,
        explicitInfoPlistGroups: [String] = [],
        bundleIdentifier: String?
    ) -> [String] {
        var result: [String] = []
        var seen = Set<String>()

        func appendIfValid(_ raw: String?) {
            guard let raw else { return }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isValidGroupIdentifier(trimmed), seen.insert(trimmed).inserted else {
                return
            }
            result.append(trimmed)
        }

        if let provisioningProfileData {
            for group in extractProvisioningAppGroups(from: provisioningProfileData) {
                appendIfValid(group)
            }
        }
        for group in explicitInfoPlistGroups {
            appendIfValid(group)
        }
        if let bundleIdentifier {
            let trimmed = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let mainBundleId: String
                if trimmed.hasSuffix(WidgetShared.widgetsBundleSuffix) {
                    mainBundleId = String(trimmed.dropLast(WidgetShared.widgetsBundleSuffix.count))
                } else {
                    mainBundleId = trimmed
                }
                if !mainBundleId.isEmpty {
                    appendIfValid("group.\(mainBundleId)")
                }
            }
        }
        appendIfValid(WidgetShared.defaultAppGroupId)
        return result
    }

    public static func resolveContainerURL(
        bundle: Bundle = .main,
        fileManager: FileManager = .default
    ) -> URL? {
        let profileData: Data? = bundle
            .url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }
        var explicitGroups: [String] = []
        if let altGroups = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            explicitGroups.append(contentsOf: altGroups)
        }
        if let single = bundle.object(forInfoDictionaryKey: "ChogumiAppGroupID") as? String {
            explicitGroups.append(single)
        }

        let candidates = candidateGroupIdentifiers(
            provisioningProfileData: profileData,
            explicitInfoPlistGroups: explicitGroups,
            bundleIdentifier: bundle.bundleIdentifier
        )
        for groupId in candidates {
            if let url = fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupId) {
                return url
            }
        }
        return nil
    }

    public static func resolveWidgetsDirectoryURL(
        bundle: Bundle = .main,
        fileManager: FileManager = .default,
        createIfMissing: Bool = false
    ) -> URL? {
        guard let containerURL = resolveContainerURL(bundle: bundle, fileManager: fileManager) else {
            return nil
        }
        let widgetsDir = containerURL.appending(path: WidgetShared.storageDirectoryName, directoryHint: .isDirectory)
        if createIfMissing {
            do {
                if !fileManager.fileExists(atPath: widgetsDir.path(percentEncoded: false)) {
                    try fileManager.createDirectory(at: widgetsDir, withIntermediateDirectories: true)
                }
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                var mutableDir = widgetsDir
                try mutableDir.setResourceValues(values)
            } catch {
                return nil
            }
        }
        return widgetsDir
    }

    private static func isValidGroupIdentifier(_ value: String) -> Bool {
        value.hasPrefix("group.") && value.count > "group.".count
    }
}

/// 主 App 进程处理小组件交互意图的轻量桥接协议，避免共享 Intent 文件引入 `ChogumiData` 依赖。
public protocol WidgetIntentActionHandler: Sendable {
    func markEpisodeWatched(subjectId: Int, episodeId: Int, userId: Int, sourceKind: String?) async
}

public extension WidgetIntentActionHandler {
    func markEpisodeWatched(subjectId: Int, episodeId: Int, userId: Int) async {
        await markEpisodeWatched(subjectId: subjectId, episodeId: episodeId, userId: userId, sourceKind: nil)
    }
}

/// 跨进程共享 Intent 与主 App 协调器的唯一桥接点（仅主 App 启动时注册处理器）。
public final class WidgetIntentActionBridge: Sendable {
    public static let shared = WidgetIntentActionBridge()

    private let registeredHandler = Mutex<(any WidgetIntentActionHandler)?>(nil)

    private init() {}

    public func register(_ handler: any WidgetIntentActionHandler) {
        registeredHandler.withLock { $0 = handler }
    }

    public func currentHandler() -> (any WidgetIntentActionHandler)? {
        registeredHandler.withLock { $0 }
    }
}
