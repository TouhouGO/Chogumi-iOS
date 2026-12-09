import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI
import UIKit

private struct AppUpdateSharePayload: Identifiable, Equatable {
    let id = UUID()
    let fileURL: URL
}

private struct ReadyShareKey: Equatable {
    let versionCode: Int
    let fileURL: URL
}

/// 全局四阶段版本更新底部面板（挂载于 `MainShellView`）：
/// - 阶段 A（`Offer`）：新版本提示、去 Markdown 中文更新说明与三动作（下载更新 / 不再提示 / 忽略此版）；
/// - 阶段 B（`Downloading`）：应用作用域流式下载与 `CryptoKit.SHA256` 校验进度，锁定手势关闭；
/// - 阶段 C（`Ready`）：SHA-256 校验通过后自动拉起原生 `UIActivityViewController` 移交签名器或存储到「文件」；
/// - 阶段 D（`Failed`）：下载或校验异常兜底（重试下载 / 在 Safari 下载 / 取消）。
struct AppUpdateSheet: View {
    let stage: AppUpdateSheetStage
    let installedVersion: String
    let appIcon: AppIcon
    let onDownload: @MainActor (AppRelease) -> Void
    let onStopPrompting: @MainActor () -> Void
    let onIgnore: @MainActor (AppRelease) -> Void
    let onDismissOffer: @MainActor () -> Void
    let onCloseDownload: @MainActor () -> Void

    @State private var activeSharePayload: AppUpdateSharePayload?
    @State private var lastAutoPresentedKey: ReadyShareKey?

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var currentReadyKey: ReadyShareKey? {
        guard case .ready(let release, let fileURL, _) = stage else {
            return nil
        }
        return ReadyShareKey(versionCode: release.versionCode, fileURL: fileURL)
    }

    var body: some View {
        ZStack {
            stageBody(for: stage)
                .id(stage.stageIdentity)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
            value: stage.stageIdentity
        )
        .background {
            ChogumiColors.elevated
                .ignoresSafeArea()
        }
        .interactiveDismissDisabled(stage.isInteractiveDismissDisabled)
        .onChange(of: currentReadyKey, initial: true) { _, nextKey in
            guard let nextKey else {
                lastAutoPresentedKey = nil
                activeSharePayload = nil
                return
            }
            if lastAutoPresentedKey != nextKey {
                lastAutoPresentedKey = nextKey
                activeSharePayload = AppUpdateSharePayload(fileURL: nextKey.fileURL)
            }
        }
        .sheet(item: $activeSharePayload) { payload in
            AppUpdateActivityShareSheet(fileURL: payload.fileURL) { completed in
                activeSharePayload = nil
                if completed {
                    onCloseDownload()
                }
            }
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private func stageBody(for currentStage: AppUpdateSheetStage) -> some View {
        switch currentStage {
        case .offer(let release):
            offerStageView(release: release)
        case .downloading(let release, let receivedBytes, let totalBytes, let isVerifying):
            downloadingStageView(
                release: release,
                receivedBytes: receivedBytes,
                totalBytes: totalBytes,
                isVerifying: isVerifying
            )
        case .ready(let release, let fileURL, let fileSizeBytes):
            readyStageView(release: release, fileURL: fileURL, fileSizeBytes: fileSizeBytes)
        case .failed(let release, let failure):
            failedStageView(release: release, failure: failure)
        }
    }

    // MARK: - 阶段 A：发现新版本提示

    private func offerStageView(release: AppRelease) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                    HStack(alignment: .top, spacing: ChogumiSpacing.md) {
                        appGlyphView

                        VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                            HStack(spacing: ChogumiSpacing.xs) {
                                Text(verbatim: AppUpdateSheetStage.offerTitle(for: release))
                                    .font(ChogumiTypography.sectionTitle)
                                    .monospacedDigit()
                                    .foregroundStyle(ChogumiColors.inkPrimary)

                                if release.isPrerelease {
                                    Text(verbatim: "预发布")
                                        .font(ChogumiTypography.badge)
                                        .foregroundStyle(ChogumiColors.warning)
                                        .padding(.horizontal, ChogumiSpacing.xs)
                                        .padding(.vertical, 2)
                                        .background(ChogumiColors.warningSoft, in: Capsule())
                                }
                            }

                            HStack(spacing: ChogumiSpacing.md) {
                                Text(verbatim: "当前版本 \(installedVersion)")
                                Text(verbatim: "构建号 \(release.versionCode)")
                            }
                            .font(ChogumiTypography.meta)
                            .monospacedDigit()
                            .foregroundStyle(ChogumiColors.inkSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        closeCircleButton(accessibilityLabel: "暂时关闭", action: onDismissOffer)
                    }

                    Text(verbatim: AppUpdateSheetStage.offerBody(for: release))
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let notes = release.notes, !notes.isEmpty {
                        releaseNotesWell(notes: notes)
                    }
                }
                .padding(.horizontal, ChogumiSpacing.lg)
                .padding(.top, UpdateSheetLayoutMetrics.sheetTopPaddingWithGrabber)
                .padding(.bottom, ChogumiSpacing.md)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollEdgeEffectStyle(.soft, for: .top)

            VStack(spacing: ChogumiSpacing.xs) {
                ChogumiPrimaryButton(
                    "下载更新",
                    systemImage: "arrow.down.circle.fill",
                    variant: .solidAccent,
                    expands: true
                ) {
                    onDownload(release)
                }

                HStack(spacing: ChogumiSpacing.xs) {
                    ChogumiSecondaryButton(
                        "不再提示",
                        systemImage: "bell.slash",
                        variant: .surfacePill,
                        expands: true,
                        action: onStopPrompting
                    )

                    ChogumiSecondaryButton(
                        "忽略此版",
                        systemImage: "eye.slash",
                        variant: .surfacePill,
                        expands: true
                    ) {
                        onIgnore(release)
                    }
                }
            }
            .padding(.horizontal, ChogumiSpacing.lg)
            .padding(.top, ChogumiSpacing.xs)
            .padding(.bottom, ChogumiSpacing.lg)
        }
    }

