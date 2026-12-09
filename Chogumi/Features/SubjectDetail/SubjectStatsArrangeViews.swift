import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 原生整理列表（零行内按钮：系统右侧拖拽把手 + 原生左滑移除 + 轻点编辑）

struct SubjectStatsArrangeListView: View {
    let model: SubjectStatsViewModel
    let subject: SubjectBo
    let onEditModule: @MainActor (StatsModule) -> Void

    @State private var isResetConfirmPresented = false

    var body: some View {
        let rows = model.arrangeableModules
        let available = model.availableData

        List {
            Section {
                ForEach(rows) { module in
                    arrangeRow(module: module, available: available)
                        .deleteDisabled(true)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                model.hideModuleFireAndForget(module)
                            } label: {
                                SwiftUI.Label {
                                    Text(verbatim: "移除")
                                } icon: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                        .listRowBackground(ChogumiColors.elevated)
                }
                .onMove { fromOffsets, toOffset in
                    model.moveVisibleModules(fromOffsets: fromOffsets, toOffset: toOffset)
                }
            } header: {
                Text(verbatim: "当前展示的透视模块")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            } footer: {
                Text(verbatim: "拖动右侧把手调整顺序，轻点模块可改名或切换画法，左滑可移出页面。")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }

            Section {
                Button(role: .destructive) {
                    isResetConfirmPresented = true
                } label: {
                    HStack(spacing: ChogumiSpacing.sm) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(ChogumiTypography.body.weight(.semibold))
                            .accessibilityHidden(true)
                        Text(verbatim: "恢复默认透视布局")
                            .font(ChogumiTypography.body.weight(.semibold))
                    }
                    .foregroundStyle(ChogumiColors.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .confirmationDialog(
                    Text(verbatim: "恢复默认透视布局？"),
                    isPresented: $isResetConfirmPresented,
                    titleVisibility: .visible
                ) {
                    Button(role: .destructive) {
                        model.resetDefaultLayout()
                    } label: {
                        Text(verbatim: "恢复默认")
                    }
                    Button(role: .cancel) {} label: {
                        Text(verbatim: "取消")
                    }
                } message: {
                    Text(verbatim: "所有自定义排序、改名与画法选择都将重置为默认配置。")
                }
                .listRowBackground(ChogumiColors.elevated)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiCanvasBackground()
        .environment(\.editMode, .constant(.active))
    }

    private func arrangeRow(module: StatsModule, available: Set<StatsData>) -> some View {
        let title = PreferencesAndStatsDisplayText.moduleTitle(for: module, subjectType: subject.type)
        let drawingLabel = PreferencesAndStatsDisplayText.label(for: module.drawing)
        let dependencyReady = model.dependencyState(for: module.data) == .ready
        let unavailableNote: String? = (dependencyReady && !available.contains(module.data))
            ? "当前条目无数据"
            : nil
        let detailParts = [drawingLabel] + (unavailableNote.map { [$0] } ?? [])

        return Button {
            onEditModule(module)
        } label: {
            HStack(spacing: ChogumiSpacing.sm) {
                ZStack {
                    ChogumiCornerShape(radius: ChogumiRadius.sm)
                        .fill(ChogumiColors.surface)
                    Image(systemName: PreferencesAndStatsDisplayText.symbolName(for: module.data))
                        .font(ChogumiTypography.body.weight(.semibold))
                        .foregroundStyle(ChogumiColors.accent)
                }
                .frame(
                    width: SubjectStatsMetrics.arrangeLeadingIconSide,
                    height: SubjectStatsMetrics.arrangeLeadingIconSide
                )
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    MetaText(
                        detailParts,
                        font: ChogumiTypography.meta,
                        color: ChogumiColors.inkSecondary,
                        lineLimit: 1
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, ChogumiSpacing.xxs)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(verbatim: "轻点编辑此模块，左滑可移除"))
    }
}

// MARK: - 添加透视模块半屏页

struct StatsModuleAddSheet: View {
    let model: SubjectStatsViewModel
    let subjectType: SubjectType

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let activeCounts = Dictionary(
            grouping: model.arrangeableModules,
            by: \.data
        ).mapValues(\.count)

        let inactiveData = StatsData.allCases.filter { (activeCounts[$0] ?? 0) == 0 }
        let activeData = StatsData.allCases.filter { (activeCounts[$0] ?? 0) > 0 }

        NavigationStack {
            List {
                if !inactiveData.isEmpty {
                    Section {
                        ForEach(inactiveData, id: \.self) { data in
                            addModuleRow(data: data, activeCount: 0)
                        }
                    } header: {
                        Text(verbatim: "可添加的统计维度")
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                }

                if !activeData.isEmpty {
                    Section {
                        ForEach(activeData, id: \.self) { data in
                            addModuleRow(data: data, activeCount: activeCounts[data] ?? 1)
                        }
                    } header: {
                        Text(verbatim: "已在页面中")
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    } footer: {
                        Text(verbatim: "拥有多种画法的维度可以重复添加，并用不同图表样式并列展示。部分维度在当前条目缺乏数据时会自动折叠。")
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .chogumiCanvasBackground()
            .navigationTitle(Text(verbatim: "添加透视模块"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: "关闭")
                        } icon: {
                            Image(systemName: "xmark")
                        }
                        .labelStyle(.iconOnly)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func addModuleRow(data: StatsData, activeCount: Int) -> some View {
        let title = PreferencesAndStatsDisplayText.title(for: data, subjectType: subjectType)
        let styleLabels = data.drawings.map(PreferencesAndStatsDisplayText.label(for:))
        let detailParts = activeCount > 0 ? ["已展示 \(String(activeCount)) 份"] + styleLabels : styleLabels
        let canAddAnother = activeCount == 0 || data.drawings.count > 1

        return Button {
            guard canAddAnother else { return }
            model.addOrShowModule(data: data)
        } label: {
            HStack(spacing: ChogumiSpacing.sm) {
                ZStack {
                    ChogumiCornerShape(radius: ChogumiRadius.sm)
                        .fill(ChogumiColors.surface)
                    Image(systemName: PreferencesAndStatsDisplayText.symbolName(for: data))
                        .font(ChogumiTypography.body.weight(.semibold))
                        .foregroundStyle(canAddAnother ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                }
                .frame(
                    width: SubjectStatsMetrics.addSheetLeadingIconSide,
                    height: SubjectStatsMetrics.addSheetLeadingIconSide
                )
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    MetaText(
                        detailParts,
                        font: ChogumiTypography.meta,
                        color: ChogumiColors.inkSecondary,
                        lineLimit: 1
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if activeCount == 0 {
                    Image(systemName: "plus.circle.fill")
                        .font(ChogumiTypography.sectionTitle)
                        .foregroundStyle(ChogumiColors.accent)
                        .accessibilityLabel(Text(verbatim: "添加\(title)"))
                } else if canAddAnother {
                    Image(systemName: "plus.circle")
                        .font(ChogumiTypography.sectionTitle)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .accessibilityLabel(Text(verbatim: "再添一份\(title)"))
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .font(ChogumiTypography.sectionTitle)
                        .foregroundStyle(ChogumiColors.positive)
                        .accessibilityLabel(Text(verbatim: "已添加\(title)"))
                }
            }
            .padding(.vertical, ChogumiSpacing.xxs)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!canAddAnother)
        .listRowBackground(ChogumiColors.elevated)
    }
}

// MARK: - 编辑单个透视模块（改名 + 实时真数据画法预览 + 移出页面）

struct StatsModuleEditorSheet: View {
    let module: StatsModule
    let subject: SubjectBo
    let stats: SubjectStats
    let series: SubjectSeries?
    let recs: [SubjectBo]
    let hasPreviewData: Bool
    let coverQuality: CoverQuality
    let features: AppFeatures
    let marks: CollectionMarks
    let markOrigin: MarkOrigin
    let container: AppContainer
    let onSave: @MainActor (String, StatsDrawing) async -> Bool
    let onRemove: @MainActor () async -> Bool

    @State private var draftName: String
    @State private var draftDrawing: StatsDrawing
    @State private var isSubmitting = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        module: StatsModule,
        subject: SubjectBo,
        stats: SubjectStats,
        series: SubjectSeries?,
        recs: [SubjectBo],
        hasPreviewData: Bool,
        coverQuality: CoverQuality,
        features: AppFeatures,
        marks: CollectionMarks,
        markOrigin: MarkOrigin,
        container: AppContainer,
        onSave: @escaping @MainActor (String, StatsDrawing) async -> Bool,
        onRemove: @escaping @MainActor () async -> Bool
    ) {
        self.module = module
        self.subject = subject
        self.stats = stats
        self.series = series
        self.recs = recs
        self.hasPreviewData = hasPreviewData
        self.coverQuality = coverQuality
        self.features = features
        self.marks = marks
        self.markOrigin = markOrigin
        self.container = container
        self.onSave = onSave
        self.onRemove = onRemove
        self._draftName = State(initialValue: module.name)
        self._draftDrawing = State(initialValue: module.drawing)
    }

    var body: some View {
        let defaultTitle = PreferencesAndStatsDisplayText.title(for: module.data, subjectType: subject.type)
        let previewModule = StatsModule(
            id: module.id,
            data: module.data,
            drawing: draftDrawing,
            name: draftName,
            hidden: false
        )

        NavigationStack {
            List {
                Section {
                    HStack(spacing: ChogumiSpacing.xs) {
                        TextField(
                            text: $draftName,
                            prompt: Text(verbatim: defaultTitle)
                        ) {
                            Text(verbatim: "模块标题")
                        }
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkPrimary)

                        if !draftName.isEmpty {
                            Button {
                                draftName = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(ChogumiTypography.body)
                                    .foregroundStyle(ChogumiColors.inkTertiary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: "清空自定义标题"))
                        }
                    }
                    .listRowBackground(ChogumiColors.elevated)
                } header: {
                    Text(verbatim: "模块标题")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                } footer: {
                    Text(verbatim: "留空时自动显示默认标题「\(defaultTitle)」。")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }

                if module.data.drawings.count > 1 {
                    Section {
                        if hasPreviewData {
                            liveDrawingPreview(previewModule: previewModule)
                                .listRowInsets(EdgeInsets(
                                    top: ChogumiSpacing.sm,
                                    leading: ChogumiSpacing.md,
                                    bottom: ChogumiSpacing.sm,
                                    trailing: ChogumiSpacing.md
                                ))
                                .listRowBackground(ChogumiColors.elevated)
                        }

                        ForEach(module.data.drawings, id: \.self) { drawing in
                            let isSelected = drawing == draftDrawing
                            Button {
                                withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                                    draftDrawing = drawing
                                }
                            } label: {
                                HStack(spacing: ChogumiSpacing.sm) {
                                    Image(systemName: PreferencesAndStatsDisplayText.symbolName(for: drawing))
                                        .font(ChogumiTypography.body)
                                        .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                                        .frame(width: SubjectStatsMetrics.editorDrawingIconWidth)
                                        .accessibilityHidden(true)

                                    Text(verbatim: PreferencesAndStatsDisplayText.label(for: drawing))
                                        .font(ChogumiTypography.body)
                                        .fontWeight(isSelected ? .semibold : .regular)
                                        .foregroundStyle(ChogumiColors.inkPrimary)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(ChogumiTypography.body.weight(.semibold))
                                            .foregroundStyle(ChogumiColors.accent)
                                    }
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(ChogumiColors.elevated)
                        }
                    } header: {
                        Text(verbatim: "图表样式")
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        guard !isSubmitting else { return }
                        isSubmitting = true
                        Task { @MainActor in
                            let removed = await onRemove()
                            isSubmitting = false
                            if removed {
                                dismiss()
                            }
                        }
                    } label: {
                        HStack(spacing: ChogumiSpacing.sm) {
                            Image(systemName: "trash")
                                .font(ChogumiTypography.body.weight(.semibold))
                                .accessibilityHidden(true)
                            Text(verbatim: "移出透视页面")
                                .font(ChogumiTypography.body.weight(.semibold))
                        }
                        .foregroundStyle(ChogumiColors.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(isSubmitting)
                    .listRowBackground(ChogumiColors.elevated)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .chogumiCanvasBackground()
            .navigationTitle(Text(verbatim: "编辑透视模块"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: "取消")
                        } icon: {
                            Image(systemName: "xmark")
                        }
                        .labelStyle(.iconOnly)
                    }
                    .disabled(isSubmitting)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        guard !isSubmitting else { return }
                        isSubmitting = true
                        Task { @MainActor in
                            let saved = await onSave(draftName, draftDrawing)
                            isSubmitting = false
                            if saved {
                                dismiss()
                            }
                        }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            SwiftUI.Label {
                                Text(verbatim: "保存")
                            } icon: {
                                Image(systemName: "checkmark")
                            }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(ChogumiColors.accent)
                        }
                    }
                    .disabled(isSubmitting)
                }
            }
        }
        .interactiveDismissDisabled(isSubmitting)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func liveDrawingPreview(previewModule: StatsModule) -> some View {
        StatsDrawingDispatcherView(
            module: previewModule,
            subject: subject,
            stats: stats,
            series: series,
            recs: recs,
            coverQuality: coverQuality,
            features: features,
            marks: marks,
            markOrigin: markOrigin,
            container: container,
            onReadoutChanged: { _ in },
            onOpenSubject: { _ in },
            onEditCollection: { _ in },
            onSelectTag: { _ in }
        )
        .id(draftDrawing)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
