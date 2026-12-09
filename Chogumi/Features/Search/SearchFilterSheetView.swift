import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 局部度量常量（严格对齐 4pt 网格与同心圆角公式）

private nonisolated enum SearchFilterBentoMetrics {
    static let scopeSlotMinHeight: CGFloat = 46
    static let bentoHeaderMinHeight: CGFloat = 52
    static let bentoChevronExpandedDegrees: Double = 180

    static let matrixStandardColumns: Int = 3
    static let matrixAccessibilityColumns: Int = 2
    static let matrixHairlineGap: CGFloat = ChogumiControlMetrics.strokeBorderWidth
    static let matrixCellMinHeight: CGFloat = ChogumiControlMetrics.primaryButtonMinHeight

    static let keycapMinHeight: CGFloat = ChogumiControlMetrics.secondaryButtonMinHeight

    static let sparkTrackWidth: CGFloat = 68
    static let sparkTrackHeight: CGFloat = 6
    static let sparkMinFillWidth: CGFloat = 8
    static let sparkIdleTrackOpacity: Double = 0.22

    static let eraRulerHeight: CGFloat = 68
    static let eraRulerHorizontalInset: CGFloat = ChogumiSpacing.md
    static let eraRulerTicksTopInset: CGFloat = ChogumiSpacing.xs
    static let eraRulerTicksHeight: CGFloat = 28
    static let eraRulerBandTopInset: CGFloat = 6
    static let eraRulerBandBorderHeight: CGFloat = 2
    static let eraRulerHandleWidth: CGFloat = 8
    static let eraRulerHandleHeight: CGFloat = 38
    static let eraRulerHandleHaloWidth: CGFloat = 2

    static let seasonGridColumns: Int = 4
    static let seasonButtonMinHeight: CGFloat = ChogumiControlMetrics.secondaryButtonMinHeight
    static let monthCellMinHeight: CGFloat = 40
    static let singleYearReadoutMinWidth: CGFloat = 68
    static let quickActionPillMinHeight: CGFloat = 32

    static let portalColumns: Int = 2
    static let pinBadgeSide: CGFloat = 36
}

/// 共享筛选面板控制器协议（供全站搜索页与探索页模块条件编辑器唯一复用）。
@MainActor
protocol SearchFilterSheetController: AnyObject, Observable {
    var filterSheetDraft: SearchFilters { get }
    var filterSheetSubjectType: SubjectType? { get }
    var filterSheetAllowsSubjectTypeChange: Bool { get }
    var filterSheetSubjectTypeOptions: [SubjectType?] { get }
    var panelQuery: String { get set }
    var catalogSuggestions: [TagCatalogEntry] { get }
    var canToggleExplorePin: Bool { get }
    var isPinnedToExplore: Bool { get }

    func onDraftCleared()
    func onFiltersSaved()
    func onFilterSheetSubjectTypeSelected(_ type: SubjectType?)
    func onDraftTagRemoved(_ tag: TagFilter)
    func onDraftWordPicked(_ word: String, pick: WordPick)
    func onDraftDimensionToggled(_ dimension: SearchDimension, option: SearchDimensionOption)
    func onDraftAirtimeChanged(_ airtime: SearchAirtime?)
    func onToggleExplorePin()
}

extension SearchFilterSheetController {
    var filterSheetSubjectTypeOptions: [SubjectType?] {
        SearchPresentation.subjectTypeFilterOptions
    }

    var canToggleExplorePin: Bool {
        false
    }

    var isPinnedToExplore: Bool {
        false
    }

    func onToggleExplorePin() {}
}

typealias FilterBentoDrawerID = SearchFilterBentoDrawerID

/// 搜索筛选面板（方案 B：抽屉式手风琴矩阵 / Concentric Bento Summary Matrix）：
/// - 顶栏左置 `arrow.counterclockwise`（重置草稿并收拢抽屉）、居中 `筛选`、右置 `checkmark`（完成提交）；
/// - 顶部连续滑动内容域透镜（探索模块编辑器自动切换为锁定作用域铭牌）+ 内联标签检索与已选自由标签井；
/// - 中段单开互斥同心圆角 Bento 摘要卡片矩阵（静息态一屏扫完全局已选摘要与微缩时间跨度条，轻点原地展开对应抽屉并收拢兄弟项）；
/// - 底部按对称顶栏契约承接「固定到探索页模块 / 从探索页移除此模块」状态卡片。
struct SearchFilterSheetView<Controller: SearchFilterSheetController>: View {
    @Bindable var viewModel: Controller
    let currentYear: Int
    var sheetTitle: String = "筛选"
    var initialExpandedDrawer: FilterBentoDrawerID? = nil

    @State private var activeDrawer: FilterBentoDrawerID?
    @State private var expandedOverflowGroups: Set<FilterBentoDrawerID> = []
    @State private var tagValidationError: SearchInputError?
    @FocusState private var isTagFieldFocused: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(
        viewModel: Controller,
        currentYear: Int,
        sheetTitle: String = SearchFilterBentoPresentation.defaultSheetTitle,
        initialExpandedDrawer: FilterBentoDrawerID? = nil
    ) {
        self.viewModel = viewModel
        self.currentYear = currentYear
        self.sheetTitle = sheetTitle
        self.initialExpandedDrawer = initialExpandedDrawer
        self._activeDrawer = State(initialValue: initialExpandedDrawer)
    }

    private var drawerAnimation: Animation? {
        ChogumiMotion.resolved(ChogumiMotion.glassExpandSpring, reducedMotion: reduceMotion)
    }

