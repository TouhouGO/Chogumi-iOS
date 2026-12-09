import ChogumiUI
import UIKit

/// 基于 `UIApplication.shared` 的桌面备用图标系统适配器。
@MainActor
final class UIKitAppIconPlatformClient: AppIconPlatformClient {
    var supportsAlternateIcons: Bool {
        UIApplication.shared.supportsAlternateIcons
    }

    var currentAlternateIconName: String? {
        UIApplication.shared.alternateIconName
    }

    func setAlternateIconName(_ alternateIconName: String?) async throws {
        try await UIApplication.shared.setAlternateIconName(alternateIconName)
    }
}
