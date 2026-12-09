import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Synchronization
import UIKit
import UserNotifications

/// 点击系统通知、桌面小组件或系统通知设置入口后需要由 `AppRouter` 执行的路由意图。
nonisolated enum SystemNotificationRouteIntent: Sendable, Equatable {
    case todayHome
    case inAppRoute(InAppRoute)
    case notificationsInbox
    case messagesInbox
    case notificationSettings
}

/// 从 `UNNotificationResponse` 立即抽取的纯值事件，避免非 `Sendable` 的 `UNNotificationResponse` 跨并发边界传递。
nonisolated struct ChogumiNotificationResponseEvent: Sendable, Equatable {
    let identifier: String
    let actionIdentifier: String
    let payload: SystemNotificationPayload?
}

/// 应用启动代理：在 `application(_:didFinishLaunchingWithOptions:)` 返回前挂载 `UNUserNotificationCenter.delegate`
/// 并注册通知动作类别，满足系统关于冷启动通知回执的硬性时机要求。
final class ChogumiAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        ChogumiNotificationDelegate.shared.installAtLaunch()
        AppContainer.shared.registerWidgetIntentBridge()
        return true
    }
}

/// 全局唯一系统通知中心代理：
/// - 冷启动挂接早于 `AppContainer` 初始化，期间收到的通知回执与「在应用内配置」请求先缓存，待宿主附着后立刻回放；
/// - 前台静默抑制社区通知与短信横幅（应用内铃铛角标已可见），放送提醒在前台仍允许横幅提示。
nonisolated final class ChogumiNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    typealias ResponseHandler = @Sendable (ChogumiNotificationResponseEvent) async -> Void
    typealias OpenSettingsHandler = @Sendable () -> Void

    static let shared = ChogumiNotificationDelegate()

    private struct State {
        var isInstalled = false
        var isForeground = false
        var responseHandler: ResponseHandler?
        var openSettingsHandler: OpenSettingsHandler?
        var pendingResponses: [(event: ChogumiNotificationResponseEvent, completion: @Sendable () -> Void)] = []
        var pendingOpenSettings = false
    }

    private let state = Mutex<State>(State())

    private override init() {
        super.init()
    }

    /// 在应用启动阶段立即安装代理并注册 5 组通知类别与快捷动作。
    func installAtLaunch() {
        let shouldInstall = state.withLock { current -> Bool in
            guard !current.isInstalled else { return false }
            current.isInstalled = true
            return true
        }
        guard shouldInstall else { return }

        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let markReadAction = UNNotificationAction(
            identifier: SystemNotificationIdentifiers.markReadActionId,
            title: SystemNotificationCopy.markReadActionTitle,
            options: [],
            icon: UNNotificationActionIcon(systemImageName: "checkmark.circle")
        )
        let markWatchedAction = UNNotificationAction(
            identifier: SystemNotificationIdentifiers.markWatchedActionId,
            title: SystemNotificationCopy.markWatchedActionTitle,
            options: [],
            icon: UNNotificationActionIcon(systemImageName: "checkmark.circle.fill")
        )

        let categories: Set<UNNotificationCategory> = [
            UNNotificationCategory(
                identifier: SystemNotificationIdentifiers.noticeCategoryId,
                actions: [markReadAction],
                intentIdentifiers: [],
                options: []
            ),
            UNNotificationCategory(
                identifier: SystemNotificationIdentifiers.messageCategoryId,
                actions: [],
                intentIdentifiers: [],
                options: []
            ),
            UNNotificationCategory(
                identifier: SystemNotificationIdentifiers.airingCategoryId,
                actions: [],
                intentIdentifiers: [],
                options: []
            ),
            UNNotificationCategory(
                identifier: SystemNotificationIdentifiers.airingWatchedCategoryId,
                actions: [markWatchedAction],
                intentIdentifiers: [],
                options: []
            ),
            UNNotificationCategory(
                identifier: SystemNotificationIdentifiers.airingDigestCategoryId,
                actions: [],
                intentIdentifiers: [],
                options: []
            ),
        ]
        center.setNotificationCategories(categories)
    }

    func setForeground(_ isForeground: Bool) {
        state.withLock { $0.isForeground = isForeground }
    }

    /// 附着业务回执处理器，并立刻回放冷启动期间缓存的通知点击与系统设置跳转请求。
    func attach(
        onResponse: @escaping ResponseHandler,
        onOpenSettings: @escaping OpenSettingsHandler
    ) {
        installAtLaunch()
        let flushed = state.withLock { current -> (
            responses: [(event: ChogumiNotificationResponseEvent, completion: @Sendable () -> Void)],
            openSettings: Bool
        ) in
            current.responseHandler = onResponse
            current.openSettingsHandler = onOpenSettings
            let responses = current.pendingResponses
            current.pendingResponses.removeAll()
            let openSettings = current.pendingOpenSettings
            current.pendingOpenSettings = false
            return (responses, openSettings)
        }

        if flushed.openSettings {
            onOpenSettings()
        }
        for item in flushed.responses {
            Task {
                await onResponse(item.event)
                item.completion()
            }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        #if DEBUG
        if notification.request.identifier.hasPrefix("debug.sample.") {
            completionHandler([.banner, .sound, .list])
            return
        }
        #endif
        let payload = SystemNotificationPayload.from(userInfo: notification.request.content.userInfo)
        let isForeground = state.withLock { $0.isForeground }
        if isForeground, payload?.isCommunity == true {
            completionHandler([])
            return
        }
        completionHandler([.banner, .sound, .list])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let request = response.notification.request
        let event = ChogumiNotificationResponseEvent(
            identifier: request.identifier,
            actionIdentifier: response.actionIdentifier,
            payload: SystemNotificationPayload.from(userInfo: request.content.userInfo)
        )
        let finishBox = CompletionOnceBox(completionHandler)
        let handler = state.withLock { current -> ResponseHandler? in
            if let existing = current.responseHandler {
                return existing
            }
            current.pendingResponses.append((event, { finishBox.finish() }))
            return nil
        }
        guard let handler else { return }
        Task {
            await handler(event)
            finishBox.finish()
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        openSettingsFor notification: UNNotification?
    ) {
        let handler = state.withLock { current -> OpenSettingsHandler? in
            if let existing = current.openSettingsHandler {
                return existing
            }
            current.pendingOpenSettings = true
            return nil
        }
        handler?()
    }
}

/// 保证系统回调最多执行一次且满足 Swift 6 `Sendable` 要求。
private nonisolated final class CompletionOnceBox: @unchecked Sendable {
    private let lock = NSLock()
    private var completion: (() -> Void)?

    init(_ completion: @escaping () -> Void) {
        self.completion = completion
    }

    func finish() {
        let box: SendableCallback? = {
            lock.lock()
            defer { lock.unlock() }
            guard let captured = completion else { return nil }
            completion = nil
            return SendableCallback(captured)
        }()
        if let box {
            DispatchQueue.main.async {
                box.call()
            }
        }
    }
}

private nonisolated final class SendableCallback: @unchecked Sendable {
    private let closure: () -> Void

    init(_ closure: @escaping () -> Void) {
        self.closure = closure
    }

    func call() {
        closure()
    }
}

/// 为系统通知构造可选缩略图附件（头像 / 作品封面）：
/// - 优先从 `ImageCacheRepository` 内存/磁盘缓存读取，未命中时带超时拉取，失败直接返回 `nil` 不阻塞发通知；
/// - 针对 `UNNotificationAttachment` 不直接接受的 WebP 等格式自动转码为 JPEG；
/// - 每次生成独立临时文件供系统移入通知存储，并定期清理 `Caches/notification_attachments` 中超过 24 小时的孤立文件。
nonisolated enum NotificationAttachmentBuilder {
    private static let directoryName = "notification_attachments"
    private static let keepSeconds: TimeInterval = 24 * 60 * 60
    private static let fetchTimeoutSeconds: TimeInterval = 5.0

    static func makeAttachment(
        rawURL: String?,
        isAvatar: Bool,
        imageCacheRepository: ImageCacheRepository
    ) async -> UNNotificationAttachment? {
        guard let rawURL, !rawURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let resolvedString: String = isAvatar
            ? BgmWeb.portraitURL(for: rawURL, quality: .auto)
            : BgmWeb.coverURL(for: rawURL, widthPx: 200, quality: .auto)
        guard let url = URL(string: resolvedString) else { return nil }

        let data: Data?
        if let cached = await imageCacheRepository.firstCachedData(in: [url]) {
            data = cached
        } else {
            data = await fetchWithTimeout(url: url, imageCacheRepository: imageCacheRepository)
        }
        guard let data, !data.isEmpty else { return nil }
        return writeAttachment(from: data)
    }

    private static func fetchWithTimeout(
        url: URL,
        imageCacheRepository: ImageCacheRepository
    ) async -> Data? {
        await withTaskGroup(of: Data?.self) { group in
            group.addTask {
                (try? await imageCacheRepository.load(url: url))?.valueOrNil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(fetchTimeoutSeconds))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func writeAttachment(from data: Data) -> UNNotificationAttachment? {
        guard let dirURL = try? attachmentDirectoryURL() else { return nil }
        pruneExpiredFiles(in: dirURL)

        let detected = ImageExportFormat.detect(from: data)
        let writeBytes: Data
        let fileExt: String
        switch detected {
        case .jpeg?:
            writeBytes = data
            fileExt = ImageExportFormat.jpeg.fileExtension
        case .png?:
            writeBytes = data
            fileExt = ImageExportFormat.png.fileExtension
        case .gif?:
            writeBytes = data
            fileExt = ImageExportFormat.gif.fileExtension
        case .webp?, .heic?, .bmp?, nil:
            guard let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.88) else {
                return nil
            }
            writeBytes = jpeg
            fileExt = "jpg"
        }

        let fileURL = dirURL.appending(path: "\(UUID().uuidString).\(fileExt)", directoryHint: .notDirectory)
        do {
            try writeBytes.write(to: fileURL, options: [.atomic])
            return try UNNotificationAttachment(
                identifier: UUID().uuidString,
                url: fileURL,
                options: nil
            )
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }
    }

    private static func attachmentDirectoryURL() throws -> URL {
        let caches = try FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = caches.appending(path: directoryName, directoryHint: .isDirectory)
        if !FileManager.default.fileExists(atPath: dir.path(percentEncoded: false)) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private static func pruneExpiredFiles(in dirURL: URL) {
        let cutoff = Date().addingTimeInterval(-keepSeconds)
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for item in items {
            let modified = (try? item.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if modified < cutoff {
                try? FileManager.default.removeItem(at: item)
            }
        }
    }
}