    private var overflowAnimation: Animation? {
        ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)
    }

    var body: some View {
        let draft = viewModel.filterSheetDraft
        let selectedType = viewModel.filterSheetSubjectType.concreteOrNil
        let draftCriteria = SearchCriteria(subjectType: selectedType, filters: draft)
        let themeDimension = themeDimensionFor(selectedType)
        let themeWords = themeWordsFor(selectedType)
        let dimensionGroupsByKind = Dictionary(
            uniqueKeysWithValues: searchDimensionsFor(selectedType)
                .filter { $0.dimension != themeDimension }
                .map { ($0.dimension, $0) }
        )
        let orderedDrawers = SearchFilterBentoPresentation.orderedDrawers(for: selectedType)
        let airtimeScale = SearchAirtimeSliderScale(currentYear: currentYear)

        NavigationStack {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    if viewModel.filterSheetAllowsSubjectTypeChange {
                        FilterSubjectTypeScopeStripView(
                            options: viewModel.filterSheetSubjectTypeOptions,
                            selectedType: selectedType,
                            onSelect: selectSubjectType
                        )
                    } else {
                        FilterLockedScopeBannerView(selectedType: selectedType)
                    }

                    FilterInlineTagSearchWellView(
                        panelQuery: $viewModel.panelQuery,
                        isFocused: $isTagFieldFocused,
                        draftCriteria: draftCriteria,
                        catalogSuggestions: viewModel.catalogSuggestions,
                        validationError: tagValidationError,
                        onClearQuery: clearTagInput,
                        onCommitWord: commitCustomTag,
                        onRemoveTag: viewModel.onDraftTagRemoved
                    )

                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        if selectedType == nil {
                            FilterAllTypesPortalCardView(
                                allowsSubjectTypeChange: viewModel.filterSheetAllowsSubjectTypeChange,
                                onSelectConcreteType: { concrete in
                                    selectSubjectType(concrete)
                                }
                            )
                        }

                        ForEach(orderedDrawers, id: \.self) { drawer in
                            switch drawer {
                            case .themeWords:
                                themeWordsBentoCard(
                                    draftCriteria: draftCriteria,
                                    words: themeWords
                                )
                            case .dimension(let dimension):
                                if let group = dimensionGroupsByKind[dimension] {
                                    dimensionBentoCard(
                                        subjectType: selectedType,
                                        group: group,
                                        selectedOptions: draft.dimensions[dimension] ?? []
                                    )
                                }
                            case .airtime:
                                airtimeBentoCard(
                                    subjectType: selectedType,
                                    airtime: draft.airtime,
                                    scale: airtimeScale
                                )
                            }
                        }

                        if viewModel.canToggleExplorePin {
                            FilterExplorePinBentoCardView(
                                isPinned: viewModel.isPinnedToExplore,
                                subjectType: selectedType,
                                defaultModuleTitle: draftCriteria.defaultPinnedShelfTitle,
                                action: toggleExplorePin
                            )
                        }
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.top, ChogumiSpacing.xs)
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .chogumiCanvasBackground()
            .navigationTitle(sheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: resetDraft) {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .disabled(!draft.hasAdditionalFilters)
                    .accessibilityLabel(Text(verbatim: "重置筛选"))
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(action: commitAndDismiss) {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel(Text(verbatim: "完成"))
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onChange(of: selectedType) { _, _ in
            activeDrawer = nil
            expandedOverflowGroups.removeAll()
            tagValidationError = nil
        }
        .onChange(of: viewModel.panelQuery) { _, _ in
            if tagValidationError != nil {
                tagValidationError = nil
            }
        }
        .sensoryFeedback(.selection, trigger: viewModel.isPinnedToExplore)
    }

    // MARK: - Bento 卡片构建

    private func dimensionBentoCard(
        subjectType: SubjectType?,
        group: SearchDimensionGroup,
        selectedOptions: [SearchDimensionOption]
    ) -> some View {
        let drawerID = FilterBentoDrawerID.dimension(group.dimension)
        let isDrawerOpen = activeDrawer == drawerID
        let summary = SearchFilterBentoPresentation.dimensionSummary(
            in: group,
            selected: selectedOptions
        )
        let style = SearchFilterBentoPresentation.controlStyle(
            for: group,
            subjectType: subjectType
        )
        let mode = dimensionSelectionMode(type: subjectType, dimension: group.dimension)
        let isOverflowExpanded = expandedOverflowGroups.contains(drawerID)
        let resolved = SearchPresentation.visibleDimensionOptions(
            in: group,
            selected: selectedOptions,
            isExpanded: isOverflowExpanded
        )
        let selectedSet = Set(selectedOptions)
        let columnCount = dynamicTypeSize.isAccessibilitySize
            ? SearchFilterBentoMetrics.matrixAccessibilityColumns
            : SearchFilterBentoMetrics.matrixStandardColumns

        return FilterBentoAccordionCard(
            title: group.dimension.displayTitle(for: subjectType),
            summary: summary,
            isExpanded: isDrawerOpen,
            onToggle: { toggleDrawer(drawerID) }
        ) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: mode.displayHint)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)

                    Spacer(minLength: 0)
                }

                switch style {
                case .keycapStrip:
                    FilterKeycapOptionStripView(
                        options: group.options,
                        selectedSet: selectedSet,
                        onToggle: { option in
                            viewModel.onDraftDimensionToggled(group.dimension, option: option)
                        }
                    )

                case .hairlineMatrix:
                    FilterHairlineOptionMatrixView(
                        items: resolved.options.map { option in
                            FilterMatrixCellItem(
                                id: option.metaTag,
                                label: option.label,
                                isSelected: selectedSet.contains(option),
                                action: {
                                    viewModel.onDraftDimensionToggled(group.dimension, option: option)
                                }
                            )
                        },
                        columnCount: columnCount,
                        canToggleExpansion: resolved.canToggleExpansion,
                        isOverflowExpanded: isOverflowExpanded,
                        totalCount: group.options.count,
                        onToggleOverflow: { toggleOverflow(for: drawerID) }
                    )
                }
            }
        }
    }

    private func themeWordsBentoCard(
        draftCriteria: SearchCriteria,
        words: [String]
    ) -> some View {
        let drawerID = FilterBentoDrawerID.themeWords
        let isDrawerOpen = activeDrawer == drawerID
        let summary = SearchFilterBentoPresentation.themeWordsSummary(in: draftCriteria)
        let isOverflowExpanded = expandedOverflowGroups.contains(drawerID)
        let resolved = SearchFilterBentoPresentation.visibleThemeWords(
            words: words,
            in: draftCriteria,
            isExpanded: isOverflowExpanded
        )
        let columnCount = dynamicTypeSize.isAccessibilitySize
            ? SearchFilterBentoMetrics.matrixAccessibilityColumns
            : SearchFilterBentoMetrics.matrixStandardColumns

        return FilterBentoAccordionCard(
            title: "题材",
            summary: summary,
            isExpanded: isDrawerOpen,
            onToggle: { toggleDrawer(drawerID) }
        ) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: DimensionSelectionMode.multi.displayHint)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)

                    Spacer(minLength: 0)
                }

                FilterHairlineOptionMatrixView(
                    items: resolved.words.map { word in
                        FilterMatrixCellItem(
                            id: word,
                            label: word,
                            isSelected: draftCriteria.isWordSelected(word),
                            action: {
                                viewModel.onDraftWordPicked(word, pick: .toggle)
                            }
                        )
                    },
                    columnCount: columnCount,
                    canToggleExpansion: resolved.canToggleExpansion,
                    isOverflowExpanded: isOverflowExpanded,
                    totalCount: words.count,
                    onToggleOverflow: { toggleOverflow(for: drawerID) }
                )
            }
        }
    }

    private func airtimeBentoCard(
        subjectType: SubjectType?,
        airtime: SearchAirtime?,
        scale: SearchAirtimeSliderScale
    ) -> some View {
        let drawerID = FilterBentoDrawerID.airtime
        let isDrawerOpen = activeDrawer == drawerID
        let summary = SearchFilterBentoPresentation.airtimeSummary(airtime)
        let yearSpan = SearchFilterBentoPresentation.yearSpan(for: airtime, scale: scale)
        let singleYear = airtime.isSingleYear ? airtime?.startYear : nil
        let lockTarget = SearchFilterBentoPresentation.lockedSingleYear(
            from: airtime,
            currentYear: currentYear,
            scale: scale
        )

        return FilterBentoAccordionCard(
            title: SearchFilterBentoPresentation.airtimeTitle(for: subjectType),
            summary: summary,
            usesMonospacedSummary: true,
            isExpanded: isDrawerOpen,
            restingAccessory: {
                if !isDrawerOpen {
                    FilterYearSpanSparkBarView(span: yearSpan)
                }
            },
            onToggle: { toggleDrawer(drawerID) }
        ) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                    Text(verbatim: airtime.airtimeReadout())
                        .font(ChogumiTypography.cardTitle.monospacedDigit())
                        .foregroundStyle(airtime == nil ? ChogumiColors.inkPrimary : ChogumiColors.accent)
                        .lineLimit(1)

                    Spacer(minLength: ChogumiSpacing.xxs)

                    if singleYear == nil {
                        FilterQuickActionPillButton(
                            title: "锁定 \(String(lockTarget.startYear ?? currentYear)) 年",
                            systemImage: "scope"
                        ) {
                            viewModel.onDraftAirtimeChanged(lockTarget)
                        }
                    }

                    if airtime != nil {
                        FilterQuickActionPillButton(
                            title: "不限",
                            systemImage: "arrow.counterclockwise"
                        ) {
                            viewModel.onDraftAirtimeChanged(nil)
                        }
                    }
                }

                SearchYearRangeSliderView(
                    airtime: airtime,
                    scale: scale,
                    onChange: viewModel.onDraftAirtimeChanged
                )

                if let singleYear {
                    FilterSingleYearStepperBarView(
                        singleYear: singleYear,
                        canStepBackward: singleYear > scale.minYear,
                        canStepForward: singleYear < scale.maxYear,
                        onStep: { delta in
                            viewModel.onDraftAirtimeChanged(
                                SearchFilterBentoPresentation.steppedSingleYear(
                                    in: airtime,
                                    delta: delta,
                                    scale: scale
                                )
                            )
                        }
                    )
                }

                FilterSeasonAndMonthSectionView(
                    airtime: airtime,
                    singleYear: singleYear,
                    onSelectMonth: { month in
                        viewModel.onDraftAirtimeChanged(
                            SearchFilterBentoPresentation.toggledMonth(month, in: airtime)
                        )
                    }
                )

                Text(verbatim: airtime.airtimeHint)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }
        }
    }

    // MARK: - 交互事件处理

    private func selectSubjectType(_ option: SubjectType?) {
        isTagFieldFocused = false
        withAnimation(drawerAnimation) {
            activeDrawer = nil
            expandedOverflowGroups.removeAll()
            tagValidationError = nil
        }
        viewModel.onFilterSheetSubjectTypeSelected(option)
    }

    private func toggleDrawer(_ drawerID: FilterBentoDrawerID) {
        isTagFieldFocused = false
        withAnimation(drawerAnimation) {
            activeDrawer = SearchFilterBentoPresentation.toggledDrawer(
                current: activeDrawer,
                tapped: drawerID
            )
        }
    }

    private func toggleOverflow(for drawerID: FilterBentoDrawerID) {
        withAnimation(overflowAnimation) {
            if expandedOverflowGroups.contains(drawerID) {
                expandedOverflowGroups.remove(drawerID)
            } else {
                expandedOverflowGroups.insert(drawerID)
            }
        }
    }

    private func clearTagInput() {
        viewModel.panelQuery = ""
        tagValidationError = nil
    }

    private func commitCustomTag(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let issue = SearchFilterBentoPresentation.validateTagInput(trimmed) {
            withAnimation(overflowAnimation) {
                tagValidationError = issue
            }
            return
        }
        tagValidationError = nil
        viewModel.onDraftWordPicked(trimmed, pick: .add)
        viewModel.panelQuery = ""
    }

    private func resetDraft() {
        isTagFieldFocused = false
        withAnimation(drawerAnimation) {
            activeDrawer = nil
            expandedOverflowGroups.removeAll()
            tagValidationError = nil
        }
        viewModel.panelQuery = ""
        viewModel.onDraftCleared()
    }

    private func commitAndDismiss() {
        isTagFieldFocused = false
        viewModel.onFiltersSaved()
    }

    private func toggleExplorePin() {
        isTagFieldFocused = false
        viewModel.onToggleExplorePin()
    }
}