    private func releaseNotesWell(notes: String) -> some View {
        let wellShape = RoundedRectangle(cornerRadius: ChogumiRadius.lg, style: .continuous)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            Text(verbatim: "更新内容")
                .font(ChogumiTypography.badge)
                .foregroundStyle(ChogumiColors.inkSecondary)

            ScrollView {
                Text(verbatim: notes)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: UpdateSheetLayoutMetrics.notesMaxHeight)
        }
        .padding(ChogumiSpacing.md)
        .background(ChogumiColors.surface, in: wellShape)
        .overlay {
            wellShape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        }
    }

    // MARK: - 阶段 B：应用内流式下载与 SHA-256 校验进度

    private func downloadingStageView(
        release: AppRelease,
        receivedBytes: Int64,
        totalBytes: Int64?,
        isVerifying: Bool
    ) -> some View {
        let wellShape = RoundedRectangle(cornerRadius: ChogumiRadius.lg, style: .continuous)
        let fraction = UpdateProgressFormatting.progressFraction(
            receivedBytes: receivedBytes,
            totalBytes: totalBytes
        )
        let percentText = UpdateProgressFormatting.percentageText(
            receivedBytes: receivedBytes,
            totalBytes: totalBytes
        )
        let detailText = UpdateProgressFormatting.progressDetailText(
            receivedBytes: receivedBytes,
            totalBytes: totalBytes,
            isVerifying: isVerifying
        )

        return VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
            HStack(alignment: .center, spacing: ChogumiSpacing.md) {
                appGlyphView

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: "正在下载 \(release.versionName)")
                        .font(ChogumiTypography.sectionTitle)
                        .monospacedDigit()
                        .foregroundStyle(ChogumiColors.inkPrimary)

                    Text(verbatim: release.ipaFileName)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                if let fraction, !isVerifying {
                    ProgressView(value: fraction, total: 1.0)
                        .tint(ChogumiColors.accent)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(ChogumiColors.accent)
                }

                HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.sm) {
                    Text(verbatim: detailText)
                        .font(ChogumiTypography.meta)
                        .monospacedDigit()
                        .foregroundStyle(ChogumiColors.inkSecondary)

                    Spacer()

                    if let percentText {
                        Text(verbatim: percentText)
                            .font(ChogumiTypography.meta.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(ChogumiColors.inkPrimary)
                    }
                }
            }
            .padding(ChogumiSpacing.md)
            .background(ChogumiColors.surface, in: wellShape)
            .overlay {
                wellShape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            }

            Spacer(minLength: 0)

            ChogumiSecondaryButton(
                "取消下载",
                systemImage: "xmark",
                variant: .surfacePill,
                expands: true,
                action: onCloseDownload
            )
        }
        .padding(.horizontal, ChogumiSpacing.lg)
        .padding(.top, ChogumiSpacing.xl)
        .padding(.bottom, ChogumiSpacing.lg)
    }

    // MARK: - 阶段 C：SHA-256 校验通过与原生分享导入

    private func readyStageView(
        release: AppRelease,
        fileURL: URL,
        fileSizeBytes: Int64
    ) -> some View {
        let cardShape = RoundedRectangle(cornerRadius: ChogumiRadius.lg, style: .continuous)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
            HStack(alignment: .top, spacing: ChogumiSpacing.md) {
                statusBadgeBox(
                    systemName: "checkmark.seal.fill",
                    foreground: ChogumiColors.positive,
                    background: ChogumiColors.positiveSoft
                )

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: "安装包已就绪")
                        .font(ChogumiTypography.sectionTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)

                    Text(verbatim: "版本 \(release.versionName)  已完成完整性校验")
                        .font(ChogumiTypography.meta)
                        .monospacedDigit()
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                closeCircleButton(accessibilityLabel: "稍后处理", action: onCloseDownload)
            }

            HStack(spacing: ChogumiSpacing.md) {
                Image(systemName: "doc.zipper")
                    .font(ChogumiTypography.body.weight(.semibold))
                    .foregroundStyle(ChogumiColors.accent)
                    .frame(
                        width: UpdateSheetLayoutMetrics.fileIconBoxSize,
                        height: UpdateSheetLayoutMetrics.fileIconBoxSize
                    )
                    .background(
                        ChogumiColors.accentSoft,
                        in: RoundedRectangle(
                            cornerRadius: UpdateSheetLayoutMetrics.fileIconCornerRadius,
                            style: .continuous
                        )
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: release.ipaFileName)
                        .font(ChogumiTypography.body.weight(.medium))
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    Text(verbatim: UpdateProgressFormatting.verifiedFileSubtitle(fileSizeBytes: fileSizeBytes))
                        .font(ChogumiTypography.meta)
                        .monospacedDigit()
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(ChogumiSpacing.md)
            .background(ChogumiColors.surface, in: cardShape)
            .overlay {
                cardShape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            }

            Spacer(minLength: 0)

            VStack(spacing: ChogumiSpacing.xs) {
                ChogumiPrimaryButton(
                    "导入安装工具",
                    systemImage: "square.and.arrow.up",
                    variant: .solidAccent,
                    expands: true
                ) {
                    activeSharePayload = AppUpdateSharePayload(fileURL: fileURL)
                }

                ChogumiSecondaryButton(
                    "稍后处理",
                    systemImage: "xmark",
                    variant: .surfacePill,
                    expands: true,
                    action: onCloseDownload
                )
            }
        }
        .padding(.horizontal, ChogumiSpacing.lg)
        .padding(.top, UpdateSheetLayoutMetrics.sheetTopPaddingWithGrabber)
        .padding(.bottom, ChogumiSpacing.lg)
    }

    // MARK: - 阶段 D：下载或校验失败兜底

    private func failedStageView(release: AppRelease, failure: Failure) -> some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
            HStack(alignment: .top, spacing: ChogumiSpacing.md) {
                statusBadgeBox(
                    systemName: "exclamationmark.triangle.fill",
                    foreground: ChogumiColors.danger,
                    background: ChogumiColors.dangerSoft
                )

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: "未能完成下载")
                        .font(ChogumiTypography.sectionTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)

                    Text(verbatim: "目标版本 \(release.versionName)")
                        .font(ChogumiTypography.meta)
                        .monospacedDigit()
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                Text(verbatim: failure.userMessage)
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(verbatim: "可重试应用内校验下载，或改用 Safari 直接下载安装包附件。")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            VStack(spacing: ChogumiSpacing.xs) {
                ChogumiPrimaryButton(
                    "重试下载",
                    systemImage: "arrow.clockwise",
                    variant: .solidAccent,
                    expands: true
                ) {
                    onDownload(release)
                }

                HStack(spacing: ChogumiSpacing.xs) {
                    ChogumiSecondaryButton(
                        "在 Safari 下载",
                        systemImage: "safari",
                        variant: .surfacePill,
                        expands: true
                    ) {
                        let targetURL = release.ipaURL
                        onCloseDownload()
                        openURL(targetURL)
                    }

                    ChogumiSecondaryButton(
                        "取消",
                        systemImage: "xmark",
                        variant: .surfacePill,
                        expands: true,
                        action: onCloseDownload
                    )
                }
            }
        }
        .padding(.horizontal, ChogumiSpacing.lg)
        .padding(.top, UpdateSheetLayoutMetrics.sheetTopPaddingWithGrabber)
        .padding(.bottom, ChogumiSpacing.lg)
    }

    // MARK: - 共享子部件

    private var appGlyphView: some View {
        let iconSpec = AppIconCatalog.spec(for: appIcon)
        let shape = RoundedRectangle(
            cornerRadius: UpdateSheetLayoutMetrics.appGlyphCornerRadius,
            style: .continuous
        )

        return Image(iconSpec.previewAssetName)
            .resizable()
            .scaledToFill()
            .frame(
                width: UpdateSheetLayoutMetrics.appGlyphSize,
                height: UpdateSheetLayoutMetrics.appGlyphSize
            )
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            }
            .accessibilityHidden(true)
    }

    private func statusBadgeBox(
        systemName: String,
        foreground: Color,
        background: Color
    ) -> some View {
        Image(systemName: systemName)
            .font(ChogumiTypography.sectionTitle)
            .foregroundStyle(foreground)
            .frame(
                width: UpdateSheetLayoutMetrics.statusIconBoxSize,
                height: UpdateSheetLayoutMetrics.statusIconBoxSize
            )
            .background(
                background,
                in: RoundedRectangle(
                    cornerRadius: UpdateSheetLayoutMetrics.statusIconCornerRadius,
                    style: .continuous
                )
            )
            .accessibilityHidden(true)
    }

    private func closeCircleButton(
        accessibilityLabel: String,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(ChogumiTypography.actionCompact)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .frame(
                    width: UpdateSheetLayoutMetrics.closeButtonSide,
                    height: UpdateSheetLayoutMetrics.closeButtonSide
                )
                .background(ChogumiColors.surface, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
    }
}

