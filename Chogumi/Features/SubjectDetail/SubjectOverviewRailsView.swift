import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 轨道 ② 登场角色圆形头像横排（58×58pt 圆形头像，仅显示角色定位副标题）

struct SubjectCastOverviewRailView: View {
    let charactersLoad: Load<[RelatedCharacterBo]>
    let personsLoad: Load<[RelatedPersonBo]>
    let onSelectCharacter: @MainActor (Int) -> Void
    let onOpenPeople: @MainActor () -> Void
    let onRetry: @MainActor () -> Void

    var body: some View {
        let characters = charactersLoad.valueOrNil ?? []
        let persons = personsLoad.valueOrNil ?? []
        let totalCount = characters.count + Set(persons.map(\.id)).count

        switch charactersLoad {
        case .pending where characters.isEmpty:
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                SubjectRailSectionHeader(title: "登场角色")
                ScrollView(.horizontal) {
                    HStack(spacing: ChogumiSpacing.md) {
                        ForEach(0..<5, id: \.self) { _ in
                            VStack(spacing: ChogumiSpacing.xs) {
                                Circle()
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(
                                        width: SubjectDetailMetrics.castAvatarSize,
                                        height: SubjectDetailMetrics.castAvatarSize
                                    )
                                Capsule()
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(width: 48, height: 12)
                            }
                            .frame(width: SubjectDetailMetrics.castRailItemWidth)
                        }
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                }
                .scrollIndicators(.hidden)
            }
            .accessibilityHidden(true)

        case .failed(let failure) where characters.isEmpty && persons.isEmpty:
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                SubjectRailSectionHeader(title: "登场角色")
                SectionFailureView(failure: failure, onRetry: onRetry)
            }

        default:
            if !characters.isEmpty {
                let preview = Array(characters.prefix(SubjectDetailMetrics.castPreviewLimit))
                let trailingLabel = totalCount > 0 ? "角色与制作 \(String(totalCount))" : "角色与制作"

                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    SubjectRailSectionHeader(
                        title: "登场角色",
                        trailingTitle: trailingLabel,
                        onTrailingTap: onOpenPeople
                    )

                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                            ForEach(preview) { character in
                                Button {
                                    MonoPortraitHintCache.shared.record(
                                        type: .character,
                                        id: character.id,
                                        portraitURL: character.images?.avatarURL,
                                        name: character.displayName
                                    )
                                    onSelectCharacter(character.id)
                                } label: {
                                    VStack(spacing: ChogumiSpacing.xs) {
                                        MonoCircularAvatarView(
                                            rawURL: character.images?.avatarURL,
                                            name: character.displayName,
                                            seed: character.id,
                                            size: SubjectDetailMetrics.castAvatarSize
                                        )

                                        VStack(spacing: 2) {
                                            Text(verbatim: character.displayName)
                                                .font(ChogumiTypography.badge)
                                                .foregroundStyle(ChogumiColors.inkPrimary)
                                                .lineLimit(1)

                                            if let roleLabel = character.role?.displayLabel {
                                                Text(verbatim: roleLabel)
                                                    .font(ChogumiTypography.meta)
                                                    .foregroundStyle(ChogumiColors.inkSecondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                    .frame(width: SubjectDetailMetrics.castRailItemWidth)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .chogumiCardZoomSource(
                                    target: .mono(type: .character, id: character.id),
                                    surface: "subjectDetail.castRail",
                                    cornerRadius: ChogumiRadius.md,
                                    background: nil
                                )
                            }
                        }
                        .padding(.horizontal, ChogumiSpacing.md)
                    }
                    .scrollIndicators(.hidden)
                }
            } else if !persons.isEmpty {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    SubjectRailSectionHeader(
                        title: "制作人员",
                        trailingTitle: "全部 \(String(Set(persons.map(\.id)).count))",
                        onTrailingTap: onOpenPeople
                    )
                }
            }
        }
    }
}

// MARK: - 轨道 ③ 关联作品与系列 3:4 竖版带角标海报横排