// MARK: - 1. 顶部内容域连续滑动透镜与锁定作用域铭牌

private struct FilterSubjectTypeScopeStripView: View {
    let options: [SubjectType?]
    let selectedType: SubjectType?
    let onSelect: @MainActor (SubjectType?) -> Void

    @Namespace private var lensNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let outerShape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let innerRadius = ChogumiRadius.concentric(
            outer: ChogumiRadius.lg,
            padding: ChogumiSpacing.xxs
        )
        let innerShape = ChogumiCornerShape(radius: innerRadius)

        HStack(spacing: ChogumiSpacing.xxs) {
            ForEach(options, id: \.self) { option in
                let isSelected = selectedType == option
                Button {
                    onSelect(option)
                } label: {
                    VStack(spacing: 2) {
                        if !dynamicTypeSize.isAccessibilitySize {
                            Image(systemName: option.symbolNameOrAll)
                                .font(.caption.weight(isSelected ? .semibold : .regular))
                                .symbolRenderingMode(.monochrome)
                                .accessibilityHidden(true)
                        }

                        Text(verbatim: option.displayNameOrAll)
                            .font(ChogumiTypography.badge)
                            .fontWeight(isSelected ? .semibold : .medium)
                            .lineLimit(1)
                            .minimumScaleFactor(SearchMetrics.segmentLabelMinScaleFactor)
                    }
                    .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                    .frame(maxWidth: .infinity, minHeight: SearchFilterBentoMetrics.scopeSlotMinHeight)
                    .background {
                        if isSelected {
                            if reduceMotion {
                                innerShape
                                    .fill(ChogumiColors.elevated)
                                    .strokeBorder(
                                        ChogumiColors.strokeStrong,
                                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                    )
                            } else {
                                innerShape
                                    .fill(ChogumiColors.elevated)
                                    .strokeBorder(
                                        ChogumiColors.strokeStrong,
                                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                    )
                                    .matchedGeometryEffect(id: "scopeLensThumb", in: lensNamespace)
                            }
                        }
                    }
                    .contentShape(innerShape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(ChogumiSpacing.xxs)
        .background {
            outerShape
                .fill(ChogumiColors.surface)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                )
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.indicatorSpring, reducedMotion: reduceMotion),
            value: selectedType
        )
    }
}

private struct FilterLockedScopeBannerView: View {
    let selectedType: SubjectType?

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        HStack(spacing: ChogumiSpacing.xs) {
            HStack(spacing: ChogumiSpacing.xxs) {
                Image(systemName: selectedType.symbolNameOrAll)
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.accent)
                    .accessibilityHidden(true)

                Text(verbatim: "\(selectedType.displayNameOrAll)模块条件")
                    .font(ChogumiTypography.body.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
            }

            Spacer(minLength: ChogumiSpacing.xs)

            HStack(spacing: ChogumiSpacing.xxs) {
                Image(systemName: "lock.fill")
                    .font(ChogumiTypography.numericBadge)
                    .accessibilityHidden(true)

                Text(verbatim: "作用域已固定")
                    .font(ChogumiTypography.meta)
                    .lineLimit(1)
            }
            .foregroundStyle(ChogumiColors.inkSecondary)
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.vertical, ChogumiSpacing.sm)
        .background {
            shape
                .fill(ChogumiColors.surface)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                )
        }
    }
}