/// 原生系统分享表桥接：将已通过 SHA-256 校验的本地 `.ipa` 文件按 UTType 移交系统分享菜单，
/// 支持一键导入设备端签名工具、隔空投送至 Mac 或存储到「文件」，零硬编码第三方 URL Scheme。
private struct AppUpdateActivityShareSheet: UIViewControllerRepresentable {
    let fileURL: URL
    let onComplete: @MainActor (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(
            activityItems: [fileURL],
            applicationActivities: nil
        )
        controller.completionWithItemsHandler = { _, completed, _, _ in
            Task { @MainActor in
                onComplete(completed)
            }
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

#if DEBUG
#Preview("AppUpdateSheet - Offer") {
    let sample = AppRelease(
        versionName: "0.2.0",
        versionCode: 200,
        ipaFileName: "Chogumi-0.2.0-Release-unsigned.ipa",
        ipaURL: URL(string: "https://github.com/TouhouGO/Chogumi-iOS/releases/download/v0.2.0/Chogumi-0.2.0-Release-unsigned.ipa")!,
        sha256: String(repeating: "b", count: 64),
        isPrerelease: false,
        notes: "新增与改进\n- 支持应用内检查 GitHub Release 新版本\n- 下载完成后流式核验 SHA-256 摘要并拉起系统分享菜单",
        notesKnown: true
    )
    AppUpdateSheet(
        stage: .offer(sample),
        installedVersion: "0.1.0",
        appIcon: .sakuraPink,
        onDownload: { _ in },
        onStopPrompting: {},
        onIgnore: { _ in },
        onDismissOffer: {},
        onCloseDownload: {}
    )
}

#Preview("AppUpdateSheet - Downloading") {
    let sample = AppRelease(
        versionName: "0.2.0",
        versionCode: 200,
        ipaFileName: "Chogumi-0.2.0-Release-unsigned.ipa",
        ipaURL: URL(string: "https://github.com/TouhouGO/Chogumi-iOS/releases/download/v0.2.0/Chogumi-0.2.0-Release-unsigned.ipa")!,
        sha256: String(repeating: "b", count: 64)
    )
    AppUpdateSheet(
        stage: .downloading(
            release: sample,
            receivedBytes: 16 * 1024 * 1024,
            totalBytes: 24 * 1024 * 1024,
            isVerifying: false
        ),
        installedVersion: "0.1.0",
        appIcon: .sakuraPink,
        onDownload: { _ in },
        onStopPrompting: {},
        onIgnore: { _ in },
        onDismissOffer: {},
        onCloseDownload: {}
    )
}

#Preview("AppUpdateSheet - Failed") {
    let sample = AppRelease(
        versionName: "0.2.0",
        versionCode: 200,
        ipaFileName: "Chogumi-0.2.0-Release-unsigned.ipa",
        ipaURL: URL(string: "https://github.com/TouhouGO/Chogumi-iOS/releases/download/v0.2.0/Chogumi-0.2.0-Release-unsigned.ipa")!,
        sha256: String(repeating: "b", count: 64)
    )
    AppUpdateSheet(
        stage: .failed(release: sample, failure: .rejected(.updatePackageMismatch)),
        installedVersion: "0.1.0",
        appIcon: .sakuraPink,
        onDownload: { _ in },
        onStopPrompting: {},
        onIgnore: { _ in },
        onDismissOffer: {},
        onCloseDownload: {}
    )
}
#endif
