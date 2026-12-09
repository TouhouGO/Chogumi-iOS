import ChogumiModel
import SwiftUI

// MARK: - 7 族 Bangumi 表情面板共享常量与家族元数据

/// 7 族 Bangumi 表情面板几何尺度与官方代表图标映射（对齐 `SmileyCatalog.Family` 面板顺序）。
public enum SmileyPickerLayoutMetrics {
    public nonisolated static let defaultPanelHeight: CGFloat = 268
    public nonisolated static let minPanelHeight: CGFloat = 236
    public nonisolated static let maxPanelHeight: CGFloat = 360
    public nonisolated static let compactMinPanelHeight: CGFloat = 120
    public nonisolated static let softwareKeyboardThreshold: CGFloat = 120
    public nonisolated static let minPreservedUpperHeight: CGFloat = 180
    public nonisolated static let tabBarHeight: CGFloat = 44
    public nonisolated static let tabIconSize: CGFloat = 22
    public nonisolated static let smallCellSide: CGFloat = 44
    public nonisolated static let smallSmileySize: CGFloat = 24
    public nonisolated static let largeCellWidth: CGFloat = 76
    public nonisolated static let largeCellHeight: CGFloat = 72
    public nonisolated static let largeSmileySize: CGFloat = 44
    public nonisolated static let kaomojiCellHeight: CGFloat = 44

    /// 各家族页签代表表情编码（与官方页签图标一致；颜文字家族返回 `nil` 使用文字 `=w=`）。
    public nonisolated static func representativeCode(for family: SmileyCatalog.Family) -> String? {
        switch family {
        case .tv: "bgm38"
        case .tvVS: "bgm200"
        case .tv500: "bgm500"
        case .classic: "bgm01"
        case .musume: "musume_06"
        case .blake: "blake_06"
        case .kaomoji: nil
        }
    }

    /// 家族无障碍标签与说明名称。
    public nonisolated static func accessibilityTitle(for family: SmileyCatalog.Family) -> String {
        switch family {
        case .tv: "Bangumi TV 表情"
        case .tvVS: "TV VS 表情"
        case .tv500: "TV 500 表情"
        case .classic: "经典 BGM 表情"
        case .musume: "Bangumi 娘大表情"
        case .blake: "Blake 大表情"
        case .kaomoji: "颜文字"
        }
    }

    /// 钳制跟随系统键盘同步后的面板高度，避免异常键盘高度把编辑器挤扁或留空。
    public nonisolated static func clampedPanelHeight(_ rawHeight: CGFloat) -> CGFloat {
        guard rawHeight.isFinite, rawHeight > 0 else { return defaultPanelHeight }
        return min(max(rawHeight, minPanelHeight), maxPanelHeight)
    }

    /// 钳制实际渲染高度（允许横屏或紧凑高度按舞台预算收敛至 `compactMinPanelHeight`）。
    public nonisolated static func clampedRenderHeight(_ rawHeight: CGFloat) -> CGFloat {
        guard rawHeight.isFinite, rawHeight > 0 else { return defaultPanelHeight }
        return min(max(rawHeight, compactMinPanelHeight), maxPanelHeight)
    }

    /// 结合实测软件键盘重叠高度与当前可用舞台高度，解析不会挤压上方编辑区的目标表情面板高度。
    public nonisolated static func resolvedPanelHeight(
        measuredKeyboardOverlap: CGFloat?,
        stageHeight: CGFloat
    ) -> CGFloat {
        let baseTarget = measuredKeyboardOverlap.map(clampedPanelHeight) ?? defaultPanelHeight
        guard stageHeight.isFinite, stageHeight > 0 else { return baseTarget }
        let stageBudget = max(compactMinPanelHeight, stageHeight - minPreservedUpperHeight)
        return min(baseTarget, stageBudget)
    }

