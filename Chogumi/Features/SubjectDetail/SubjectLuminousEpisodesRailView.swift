import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 轨道 ① 章节进度光感灯牌 / 单行本横排 / 曲目预览

struct SubjectLuminousEpisodesRailView: View {
    let subject: SubjectBo
    let episodesLoad: Load<[EpisodeBo]>
    let relationsLoad: Load<[SubjectRelationBo]>
    let watchStates: [Int: EpisodeStatus]
    var watchStatesLoaded: Bool = true
    var watchStatesFailure: Failure? = nil
    var lastCommittedEpisodeTap: CommittedEpisodeTapEvent? = nil
    var features: AppFeatures? = nil
    let today: BangumiSite.CalendarDay
    let marks: CollectionMarks
    let origin: MarkOrigin
    let container: AppContainer
    let onShortTapEpisode: @MainActor (EpisodeBo) -> Void
    let onOpenEpisodeDiscussion: @MainActor (EpisodeBo) -> Void
    let onOpenAllEpisodes: @MainActor () -> Void
    let onSelectVolumeSubject: @MainActor (Int) -> Void
    let onEditVolumeCollection: @MainActor (CollectionEditTarget) -> Void
    let onRetryEpisodes: @MainActor () -> Void
    var onRetryWatchStates: @MainActor () -> Void = {}
    let onRetryRelations: @MainActor () -> Void

    @State private var scrollPosition = ScrollPosition(idType: Int.self)
    @State private var cascadeCoordinator = EpisodeCascadeCoordinator()
    @State private var didInitialAnchorScroll = false
    @State private var activeCascadeTargetAnchorId: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var effectiveFeatures: AppFeatures {
        features ?? container.resolvedFeatures
    }

    var body: some View {
        switch subjectTypeSpec(subject.type).secondTab {
        case .episodes:
            animeOrRealLuminousRail
        case .volumes:
            bookVolumesRail
        case .tracks:
            musicTracksPreview
        case nil:
            EmptyView()
        }
    }

    // MARK: 动画 / 三次元横向光感章节磁贴

    @ViewBuilder
    private var animeOrRealLuminousRail: some View {
        switch episodesLoad {
        case .pending:
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                SubjectRailSectionHeader(title: "章节进度")
                ScrollView(.horizontal) {
                    HStack(spacing: ChogumiSpacing.sm) {
                        ForEach(0..<4, id: \.self) { _ in
                            ChogumiCornerShape(radius: ChogumiRadius.lg)
                                .fill(ChogumiColors.skeletonFill)
                                .frame(
                                    width: SubjectDetailMetrics.luminousTileWidth,
                                    height: SubjectDetailMetrics.luminousTileHeight
                                )
                        }
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.vertical, ChogumiSpacing.xs)
                }
                .scrollIndicators(.hidden)
            }
            .accessibilityHidden(true)

        case .failed(let failure):
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                SubjectRailSectionHeader(title: "章节进度")
                SectionFailureView(failure: failure, onRetry: onRetryEpisodes)
            }

        case .ready(let episodes, _):
            let rail = SubjectLuminousRailPresentation(
                episodes: episodes,
                watchStates: watchStates,
                subjectDate: subject.date,
                today: today
            )
            let specials = EpisodeTracking.specialGroups(episodes)

