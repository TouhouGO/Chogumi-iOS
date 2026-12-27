import ChogumiUI
import Observation
import SwiftUI

/// 进度变化只驱动顶部进度条，不让日志正文和整列留言订阅滚动位置。
@Observable
@MainActor
final class BlogReadingProgress {
    private(set) var value: Double = 0

    func update(_ next: Double) {
        guard next != value, abs(next - value) >= 0.005 || next == 0 || next == 1 else { return }
        value = next
    }
}

struct BlogReadingProgressRail: View {
    let progress: BlogReadingProgress

    var body: some View {
        GeometryReader { proxy in
            Rectangle()
                .fill(ChogumiColors.accent)
                .frame(
                    width: max(0, proxy.size.width * progress.value),
                    height: ReaderLayoutMetrics.readingProgressRailHeight
                )
        }
        .frame(height: ReaderLayoutMetrics.readingProgressRailHeight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
