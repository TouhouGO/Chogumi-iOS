import ChogumiModel
import ChogumiUI
import SwiftUI
import UIKit
import WidgetKit

/// 「继续看」可配置主屏小组件：仅支持 `systemSmall`，满版海报出血铺展并支持长按编辑指定作品。
struct ContinueWatchingWidget: Widget {
    let kind: String = WidgetShared.continueKind

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: ContinueWatchingConfigurationIntent.self,
            provider: ContinueWatchingTimelineProvider()
        ) { entry in
            ContinueWatchingWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(WidgetContinueCopy.displayName)
        .description(WidgetContinueCopy.description)
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

#if DEBUG
private extension ContinueWatchingEntry {
    static let previewNow = Date(timeIntervalSince1970: 1_764_590_400)

    static func makePreviewPosterImage() -> UIImage {
        let size = CGSize(width: 340, height: 454)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let cgContext = context.cgContext
            let colors = [
                UIColor.systemTeal.cgColor,
                UIColor.systemIndigo.cgColor,
                UIColor.systemBlue.cgColor,
            ] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0.0, 0.58, 1.0]
            ) {
                cgContext.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: size.width, y: size.height),
                    options: []
                )
            }
        }
    }

    static func previewSubject(
        title: String = "葬送的芙莉莲 第二季",
        actionState: WidgetContinueCardActionState = .idle(episodeId: 120001, episodeLabel: "第 12 集"),
        isNsfw: Bool = false,
        withPoster: Bool = true
    ) -> ContinueWatchingEntry {
        ContinueWatchingEntry(
            date: previewNow,
            resolution: .subject(
                userId: 1,
                accent: .defaultCobalt,
                homeURL: WidgetShared.openAppURLString,
                loginURL: WidgetShared.openAppLoginURLString,
                subject: WidgetContinueResolvedSubject(
                    subjectId: 400602,
                    title: title,
                    coverFile: withPoster ? "400602-preview-poster.jpg" : nil,
                    isNsfw: isNsfw,
                    routeURL: WidgetShared.openAppURLString,
                    actionState: actionState
                )
            ),
            posterImage: withPoster ? makePreviewPosterImage() : nil,
            isPlaceholder: false
        )
    }
}

#Preview("继续看 自动海报", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry.previewSubject()
}

#Preview("继续看 无封面兜底", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry.previewSubject(withPoster: false)
}

#Preview("继续看 指定作品", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry.previewSubject(
        title: "药屋少女的呢喃",
        actionState: .idle(episodeId: 120002, episodeLabel: "第 6 集")
    )
}

#Preview("继续看 写入中", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry.previewSubject(
        actionState: .pending(episodeId: 120001, episodeLabel: "第 12 集")
    )
}

#Preview("继续看 同步失败", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry.previewSubject(
        actionState: .failed(episodeId: 120001, episodeLabel: "第 12 集", kind: .network)
    )
}

#Preview("继续看 登录过期", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry.previewSubject(
        actionState: .failed(episodeId: 120001, episodeLabel: "第 12 集", kind: .authExpired)
    )
}

#Preview("继续看 已看完最后一话", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry.previewSubject(
        actionState: .completed(watchedCount: 12, totalCount: 12)
    )
}

#Preview("继续看 连载待播", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry.previewSubject(
        actionState: .waiting(nextEpisodeLabel: "第 13 集")
    )
}

#Preview("继续看 已不在在看列表", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry(
        date: ContinueWatchingEntry.previewNow,
        resolution: .removedFromDoing(
            accent: .defaultCobalt,
            homeURL: WidgetShared.openAppURLString
        ),
        posterImage: nil,
        isPlaceholder: false
    )
}

#Preview("继续看 未登录", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry(
        date: ContinueWatchingEntry.previewNow,
        resolution: .signedOut(accent: .defaultCobalt),
        posterImage: nil,
        isPlaceholder: false
    )
}

#Preview("继续看 空态", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry(
        date: ContinueWatchingEntry.previewNow,
        resolution: .empty(
            accent: .defaultCobalt,
            homeURL: WidgetShared.openAppURLString
        ),
        posterImage: nil,
        isPlaceholder: false
    )
}

#Preview("继续看 已追平", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry(
        date: ContinueWatchingEntry.previewNow,
        resolution: .caughtUp(
            accent: .defaultCobalt,
            homeURL: WidgetShared.openAppURLString,
            nextPreview: WidgetAiringPreview(
                subjectId: 400602,
                title: "葬送的芙莉莲",
                airAtMillis: 1_764_601_200_000,
                timeLabel: "23:00",
                episodeLabel: "第 13 集",
                isNsfw: false,
                routeURL: WidgetShared.openAppURLString
            )
        ),
        posterImage: nil,
        isPlaceholder: false
    )
}

#Preview("继续看 读盘失败", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry(
        date: ContinueWatchingEntry.previewNow,
        resolution: .unreadable(accent: .defaultCobalt),
        posterImage: nil,
        isPlaceholder: false
    )
}

#Preview("继续看 隐私遮罩", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry.previewSubject(isNsfw: true)
}

#Preview("继续看 占位态", as: .systemSmall) {
    ContinueWatchingWidget()
} timeline: {
    ContinueWatchingEntry.placeholder(now: ContinueWatchingEntry.previewNow, redacted: true)
}
#endif