            if !rail.tiles.isEmpty {
                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    SubjectRailSectionHeader(
                        title: "章节进度",
                        subtitle: rail.progressSubtitle,
                        trailingTitle: rail.trailingAllTitle,
                        onTrailingTap: onOpenAllEpisodes
                    )

                    if let watchStatesFailure {
                        SectionFailureView(failure: watchStatesFailure, onRetry: onRetryWatchStates)
                    }

                    let showsDiscussion = effectiveFeatures.community

                    ScrollView(.horizontal) {
                        LazyHStack(spacing: ChogumiSpacing.sm) {
                            ForEach(rail.tiles) { tile in
                                let baseCategory = EpisodeVisualCategory(visualState: tile.visualState)
                                let effectiveCategory = cascadeCoordinator.effectiveCategory(
                                    for: tile.id,
                                    fallback: baseCategory
                                )
                                LuminousEpisodeTileCard(
                                    tile: tile,
                                    effectiveCategory: effectiveCategory,
                                    feedbackEvent: cascadeCoordinator.event(for: tile.id),
                                    showsDiscussion: showsDiscussion,
                                    onShortTap: {
                                        onShortTapEpisode(tile.episode)
                                    },
                                    onUnairedTap: {
                                        cascadeCoordinator.triggerUnairedShake(episodeId: tile.id)
                                    },
                                    onOpenDiscussion: {
                                        onOpenEpisodeDiscussion(tile.episode)
                                    }
                                )
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, ChogumiSpacing.md)
                        .padding(.vertical, ChogumiSpacing.xs)
                    }
                    .scrollPosition($scrollPosition, anchor: .center)
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                    .onAppear {
                        scrollToInitialAnchorIfNeeded(anchorId: rail.anchorEpisodeId)
                    }
                    .onChange(of: lastCommittedEpisodeTap?.id) { _, _ in
                        guard let event = lastCommittedEpisodeTap else { return }
                        handleCommittedEpisodeTap(event)
                    }
                    .onChange(of: rail.anchorEpisodeId) { _, newAnchor in
                        handleExternalAnchorChange(anchorId: newAnchor)
                    }
                    .onChange(of: watchStatesLoaded) { _, isLoaded in
                        if !isLoaded {
                            didInitialAnchorScroll = false
                            activeCascadeTargetAnchorId = nil
                            cascadeCoordinator.reset()
                        } else {
                            scrollToInitialAnchorIfNeeded(anchorId: rail.anchorEpisodeId)
                        }
                    }
                    .onChange(of: subject.id) { _, _ in
                        didInitialAnchorScroll = false
                        activeCascadeTargetAnchorId = nil
                        cascadeCoordinator.reset()
                    }
                    .onDisappear {
                        activeCascadeTargetAnchorId = nil
                        cascadeCoordinator.reset()
                    }
                }
            } else if !specials.isEmpty {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    SubjectRailSectionHeader(
                        title: "章节与特典",
                        trailingTitle: "全部章节",
                        onTrailingTap: onOpenAllEpisodes
                    )
                }
            }
        }
    }

    private func scrollToInitialAnchorIfNeeded(anchorId: Int?) {
        guard watchStatesLoaded, !didInitialAnchorScroll, let anchorId else { return }
        didInitialAnchorScroll = true
        scrollPosition.scrollTo(id: anchorId, anchor: .center)
    }

    private func handleExternalAnchorChange(anchorId: Int?) {
        guard watchStatesLoaded, let anchorId else { return }
        if activeCascadeTargetAnchorId == anchorId {
            // 本轮焦点变更由点击双色级联发起，交由 cascadeCoordinator 的 panDelay 精确节奏完成平移。
            return
        }
        if !didInitialAnchorScroll {
            didInitialAnchorScroll = true
            scrollPosition.scrollTo(id: anchorId, anchor: .center)
        } else if reduceMotion {
            scrollPosition.scrollTo(id: anchorId, anchor: .center)
        } else {
            withAnimation(ChogumiMotion.episodeRailPanForward) {
                scrollPosition.scrollTo(id: anchorId, anchor: .center)
            }
        }
    }

    private func handleCommittedEpisodeTap(_ event: CommittedEpisodeTapEvent) {
        let prevRail = SubjectLuminousRailPresentation(
            episodes: event.mainEpisodes,
            watchStates: event.previousWatchStates,
            subjectDate: subject.date,
            today: today
        )
        let previousCategories = Dictionary(
            uniqueKeysWithValues: prevRail.tiles.map { ($0.id, EpisodeVisualCategory(visualState: $0.visualState)) }
        )
        let postStates = EpisodeTracking.statesAfterWatchedUpTo(
            episodes: event.mainEpisodes,
            current: event.previousWatchStates,
            target: event.tap.target
        ) ?? watchStates
        let postNext = EpisodeTracking.nextEpisode(episodes: event.mainEpisodes, watchStates: postStates)
        let postCurrent = EpisodeTracking.currentEpisode(episodes: event.mainEpisodes, watchStates: postStates)
        let targetAnchorId = postNext?.id ?? postCurrent?.id ?? event.mainEpisodes.first?.id

        didInitialAnchorScroll = true
        activeCascadeTargetAnchorId = targetAnchorId

        cascadeCoordinator.start(
            tap: event.tap,
            previousCategories: previousCategories,
            orderedEpisodeIds: event.mainEpisodes.map(\.id),
            nextEpisodeIdAfterTap: postNext?.id,
            stepInterval: SubjectDetailMetrics.episodeRailCascadeStep,
            includeCompletionWave: false,
            holdRetractFocalUntilMelt: true,
            reducedMotion: reduceMotion
        ) { isForward in
            guard let targetAnchorId else { return }
            if reduceMotion {
                scrollPosition.scrollTo(id: targetAnchorId, anchor: .center)
            } else {
                let panAnimation = isForward
                    ? ChogumiMotion.episodeRailPanForward
                    : ChogumiMotion.episodeRailPanBackward
                withAnimation(panAnimation) {
                    scrollPosition.scrollTo(id: targetAnchorId, anchor: .center)
                }
            }
            if activeCascadeTargetAnchorId == targetAnchorId {
                activeCascadeTargetAnchorId = nil
            }
        }
    }

    // MARK: 书籍单行本 3:4 竖版海报横排

    @ViewBuilder
    private var bookVolumesRail: some View {
        switch relationsLoad {
        case .pending:
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                SubjectRailSectionHeader(title: "单行本")
                ScrollView(.horizontal) {
                    HStack(spacing: ChogumiSpacing.sm) {
                        ForEach(0..<4, id: \.self) { _ in
                            ChogumiCornerShape(radius: ChogumiRadius.md)
                                .fill(ChogumiColors.skeletonFill)
                                .aspectRatio(SubjectDetailMetrics.relationPosterAspectRatio, contentMode: .fit)
                                .frame(width: SubjectDetailMetrics.volumeCardWidth)
                        }
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                }
                .scrollIndicators(.hidden)
            }
            .accessibilityHidden(true)

        case .failed(let failure):
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                SubjectRailSectionHeader(title: "单行本")
                SectionFailureView(failure: failure, onRetry: onRetryRelations)
            }

        case .ready(let relations, _):
            let volumes = subjectVolumes(relations)
            if !volumes.isEmpty {
                let preview = Array(volumes.prefix(SubjectDetailMetrics.volumePreviewLimit))
                let features = effectiveFeatures

                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    SubjectRailSectionHeader(
                        title: "单行本",
                        trailingTitle: "全部 \(String(volumes.count)) 卷",
                        onTrailingTap: onOpenAllEpisodes
                    )

                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                            ForEach(Array(preview.enumerated()), id: \.element.id) { index, volume in
                                SubjectPosterBadgeCard(
                                    subjectId: volume.id,
                                    subjectType: volume.type,
                                    title: volume.displayName,
                                    rawCoverURL: volume.images?.posterURL,
                                    badgeText: "Vol.\(String(index + 1))",
                                    ratingScore: volume.score,
                                    cardWidth: SubjectDetailMetrics.volumeCardWidth,
                                    features: features,
                                    marks: marks,
                                    origin: origin,
                                    container: container,
                                    onTap: {
                                        SubjectCoverHintCache.shared.record(
                                            subjectId: volume.id,
                                            coverURL: volume.images?.posterURL,
                                            displayName: volume.displayName
                                        )
                                        onSelectVolumeSubject(volume.id)
                                    },
                                    onEditCollection: {
                                        onEditVolumeCollection(CollectionEditTarget(id: volume.id))
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, ChogumiSpacing.md)
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
    }

    // MARK: 音乐曲目紧凑预览

    @ViewBuilder
    private var musicTracksPreview: some View {
        switch episodesLoad {
        case .pending:
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                SubjectRailSectionHeader(title: "曲目")
                VStack(spacing: ChogumiSpacing.xs) {
                    ForEach(0..<3, id: \.self) { _ in
                        ChogumiCornerShape(radius: ChogumiRadius.sm)
                            .fill(ChogumiColors.skeletonFill)
                            .frame(height: 36)
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .accessibilityHidden(true)

        case .failed(let failure):
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                SubjectRailSectionHeader(title: "曲目")
                SectionFailureView(failure: failure, onRetry: onRetryEpisodes)
            }

        case .ready(let episodes, _):
            let discs = trackDiscs(episodes)
            let flatTracks = discs.flatMap(\.tracks)
            if !flatTracks.isEmpty {
                let preview = Array(flatTracks.prefix(SubjectDetailMetrics.tracksPreviewLimit))
                let showsDiscussion = effectiveFeatures.community
                let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    SubjectRailSectionHeader(
                        title: "曲目",
                        subtitle: "共 \(String(flatTracks.count)) 首",
                        trailingTitle: "全部曲目",
                        onTrailingTap: onOpenAllEpisodes
                    )

                    VStack(spacing: 0) {
                        ForEach(Array(preview.enumerated()), id: \.element.id) { index, track in
                            if index > 0 {
                                Divider()
                                    .overlay(ChogumiColors.strokeSubtle)
                                    .padding(.leading, ChogumiSpacing.xxl)
                            }

                            let rowLabel = HStack(spacing: ChogumiSpacing.sm) {
                                Text(verbatim: ChogumiTextFormatting.episodeBadgeText(track.sort))
                                    .font(ChogumiTypography.numericBadge)
                                    .foregroundStyle(ChogumiColors.inkTertiary)
                                    .frame(width: 24, alignment: .trailing)

                                Text(verbatim: track.displayName)
                                    .font(ChogumiTypography.body)
                                    .foregroundStyle(ChogumiColors.inkPrimary)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                if !track.duration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Text(verbatim: track.duration)
                                        .font(ChogumiTypography.numericBadge)
                                        .foregroundStyle(ChogumiColors.inkSecondary)
                                }

                                if showsDiscussion, track.comment > 0 {
                                    Text(verbatim: "+\(String(track.comment))")
                                        .font(ChogumiTypography.numericBadge)
                                        .foregroundStyle(ChogumiColors.accent)
                                }
                            }
                            .padding(.horizontal, ChogumiSpacing.md)
                            .padding(.vertical, ChogumiSpacing.sm)
                            .contentShape(.rect)

                            if showsDiscussion {
                                Button {
                                    onOpenEpisodeDiscussion(track)
                                } label: {
                                    rowLabel
                                }
                                .buttonStyle(.plain)
                            } else {
                                rowLabel
                            }
                        }
                    }
                    .background(shape.fill(ChogumiColors.elevated))
                    .overlay {
                        shape.strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                }
            }
        }
    }
}

// MARK: - 单个 152×88pt 连续圆角实体微雕键帽章节卡片

private struct LuminousEpisodeTileCard: View {
    let tile: LuminousEpisodeTileModel
    let effectiveCategory: EpisodeVisualCategory
    let feedbackEvent: EpisodeTileFeedbackEvent?
    let showsDiscussion: Bool
    let onShortTap: @MainActor () -> Void
    let onUnairedTap: @MainActor () -> Void
    let onOpenDiscussion: @MainActor () -> Void

    @State private var lastLongPressNanos: UInt64 = 0
    @State private var tapHapticCount = 0
    @State private var unairedHapticCount = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let palette = EpisodeTileVisualPalette.resolve(for: effectiveCategory, colorScheme: colorScheme)
        let isWatched = effectiveCategory == .watched
        let textCrossfade = ChogumiMotion.resolved(
            ChogumiMotion.episodeSurfaceCrossfade,
            reducedMotion: reduceMotion
        )

        ZStack(alignment: .topTrailing) {
            let mainTileButton = Button {
                if ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress(
                    lastLongPressNanos: lastLongPressNanos,
                    nowNanos: CommitClock.nowNanos()
                ) {
                    return
                }
                if tile.isMarkable {
                    tapHapticCount += 1
                    onShortTap()
                } else {
                    unairedHapticCount += 1
                    onUnairedTap()
                }
            } label: {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    HStack(alignment: .center, spacing: ChogumiSpacing.xxs) {
                        HStack(alignment: .center, spacing: ChogumiSpacing.xxs) {
                            Text(verbatim: tile.epCodeText)
                                .font(ChogumiTypography.numericBadge)
                                .foregroundStyle(palette.codeColor)
                                .lineLimit(1)

                            Image(systemName: "checkmark")
                                .font(ChogumiTypography.badge.weight(.bold))
                                .imageScale(.small)
                                .foregroundStyle(palette.codeColor)
                                .scaleEffect(isWatched ? 1.0 : SubjectDetailMetrics.episodeCheckmarkHiddenScale)
                                .opacity(isWatched ? 1.0 : 0.0)
                                .animation(
                                    ChogumiMotion.resolved(ChogumiMotion.badgePop, reducedMotion: reduceMotion),
                                    value: isWatched
                                )
                                .accessibilityHidden(true)
                        }

                        Spacer(minLength: ChogumiSpacing.xxs)

                        if showsDiscussion {
                            discussionTriggerLabel(palette: palette)
                                .hidden()
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: ChogumiSpacing.md)

                    Spacer(minLength: ChogumiSpacing.xxs)

                    Text(verbatim: tile.titleText)
                        .font(ChogumiTypography.actionSecondary)
                        .foregroundStyle(palette.titleColor)
                        .lineSpacing(SubjectDetailMetrics.luminousTileTitleLineSpacing)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .animation(textCrossfade, value: effectiveCategory)
                .padding(.horizontal, SubjectDetailMetrics.luminousTileHorizontalPadding)
                .padding(.vertical, SubjectDetailMetrics.luminousTileVerticalPadding)
                .frame(
                    width: SubjectDetailMetrics.luminousTileWidth,
                    height: SubjectDetailMetrics.luminousTileHeight,
                    alignment: .topLeading
                )
                .background {
                    EpisodeKeycapSurface(category: effectiveCategory, cornerRadius: ChogumiRadius.lg)
                }
                .contentShape(shape)
            }
            .buttonStyle(ChogumiTactileKeyButtonStyle(isInteractiveKey: tile.isMarkable))
            .sensoryFeedback(.selection, trigger: tapHapticCount)
            .sensoryFeedback(.warning, trigger: unairedHapticCount)
            .accessibilityValue(Text(verbatim: accessibilityStateLabel))

            if showsDiscussion {
                mainTileButton
                    .chogumiScrollSafeLongPress(
                        onBegan: { _ in
                            lastLongPressNanos = CommitClock.nowNanos()
                            onOpenDiscussion()
                        },
                        onEnded: {
                            lastLongPressNanos = CommitClock.nowNanos()
                        }
                    )
                    .accessibilityAction(named: Text(verbatim: "查看单集讨论")) {
                        onOpenDiscussion()
                    }

                Button {
                    onOpenDiscussion()
                } label: {
                    discussionTriggerLabel(palette: palette)
                        .padding(.top, SubjectDetailMetrics.luminousTileVerticalPadding)
                        .padding(.trailing, SubjectDetailMetrics.luminousTileHorizontalPadding)
                        .frame(
                            minWidth: SubjectDetailMetrics.luminousDiscussionTapWidth,
                            minHeight: SubjectDetailMetrics.luminousDiscussionTapHeight,
                            alignment: .topTrailing
                        )
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "\(tile.epCodeText) 单集讨论"))
            } else {
                mainTileButton
            }
        }
        .episodeKeycapStateFeedback(
            category: effectiveCategory,
            cornerRadius: ChogumiRadius.lg,
            feedbackEvent: feedbackEvent
        )
    }

    private func discussionTriggerLabel(palette: EpisodeTileVisualPalette) -> some View {
        HStack(spacing: SubjectDetailMetrics.luminousDiscussionInlineSpacing) {
            Image(systemName: "bubble.right")
                .font(ChogumiTypography.badge)
                .imageScale(.small)
                .accessibilityHidden(true)

            if let countText = tile.commentCountText {
                Text(verbatim: countText)
                    .font(ChogumiTypography.badge.monospacedDigit())
                    .lineLimit(1)
            }
        }
        .foregroundStyle(palette.metaColor)
        .frame(minHeight: ChogumiSpacing.md)
    }

    private var accessibilityStateLabel: String {
        switch tile.visualState {
        case .watched, .currentWatched:
            "已看"
        case .nextUnwatched:
            "下一话"
        case .airedUnwatched:
            "已播未看"
        case .unaired:
            "未播"
        }
    }
}
