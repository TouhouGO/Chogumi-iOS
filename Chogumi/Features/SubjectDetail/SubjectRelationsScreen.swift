import ChogumiData
import ChogumiModel
import ChogumiUI
import Observation
import SwiftUI

// MARK: - 二级纵深页 ③ 关联作品（按 主线 / 衍生 / 音乐与周边 / 客串与其他 四大权重分组 3 列 3:4 竖版海报）

@Observable
@MainActor
private final class SubjectRelationsScreenModel {
    let subjectId: Int
    let container: AppContainer
    let markOrigin = MarkOrigin()

    private(set) var relationsLoad: Load<[SubjectRelationBo]> = .pending
    private(set) var collectionMarks = CollectionMarks()

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var relationsTask: Task<Void, Never>?
    @ObservationIgnored private var marksTask: Task<Void, Never>?

    init(subjectId: Int, container: AppContainer) {
        self.subjectId = subjectId
        self.container = container
    }

    isolated deinit {
        relationsTask?.cancel()
        marksTask?.cancel()
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        triggerLoadRelations(refresh: false)
        observeMarks()
    }

    func triggerLoadRelations(refresh: Bool) {
        Task { [weak self] in
            await self?.loadRelations(refresh: refresh)
        }
    }

    func loadRelations(refresh: Bool) async {
        relationsTask?.cancel()
        let repo = container.subjectRepository
        let id = subjectId
        let task = Task { [weak self] in
            for await next in repo.getRelations(subjectId: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                if let hiddenFailure = self.relationsLoad.hiddenFailure(of: next),
                   hiddenFailure != .sessionChanged,
                   hiddenFailure != .notLoggedIn {
                    self.container.failureNotices.post(failure: hiddenFailure)
                }
                self.relationsLoad = self.relationsLoad.advance(to: next)
            }
        }
        relationsTask = task
        await task.value
    }

    private func observeMarks() {
        marksTask?.cancel()
        let markCoordinator = container.collectionMarkCoordinator
        marksTask = Task { [weak self] in
            let stream = markCoordinator.observeMarks()
            for await marks in stream {
                guard !Task.isCancelled, let self else { break }
                self.collectionMarks = marks
            }
        }
    }
}

struct SubjectRelationsScreen: View {
    let subjectId: Int
    let container: AppContainer
    let navigation: SubjectNavigationActions

    @State private var model: SubjectRelationsScreenModel
    @State private var collectionEditTarget: CollectionEditTarget?

    init(
        subjectId: Int,
        container: AppContainer,
        navigation: SubjectNavigationActions = .noop
    ) {
        self.subjectId = subjectId
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: SubjectRelationsScreenModel(subjectId: subjectId, container: container))
    }

    var body: some View {
        let features = container.resolvedFeatures
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: ChogumiSpacing.sm, alignment: .top),
            count: SubjectDetailMetrics.posterGridColumns
        )

        Group {
            switch model.relationsLoad {
            case .pending:
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.loadRelations(refresh: true) }
                ) {
                    ProgressView()
                }

            case .failed(let failure):
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.loadRelations(refresh: true) }
                ) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.triggerLoadRelations(refresh: true) }
                    )
                }

            case .ready(let relations, _):
                let sections = relationWeightSections(relations: relations)
                if sections.isEmpty {
                    PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.loadRelations(refresh: true) }
                ) {
                        EmptyWireframeView(
                            style: .grid,
                            title: "暂无关联作品",
                            message: "该条目尚未录入相关联的原作、续作或衍生条目。"
                        )
                    }
                } else {
                    ScrollView(.vertical) {
                        LazyVStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
                            ForEach(sections) { section in
                                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                                    SubjectRailSectionHeader(
                                        title: section.title,
                                        trailingDetail: "\(String(section.items.count)) 部"
                                    )

                                    LazyVGrid(columns: columns, spacing: ChogumiSpacing.md) {
                                        ForEach(section.items) { card in
                                            SubjectPosterBadgeCard(
                                                subjectId: card.relation.id,
                                                subjectType: card.relation.type,
                                                title: card.relation.displayName,
                                                rawCoverURL: card.relation.images?.posterURL,
                                                badgeText: card.badgeText,
                                                ratingScore: card.relation.score,
                                                cardWidth: nil,
                                                features: features,
                                                marks: model.collectionMarks,
                                                origin: model.markOrigin,
                                                container: container,
                                                zoomSurface: "subjectRelations.\(section.title)",
                                                onTap: {
                                                    SubjectCoverHintCache.shared.record(
                                                        subjectId: card.relation.id,
                                                        coverURL: card.relation.images?.posterURL,
                                                        displayName: card.relation.displayName
                                                    )
                                                    navigation.openSubject(id: card.relation.id)
                                                },
                                                onEditCollection: {
                                                    collectionEditTarget = CollectionEditTarget(id: card.relation.id)
                                                }
                                            )
                                        }
                                    }
                                    .padding(.horizontal, ChogumiSpacing.md)
                                }
                            }
                        }
                        .padding(.top, ChogumiSpacing.sm)
                        .padding(.bottom, ChogumiSpacing.xxl)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    .chogumiCanvasBackground()
                    .refreshable {
                        await model.loadRelations(refresh: true)
                    }
                }
            }
        }
        .navigationTitle(Text(verbatim: "关联作品"))
        .navigationBarTitleDisplayMode(.inline)
        .collectionEditSheet(target: $collectionEditTarget, container: container)
        .task(id: subjectId) {
            model.startIfNeeded()
        }
    }
}
