import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

private enum CalendarSectionMetrics {
    static let dayHeaderSpineWidth: CGFloat = 3.5
    static let dayHeaderSpineHeight: CGFloat = 18
    static let todayChipHorizontalPadding: CGFloat = 6.5
    static let todayChipVerticalPadding: CGFloat = 2
    static let followingMiniCardWidth: CGFloat = 224
    static let followingMiniMetaSpacing: CGFloat = 6
    static let followingMiniThumbSize = CGSize(width: 36, height: 48)
    static let followingMiniCardPadding: CGFloat = 6
    static let followingMiniCardRadius: CGFloat = ChogumiRadius.md
    static let followingMiniThumbRadius: CGFloat = ChogumiRadius.concentric(
        outer: followingMiniCardRadius,
        padding: followingMiniCardPadding
    )
    static let pillHorizontalPadding: CGFloat = 5.5
    static let pillVerticalPadding: CGFloat = 2
    static let gridColumnsStandard = 3
    static let gridColumnsAccessibility = 2
    static let gridSpacing: CGFloat = ChogumiSpacing.xs
    static let gridTileRadius: CGFloat = ChogumiRadius.md
    static let gridTileAspectRatio: CGFloat = 3.0 / 3.9
    static let gridTileMaxPixelSize = 360
    static let nextUpcomingBorderOpacity: Double = 0.58
    static let nowDotSize: CGFloat = 5.5
    static let nowSeamHeight: CGFloat = 1.25
    static let nowBadgeBorderOpacity: Double = 0.30
    static let nowLineLeadingOpacity: Double = 0.55
    static let boardColumnWidth: CGFloat = 108
    static let boardColumnAccessibilityWidth: CGFloat = 136
    static let boardColumnSpacing: CGFloat = 6
    static let boardTileRadius: CGFloat = 10
    static let boardTileAspectRatio: CGFloat = 108.0 / 136.0
    static let boardHeaderRadius: CGFloat = 10
    static let boardHeaderTopBarHeight: CGFloat = 3.5
    static let boardHeaderTodayBorderOpacity: Double = 0.48
    static let boardHeaderTodayWashOpacity: Double = 0.10
    static let skeletonGridCount = 9
    static let skeletonFollowingCount = 3
}

// MARK: - 单日高密度海报舞台（克制抬头 + 紧凑「我在追」横轨 + 3 列海报墙 + 实时「现在」细线）

