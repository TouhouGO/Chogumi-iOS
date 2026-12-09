import ChogumiModel
import ChogumiUI
import Foundation
import UIKit
import WidgetKit

/// 「待看」小组件单帧展示载荷（已将当前有效帧、勾选在途集合、失败表与按需解码的封面缩略图收敛到值类型）。
struct ToWatchReadyPayload {
    let userId: Int
    let accent: WidgetAccentPair
    let homeURL: URL
    let loginURL: URL
    let frame: WidgetToWatchFrame
    let pendingEpisodes: Set<WidgetPendingEpisode>
    let failuresBySubject: [Int: WidgetWriteFailure]
    let coverImagesByFile: [String: UIImage]

    var displayedRemainingEpisodes: Int {
        frame.displayedRemainingEpisodes(pendingEpisodes: pendingEpisodes)
    }

    func isPending(_ item: WidgetToWatchItem) -> Bool {
        pendingEpisodes.contains(
            WidgetPendingEpisode(subjectId: item.subjectId, episodeId: item.episodeId)
        )
    }

    func failure(for item: WidgetToWatchItem) -> WidgetWriteFailure? {
        guard let failure = failuresBySubject[item.subjectId],
              failure.episodeId == item.episodeId else {
            return nil
        }
        return failure
    }
}

/// 「待看」小组件渲染态（显式区分未登录、读盘失败与正常已登录态）。
enum ToWatchEntryState {
    case signedOut(accent: WidgetAccentPair, loginURL: URL)
    case unreadable(accent: WidgetAccentPair, openURL: URL)
    case ready(ToWatchReadyPayload)
}

/// 「待看」小组件时间线条目。
struct ToWatchEntry: TimelineEntry {
    let date: Date
    let state: ToWatchEntryState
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
    ) -> ToWatchEntry {
        let nowMillis = Int64(now.timeIntervalSince1970 * 1000)
        let snapshot = WidgetPlaceholderFixtures.toWatchSnapshot(nowMillis: nowMillis)
        let frame = snapshot.toWatchFrames.first ?? WidgetToWatchFrame(
            validFromMillis: nowMillis,
            items: [],
            remainingEpisodes: 0,
            watchedTodayCount: nil,
            hasAnyDoingSubjects: false,
            caughtUpNext: nil
        )
        let payload = ToWatchReadyPayload(
            userId: 0,
            accent: snapshot.accent,
            homeURL: fallbackOpenURL,
            loginURL: fallbackLoginURL,
            frame: frame,
            pendingEpisodes: [],
            failuresBySubject: [:],
            coverImagesByFile: [:]
        )
        return ToWatchEntry(
            date: now,
            state: .ready(payload),
            isPlaceholder: redacted
        )
    }
}

/// 「待看」小组件时间线提供者：纯只读消费 App Group 快照，零网络、零数据库访问。
struct ToWatchTimelineProvider: TimelineProvider {
    private static let defaultReloadIntervalSeconds: TimeInterval = 6 * 3600
    private static let unreadableRetryIntervalSeconds: TimeInterval = 3600
    private static let maxLoadedCoverFiles = 10

