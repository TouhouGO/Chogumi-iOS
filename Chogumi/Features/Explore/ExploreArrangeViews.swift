import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 零按钮原生整理舞台（仅保留系统拖拽把手 + 原生左滑移除 + 底部撤销胶囊）

/// 探索页模块整理列表：
/// - 采用原生 `.insetGrouped` `List` + `.environment(\.editMode, .constant(.active))` + `.deleteDisabled(true)`，
///   仅展现右侧原生重排把手，无任何行内上下箭头/红圈删除按钮；
/// - 轻点整行打开模块编辑器，左滑移除并在底部弹出可撤销胶囊。
struct ExploreArrangeListView: View {
    let type: SubjectType
    let activeCover: String?
    let onChooseStyle: () -> Void
    let rows: [ExploreArrangeRow]
    let content: ExploreTypeContent
    let coverQuality: CoverQuality
    let removedUndo: ExploreRemovedModuleUndo?
    let onMove: @MainActor (IndexSet, Int) -> Void
    let onRemove: @MainActor (ExploreArrangeRow) -> Void
    let onTapRow: @MainActor (ExploreArrangeRow) -> Void
    let onUndoRemove: @MainActor () -> Void
    let onDismissUndo: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            List {
                Section {
                    ExploreCarouselPreference(type: type) { style in
                        Button(action: onChooseStyle) {
                            HStack(spacing: ChogumiSpacing.sm) {
                                ExploreCarouselSketch(style: style.wrappedValue, cover: activeCover, quality: coverQuality)
                                    .frame(width: ExploreMetrics.arrangeRowThumbWidth, height: ExploreMetrics.arrangeRowThumbHeight)
                                Text(verbatim: "近期热门轮播").font(ChogumiTypography.cardTitle)
                                Spacer()
                                Text(verbatim: style.wrappedValue.title).font(ChogumiTypography.body)
                                    .foregroundStyle(ChogumiColors.inkSecondary)
                                Image(systemName: "chevron.right").font(ChogumiTypography.meta)
                                    .foregroundStyle(ChogumiColors.inkTertiary)
                            }
                            .padding(.vertical, ChogumiSpacing.xxs)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                    .id(type)
                    .listRowBackground(ChogumiColors.elevated)
                } header: {
                    Text(verbatim: "顶部轮播")
                }
                Section {
                    ForEach(rows) { row in
                        arrangeRowView(row: row)
                            .deleteDisabled(true)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    onRemove(row)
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
                    .onMove(perform: onMove)
                } header: {
                    Text(verbatim: "内容模块")
                } footer: {
                    Text(verbatim: "拖动右侧把手调整顺序，轻点模块修改样式与条件，左滑可移除。")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .chogumiCanvasBackground()
            .environment(\.editMode, .constant(.active))

            if let undo = removedUndo, undo.type == type {
                undoBanner(undo: undo)
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.bottom, ExploreMetrics.undoToastBottomPadding)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
            value: removedUndo?.id
        )
    }

    private func arrangeRowView(row: ExploreArrangeRow) -> some View {
        Button {
            onTapRow(row)
        } label: {
            HStack(spacing: ChogumiSpacing.sm) {
                ExploreArrangeRowThumbView(
                    shelf: row.shelf,
                    content: content,
                    coverQuality: coverQuality
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: row.title)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    if !row.detailParts.isEmpty {
                        MetaText(row.detailParts, font: ChogumiTypography.meta, color: ChogumiColors.inkSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, ChogumiSpacing.xxs)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(verbatim: "轻点编辑此模块，左滑可移除"))
    }

    private func undoBanner(undo: ExploreRemovedModuleUndo) -> some View {
        HStack(spacing: ChogumiSpacing.sm) {
            Text(verbatim: "已移除「\(undo.title)」")
                .font(ChogumiTypography.actionSecondary)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineLimit(1)

            Spacer(minLength: ChogumiSpacing.xs)

            Button(action: onUndoRemove) {
                HStack(spacing: ChogumiSpacing.xxs) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(ChogumiTypography.actionCompact)
                        .accessibilityHidden(true)
                    Text(verbatim: "撤销")
                        .font(ChogumiTypography.actionSecondary)
                        .fontWeight(.semibold)
                }
                .foregroundStyle(ChogumiColors.accent)
                .padding(.horizontal, ChogumiSpacing.xs)
                .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)

            Button(action: onDismissUndo) {
                SwiftUI.Label {
                    Text(verbatim: "关闭提示")
                } icon: {
                    Image(systemName: "xmark")
                        .font(ChogumiTypography.actionCompact)
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .frame(
                    width: ChogumiControlMetrics.noticeBannerDismissSide,
                    height: ChogumiControlMetrics.noticeBannerDismissSide
                )
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, ChogumiSpacing.md)
        .padding(.trailing, ChogumiSpacing.xs)
        .padding(.vertical, ChogumiSpacing.xxs)
        .background {
            Capsule()
                .fill(.regularMaterial)
                .overlay {
                    Capsule()
                        .strokeBorder(
                            ChogumiColors.strokeSubtle,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                }
                .shadow(color: Color.black.opacity(0.14), radius: 12, x: 0, y: 6)
        }
    }
}

private struct ExploreArrangeRowThumbView: View {
    let shelf: ExploreShelf
    let content: ExploreTypeContent
    let coverQuality: CoverQuality

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.sm)
        ZStack {
            shape.fill(ChogumiColors.surface)

            switch shelf {
            case .trending:
                EmptyView()

            case .works(let id, _, let workContent, let style):
                let subjects: [SubjectBo] = switch workContent {
                case .todayOnAir: content.todayOnAir.valueOrNil ?? []
                case .search: content.shelves[id]?.valueOrNil ?? []
                }
                if let first = subjects.first, let cover = first.coverURL {
                    SubjectPoster(
                        rawURL: cover,
                        quality: coverQuality,
                        cornerRadius: ChogumiRadius.sm,
                        showsBorder: false,
                        maxPixelSize: 160
                    )
                } else {
                    Image(systemName: workStyleSymbol(style))
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.accent)
                }

            case .tiles(_, _, _, let drawing):
                Image(systemName: tileDrawingSymbol(drawing))
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.accent)
            }
        }
        .frame(width: ExploreMetrics.arrangeRowThumbWidth, height: ExploreMetrics.arrangeRowThumbHeight)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        }
        .accessibilityHidden(true)
    }

    private func workStyleSymbol(_ style: WorkShelfStyle) -> String {
        switch style {
        case .posterRow: "rectangle.grid.2x2"
        case .posterWall: "square.grid.3x3"
        case .featurePoster: "text.below.photo"
        case .rankingCard: "list.number"
        case .laureateCard: "trophy.fill"
        case .curatedHero: "rectangle.stack"
        case .posterCollage: "square.grid.2x2"
        }
    }

    private func tileDrawingSymbol(_ drawing: TileDrawing) -> String {
        switch drawing {
        case .cascadeWide: "photo.on.rectangle.angled"
        case .stackedTile: "square.stack.3d.up"
        case .coverTile: "rectangle.3.group"
        case .eraStrip: "calendar"
        case .logoPlate: "building.2"
        }
    }
}

// MARK: - 添加模块半屏弹窗（支持新建自定义模块、勾启固定/预设模块与恢复默认确认）

struct ExploreAddModuleSheet: View {
    let type: SubjectType
    let today: BangumiSite.CalendarDay
    let layout: [ShelfEntry]
    let onNewWorks: @MainActor () -> Void
    let onNewTiles: @MainActor () -> Void
    let onToggleChoice: @MainActor (ShelfChoice) -> Void
    let onResetDefault: @MainActor () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isResetDialogPresented = false

    var body: some View {
        let choices = shelfChoicesFor(type: type, layout: layout)

        NavigationStack {
            List {
                Section {
                    Button(action: onNewWorks) {
                        HStack(spacing: ChogumiSpacing.sm) {
                            Image(systemName: "plus")
                                .font(ChogumiTypography.actionSecondary)
                                .foregroundStyle(ChogumiColors.accent)
                            Text(verbatim: "新建作品模块")
                                .font(ChogumiTypography.cardTitle)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                        }
                    }
                    .listRowBackground(ChogumiColors.elevated)

                    Button(action: onNewTiles) {
                        HStack(spacing: ChogumiSpacing.sm) {
                            Image(systemName: "plus")
                                .font(ChogumiTypography.actionSecondary)
                                .foregroundStyle(ChogumiColors.accent)
                            Text(verbatim: "新建方块模块")
                                .font(ChogumiTypography.cardTitle)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                        }
                    }
                    .listRowBackground(ChogumiColors.elevated)
                }

                if !choices.custom.isEmpty {
                    Section("自建模块") {
                        ForEach(choices.custom, id: \.entry.id) { choice in
                            choiceRow(choice: choice)
                        }
                    }
                }

                if !choices.fixed.isEmpty {
                    Section("固定模块") {
                        ForEach(choices.fixed, id: \.entry.id) { choice in
                            choiceRow(choice: choice)
                        }
                    }
                }

                ForEach(choices.presets, id: \.group) { group in
                    Section(group.group) {
                        ForEach(group.choices, id: \.entry.id) { choice in
                            choiceRow(choice: choice)
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        isResetDialogPresented = true
                    } label: {
                        HStack(spacing: ChogumiSpacing.sm) {
                            Image(systemName: "arrow.counterclockwise")
                                .accessibilityHidden(true)
                            Text(verbatim: "恢复「\(type.displayName)」默认模块布局")
                        }
                    }
                    .confirmationDialog(
                        "恢复「\(type.displayName)」默认模块布局？",
                        isPresented: $isResetDialogPresented,
                        titleVisibility: .visible
                    ) {
                        Button("恢复默认", role: .destructive) {
                            onResetDefault()
                            dismiss()
                        }
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text(verbatim: "当前分类的自建模块与排序调整将还原为初始状态。")
                    }
                    .listRowBackground(ChogumiColors.elevated)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .chogumiCanvasBackground()
            .navigationTitle("添加模块")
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
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func choiceRow(choice: ShelfChoice) -> some View {
        let title = shelfTitleOf(type: type, today: today, entry: choice.entry)?.displayTitle ?? choice.entry.id

        return Button {
            onToggleChoice(choice)
        } label: {
            HStack(spacing: ChogumiSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkPrimary)

                    if let detail = choice.detail, !detail.isEmpty {
                        Text(verbatim: detail)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if choice.shown {
                    Image(systemName: "checkmark")
                        .font(ChogumiTypography.actionCompact)
                        .foregroundStyle(ChogumiColors.accent)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(ChogumiColors.elevated)
        .accessibilityAddTraits(choice.shown ? .isSelected : [])
    }
}

// MARK: - 模块编辑器半屏弹窗（作品模块 / 方块模块共用，复用共享 `SearchFilterSheetView`）

struct ExploreModuleEditorSheet: View {
    @Bindable var arranger: ExploreArranger
    let currentLayout: [ShelfEntry]
    let currentYear: Int
    let container: AppContainer
    let router: AppRouter

    private static let sketchColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: ChogumiSpacing.sm),
        count: ExploreMetrics.editorSketchColumns
    )

    var body: some View {
        NavigationStack {
            Group {
                switch arranger.editor {
                case .works(let draft):
                    worksEditorContent(draft: draft)
                case .tiles(let draft):
                    tilesEditorContent(draft: draft)
                case nil:
                    EmptyView()
                }
            }
            .chogumiCanvasBackground()
            .navigationTitle(editorNavigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        arranger.dismissEditor()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text(verbatim: "取消"))
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        arranger.saveEditor()
                    } label: {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                    }
                    .disabled(!arranger.canSaveEditor)
                    .accessibilityLabel(Text(verbatim: "保存"))
                }
            }
        }
        .sheet(isPresented: $arranger.isFilterSheetPresented) {
            SearchFilterSheetView(
                viewModel: arranger,
                currentYear: currentYear,
                sheetTitle: "模块筛选条件"
            )
            .chogumiShellEnvironment(container: container, router: router)
            .preferredColorScheme(container.preferredColorScheme)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var editorNavigationTitle: String {
        guard let editor = arranger.editor else { return "编辑模块" }
        if editor.isNew {
            switch editor {
            case .works: return "新建作品模块"
            case .tiles: return "新建方块模块"
            }
        }
        return "编辑模块"
    }

    // MARK: - 作品模块编辑

    private func worksEditorContent(draft: ExploreShelfEditor.WorksDraft) -> some View {
        let nameBinding = Binding<String>(
            get: { draft.name },
            set: { arranger.updateWorksName($0) }
        )
        let conditions = draft.criteria.activeConditions()
        let availableSorts = draft.criteria.orderedAvailableSorts
        let placeholderTitle = draft.criteria.defaultPinnedShelfTitle.isEmpty
            ? "输入模块名称（可留空自动生成）"
            : draft.criteria.defaultPinnedShelfTitle

        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    Text(verbatim: "模块名称")
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)

                    if draft.isFixed {
                        Text(verbatim: draft.fixedTitle?.displayTitle ?? draft.name)
                            .font(ChogumiTypography.bodyReading)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .padding(.horizontal, ChogumiSpacing.sm)
                            .frame(maxWidth: .infinity, minHeight: ChogumiControlMetrics.primaryButtonMinHeight, alignment: .leading)
                            .background(ChogumiColors.surface, in: ChogumiCornerShape(radius: ChogumiRadius.md))
                    } else {
                        TextField(placeholderTitle, text: nameBinding)
                            .font(ChogumiTypography.bodyReading)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .padding(.horizontal, ChogumiSpacing.sm)
                            .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
                            .background {
                                ChogumiCornerShape(radius: ChogumiRadius.md)
                                    .fill(ChogumiColors.elevated)
                                    .strokeBorder(
                                        ChogumiColors.strokeSubtle,
                                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                    )
                            }
                    }
                }

                if !draft.isFixed {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        HStack {
                            Text(verbatim: "筛选条件")
                                .font(ChogumiTypography.cardTitle)
                                .foregroundStyle(ChogumiColors.inkPrimary)

                            Spacer(minLength: ChogumiSpacing.xs)

                            Button {
                                arranger.openWorksFilters()
                            } label: {
                                HStack(spacing: ChogumiSpacing.xxs) {
                                    Image(systemName: "plus")
                                        .font(ChogumiTypography.actionCompact)
                                    Text(verbatim: conditions.isEmpty ? "添加条件" : "修改条件")
                                        .font(ChogumiTypography.actionSecondary)
                                }
                                .foregroundStyle(ChogumiColors.accent)
                                .padding(.horizontal, ChogumiSpacing.sm)
                                .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                                .background(ChogumiColors.accentSoft, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        if conditions.isEmpty {
                            Text(verbatim: "至少添加一项题材、标签、维度或年份条件后方可保存。")
                                .font(ChogumiTypography.meta)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                        } else {
                            ChogumiFlowLayout(horizontalSpacing: ChogumiSpacing.xs, verticalSpacing: ChogumiSpacing.xs) {
                                ForEach(conditions, id: \.self) { condition in
                                    Button {
                                        arranger.removeWorksCondition(condition)
                                    } label: {
                                        HStack(spacing: ChogumiSpacing.xxs) {
                                            Text(verbatim: draft.criteria.conditionText(condition))
                                                .font(ChogumiTypography.badge)
                                            Image(systemName: "xmark")
                                                .font(ChogumiTypography.numericBadge)
                                                .accessibilityHidden(true)
                                        }
                                        .foregroundStyle(ChogumiColors.accent)
                                        .padding(.horizontal, ChogumiSpacing.sm)
                                        .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                                        .background {
                                            Capsule()
                                                .fill(ChogumiColors.accentSoft)
                                                .strokeBorder(
                                                    ChogumiColors.accent,
                                                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                                )
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if !availableSorts.isEmpty {
                        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                            Text(verbatim: "排序方式")
                                .font(ChogumiTypography.cardTitle)
                                .foregroundStyle(ChogumiColors.inkPrimary)

                            ChogumiFlowLayout(horizontalSpacing: ChogumiSpacing.xs, verticalSpacing: ChogumiSpacing.xs) {
                                ForEach(availableSorts, id: \.self) { sort in
                                    let isSelected = draft.criteria.effectiveSort == sort
                                    Button {
                                        arranger.updateWorksSort(sort)
                                    } label: {
                                        Text(verbatim: sort.displayLabel(isTagBrowse: draft.criteria.isTagBrowse))
                                            .font(ChogumiTypography.badge)
                                            .fontWeight(isSelected ? .semibold : .medium)
                                            .foregroundStyle(isSelected ? ChogumiColors.onAccent : ChogumiColors.inkPrimary)
                                            .padding(.horizontal, ChogumiSpacing.sm)
                                            .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                                            .background {
                                                if isSelected {
                                                    Capsule().fill(ChogumiColors.accent)
                                                } else {
                                                    Capsule()
                                                        .fill(ChogumiColors.elevated)
                                                        .strokeBorder(
                                                            ChogumiColors.strokeSubtle,
                                                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                                        )
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    Text(verbatim: "展示模板")
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)

                    LazyVGrid(columns: Self.sketchColumns, spacing: ChogumiSpacing.sm) {
                        ForEach(WorkShelfStyle.allCases, id: \.self) { style in
                            stylePickerCard(
                                title: style.displayTitle,
                                summary: style.displaySummary,
                                isSelected: draft.style == style,
                                sketch: ExploreStyleSketchView(workStyle: style),
                                action: { arranger.updateWorksStyle(style) }
                            )
                        }
                    }
                }

                if draft.originalId != nil {
                    removeModuleButton
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.top, ChogumiSpacing.sm)
            .padding(.bottom, ChogumiSpacing.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - 方块模块编辑

    private func tilesEditorContent(draft: ExploreShelfEditor.TilesDraft) -> some View {
        let nameBinding = Binding<String>(
            get: { draft.name },
            set: { arranger.updateTilesName($0) }
        )
        let isCustom: Bool = if case .custom = draft.source { true } else { false }
        let candidates = tileCandidates(type: draft.type, source: draft.source)
        let selectedSet = Set(draft.tileKeys)
        let drawings = tileDrawingsFor(draft.source)

        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    Text(verbatim: "模块名称")
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)

                    if isCustom {
                        TextField("输入方块模块名称（可留空自动生成）", text: nameBinding)
                            .font(ChogumiTypography.bodyReading)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .padding(.horizontal, ChogumiSpacing.sm)
                            .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
                            .background {
                                ChogumiCornerShape(radius: ChogumiRadius.md)
                                    .fill(ChogumiColors.elevated)
                                    .strokeBorder(
                                        ChogumiColors.strokeSubtle,
                                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                    )
                            }
                    } else {
                        Text(verbatim: draft.name)
                            .font(ChogumiTypography.bodyReading)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .padding(.horizontal, ChogumiSpacing.sm)
                            .frame(maxWidth: .infinity, minHeight: ChogumiControlMetrics.primaryButtonMinHeight, alignment: .leading)
                            .background(ChogumiColors.surface, in: ChogumiCornerShape(radius: ChogumiRadius.md))
                    }
                }

                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    HStack {
                        Text(verbatim: "包含入口")
                            .font(ChogumiTypography.cardTitle)
                            .foregroundStyle(ChogumiColors.inkPrimary)

                        Spacer(minLength: ChogumiSpacing.xs)

                        Text(verbatim: "已选 \(String(draft.tileKeys.count)) 项")
                            .font(ChogumiTypography.numericBadge)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }

                    ChogumiFlowLayout(horizontalSpacing: ChogumiSpacing.xs, verticalSpacing: ChogumiSpacing.xs) {
                        ForEach(candidates, id: \.label.key) { tile in
                            let key = tile.label.key
                            let selected = selectedSet.contains(key)
                            Button {
                                arranger.toggleTileKey(key)
                            } label: {
                                Text(verbatim: tile.label.displayTitle)
                                    .font(ChogumiTypography.badge)
                                    .fontWeight(selected ? .semibold : .medium)
                                    .foregroundStyle(selected ? ChogumiColors.onAccent : ChogumiColors.inkPrimary)
                                    .padding(.horizontal, ChogumiSpacing.sm)
                                    .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                                    .background {
                                        if selected {
                                            Capsule().fill(ChogumiColors.accent)
                                        } else {
                                            Capsule()
                                                .fill(ChogumiColors.elevated)
                                                .strokeBorder(
                                                    ChogumiColors.strokeSubtle,
                                                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                                )
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    Text(verbatim: "呈现模板")
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)

                    LazyVGrid(columns: Self.sketchColumns, spacing: ChogumiSpacing.sm) {
                        ForEach(drawings, id: \.self) { drawing in
                            stylePickerCard(
                                title: drawing.displayTitle,
                                summary: drawing.displaySummary,
                                isSelected: draft.drawing == drawing,
                                sketch: ExploreStyleSketchView(tileDrawing: drawing),
                                action: { arranger.updateTilesDrawing(drawing) }
                            )
                        }
                    }
                }

                if draft.originalId != nil {
                    removeModuleButton
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.top, ChogumiSpacing.sm)
            .padding(.bottom, ChogumiSpacing.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func stylePickerCard(
        title: String,
        summary: String,
        isSelected: Bool,
        sketch: ExploreStyleSketchView,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.md)
        return Button(action: action) {
            VStack(spacing: ChogumiSpacing.xs) {
                sketch

                VStack(spacing: 2) {
                    Text(verbatim: title)
                        .font(ChogumiTypography.actionSecondary)
                        .fontWeight(isSelected ? .bold : .semibold)
                        .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    Text(verbatim: summary)
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, ChogumiSpacing.xxs)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(ChogumiSpacing.xs)
            .background {
                shape
                    .fill(isSelected ? ChogumiColors.accentSoft : ChogumiColors.elevated)
                    .strokeBorder(
                        isSelected ? ChogumiColors.accent : ChogumiColors.strokeSubtle,
                        lineWidth: isSelected ? 1.5 : ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var removeModuleButton: some View {
        Button(role: .destructive) {
            arranger.removeEditedModule(currentLayout: currentLayout)
        } label: {
            HStack(spacing: ChogumiSpacing.xs) {
                Image(systemName: "trash")
                    .font(ChogumiTypography.actionSecondary)
                    .accessibilityHidden(true)
                Text(verbatim: "从探索页移除此模块")
                    .font(ChogumiTypography.actionPrimary)
            }
            .foregroundStyle(ChogumiColors.danger)
            .frame(maxWidth: .infinity, minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
            .background(ChogumiColors.dangerSoft, in: ChogumiCornerShape(radius: ChogumiRadius.md))
        }
        .buttonStyle(.plain)
    }
}