/// 每日放送单日高密度内容流：
/// - 单行紧凑星期抬头（`3.5pt` 七日竖线 + `星期四 THU` + `MM/dd N 部 04:00 切日`）；
/// - 单排 `60pt` 紧凑横滑「我在追」迷你卡条（仅当有在追且未开「只看在追」时展示）；
/// - 3 列全幅暗幕海报墙（复用 `ChogumiScrimPosterTile` + `SubjectPoster` + `ChogumiCoverBadgeOverlay` + `subjectCollectionContextMenu`）；
/// - 今日在已播与待播之间插入克制七日色实时「现在 HH:mm」细光带分界线。
struct CalendarSectionsView: View {
    let presentation: CalendarDayPresentation
    let onlyFollowing: Bool
    let coverQuality: CoverQuality
    let features: AppFeatures
    let markOrigin: MarkOrigin
    let container: AppContainer
    let collectionTypeProvider: (Int, CollectionType?) -> CollectionType?
    let hasPendingMarkProvider: (Int) -> Bool
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditSubject: @MainActor (SubjectBo) -> Void
    let onClearOnlyFollowing: @MainActor () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var gridColumns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize
            ? CalendarSectionMetrics.gridColumnsAccessibility
            : CalendarSectionMetrics.gridColumnsStandard
        return Array(
            repeating: GridItem(.flexible(), spacing: CalendarSectionMetrics.gridSpacing, alignment: .top),
            count: count
        )
    }

    var body: some View {
        let partition = CalendarPresentation.partitionDayForGrid(
            presentation,
            onlyFollowing: onlyFollowing
        )

        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            CalendarDayHeaderRow(
                weekday: presentation.weekday,
                date: presentation.date,
                isToday: presentation.isToday,
                visibleCount: partition.totalVisibleCount
            )

            if !onlyFollowing && !presentation.following.isEmpty {
                CalendarFollowingCompactRailView(
                    weekday: presentation.weekday,
                    items: presentation.following,
                    countText: presentation.followingCountText,
                    coverQuality: coverQuality,
                    markOrigin: markOrigin,
                    container: container,
                    collectionTypeProvider: collectionTypeProvider,
                    hasPendingMarkProvider: hasPendingMarkProvider,
                    onOpenSubject: onOpenSubject,
                    onEditSubject: onEditSubject
                )
            }

            if partition.isEmpty {
                if onlyFollowing {
                    CalendarFilteredFollowingEmptyView(onShowAll: onClearOnlyFollowing)
                }
            } else {
                if !partition.aired.isEmpty {
                    posterGrid(for: partition.aired)
                }

                if let nowIndicator = partition.nowIndicator {
                    CalendarNowSeamView(
                        weekday: presentation.weekday,
                        label: nowIndicator.label
                    )
                }

                if !partition.upcoming.isEmpty {
                    posterGrid(for: partition.upcoming)
                }

                if !partition.unknown.isEmpty {
                    if !partition.aired.isEmpty || !partition.upcoming.isEmpty {
                        CalendarUnknownSectionDivider(count: partition.unknown.count)
                    }
                    posterGrid(for: partition.unknown)
                }
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.top, ChogumiSpacing.xs)
        .padding(.bottom, ChogumiSpacing.xxl)
    }

    private func posterGrid(for cards: [CalendarTimelineCardPresentation]) -> some View {
        LazyVGrid(
            columns: gridColumns,
            alignment: .leading,
            spacing: CalendarSectionMetrics.gridSpacing
        ) {
            ForEach(cards) { card in
                CalendarPosterTileButton(
                    card: card,
                    weekday: presentation.weekday,
                    isToday: presentation.isToday,
                    coverQuality: coverQuality,
                    features: features,
                    currentCollectionType: collectionTypeProvider(card.subject.id, card.currentCollectionType),
                    hasPendingMark: hasPendingMarkProvider(card.subject.id),
                    markOrigin: markOrigin,
                    container: container,
                    tileCornerRadius: CalendarSectionMetrics.gridTileRadius,
                    tileAspectRatio: CalendarSectionMetrics.gridTileAspectRatio,
                    showsCompactFooter: true,
                    onOpenSubject: onOpenSubject,
                    onEditSubject: onEditSubject
                )
            }
        }
    }
}

// MARK: - 单行克制星期抬头（3.5pt 七日竖线 + 零中点元信息）

private struct CalendarDayHeaderRow: View {
    let weekday: Int
    let date: BangumiSite.CalendarDay
    let isToday: Bool
    let visibleCount: Int