// MARK: - 2. 内联标签检索、目录建议与已选自由标签井

private struct FilterInlineTagSearchWellView: View {
    @Binding var panelQuery: String
    var isFocused: FocusState<Bool>.Binding
    let draftCriteria: SearchCriteria
    let catalogSuggestions: [TagCatalogEntry]
    let validationError: SearchInputError?
    let onClearQuery: @MainActor () -> Void
    let onCommitWord: @MainActor (String) -> Void
    let onRemoveTag: @MainActor (TagFilter) -> Void

    var body: some View {
        let outerShape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let innerRadius = ChogumiRadius.concentric(
            outer: ChogumiRadius.lg,
            padding: ChogumiSpacing.xs
        )
        let innerShape = ChogumiCornerShape(radius: innerRadius)
        let trimmedInput = panelQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let suggestions = SearchPresentation.suggestionPresentations(
            criteria: draftCriteria,
            rawQuery: panelQuery,
            catalog: catalogSuggestions
        )
        let activeCustomTags = SearchFilterBentoPresentation.customTags(in: draftCriteria)
        let hasBelowContent = validationError != nil
            || !suggestions.isEmpty
            || (suggestions.isEmpty && !activeCustomTags.isEmpty)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: ChogumiSpacing.xs) {
                Image(systemName: "magnifyingglass")
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)

                TextField("输入制作公司、原作或任意标签", text: $panelQuery)
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused(isFocused)
                    .onSubmit {
                        onCommitWord(trimmedInput)
                    }

                if !panelQuery.isEmpty {
                    Button(action: onClearQuery) {
                        Image(systemName: "xmark.circle.fill")
                            .font(ChogumiTypography.body)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .frame(
                                width: ChogumiControlMetrics.secondaryButtonMinHeight,
                                height: ChogumiControlMetrics.secondaryButtonHitHeight
                            )
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: "清空输入"))
                }

                if !trimmedInput.isEmpty {
                    Button {
                        onCommitWord(trimmedInput)
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(ChogumiTypography.bodyReading)
                            .foregroundStyle(ChogumiColors.accent)
                            .frame(
                                width: ChogumiControlMetrics.secondaryButtonMinHeight,
                                height: ChogumiControlMetrics.secondaryButtonHitHeight
                            )
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: "添加标签 \(trimmedInput)"))
                }
            }
            .padding(.leading, ChogumiSpacing.md)
            .padding(.trailing, panelQuery.isEmpty ? ChogumiSpacing.md : ChogumiSpacing.xs)
            .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)

            if hasBelowContent {
                Divider()
                    .overlay(ChogumiColors.strokeSubtle)

                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    if let validationError {
                        HStack(spacing: ChogumiSpacing.xs) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(ChogumiTypography.meta)
                                .accessibilityHidden(true)

                            Text(verbatim: validationError.userMessage)
                                .font(ChogumiTypography.meta)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .foregroundStyle(ChogumiColors.warning)
                        .padding(.horizontal, ChogumiSpacing.sm)
                        .padding(.vertical, ChogumiSpacing.xs)
                        .background(ChogumiColors.warningSoft, in: innerShape)
                    }

                    if !suggestions.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(suggestions.enumerated(), id: \.element.id) { index, row in
                                Button {
                                    onCommitWord(row.rawWord)
                                } label: {
                                    HStack(spacing: ChogumiSpacing.sm) {
                                        Text(verbatim: row.title)
                                            .font(ChogumiTypography.body)
                                            .foregroundStyle(ChogumiColors.inkPrimary)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .leading)

                                        if !row.note.isEmpty {
                                            Text(verbatim: row.note)
                                                .font(ChogumiTypography.meta)
                                                .fontWeight(row.isSelected ? .semibold : .regular)
                                                .foregroundStyle(row.isSelected ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    .padding(.horizontal, ChogumiSpacing.xs)
                                    .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)

                                if index < suggestions.count - 1 {
                                    Divider()
                                        .overlay(ChogumiColors.strokeSubtle)
                                        .padding(.leading, ChogumiSpacing.xs)
                                }
                            }
                        }
                    } else if !activeCustomTags.isEmpty {
                        ChogumiFlowLayout(
                            horizontalSpacing: ChogumiSpacing.xs,
                            verticalSpacing: ChogumiSpacing.xs
                        ) {
                            ForEach(activeCustomTags, id: \.stableKey) { tag in
                                Button {
                                    onRemoveTag(tag)
                                } label: {
                                    HStack(spacing: ChogumiSpacing.xxs) {
                                        Text(verbatim: tag.value)
                                            .font(ChogumiTypography.badge)
                                            .fontWeight(.semibold)
                                            .lineLimit(1)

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
                                    .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
                                    .contentShape(.capsule)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(verbatim: "移除\(draftCriteria.tagSummary(tag))"))
                            }
                        }
                    }
                }
                .padding(ChogumiSpacing.xs)
            }
        }
        .background {
            outerShape
                .fill(ChogumiColors.elevated)
                .strokeBorder(
                    isFocused.wrappedValue ? ChogumiColors.accent : ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                )
        }
    }
}

// MARK: - 3. 同心圆角 Bento 手风琴卡片容器

private struct FilterBentoAccordionCard<Accessory: View, DrawerContent: View>: View {
    let title: String
    let summary: SearchFilterBentoSummary
    var usesMonospacedSummary: Bool = false
    let isExpanded: Bool
    private let restingAccessory: () -> Accessory
    let onToggle: @MainActor () -> Void
    private let drawerContent: () -> DrawerContent

