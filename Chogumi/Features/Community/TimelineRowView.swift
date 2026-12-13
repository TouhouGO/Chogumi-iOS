import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 无框高密度编辑风同作者动态流单元（直铺画布 + 左侧 36pt 头像轨与连续动态竖脊 + 羽化光丝分割）

struct TimelineAuthorGroupCardView: View {
    let group: TimelineUserGroup
    let showsFriendBadge: Bool
    let container: AppContainer
    let navigation: CircleNavigationActions
    var detailZoomNamespace: Namespace.ID? = nil
    var detailZoomSourceID: (@MainActor (Int64) -> ChogumiTransitionSourceID)? = nil
    let onOpenDetail: @MainActor (TimelineItemBo) -> Void
    var onOpenDetailFromMenu: (@MainActor (TimelineItemBo) -> Void)? = nil
    let onRequestDelete: @MainActor (TimelineItemBo) -> Void
    var pendingDeleteItemId: Int64? = nil
    var onConfirmDelete: (@MainActor () -> Void)? = nil
    var onCancelDelete: (@MainActor () -> Void)? = nil

    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let leadEntry = group.items.first {
            let lead = leadEntry.anchor
            let leadPresentation = TimelineItemPresentation.resolve(lead)
            let isMultiItem = group.items.count > 1
            let displayName = userDisplayNameOf(
                username: group.user?.username ?? "",
                nickname: group.user?.nickname ?? "",
                uid: group.uid
            )
            let userKey = userKeyOf(
                username: group.user?.username ?? "",
                uid: group.uid
            )
            let leadTimeText = ChogumiTextFormatting.relativeTimeText(
                millis: lead.createdAtMillis,
                nowMillis: container.appTime.nowMillis,
                timeZone: BangumiSite.displayTimeZone
            )

            HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                Button {
                    navigation.onOpenUser(userKey)
                } label: {
                    MonoCircularAvatarView(
                        rawURL: group.user?.avatarURL,
                        name: displayName,
                        seed: group.uid,
                        size: TimelineLayoutMetrics.authorAvatarSize
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "查看 \(displayName) 主页"))
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 0) {
                    authorEyebrowRow(
                        displayName: displayName,
                        userKey: userKey,
                        lead: lead,
                        leadPresentation: leadPresentation,
                        leadTimeText: leadTimeText,
                        isMultiItem: isMultiItem
                    )

                    ForEach(Array(group.items.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 {
                            ChogumiFeatheredDivider(
                                leadingInset: 0,
                                trailingInset: 0,
                                fadeLeading: false,
                                fadeTrailing: true
                            )
                            .padding(.vertical, ChogumiSpacing.xs)
                        }

                        TimelineEntryBodyView(
                            entry: entry,
                            showsInlineVerb: isMultiItem,
                            showsItemTime: index > 0,
                            groupLeadTimeText: leadTimeText,
                            container: container,
                            navigation: navigation,
                            zoomSourceID: detailZoomSourceID?(entry.anchor.id),
                            zoomNamespace: detailZoomNamespace,
                            onOpenDetail: { onOpenDetail(entry.anchor) },
                            onOpenDetailFromMenu: {
                                if let onOpenDetailFromMenu {
                                    onOpenDetailFromMenu(entry.anchor)
                                } else {
                                    onOpenDetail(entry.anchor)
                                }
                            },
                            onRequestDelete: { onRequestDelete(entry.anchor) },
                            isDeleteConfirmationPresented: Binding(
                                get: { pendingDeleteItemId == entry.anchor.id },
                                set: { presented in
                                    if !presented, pendingDeleteItemId == entry.anchor.id {
                                        onCancelDelete?()
                                    }
                                }
                            ),
                            onConfirmDelete: onConfirmDelete,
                            fallbackOpenURL: { openURL($0) }
                        )
                        .padding(.top, index == 0 ? TimelineLayoutMetrics.firstEntryTopGap : 0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, TimelineLayoutMetrics.horizontalMargin)
            .padding(.vertical, TimelineLayoutMetrics.groupVerticalPadding)
            .background(alignment: .leading) {
                if isMultiItem {
                    let spineX = TimelineLayoutMetrics.horizontalMargin
                        + (TimelineLayoutMetrics.authorAvatarSize - TimelineLayoutMetrics.threadSpineWidth) / 2
                    let spineTop = TimelineLayoutMetrics.groupVerticalPadding
                        + 2
                        + TimelineLayoutMetrics.authorAvatarSize
                        + TimelineLayoutMetrics.threadSpineTopGap
                    Capsule()
                        .fill(ChogumiColors.strokeSubtle)
                        .frame(width: TimelineLayoutMetrics.threadSpineWidth)
                        .padding(.leading, spineX)
                        .padding(.top, spineTop)
                        .padding(.bottom, TimelineLayoutMetrics.groupVerticalPadding)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    @ViewBuilder
    private func authorEyebrowRow(
        displayName: String,
        userKey: String,
        lead: TimelineItemBo,
        leadPresentation: TimelineItemPresentation,
        leadTimeText: String,
        isMultiItem: Bool
    ) -> some View {
        let singleVerbText: String? = {
            guard !isMultiItem,
                  leadPresentation.shape != .text,
                  !leadPresentation.verbLabel.isEmpty else {
                return nil
            }
            if leadPresentation.shape == .strip,
               let batchCount = leadPresentation.batchCountText(count: lead.targets.count) {
                return "\(leadPresentation.verbLabel) \(batchCount)"
            }
            return leadPresentation.verbLabel
        }()

        let authorTitleAndVerb = HStack(alignment: .firstTextBaseline, spacing: 6) {
            Button {
                navigation.onOpenUser(userKey)
            } label: {
                Text(verbatim: displayName)
                    .font(ChogumiTypography.body.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .buttonStyle(.plain)

            if showsFriendBadge {
                Text(verbatim: "好友")
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.accent)
                    .padding(.horizontal, ChogumiSpacing.xs)
                    .padding(.vertical, 2)
                    .background(ChogumiColors.accentSoft, in: .capsule)
                    .fixedSize(horizontal: true, vertical: false)
            }

            if isMultiItem {
                Text(verbatim: "\(String(group.items.count)) 条")
                    .font(ChogumiTypography.badge.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            } else if let singleVerbText {
                Text(verbatim: singleVerbText)
                    .font(ChogumiTypography.meta.weight(.semibold))
                    .foregroundStyle(leadPresentation.tone.foregroundColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            }
        }

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                authorTitleAndVerb
                if !leadTimeText.isEmpty {
                    Text(verbatim: leadTimeText)
                        .font(ChogumiTypography.badge.monospacedDigit())
                        .foregroundStyle(ChogumiColors.inkTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                authorTitleAndVerb

                Spacer(minLength: ChogumiSpacing.xs)

                if !leadTimeText.isEmpty {
                    Text(verbatim: leadTimeText)
                        .font(ChogumiTypography.badge.monospacedDigit())
                        .foregroundStyle(ChogumiColors.inkTertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(2)
                }
            }
        }
    }
}

// MARK: - 单条动态内容体（覆盖全部 7 种 TimelineShape；作品行先作品，评语齐平封面左缘）

struct TimelineEntryBodyView: View {
    let entry: TimelineDisplayGroup
    let showsInlineVerb: Bool
    let showsItemTime: Bool
    let groupLeadTimeText: String
    let container: AppContainer
    let navigation: CircleNavigationActions
    var zoomSourceID: ChogumiTransitionSourceID? = nil
    var zoomNamespace: Namespace.ID? = nil
    let onOpenDetail: @MainActor () -> Void
    var onOpenDetailFromMenu: (@MainActor () -> Void)? = nil
    let onRequestDelete: @MainActor () -> Void
    var isDeleteConfirmationPresented: Binding<Bool> = .constant(false)
    var onConfirmDelete: (@MainActor () -> Void)? = nil
    let fallbackOpenURL: @MainActor (URL) -> Void

    var body: some View {
        let item = entry.anchor
        let presentation = TimelineItemPresentation.resolve(item)
        let activeReactions = reactionsShownOf(item)
        let primaryTarget = item.targets.first
        let primaryRoute = primaryTarget.flatMap { BgmWeb.parseInAppRoute($0.url) }
        let subItemTimeText = resolvedSubItemTimeText(for: item)
        let handlesSignalsInline = presentation.shape == .subject
            && primaryTarget != nil
            && subjectSegmentSummary(for: primaryTarget!).isEmpty

        entryContentStack(
            item: item,
            presentation: presentation,
            activeReactions: activeReactions,
            subItemTimeText: subItemTimeText,
            handlesSignalsInline: handlesSignalsInline
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture {
            onOpenDetail()
        }
        .accessibilityAction(named: Text(verbatim: "查看动态详情")) {
            onOpenDetail()
        }
        // 无框动态行本身零内边距（外层由群组/个人时间线提供留白），不施加圆角裁切以免切掉左下贴贴图标或齐边封面角。
        .chogumiZoomSource(
            id: zoomSourceID,
            in: zoomNamespace,
            cornerRadius: nil
        )
        .contextMenu {
            Button {
                if let onOpenDetailFromMenu {
                    onOpenDetailFromMenu()
                } else {
                    onOpenDetail()
                }
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "查看动态详情")
                } icon: {
                    Image(systemName: "text.bubble")
                }
            }

            if let primaryRoute {
                Button {
                    navigation.dispatch(primaryRoute)
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "打开关联页面")
                    } icon: {
                        Image(systemName: "arrow.up.right.square")
                    }
                }
            }

            let userKey = userKeyOf(username: item.user?.username ?? "", uid: item.uid)
            Button {
                navigation.onOpenUser(userKey)
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "查看作者主页")
                } icon: {
                    Image(systemName: "person")
                }
            }

            if item.isOwn {
                Divider()
                Button(role: .destructive) {
                    onRequestDelete()
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "删除动态")
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
        .confirmationDialog(
            "删除这条动态？",
            isPresented: isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("删除动态", role: .destructive) {
                onConfirmDelete?()
            }
            Button("取消", role: .cancel) {
                isDeleteConfirmationPresented.wrappedValue = false
            }
        } message: {
            Text(verbatim: "删除后将无法恢复。")
        }
    }

    private func entryContentStack(
        item: TimelineItemBo,
        presentation: TimelineItemPresentation,
        activeReactions: [CommentReactionBo],
        subItemTimeText: String,
        handlesSignalsInline: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            if showsInlineVerb && presentation.shape != .subject {
                subEntryHeaderLine(
                    item: item,
                    presentation: presentation,
                    subItemTimeText: subItemTimeText
                )
            }

            shapeContent(
                item: item,
                presentation: presentation,
                activeReactions: activeReactions,
                subItemTimeText: subItemTimeText,
                showsSignalsInline: handlesSignalsInline
            )

            if !handlesSignalsInline && (!activeReactions.isEmpty || item.replies > 0) {
                quietSignalRow(item: item, reactions: activeReactions)
                    .padding(.top, 2)
            }
        }
    }

    private func resolvedSubItemTimeText(for item: TimelineItemBo) -> String {
        guard showsItemTime else { return "" }
        let raw = ChogumiTextFormatting.relativeTimeText(
            millis: item.createdAtMillis,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )
        return raw == groupLeadTimeText ? "" : raw
    }

    private func subjectSegmentSummary(for target: TimelineTargetBo) -> String {
        let mergedRange: String = if entry.isMerged, let end = entry.episodeEnd {
            TimelineActionFormatting.episodeRangeText(start: entry.episodeStart, end: end)
        } else {
            ""
        }
        let targetSegments = formatTargetSegments(target.segments, isMerged: entry.isMerged)
        return MetaText.joined([mergedRange, targetSegments])
    }

    @ViewBuilder
    private func subEntryHeaderLine(
        item: TimelineItemBo,
        presentation: TimelineItemPresentation,
        subItemTimeText: String
    ) -> some View {
        let batchDetail: String? = if presentation.shape == .strip, item.targets.count > 1 {
            presentation.batchCountText(count: item.targets.count)
        } else {
            nil
        }
        if !presentation.verbLabel.isEmpty || !subItemTimeText.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if !presentation.verbLabel.isEmpty {
                    Text(verbatim: presentation.verbLabel)
                        .font(ChogumiTypography.meta.weight(.semibold))
                        .foregroundStyle(presentation.tone.foregroundColor)
                        .lineLimit(1)
                }

                if let batchDetail, !batchDetail.isEmpty {
                    Text(verbatim: batchDetail)
                        .font(ChogumiTypography.meta.monospacedDigit())
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                if !subItemTimeText.isEmpty {
                    Text(verbatim: subItemTimeText)
                        .font(ChogumiTypography.badge.monospacedDigit())
                        .foregroundStyle(ChogumiColors.inkTertiary)
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private func shapeContent(
        item: TimelineItemBo,
        presentation: TimelineItemPresentation,
        activeReactions: [CommentReactionBo],
        subItemTimeText: String,
        showsSignalsInline: Bool
    ) -> some View {
        switch presentation.shape {
        case .text:
            statusTextContent(item: item)

        case .subject:
            if let target = item.targets.first {
                subjectTargetBlock(
                    item: item,
                    target: target,
                    presentation: presentation,
                    activeReactions: activeReactions,
                    subItemTimeText: subItemTimeText,
                    showsSignalsInline: showsSignalsInline
                )
            } else {
                statusTextContent(item: item)
            }

        case .strip:
            batchPosterStrip(targets: item.targets)

        case .avatars:
            avatarsTargetBlock(targets: item.targets)

        case .titleCard:
            if let target = item.targets.first {
                titleTargetBlock(
                    target: target,
                    itemText: item.text,
                    symbolName: presentation.symbolName
                )
            } else {
                statusTextContent(item: item)
            }

        case .mono:
            if let target = item.targets.first {
                monoTargetBlock(target: target)
            } else {
                statusTextContent(item: item)
            }

        case .line:
            plainTextContent(item: item)
        }
    }

    @ViewBuilder
    private func statusTextContent(item: TimelineItemBo) -> some View {
        let trimmed = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            BBCodeView(
                source: trimmed,
                contentKey: "tl-status-\(String(item.id))",
                textSize: container.preferences?.readingTextSize ?? .standard,
                maskStore: container.bbCodeMaskStore,
                imageAspectCache: container.bbCodeImageAspectCache,
                onRoute: { route in navigation.dispatch(route) },
                onResolveURLRoute: { url in BgmWeb.parseInAppRoute(url.absoluteString) },
                onOpenExternalURL: { url in
                    if let onExternal = navigation.onOpenExternalURL {
                        onExternal(url)
                    } else {
                        fallbackOpenURL(url)
                    }
                }
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func subjectTargetBlock(
        item: TimelineItemBo,
        target: TimelineTargetBo,
        presentation: TimelineItemPresentation,
        activeReactions: [CommentReactionBo],
        subItemTimeText: String,
        showsSignalsInline: Bool
    ) -> some View {
        let subject = target.subject
        let displayTitle = subject?.displayName.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? target.title
        let coverURL = subject?.coverURL ?? target.imageURL
        let segmentSummary = subjectSegmentSummary(for: target)
        let quoteBody = TimelineActionFormatting.subjectQuoteText(for: item, target: target)
        let ratingValue = (item.isOwn || container.resolvedFeatures.publicRatings)
            ? ((target.rating ?? 0) > 0 ? target.rating : nil)
            : nil
        let showsInlineVerbTag = showsInlineVerb && !presentation.verbLabel.isEmpty
        let hasInlineSignals = showsSignalsInline && (!activeReactions.isEmpty || item.replies > 0)
        let hasMetaLine = showsInlineVerbTag
            || !segmentSummary.isEmpty
            || ratingValue != nil
            || hasInlineSignals
            || !subItemTimeText.isEmpty

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            // 先作品：仅左侧 40×54pt 封面承载跳转作品热区，右侧标题/元信息/留白与下方评语均打开动态详情
            HStack(alignment: .center, spacing: 10) {
                subjectPosterJumpButton(
                    subject: subject,
                    target: target,
                    coverURL: coverURL,
                    displayTitle: displayTitle
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: displayTitle)
                        .font(ChogumiTypography.body.weight(.semibold))
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)
                        .multilineTextAlignment(.leading)

                    if hasMetaLine {
                        HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                            if showsInlineVerbTag {
                                Text(verbatim: presentation.verbLabel)
                                    .font(ChogumiTypography.badge.weight(.semibold))
                                    .foregroundStyle(presentation.tone.foregroundColor)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }

                            if !segmentSummary.isEmpty {
                                Text(verbatim: segmentSummary)
                                    .font(ChogumiTypography.meta.monospacedDigit())
                                    .foregroundStyle(ChogumiColors.inkSecondary)
                                    .lineLimit(1)
                            }

                            if let ratingValue {
                                HStack(spacing: 2) {
                                    Image(systemName: "star.fill")
                                        .font(ChogumiTypography.badge)
                                        .foregroundStyle(ChogumiColors.ratingStar)
                                        .accessibilityHidden(true)
                                    Text(verbatim: String(format: "%.0f", ratingValue))
                                        .font(ChogumiTypography.badge.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(ChogumiColors.warning)
                                }
                                .fixedSize(horizontal: true, vertical: false)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Text(verbatim: "评分 \(String(format: "%.0f", ratingValue)) 分"))
                            }

                            if hasInlineSignals {
                                inlineCompactSignals(item: item, reactions: activeReactions)
                            }

                            if !subItemTimeText.isEmpty {
                                Spacer(minLength: ChogumiSpacing.xs)
                                Text(verbatim: subItemTimeText)
                                    .font(ChogumiTypography.badge.monospacedDigit())
                                    .foregroundStyle(ChogumiColors.inkTertiary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // 评语置于封面下方，2pt 竖线左缘与封面左缘、作者名严格齐平（x = 64pt）
            if !quoteBody.isEmpty {
                flushLeftQuoteBlock(quoteBody, contentKey: "tl-note-\(String(item.id))")
            }
        }
    }

    private func subjectPosterJumpButton(
        subject: SubjectBo?,
        target: TimelineTargetBo,
        coverURL: String?,
        displayTitle: String
    ) -> some View {
        Button {
            if let subject {
                navigation.onOpenSubject(subject.id)
            } else {
                navigation.openRawURL(target.url, fallbackOpenURL: fallbackOpenURL)
            }
        } label: {
            SubjectPoster(
                rawURL: coverURL,
                quality: container.preferences?.coverQuality ?? .default,
                cornerRadius: TimelineLayoutMetrics.subjectPosterCornerRadius,
                aspectRatio: TimelineLayoutMetrics.subjectPosterSize.width
                    / TimelineLayoutMetrics.subjectPosterSize.height,
                showsBorder: true,
                maxPixelSize: 160
            ) {
                EmptyView()
            }
            .frame(
                width: TimelineLayoutMetrics.subjectPosterSize.width,
                height: TimelineLayoutMetrics.subjectPosterSize.height
            )
            .contentShape(ChogumiCornerShape(radius: TimelineLayoutMetrics.subjectPosterCornerRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "打开作品：\(displayTitle)"))
    }

    private func flushLeftQuoteBlock(_ text: String, contentKey: String) -> some View {
        HStack(alignment: .top, spacing: ChogumiSpacing.xs) {
            Capsule()
                .fill(ChogumiColors.strokeStrong)
                .frame(width: TimelineLayoutMetrics.quoteBarWidth)

            BBCodeView(
                source: text,
                contentKey: contentKey,
                textSize: .small,
                readingRole: .compact,
                maskStore: container.bbCodeMaskStore,
                imageAspectCache: container.bbCodeImageAspectCache,
                onRoute: { route in navigation.dispatch(route) },
                onResolveURLRoute: { url in BgmWeb.parseInAppRoute(url.absoluteString) },
                onOpenExternalURL: { url in
                    if let onExternal = navigation.onOpenExternalURL {
                        onExternal(url)
                    } else {
                        fallbackOpenURL(url)
                    }
                }
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func batchPosterStrip(targets: [TimelineTargetBo]) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: ChogumiSpacing.xs) {
                ForEach(Array(targets.enumerated()), id: \.offset) { _, target in
                    let subject = target.subject
                    let title = subject?.displayName.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                        ?? target.title
                    Button {
                        if let subject {
                            navigation.onOpenSubject(subject.id)
                        } else {
                            navigation.openRawURL(target.url, fallbackOpenURL: fallbackOpenURL)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                            SubjectPoster(
                                rawURL: subject?.coverURL ?? target.imageURL,
                                quality: container.preferences?.coverQuality ?? .default,
                                cornerRadius: TimelineLayoutMetrics.subjectPosterCornerRadius,
                                aspectRatio: TimelineLayoutMetrics.stripPosterSize.width
                                    / TimelineLayoutMetrics.stripPosterSize.height,
                                showsBorder: true,
                                maxPixelSize: 200
                            ) {
                                EmptyView()
                            }
                            .frame(
                                width: TimelineLayoutMetrics.stripPosterSize.width,
                                height: TimelineLayoutMetrics.stripPosterSize.height
                            )

                            Text(verbatim: title)
                                .font(ChogumiTypography.badge)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                                .lineLimit(1)
                                .frame(width: TimelineLayoutMetrics.stripPosterSize.width, alignment: .leading)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .chogumiWheelSwipeExcluded()
    }

    private func avatarsTargetBlock(targets: [TimelineTargetBo]) -> some View {
        let avatarItems: [StackedAvatarItem] = targets.prefix(4).enumerated().map { idx, target in
            let url = target.imageURL
                .flatMap { container.mediaURLResolver.coverURL(raw: $0, quality: .default, widthPx: 96) ?? URL(string: $0) }
            return StackedAvatarItem(
                id: "\(idx)-\(target.url)",
                url: url,
                fallbackInitial: target.title,
                seed: target.title.hashValue
            )
        }
        let names = targets.map(\.title).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let namesSummary: String = if names.count <= 3 {
            names.joined(separator: "、")
        } else {
            "\(names.prefix(3).joined(separator: "、")) 等 \(String(names.count)) 位"
        }

        return HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            Button {
                if let first = targets.first {
                    navigation.openRawURL(first.url, fallbackOpenURL: fallbackOpenURL)
                }
            } label: {
                StackedAvatarCluster(
                    items: avatarItems,
                    avatarSize: TimelineLayoutMetrics.stackedAvatarSize,
                    maxVisible: 4,
                    ringColor: ChogumiColors.canvas
                )
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: targets.first.map { "查看 \($0.title) 主页" } ?? "查看好友主页"))

            Text(verbatim: namesSummary)
                .font(ChogumiTypography.body.weight(.medium))
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 0)
        }
    }

    private func titleTargetBlock(
        target: TimelineTargetBo,
        itemText: String,
        symbolName: String?
    ) -> some View {
        let shape = ChogumiCornerShape(radius: TimelineLayoutMetrics.embedCardRadius)
        let parsedRoute = BgmWeb.parseInAppRoute(target.url)
        let isGroupTarget: String? = if case .group(let name) = parsedRoute { name } else { nil }
        let segmentMeta = formatTargetSegments(target.segments, isMerged: false)
        let excerpt = excerptOf(target.description).nilIfEmpty
            ?? itemText.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty

        return HStack(alignment: .center, spacing: 10) {
            if let groupKey = isGroupTarget {
                Button {
                    navigation.openRawURL(target.url, fallbackOpenURL: fallbackOpenURL)
                } label: {
                    ChogumiGroupIconView(
                        rawURL: target.imageURL,
                        title: target.title,
                        seedKey: groupKey,
                        size: TimelineLayoutMetrics.leadingBlockSize,
                        cornerRadius: TimelineLayoutMetrics.leadingBlockRadius
                    )
                    .contentShape(ChogumiCornerShape(radius: TimelineLayoutMetrics.leadingBlockRadius))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "进入小组：\(target.title)"))
            } else if let symbolName, !symbolName.isEmpty {
                let iconShape = ChogumiCornerShape(radius: TimelineLayoutMetrics.leadingBlockRadius)
                Button {
                    navigation.openRawURL(target.url, fallbackOpenURL: fallbackOpenURL)
                } label: {
                    ZStack {
                        iconShape.fill(ChogumiColors.surface)
                        Image(systemName: symbolName)
                            .font(ChogumiTypography.body.weight(.semibold))
                            .foregroundStyle(ChogumiColors.accent)
                            .accessibilityHidden(true)
                    }
                    .frame(
                        width: TimelineLayoutMetrics.leadingBlockSize,
                        height: TimelineLayoutMetrics.leadingBlockSize
                    )
                    .overlay {
                        iconShape.strokeBorder(
                            ChogumiColors.strokeSubtle,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                    }
                    .contentShape(iconShape)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "打开：\(target.title)"))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: target.title)
                    .font(ChogumiTypography.body.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if !segmentMeta.isEmpty {
                    Text(verbatim: segmentMeta)
                        .font(ChogumiTypography.badge.monospacedDigit())
                        .foregroundStyle(ChogumiColors.inkTertiary)
                        .lineLimit(1)
                } else if let excerpt {
                    Text(verbatim: excerpt)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, ChogumiSpacing.sm)
        .padding(.vertical, 10)
        .background(ChogumiColors.elevated, in: shape)
        .overlay {
            shape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        }
    }

    private func monoTargetBlock(target: TimelineTargetBo) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Button {
                navigation.openRawURL(target.url, fallbackOpenURL: fallbackOpenURL)
            } label: {
                MonoCircularAvatarView(
                    rawURL: target.imageURL,
                    name: target.title,
                    seed: target.url.hashValue,
                    size: TimelineLayoutMetrics.leadingBlockSize
                )
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "打开人物：\(target.title)"))

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: target.title)
                    .font(ChogumiTypography.body.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                let desc = target.description.trimmingCharacters(in: .whitespacesAndNewlines)
                if !desc.isEmpty {
                    Text(verbatim: desc)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func plainTextContent(item: TimelineItemBo) -> some View {
        let body = item.text.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? item.targets.first?.title.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ""
        if !body.isEmpty {
            Text(verbatim: body)
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineLimit(4)
                .multilineTextAlignment(.leading)
        }
    }

    private func inlineCompactSignals(
        item: TimelineItemBo,
        reactions: [CommentReactionBo]
    ) -> some View {
        HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            ForEach(reactions.prefix(TimelineLayoutMetrics.maxCardReactions), id: \.value) { reaction in
                HStack(spacing: 2) {
                    CommentSmileyGraphicView(
                        reactionValue: reaction.value,
                        size: TimelineLayoutMetrics.inlineSmileySize
                    )
                    Text(verbatim: String(reaction.count))
                        .font(ChogumiTypography.badge.monospacedDigit())
                        .foregroundStyle(reaction.selected ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            if reactions.count > TimelineLayoutMetrics.maxCardReactions {
                Text(verbatim: "+\(String(reactions.count - TimelineLayoutMetrics.maxCardReactions))")
                    .font(ChogumiTypography.badge.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .fixedSize(horizontal: true, vertical: false)
            }

            if item.replies > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "bubble.right")
                        .font(ChogumiTypography.badge)
                        .accessibilityHidden(true)
                    Text(verbatim: String(item.replies))
                        .font(ChogumiTypography.badge.monospacedDigit())
                }
                .foregroundStyle(ChogumiColors.inkSecondary)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private func quietSignalRow(
        item: TimelineItemBo,
        reactions: [CommentReactionBo]
    ) -> some View {
        HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            if !reactions.isEmpty {
                HStack(spacing: ChogumiSpacing.xs) {
                    ForEach(reactions.prefix(TimelineLayoutMetrics.maxCardReactions + 1), id: \.value) { reaction in
                        HStack(spacing: 3) {
                            CommentSmileyGraphicView(
                                reactionValue: reaction.value,
                                size: TimelineLayoutMetrics.inlineSmileySize
                            )
                            Text(verbatim: String(reaction.count))
                                .font(ChogumiTypography.badge.monospacedDigit())
                                .foregroundStyle(reaction.selected ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                        }
                        .padding(.horizontal, reaction.selected ? 6 : 0)
                        .padding(.vertical, reaction.selected ? 2 : 0)
                        .background(
                            reaction.selected ? ChogumiColors.accentSoft : Color.clear,
                            in: .capsule
                        )
                    }
                    if reactions.count > TimelineLayoutMetrics.maxCardReactions + 1 {
                        Text(verbatim: "+\(String(reactions.count - TimelineLayoutMetrics.maxCardReactions - 1))")
                            .font(ChogumiTypography.badge.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkTertiary)
                    }
                }
            }

            Spacer(minLength: 0)

            if item.replies > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "bubble.right")
                        .font(ChogumiTypography.badge)
                        .accessibilityHidden(true)
                    Text(verbatim: String(item.replies))
                        .font(ChogumiTypography.badge.monospacedDigit())
                }
                .foregroundStyle(ChogumiColors.inkSecondary)
            }
        }
    }

    private func formatTargetSegments(_ segments: [TimelineSegmentBo], isMerged: Bool) -> String {
        var parts: [String] = []
        for segment in segments {
            switch segment {
            case .groupMembers(let count) where count > 0:
                parts.append(CommunityPresentation.membersCountText(count))
            case .indexTotal(let count) where count > 0:
                parts.append("共 \(String(count)) 项")
            case .progressBatch(let epsTotal, let epsUpdate, let volsTotal, let volsUpdate):
                let formatted = TimelineActionFormatting.progressBatchText(
                    epsTotal: epsTotal,
                    epsUpdate: epsUpdate,
                    volsTotal: volsTotal,
                    volsUpdate: volsUpdate
                )
                if !formatted.isEmpty {
                    parts.append(formatted)
                }
            case .episodeProgress(let sort, let name):
                if !isMerged {
                    let ep = "第 \(ChogumiTextFormatting.episodeBadgeText(sort)) 话"
                    let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    parts.append(cleanName.isEmpty ? ep : "\(ep) \(cleanName)")
                }
            default:
                break
            }
        }
        return MetaText.joined(parts)
    }
}

// MARK: - 无框高密度同构动态骨架列表

struct TimelineSkeletonListView: View {
    var count: Int = TimelineLayoutMetrics.skeletonGroupCount

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<max(1, count), id: \.self) { index in
                if index > 0 {
                    ChogumiFeatheredDivider(
                        leadingInset: TimelineLayoutMetrics.contentLeadingInset,
                        trailingInset: TimelineLayoutMetrics.horizontalMargin
                    )
                }

                HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                    Circle()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(
                            width: TimelineLayoutMetrics.authorAvatarSize,
                            height: TimelineLayoutMetrics.authorAvatarSize
                        )
                        .padding(.top, 2)

                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        HStack(spacing: ChogumiSpacing.xs) {
                            Capsule()
                                .fill(ChogumiColors.skeletonFill)
                                .frame(width: 84, height: 13)
                            Capsule()
                                .fill(ChogumiColors.skeletonFill.opacity(0.75))
                                .frame(width: 36, height: 12)
                            Spacer(minLength: 0)
                            Capsule()
                                .fill(ChogumiColors.skeletonFill.opacity(0.65))
                                .frame(width: 44, height: 10)
                        }

                        if index.isMultiple(of: 2) {
                            HStack(alignment: .center, spacing: 10) {
                                ChogumiCornerShape(radius: TimelineLayoutMetrics.subjectPosterCornerRadius)
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(
                                        width: TimelineLayoutMetrics.subjectPosterSize.width,
                                        height: TimelineLayoutMetrics.subjectPosterSize.height
                                    )
                                VStack(alignment: .leading, spacing: 6) {
                                    Capsule()
                                        .fill(ChogumiColors.skeletonFill)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 14)
                                    Capsule()
                                        .fill(ChogumiColors.skeletonFill.opacity(0.75))
                                        .frame(width: 120, height: 11)
                                }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                Capsule()
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 13)
                                Capsule()
                                    .fill(ChogumiColors.skeletonFill.opacity(0.75))
                                    .frame(width: 196, height: 13)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, TimelineLayoutMetrics.horizontalMargin)
                .padding(.vertical, TimelineLayoutMetrics.groupVerticalPadding)
            }
        }
        .accessibilityHidden(true)
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