    var body: some View {
        let accent = ChogumiCalendarColors.accent(for: weekday)
        let ink = ChogumiCalendarColors.ink(for: weekday)
        let softFill = ChogumiCalendarColors.softFill(for: weekday)

        HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                Capsule()
                    .fill(accent)
                    .frame(
                        width: CalendarSectionMetrics.dayHeaderSpineWidth,
                        height: CalendarSectionMetrics.dayHeaderSpineHeight
                    )
                    .accessibilityHidden(true)

                Text(verbatim: CalendarPresentation.weekdayFullLabel(weekday))
                    .font(ChogumiTypography.sectionTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)

                Text(verbatim: CalendarPresentation.weekdayEnglishCode(weekday))
                    .font(ChogumiTypography.badge.monospaced())
                    .fontWeight(.bold)
                    .foregroundStyle(ink)
                    .lineLimit(1)

                if isToday {
                    Text(verbatim: "今日")
                        .font(ChogumiTypography.badge)
                        .fontWeight(.semibold)
                        .foregroundStyle(ink)
                        .padding(.horizontal, CalendarSectionMetrics.todayChipHorizontalPadding)
                        .padding(.vertical, CalendarSectionMetrics.todayChipVerticalPadding)
                        .background(softFill, in: ChogumiCornerShape(radius: ChogumiRadius.xs))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: ChogumiSpacing.xs)

            MetaText(
                [
                    CalendarPresentation.formatStripMonthDay(date),
                    "\(String(visibleCount)) 部",
                    CalendarPresentation.rolloverCaption,
                ],
                font: ChogumiTypography.badge.monospacedDigit(),
                color: ChogumiColors.inkTertiary
            )
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, ChogumiSpacing.xxs)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 紧凑单排「我在追」横滑迷你卡条

private struct CalendarFollowingCompactRailView: View {
    let weekday: Int
    let items: [CalendarFollowingItemPresentation]
    let countText: String
    let coverQuality: CoverQuality
    let markOrigin: MarkOrigin
    let container: AppContainer
    let collectionTypeProvider: (Int, CollectionType?) -> CollectionType?
    let hasPendingMarkProvider: (Int) -> Bool
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditSubject: @MainActor (SubjectBo) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                Text(verbatim: "我在追")
                    .font(ChogumiTypography.badge)
                    .fontWeight(.semibold)
                    .foregroundStyle(ChogumiColors.inkSecondary)

                Spacer(minLength: 0)

                Text(verbatim: countText)
                    .font(ChogumiTypography.badge.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkTertiary)
            }
            .padding(.horizontal, 2)

            ScrollView(.horizontal) {
                LazyHStack(spacing: ChogumiSpacing.xs) {
                    ForEach(items) { item in
                        CalendarFollowingMiniCard(
                            weekday: weekday,
                            item: item,
                            coverQuality: coverQuality,
                            currentCollectionType: collectionTypeProvider(item.subject.id, item.currentCollectionType),
                            hasPendingMark: hasPendingMarkProvider(item.subject.id),
                            markOrigin: markOrigin,
                            container: container,
                            onOpenSubject: onOpenSubject,
                            onEditSubject: onEditSubject
                        )
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .padding(.horizontal, -ChogumiSpacing.md)
        }
        .padding(.bottom, ChogumiSpacing.xxs)
    }
}

private struct CalendarFollowingMiniCard: View {
    let weekday: Int
    let item: CalendarFollowingItemPresentation
    let coverQuality: CoverQuality
    let currentCollectionType: CollectionType?
    let hasPendingMark: Bool
    let markOrigin: MarkOrigin
    let container: AppContainer
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditSubject: @MainActor (SubjectBo) -> Void

