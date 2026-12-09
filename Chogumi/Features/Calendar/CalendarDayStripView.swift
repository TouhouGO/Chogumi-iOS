import ChogumiModel
import ChogumiUI
import SwiftUI

private enum CalendarDayStripMetrics {
    static let outerCornerRadius: CGFloat = ChogumiRadius.md
    static let containerInnerPadding: CGFloat = 3
    static let activeCellCornerRadius: CGFloat = ChogumiRadius.concentric(
        outer: outerCornerRadius,
        padding: containerInnerPadding
    )
    static let cellSpacing: CGFloat = ChogumiSpacing.xxs
    static let cellVerticalPadding: CGFloat = 5
    static let cellTextSpacing: CGFloat = 2
    static let accentBarHeight: CGFloat = 2.5
    static let inactiveAccentBarWidth: CGFloat = 14
    static let selectedAccentBarWidth: CGFloat = 24
    static let inactiveAccentBarOpacity: Double = 0.45
    static let todayAccentBarOpacity: Double = 0.85
    static let activePillShadowRadius: CGFloat = 4
    static let activePillShadowY: CGFloat = 1
    static let activePillShadowOpacity: Double = 0.08
    static let accessibilityMinCellWidth: CGFloat = 60
    static let activePillMatchID = "chogumi.calendar.activeDayPill"
}

/// 每日放送顶部紧凑七日切换条（克制七日色条点缀版）：
/// - 承托面维持 Chogumi 中性表面（`surface` 底 + `elevated` 选中卡），不铺刺眼大色块；
/// - 每日底缘仅压一根 `2.5pt` `ChogumiCalendarColors.accent(for:)` 细色条承接经典七日辨识度；
/// - 选中态经 `.matchedGeometryEffect` 平滑滑动，开启 `accessibilityReduceMotion` 时退回原地淡变。
struct CalendarDayStripView: View {
    let days: [CalendarDayTabItem]
    let onSelectWeekday: @MainActor (Int) -> Void

    @Namespace private var activeDayNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var selectedWeekday: Int? {
        days.first(where: \.isSelected)?.weekday
    }

    var body: some View {
        let outerShape = ChogumiCornerShape(radius: CalendarDayStripMetrics.outerCornerRadius)
        let indicatorAnimation = ChogumiMotion.resolved(
            ChogumiMotion.indicator,
            reducedMotion: reduceMotion
        )

        Group {
            if dynamicTypeSize.isAccessibilitySize {
                accessibilityScrollableStrip
            } else {
                standardSevenColumnStrip
            }
        }
        .animation(indicatorAnimation, value: selectedWeekday)
        .padding(CalendarDayStripMetrics.containerInnerPadding)
        .background(ChogumiColors.surface, in: outerShape)
        .overlay {
            outerShape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.vertical, ChogumiSpacing.xs)
        .accessibilityElement(children: .contain)
    }

    private var standardSevenColumnStrip: some View {
        HStack(spacing: CalendarDayStripMetrics.cellSpacing) {
            ForEach(days) { item in
                dayButton(for: item, expandsEqually: true)
            }
        }
    }

    private var accessibilityScrollableStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: CalendarDayStripMetrics.cellSpacing) {
                    ForEach(days) { item in
                        dayButton(for: item, expandsEqually: false)
                            .id(item.id)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: selectedWeekday, initial: true) { _, nextSelected in
                guard let nextSelected else { return }
                let animation = ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion)
                withAnimation(animation) {
                    proxy.scrollTo(nextSelected, anchor: .center)
                }
            }
        }
    }

    private func dayButton(for item: CalendarDayTabItem, expandsEqually: Bool) -> some View {
        let activeShape = ChogumiCornerShape(radius: CalendarDayStripMetrics.activeCellCornerRadius)
        let weekdayAccent = ChogumiCalendarColors.accent(for: item.weekday)
        let weekdayInk = ChogumiCalendarColors.ink(for: item.weekday)

        return Button {
            // 指示胶囊与底色条动效仅局限于条带自身 `.animation(..., value: selectedWeekday)`，
            // 严禁将外部 `onSelectWeekday` 包进 `withAnimation` 泄漏到 `ChogumiWheelPagerStage` 槽位重排。
            onSelectWeekday(item.weekday)
        } label: {
            VStack(spacing: CalendarDayStripMetrics.cellTextSpacing) {
                Text(verbatim: CalendarPresentation.weekdayShortKanji(item.weekday))
                    .font(ChogumiTypography.badge)
                    .fontWeight(item.isSelected ? .bold : .semibold)
                    .foregroundStyle(item.isSelected ? weekdayInk : ChogumiColors.inkSecondary)
                    .lineLimit(1)

                Text(verbatim: CalendarPresentation.formatStripDayNumber(item.date))
                    .font(ChogumiTypography.badge.monospacedDigit())
                    .foregroundStyle(item.isSelected ? ChogumiColors.inkSecondary : ChogumiColors.inkTertiary)
                    .lineLimit(1)

                Capsule()
                    .fill(weekdayAccent.opacity(accentBarOpacity(for: item)))
                    .frame(
                        width: item.isSelected
                            ? CalendarDayStripMetrics.selectedAccentBarWidth
                            : CalendarDayStripMetrics.inactiveAccentBarWidth,
                        height: CalendarDayStripMetrics.accentBarHeight
                    )
                    .padding(.top, CalendarDayStripMetrics.cellTextSpacing)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, CalendarDayStripMetrics.cellVerticalPadding)
            .padding(.horizontal, expandsEqually ? 0 : ChogumiSpacing.sm)
            .frame(
                minWidth: expandsEqually ? nil : CalendarDayStripMetrics.accessibilityMinCellWidth,
                maxWidth: expandsEqually ? .infinity : nil,
                minHeight: ChogumiControlMetrics.primaryButtonMinHeight
            )
            .background {
                if item.isSelected {
                    if reduceMotion {
                        selectedPillBackground(shape: activeShape)
                    } else {
                        selectedPillBackground(shape: activeShape)
                            .matchedGeometryEffect(
                                id: CalendarDayStripMetrics.activePillMatchID,
                                in: activeDayNamespace
                            )
                    }
                }
            }
            .contentShape(activeShape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: item.accessibilityLabel))
        .accessibilityAddTraits(item.isSelected ? .isSelected : [])
    }

    private func selectedPillBackground(shape: ChogumiCornerShape) -> some View {
        shape
            .fill(ChogumiColors.elevated)
            .strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
            .shadow(
                color: Color.black.opacity(CalendarDayStripMetrics.activePillShadowOpacity),
                radius: CalendarDayStripMetrics.activePillShadowRadius,
                x: 0,
                y: CalendarDayStripMetrics.activePillShadowY
            )
    }

    private func accentBarOpacity(for item: CalendarDayTabItem) -> Double {
        if item.isSelected {
            return 1.0
        }
        if item.isToday {
            return CalendarDayStripMetrics.todayAccentBarOpacity
        }
        return CalendarDayStripMetrics.inactiveAccentBarOpacity
    }
}