    init(
        title: String,
        summary: SearchFilterBentoSummary,
        usesMonospacedSummary: Bool = false,
        isExpanded: Bool,
        @ViewBuilder restingAccessory: @escaping () -> Accessory,
        onToggle: @escaping @MainActor () -> Void,
        @ViewBuilder drawerContent: @escaping () -> DrawerContent
    ) {
        self.title = title
        self.summary = summary
        self.usesMonospacedSummary = usesMonospacedSummary
        self.isExpanded = isExpanded
        self.restingAccessory = restingAccessory
        self.onToggle = onToggle
        self.drawerContent = drawerContent
    }

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let summaryFont: Font = usesMonospacedSummary
            ? ChogumiTypography.body.weight(summary.isActive ? .semibold : .regular).monospacedDigit()
            : ChogumiTypography.body.weight(summary.isActive ? .semibold : .regular)

        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: ChogumiSpacing.xs) {
                    Text(verbatim: title)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)
                        .layoutPriority(1)

                    Spacer(minLength: ChogumiSpacing.xs)

                    restingAccessory()

                    Text(verbatim: summary.text)
                        .font(summaryFont)
                        .foregroundStyle(summary.isActive ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Image(systemName: "chevron.down")
                        .font(ChogumiTypography.numericBadge)
                        .foregroundStyle(isExpanded ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                        .rotationEffect(
                            .degrees(isExpanded ? SearchFilterBentoMetrics.bentoChevronExpandedDegrees : 0)
                        )
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, ChogumiSpacing.md)
                .frame(minHeight: SearchFilterBentoMetrics.bentoHeaderMinHeight)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(Text(verbatim: summary.text))
            .accessibilityHint(Text(verbatim: isExpanded ? "轻点收拢选项" : "轻点展开选项"))

            if isExpanded {
                Divider()
                    .overlay(ChogumiColors.strokeSubtle)

                drawerContent()
                    .padding(.horizontal, ChogumiSpacing.xs)
                    .padding(.vertical, ChogumiSpacing.sm)
                    .transition(.opacity)
            }
        }
        .background {
            shape
                .fill(ChogumiColors.elevated)
                .strokeBorder(
                    isExpanded ? ChogumiColors.accent : ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                )
        }
        .clipShape(shape)
    }
}

private extension FilterBentoAccordionCard where Accessory == EmptyView {
    init(
        title: String,
        summary: SearchFilterBentoSummary,
        usesMonospacedSummary: Bool = false,
        isExpanded: Bool,
        onToggle: @escaping @MainActor () -> Void,
        @ViewBuilder drawerContent: @escaping () -> DrawerContent
    ) {
        self.init(
            title: title,
            summary: summary,
            usesMonospacedSummary: usesMonospacedSummary,
            isExpanded: isExpanded,
            restingAccessory: { EmptyView() },
            onToggle: onToggle,
            drawerContent: drawerContent
        )
    }
}

// MARK: - 4. 展开抽屉内的同心键帽条与细发丝建筑矩阵（零胶囊汤）

private struct FilterKeycapOptionStripView: View {
    let options: [SearchDimensionOption]
    let selectedSet: Set<SearchDimensionOption>
    let onToggle: @MainActor (SearchDimensionOption) -> Void

    var body: some View {
        let trackRadius = ChogumiRadius.concentric(
            outer: ChogumiRadius.lg,
            padding: ChogumiSpacing.xs
        )
        let trackShape = ChogumiCornerShape(radius: trackRadius)
        let keycapRadius = ChogumiRadius.concentric(
            outer: trackRadius,
            padding: ChogumiSpacing.xxs
        )
        let keycapShape = ChogumiCornerShape(radius: keycapRadius)

        HStack(spacing: ChogumiSpacing.xxs) {
            ForEach(options, id: \.metaTag) { option in
                let isSelected = selectedSet.contains(option)
                Button {
                    onToggle(option)
                } label: {
                    Text(verbatim: option.label)
                        .font(ChogumiTypography.badge)
                        .fontWeight(isSelected ? .semibold : .medium)
                        .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(SearchMetrics.segmentLabelMinScaleFactor)
                        .padding(.horizontal, ChogumiSpacing.xs)
                        .frame(maxWidth: .infinity, minHeight: SearchFilterBentoMetrics.keycapMinHeight)
                        .background {
                            if isSelected {
                                keycapShape
                                    .fill(ChogumiColors.elevated)
                                    .strokeBorder(
                                        ChogumiColors.strokeStrong,
                                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                    )
                            }
                        }
                        .contentShape(keycapShape)
                }
                .buttonStyle(.plain)
                .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(ChogumiSpacing.xxs)
        .background {
            trackShape
                .fill(ChogumiColors.surface)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                )
        }
    }
}

private struct FilterMatrixCellItem: Identifiable {
    let id: String
    let label: String
    let isSelected: Bool
    let action: @MainActor () -> Void
}

private struct FilterHairlineOptionMatrixView: View {
    let items: [FilterMatrixCellItem]
    let columnCount: Int
    let canToggleExpansion: Bool
    let isOverflowExpanded: Bool
    let totalCount: Int
    let onToggleOverflow: @MainActor () -> Void

    var body: some View {
        let safeCols = max(1, columnCount)
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: SearchFilterBentoMetrics.matrixHairlineGap),
            count: safeCols
        )
        let remainderCount = (safeCols - (items.count % safeCols)) % safeCols
        let containerRadius = ChogumiRadius.concentric(
            outer: ChogumiRadius.lg,
            padding: ChogumiSpacing.xs
        )
        let containerShape = ChogumiCornerShape(radius: containerRadius)

