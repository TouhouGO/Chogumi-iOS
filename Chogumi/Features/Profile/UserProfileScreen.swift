import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 个人主页（方案 B：音乐人居中头像 + 半屏沉浸式头像环境背板 + 液态玻璃捷径 + iPhone 17/18 Pro 同心生涯背板）

struct UserProfileScreen: View {
    let userKey: String
    let container: AppContainer
    let navigation: ProfileNavigationActions

    let router: AppRouter

    @State private var model: UserProfileViewModel
    @State private var ambientPalette: CoverAmbientPalette?
    @State private var infoSheetSourceID: ChogumiTransitionSourceID?
    @State private var careerHostID = UUID()
    @Namespace private var sheetTransitionNamespace
    @Namespace private var careerTransitionNamespace

    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.chogumiImageViewer) private var imageViewer

    private var editSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "userProfile", id: "edit")
    }

    private var inlineInfoSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "userProfile", id: "inline-info")
    }

    private var careerMonolithSourceID: ChogumiTransitionSourceID {
        .careerMonolith(userKey: userKey)
    }

    init(
        userKey: String,
        container: AppContainer,
        router: AppRouter,
        navigation: ProfileNavigationActions = .noop
    ) {
        self.userKey = userKey
        self.container = container
        self.router = router
        self.navigation = navigation
        self._model = State(initialValue: UserProfileViewModel(userKey: userKey, container: container))
    }

    #if DEBUG
    init(
        previewModel: UserProfileViewModel,
        router: AppRouter = AppRouter(),
        navigation: ProfileNavigationActions = .noop
    ) {
        self.userKey = previewModel.userKey
        self.container = previewModel.container
        self.router = router
        self.navigation = navigation
        self._model = State(initialValue: previewModel)
    }
    #endif

    private var effectivePalette: CoverAmbientPalette {
        if let ambientPalette {
            return ambientPalette
        }
        if let rawURL = model.user?.avatarURL, !rawURL.isEmpty {
            let resolver = container.mediaURLResolver
            let candidate = resolver.portraitURL(raw: rawURL, quality: .large)
                ?? BgmWeb.normalizeMediaURL(rawURL).flatMap(URL.init(string:))
            var candidates = resolver.thumbnailURLs(for: rawURL)
            if let candidate, !candidates.contains(candidate) {
                candidates.insert(candidate, at: 0)
            }
            if let hit = CoverAmbientPaletteCache.shared.resolveImmediate(
                canonicalKey: resolver.canonicalCoverKey(for: rawURL) ?? candidate?.absoluteString,
                candidateURLs: candidates
            ) {
                return hit
            }
        }
        return .fallback
    }

    var body: some View {
        Group {
            if case .failed(let failure) = model.userLoad, model.user == nil {
                PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.refresh() }
                    )
                }
            } else {
                backplateHost
            }
        }
        .navigationTitle(Text(verbatim: model.effectiveDisplayName))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .toolbar {
            profileToolbarItems
        }
        .sheet(
            isPresented: $model.isInfoSheetPresented,
            onDismiss: {
                infoSheetSourceID = nil
            }
        ) {
            if let identity = model.identity {
                UserProfileInfoSheet(
                    identity: identity,
                    isSelf: model.isSelf,
                    container: container,
                    navigation: navigation
                )
                .chogumiAnchoredSheetTransition(
                    sourceID: infoSheetSourceID,
                    in: sheetTransitionNamespace
                )
            }
        }
        .sheet(isPresented: $model.isEditSheetPresented, onDismiss: {
            model.handleEditSheetDismissed()
        }) {
            UserProfileEditSheet(model: model, container: container)
                .chogumiAnchoredSheetTransition(
                    sourceID: editSourceID,
                    in: sheetTransitionNamespace
                )
        }
        .fullScreenCover(item: presentedCareerStory) { presentation in
            careerStoryCoverContent(for: presentation)
                .chogumiAnchoredSheetTransition(
                    sourceID: careerMonolithSourceID,
                    in: careerTransitionNamespace,
                    kind: .fullScreenCard
                )
        }
        .moderationReportSheet(controller: model.moderationController, container: container)
        .webSessionRecoveryAlert(isPresented: $model.isWebSessionRequiredAlertPresented, container: container)
        .task(id: userKey) {
            model.startIfNeeded()
        }
        .onChange(of: container.sessionState) { _, _ in
            model.handleSessionChange()
        }
    }

    // MARK: - 顶栏纯语义图标操作组（中轴留白给居中音乐人头像，他人主页双胶囊分组）

    @ToolbarContentBuilder
    private var profileToolbarItems: some ToolbarContent {
        if model.isSelf {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.openEditProfile()
                } label: {
                    Image(systemName: "pencil")
                        .foregroundStyle(ChogumiColors.inkPrimary)
                }
                .accessibilityLabel(Text(verbatim: "编辑资料"))
            }
            .chogumiSheetZoomSource(id: editSourceID, in: sheetTransitionNamespace)
        } else if model.showsOtherSocialControls, model.user != nil, !model.socialOps.isBlocked {
            ToolbarItemGroup(placement: .topBarTrailing) {
                friendToolbarButton
                directMessageToolbarButton
            }

            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }

        ToolbarItem(placement: .topBarTrailing) {
            moreToolbarMenu
        }
    }

    private var moreToolbarMenu: some View {
        Menu {
            if model.identity?.hasInfoSheetContent == true {
                Button {
                    infoSheetSourceID = nil
                    model.isInfoSheetPresented = true
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "查看完整资料")
                    } icon: {
                        Image(systemName: "info.circle")
                    }
                }
            }

            Button {
                model.refresh()
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "刷新主页")
                } icon: {
                    Image(systemName: "arrow.clockwise")
                }
            }

            if model.isSelf {
                Button {
                    navigation.onOpenSettings()
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "应用设置")
                    } icon: {
                        Image(systemName: "gearshape")
                    }
                }
            }

            Divider()

            if let webURL = model.profileWebURL {
                Button {
                    copyLinkToPasteboard(webURL.absoluteString)
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "复制主页链接")
                    } icon: {
                        Image(systemName: "doc.on.doc")
                    }
                }

                Button {
                    openExternal(webURL)
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "在浏览器中打开")
                    } icon: {
                        Image(systemName: "safari")
                    }
                }
            }

            if model.showsOtherSocialControls {
                Divider()

                if model.socialOps.isBlocked {
                    Button {
                        model.unblockUser()
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: "取消绝交")
                        } icon: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                    }
                } else {
                    Button(role: .destructive) {
                        model.requestBlockUser()
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: "与对方绝交")
                        } icon: {
                            Image(systemName: "hand.raised.slash")
                        }
                    }
                }

                Button(role: .destructive) {
                    model.openReportSheet()
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "举报用户")
                    } icon: {
                        Image(systemName: "exclamationmark.bubble")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(ChogumiColors.inkPrimary)
        }
        .accessibilityLabel(Text(verbatim: "更多操作"))
        .confirmationDialog(
            "与「\(model.effectiveDisplayName)」绝交？",
            isPresented: $model.isBlockConfirmPresented,
            titleVisibility: .visible
        ) {
            Button("确认绝交", role: .destructive) {
                model.confirmBlockUser()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(verbatim: "绝交后将隐藏对方在话题、吐槽与时间线中的发言。")
        }
    }

    private var friendToolbarButton: some View {
        let isFriend = model.socialOps.isFriend == true
        let isDisabled = model.socialOps.isPending || model.user == nil
        return Button {
            if isFriend {
                model.requestRemoveFriend()
            } else {
                model.addFriend()
            }
        } label: {
            if model.socialOps.isPending {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: isFriend ? "person.fill.checkmark" : "person.badge.plus")
                    .foregroundStyle(isFriend ? ChogumiColors.positive : ChogumiColors.inkPrimary)
                    .opacity(isDisabled ? 0.38 : 1.0)
            }
        }
        .accessibilityLabel(Text(verbatim: isFriend ? "已是好友，轻点解除好友" : "加为好友"))
        .disabled(isDisabled)
        .confirmationDialog(
            "解除与「\(model.effectiveDisplayName)」的好友关系？",
            isPresented: $model.isUnfriendConfirmPresented,
            titleVisibility: .visible
        ) {
            Button("解除好友", role: .destructive) {
                model.confirmRemoveFriend()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(verbatim: "解除后将不再关注对方动态，随时可重新加为好友。")
        }
    }

    private var directMessageToolbarButton: some View {
        let isDisabled = (model.user?.id ?? 0) <= 0
        return Button {
            openDirectMessage()
        } label: {
            Image(systemName: "envelope")
                .foregroundStyle(ChogumiColors.inkPrimary)
                .opacity(isDisabled ? 0.38 : 1.0)
        }
        .accessibilityLabel(Text(verbatim: "发送短消息"))
        .disabled(isDisabled)
    }

    // MARK: - 整屏定格双段硬件背板布局（标准机型零上下滚动，无障碍超大字号优雅回退可滚）

    private var backplateHost: some View {
        GeometryReader { proxy in
            let safeBottom = proxy.safeAreaInsets.bottom
            let needsAccessibilityScroll = dynamicTypeSize.isAccessibilitySize
                || proxy.size.height < ProfileLayoutMetrics.compactViewportScrollThreshold

            ZStack {
                ChogumiProfileAmbientBackdrop(
                    palette: effectivePalette,
                    coverageRatio: ProfileLayoutMetrics.ambientBackdropCoverageRatio
                )

                if needsAccessibilityScroll {
                    ScrollView(.vertical) {
                        VStack(spacing: ChogumiSpacing.md) {
                            musicianHeaderZone

                            CareerPortraitMonolithView(
                                title: careerCardTitle,
                                content: model.careerCardContent,
                                bottomSafeClearance: ChogumiSpacing.lg,
                                onOpenCareer: {
                                    openCareerStory()
                                },
                                onRetry: {
                                    model.refresh()
                                }
                            )
                            .frame(minHeight: 360)
                            .chogumiZoomSource(
                                id: careerMonolithSourceID,
                                in: careerTransitionNamespace,
                                cornerRadius: ProfileLayoutMetrics.backplateTopCornerRadius
                            )
                            .padding(.horizontal, ProfileLayoutMetrics.backplateHorizontalInset)
                        }
                        .padding(.bottom, max(safeBottom, ProfileLayoutMetrics.backplateBottomInset))
                    }
                    .scrollEdgeEffectStyle(.soft, for: .top)
                } else {
                    VStack(spacing: ChogumiSpacing.md) {
                        musicianHeaderZone

                        CareerPortraitMonolithView(
                            title: careerCardTitle,
                            content: model.careerCardContent,
                            bottomSafeClearance: max(safeBottom + ChogumiSpacing.xs, ProfileLayoutMetrics.monolithInnerPadding),
                            onOpenCareer: {
                                openCareerStory()
                            },
                            onRetry: {
                                model.refresh()
                            }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .chogumiZoomSource(
                            id: careerMonolithSourceID,
                            in: careerTransitionNamespace,
                            cornerRadius: ProfileLayoutMetrics.backplateTopCornerRadius
                        )
                        .padding(.horizontal, ProfileLayoutMetrics.backplateHorizontalInset)
                        .padding(.bottom, ProfileLayoutMetrics.backplateBottomInset)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea(.container, edges: .bottom)
                }
            }
        }
    }

    private var careerCardTitle: String {
        model.isSelf ? "我的生涯" : "\(model.effectiveDisplayName) 的生涯"
    }

    // MARK: - 上半区：音乐人居中头像 + 身份行 + 沉浸式液态玻璃捷径磁贴

    private var musicianHeaderZone: some View {
        VStack(spacing: ChogumiSpacing.sm) {
            avatarCenterStage

            identityTextCluster

            shortcutGlassDock
        }
        .padding(.horizontal, ProfileLayoutMetrics.backplateHorizontalInset)
        .padding(.top, ChogumiSpacing.xxs)
    }

    @ViewBuilder
    private var avatarCenterStage: some View {
        if let user = model.user {
            let avatarSourceID = ChogumiTransitionSourceID.imageViewer(
                surface: "userProfile",
                section: "heroAvatar",
                itemID: user.username
            )
            let avatarVisual = MonoCircularAvatarView(
                rawURL: user.avatarURL,
                name: user.displayName,
                seed: user.id,
                size: ProfileLayoutMetrics.heroAvatarSize,
                quality: .large,
                onPaletteResolved: { resolved in
                    ambientPalette = resolved
                }
            )
            .overlay {
                Circle()
                    .strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? 0.24 : 0.60),
                        lineWidth: 1.5
                    )
            }
            .shadow(
                color: effectivePalette.profileGlowPrimary(for: colorScheme).opacity(colorScheme == .dark ? 0.55 : 0.36),
                radius: 18,
                x: 0,
                y: 8
            )
            .chogumiImageViewerSource(
                id: avatarSourceID,
                cornerRadius: ProfileLayoutMetrics.heroAvatarSize / 2,
                isCircular: true,
                contentMode: .aspectFill(verticalAlignment: .top),
                hidesSourceDuringFlight: true
            )

            if let avatarRequest = ImageViewerRequest.portrait(
                rawURL: user.avatarURL,
                resolver: container.mediaURLResolver,
                sourceID: avatarSourceID
            ) {
                Button {
                    imageViewer(avatarRequest)
                } label: {
                    avatarVisual
                }
                .buttonStyle(ChogumiTactileKeyButtonStyle())
                .accessibilityLabel(Text(verbatim: "查看 \(user.displayName) 头像大图"))
            } else {
                avatarVisual
                    .accessibilityLabel(Text(verbatim: "\(user.displayName) 头像"))
            }
        } else {
            Circle()
                .fill(ChogumiColors.skeletonFill)
                .frame(width: ProfileLayoutMetrics.heroAvatarSize, height: ProfileLayoutMetrics.heroAvatarSize)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var identityTextCluster: some View {
        if let identity = model.identity {
            VStack(spacing: ChogumiSpacing.xxs) {
                Text(verbatim: identity.displayName)
                    .font(ChogumiTypography.pageTitle.bold())
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                HStack(spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: identity.handleText)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(1)

                    if identity.hasInfoSheetContent {
                        Button {
                            infoSheetSourceID = inlineInfoSourceID
                            model.isInfoSheetPresented = true
                        } label: {
                            Image(systemName: "info.circle")
                                .font(ChogumiTypography.meta)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                                .frame(
                                    minWidth: ProfileLayoutMetrics.inlineInfoButtonSide,
                                    minHeight: ProfileLayoutMetrics.inlineInfoButtonSide
                                )
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: "查看完整个人资料"))
                        .chogumiZoomSource(
                            id: inlineInfoSourceID,
                            in: sheetTransitionNamespace,
                            cornerRadius: ProfileLayoutMetrics.inlineInfoButtonSide / 2
                        )
                    }
                }

                if !identity.sign.isEmpty {
                    Text(verbatim: identity.sign)
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .padding(.horizontal, ChogumiSpacing.md)
                }

                if model.showsOtherSocialControls, model.socialOps.isBlocked {
                    blockedStatusPill
                }
            }
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: ChogumiSpacing.xs) {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(width: 120, height: 22)
                Capsule()
                    .fill(ChogumiColors.skeletonFill.opacity(0.7))
                    .frame(width: 96, height: 12)
                Capsule()
                    .fill(ChogumiColors.skeletonFill.opacity(0.55))
                    .frame(width: 180, height: 13)
            }
            .accessibilityHidden(true)
        }
    }

    /// 方案 B 沉浸式液态玻璃捷径磁贴行（置于半屏环境光晕之内，使玻璃材质真实承接背景色调）。
    private var shortcutGlassDock: some View {
        let shortcuts = model.visibleShortcuts
        return GlassEffectContainer(spacing: ChogumiSpacing.xs) {
            HStack(spacing: ChogumiSpacing.xs) {
                ForEach(shortcuts) { kind in
                    shortcutTile(kind)
                }
            }
        }
        .padding(.top, ChogumiSpacing.xxs)
    }

    private func shortcutTile(_ kind: ProfileShortcutKind) -> some View {
        let tileShape = ChogumiCornerShape(radius: ProfileLayoutMetrics.shortcutTileRadius)

        return Button {
            handleShortcutTap(kind)
        } label: {
            VStack(spacing: ChogumiSpacing.xxs) {
                Image(systemName: kind.systemImage)
                    .font(.system(.callout, design: .default, weight: .medium))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .frame(height: ProfileLayoutMetrics.shortcutTileIconHeight)
                    .accessibilityHidden(true)

                Text(verbatim: kind.title)
                    .font(ChogumiTypography.badge.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, ChogumiSpacing.xxs)
            .frame(maxWidth: .infinity, minHeight: ProfileLayoutMetrics.shortcutTileMinHeight)
            .contentShape(tileShape)
            .glassEffect(.regular.interactive(), in: tileShape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: kind.title))
    }

    /// 仅在已绝交态按需露出的极轻状态胶囊（平时零垂直占高，避免挤占下方生涯背板）。
    private var blockedStatusPill: some View {
        Button {
            model.unblockUser()
        } label: {
            SwiftUI.Label {
                Text(verbatim: "已绝交，轻点取消")
                    .font(ChogumiTypography.badge.weight(.semibold))
                    .lineLimit(1)
            } icon: {
                Image(systemName: "hand.raised.slash")
                    .font(ChogumiTypography.badge.weight(.semibold))
            }
            .foregroundStyle(ChogumiColors.danger)
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.xxs)
            .background {
                Capsule()
                    .fill(ChogumiColors.dangerSoft)
                    .strokeBorder(
                        ChogumiColors.danger.opacity(0.28),
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .opacity(model.socialOps.isPending ? 0.5 : 1.0)
        .disabled(model.socialOps.isPending)
        .padding(.top, ChogumiSpacing.xxs)
        .accessibilityLabel(Text(verbatim: "已与对方绝交，轻点取消绝交"))
    }

    // MARK: - 动作分发

    private var presentedCareerStory: Binding<CareerStoryLaunchContext?> {
        let active = router.activeCareerStoryContext
        return Binding(
            get: {
                let current = router.activeCareerStoryContext
                return current?.hostID == careerHostID ? current : nil
            },
            set: { value in
                guard value == nil, let active, active.hostID == careerHostID else { return }
                router.dismissCareerStory(matching: active.id)
            }
        )
    }

    private func careerStoryCoverContent(for presentation: CareerStoryLaunchContext) -> some View {
        CareerStoryScreen(
            userKey: presentation.userKey,
            displayName: presentation.displayName,
            container: container,
            usesSystemZoomDismiss: true,
            onClose: { router.dismissCareerStory(matching: presentation.id) }
        )
        .id(presentation.id)
        .chogumiShellEnvironment(container: container, router: router)
    }

    private func openCareerStory() {
        guard router.activeCareerStoryContext == nil else { return }
        router.presentCareerStory(
            hostID: careerHostID,
            userKey: model.effectiveUsername,
            displayName: model.effectiveDisplayName
        )
    }

    private func handleShortcutTap(_ kind: ProfileShortcutKind) {
        let username = model.effectiveUsername
        let name = model.effectiveDisplayName
        switch kind {
        case .collections:
            let initialDomain: ProfileShelfDomain = if let stats = model.user?.subjectStats,
                                                       let mainType = CareerCardPresentation.mainType(from: stats) {
                .subject(mainType)
            } else {
                .subject(.anime)
            }
            navigation.onOpenUserCollections(username, name, initialDomain)
        case .timeline:
            navigation.onOpenUserTimeline(username, name)
        case .friends:
            navigation.onOpenUserFriends(username, name)
        case .blogs:
            navigation.onOpenUserBlogs(username, name)
        case .indexes:
            navigation.onOpenUserIndexes(username, name)
        case .mono:
            navigation.onOpenUserMono(username, name)
        }
    }

    private func openDirectMessage() {
        guard let user = model.user, user.id > 0 else { return }
        let username = model.effectiveUsername
        let displayName = model.effectiveDisplayName
        container.makeLoginGate().run {
            navigation.onOpenDirectMessage(username, displayName)
        }
    }

    private func openExternal(_ url: URL) {
        if let custom = navigation.onOpenExternalURL {
            custom(url)
        } else {
            openURL(url)
        }
    }

    private func copyLinkToPasteboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
    }
}

// MARK: - 下半区：iPhone 17/18 Pro 同心硬件背板式「我的生涯」大卡

private struct CareerPortraitMonolithView: View {
    let title: String
    let content: CareerCardContent
    let bottomSafeClearance: CGFloat
    let onOpenCareer: @MainActor () -> Void
    let onRetry: @MainActor () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var monolithShape: ConcentricRectangle {
        ConcentricRectangle(
            uniformTopCorners: .fixed(ProfileLayoutMetrics.backplateTopCornerRadius),
            uniformBottomCorners: .concentric(minimum: .fixed(ProfileLayoutMetrics.backplateBottomMinCornerRadius))
        )
    }

    var body: some View {
        switch content {
        case .loading:
            skeletonMonolith
        case .unavailable(let failure):
            unavailableMonolith(failure: failure)
        case .empty:
            emptyMonolith
        case .ready(let portrait, _):
            readyMonolith(portrait: portrait)
        }
    }

    private var skeletonMonolith: some View {
        ZStack(alignment: .topLeading) {
            ChogumiColors.elevated
            VStack(alignment: .leading) {
                HStack {
                    Capsule()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(width: 96, height: 22)
                    Spacer()
                    Circle()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(
                            width: ProfileLayoutMetrics.monolithChevronDiameter,
                            height: ProfileLayoutMetrics.monolithChevronDiameter
                        )
                }
                VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                    Capsule().fill(ChogumiColors.skeletonFill).frame(width: 84, height: 28)
                    Capsule().fill(ChogumiColors.skeletonFill.opacity(0.7)).frame(width: 64, height: 24)
                }
                .padding(.top, ChogumiSpacing.lg)
                Spacer()
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    Capsule().fill(ChogumiColors.skeletonFill).frame(width: 170, height: 28)
                    Capsule().fill(ChogumiColors.skeletonFill.opacity(0.7)).frame(width: 130, height: 14)
                }
            }
            .padding(.horizontal, ProfileLayoutMetrics.monolithInnerPadding)
            .padding(.top, ProfileLayoutMetrics.monolithInnerPadding)
            .padding(.bottom, bottomSafeClearance)
        }
        .clipShape(monolithShape)
        .overlay {
            monolithShape
                .stroke(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
        }
        .accessibilityHidden(true)
    }

    private func unavailableMonolith(failure: Failure) -> some View {
        VStack(spacing: ChogumiSpacing.md) {
            Spacer()
            Image(systemName: "exclamationmark.triangle")
                .font(ChogumiTypography.pageTitle)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .accessibilityHidden(true)
            Text(verbatim: failure.userMessage)
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, ChogumiSpacing.lg)
            ChogumiSecondaryButton("重试", systemImage: "arrow.clockwise", variant: .glass, action: onRetry)
            Spacer()
        }
        .padding(.bottom, bottomSafeClearance)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ChogumiColors.elevated, in: monolithShape)
        .overlay {
            monolithShape
                .stroke(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
        }
    }

    private var emptyMonolith: some View {
        VStack(spacing: ChogumiSpacing.sm) {
            Spacer()
            Image(systemName: "books.vertical")
                .font(ChogumiTypography.heroTitle)
                .foregroundStyle(ChogumiColors.inkTertiary)
                .accessibilityHidden(true)
            Text(verbatim: title)
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)
            Text(verbatim: "还没有公开的收藏记录")
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkSecondary)
            Spacer()
        }
        .padding(.bottom, bottomSafeClearance)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ChogumiColors.elevated, in: monolithShape)
        .overlay {
            monolithShape
                .stroke(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
        }
    }

    private func readyMonolith(portrait: CareerPortrait) -> some View {
        Button(action: onOpenCareer) {
            ZStack {
                CareerMonolithCollageBackdrop(covers: portrait.covers)

                VStack(alignment: .leading, spacing: 0) {
                    // 刊头
                    HStack(alignment: .center) {
                        Text(verbatim: title)
                            .font(ChogumiTypography.sectionTitle.bold())
                            .foregroundStyle(Color.white)
                            .shadow(color: Color.black.opacity(0.42), radius: 6, x: 0, y: 2)

                        Spacer(minLength: ChogumiSpacing.sm)

                        Image(systemName: "chevron.right")
                            .font(.system(.footnote, design: .default, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(
                                width: ProfileLayoutMetrics.monolithChevronDiameter,
                                height: ProfileLayoutMetrics.monolithChevronDiameter
                            )
                            .background(Color.white.opacity(0.18), in: .circle)
                            .overlay {
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.5)
                            }
                            .accessibilityHidden(true)
                    }

                    // 中段数字与分类明细
                    HStack(alignment: .top, spacing: ChogumiSpacing.md) {
                        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                            monolithStatBlock(
                                value: CareerCardPresentation.formatInteger(portrait.done),
                                label: "看过"
                            )
                            if portrait.doing > 0 {
                                monolithStatBlock(
                                    value: CareerCardPresentation.formatInteger(portrait.doing),
                                    label: "正在追"
                                )
                            }
                            if let average = portrait.average {
                                monolithStatBlock(
                                    value: CareerCardPresentation.formatScore(average),
                                    label: CareerCardPresentation.averageCaption(publicGap: portrait.publicGap)
                                )
                            }
                        }

                        Spacer(minLength: ChogumiSpacing.xs)

                        if portrait.doneByType.count > 1 {
                            VStack(alignment: .trailing, spacing: 6) {
                                ForEach(portrait.doneByType) { entry in
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text(verbatim: entry.type.displayName)
                                            .font(ChogumiTypography.badge)
                                            .foregroundStyle(Color.white.opacity(0.84))
                                        Text(verbatim: CareerCardPresentation.formatInteger(entry.done))
                                            .font(ChogumiTypography.cardTitle.monospacedDigit())
                                            .foregroundStyle(Color.white)
                                    }
                                    .shadow(color: Color.black.opacity(0.45), radius: 5, x: 0, y: 1)
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding(.top, ChogumiSpacing.md)

                    Spacer(minLength: ChogumiSpacing.md)

                    // 底部称号与最爱题材
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: CareerCardPresentation.personaText(portrait.persona))
                            .font(ChogumiTypography.heroTitle)
                            .foregroundStyle(Color.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .shadow(color: Color.black.opacity(0.48), radius: 8, x: 0, y: 2)

                        if !portrait.likes.isEmpty {
                            Text(verbatim: "最爱 \(portrait.likes.joined(separator: "、"))")
                                .font(ChogumiTypography.body)
                                .foregroundStyle(Color.white.opacity(0.88))
                                .lineLimit(1)
                                .shadow(color: Color.black.opacity(0.42), radius: 5, x: 0, y: 1)
                        }
                    }
                }
                .padding(.horizontal, ProfileLayoutMetrics.monolithInnerPadding)
                .padding(.top, ProfileLayoutMetrics.monolithInnerPadding)
                .padding(.bottom, bottomSafeClearance)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(monolithShape)
            .overlay {
                monolithShape
                    .stroke(
                        Color.white.opacity(colorScheme == .dark ? 0.14 : 0.24),
                        lineWidth: 1
                    )
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.16),
                radius: 20,
                x: 0,
                y: 10
            )
            .contentShape(monolithShape)
        }
        .buttonStyle(ChogumiTactileKeyButtonStyle())
        .accessibilityLabel(Text(verbatim: "\(title)，点击查看完整生涯统计"))
    }

    private func monolithStatBlock(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value)
                .font(ChogumiTypography.heroTitle.monospacedDigit())
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .shadow(color: Color.black.opacity(0.46), radius: 6, x: 0, y: 2)
            Text(verbatim: label)
                .font(ChogumiTypography.badge)
                .foregroundStyle(Color.white.opacity(0.88))
                .lineLimit(1)
        }
    }
}

