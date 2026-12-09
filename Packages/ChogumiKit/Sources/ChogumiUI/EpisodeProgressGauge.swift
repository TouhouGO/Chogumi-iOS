import Foundation
import SwiftUI

/// 六档章节进度尺工程分档：覆盖未知总集数与 1 / 2...5 / 6...16 / 17...30 / 31...100 / >100 集六档视觉形态。
public enum EpisodeGaugeTier: Sendable, Equatable, Hashable, CaseIterable {
    case unknown
    case single
    case short
    case season
    case doubleSeason
    case yearly
    case longRunning

    public static func resolve(total: Int) -> EpisodeGaugeTier {
        switch total {
        case ...0: .unknown
        case 1: .single
        case 2...5: .short
        case 6...16: .season
        case 17...30: .doubleSeason
        case 31...100: .yearly
        default: .longRunning
        }
    }
}

/// 跨页面恒定尺寸操作胶囊规格：消除集数位数变化引发的按钮宽度跳动。
public enum ActionCapsuleMetrics {
    /// 「今日」页快捷 `+ EP.X` 胶囊锁定尺寸（`74×26pt`）。
    public static let todayQuick = CGSize(width: 74, height: 26)
    /// 「进度」与搜索列表主动作胶囊及状态徽章锁定尺寸（`90×28pt`）。
    public static let progressAction = CGSize(width: 90, height: 28)
    /// 「进度」网格 `+1` 快捷按钮锁定尺寸（`42×24pt`）。
    public static let gridPlusOne = CGSize(width: 42, height: 24)
}

/// 六档自适应多尺度章节进度尺：
/// - 覆盖 1 集剧场版胶囊、2...5 集短篇块、6...16 集单季条、17...30 集双季条、31...100 集年番刻度尺与 >100 集超长篇游标双地平线；
/// - 同一档位内全部单集刻度严格等宽等距，已播未看区段以克制纵向琥珀高光与柔和环境泛光标识；
/// - 所有集数与区间数字统一走 `Text(verbatim:)` 与 `.monospacedDigit()`，杜绝千分位逗号；
/// - 向辅助功能提供单一语义进度摘要。
public struct EpisodeProgressGauge: View {
    public let watched: Int
    public let aired: Int
    public let total: Int
    public let compact: Bool

    @Environment(\.colorScheme) private var colorScheme

    public init(watched: Int, aired: Int, total: Int, compact: Bool = false) {
        self.watched = max(0, watched)
        self.aired = max(0, aired)
        self.total = total
        self.compact = compact
    }

    /// 无千分位逗号的集数进度文本（例如 `1124/1500`）。
    public nonisolated static func countText(watched: Int, total: Int) -> String {
        let safeWatched = max(0, watched)
        return total > 0 ? "\(safeWatched)/\(total)" : "\(safeWatched)"
    }

    /// 无千分位逗号的游标窗口区间文本（例如 `1121–1140`）。
    public nonisolated static func windowRangeText(start: Int, end: Int) -> String {
        "\(start)–\(end)"
    }

    /// 计算超长篇游标窗口范围（锚定在下一集 `watched + 1` 所在分段）。
    public nonisolated static func vernierWindow(watched: Int, total: Int, windowSize: Int) -> ClosedRange<Int> {
        let safeTotal = max(1, total)
        let safeWindow = max(1, windowSize)
        let anchor = min(max(1, max(0, watched) + 1), safeTotal)
        let start = ((anchor - 1) / safeWindow) * safeWindow + 1
        let end = min(safeTotal, start + safeWindow - 1)
        return start...end
    }

    /// 供 VoiceOver 朗读的进度摘要（不含中点分隔符与千分位逗号）。
    public nonisolated static func accessibilitySummary(watched: Int, aired: Int, total: Int) -> String {
        let safeWatched = max(0, watched)
        let safeAired = max(0, aired)
        if total <= 0 {
            return "已看 \(safeWatched) 集"
        }
        let backlog = max(0, min(safeAired, total) - safeWatched)
        if backlog > 0 {
            return "已看 \(countText(watched: safeWatched, total: total)) 集，还有 \(backlog) 集已播待看"
        }
        return "已看 \(countText(watched: safeWatched, total: total)) 集"
    }