        VStack(spacing: ChogumiSpacing.xs) {
            LazyVGrid(
                columns: columns,
                spacing: SearchFilterBentoMetrics.matrixHairlineGap
            ) {
                ForEach(items) { item in
                    Button(action: item.action) {
                        HStack(spacing: ChogumiSpacing.xxs) {
                            Text(verbatim: item.label)
                                .font(ChogumiTypography.badge)
                                .fontWeight(item.isSelected ? .semibold : .medium)
                                .foregroundStyle(item.isSelected ? ChogumiColors.accent : ChogumiColors.inkPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(SearchMetrics.segmentLabelMinScaleFactor)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if item.isSelected {
                                Image(systemName: "checkmark")
                                    .font(ChogumiTypography.numericBadge)
                                    .foregroundStyle(ChogumiColors.accent)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.horizontal, ChogumiSpacing.sm)
                        .frame(minHeight: SearchFilterBentoMetrics.matrixCellMinHeight)
                        .background(item.isSelected ? ChogumiColors.accentSoft : ChogumiColors.elevated)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item.isSelected ? .isSelected : [])
                }

                ForEach(0..<remainderCount, id: \.self) { _ in
                    Rectangle()
                        .fill(ChogumiColors.elevated)
                        .frame(minHeight: SearchFilterBentoMetrics.matrixCellMinHeight)
                        .accessibilityHidden(true)
                }
            }
            .background(ChogumiColors.strokeSubtle)
            .clipShape(containerShape)
            .overlay {
                containerShape
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeBorderWidth
                    )
            }

            if canToggleExpansion {
                Button(action: onToggleOverflow) {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Text(
                            verbatim: isOverflowExpanded
                                ? "收起"
                                : "展开全部 \(String(totalCount)) 项"
                        )
                        .font(ChogumiTypography.badge.monospacedDigit())

                        Image(systemName: isOverflowExpanded ? "chevron.up" : "chevron.down")
                            .font(ChogumiTypography.numericBadge)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .frame(maxWidth: .infinity, minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                    .background {
                        containerShape
                            .fill(ChogumiColors.surface)
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeBorderWidth
                            )
                    }
                    .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
                    .contentShape(containerShape)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 5. 「全部」范围专属规格引导门户卡

private struct FilterAllTypesPortalCardView: View {
    let allowsSubjectTypeChange: Bool
    let onSelectConcreteType: @MainActor (SubjectType) -> Void

    private static let portalColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: ChogumiSpacing.xs),
        count: SearchFilterBentoMetrics.portalColumns
    )

    var body: some View {
        let outerShape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let innerRadius = ChogumiRadius.concentric(
            outer: ChogumiRadius.lg,
            padding: ChogumiSpacing.xs
        )
        let innerShape = ChogumiCornerShape(radius: innerRadius)

        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                Text(verbatim: "选择作品类型以开启专属规格矩阵")
                    .font(ChogumiTypography.cardTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Text(verbatim: "不同内容域具备各自精准的形式、来源、地区、平台与玩法筛选维度。")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }
            .padding(.horizontal, ChogumiSpacing.xs)

            if allowsSubjectTypeChange {
                LazyVGrid(columns: Self.portalColumns, spacing: ChogumiSpacing.xs) {
                    ForEach(SubjectType.contentDomains, id: \.self) { domain in
                        Button {
                            onSelectConcreteType(domain)
                        } label: {
                            HStack(spacing: ChogumiSpacing.xs) {
                                Image(systemName: domain.symbolName)
                                    .font(ChogumiTypography.body)
                                    .foregroundStyle(ChogumiColors.accent)
                                    .accessibilityHidden(true)

                                Text(verbatim: "\(domain.displayName)规格")
                                    .font(ChogumiTypography.body.weight(.semibold))
                                    .foregroundStyle(ChogumiColors.inkPrimary)
                                    .lineLimit(1)

                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, ChogumiSpacing.sm)
                            .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
                            .background {
                                innerShape
                                    .fill(ChogumiColors.surface)
                                    .strokeBorder(
                                        ChogumiColors.strokeSubtle,
                                        lineWidth: ChogumiControlMetrics.strokeBorderWidth
                                    )
                            }
                            .contentShape(innerShape)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(ChogumiSpacing.xs)
        .padding(.top, ChogumiSpacing.xxs)
        .background {
            outerShape
                .fill(ChogumiColors.elevated)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                )
        }
    }
}

// MARK: - 6. 微缩时间跨度预览条、光学毫米刻度尺与四季/月份矩阵

private struct FilterYearSpanSparkBarView: View {
    let span: SearchFilterYearSpan

    var body: some View {
        let segment = span.resolvedSparkSegment(
            trackWidth: SearchFilterBentoMetrics.sparkTrackWidth,
            minimumFillWidth: SearchFilterBentoMetrics.sparkMinFillWidth
        )

        ZStack(alignment: .leading) {
            Capsule()
                .fill(ChogumiColors.surfaceRaised)
                .frame(
                    width: SearchFilterBentoMetrics.sparkTrackWidth,
                    height: SearchFilterBentoMetrics.sparkTrackHeight
                )

            Capsule()
                .fill(
                    span.isActive
                        ? ChogumiColors.accent
                        : ChogumiColors.inkTertiary.opacity(SearchFilterBentoMetrics.sparkIdleTrackOpacity)
                )
                .frame(
                    width: segment.width,
                    height: SearchFilterBentoMetrics.sparkTrackHeight
                )
                .offset(x: segment.offsetX)
        }
        .frame(
            width: SearchFilterBentoMetrics.sparkTrackWidth,
            height: SearchFilterBentoMetrics.sparkTrackHeight
        )
        .accessibilityHidden(true)
    }
}

private struct FilterQuickActionPillButton: View {
    let title: String
    let systemImage: String
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: ChogumiSpacing.xxs) {
                Image(systemName: systemImage)
                    .font(ChogumiTypography.numericBadge)
                    .accessibilityHidden(true)

                Text(verbatim: title)
                    .font(ChogumiTypography.badge.monospacedDigit())
                    .fontWeight(.semibold)
                    .lineLimit(1)
            }
            .foregroundStyle(ChogumiColors.inkPrimary)
            .padding(.horizontal, ChogumiSpacing.sm)
            .frame(minHeight: SearchFilterBentoMetrics.quickActionPillMinHeight)
            .background {
                Capsule()
                    .fill(ChogumiColors.surface)
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeBorderWidth
                    )
            }
            .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

private struct FilterSingleYearStepperBarView: View {
    let singleYear: Int
    let canStepBackward: Bool
    let canStepForward: Bool
    let onStep: @MainActor (Int) -> Void

    var body: some View {
        let innerRadius = ChogumiRadius.concentric(
            outer: ChogumiRadius.lg,
            padding: ChogumiSpacing.xs
        )
        let shape = ChogumiCornerShape(radius: innerRadius)

        HStack(spacing: ChogumiSpacing.xs) {
            Text(verbatim: "单年精调")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)

            Spacer(minLength: ChogumiSpacing.xs)

            HStack(spacing: ChogumiSpacing.xxs) {
                FilterQuickActionPillButton(
                    title: "前一年",
                    systemImage: "minus"
                ) {
                    onStep(-1)
                }
                .disabled(!canStepBackward)
                .opacity(canStepBackward ? 1.0 : ChogumiControlMetrics.disabledButtonOpacity)

                Text(verbatim: "\(String(singleYear)) 年")
                    .font(ChogumiTypography.body.weight(.semibold).monospacedDigit())
                    .foregroundStyle(ChogumiColors.accent)
                    .frame(minWidth: SearchFilterBentoMetrics.singleYearReadoutMinWidth)
                    .multilineTextAlignment(.center)

                FilterQuickActionPillButton(
                    title: "后一年",
                    systemImage: "plus"
                ) {
                    onStep(1)
                }
                .disabled(!canStepForward)
                .opacity(canStepForward ? 1.0 : ChogumiControlMetrics.disabledButtonOpacity)
            }
        }
        .padding(.horizontal, ChogumiSpacing.sm)
        .padding(.vertical, ChogumiSpacing.xxs)
        .background {
            shape
                .fill(ChogumiColors.surface)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                )
        }
    }
}

private struct FilterSeasonAndMonthSectionView: View {
    let airtime: SearchAirtime?
    let singleYear: Int?
    let onSelectMonth: @MainActor (Int) -> Void

    private static let seasonColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: ChogumiSpacing.xxs),
        count: SearchFilterBentoMetrics.seasonGridColumns
    )

    private static let monthColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: SearchFilterBentoMetrics.matrixHairlineGap),
        count: SearchMetrics.monthGridColumnCount
    )

    var body: some View {
        let isEnabled = singleYear != nil
        let innerRadius = ChogumiRadius.concentric(
            outer: ChogumiRadius.lg,
            padding: ChogumiSpacing.xs
        )
        let innerShape = ChogumiCornerShape(radius: innerRadius)

        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "季度与月份")
                    .font(ChogumiTypography.badge.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkSecondary)

                Spacer(minLength: ChogumiSpacing.xs)

                Text(verbatim: isEnabled ? "再次点选可取消月份" : "需先锁定同一年份")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkTertiary)
            }

            LazyVGrid(columns: Self.seasonColumns, spacing: ChogumiSpacing.xxs) {
                ForEach(SearchFilterBentoPresentation.seasonPresets) { preset in
                    let isSelected = isEnabled && airtime?.month == preset.month
                    Button {
                        onSelectMonth(preset.month)
                    } label: {
                        Text(verbatim: preset.title)
                            .font(ChogumiTypography.badge.monospacedDigit())
                            .fontWeight(.semibold)
                            .foregroundStyle(isSelected ? ChogumiColors.onAccent : ChogumiColors.inkPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(SearchMetrics.segmentLabelMinScaleFactor)
                            .frame(maxWidth: .infinity, minHeight: SearchFilterBentoMetrics.seasonButtonMinHeight)
                            .background {
                                if isSelected {
                                    innerShape.fill(ChogumiColors.accent)
                                } else {
                                    innerShape
                                        .fill(ChogumiColors.surface)
                                        .strokeBorder(
                                            ChogumiColors.strokeSubtle,
                                            lineWidth: ChogumiControlMetrics.strokeBorderWidth
                                        )
                                }
                            }
                            .contentShape(innerShape)
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
                    .disabled(!isEnabled)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            LazyVGrid(
                columns: Self.monthColumns,
                spacing: SearchFilterBentoMetrics.matrixHairlineGap
            ) {
                ForEach(1...SearchMetrics.monthsPerYear, id: \.self) { month in
                    let isSelected = isEnabled && airtime?.month == month
                    Button {
                        onSelectMonth(month)
                    } label: {
                        Text(verbatim: "\(String(month)) 月")
                            .font(ChogumiTypography.badge.monospacedDigit())
                            .fontWeight(isSelected ? .bold : .medium)
                            .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkPrimary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: SearchFilterBentoMetrics.monthCellMinHeight)
                            .background(isSelected ? ChogumiColors.accentSoft : ChogumiColors.elevated)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isEnabled)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .background(ChogumiColors.strokeSubtle)
            .clipShape(innerShape)
            .overlay {
                innerShape
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeBorderWidth
                    )
            }
        }
        .opacity(isEnabled ? 1.0 : ChogumiControlMetrics.disabledButtonOpacity)
    }
}

private nonisolated struct SearchEraRulerTicksShape: Shape {
    enum TickTier: Sendable {
        case major
        case minor
    }

    let scale: SearchAirtimeSliderScale
    let tier: TickTier

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let maxIdx = max(1, scale.upperUnboundedIndex)
        guard rect.width > 0, rect.height > 0 else { return path }

        for idx in 0...maxIdx {
            let year = scale.year(atIndex: idx)
            let isDecade = year != nil && (year ?? 0) % 10 == 0
            let isFiveYear = year != nil && (year ?? 0) % 5 == 0

            switch tier {
            case .major where !isDecade:
                continue
            case .minor where isDecade:
                continue
            default:
                break
            }

            let x = rect.minX + rect.width * CGFloat(idx) / CGFloat(maxIdx)
            let topFraction: CGFloat = isDecade ? 0.06 : (isFiveYear ? 0.30 : 0.52)
            let y1 = rect.minY + rect.height * topFraction
            let y2 = rect.maxY
            path.move(to: CGPoint(x: x, y: y1))
            path.addLine(to: CGPoint(x: x, y: y2))
        }
        return path
    }
}

