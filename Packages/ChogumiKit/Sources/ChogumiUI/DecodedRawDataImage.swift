import Foundation
import SwiftUI

/// 解码内存中原始图片字节（静态图与多帧 GIF 验证码等）并复用到 `DecodedImageDisplayView`：
/// - 在后台 `@concurrent` 执行器通过 `DecodedImage.decodeAsync` 解码，避免阻塞 `@MainActor`；
/// - 跟随 `.task(id:)` 自动响应结构化并发取消，数据更新时即时清理旧解码图并展示占位视图。
public struct DecodedRawDataImage<Content: View, Placeholder: View>: View {
    private struct DecodeIdentity: Equatable {
        let data: Data?
        let maxPixelSize: Int?
        let maxAnimatedMemoryBytes: Int
    }

    private let data: Data?
    private let maxPixelSize: Int?
    private let maxAnimatedMemoryBytes: Int
    private let onSizeResolved: ((CGSize) -> Void)?
    private let onImageResolved: ((DecodedImage) -> Void)?
    private let content: (Image) -> Content
    private let placeholder: () -> Placeholder

    @State private var decodedIdentity: DecodeIdentity?
    @State private var decodedImage: DecodedImage?

    public init(
        data: Data?,
        maxPixelSize: Int? = nil,
        maxAnimatedMemoryBytes: Int = DecodedImage.defaultMaxAnimatedMemoryBytes,
        onSizeResolved: ((CGSize) -> Void)? = nil,
        onImageResolved: ((DecodedImage) -> Void)? = nil,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.data = data
        self.maxPixelSize = maxPixelSize
        self.maxAnimatedMemoryBytes = maxAnimatedMemoryBytes
        self.onSizeResolved = onSizeResolved
        self.onImageResolved = onImageResolved
        self.content = content
        self.placeholder = placeholder
    }

    public var body: some View {
        let currentIdentity = DecodeIdentity(
            data: data,
            maxPixelSize: maxPixelSize,
            maxAnimatedMemoryBytes: maxAnimatedMemoryBytes
        )

        Group {
            if decodedIdentity == currentIdentity, let decodedImage {
                DecodedImageDisplayView(decoded: decodedImage, content: content)
            } else {
                placeholder()
            }
        }
        .task(id: currentIdentity) {
            await decodeIfNeeded(for: currentIdentity)
        }
    }

    @MainActor
    private func decodeIfNeeded(for targetIdentity: DecodeIdentity) async {
        guard let data, !data.isEmpty else {
            decodedIdentity = nil
            decodedImage = nil
            return
        }
        if decodedIdentity == targetIdentity, decodedImage != nil {
            return
        }

        decodedIdentity = nil
        decodedImage = nil

        let resolved = await Self.decode(
            data: data,
            maxPixelSize: maxPixelSize,
            maxAnimatedMemoryBytes: maxAnimatedMemoryBytes
        )
        guard !Task.isCancelled else { return }

        if let resolved {
            decodedIdentity = targetIdentity
            decodedImage = resolved
            let size = resolved.pixelSize
            if size.width > 0 && size.height > 0 {
                onSizeResolved?(size)
            }
            onImageResolved?(resolved)
        } else {
            decodedIdentity = nil
            decodedImage = nil
        }
    }

    internal static func decode(
        data: Data?,
        maxPixelSize: Int? = nil,
        maxAnimatedMemoryBytes: Int = DecodedImage.defaultMaxAnimatedMemoryBytes
    ) async -> DecodedImage? {
        guard let data, !data.isEmpty, !Task.isCancelled else {
            return nil
        }
        return await DecodedImage.decodeAsync(
            data: data,
            maxPixelSize: maxPixelSize,
            maxAnimatedMemoryBytes: maxAnimatedMemoryBytes
        )
    }
}