    /// 按实时软件键盘重叠量动态消长可见表情槽位高度：
    /// 键盘收起或重开期间保持 `liveKeyboardOverlap + visibleSlotHeight == panelHeight`，使工具栏与正文框零跳动、零双倍叠加挤压。
    public nonisolated static func visibleSlotHeight(
        isOpen: Bool,
        isHandingOverToKeyboard: Bool,
        panelHeight: CGFloat,
        liveKeyboardOverlap: CGFloat
    ) -> CGFloat {
        guard isOpen || isHandingOverToKeyboard else { return 0 }
        let clampedOverlap = liveKeyboardOverlap.isFinite ? max(0, liveKeyboardOverlap) : 0
        return max(0, panelHeight - clampedOverlap)
    }
}

// MARK: - 共享 7 族 Bangumi 表情选择器

/// 全应用统一的 7 族 Bangumi 表情面板（供统一 BBCode 编辑器与站内短信快发坞复用）。
public struct ChogumiSmileyPicker: View {
    public let height: CGFloat
    public let isDisabled: Bool
    public let onSelectSmileyCode: @MainActor (String) -> Void

    @State private var selectedFamily: SmileyCatalog.Family = .tv
    @Environment(\.chogumiMediaURLResolver) private var mediaURLResolver

    public init(
        height: CGFloat = SmileyPickerLayoutMetrics.defaultPanelHeight,
        isDisabled: Bool = false,
        onSelectSmileyCode: @escaping @MainActor (String) -> Void
    ) {
        self.height = height
        self.isDisabled = isDisabled
        self.onSelectSmileyCode = onSelectSmileyCode
    }

    public var body: some View {
        VStack(spacing: 0) {
            familyTabStrip

            Rectangle()
                .fill(ChogumiColors.strokeSubtle)
                .frame(height: ChogumiControlMetrics.strokeHairlineWidth)
                .accessibilityHidden(true)

            ScrollView(.vertical) {
                smileyGrid(for: selectedFamily)
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .padding(.vertical, ChogumiSpacing.sm)
            }
            .scrollIndicators(.hidden)
        }
        .frame(height: SmileyPickerLayoutMetrics.clampedRenderHeight(height))
        .frame(maxWidth: .infinity)
        .background(ChogumiColors.elevated, ignoresSafeAreaEdges: .bottom)
    }