struct SubjectRelationsOverviewRailView: View {
    let currentSubject: SubjectBo
    let relationsLoad: Load<[SubjectRelationBo]>
    let series: SubjectSeries?
    let features: AppFeatures
    let marks: CollectionMarks
    let origin: MarkOrigin
    let container: AppContainer
    let onSelectSubject: @MainActor (Int) -> Void
    let onOpenAllRelations: @MainActor () -> Void
    let onEditCollection: @MainActor (CollectionEditTarget) -> Void
    let onRetry: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
            relationsBlock

            if let series, !series.isEmpty {
                seriesBlock(series)
            }
        }
    }

    @ViewBuilder
    private var relationsBlock: some View {
        switch relationsLoad {
        case .pending:
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                SubjectRailSectionHeader(title: "关联作品")
                ScrollView(.horizontal) {
                    HStack(spacing: ChogumiSpacing.sm) {
                        ForEach(0..<4, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                                ChogumiCornerShape(radius: ChogumiRadius.md)
                                    .fill(ChogumiColors.skeletonFill)
                                    .aspectRatio(SubjectDetailMetrics.relationPosterAspectRatio, contentMode: .fit)
                                Capsule()
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(width: 84, height: 12)
                            }
                            .frame(width: SubjectDetailMetrics.relationCardWidth)
                        }
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                }
                .scrollIndicators(.hidden)
            }
            .accessibilityHidden(true)

        case .failed(let failure):
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                SubjectRailSectionHeader(title: "关联作品")
                SectionFailureView(failure: failure, onRetry: onRetry)
            }

        case .ready(let relations, _):
            let cards = overviewRelationCards(relations: relations)
            if !cards.isEmpty {
                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    SubjectRailSectionHeader(
                        title: "关联作品",
                        trailingTitle: "全部 \(String(relations.count))",
                        onTrailingTap: onOpenAllRelations
                    )

                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                            ForEach(cards) { card in
                                SubjectPosterBadgeCard(
                                    subjectId: card.relation.id,
                                    subjectType: card.relation.type,
                                    title: card.relation.displayName,
                                    rawCoverURL: card.relation.images?.posterURL,
                                    badgeText: card.badgeText,
                                    ratingScore: card.relation.score,
                                    features: features,
                                    marks: marks,
                                    origin: origin,
                                    container: container,
                                    zoomSurface: "subjectDetail.relationsRail",
                                    onTap: {
                                        SubjectCoverHintCache.shared.record(
                                            subjectId: card.relation.id,
                                            coverURL: card.relation.images?.posterURL,
                                            displayName: card.relation.displayName
                                        )
                                        onSelectSubject(card.relation.id)
                                    },
                                    onEditCollection: {
                                        onEditCollection(CollectionEditTarget(id: card.relation.id))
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

    @ViewBuilder
    private func seriesBlock(_ series: SubjectSeries) -> some View {
        let items = seriesCardItems(current: currentSubject, series: series)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                SubjectRailSectionHeader(
                    title: "系列脉络",
                    trailingDetail: "共 \(String(items.count)) 部"
                )

                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                        ForEach(items) { item in
                            SubjectPosterBadgeCard(
                                subjectId: item.id,
                                subjectType: item.subjectType,
                                title: item.title,
                                rawCoverURL: item.coverURL,
                                badgeText: item.badgeText,
                                ratingScore: item.score,
                                isCurrentSubject: item.isCurrentSubject,
                                features: features,
                                marks: marks,
                                origin: origin,
                                container: container,
                                zoomSurface: "subjectDetail.seriesRail",
                                onTap: {
                                    if !item.isCurrentSubject {
                                        SubjectCoverHintCache.shared.record(
                                            subjectId: item.id,
                                            coverURL: item.coverURL,
                                            displayName: item.title
                                        )
                                        onSelectSubject(item.id)
                                    }
                                },
                                onEditCollection: {
                                    onEditCollection(
                                        CollectionEditTarget(
                                            id: item.id,
                                            fallbackSubject: item.isCurrentSubject ? currentSubject : nil
                                        )
                                    )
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