private struct SearchYearRangeSliderView: View {
    let airtime: SearchAirtime?
    let scale: SearchAirtimeSliderScale
    let onChange: @MainActor (SearchAirtime?) -> Void

    @State private var boxWidth: CGFloat = 0
    @State private var activeHandle: SearchAirtimeRulerHandle?

    var body: some View {
        let lowerIndex = scale.indexForStartYear(airtime?.startYear)
        let upperIndex = scale.indexForEndYear(airtime?.endYear)
        let maxIndex = max(1, scale.upperUnboundedIndex)
        let horizontalInset = SearchFilterBentoMetrics.eraRulerHorizontalInset
        let usableWidth = max(0, boxWidth - horizontalInset * 2)
        let lowerX = horizontalInset + usableWidth * CGFloat(lowerIndex) / CGFloat(maxIndex)
        let upperX = horizontalInset + usableWidth * CGFloat(upperIndex) / CGFloat(maxIndex)
        let spanWidth = max(0, upperX - lowerX)
        let boxRadius = ChogumiRadius.concentric(
            outer: ChogumiRadius.lg,
            padding: ChogumiSpacing.xs
        )
        let boxShape = ChogumiCornerShape(radius: boxRadius)
        let bandHeight = SearchFilterBentoMetrics.eraRulerHandleHeight

        ZStack(alignment: .topLeading) {
            ZStack {
                SearchEraRulerTicksShape(scale: scale, tier: .minor)
                    .stroke(
                        ChogumiColors.strokeStrong,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )

                SearchEraRulerTicksShape(scale: scale, tier: .major)
                    .stroke(
                        ChogumiColors.inkTertiary,
                        lineWidth: ChogumiControlMetrics.strokeBorderWidth
                    )
            }
            .frame(height: SearchFilterBentoMetrics.eraRulerTicksHeight)
            .padding(.horizontal, horizontalInset)
            .padding(.top, SearchFilterBentoMetrics.eraRulerTicksTopInset)
            .accessibilityHidden(true)

            if spanWidth > 0.5 {
                Rectangle()
                    .fill(ChogumiColors.accentSoft)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(ChogumiColors.accent)
                            .frame(height: SearchFilterBentoMetrics.eraRulerBandBorderHeight)
                    }
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(ChogumiColors.accent)
                            .frame(height: SearchFilterBentoMetrics.eraRulerBandBorderHeight)
                    }
                    .frame(width: spanWidth, height: bandHeight)
                    .offset(x: lowerX, y: SearchFilterBentoMetrics.eraRulerBandTopInset)
                    .accessibilityHidden(true)
            }

