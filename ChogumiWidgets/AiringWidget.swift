import ChogumiModel
import ChogumiUI
import SwiftUI
import WidgetKit

/// 「放送」小组件声明：支持主屏三尺寸与锁屏圆形、矩形、内联共六种家族。
struct AiringWidget: Widget {
    let kind: String = WidgetShared.airingKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AiringTimelineProvider()) { entry in
            AiringWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(WidgetAiringCopy.displayName)
        .description(WidgetAiringCopy.description)
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
        ])
    }
}

#if DEBUG
private extension AiringEntry {
    static func previewPayload(
        isSignedIn: Bool = true,
        emptyToday: Bool = false,
        allAired: Bool = false
    ) -> AiringEntry {
        let nowMillis = allAired
            ? WidgetAiringPlaceholderFixtures.defaultAllAiredPreviewNowMillis
            : WidgetAiringPlaceholderFixtures.defaultPreviewNowMillis
        let now = Date(timeIntervalSince1970: Double(nowMillis) / 1000.0)
        let snapshot = WidgetAiringPlaceholderFixtures.snapshot(
            nowMillis: nowMillis,
            isSignedIn: isSignedIn,
            emptyToday: emptyToday,
            allAired: allAired
        )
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
                    calendarURL: fallbackOpenURL,
                    projection: projection
                )
            ),
            isPlaceholder: false
        )
    }

    static func previewUnreadable() -> AiringEntry {
        let now = Date(timeIntervalSince1970: Double(WidgetAiringPlaceholderFixtures.defaultPreviewNowMillis) / 1000.0)
        return AiringEntry(
            date: now,
            state: .unreadable(accent: .defaultCobalt, openURL: fallbackOpenURL),
            isPlaceholder: false
        )
    }
}

#Preview("放送 小尺寸", as: .systemSmall) {
    AiringWidget()
} timeline: {
    AiringEntry.previewPayload()
}

#Preview("放送 中尺寸", as: .systemMedium) {
    AiringWidget()
} timeline: {
    AiringEntry.previewPayload()
}

#Preview("放送 大尺寸", as: .systemLarge) {
    AiringWidget()
} timeline: {
    AiringEntry.previewPayload()
}

#Preview("放送 锁屏圆形", as: .accessoryCircular) {
    AiringWidget()
} timeline: {
    AiringEntry.previewPayload()
}

#Preview("放送 锁屏矩形", as: .accessoryRectangular) {
    AiringWidget()
} timeline: {
    AiringEntry.previewPayload()
}

#Preview("放送 锁屏内联", as: .accessoryInline) {
    AiringWidget()
} timeline: {
    AiringEntry.previewPayload()
}

#Preview("放送 未登录 中尺寸", as: .systemMedium) {
    AiringWidget()
} timeline: {
    AiringEntry.previewPayload(isSignedIn: false)
}

#Preview("放送 未登录 大尺寸", as: .systemLarge) {
    AiringWidget()
} timeline: {
    AiringEntry.previewPayload(isSignedIn: false)
}

#Preview("放送 今日无更新 大尺寸", as: .systemLarge) {
    AiringWidget()
} timeline: {
    AiringEntry.previewPayload(emptyToday: true)
}

#Preview("放送 全部已播 小尺寸", as: .systemSmall) {
    AiringWidget()
} timeline: {
    AiringEntry.previewPayload(allAired: true)
}

#Preview("放送 全部已播 中尺寸", as: .systemMedium) {
    AiringWidget()
} timeline: {
    AiringEntry.previewPayload(allAired: true)
}

#Preview("放送 读盘失败 中尺寸", as: .systemMedium) {
    AiringWidget()
} timeline: {
    AiringEntry.previewUnreadable()
}

#Preview("放送 占位态 中尺寸", as: .systemMedium) {
    AiringWidget()
} timeline: {
    AiringEntry.placeholder(
        now: Date(timeIntervalSince1970: Double(WidgetAiringPlaceholderFixtures.defaultPreviewNowMillis) / 1000.0),
        redacted: true
    )
}
#endif