    private var familyTabStrip: some View {
        HStack(spacing: ChogumiSpacing.xxs) {
            ForEach(SmileyCatalog.Family.allCases, id: \.self) { family in
                let isSelected = selectedFamily == family
                Button {
                    selectedFamily = family
                } label: {
                    Group {
                        if let repCode = SmileyPickerLayoutMetrics.representativeCode(for: family),
                           let url = mediaURLResolver.smileyURL(code: repCode) {
                            CachedAsyncImage(url: url, maxPixelSize: 96) { image in
                                image
                                    .resizable()
                                    .interpolation(SmileyCatalog.scale(of: family) == .small ? .none : .high)
                                    .scaledToFit()
                            } placeholder: {
                                Color.clear
                            }
                            .frame(
                                width: SmileyPickerLayoutMetrics.tabIconSize,
                                height: SmileyPickerLayoutMetrics.tabIconSize
                            )
                        } else {
                            Text(verbatim: "=w=")
                                .font(ChogumiTypography.badge.weight(.semibold))
                                .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background(
                        isSelected ? ChogumiColors.accentSoft : Color.clear,
                        in: ChogumiCornerShape(radius: ChogumiRadius.sm)
                    )
                    .contentShape(ChogumiCornerShape(radius: ChogumiRadius.sm))
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)
                .accessibilityLabel(Text(verbatim: SmileyPickerLayoutMetrics.accessibilityTitle(for: family)))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, ChogumiSpacing.xs)
        .frame(height: SmileyPickerLayoutMetrics.tabBarHeight)
    }

    @ViewBuilder
    private func smileyGrid(for family: SmileyCatalog.Family) -> some View {
        let codes = SmileyCatalog.codes(of: family)

        switch family {
        case .kaomoji:
            let columns = [GridItem(.adaptive(minimum: 76, maximum: 112), spacing: ChogumiSpacing.xs)]
            LazyVGrid(columns: columns, spacing: ChogumiSpacing.xs) {
                ForEach(codes, id: \.self) { code in
                    Button {
                        onSelectSmileyCode(code)
                    } label: {
                        Text(verbatim: code)
                            .font(ChogumiTypography.body)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .frame(height: SmileyPickerLayoutMetrics.kaomojiCellHeight)
                            .background(
                                ChogumiColors.surface,
                                in: ChogumiCornerShape(radius: ChogumiRadius.sm)
                            )
                            .contentShape(ChogumiCornerShape(radius: ChogumiRadius.sm))
                    }
                    .buttonStyle(.plain)
                    .disabled(isDisabled)
                    .accessibilityLabel(Text(verbatim: "颜文字 \(code)"))
                }
            }

        case .musume, .blake:
            let columns = [GridItem(.adaptive(minimum: SmileyPickerLayoutMetrics.largeCellWidth, maximum: 100), spacing: ChogumiSpacing.xs)]
            LazyVGrid(columns: columns, spacing: ChogumiSpacing.xs) {
                ForEach(codes, id: \.self) { code in
                    let displayName = SmileyCatalog.name(of: code)
                    Button {
                        onSelectSmileyCode(code)
                    } label: {
                        VStack(spacing: ChogumiSpacing.xxs) {
                            if let url = mediaURLResolver.smileyURL(code: code) {
                                CachedAsyncImage(url: url, maxPixelSize: 160) { image in
                                    image
                                        .resizable()
                                        .interpolation(.high)
                                        .scaledToFit()
                                } placeholder: {
                                    ChogumiCornerShape(radius: ChogumiRadius.xs)
                                        .fill(ChogumiColors.skeletonFill)
                                }
                                .frame(
                                    width: SmileyPickerLayoutMetrics.largeSmileySize,
                                    height: SmileyPickerLayoutMetrics.largeSmileySize
                                )
                            }

                            if let displayName {
                                Text(verbatim: displayName)
                                    .font(ChogumiTypography.badge)
                                    .foregroundStyle(ChogumiColors.inkSecondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: SmileyPickerLayoutMetrics.largeCellHeight)
                        .contentShape(ChogumiCornerShape(radius: ChogumiRadius.sm))
                    }
                    .buttonStyle(.plain)
                    .disabled(isDisabled)
                    .accessibilityLabel(Text(verbatim: displayName ?? code))
                }
            }

        case .tv, .tvVS, .tv500, .classic:
            let columns = [GridItem(.adaptive(minimum: SmileyPickerLayoutMetrics.smallCellSide, maximum: 56), spacing: ChogumiSpacing.xxs)]
            LazyVGrid(columns: columns, spacing: ChogumiSpacing.xxs) {
                ForEach(codes, id: \.self) { code in
                    Button {
                        onSelectSmileyCode(code)
                    } label: {
                        ZStack {
                            if let url = mediaURLResolver.smileyURL(code: code) {
                                CachedAsyncImage(url: url, maxPixelSize: 96) { image in
                                    image
                                        .resizable()
                                        .interpolation(.none)
                                        .scaledToFit()
                                } placeholder: {
                                    Color.clear
                                }
                                .frame(
                                    width: SmileyPickerLayoutMetrics.smallSmileySize,
                                    height: SmileyPickerLayoutMetrics.smallSmileySize
                                )
                            } else {
                                Text(verbatim: code)
                                    .font(ChogumiTypography.badge)
                                    .foregroundStyle(ChogumiColors.inkSecondary)
                            }
                        }
                        .frame(
                            width: SmileyPickerLayoutMetrics.smallCellSide,
                            height: SmileyPickerLayoutMetrics.smallCellSide
                        )
                        .contentShape(ChogumiCornerShape(radius: ChogumiRadius.sm))
                    }
                    .buttonStyle(.plain)
                    .disabled(isDisabled)
                    .accessibilityLabel(Text(verbatim: "表情 \(code)"))
                }
            }
        }
    }
}
