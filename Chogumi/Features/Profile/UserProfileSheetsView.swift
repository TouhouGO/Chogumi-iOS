import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import PhotosUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 个人资料详情面板（@username ⓘ 打开：加入日期 / 常驻地 / 个人主页 / BBCode 自我介绍）

struct UserProfileInfoSheet: View {
    let identity: ProfileIdentityPresentation
    let isSelf: Bool
    let container: AppContainer
    let navigation: ProfileNavigationActions

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
                    basicFieldsGroup

                    if !identity.bio.isEmpty {
                        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                            Text(verbatim: "自我介绍")
                                .font(ChogumiTypography.badge.weight(.semibold))
                                .foregroundStyle(ChogumiColors.inkSecondary)
                                .padding(.horizontal, ChogumiSpacing.xxs)

                            BBCodeView(
                                source: identity.bio,
                                contentKey: "profile-bio-\(identity.handleText)",
                                textSize: container.preferences?.readingTextSize ?? .standard,
                                readingRole: .compact,
                                maskStore: container.bbCodeMaskStore,
                                imageAspectCache: container.bbCodeImageAspectCache,
                                onRoute: { route in
                                    dismiss()
                                    navigation.dispatch(route)
                                },
                                onResolveURLRoute: { url in BgmWeb.parseInAppRoute(url.absoluteString) },
                                onOpenExternalURL: { url in
                                    if let external = navigation.onOpenExternalURL {
                                        external(url)
                                    } else {
                                        openURL(url)
                                    }
                                }
                            )
                            .padding(ChogumiSpacing.md)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ChogumiColors.elevated, in: ChogumiCornerShape(radius: ChogumiRadius.lg))
                            .overlay {
                                ChogumiCornerShape(radius: ChogumiRadius.lg)
                                    .strokeBorder(
                                        ChogumiColors.strokeSubtle,
                                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                    )
                            }
                        }
                    }
                }
                .padding(ChogumiSpacing.md)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .chogumiCanvasBackground()
            .navigationTitle(Text(verbatim: isSelf ? "我的资料" : "\(identity.displayName) 的资料"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text(verbatim: "关闭"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
        .environment(\.chogumiThemePalette, container.themePalette)
    }

    private var basicFieldsGroup: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        return VStack(spacing: 0) {
            infoRow(label: "用户名", value: identity.handleText, isMonospaced: true)

            if let joined = identity.joinedDateText {
                ChogumiFeatheredDivider(leadingInset: ChogumiSpacing.md, trailingInset: ChogumiSpacing.md)
                infoRow(label: "加入日期", value: joined, isMonospaced: true)
            }

            if !identity.location.isEmpty {
                ChogumiFeatheredDivider(leadingInset: ChogumiSpacing.md, trailingInset: ChogumiSpacing.md)
                infoRow(label: "常驻地", value: identity.location, isMonospaced: false)
            }

            if !identity.siteDisplay.isEmpty {
                ChogumiFeatheredDivider(leadingInset: ChogumiSpacing.md, trailingInset: ChogumiSpacing.md)
                if let url = identity.siteURL {
                    Button {
                        if let external = navigation.onOpenExternalURL {
                            external(url)
                        } else {
                            openURL(url)
                        }
                    } label: {
                        HStack(spacing: ChogumiSpacing.sm) {
                            Text(verbatim: "个人主页")
                                .font(ChogumiTypography.body)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                            Spacer(minLength: ChogumiSpacing.sm)
                            Text(verbatim: identity.siteDisplay)
                                .font(ChogumiTypography.body)
                                .foregroundStyle(ChogumiColors.accent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(systemName: "arrow.up.right")
                                .font(ChogumiTypography.badge)
                                .foregroundStyle(ChogumiColors.accent)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, ChogumiSpacing.md)
                        .padding(.vertical, ChogumiSpacing.sm)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                } else {
                    infoRow(label: "个人主页", value: identity.siteDisplay, isMonospaced: false)
                }
            }
        }
        .background(ChogumiColors.elevated, in: shape)
        .overlay {
            shape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        }
    }

    private func infoRow(label: String, value: String, isMonospaced: Bool) -> some View {
        HStack(spacing: ChogumiSpacing.sm) {
            Text(verbatim: label)
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkSecondary)
            Spacer(minLength: ChogumiSpacing.sm)
            Text(verbatim: value)
                .font(isMonospaced ? ChogumiTypography.body.monospacedDigit() : ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.vertical, ChogumiSpacing.sm)
    }
}

// MARK: - 编辑个人资料面板（头像 / 昵称 / 签名 / 自我介绍）

struct UserProfileEditSheet: View {
    @Bindable var model: UserProfileViewModel
    let container: AppContainer

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var avatarPreviewData: Data?
    @State private var photoLoadGeneration: UInt64 = 0
    @State private var isLoadingSelectedPhoto = false
    @State private var photoLoadErrorMessage: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch model.editProfileLoad {
                case .pending:
                    VStack(spacing: ChogumiSpacing.md) {
                        ProgressView()
                        Text(verbatim: "正在读取当前资料…")
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .chogumiCanvasBackground()

                case .failed(let failure):
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        PageStatusView(
                            state: resolvePageFailure(from: failure) as PageState<Never>,
                            onPrimaryAction: { model.retryLoadEditableProfile() }
                        )
                    }

                case .ready(let loadedDraft, _):
                    editForm(
                        draft: Binding.chogumiUnwrapped($model.editDraft, fallback: loadedDraft)
                    )
                }
            }
            .navigationTitle(Text(verbatim: "编辑资料"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .disabled(model.editDraft?.isSaving == true)
                    .accessibilityLabel(Text(verbatim: "取消"))
                }

                ToolbarItem(placement: .confirmationAction) {
                    if model.editDraft?.isSaving == true || isLoadingSelectedPhoto {
                        ProgressView()
                    } else {
                        Button {
                            model.saveProfileEdits()
                        } label: {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                        }
                        .disabled(model.editDraft?.canSubmit != true || isLoadingSelectedPhoto)
                        .accessibilityLabel(Text(verbatim: "保存"))
                    }
                }
            }
        }
        .failureNoticeHost(model.editNotices)
        .onChange(of: container.accountSession) { previous, current in
            guard let previous, current != previous else { return }
            if let current, current.isAuthenticated, previous.userId == current.userId {
                model.renewEditSession(current)
            } else {
                model.isEditSheetPresented = false
            }
        }
        .interactiveDismissDisabled(model.editDraft?.isSaving == true)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
        .environment(\.chogumiThemePalette, container.themePalette)
        .task(id: selectedPhotoItem) {
            guard let nextItem = selectedPhotoItem else {
                isLoadingSelectedPhoto = false
                photoLoadErrorMessage = nil
                return
            }
            photoLoadGeneration &+= 1
            let gen = photoLoadGeneration
            isLoadingSelectedPhoto = true
            photoLoadErrorMessage = nil
            defer {
                if gen == photoLoadGeneration {
                    isLoadingSelectedPhoto = false
                }
            }
            guard let rawData = try? await nextItem.loadTransferable(type: Data.self),
                  !Task.isCancelled,
                  gen == photoLoadGeneration,
                  selectedPhotoItem == nextItem else {
                if !Task.isCancelled, gen == photoLoadGeneration, selectedPhotoItem == nextItem {
                    photoLoadErrorMessage = "无法读取所选图片，请重新选择"
                }
                return
            }
            guard let jpeg = Self.prepareSquareAvatarJPEG(from: rawData) else {
                photoLoadErrorMessage = "图片格式不受支持，请换一张尝试"
                return
            }
            avatarPreviewData = jpeg
            model.editDraft?.pendingAvatarJpeg = jpeg
        }
    }

    private func editForm(draft: Binding<UserProfileEditDraft>) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                HStack(spacing: ChogumiSpacing.md) {
                    avatarThumbnail

                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        SwiftUI.Label {
                            Text(verbatim: "更换头像")
                                .font(ChogumiTypography.actionSecondary)
                        } icon: {
                            Image(systemName: "photo")
                        }
                        .padding(.horizontal, ChogumiSpacing.md)
                        .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                        .background(ChogumiColors.elevated, in: .capsule)
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    ChogumiColors.strokeSubtle,
                                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                )
                        }
                    }
                    .disabled(draft.wrappedValue.isSaving)

                    Spacer(minLength: 0)
                }

                if let photoLoadErrorMessage {
                    Text(verbatim: photoLoadErrorMessage)
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(ChogumiColors.danger)
                }

                editFieldBlock(title: "昵称") {
                    TextField(
                        "",
                        text: draft.nickname,
                        prompt: Text(verbatim: "输入昵称（必填）").foregroundStyle(ChogumiColors.inkTertiary)
                    )
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .disabled(draft.wrappedValue.isSaving)
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
                    .background(fieldBackground)
                }

                editFieldBlock(title: "签名") {
                    TextField(
                        "",
                        text: draft.sign,
                        prompt: Text(verbatim: "写一句个性签名（可选）").foregroundStyle(ChogumiColors.inkTertiary)
                    )
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .disabled(draft.wrappedValue.isSaving)
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
                    .background(fieldBackground)
                }

                editFieldBlock(title: "自我介绍（支持 BBCode）") {
                    TextField(
                        "",
                        text: draft.bio,
                        prompt: Text(verbatim: "介绍一下你的口味或记录习惯（可选）").foregroundStyle(ChogumiColors.inkTertiary),
                        axis: .vertical
                    )
                    .lineLimit(4...10)
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .disabled(draft.wrappedValue.isSaving)
                    .padding(ChogumiSpacing.sm)
                    .background(fieldBackground)
                }
            }
            .padding(ChogumiSpacing.md)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiCanvasBackground()
    }

    @ViewBuilder
    private var avatarThumbnail: some View {
        let fallbackUser = model.user ?? (model.isSelf ? container.currentUserProfile.valueOrNil : nil)
        #if canImport(UIKit)
        if let avatarPreviewData, let uiImage = UIImage(data: avatarPreviewData) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: 60, height: 60)
                .clipShape(.circle)
        } else if let user = fallbackUser {
            MonoCircularAvatarView(
                rawURL: user.avatarURL,
                name: user.displayName,
                seed: user.id,
                size: 60
            )
        }
        #else
        if let user = fallbackUser {
            MonoCircularAvatarView(
                rawURL: user.avatarURL,
                name: user.displayName,
                seed: user.id,
                size: 60
            )
        }
        #endif
    }

    private func editFieldBlock<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            Text(verbatim: title)
                .font(ChogumiTypography.badge.weight(.semibold))
                .foregroundStyle(ChogumiColors.inkSecondary)
            content()
        }
    }

    private var fieldBackground: some View {
        ChogumiCornerShape(radius: ChogumiRadius.md)
            .fill(ChogumiColors.elevated)
            .strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
    }

    private nonisolated static func prepareSquareAvatarJPEG(from rawData: Data) -> Data? {
        #if canImport(UIKit)
        guard let image = UIImage(data: rawData) else { return nil }
        let side = min(image.size.width, image.size.height)
        guard side > 0 else { return nil }
        let targetSide = min(side, CGFloat(ProfileLayoutMetrics.avatarUploadMaxEdgePx))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: targetSide, height: targetSide), format: format)
        let square = renderer.image { _ in
            let scale = targetSide / side
            let drawWidth = image.size.width * scale
            let drawHeight = image.size.height * scale
            let drawOrigin = CGPoint(
                x: (targetSide - drawWidth) / 2,
                y: (targetSide - drawHeight) / 2
            )
            image.draw(in: CGRect(origin: drawOrigin, size: CGSize(width: drawWidth, height: drawHeight)))
        }
        return square.jpegData(compressionQuality: 0.85)
        #else
        return rawData
        #endif
    }
}
