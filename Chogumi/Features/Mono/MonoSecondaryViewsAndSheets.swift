import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 关联角色 / 关联人物横向正圆头像轨

struct MonoRelationsRailSectionView: View {
    let model: MonoViewModel
    let navigation: MonoNavigationActions
    var allRelationsSourceID: ChogumiTransitionSourceID? = nil
    var transitionNamespace: Namespace.ID? = nil

    var body: some View {
        let list = model.relationsList
        let items = list.items
        let title = MonoPresentation.relationsSectionTitle(for: model.monoType)
        let isAdvancingEmptyPage = items.isEmpty
            && (
                list.isLoading
                || list.isLoadingMore
                || (list.hasMore && list.error == nil && list.loadMoreError == nil)
            )

        Group {
            if isAdvancingEmptyPage {
                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    MonoRailSectionHeader(title: title)
                    MonoAvatarRailSkeletonView()
                }
            } else if let failure = list.error ?? list.loadMoreError, items.isEmpty {
                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    MonoRailSectionHeader(title: title)
                    SectionFailureView(failure: failure) {
                        if list.error != nil {
                            model.retryRelations()
                        } else {
                            model.loadMoreRelations()
                        }
                    }
                    .padding(.horizontal, ChogumiSpacing.lg)
                }
            } else if !items.isEmpty {
                let totalCount = max(list.total, items.count)
                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    MonoRailSectionHeader(
                        title: title,
                        count: totalCount,
                        trailingTitle: "全部",
                        trailingZoomSourceID: allRelationsSourceID,
                        trailingZoomNamespace: transitionNamespace
                    ) {
                        model.isRelationsSheetPresented = true
                    }

                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: ChogumiSpacing.md) {
                            ForEach(items) { relation in
                                Button {
                                    MonoPortraitHintCache.shared.record(
                                        type: model.monoType,
                                        id: relation.id,
                                        portraitURL: relation.image,
                                        name: relation.displayName
                                    )
                                    navigation.openMono(type: model.monoType, id: relation.id)
                                } label: {
                                    VStack(spacing: ChogumiSpacing.xxs) {
                                        MonoCircularAvatarView(
                                            rawURL: relation.image,
                                            name: relation.displayName,
                                            seed: relation.id,
                                            size: MonoLayoutMetrics.relationAvatarSize
                                        )

                                        Text(verbatim: relation.displayName)
                                            .font(ChogumiTypography.badge)
                                            .foregroundStyle(ChogumiColors.inkPrimary)
                                            .lineLimit(1)
                                            .frame(width: MonoLayoutMetrics.relationItemWidth)

                                        if !relation.relation.isEmpty {
                                            Text(verbatim: relation.relation)
                                                .font(ChogumiTypography.meta)
                                                .foregroundStyle(ChogumiColors.inkSecondary)
                                                .lineLimit(1)
                                                .frame(width: MonoLayoutMetrics.relationItemWidth)
                                        }
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, ChogumiSpacing.lg)
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
        .task(id: [list.nextOffset ?? -1, items.isEmpty ? 1 : 0]) {
            if items.isEmpty,
               list.hasMore,
               !list.isLoading,
               !list.isLoadingMore,
               list.error == nil,
               list.loadMoreError == nil {
                model.loadMoreRelations()
            }
        }
    }
}

// MARK: - 社区区块：收录于目录紧凑入口行（受 features.community 门控）

struct MonoIndexesSectionView: View {
    let model: MonoViewModel
    var indexesSourceID: ChogumiTransitionSourceID? = nil
    var transitionNamespace: Namespace.ID? = nil

    var body: some View {
        if model.isCommunityEnabled {
            let list = model.indexesList
            let totalCount = max(list.total, list.items.count)

            if totalCount > 0 {
                let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
                Button {
                    model.isIndexesSheetPresented = true
                } label: {
                    HStack(spacing: ChogumiSpacing.sm) {
                        Image(systemName: "folder")
                            .font(ChogumiTypography.body.weight(.medium))
                            .foregroundStyle(ChogumiColors.accent)
                            .frame(width: ChogumiSpacing.xl, height: ChogumiSpacing.xl)
                            .background(
                                ChogumiColors.accentSoft,
                                in: ChogumiCornerShape(radius: ChogumiRadius.sm)
                            )
                            .accessibilityHidden(true)

                        Text(verbatim: MonoPresentation.indexesEntryTitle(totalCount: totalCount))
                            .font(ChogumiTypography.body.weight(.medium))
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Image(systemName: "chevron.right")
                            .font(.system(.caption, design: .default, weight: .semibold))
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.vertical, ChogumiSpacing.sm)
                    .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
                    .background {
                        shape
                            .fill(ChogumiColors.elevated)
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeBorderWidth
                            )
                    }
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
                .chogumiZoomSource(
                    id: indexesSourceID,
                    in: transitionNamespace,
                    cornerRadius: ChogumiRadius.lg
                )
                .padding(.horizontal, ChogumiSpacing.lg)
            } else if let failure = list.error {
                SectionFailureView(failure: failure) {
                    model.retryIndexes()
                }
                .padding(.horizontal, ChogumiSpacing.lg)
            }
        }
    }
}

private struct MonoIndexRowButton: View {
    let item: IndexBo
    let nowMillis: Int64
    let action: @MainActor () -> Void

    var body: some View {
        let creator = item.creator
        let creatorName = creator?.displayName ?? ""
        let avatarName = creatorName.isEmpty ? item.title : creatorName
        let avatarSeed = creator?.id ?? item.id
        let countText = item.total > 0 ? "共 \(String(item.total)) 项" : ""
        let dateText = ChogumiTextFormatting.relativeTimeText(
            millis: item.createdAtMillis,
            nowMillis: nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )

        Button(action: action) {
            HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                MonoCircularAvatarView(
                    rawURL: creator?.avatarURL,
                    name: avatarName,
                    seed: avatarSeed,
                    size: ChogumiReadingMetrics.floorMainAvatarSize
                )
                .accessibilityHidden(true)

                ChogumiEditorialCornerRow(
                    title: item.title,
                    titleFont: ChogumiTypography.body.weight(.medium),
                    titleLineLimit: 1,
                    subtitle: creatorName,
                    trailingDate: dateText,
                    rowSpacing: ChogumiSpacing.xxs,
                    hasTopTrailing: !countText.isEmpty
                ) {
                    Text(verbatim: countText)
                        .font(ChogumiTypography.meta.monospacedDigit())
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(1)
                }

                Image(systemName: "chevron.right")
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.vertical, ChogumiSpacing.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 社区区块：吐槽留言（复用全应用唯一 ChogumiCommentFloorView）

struct MonoCommentsSectionView: View {
    let model: MonoViewModel
    let navigation: MonoNavigationActions
    var headerWriteSourceID: ChogumiTransitionSourceID? = nil
    var emptyWriteSourceID: ChogumiTransitionSourceID? = nil
    var transitionNamespace: Namespace.ID? = nil
    var onSelectReplySource: (@MainActor (ChogumiTransitionSourceID?) -> Void)? = nil
    var onShowReactionUsers: (@MainActor (Int, Int) -> Void)? = nil
    var onModerate: (@MainActor (CommentFloorModerationAction) -> Void)? = nil

    @Environment(\.chogumiRouteHandler) private var fallbackRouteHandler
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let initialFloorDisplayLimit = 20

    @State private var floorDisplayLimit = Self.initialFloorDisplayLimit
    @State private var floorExpansionStore = CommentFloorExpansionStore()

    var body: some View {
        if model.isCommunityEnabled {
            let reading = model.commentReading
            let floors = reading.floors

            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                    HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                        Text(verbatim: MonoPresentation.commentsSectionTitle)
                            .font(ChogumiTypography.sectionTitle)
                            .foregroundStyle(ChogumiColors.inkPrimary)

                        if !floors.isEmpty {
                            Text(verbatim: String(floors.count))
                                .font(ChogumiTypography.numericBadge)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                        }
                    }

                    Spacer(minLength: ChogumiSpacing.xs)

                    Button {
                        model.container.makeLoginGate().run {
                            onSelectReplySource?(headerWriteSourceID)
                            model.activeReplyTarget = .root
                        }
                    } label: {
                        MonoHeaderPillLabel(
                            title: "写留言",
                            systemImage: "square.and.pencil",
                            isActive: false
                        )
                    }
                    .buttonStyle(.plain)
                    .chogumiZoomSource(
                        id: headerWriteSourceID,
                        in: transitionNamespace,
                        cornerRadius: ChogumiControlMetrics.secondaryButtonMinHeight / 2
                    )
                }
                .padding(.horizontal, ChogumiSpacing.lg)

                SectionLoadView(
                    load: model.visibleCommentsLoad,
                    isEmpty: { _ in floors.isEmpty },
                    onRetry: { model.retryComments() }
                ) { _ in
                    commentsListContent(reading: reading)
                } skeleton: {
                    ChogumiCommentFloorSkeletonListView(count: 3)
                } empty: {
                    emptyCommentsCard
                        .padding(.horizontal, ChogumiSpacing.lg)
                }
            }
        }
    }

    private func commentsListContent(reading: FloorReading) -> some View {
        let floors = reading.floors
        let displayed = Array(floors.prefix(floorDisplayLimit))
        let remaining = max(0, floors.count - displayed.count)
        let keyPrefix = "mono:\(model.monoType.rawValue):\(String(model.id)):post"

        let firstFloorAnchorId = displayed.first?.thread.anchor.id

        return VStack(spacing: ChogumiSpacing.sm) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(displayed, id: \.thread.anchor.id) { floor in
                    VStack(alignment: .leading, spacing: 0) {
                        if floor.thread.anchor.id != firstFloorAnchorId {
                            ChogumiCommentFloorDivider()
                        }

                        ChogumiCommentFloorView(
                            thread: floor.thread,
                            contentKeyPrefix: keyPrefix,
                            floorNumber: floor.number,
                            allowedReactions: [],
                            expansionStore: floorExpansionStore,
                            container: model.container,
                            onOpenUser: { userKey in
                                navigation.onOpenUser(userKey)
                            },
                            onRoute: dispatchRoute,
                            onOpenExternalURL: { url in
                                openURL(url)
                            },
                            onReply: { item in
                                let author = userDisplayNameOf(
                                    username: item.creatorUsername,
                                    nickname: item.creatorNickname,
                                    uid: item.creatorId
                                )
                                let label: String
                                if item.id != floor.thread.anchor.id,
                                   let replyIndex = floor.thread.replies.firstIndex(where: { $0.id == item.id }) {
                                    label = "#\(String(floor.number))-\(String(replyIndex + 1))"
                                } else {
                                    label = "#\(String(floor.number))"
                                }
                                let snippet = CommentFloorQuotePresentation.sanitizedExcerpt(
                                    from: item.content,
                                    maxLength: 64
                                )
                                onSelectReplySource?(nil)
                                model.activeReplyTarget = .floor(
                                    postId: item.id,
                                    replyToId: floor.thread.anchor.id,
                                    floorLabel: label,
                                    authorName: author,
                                    rawQuoteContent: item.content,
                                    excerpt: snippet
                                )
                            },
                            onToggleReaction: nil,
                            onShowReactionUsers: onShowReactionUsers,
                            webURL: { item in
                                BgmWeb.floorURL(
                                    surface: .mono(type: model.monoType, id: model.id),
                                    postId: item.id,
                                    isPost: false
                                ).flatMap(URL.init(string:))
                            },
                            surface: .mono(type: model.monoType, id: model.id),
                            onModerate: onModerate
                        )
                    }
                    .id(floor.thread.anchor.id)
                }
            }

            if remaining > 0 {
                ChogumiSecondaryButton(
                    "展开更多留言（剩余 \(String(remaining)) 条）",
                    systemImage: "chevron.down",
                    variant: .surfacePill,
                    expands: true
                ) {
                    withAnimation(
                        ChogumiMotion.resolved(
                            ChogumiMotion.tapPlace,
                            reducedMotion: reduceMotion,
                            allowCrossFade: false
                        )
                    ) {
                        floorDisplayLimit += 30
                    }
                }
                .padding(.horizontal, ChogumiSpacing.lg)
            }
        }
    }