    private var watchedColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.92) : Color.black.opacity(0.88)
    }

    private var trackColor: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.11)
    }

    private var backlogAmberGradient: LinearGradient {
        LinearGradient(
            colors: [ChogumiColors.gaugeBacklogTop, ChogumiColors.gaugeBacklogBottom],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var backlogGlowColor: Color {
        ChogumiColors.gaugeBacklogBottom.opacity(colorScheme == .dark ? 0.42 : 0.28)
    }

    private var backlogGlowRadius: CGFloat {
        compact ? 2.0 : 3.0
    }

    @ViewBuilder
    private func segmentBar(for ep: Int, cornerRadius: CGFloat, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if ep <= watched {
            shape
                .fill(watchedColor)
                .frame(maxWidth: .infinity)
                .frame(height: height)
        } else if ep <= aired {
            shape
                .fill(backlogAmberGradient)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .shadow(color: backlogGlowColor, radius: backlogGlowRadius, x: 0, y: 0)
        } else {
            shape
                .fill(trackColor)
                .frame(maxWidth: .infinity)
                .frame(height: height)
        }
    }

    public var body: some View {
        tierContent
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("章节进度")
            .accessibilityValue(Self.accessibilitySummary(watched: watched, aired: aired, total: total))
    }

    @ViewBuilder
    private var tierContent: some View {
        switch EpisodeGaugeTier.resolve(total: total) {
        case .unknown:
            unknownTotalGauge
        case .single:
            singleFeatureGauge
        case .short:
            shortSeriesGauge
        case .season:
            singleSeasonGauge
        case .doubleSeason:
            doubleSeasonGauge
        case .yearly:
            yearlyRulerCanvas
        case .longRunning:
            longRunningVernierGauge
        }
    }

    private var unknownTotalGauge: some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(trackColor)
                .frame(height: 3)
                .overlay(alignment: .leading) {
                    if watched > 0 {
                        Capsule()
                            .fill(watchedColor.opacity(0.65))
                            .frame(width: 28)
                    }
                }
            Text(verbatim: "\(watched) 集已看")
                .font(.system(.caption2, design: .monospaced).weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    private var singleFeatureGauge: some View {
        HStack(spacing: 8) {
            Group {
                if watched >= 1 {
                    Capsule().fill(watchedColor)
                } else if aired >= 1 {
                    Capsule()
                        .fill(ChogumiColors.gaugeBacklogBottom.opacity(0.24))
                        .overlay {
                            Capsule().strokeBorder(ChogumiColors.gaugeBacklogBottom, lineWidth: 1)
                        }
                        .shadow(color: backlogGlowColor, radius: backlogGlowRadius, x: 0, y: 0)
                } else {
                    Capsule().fill(trackColor)
                }
            }
            .frame(maxWidth: compact ? 96 : 136)
            .frame(height: 8)

            if !compact {
                Text(watched >= 1 ? "已看完" : (aired >= 1 ? "本篇待看" : "未上映"))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(aired >= 1 && watched == 0 ? ChogumiColors.gaugeBacklogBottom : .secondary)
                    .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var shortSeriesGauge: some View {
        HStack(spacing: 4) {
            ForEach(1...total, id: \.self) { ep in
                segmentBar(for: ep, cornerRadius: 2.5, height: 8)
            }
        }
        .frame(maxWidth: CGFloat(total) * 34, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var singleSeasonGauge: some View {
        HStack(spacing: compact ? 1.8 : 2.5) {
            ForEach(1...total, id: \.self) { ep in
                segmentBar(for: ep, cornerRadius: 1.5, height: 8)
            }
        }
    }

    private var doubleSeasonGauge: some View {
        HStack(spacing: compact ? 1.5 : 2) {
            ForEach(1...total, id: \.self) { ep in
                segmentBar(for: ep, cornerRadius: 1.5, height: 8)
            }
        }
    }

    public struct YearlyRulerLayout: Sendable, Equatable {
        public let tickWidth: CGFloat
        public let interGap: CGFloat
        public let extraGroupGap: CGFloat
        public let totalSpan: CGFloat

        public static func resolve(count: Int, width: CGFloat, compact: Bool) -> YearlyRulerLayout {
            guard count > 0, width.isFinite, width > 0 else {
                return YearlyRulerLayout(tickWidth: 0, interGap: 0, extraGroupGap: 0, totalSpan: 0)
            }
            let countFloat = CGFloat(count)
            let interGapCount = CGFloat(max(0, count - 1))
            let minTickWidth: CGFloat = 0.8
            let minInterGap: CGFloat = 0.6
            let preferredMaxInterGap: CGFloat = compact ? 1.3 : 1.8
            let extraGroupGap: CGFloat = 0

            let minBudget = countFloat * minTickWidth + interGapCount * minInterGap

            let tickWidth: CGFloat
            let interGap: CGFloat

            if width < minBudget, minBudget > 0 {
                let scale = width / minBudget
                tickWidth = minTickWidth * scale
                interGap = minInterGap * scale
            } else {
                let pitch = width / countFloat
                interGap = min(preferredMaxInterGap, max(minInterGap, pitch * 0.36))
                tickWidth = max(minTickWidth, (width - interGap * interGapCount) / countFloat)
            }

            let totalSpan = countFloat * tickWidth + interGapCount * interGap
            return YearlyRulerLayout(
                tickWidth: tickWidth,
                interGap: interGap,
                extraGroupGap: extraGroupGap,
                totalSpan: totalSpan
            )
        }
    }

    private var yearlyRulerCanvas: some View {
        Canvas { context, size in
            let count = total
            let layout = YearlyRulerLayout.resolve(count: count, width: size.width, compact: compact)
            guard layout.tickWidth > 0 else { return }
            let interGap = layout.interGap
            let tickWidth = layout.tickWidth
            let corner = min(0.8, tickWidth * 0.4)
            let height: CGFloat = 7.5
            let y = max(0, (size.height - height) * 0.5)

            let watchedFill = colorScheme == .dark ? Color.white.opacity(0.92) : Color.black.opacity(0.88)
            let unairedFill = (colorScheme == .dark ? Color.white : Color.black).opacity(0.14)

            var watchedPath = Path()
            var airedPath = Path()
            var unairedPath = Path()

            var x: CGFloat = 0
            for ep in 1...count {
                let rect = CGRect(x: x, y: y, width: tickWidth, height: height)
                let path = Path(roundedRect: rect, cornerRadius: corner, style: .continuous)
                if ep <= watched {
                    watchedPath.addPath(path)
                } else if ep <= aired {
                    airedPath.addPath(path)
                } else {
                    unairedPath.addPath(path)
                }
                x += tickWidth + interGap
            }

            if !unairedPath.isEmpty {
                context.fill(unairedPath, with: .color(unairedFill))
            }
            if !airedPath.isEmpty {
                var airedContext = context
                airedContext.addFilter(
                    .shadow(
                        color: backlogGlowColor,
                        radius: compact ? 1.8 : 2.5,
                        x: 0,
                        y: 0
                    )
                )
                airedContext.fill(
                    airedPath,
                    with: .linearGradient(
                        Gradient(colors: [ChogumiColors.gaugeBacklogTop, ChogumiColors.gaugeBacklogBottom]),
                        startPoint: CGPoint(x: 0, y: y),
                        endPoint: CGPoint(x: 0, y: y + height)
                    )
                )
            }
            if !watchedPath.isEmpty {
                context.fill(watchedPath, with: .color(watchedFill))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 10)
    }

    private var longRunningVernierGauge: some View {
        let windowSize = compact ? 16 : 20
        let window = Self.vernierWindow(watched: watched, total: total, windowSize: windowSize)
        let start = window.lowerBound
        let end = window.upperBound

        let watchedRatio = min(1, max(0, CGFloat(watched) / CGFloat(total)))
        let airedRatio = min(1, max(watchedRatio, CGFloat(aired) / CGFloat(total)))
        let segStartRatio = CGFloat(start - 1) / CGFloat(total)
        let segEndRatio = CGFloat(end) / CGFloat(total)

        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let watchedWidth = width * watchedRatio
                let rawAiredWidth = width * airedRatio
                let airedWidth = aired > watched
                    ? min(width, max(rawAiredWidth, watchedWidth + 3))
                    : rawAiredWidth
                let cursorWidth = max(8, width * (segEndRatio - segStartRatio))
                let cursorOffset = min(max(0, width - cursorWidth), width * segStartRatio)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(trackColor)
                        .frame(height: 2.5)
                    if aired > watched {
                        Capsule()
                            .fill(backlogAmberGradient)
                            .frame(width: airedWidth, height: 2.5)
                            .shadow(
                                color: backlogGlowColor,
                                radius: compact ? 1.8 : 2.4,
                                x: 0,
                                y: 0
                            )
                    }
                    Capsule()
                        .fill(watchedColor)
                        .frame(width: watchedWidth, height: 2.5)
                    Capsule()
                        .fill(Color.primary.opacity(0.24))
                        .overlay {
                            Capsule().strokeBorder(Color.primary.opacity(0.88), lineWidth: 1)
                        }
                        .frame(width: cursorWidth, height: 5)
                        .offset(x: cursorOffset)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 5)

            HStack(spacing: 6) {
                HStack(spacing: compact ? 1.5 : 2) {
                    ForEach(start...end, id: \.self) { ep in
                        segmentBar(for: ep, cornerRadius: 1.5, height: 7)
                    }
                }

                if !compact {
                    Text(verbatim: Self.windowRangeText(start: start, end: end))
                        .font(.system(.caption2, design: .monospaced).weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .layoutPriority(1)
                }
            }
        }
    }
}
