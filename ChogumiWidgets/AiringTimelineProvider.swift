import ChogumiModel
import ChogumiUI
import Foundation
import WidgetKit

/// 「放送」小组件单帧展示载荷（纯值类型，零网络与数据库访问）。
struct AiringReadyPayload {
    let accent: WidgetAccentPair
    let calendarURL: URL
    let projection: WidgetAiringDayProjection
}

/// 「放送」小组件渲染态：支持公开态与已登录态（未登录不阻断，仅快照缺失或损坏时展示读盘失败态）。
enum AiringEntryState {
    case unreadable(accent: WidgetAccentPair, openURL: URL)
    case ready(AiringReadyPayload)
}

/// 「放送」小组件时间线条目。
struct AiringEntry: TimelineEntry {
    let date: Date
    let state: AiringEntryState
    let isPlaceholder: Bool

    static var fallbackOpenURL: URL {
        URL(string: WidgetShared.openAppURLString) ?? URL(filePath: "/")
    }

    static func placeholder(
        now: Date = .now,
        redacted: Bool = true
    ) -> AiringEntry {
        let nowMillis = Int64(now.timeIntervalSince1970 * 1000)
        let snapshot = WidgetAiringPlaceholderFixtures.snapshot(nowMillis: nowMillis)
        let projection = WidgetAiringPresentation.project(
            airingDays: snapshot.airingDays,
            isSignedIn: snapshot.account.isSignedIn,
            nowMillis: nowMillis,
            calendarURL: snapshot.calendarURL
        )
        return AiringEntry(
            date: now,
            state: .ready(
                AiringReadyPayload(
                    accent: snapshot.accent,
                    calendarURL: URL(string: snapshot.calendarURL) ?? fallbackOpenURL,
                    projection: projection
                )
            ),
            isPlaceholder: redacted
        )
    }
}

/// 「放送」小组件时间线提供者：纯只读消费 App Group 快照，在每个未来开播时刻与北京时间 `04:00` 切日边界生成条目。
struct AiringTimelineProvider: TimelineProvider {
    private static let unreadableRetryIntervalSeconds: TimeInterval = 3600

    func placeholder(in context: Context) -> AiringEntry {
        AiringEntry.placeholder(redacted: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (AiringEntry) -> Void) {
        let now = Date()
        if let live = loadCurrentEntry(now: now) {
            completion(live)
            return
        }
        if context.isPreview {
            completion(AiringEntry.placeholder(now: now, redacted: false))
        } else {
            completion(
                AiringEntry(
                    date: now,
                    state: .unreadable(accent: .defaultCobalt, openURL: AiringEntry.fallbackOpenURL),
                    isPlaceholder: false
                )
            )
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AiringEntry>) -> Void) {
        let now = Date()
        let nowMillis = Int64(now.timeIntervalSince1970 * 1000)
        let widgetsDir = WidgetAppGroupResolver.resolveWidgetsDirectoryURL(createIfMissing: false)
        let readResult = WidgetSnapshotCodec.read(from: widgetsDir)

        switch readResult {
        case .missing, .unreadable:
            let entry = AiringEntry(
                date: now,
                state: .unreadable(accent: .defaultCobalt, openURL: AiringEntry.fallbackOpenURL),
                isPlaceholder: false
            )
            completion(
                Timeline(
                    entries: [entry],
                    policy: .after(now.addingTimeInterval(Self.unreadableRetryIntervalSeconds))
                )
            )

        case .loaded(let snapshot):
            let calendarURL = URL(string: snapshot.calendarURL) ?? AiringEntry.fallbackOpenURL
            let plan = WidgetAiringTimelinePlanner.plan(
                airingDays: snapshot.airingDays,
                nowMillis: nowMillis
            )
            let isSignedIn = snapshot.account.isSignedIn

            let entries: [AiringEntry] = plan.entryTimestampsMillis.enumerated().map { index, millis in
                let entryDate = index == 0
                    ? now
                    : Date(timeIntervalSince1970: Double(millis) / 1000.0)
                let projection = WidgetAiringPresentation.project(
                    airingDays: snapshot.airingDays,
                    isSignedIn: isSignedIn,
                    nowMillis: millis,
                    calendarURL: snapshot.calendarURL
                )
                return AiringEntry(
                    date: entryDate,
                    state: .ready(
                        AiringReadyPayload(
                            accent: snapshot.accent,
                            calendarURL: calendarURL,
                            projection: projection
                        )
                    ),
                    isPlaceholder: false
                )
            }

            let reloadDate = Date(timeIntervalSince1970: Double(plan.reloadAtMillis) / 1000.0)
            completion(Timeline(entries: entries, policy: .after(reloadDate)))
        }
    }

    private func loadCurrentEntry(now: Date) -> AiringEntry? {
        let nowMillis = Int64(now.timeIntervalSince1970 * 1000)
        let widgetsDir = WidgetAppGroupResolver.resolveWidgetsDirectoryURL(createIfMissing: false)
        switch WidgetSnapshotCodec.read(from: widgetsDir) {
        case .missing, .unreadable:
            return nil
        case .loaded(let snapshot):
            let calendarURL = URL(string: snapshot.calendarURL) ?? AiringEntry.fallbackOpenURL
            let projection = WidgetAiringPresentation.project(
                airingDays: snapshot.airingDays,
                isSignedIn: snapshot.account.isSignedIn,
                nowMillis: nowMillis,
                calendarURL: snapshot.calendarURL
            )
            return AiringEntry(
                date: now,
                state: .ready(
                    AiringReadyPayload(
                        accent: snapshot.accent,
                        calendarURL: calendarURL,
                        projection: projection
                    )
                ),
                isPlaceholder: false
            )
        }
    }
}