/// 生涯背板底层 3:4 封面拼图（全复用 `SubjectPoster` 原语 + 双层光学暗渐变压住白字）。
private struct CareerMonolithCollageBackdrop: View {
    let covers: [SubjectBo]

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let height = max(proxy.size.height, 1)
            let capacity = CareerCollageLayout.capacity(width: width, height: height)
            let shown = Array(covers.prefix(capacity))
            let collage = CareerCollageLayout.collage(count: shown.count, width: width, height: height)

            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.90)

                if !collage.isFull, let washCover = shown.first {
                    SubjectPoster(
                        rawURL: washCover.coverURL,
                        quality: .default,
                        cornerRadius: 0,
                        showsBorder: false
                    )
                    .frame(width: width, height: height)
                    .blur(radius: 22)
                    .scaleEffect(1.16)
                    .opacity(0.62)
                }

                ForEach(Array(collage.cells.enumerated()), id: \.offset) { index, cell in
                    if index < shown.count {
                        let subject = shown[index]
                        SubjectPoster(
                            rawURL: subject.coverURL,
                            quality: .default,
                            cornerRadius: 0,
                            showsBorder: false
                        )
                        .frame(width: cell.width, height: cell.height)
                        .clipped()
                        .shadow(color: Color.black.opacity(collage.isFull ? 0 : 0.35), radius: collage.isFull ? 0 : 8)
                        .offset(x: cell.x, y: cell.y)
                    }
                }

                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.60), location: 0.00),
                        .init(color: Color.black.opacity(0.24), location: 0.26),
                        .init(color: Color.black.opacity(0.18), location: 0.56),
                        .init(color: Color.black.opacity(0.88), location: 1.00),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.78), location: 0.00),
                        .init(color: Color.black.opacity(0.56), location: 0.26),
                        .init(color: Color.black.opacity(0.04), location: 0.46),
                        .init(color: Color.black.opacity(0.04), location: 0.56),
                        .init(color: Color.black.opacity(0.56), location: 0.76),
                        .init(color: Color.black.opacity(0.78), location: 1.00),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
            .frame(width: width, height: height)
            .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
