import ChogumiModel
import SwiftUI

/// 全应用收藏五态状态机图标与语义色单一真源（解耦自具体展示容器，供封面圆标、作品详情底部拇指坞与收藏编辑状态选择器等共用）：
/// - `.doing` -> `"play.fill"` + `ChogumiColors.collectionDoing`
/// - `.done` -> `"checkmark"` + `ChogumiColors.collectionDone`
/// - `.wish` -> `"star.fill"` + `ChogumiColors.collectionWish`
/// - `.onHold` -> `"pause.fill"` + `ChogumiColors.collectionOnHold`
/// - `.dropped` -> `"xmark"` + `ChogumiColors.collectionDropped`
/// - `.unknown` -> `nil`
public enum ChogumiCollectionStatusSymbol {
    /// `play.fill` 三角形在圆形容器居中时的水平视觉重心微调量。
    public nonisolated static let playOpticalOffsetX: CGFloat = 0.5

    /// 收藏五态对应的已核实 SF Symbol 名称（`.unknown` 返回 `nil`）。
    public nonisolated static func symbolName(for collectionType: CollectionType) -> String? {
        switch collectionType {
        case .doing: "play.fill"
        case .done: "checkmark"
        case .wish: "star.fill"
        case .onHold: "pause.fill"
        case .dropped: "xmark"
        case .unknown: nil
        }
    }

    /// 收藏五态对应的语义色（统一走 `ChogumiColors` 主题令牌）。
    public nonisolated static func semanticColor(for collectionType: CollectionType) -> Color {
        ChogumiColors.collectionColor(for: collectionType)
    }

    /// 圆形容器居中时的视觉水平微调量（仅 `play.fill` 需要微右移补偿视觉重心）。
    public nonisolated static func opticalOffsetX(for collectionType: CollectionType) -> CGFloat {
        collectionType == .doing ? playOpticalOffsetX : 0
    }
}

/// 独立可复用的收藏五态状态机图标原语：
/// 不绑定封面圆标或任何特定业务容器，默认采用五态语义色，支持按容器需要覆写前景色、字体、符号字重与圆形重心微调。
public struct ChogumiCollectionStatusIcon: View {
    public let collectionType: CollectionType
    public let font: Font
    public let fontWeight: Font.Weight?
    public let imageScale: Image.Scale
    public let tint: Color?
    public let appliesOpticalOffset: Bool

    public init(
        collectionType: CollectionType,
        font: Font = ChogumiTypography.actionSecondary,
        fontWeight: Font.Weight? = nil,
        imageScale: Image.Scale = .medium,
        tint: Color? = nil,
        appliesOpticalOffset: Bool = false
    ) {
        self.collectionType = collectionType
        self.font = font
        self.fontWeight = fontWeight
        self.imageScale = imageScale
        self.tint = tint
        self.appliesOpticalOffset = appliesOpticalOffset
    }

    public var body: some View {
        if let symbol = ChogumiCollectionStatusSymbol.symbolName(for: collectionType) {
            Image(systemName: symbol)
                .font(font)
                .fontWeight(fontWeight)
                .imageScale(imageScale)
                .foregroundStyle(tint ?? ChogumiCollectionStatusSymbol.semanticColor(for: collectionType))
                .offset(x: appliesOpticalOffset ? ChogumiCollectionStatusSymbol.opticalOffsetX(for: collectionType) : 0)
        }
    }
}
