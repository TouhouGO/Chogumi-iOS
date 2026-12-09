import ChogumiModel
import ChogumiUI
import Foundation
import UIKit
import WidgetKit

/// 「继续看」小组件时间线条目。
struct ContinueWatchingEntry: TimelineEntry {
    let date: Date
    let resolution: WidgetContinueResolution
    let posterImage: UIImage?
    let isPlaceholder: Bool

    static var fallbackOpenURL: URL {
        URL(string: WidgetShared.openAppURLString) ?? URL(filePath: "/")
    }

    static var fallbackLoginURL: URL {
        URL(string: WidgetShared.openAppLoginURLString) ?? fallbackOpenURL
    }

    static func placeholder(
        now: Date = .now,
        redacted: Bool = true
    ) -> ContinueWatchingEntry {
        ContinueWatchingEntry(
            date: now,
            resolution: WidgetContinuePlaceholderFixture.resolution(),
            posterImage: nil,
            isPlaceholder: redacted
        )
    }
}

/// 「继续看」可配置小组件时间线提供者：纯只读消费 App Group 快照与预导出 510px 海报，零网络、零数据库访问。
struct ContinueWatchingTimelineProvider: AppIntentTimelineProvider {
    private static let defaultReloadIntervalSeconds: TimeInterval = 6 * 3600
    private static let unreadableRetryIntervalSeconds: TimeInterval = 3600
    private static let maxLoadedPosterFiles = 6

    func placeholder(in context: Context) -> ContinueWatchingEntry {
        ContinueWatchingEntry.placeholder(redacted: true)
    }

    func snapshot(
        for configuration: ContinueWatchingConfigurationIntent,
        in context: Context
    ) async -> ContinueWatchingEntry {
        let now = Date()
        let entry = loadCurrentEntry(now: now, pinnedSubjectId: configuration.subject?.id)
        if context.isPreview {
            switch entry.resolution {
            case .signedOut, .empty, .unreadable:
                return ContinueWatchingEntry.placeholder(now: now, redacted: false)
            case .subject, .caughtUp, .removedFromDoing:
                return entry
            }
        }
        return entry
    }

    func timeline(
        for configuration: ContinueWatchingConfigurationIntent,
        in context: Context
    ) async -> Timeline<ContinueWatchingEntry> {
        let now = Date()
        let nowMillis = Int64(now.timeIntervalSince1970 * 1000)
        let widgetsDir = WidgetAppGroupResolver.resolveWidgetsDirectoryURL(createIfMissing: false)
        let readResult = WidgetSnapshotCodec.read(from: widgetsDir)
        let pinnedSubjectId = configuration.subject?.id

        switch readResult {
        case .missing:
            let entry = ContinueWatchingEntry(
                date: now,
                resolution: .signedOut(accent: .defaultCobalt),
                posterImage: nil,
                isPlaceholder: false
            )
            return Timeline(
                entries: [entry],
                policy: .after(now.addingTimeInterval(Self.defaultReloadIntervalSeconds))
            )

        case .unreadable:
            let entry = ContinueWatchingEntry(
                date: now,
                resolution: .unreadable(accent: .defaultCobalt),
                posterImage: nil,
                isPlaceholder: false
            )
            return Timeline(
                entries: [entry],
                policy: .after(now.addingTimeInterval(Self.unreadableRetryIntervalSeconds))
            )

        case .loaded(let snapshot):
            guard snapshot.account.isSignedIn else {
                let entry = ContinueWatchingEntry(
                    date: now,
                    resolution: .signedOut(accent: snapshot.accent),
                    posterImage: nil,
                    isPlaceholder: false
                )
                return Timeline(
                    entries: [entry],
                    policy: .after(now.addingTimeInterval(Self.defaultReloadIntervalSeconds))
                )
            }

            let activeFrame = snapshot.activeToWatchFrame(atMillis: nowMillis)
            let futureFrames = snapshot.toWatchFrames
                .filter { $0.validFromMillis > nowMillis }
                .sorted { $0.validFromMillis < $1.validFromMillis }

            let firstResolution = WidgetContinueResolver.resolve(
                snapshot: snapshot,
                frame: activeFrame,
                pinnedSubjectId: pinnedSubjectId
            )

            var scheduled: [(date: Date, resolution: WidgetContinueResolution)] = [
                (now, firstResolution),
            ]
            var previousResolution = firstResolution
            for futureFrame in futureFrames {
                let futureResolution = WidgetContinueResolver.resolve(
                    snapshot: snapshot,
                    frame: futureFrame,
                    pinnedSubjectId: pinnedSubjectId
                )
                if futureResolution != previousResolution {
                    let frameDate = Date(timeIntervalSince1970: Double(futureFrame.validFromMillis) / 1000.0)
                    scheduled.append((frameDate, futureResolution))
                    previousResolution = futureResolution
                }
            }

            let loadedPosters = loadPosterImages(
                for: scheduled.map(\.resolution),
                in: widgetsDir
            )
            let entries = scheduled.map { item in
                ContinueWatchingEntry(
                    date: item.date,
                    resolution: item.resolution,
                    posterImage: item.resolution.coverFile.flatMap { loadedPosters[$0] },
                    isPlaceholder: false
                )
            }

            let reloadDate: Date
            if let lastFutureFrame = futureFrames.last {
                let lastDate = Date(timeIntervalSince1970: Double(lastFutureFrame.validFromMillis) / 1000.0)
                reloadDate = lastDate.addingTimeInterval(60)
            } else {
                reloadDate = now.addingTimeInterval(Self.defaultReloadIntervalSeconds)
            }

            return Timeline(entries: entries, policy: .after(reloadDate))
        }
    }

    private func loadCurrentEntry(
        now: Date,
        pinnedSubjectId: Int?
    ) -> ContinueWatchingEntry {
        let nowMillis = Int64(now.timeIntervalSince1970 * 1000)
        let widgetsDir = WidgetAppGroupResolver.resolveWidgetsDirectoryURL(createIfMissing: false)
        let readResult = WidgetSnapshotCodec.read(from: widgetsDir)
        let resolution = WidgetContinueResolver.resolve(
            loadResult: readResult,
            pinnedSubjectId: pinnedSubjectId,
            atMillis: nowMillis
        )
        let posterImage = resolution.coverFile.flatMap { loadPosterImage(fileName: $0, in: widgetsDir) }
        return ContinueWatchingEntry(
            date: now,
            resolution: resolution,
            posterImage: posterImage,
            isPlaceholder: false
        )
    }

    private func loadPosterImages(
        for resolutions: [WidgetContinueResolution],
        in widgetsDir: URL?
    ) -> [String: UIImage] {
        guard let widgetsDir else { return [:] }
        var loaded: [String: UIImage] = [:]
        var seen = Set<String>()
        for resolution in resolutions {
            guard let fileName = resolution.coverFile,
                  !fileName.isEmpty,
                  seen.insert(fileName).inserted else {
                continue
            }
            if let image = loadPosterImage(fileName: fileName, in: widgetsDir) {
                loaded[fileName] = image
            }
            if loaded.count >= Self.maxLoadedPosterFiles {
                break
            }
        }
        return loaded
    }

    private func loadPosterImage(
        fileName: String,
        in widgetsDir: URL?
    ) -> UIImage? {
        guard let widgetsDir, !fileName.isEmpty else { return nil }
        let fileURL = widgetsDir
            .appending(path: WidgetShared.coversDirectoryName, directoryHint: .isDirectory)
            .appending(path: fileName, directoryHint: .notDirectory)
        guard let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        return UIImage(data: data)
    }
}