            rulerHandleGrip
                .offset(
                    x: lowerX - SearchFilterBentoMetrics.eraRulerHandleWidth * 0.5,
                    y: SearchFilterBentoMetrics.eraRulerBandTopInset
                )

            if lowerIndex != upperIndex {
                rulerHandleGrip
                    .offset(
                        x: upperX - SearchFilterBentoMetrics.eraRulerHandleWidth * 0.5,
                        y: SearchFilterBentoMetrics.eraRulerBandTopInset
                    )
            }

            VStack {
                Spacer(minLength: 0)

                HStack {
                    Text(verbatim: "更早")
                    Spacer()
                    Text(verbatim: "1970")
                    Spacer()
                    Text(verbatim: "1990")
                    Spacer()
                    Text(verbatim: "2010")
                    Spacer()
                    Text(verbatim: "更晚")
                }
                .font(ChogumiTypography.numericBadge)
                .foregroundStyle(ChogumiColors.inkTertiary)
                .padding(.horizontal, horizontalInset)
                .padding(.bottom, ChogumiSpacing.xxs)
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: SearchFilterBentoMetrics.eraRulerHeight, maxHeight: SearchFilterBentoMetrics.eraRulerHeight)
        .background {
            boxShape
                .fill(ChogumiColors.surface)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                )
        }
        .clipShape(boxShape)
        .contentShape(boxShape)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            boxWidth = width
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    guard usableWidth > 0 else { return }
                    let clampedX = min(max(value.location.x - horizontalInset, 0), usableWidth)
                    let rawStep = clampedX / usableWidth * CGFloat(maxIndex)
                    let targetIndex = lround(Double(rawStep))

                    guard let handle = SearchFilterBentoPresentation.resolveRulerActiveHandle(
                        activeHandle: activeHandle,
                        lowerIndex: lowerIndex,
                        upperIndex: upperIndex,
                        targetIndex: targetIndex,
                        distanceToLower: abs(value.startLocation.x - lowerX),
                        distanceToUpper: abs(value.startLocation.x - upperX)
                    ) else {
                        return
                    }
                    activeHandle = handle

                    switch handle {
                    case .lower:
                        let clampedLower = min(targetIndex, upperIndex)
                        let updated = scale.airtime(from: airtime, lowerIndex: clampedLower, upperIndex: upperIndex)
                        if updated != airtime {
                            onChange(updated)
                        }
                    case .upper:
                        let clampedUpper = max(targetIndex, lowerIndex)
                        let updated = scale.airtime(from: airtime, lowerIndex: lowerIndex, upperIndex: clampedUpper)
                        if updated != airtime {
                            onChange(updated)
                        }
                    }
                }
                .onEnded { _ in
                    activeHandle = nil
                }
        )
        .sensoryFeedback(.selection, trigger: airtime)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "放送年份范围"))
        .accessibilityValue(Text(verbatim: airtime.airtimeReadout()))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                let next = min(scale.maxYear, (airtime?.startYear ?? scale.maxYear - 1) + 1)
                onChange(SearchAirtime(startYear: next, endYear: next))
            case .decrement:
                let prev = max(scale.minYear, (airtime?.startYear ?? scale.maxYear) - 1)
                onChange(SearchAirtime(startYear: prev, endYear: prev))
            @unknown default:
                break
            }
        }
    }

    private var rulerHandleGrip: some View {
        Capsule()
            .fill(ChogumiColors.accent)
            .frame(
                width: SearchFilterBentoMetrics.eraRulerHandleWidth,
                height: SearchFilterBentoMetrics.eraRulerHandleHeight
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        ChogumiColors.elevated,
                        lineWidth: SearchFilterBentoMetrics.eraRulerHandleHaloWidth
                    )
            }
            .accessibilityHidden(true)
    }
}

// MARK: - 7. 底部探索页模块固定状态卡

private struct FilterExplorePinBentoCardView: View {
    let isPinned: Bool
    let subjectType: SubjectType?
    let defaultModuleTitle: String
    let action: @MainActor () -> Void

    var body: some View {
        let outerShape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let badgeRadius = ChogumiRadius.concentric(
            outer: ChogumiRadius.lg,
            padding: ChogumiSpacing.xs
        )
        let badgeShape = ChogumiCornerShape(radius: badgeRadius)
        let subtitle: String = if isPinned {
            "已固定至\(subjectType.displayNameOrAll)探索页"
        } else if !defaultModuleTitle.isEmpty {
            "默认模块名：\(defaultModuleTitle)"
        } else {
            "将该筛选组合保存为探索页自定义模块"
        }

        Button(action: action) {
            HStack(spacing: ChogumiSpacing.sm) {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(ChogumiTypography.body.weight(.semibold))
                    .foregroundStyle(isPinned ? ChogumiColors.onAccent : ChogumiColors.accent)
                    .frame(
                        width: SearchFilterBentoMetrics.pinBadgeSide,
                        height: SearchFilterBentoMetrics.pinBadgeSide
                    )
                    .background(
                        isPinned ? ChogumiColors.accent : ChogumiColors.accentSoft,
                        in: badgeShape
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: isPinned ? "从探索页移除此模块" : "固定到探索页模块")
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(isPinned ? ChogumiColors.accent : ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    Text(verbatim: subtitle)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.sm)
            .background {
                outerShape
                    .fill(isPinned ? ChogumiColors.accentSoft : ChogumiColors.elevated)
                    .strokeBorder(
                        isPinned ? ChogumiColors.accent : ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeBorderWidth
                    )
            }
            .contentShape(outerShape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPinned ? .isSelected : [])
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Search Filter Bento - Resting Light") {
    let container = AppContainer()
    SearchFilterSheetView(
        viewModel: SearchViewModel.makePreviewFilterSheet(container: container),
        currentYear: 2026
    )
    .preferredColorScheme(.light)
}

#Preview("Search Filter Bento - Resting Dark") {
    let container = AppContainer()
    SearchFilterSheetView(
        viewModel: SearchViewModel.makePreviewFilterSheet(container: container),
        currentYear: 2026
    )
    .preferredColorScheme(.dark)
}

#Preview("Search Filter Bento - Airtime Expanded Dark") {
    let container = AppContainer()
    SearchFilterSheetView(
        viewModel: SearchViewModel.makePreviewFilterSheet(container: container),
        currentYear: 2026,
        initialExpandedDrawer: .airtime
    )
    .preferredColorScheme(.dark)
}
#endif
