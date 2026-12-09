import ChogumiModel
import ChogumiUI
import SwiftUI
import WidgetKit

/// 「待看」小组件声明：支持主屏三尺寸与锁屏圆形、矩形共五种家族。
struct ToWatchWidget: Widget {
    let kind: String = WidgetShared.toWatchKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ToWatchTimelineProvider()) { entry in
            ToWatchWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(WidgetCopy.toWatchDisplayName)
        .description(WidgetCopy.toWatchDescription)
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular,
        ])
    }
}

#if DEBUG
private extension ToWatchEntry {
    static let previewNow = Date(timeIntervalSince1970: 1_764_590_400)

    static func previewPayload(
        pendingEpisodes: Set<WidgetPendingEpisode> = [],
        failures: [Int: WidgetWriteFailure] = [:],
        itemsOverride: [WidgetToWatchItem]? = nil,
        remainingOverride: Int? = nil,
        watchedTodayCount: Int? = 2,
        hasAnyDoingSubjects: Bool = true,
        caughtUpNext: WidgetAiringPreview? = nil
    ) -> ToWatchEntry {
        let base = WidgetPlaceholderFixtures.toWatchSnapshot(
            nowMillis: Int64(previewNow.timeIntervalSince1970 * 1000)
        )
        let baseFrame = base.toWatchFrames[0]
        let frame = WidgetToWatchFrame(
            validFromMillis: baseFrame.validFromMillis,
            items: itemsOverride ?? baseFrame.items,
            remainingEpisodes: remainingOverride ?? baseFrame.remainingEpisodes,
            watchedTodayCount: watchedTodayCount,
            hasAnyDoingSubjects: hasAnyDoingSubjects,
            caughtUpNext: caughtUpNext
        )
        return ToWatchEntry(
            date: previewNow,
            state: .ready(
                ToWatchReadyPayload(
                    userId: 1,
                    accent: base.accent,
                    homeURL: fallbackOpenURL,
                    loginURL: fallbackLoginURL,
                    frame: frame,
                    pendingEpisodes: pendingEpisodes,
                    failuresBySubject: failures,
                    coverImagesByFile: [:]
                )
            ),
            isPlaceholder: false
        )
    }
}

#Preview("待看 小尺寸", as: .systemSmall) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry.previewPayload()
}

#Preview("待看 中尺寸", as: .systemMedium) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry.previewPayload()
}

#Preview("待看 大尺寸", as: .systemLarge) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry.previewPayload()
}

#Preview("待看 锁屏圆形", as: .accessoryCircular) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry.previewPayload()
}

#Preview("待看 锁屏矩形", as: .accessoryRectangular) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry.previewPayload()
}

#Preview("待看 写入中", as: .systemMedium) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry.previewPayload(
        pendingEpisodes: [WidgetPendingEpisode(subjectId: 400602, episodeId: 120001)]
    )
}

#Preview("待看 同步失败", as: .systemMedium) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry.previewPayload(
        failures: [
            400602: WidgetWriteFailure(
                subjectId: 400602,
                episodeId: 120001,
                kind: .network,
                recordedAtMillis: 1_764_590_400_000
            ),
        ]
    )
}

#Preview("待看 登录过期", as: .systemMedium) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry.previewPayload(
        failures: [
            400602: WidgetWriteFailure(
                subjectId: 400602,
                episodeId: 120001,
                kind: .authExpired,
                recordedAtMillis: 1_764_590_400_000
            ),
        ]
    )
}

#Preview("待看 已追平", as: .systemMedium) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry.previewPayload(
        itemsOverride: [],
        remainingOverride: 0,
        watchedTodayCount: 3,
        hasAnyDoingSubjects: true,
        caughtUpNext: WidgetAiringPreview(
            subjectId: 400602,
            title: "葬送的芙莉莲",
            airAtMillis: 1_764_601_200_000,
            timeLabel: "23:00",
            episodeLabel: "第 13 集",
            isNsfw: false,
            routeURL: WidgetShared.openAppURLString
        )
    )
}

#Preview("待看 空态", as: .systemMedium) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry.previewPayload(
        itemsOverride: [],
        remainingOverride: 0,
        watchedTodayCount: nil,
        hasAnyDoingSubjects: false,
        caughtUpNext: nil
    )
}

#Preview("待看 未登录", as: .systemMedium) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry(
        date: ToWatchEntry.previewNow,
        state: .signedOut(accent: .defaultCobalt, loginURL: ToWatchEntry.fallbackLoginURL),
        isPlaceholder: false
    )
}

#Preview("待看 读盘失败", as: .systemMedium) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry(
        date: ToWatchEntry.previewNow,
        state: .unreadable(accent: .defaultCobalt, openURL: ToWatchEntry.fallbackOpenURL),
        isPlaceholder: false
    )
}

#Preview("待看 占位态", as: .systemMedium) {
    ToWatchWidget()
} timeline: {
    ToWatchEntry.placeholder(now: ToWatchEntry.previewNow, redacted: true)
}
#endif