    var body: some View {
        let cardShape = ChogumiCornerShape(radius: CalendarSectionMetrics.followingMiniCardRadius)

        Button(action: openSubject) {
            HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                SubjectPoster(
                    rawURL: item.subject.coverURL,
                    quality: coverQuality,
                    cornerRadius: CalendarSectionMetrics.followingMiniThumbRadius,
                    maxPixelSize: 180
                )
                .frame(
                    width: CalendarSectionMetrics.followingMiniThumbSize.width,
                    height: CalendarSectionMetrics.followingMiniThumbSize.height
                )

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: item.title)
                        .font(ChogumiTypography.badge)
                        .fontWeight(.semibold)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    HStack(alignment: .center, spacing: CalendarSectionMetrics.followingMiniMetaSpacing) {
                        CalendarFollowingStatusPill(kind: item.pill, weekday: weekday)

                        Text(verbatim: item.timeText)
                            .font(ChogumiTypography.badge.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        if let progressPart = CalendarPresentation.compactFollowingProgressText(item.metaParts.first) {
                            Text(verbatim: progressPart)
                                .font(ChogumiTypography.badge.monospacedDigit())
                                .foregroundStyle(ChogumiColors.inkTertiary)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(CalendarSectionMetrics.followingMiniCardPadding)
            .frame(width: CalendarSectionMetrics.followingMiniCardWidth, alignment: .leading)
            .background {
                cardShape
                    .fill(ChogumiColors.elevated)
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
            .contentShape(cardShape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: item.accessibilitySummary))
        .subjectCollectionContextMenu(
            subjectId: item.subject.id,
            subjectType: item.subject.type,
            currentCollectionType: currentCollectionType,
            hasPendingMark: hasPendingMark,
            origin: markOrigin,
            cornerRadius: CalendarSectionMetrics.followingMiniCardRadius,
            container: container,
            onOpenDetail: openSubject,
            onEditCollection: {
                onEditSubject(item.subject)
            }
        )
    }

    private func openSubject() {
        SubjectCoverHintCache.shared.record(
            subjectId: item.subject.id,
            coverURL: item.subject.coverURL,
            displayName: item.title
        )
        onOpenSubject(item.subject.id)
    }
}

private struct CalendarFollowingStatusPill: View {
    let kind: CalendarFollowingPillKind
    let weekday: Int

    private var foregroundColor: Color {
        switch kind {
        case .airedToWatch:
            ChogumiColors.warning
        case .airingTonight, .upcoming:
            ChogumiCalendarColors.ink(for: weekday)
        case .caughtUp:
            ChogumiColors.positive
        }
    }

    private var backgroundColor: Color {
        switch kind {
        case .airedToWatch:
            ChogumiColors.warningSoft
        case .airingTonight, .upcoming:
            ChogumiCalendarColors.softFill(for: weekday)
        case .caughtUp:
            ChogumiColors.positiveSoft
        }
    }

    var body: some View {
        Text(verbatim: kind.displayLabel)
            .font(ChogumiTypography.badge)
            .fontWeight(.semibold)
            .foregroundStyle(foregroundColor)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, CalendarSectionMetrics.pillHorizontalPadding)
            .padding(.vertical, CalendarSectionMetrics.pillVerticalPadding)
            .background(backgroundColor, in: ChogumiCornerShape(radius: ChogumiRadius.xs))
    }
}

// MARK: - 实时「现在 HH:mm」细光带与未知时刻分隔线

private struct CalendarNowSeamView: View {
    let weekday: Int
    let label: String

    var body: some View {
        let accent = ChogumiCalendarColors.accent(for: weekday)
        let ink = ChogumiCalendarColors.ink(for: weekday)
        let softFill = ChogumiCalendarColors.softFill(for: weekday)

        HStack(spacing: ChogumiSpacing.xs) {
            HStack(spacing: ChogumiSpacing.xxs) {
                Circle()
                    .fill(accent)
                    .frame(
                        width: CalendarSectionMetrics.nowDotSize,
                        height: CalendarSectionMetrics.nowDotSize
                    )
                    .accessibilityHidden(true)

                Text(verbatim: label)
                    .font(ChogumiTypography.numericBadge)
                    .foregroundStyle(ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, ChogumiSpacing.xs)
            .padding(.vertical, CalendarSectionMetrics.todayChipVerticalPadding)
            .background(softFill, in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(
                        accent.opacity(CalendarSectionMetrics.nowBadgeBorderOpacity),
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
            .fixedSize(horizontal: true, vertical: false)

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [
                            accent.opacity(CalendarSectionMetrics.nowLineLeadingOpacity),
                            ChogumiColors.strokeSubtle,
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: CalendarSectionMetrics.nowSeamHeight)
                .clipShape(.capsule)
                .accessibilityHidden(true)
        }
        .padding(.vertical, ChogumiSpacing.xxs)
        .accessibilityElement(children: .combine)
    }
}

private struct CalendarUnknownSectionDivider: View {
    let count: Int

    var body: some View {
        HStack(spacing: ChogumiSpacing.xs) {
            Text(verbatim: "时刻待定")
                .font(ChogumiTypography.badge)
                .fontWeight(.semibold)
                .foregroundStyle(ChogumiColors.inkTertiary)

            Text(verbatim: "\(String(count)) 部")
                .font(ChogumiTypography.badge.monospacedDigit())
                .foregroundStyle(ChogumiColors.inkTertiary)

            Rectangle()
                .fill(ChogumiColors.strokeSubtle)
                .frame(height: ChogumiControlMetrics.strokeHairlineWidth)
                .accessibilityHidden(true)
        }
        .padding(.top, ChogumiSpacing.xs)
    }
}

private struct CalendarFilteredFollowingEmptyView: View {
    let onShowAll: @MainActor () -> Void

    var body: some View {
        VStack(spacing: ChogumiSpacing.sm) {
            Text(verbatim: "当日暂无在追作品")
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkSecondary)

            ChogumiSecondaryButton("查看全部放送", systemImage: "calendar", variant: .surfacePill, action: onShowAll)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, ChogumiSpacing.xxxl)
    }
}

// MARK: - 共享暗幕海报瓦片按钮（直接复用 ChogumiScrimPosterTile 与 subjectCollectionContextMenu）

private struct CalendarPosterTileButton: View {
    let card: CalendarTimelineCardPresentation
    let weekday: Int
    let isToday: Bool
    let coverQuality: CoverQuality
    let features: AppFeatures
    let currentCollectionType: CollectionType?
    let hasPendingMark: Bool
    let markOrigin: MarkOrigin
    let container: AppContainer
    let tileCornerRadius: CGFloat
    let tileAspectRatio: CGFloat
    let showsCompactFooter: Bool
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditSubject: @MainActor (SubjectBo) -> Void

    var body: some View {
        let isNextUpcoming = isToday && card.timeTone == .nextUpcoming
        let dayAccent = ChogumiCalendarColors.accent(for: weekday)
        let compactWatchers = showsCompactFooter
            ? CalendarPresentation.formatCompactWatchers(card.watchers)
            : nil

        Button(action: openSubject) {
            ChogumiScrimPosterTile(
                rawCoverURL: card.subject.coverURL,
                quality: coverQuality,
                cornerRadius: tileCornerRadius,
                aspectRatio: tileAspectRatio,
                maxPixelSize: CalendarSectionMetrics.gridTileMaxPixelSize,
                topLeadingText: card.timeText,
                topLeadingDotColor: isNextUpcoming ? dayAccent : nil,
                topLeadingBorderColor: isNextUpcoming ? dayAccent : nil,
                collectionType: currentCollectionType,
                subjectType: card.subject.type,
                hasPendingMark: hasPendingMark,
                title: card.title,
                titleLineLimit: 2,
                subtitle: compactWatchers,
                ratingScore: card.subject.ratingScore,
                ratingRank: card.subject.ratingRank,
                showsBottomScore: showsCompactFooter,
                features: features,
                highlightBorderColor: isNextUpcoming
                    ? dayAccent.opacity(CalendarSectionMetrics.nextUpcomingBorderOpacity)
                    : nil,
                contentPadding: showsCompactFooter ? ChogumiSpacing.xs : 6
            )
            .contentShape(ChogumiCornerShape(radius: tileCornerRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: card.accessibilitySummary))
        .chogumiCardZoomSource(
            target: .subject(id: card.subject.id),
            surface: showsCompactFooter
                ? "calendar.dayGrid.\(weekday)"
                : "calendar.weekBoard.\(weekday)",
            cornerRadius: tileCornerRadius
        )
        .subjectCollectionContextMenu(
            subjectId: card.subject.id,
            subjectType: card.subject.type,
            currentCollectionType: currentCollectionType,
            hasPendingMark: hasPendingMark,
            origin: markOrigin,
            cornerRadius: tileCornerRadius,
            container: container,
            onOpenDetail: openSubject,
            onEditCollection: {
                onEditSubject(card.subject)
            }
        )
    }

    private func openSubject() {
        SubjectCoverHintCache.shared.record(
            subjectId: card.subject.id,
            coverURL: card.subject.coverURL,
            displayName: card.title
        )
        onOpenSubject(card.subject.id)
    }
}

// MARK: - 七日多列横向排期表（克制顶色条进化版）

/// 七日多列横向排期表：
/// - 保留图 3 经典七列并排排期结构，克制收口为每列顶缘 `3.5pt` 七日色条 + 中性抬升列头；
/// - 轻点任一星期列头立刻切入该日 3 列单日海报墙；
/// - 全部海报复用 `ChogumiScrimPosterTile` 与 `.subjectCollectionContextMenu(...)`。
struct CalendarWeekBoardView: View {
    let columns: [CalendarWeekColumnPresentation]
    let selectedWeekday: Int
    let isVisible: Bool
    let onlyFollowing: Bool
    let coverQuality: CoverQuality
    let features: AppFeatures
    let markOrigin: MarkOrigin
    let container: AppContainer
    let collectionTypeProvider: (Int, CollectionType?) -> CollectionType?
    let hasPendingMarkProvider: (Int) -> Bool
    let onSelectWeekday: @MainActor (Int) -> Void
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditSubject: @MainActor (SubjectBo) -> Void
    let onClearOnlyFollowing: @MainActor () -> Void

    @State private var horizontalScrollPosition: ScrollPosition
    @State private var suppressedHiddenSyncWeekday: Int?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(
        columns: [CalendarWeekColumnPresentation],
        selectedWeekday: Int,
        isVisible: Bool = true,
        onlyFollowing: Bool,
        coverQuality: CoverQuality,
        features: AppFeatures,
        markOrigin: MarkOrigin,
        container: AppContainer,
        collectionTypeProvider: @escaping (Int, CollectionType?) -> CollectionType?,
        hasPendingMarkProvider: @escaping (Int) -> Bool,
        onSelectWeekday: @escaping @MainActor (Int) -> Void,
        onOpenSubject: @escaping @MainActor (Int) -> Void,
        onEditSubject: @escaping @MainActor (SubjectBo) -> Void,
        onClearOnlyFollowing: @escaping @MainActor () -> Void
    ) {
        self.columns = columns
        self.selectedWeekday = selectedWeekday
        self.isVisible = isVisible
        self.onlyFollowing = onlyFollowing
        self.coverQuality = coverQuality
        self.features = features
        self.markOrigin = markOrigin
        self.container = container
        self.collectionTypeProvider = collectionTypeProvider
        self.hasPendingMarkProvider = hasPendingMarkProvider
        self.onSelectWeekday = onSelectWeekday
        self.onOpenSubject = onOpenSubject
        self.onEditSubject = onEditSubject
        self.onClearOnlyFollowing = onClearOnlyFollowing
        self._horizontalScrollPosition = State(
            initialValue: ScrollPosition(id: selectedWeekday, anchor: .center)
        )
    }

    private var columnWidth: CGFloat {
        dynamicTypeSize.isAccessibilitySize
            ? CalendarSectionMetrics.boardColumnAccessibilityWidth
            : CalendarSectionMetrics.boardColumnWidth
    }

    var body: some View {
        if onlyFollowing && columns.allSatisfy(\.entries.isEmpty) {
            VStack(spacing: ChogumiSpacing.sm) {
                Text(verbatim: "本周暂无在追放送")
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkSecondary)

                ChogumiSecondaryButton("查看全部放送", systemImage: "calendar", variant: .surfacePill, action: onClearOnlyFollowing)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, ChogumiSpacing.xxxl)
        } else {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: CalendarSectionMetrics.boardColumnSpacing) {
                    ForEach(columns) { column in
                        CalendarWeekBoardColumnView(
                            column: column,
                            columnWidth: columnWidth,
                            coverQuality: coverQuality,
                            features: features,
                            markOrigin: markOrigin,
                            container: container,
                            collectionTypeProvider: collectionTypeProvider,
                            hasPendingMarkProvider: hasPendingMarkProvider,
                            onSelectWeekday: { weekday in
                                suppressedHiddenSyncWeekday = weekday
                                onSelectWeekday(weekday)
                            },
                            onOpenSubject: onOpenSubject,
                            onEditSubject: onEditSubject
                        )
                        .id(column.weekday)
                    }
                }
                .padding(.horizontal, ChogumiSpacing.sm)
                .padding(.top, ChogumiSpacing.xs)
                .padding(.bottom, ChogumiSpacing.xxl)
                .scrollTargetLayout()
            }
            .scrollPosition($horizontalScrollPosition)
            .fixedSize(horizontal: false, vertical: true)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .onChange(of: selectedWeekday) { _, nextWeekday in
                if suppressedHiddenSyncWeekday == nextWeekday {
                    suppressedHiddenSyncWeekday = nil
                    return
                }
                suppressedHiddenSyncWeekday = nil
                guard !isVisible else { return }
                syncHorizontalScrollWithoutAnimation(to: nextWeekday)
            }
            .onChange(of: isVisible) { _, nextVisible in
                guard nextVisible else { return }
                syncHorizontalScrollWithoutAnimation(to: selectedWeekday)
            }
        }
    }

    private func syncHorizontalScrollWithoutAnimation(to weekday: Int) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            horizontalScrollPosition.scrollTo(id: weekday, anchor: .center)
        }
    }
}

private struct CalendarWeekBoardColumnView: View {
    let column: CalendarWeekColumnPresentation
    let columnWidth: CGFloat
    let coverQuality: CoverQuality
    let features: AppFeatures
    let markOrigin: MarkOrigin
    let container: AppContainer
    let collectionTypeProvider: (Int, CollectionType?) -> CollectionType?
    let hasPendingMarkProvider: (Int) -> Bool
    let onSelectWeekday: @MainActor (Int) -> Void
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditSubject: @MainActor (SubjectBo) -> Void