    private var emptyCommentsCard: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        return VStack(spacing: ChogumiSpacing.sm) {
            Text(verbatim: "还没有吐槽留言")
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkSecondary)

            ChogumiSecondaryButton("写第一条留言", systemImage: "bubble.left", variant: .surfacePill) {
                model.container.makeLoginGate().run {
                    onSelectReplySource?(emptyWriteSourceID)
                    model.activeReplyTarget = .root
                }
            }
            .chogumiZoomSource(
                id: emptyWriteSourceID,
                in: transitionNamespace,
                cornerRadius: ChogumiControlMetrics.secondaryButtonMinHeight / 2
            )
        }
        .padding(.vertical, ChogumiSpacing.xl)
        .padding(.horizontal, ChogumiSpacing.lg)
        .frame(maxWidth: .infinity)
        .background {
            shape
                .fill(ChogumiColors.elevated)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                )
        }
    }

    @MainActor
    private func dispatchRoute(_ route: InAppRoute) {
        switch route {
        case .subject(let subjectId):
            navigation.onOpenSubject(subjectId)
        case .mono(let type, let targetId):
            navigation.openMono(type: type, id: targetId)
        case .index(let indexId):
            navigation.onOpenIndexDetail(indexId)
        case .user(let userKey):
            navigation.onOpenUser(userKey)
        default:
            fallbackRouteHandler(route)
        }
    }
}