    func placeholder(in context: Context) -> ToWatchEntry {
        ToWatchEntry.placeholder(redacted: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (ToWatchEntry) -> Void) {
        let now = Date()
        let loadCoverImages = context.family == .systemLarge
        if let live = loadCurrentEntry(now: now, loadCoverImages: loadCoverImages) {
            if context.isPreview, case .signedOut = live.state {
                completion(ToWatchEntry.placeholder(now: now, redacted: false))
                return
            }
            completion(live)
            return
        }
        if context.isPreview {
            completion(ToWatchEntry.placeholder(now: now, redacted: false))
        } else {
            completion(
                ToWatchEntry(
                    date: now,
                    state: .signedOut(accent: .defaultCobalt, loginURL: ToWatchEntry.fallbackLoginURL),
                    isPlaceholder: false
                )
            )
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ToWatchEntry>) -> Void) {
        let now = Date()
        let nowMillis = Int64(now.timeIntervalSince1970 * 1000)
        let widgetsDir = WidgetAppGroupResolver.resolveWidgetsDirectoryURL(createIfMissing: false)
        let readResult = WidgetSnapshotCodec.read(from: widgetsDir)

        switch readResult {
        case .missing:
            let entry = ToWatchEntry(
                date: now,
                state: .signedOut(accent: .defaultCobalt, loginURL: ToWatchEntry.fallbackLoginURL),
                isPlaceholder: false
            )
            completion(
                Timeline(
                    entries: [entry],
                    policy: .after(now.addingTimeInterval(Self.defaultReloadIntervalSeconds))
                )
            )

        case .unreadable:
            let entry = ToWatchEntry(
                date: now,
                state: .unreadable(accent: .defaultCobalt, openURL: ToWatchEntry.fallbackOpenURL),
                isPlaceholder: false
            )
            completion(
                Timeline(
                    entries: [entry],
                    policy: .after(now.addingTimeInterval(Self.unreadableRetryIntervalSeconds))
                )
            )

        case .loaded(let snapshot):
            guard case .signedIn(let userId, _) = snapshot.account else {
                let entry = ToWatchEntry(
                    date: now,
                    state: .signedOut(accent: snapshot.accent, loginURL: ToWatchEntry.fallbackLoginURL),
                    isPlaceholder: false
                )
                completion(
                    Timeline(
                        entries: [entry],
                        policy: .after(now.addingTimeInterval(Self.defaultReloadIntervalSeconds))
                    )
                )
                return
            }

            let activeFrame = snapshot.activeToWatchFrame(atMillis: nowMillis) ?? WidgetToWatchFrame(
                validFromMillis: nowMillis,
                items: [],
                remainingEpisodes: 0,
                watchedTodayCount: nil,
                hasAnyDoingSubjects: false,
                caughtUpNext: nil
            )
            let futureFrames = snapshot.toWatchFrames
                .filter { $0.validFromMillis > nowMillis }
                .sorted { $0.validFromMillis < $1.validFromMillis }

            let allScheduledFrames = [activeFrame] + futureFrames
            let covers: [String: UIImage]
            if context.family == .systemLarge, let widgetsDir {
                covers = loadCoverImages(for: allScheduledFrames, in: widgetsDir)
            } else {
                covers = [:]
            }

            let homeURL = URL(string: snapshot.homeURL) ?? ToWatchEntry.fallbackOpenURL
            let pendingEpisodes = Set(snapshot.pendingEpisodes)
            let failuresBySubject = Dictionary(
                uniqueKeysWithValues: snapshot.failures.map { ($0.subjectId, $0) }
            )

            var entries: [ToWatchEntry] = [
                ToWatchEntry(
                    date: now,
                    state: .ready(
                        ToWatchReadyPayload(
                            userId: userId,
                            accent: snapshot.accent,
                            homeURL: homeURL,
                            loginURL: ToWatchEntry.fallbackLoginURL,
                            frame: activeFrame,
                            pendingEpisodes: pendingEpisodes,
                            failuresBySubject: failuresBySubject,
                            coverImagesByFile: covers
                        )
                    ),
                    isPlaceholder: false
                ),
            ]

            for futureFrame in futureFrames {
                let frameDate = Date(timeIntervalSince1970: Double(futureFrame.validFromMillis) / 1000.0)
                entries.append(
                    ToWatchEntry(
                        date: frameDate,
                        state: .ready(
                            ToWatchReadyPayload(
                                userId: userId,
                                accent: snapshot.accent,
                                homeURL: homeURL,
                                loginURL: ToWatchEntry.fallbackLoginURL,
                                frame: futureFrame,
                                pendingEpisodes: pendingEpisodes,
                                failuresBySubject: failuresBySubject,
                                coverImagesByFile: covers
                            )
                        ),
                        isPlaceholder: false
                    )
                )
            }

            let reloadDate: Date
            if let lastFutureDate = entries.last?.date, entries.count > 1 {
                reloadDate = lastFutureDate.addingTimeInterval(60)
            } else {
                reloadDate = now.addingTimeInterval(Self.defaultReloadIntervalSeconds)
            }

            completion(Timeline(entries: entries, policy: .after(reloadDate)))
        }
    }

    private func loadCurrentEntry(now: Date, loadCoverImages: Bool) -> ToWatchEntry? {
        let nowMillis = Int64(now.timeIntervalSince1970 * 1000)
        let widgetsDir = WidgetAppGroupResolver.resolveWidgetsDirectoryURL(createIfMissing: false)
        switch WidgetSnapshotCodec.read(from: widgetsDir) {
        case .missing:
            return nil
        case .unreadable:
            return ToWatchEntry(
                date: now,
                state: .unreadable(accent: .defaultCobalt, openURL: ToWatchEntry.fallbackOpenURL),
                isPlaceholder: false
            )
        case .loaded(let snapshot):
            guard case .signedIn(let userId, _) = snapshot.account else {
                return ToWatchEntry(
                    date: now,
                    state: .signedOut(accent: snapshot.accent, loginURL: ToWatchEntry.fallbackLoginURL),
                    isPlaceholder: false
                )
            }
            let frame = snapshot.activeToWatchFrame(atMillis: nowMillis) ?? WidgetToWatchFrame(
                validFromMillis: nowMillis,
                items: [],
                remainingEpisodes: 0,
                watchedTodayCount: nil,
                hasAnyDoingSubjects: false,
                caughtUpNext: nil
            )
            let covers: [String: UIImage]
            if loadCoverImages, let widgetsDir {
                covers = self.loadCoverImages(for: [frame], in: widgetsDir)
            } else {
                covers = [:]
            }
            let homeURL = URL(string: snapshot.homeURL) ?? ToWatchEntry.fallbackOpenURL
            let failuresBySubject = Dictionary(
                uniqueKeysWithValues: snapshot.failures.map { ($0.subjectId, $0) }
            )
            return ToWatchEntry(
                date: now,
                state: .ready(
                    ToWatchReadyPayload(
                        userId: userId,
                        accent: snapshot.accent,
                        homeURL: homeURL,
                        loginURL: ToWatchEntry.fallbackLoginURL,
                        frame: frame,
                        pendingEpisodes: Set(snapshot.pendingEpisodes),
                        failuresBySubject: failuresBySubject,
                        coverImagesByFile: covers
                    )
                ),
                isPlaceholder: false
            )
        }
    }

    private func loadCoverImages(
        for frames: [WidgetToWatchFrame],
        in widgetsDir: URL
    ) -> [String: UIImage] {
        let coversDir = widgetsDir.appending(path: WidgetShared.coversDirectoryName, directoryHint: .isDirectory)
        var loaded: [String: UIImage] = [:]
        var orderedNames: [String] = []
        var seen = Set<String>()

        for frame in frames {
            let slice = WidgetToWatchLargeSlice.make(
                from: frame.items,
                maxRows: WidgetLayoutMetrics.toWatchLargeMaxRows
            )
            for item in slice.airedToday + slice.backlog {
                guard let fileName = item.coverFile,
                      !fileName.isEmpty,
                      seen.insert(fileName).inserted else {
                    continue
                }
                orderedNames.append(fileName)
                if orderedNames.count >= Self.maxLoadedCoverFiles {
                    break
                }
            }
            if orderedNames.count >= Self.maxLoadedCoverFiles {
                break
            }
        }

        for fileName in orderedNames {
            let fileURL = coversDir.appending(path: fileName, directoryHint: .notDirectory)
            guard let data = try? Data(contentsOf: fileURL),
                  let image = UIImage(data: data) else {
                continue
            }
            loaded[fileName] = image
        }
        return loaded
    }
}