    var body: some View {
        let headerShape = ChogumiCornerShape(radius: CalendarSectionMetrics.boardHeaderRadius)
        let accent = ChogumiCalendarColors.accent(for: column.weekday)
        let ink = ChogumiCalendarColors.ink(for: column.weekday)

        VStack(alignment: .leading, spacing: CalendarSectionMetrics.boardColumnSpacing) {
            Button {
                onSelectWeekday(column.weekday)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: column.fullLabel)
                            .font(ChogumiTypography.badge)
                            .fontWeight(.bold)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 0)

                        Text(verbatim: column.englishCode)
                            .font(ChogumiTypography.badge.monospaced())
                            .fontWeight(.bold)
                            .foregroundStyle(ink)
                            .lineLimit(1)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: column.isToday ? "今日" : column.dateText)
                            .font(ChogumiTypography.badge.monospacedDigit())
                            .fontWeight(column.isToday ? .semibold : .regular)
                            .foregroundStyle(column.isToday ? ink : ChogumiColors.inkTertiary)
                            .lineLimit(1)

                        Spacer(minLength: 0)

                        Text(verbatim: column.countText)
                            .font(ChogumiTypography.badge.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .lineLimit(1)
                    }
                }
                .padding(.top, ChogumiSpacing.xs + CalendarSectionMetrics.boardHeaderTopBarHeight)
                .padding(.bottom, 6)
                .padding(.horizontal, ChogumiSpacing.xs)
                .frame(width: columnWidth, alignment: .leading)
                .background {
                    ZStack(alignment: .top) {
                        headerShape.fill(ChogumiColors.elevated)

                        if column.isToday {
                            headerShape.fill(
                                LinearGradient(
                                    colors: [
                                        accent.opacity(CalendarSectionMetrics.boardHeaderTodayWashOpacity),
                                        .clear,
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }

                        Rectangle()
                            .fill(accent)
                            .frame(height: CalendarSectionMetrics.boardHeaderTopBarHeight)
                    }
                    .clipShape(headerShape)
                }
                .overlay {
                    headerShape.strokeBorder(
                        column.isToday
                            ? accent.opacity(CalendarSectionMetrics.boardHeaderTodayBorderOpacity)
                            : ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
                }
                .contentShape(headerShape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                Text(verbatim: "\(column.fullLabel)，\(column.isToday ? "今日，" : "")\(column.countText)，点击查看单日海报墙")
            )

            if column.entries.isEmpty {
                Text(verbatim: "暂无")
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .frame(width: columnWidth, height: 84)
                    .background(
                        ChogumiColors.surface,
                        in: ChogumiCornerShape(radius: CalendarSectionMetrics.boardTileRadius)
                    )
            } else {
                let tileHeight = (columnWidth / CalendarSectionMetrics.boardTileAspectRatio).rounded()
                ForEach(column.entries) { card in
                    CalendarPosterTileButton(
                        card: card,
                        weekday: column.weekday,
                        isToday: column.isToday,
                        coverQuality: coverQuality,
                        features: features,
                        currentCollectionType: collectionTypeProvider(card.subject.id, card.currentCollectionType),
                        hasPendingMark: hasPendingMarkProvider(card.subject.id),
                        markOrigin: markOrigin,
                        container: container,
                        tileCornerRadius: CalendarSectionMetrics.boardTileRadius,
                        tileAspectRatio: CalendarSectionMetrics.boardTileAspectRatio,
                        showsCompactFooter: false,
                        onOpenSubject: onOpenSubject,
                        onEditSubject: onEditSubject
                    )
                    .frame(width: columnWidth, height: tileHeight)
                }
            }
        }
        .frame(width: columnWidth, alignment: .top)
    }
}

// MARK: - 同结构骨架占位（对齐单行抬头 + 紧凑在追条 + 3 列海报墙）

struct CalendarSkeletonView: View {
    private static let columns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: CalendarSectionMetrics.gridSpacing, alignment: .top),
        count: CalendarSectionMetrics.gridColumnsStandard
    )