// MARK: - 资料详情半屏面板（MonoInfoboxSheet）

struct MonoInfoboxSheet: View {
    let title: String
    let rows: [SubjectInfoboxBo]

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView(.vertical) {
                let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    Text(verbatim: title)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .padding(.horizontal, ChogumiSpacing.xs)

                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            if index > 0 {
                                Divider()
                                    .overlay(ChogumiColors.strokeSubtle)
                                    .padding(.horizontal, ChogumiSpacing.md)
                            }

                            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                                Text(verbatim: row.key)
                                    .font(ChogumiTypography.badge)
                                    .foregroundStyle(ChogumiColors.inkSecondary)

                                Text(verbatim: row.displayValue)
                                    .font(ChogumiTypography.body)
                                    .foregroundStyle(ChogumiColors.inkPrimary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, ChogumiSpacing.md)
                            .padding(.vertical, ChogumiSpacing.sm)
                        }
                    }
                    .background {
                        shape
                            .fill(ChogumiColors.elevated)
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeBorderWidth
                            )
                    }
                }
                .padding(.horizontal, ChogumiSpacing.lg)
                .padding(.top, ChogumiSpacing.sm)
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .chogumiCanvasBackground()
            .navigationTitle("资料详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel(Text(verbatim: "完成"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 角色全部配音半屏面板（MonoVoiceActorsSheet）

struct MonoVoiceActorsSheet: View {
    let characterTitle: String
    let voiceActors: [MonoVoiceActorItem]
    let onSelectVoiceActor: @MainActor (MonoVoiceActorItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let firstActorId = voiceActors.first?.id

        NavigationStack {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    MetaText(
                        [
                            characterTitle,
                            MonoPresentation.voiceActorsSheetCountText(count: voiceActors.count),
                        ],
                        font: ChogumiTypography.meta.monospacedDigit(),
                        color: ChogumiColors.inkSecondary,
                        lineLimit: 1
                    )
                    .padding(.horizontal, ChogumiSpacing.xs)

                    VStack(spacing: 0) {
                        ForEach(voiceActors) { actor in
                            VStack(spacing: 0) {
                                if actor.id != firstActorId {
                                    Divider()
                                        .overlay(ChogumiColors.strokeSubtle)
                                        .padding(
                                            .leading,
                                            MonoLayoutMetrics.voiceActorRowAvatarSize + ChogumiSpacing.md * 2
                                        )
                                }

                                voiceActorRow(actor)
                            }
                        }
                    }
                    .background {
                        shape
                            .fill(ChogumiColors.elevated)
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeBorderWidth
                            )
                    }
                    .clipShape(shape)
                }
                .padding(.horizontal, ChogumiSpacing.lg)
                .padding(.top, ChogumiSpacing.sm)
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .chogumiCanvasBackground()
            .navigationTitle(Text(verbatim: MonoPresentation.voiceActorsSheetTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel(Text(verbatim: "完成"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func voiceActorRow(_ actor: MonoVoiceActorItem) -> some View {
        Button {
            MonoPortraitHintCache.shared.record(
                type: .person,
                id: actor.id,
                portraitURL: actor.avatarURL,
                name: actor.name
            )
            dismiss()
            onSelectVoiceActor(actor)
        } label: {
            HStack(spacing: ChogumiSpacing.md) {
                MonoCircularAvatarView(
                    rawURL: actor.avatarURL,
                    name: actor.name,
                    seed: actor.id,
                    size: MonoLayoutMetrics.voiceActorRowAvatarSize
                )

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    HStack(spacing: ChogumiSpacing.xs) {
                        Text(verbatim: actor.name)
                            .font(ChogumiTypography.body.weight(.semibold))
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)

                        if actor.isOriginatingWork {
                            Text(verbatim: MonoPresentation.originatingWorkBadgeText)
                                .font(ChogumiTypography.badge)
                                .foregroundStyle(ChogumiColors.accent)
                                .padding(.horizontal, ChogumiSpacing.xs)
                                .padding(.vertical, 2)
                                .background(ChogumiColors.accentSoft, in: .capsule)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }

                    voiceActorSubtitle(actor)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.system(.caption, design: .default, weight: .semibold))
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.vertical, ChogumiSpacing.sm)
            .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func voiceActorSubtitle(_ actor: MonoVoiceActorItem) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                Text(verbatim: actor.workCountText)
                    .font(ChogumiTypography.meta.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkTertiary)

                if let summaryText = actor.worksSummaryText {
                    Text(verbatim: summaryText)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(2)
                }
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.sm) {
                Text(verbatim: actor.workCountText)
                    .font(ChogumiTypography.meta.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if let summaryText = actor.worksSummaryText {
                    Text(verbatim: summaryText)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

// MARK: - 全部配音角色分页半屏面板（Pager 续取 + PersonCastFilter）

struct MonoPersonCastsSheet: View {
    let model: MonoViewModel
    let navigation: MonoNavigationActions

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let rows = model.castRows
        let isAdvancingEmptyFilteredPage = rows.isEmpty
            && (
                model.castList.isLoading
                || model.castList.isLoadingMore
                || (model.castList.hasMore && model.castList.error == nil && model.castList.loadMoreError == nil)
            )

        NavigationStack {
            Group {
                if isAdvancingEmptyFilteredPage {
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        PageStatusView(state: PageState<Never>.loading)
                    }
                } else if let failure = model.castList.error ?? model.castList.loadMoreError, rows.isEmpty {
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        PageStatusView(state: resolvePageFailure(from: failure) as PageState<Never>) {
                            if model.castList.error != nil {
                                model.retryCasts()
                            } else {
                                model.loadMoreCasts()
                            }
                        }
                    }
                } else if model.castList.isConfirmedEmpty || (rows.isEmpty && !model.castList.hasMore) {
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        EmptyWireframeView(
                            style: .list,
                            title: "暂无匹配角色",
                            message: "尝试切换或清除右上角筛选条件。",
                            actionTitle: model.castFilter == PersonCastFilter() ? nil : "重置筛选"
                        ) {
                            model.updateCastFilter(PersonCastFilter())
                        }
                    }
                } else {
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 {
                                    Divider()
                                        .overlay(ChogumiColors.strokeSubtle)
                                        .padding(.horizontal, ChogumiSpacing.lg)
                                }

                                MonoDualEndCastRowView(
                                    row: row,
                                    onTapWork: { workId in
                                        SubjectCoverHintCache.shared.record(
                                            subjectId: workId,
                                            coverURL: row.workCoverURL,
                                            displayName: row.workTitle
                                        )
                                        dismiss()
                                        navigation.openSubject(id: workId)
                                    },
                                    onTapCharacter: { charId in
                                        MonoPortraitHintCache.shared.record(
                                            type: .character,
                                            id: charId,
                                            portraitURL: row.characterAvatarURL,
                                            name: row.characterName
                                        )
                                        dismiss()
                                        navigation.openMono(
                                            type: .character,
                                            id: charId,
                                            sourceSubjectId: row.workId
                                        )
                                    }
                                )
                                .padding(.horizontal, ChogumiSpacing.lg)
                                .padding(.vertical, ChogumiSpacing.sm)
                            }

                            ChogumiPaginationFooter(list: model.castList, buttonVariant: .surfacePill) {
                                model.loadMoreCasts()
                            }
                        }
                        .padding(.bottom, ChogumiSpacing.xxl)
                    }
                    .chogumiCanvasBackground()
                }
            }
            .task(id: [model.castList.nextOffset ?? -1, rows.isEmpty ? 1 : 0]) {
                if rows.isEmpty,
                   model.castList.hasMore,
                   !model.castList.isLoading,
                   !model.castList.isLoadingMore,
                   model.castList.error == nil,
                   model.castList.loadMoreError == nil {
                    model.loadMoreCasts()
                }
            }
            .navigationTitle(MonoPresentation.representativeCharactersSectionTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    MonoCastFilterMenu(
                        currentFilter: model.castFilter,
                        onSelect: { model.updateCastFilter($0) }
                    )
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel(Text(verbatim: "完成"))
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 全部关联角色/人物与收录目录分页半屏面板

struct MonoRelationsSheet: View {
    let model: MonoViewModel
    let navigation: MonoNavigationActions

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    let items = model.relationsList.items
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            Divider()
                                .overlay(ChogumiColors.strokeSubtle)
                                .padding(.horizontal, ChogumiSpacing.lg)
                        }

                        Button {
                            MonoPortraitHintCache.shared.record(
                                type: model.monoType,
                                id: item.id,
                                portraitURL: item.image,
                                name: item.displayName
                            )
                            dismiss()
                            navigation.openMono(type: model.monoType, id: item.id)
                        } label: {
                            HStack(spacing: ChogumiSpacing.md) {
                                MonoCircularAvatarView(
                                    rawURL: item.image,
                                    name: item.displayName,
                                    seed: item.id,
                                    size: MonoLayoutMetrics.castCharacterAvatarSize
                                )

                                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                                    Text(verbatim: item.displayName)
                                        .font(ChogumiTypography.body.weight(.semibold))
                                        .foregroundStyle(ChogumiColors.inkPrimary)
                                        .lineLimit(1)

                                    if !item.relation.isEmpty {
                                        Text(verbatim: item.relation)
                                            .font(ChogumiTypography.meta)
                                            .foregroundStyle(ChogumiColors.inkSecondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Image(systemName: "chevron.right")
                                    .font(.system(.caption, design: .default, weight: .semibold))
                                    .foregroundStyle(ChogumiColors.inkTertiary)
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, ChogumiSpacing.lg)
                            .padding(.vertical, ChogumiSpacing.sm)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    ChogumiPaginationFooter(list: model.relationsList, buttonVariant: .surfacePill) {
                        model.loadMoreRelations()
                    }
                }
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .chogumiCanvasBackground()
            .navigationTitle(MonoPresentation.relationsSectionTitle(for: model.monoType))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel(Text(verbatim: "完成"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

struct MonoIndexesSheet: View {
    let model: MonoViewModel
    let navigation: MonoNavigationActions

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let list = model.indexesList
        let items = list.items
        let isAdvancingEmptyPage = items.isEmpty
            && (
                list.isLoading
                || list.isLoadingMore
                || (list.hasMore && list.error == nil && list.loadMoreError == nil)
            )

        NavigationStack {
            Group {
                if isAdvancingEmptyPage {
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        PageStatusView(state: PageState<Never>.loading)
                    }
                } else if let failure = list.error ?? list.loadMoreError, items.isEmpty {
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        PageStatusView(state: resolvePageFailure(from: failure) as PageState<Never>) {
                            if list.error != nil {
                                model.retryIndexes()
                            } else {
                                model.loadMoreIndexes()
                            }
                        }
                    }
                } else if items.isEmpty {
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        EmptyWireframeView(
                            style: .list,
                            title: "暂无收录目录",
                            message: "当前没有可展示的公开目录。"
                        )
                    }
                } else {
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                if index > 0 {
                                    Divider()
                                        .overlay(ChogumiColors.strokeSubtle)
                                        .padding(.horizontal, ChogumiSpacing.lg)
                                }

                                MonoIndexRowButton(
                                    item: item,
                                    nowMillis: model.container.appTime.nowMillis
                                ) {
                                    dismiss()
                                    navigation.onOpenIndexDetail(item.id)
                                }
                                .padding(.horizontal, ChogumiSpacing.xs)
                            }

                            ChogumiPaginationFooter(list: list, buttonVariant: .surfacePill) {
                                model.loadMoreIndexes()
                            }
                        }
                        .padding(.bottom, ChogumiSpacing.xxl)
                    }
                    .chogumiCanvasBackground()
                }
            }
            .task(id: [list.nextOffset ?? -1, items.isEmpty ? 1 : 0]) {
                if items.isEmpty,
                   list.hasMore,
                   !list.isLoading,
                   !list.isLoadingMore,
                   list.error == nil,
                   list.loadMoreError == nil {
                    model.loadMoreIndexes()
                }
            }
            .navigationTitle("收录于目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel(Text(verbatim: "完成"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}


// MARK: - 吐槽箱留言发送面板（CommentRepository + DraftRepository 草稿保护）

struct MonoReplyComposerSheet: View {
    let monoType: MonoType
    let monoId: Int
    let target: MonoReplyTarget
    let container: AppContainer
    let onSubmitted: @MainActor () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var draftHelper: CommentReplyDraftHelper
    @State private var isSubmitting = false
    @State private var didDiscardDraft = false
    @State private var hasUserEditedText = false
    @State private var restoringText: String?
    @State private var editingSession: SessionState?
    @State private var isTurnstilePresented = false
    @State private var pendingSubmitPayload: (finalContent: String, expectedSession: AccountSession)?

    init(
        monoType: MonoType,
        monoId: Int,
        target: MonoReplyTarget,
        container: AppContainer,
        onSubmitted: @escaping @MainActor () -> Void
    ) {
        self.monoType = monoType
        self.monoId = monoId
        self.target = target
        self.container = container
        self.onSubmitted = onSubmitted
        self._draftHelper = State(
            initialValue: CommentReplyDraftHelper(draftRepository: container.draftRepository)
        )
    }

    private var commentBox: CommentBox {
        .mono(type: monoType, id: monoId)
    }

    private var draftKey: String {
        CommentRepository.draftKey(box: commentBox, postId: target.draftPostId)
    }

    private var readingTextSize: ReadingTextSize {
        container.preferences?.readingTextSize ?? .standard
    }

    var body: some View {
        ChogumiComposerSheet(
            navigationTitle: target.sheetTitle,
            sourceText: $text,
            placeholder: "写下你的留言…支持 BBCode 与 Bangumi 表情",
            readingTextSize: readingTextSize,
            isSending: isSubmitting,
            failureNotices: container.failureNotices,
            onCancel: {
                cancelTurnstile()
                dismiss()
            },
            onSubmit: {
                requestSubmit()
            }
        ) {
            if case .floor(_, _, let floorLabel, let authorName, _, let excerpt) = target {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    MetaText(
                        [floorLabel, authorName],
                        font: ChogumiTypography.badge,
                        color: ChogumiColors.inkSecondary,
                        lineLimit: 1
                    )

                    if !excerpt.isEmpty {
                        Text(verbatim: excerpt)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .lineLimit(2)
                    }
                }
                .padding(ChogumiSpacing.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ChogumiColors.surface, in: ChogumiCornerShape(radius: ChogumiRadius.md))
                .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                .padding(.top, ChogumiSpacing.xxs)
                .padding(.bottom, ChogumiSpacing.xs)
            }
        }
        .chogumiComposerSheetPresentation()
        .environment(\.chogumiImageProvider, container.imageDataProvider)
        .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
        .sheet(isPresented: $isTurnstilePresented) {
            TurnstileChallengeSheet(
                container: container,
                onVerified: { token in
                    completeTurnstile(token: token)
                },
                onCancel: {
                    cancelTurnstile()
                }
            )
        }
        .task {
            await bindAndRestoreDraft()
        }
        .onChange(of: container.sessionState) { _, _ in
            cancelTurnstile()
            if !didDiscardDraft {
                draftHelper.flushPending(
                    expectedSession: editingSession,
                    currentSession: { container.sessionState }
                )
            }
            if !isSubmitting {
                dismiss()
            }
        }
        .onChange(of: text) { _, newValue in
            if let expectedRestored = restoringText {
                restoringText = nil
                if newValue == expectedRestored {
                    return
                }
            }
            hasUserEditedText = true
            guard !didDiscardDraft, let session = container.accountSession, session.isAuthenticated else { return }
            editingSession = session.sessionState
            draftHelper.recordEdit(
                key: draftKey,
                text: newValue,
                expectedSession: session
            )
        }
        .onDisappear {
            guard !didDiscardDraft else { return }
            draftHelper.flushPending(
                expectedSession: editingSession,
                currentSession: { container.sessionState }
            )
        }
    }

    private func bindAndRestoreDraft() async {
        do {
            guard let expectedSession = container.accountSession, expectedSession.isAuthenticated,
                  case .success(let owner) = try await draftHelper.bindIfNeeded(expectedSession: expectedSession),
                  owner.session.sessionState == container.sessionState else {
                return
            }
            if editingSession == nil {
                editingSession = owner.session.sessionState
            }
            if case .success(let saved) = try await draftHelper.loadPostDraft(
                owner: owner,
                key: draftKey
            ), let saved,
               owner.session.sessionState == container.sessionState,
               !hasUserEditedText,
               text.isEmpty {
                restoringText = saved.text
                text = saved.text
                editingSession = owner.session.sessionState
            }
        } catch {
            return
        }
    }

    private func requestSubmit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSubmitting else { return }

        container.makeLoginGate().run {
            let currentTrimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !currentTrimmed.isEmpty, !isSubmitting,
                  let expectedSession = container.submissionSession(for: editingSession) else { return }
            let quoteTarget: CommentReplyQuoteTarget? = switch target {
            case .root:
                nil
            case .floor(let postId, let replyToId, _, let authorName, let rawQuoteContent, _):
                CommentReplyQuoteTarget(
                    postId: postId,
                    replyToId: replyToId,
                    authorName: authorName,
                    rawQuoteContent: rawQuoteContent
                )
            }
            let finalContent = CommentReplyDraftHelper.composeReplyContent(
                trimmed: currentTrimmed,
                replyTarget: quoteTarget
            )
            pendingSubmitPayload = (
                finalContent: finalContent,
                expectedSession: expectedSession
            )
            isTurnstilePresented = true
        }
    }

    private func cancelTurnstile() {
        isTurnstilePresented = false
        pendingSubmitPayload = nil
    }

    private func completeTurnstile(token: String) {
        isTurnstilePresented = false
        guard let payload = pendingSubmitPayload else { return }
        pendingSubmitPayload = nil
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty, !isSubmitting else { return }
        Task<Void, Never> {
            await submitReply(
                finalContent: payload.finalContent,
                expectedSession: payload.expectedSession,
                turnstileToken: trimmedToken
            )
        }
    }

    private func submitReply(
        finalContent: String,
        expectedSession: AccountSession,
        turnstileToken: String
    ) async {
        guard !isSubmitting else { return }

        isSubmitting = true
        defer { isSubmitting = false }

        let validatedOwner: DraftOwner
        do {
            let validation = try await draftHelper.bindIfNeeded(expectedSession: expectedSession)
            switch validation {
            case .success(let owner):
                validatedOwner = owner
            case .failed(let failure):
                if failure == .notLoggedIn {
                    container.requestLogin()
                } else if failure != .sessionChanged {
                    container.failureNotices.post(failure: failure)
                }
                return
            }
        } catch {
            return
        }

        let outcome: Outcome<Int>
        do {
            outcome = try await container.commentRepository.reply(
                box: commentBox,
                content: finalContent,
                replyTo: target.replyTo,
                turnstileToken: turnstileToken,
                expectedSession: expectedSession
            )
        } catch {
            return
        }

        switch outcome {
        case .success:
            didDiscardDraft = true
            await draftHelper.discardPostDraft(owner: validatedOwner, key: draftKey)
            onSubmitted()
            dismiss()

        case .failed(let failure):
            if failure == .notLoggedIn {
                container.requestLogin()
            } else if failure != .sessionChanged {
                container.failureNotices.post(failure: failure)
            }
        }
    }
}
