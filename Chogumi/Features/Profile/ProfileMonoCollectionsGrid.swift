import ChogumiModel
import ChogumiUI
import SwiftUI

/// 收藏页与角色人物归档共用的网格、状态反馈和分页入口。
struct ProfileMonoCollectionsGrid: View {
    let model: UserCollectionsViewModel
    let navigation: ProfileNavigationActions
    let surface: String
    let topSpacing: CGFloat

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch model.selectedDomain {
        case .character:
            grid(model.characters, type: .character, name: \.name, avatarURL: { $0.images?.avatarURL })
        case .person:
            grid(model.persons, type: .person, name: \.name, avatarURL: { $0.images?.avatarURL })
        case .subject:
            EmptyView()
        }
    }

    private func grid<Item: Identifiable & Sendable>(
        _ list: PagedList<Item>,
        type: MonoType,
        name: KeyPath<Item, String>,
        avatarURL: @escaping (Item) -> String?
    ) -> some View where Item.ID == Int {
        let domain: ProfileShelfDomain = type == .character ? .character : .person
        let isEmpty = list.items.isEmpty
        return ZStack {
            if list.isLoading && isEmpty {
                ScrollView(.vertical) {
                    profilePersonGridSkeleton(isAccessibilitySize: dynamicTypeSize.isAccessibilitySize, topSpacing: topSpacing)
                        .padding(.bottom, ChogumiSpacing.xxl)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            } else if let failure = list.error, isEmpty {
                PageStateScrollStage(canvasColor: nil, onRefresh: { await model.refreshActive() }) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.retryActive() }
                    )
                }
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            } else if list.isConfirmedEmpty {
                PageStateScrollStage(canvasColor: nil, onRefresh: { await model.refreshActive() }) {
                    EmptyWireframeView(
                        style: .grid,
                        title: type == .character ? "暂无收藏角色" : "暂无收藏人物",
                        message: type == .character ? "收藏喜欢的角色后会出现在这里。" : "收藏喜欢的声优或创作者后会出现在这里。"
                    )
                }
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            } else {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        profilePersonGrid(isAccessibilitySize: dynamicTypeSize.isAccessibilitySize, topSpacing: topSpacing) { avatarSize in
                            ForEach(list.items) { item in
                                let portrait = avatarURL(item)
                                let displayName = item[keyPath: name]
                                ChogumiPersonGridItem(
                                    avatarURL: portrait,
                                    displayName: displayName,
                                    seed: item.id,
                                    avatarSize: avatarSize,
                                    features: model.features,
                                    zoomTarget: .mono(type: type, id: item.id),
                                    zoomSurface: "\(surface).\(type.rawValue)"
                                ) {
                                    MonoPortraitHintCache.shared.record(
                                        type: type, id: item.id, portraitURL: portrait, name: displayName
                                    )
                                    navigation.openMono(type: type, id: item.id)
                                }
                                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                            }
                        }
                        ChogumiPaginationFooter(list: list) {
                            model.loadMore(for: domain, expectedStatus: nil)
                        }
                    }
                    .padding(.bottom, ChogumiSpacing.xxl)
                    .animation(reduceMotion ? nil : ChogumiMotion.tapPlace, value: model.ownLocalMutationVersion)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .refreshable { await model.refreshActive() }
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
            value: isEmpty
        )
    }
}