    var body: some View {
        let tileShape = ChogumiCornerShape(radius: CalendarSectionMetrics.gridTileRadius)
        let miniShape = ChogumiCornerShape(radius: CalendarSectionMetrics.followingMiniCardRadius)

        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            HStack {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(
                        width: ChogumiControlMetrics.skeletonHeadingWidth,
                        height: ChogumiControlMetrics.skeletonHeadingHeight
                    )
                Spacer(minLength: 0)
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(width: 96, height: ChogumiSpacing.sm)
            }

            ScrollView(.horizontal) {
                HStack(spacing: CalendarSectionMetrics.gridSpacing) {
                    ForEach(0..<CalendarSectionMetrics.skeletonFollowingCount, id: \.self) { _ in
                        miniShape
                            .fill(ChogumiColors.skeletonFill)
                            .frame(width: CalendarSectionMetrics.followingMiniCardWidth, height: 60)
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
            .padding(.horizontal, -ChogumiSpacing.md)

            LazyVGrid(columns: Self.columns, spacing: CalendarSectionMetrics.gridSpacing) {
                ForEach(0..<CalendarSectionMetrics.skeletonGridCount, id: \.self) { _ in
                    tileShape
                        .fill(ChogumiColors.skeletonFill)
                        .aspectRatio(CalendarSectionMetrics.gridTileAspectRatio, contentMode: .fit)
                }
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.top, ChogumiSpacing.xs)
        .padding(.bottom, ChogumiSpacing.xxl)
        .accessibilityHidden(true)
    }
}
