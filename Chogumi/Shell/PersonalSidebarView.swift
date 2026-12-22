import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import SwiftUI

/// 侧栏功能菜单跳转动作。
enum SidebarMenuAction: Sendable {
    case push(AppRouteDestination)
    case openCircle(CircleChannel)
}

/// 侧栏功能菜单声明式配置项：集中描述图标、标题、登录门控与社区开关条件。
struct SidebarMenuItem: Identifiable, Sendable {
    let id: String
    let title: String
    let systemImage: String
    let action: SidebarMenuAction
    let requiresAuth: Bool
    let requiresCommunity: Bool

    init(
        id: String,
        title: String,
        systemImage: String,
        destination: AppRouteDestination,
        requiresAuth: Bool,
        requiresCommunity: Bool
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.action = .push(destination)
        self.requiresAuth = requiresAuth
        self.requiresCommunity = requiresCommunity
    }

    init(
        id: String,
        title: String,
        systemImage: String,
        action: SidebarMenuAction,
        requiresAuth: Bool,
        requiresCommunity: Bool
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.action = action
        self.requiresAuth = requiresAuth
        self.requiresCommunity = requiresCommunity
    }
}

/// 个人侧栏底层视图（无卡片框编辑感排布）：
/// - 顶部承接头像主色衍生柔和环境光晕；
/// - 顶部身份行左侧为圆头像与昵称/用户名（轻点进入本人主页），右侧仅保留一枚合并通知与短信未读数的圆形液态玻璃铃铛浮钮；
/// - 中段无外框无小标题大气菜单列表，以单条羽化分割线区分个人归档与快捷直达；
/// - 底部左下角仅保留一枚圆形液态玻璃设置浮钮，无底部分割线与主题切换控件。
struct PersonalSidebarView: View {
    let container: AppContainer
    let router: AppRouter

    @State private var ambientPalette: CoverAmbientPalette?

    @Environment(\.chogumiLoginGate) private var loginGate
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var menuIconFontSize: CGFloat = SidebarLayoutMetrics.menuIconBaseFontSize
    @ScaledMetric(relativeTo: .body) private var menuIconColumnWidth: CGFloat = SidebarLayoutMetrics.menuIconColumnWidth

    private var effectivePalette: CoverAmbientPalette {
        if let ambientPalette {
            return ambientPalette
        }
        if let rawURL = container.currentUserProfile.valueOrNil?.avatarURL, !rawURL.isEmpty {
            let maxPx = max(64, Int(ceil(SidebarLayoutMetrics.avatarSize * MonoLayoutMetrics.avatarPixelScale)))
            let candidate = container.mediaURLResolver.coverURL(raw: rawURL, quality: .auto, widthPx: maxPx)
                ?? BgmWeb.normalizeMediaURL(rawURL).flatMap(URL.init(string:))
            if let hit = CoverAmbientPaletteCache.shared.resolveImmediate(
                canonicalKey: candidate?.absoluteString,
                candidateURLs: candidate.map { [$0] } ?? []
            ) {
                return hit
            }
        }
        return .fallback
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    accountHeader
                        .padding(.bottom, SidebarLayoutMetrics.headerBottomSpacing)

                    menuGroup(items: archiveMenuItems)

                    if !archiveMenuItems.isEmpty && !quickMenuItems.isEmpty {
                        ChogumiFeatheredDivider(leadingInset: 0, trailingInset: 0)
                            .padding(.vertical, SidebarLayoutMetrics.groupDividerVerticalPadding)
                    }

                    menuGroup(items: quickMenuItems)
                }
                .padding(.horizontal, SidebarLayoutMetrics.contentHorizontalPadding)
                .padding(.top, ChogumiSpacing.md)
                .padding(.bottom, ChogumiSpacing.xl)
            }
            .scrollIndicators(.hidden)

            bottomUtilityBar
                .padding(.horizontal, SidebarLayoutMetrics.contentHorizontalPadding)
                .padding(.top, ChogumiSpacing.xs)
                .padding(.bottom, ChogumiSpacing.md)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ChogumiSidebarAmbientBackdrop(palette: effectivePalette)
        }
        .onChange(of: container.sessionState) { _, _ in
            ambientPalette = nil
        }
    }

    // MARK: - 顶部无框身份行 + 合并铃铛浮钮

    @ViewBuilder
    private var accountHeader: some View {
        switch container.sessionState {
        case .initializing:
            accountSkeletonRow

        case .authenticated(let account):
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                    Button {
                        let userKey = container.currentUserProfile.valueOrNil.map {
                            userKeyOf(username: $0.username, uid: $0.id)
                        } ?? userKeyOf(username: account.username, uid: account.userId)
                        perform(.push(.user(userKey: userKey)))
                    } label: {
                        HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                            MonoCircularAvatarView(
                                rawURL: container.currentUserProfile.valueOrNil?.avatarURL,
                                name: resolvedDisplayName(account: account),
                                seed: account.userId,
                                size: SidebarLayoutMetrics.avatarSize,
                                quality: .auto,
                                onPaletteResolved: { resolved in
                                    ambientPalette = resolved
                                }
                            )
                            .overlay {
                                Circle()
                                    .strokeBorder(
                                        Color.white.opacity(colorScheme == .dark ? 0.20 : 0.56),
                                        lineWidth: 1
                                    )
                            }

                            VStack(alignment: .leading, spacing: SidebarLayoutMetrics.headerTitleSubtitleSpacing) {
                                Text(verbatim: resolvedDisplayName(account: account))
                                    .font(ChogumiTypography.sectionTitle)
                                    .foregroundStyle(ChogumiColors.inkPrimary)
                                    .lineLimit(1)

                                HStack(spacing: ChogumiSpacing.xxs) {
                                    Text(verbatim: "@\(account.username)")
                                        .font(ChogumiTypography.meta)
                                        .foregroundStyle(ChogumiColors.inkSecondary)
                                        .lineLimit(1)

                                    Image(systemName: "chevron.right")
                                        .font(ChogumiTypography.badge.weight(.semibold))
                                        .foregroundStyle(ChogumiColors.inkTertiary)
                                        .accessibilityHidden(true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: "\(resolvedDisplayName(account: account))，轻点打开个人主页"))

                    if container.isCommunityEnabled {
                        unifiedBellOrbButton
                    }
                }

                if case .failed(let failure) = container.currentUserProfile,
                   failure != .notLoggedIn {
                    profileFailureInlineRow(failure: failure)
                }
            }

        case .unauthenticated:
            VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                HStack(spacing: ChogumiSpacing.sm) {
                    ShellAvatarView(
                        rawURL: nil,
                        size: SidebarLayoutMetrics.avatarSize,
                        placeholderSymbolFont: ChogumiTypography.sectionTitle
                    )

                    VStack(alignment: .leading, spacing: SidebarLayoutMetrics.headerTitleSubtitleSpacing) {
                        Text(verbatim: "游客模式")
                            .font(ChogumiTypography.sectionTitle)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                        Text(verbatim: "登录 bgm.tv 账号同步进度与收藏")
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                ChogumiPrimaryButton("登录账号", systemImage: "person.crop.circle", variant: .solidAccent, expands: true) {
                    container.requestLogin()
                }
            }

        case .initializationError:
            VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                HStack(spacing: ChogumiSpacing.sm) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(ChogumiTypography.sectionTitle)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .frame(
                            width: SidebarLayoutMetrics.avatarSize,
                            height: SidebarLayoutMetrics.avatarSize
                        )
                        .background {
                            Circle()
                                .fill(ChogumiColors.surface)
                                .strokeBorder(
                                    ChogumiColors.strokeSubtle,
                                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                                )
                        }
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: SidebarLayoutMetrics.headerTitleSubtitleSpacing) {
                        Text(verbatim: "会话恢复失败")
                            .font(ChogumiTypography.sectionTitle)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                        Text(verbatim: Failure.storage.userMessage)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                ChogumiPrimaryButton("重试", systemImage: "arrow.clockwise", variant: .solidAccent, expands: true) {
                    Task {
                        await container.retrySessionInitialization()
                    }
                }
            }
        }
    }

    private var unifiedBellOrbButton: some View {
        let totalUnread = container.unreadCount
        let badgeText = PmUnreadBadgeFormatting.compactText(totalUnread)
        let accessibilityText = totalUnread > 0
            ? "通知与短信，共 \(String(totalUnread)) 条未读"
            : "通知与短信"

        return Button {
            openUnifiedInbox()
        } label: {
            Image(systemName: "bell")
                .font(.system(.callout, design: .default, weight: .semibold))
                .foregroundStyle(ChogumiColors.inkPrimary)
                .frame(
                    width: SidebarLayoutMetrics.bellOrbSize,
                    height: SidebarLayoutMetrics.bellOrbSize
                )
                .contentShape(.circle)
                .glassEffect(.regular.interactive(), in: .circle)
                .overlay(alignment: .topTrailing) {
                    if let badgeText {
                        let borderWidth = ChogumiCoverBadgeMetrics.orbBadgeCutoutWidth

                        Text(verbatim: badgeText)
                            .font(ChogumiTypography.numericBadge)
                            .foregroundStyle(ChogumiColors.onAccent)
                            .padding(.horizontal, SidebarLayoutMetrics.unreadBadgeHorizontalPadding)
                            .frame(
                                minWidth: SidebarLayoutMetrics.unreadBadgeMinWidth,
                                minHeight: SidebarLayoutMetrics.unreadBadgeHeight
                            )
                            .background {
                                Capsule()
                                    .inset(by: borderWidth * 0.5)
                                    .fill(ChogumiColors.accent)
                            }
                            .overlay {
                                Capsule()
                                    .strokeBorder(ChogumiColors.canvas, lineWidth: borderWidth)
                            }
                            .offset(
                                x: ChogumiCoverBadgeMetrics.orbBadgeOffset,
                                y: -ChogumiCoverBadgeMetrics.orbBadgeOffset
                            )
                            .accessibilityHidden(true)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: accessibilityText))
    }

    private var accountSkeletonRow: some View {
        HStack(spacing: ChogumiSpacing.sm) {
            Circle()
                .fill(ChogumiColors.skeletonFill)
                .frame(
                    width: SidebarLayoutMetrics.avatarSize,
                    height: SidebarLayoutMetrics.avatarSize
                )

            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(
                        width: SidebarLayoutMetrics.skeletonNameWidth,
                        height: ChogumiSpacing.md
                    )

                Capsule()
                    .fill(ChogumiColors.skeletonFill.opacity(0.75))
                    .frame(
                        width: SidebarLayoutMetrics.skeletonHandleWidth,
                        height: ChogumiSpacing.sm
                    )
            }

            Spacer(minLength: 0)
        }
        .accessibilityHidden(true)
    }

    private func profileFailureInlineRow(failure: Failure) -> some View {
        HStack(spacing: ChogumiSpacing.xs) {
            Image(systemName: "exclamationmark.circle")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .accessibilityHidden(true)

            Text(verbatim: failure.userMessage)
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            ChogumiSecondaryButton("重试", systemImage: "arrow.clockwise", variant: .surfacePill) {
                Task {
                    await container.refreshCurrentUser()
                }
            }
        }
    }

    // MARK: - 无框大气菜单分组

    private var archiveMenuItems: [SidebarMenuItem] {
        let all: [SidebarMenuItem] = [
            SidebarMenuItem(
                id: "archive.collections",
                title: "我的收藏",
                systemImage: "square.grid.2x2",
                destination: .userArchives(.collections),
                requiresAuth: true,
                requiresCommunity: false
            ),
            SidebarMenuItem(
                id: "archive.catalogs",
                title: "我的目录",
                systemImage: "folder",
                destination: .userArchives(.catalogs),
                requiresAuth: true,
                requiresCommunity: false
            ),
            SidebarMenuItem(
                id: "archive.characters",
                title: "角色与人物",
                systemImage: "person.crop.rectangle.stack",
                destination: .userArchives(.characters),
                requiresAuth: true,
                requiresCommunity: false
            ),
            SidebarMenuItem(
                id: "archive.blogs",
                title: "个人日志",
                systemImage: "doc.text",
                destination: .userArchives(.blogs),
                requiresAuth: true,
                requiresCommunity: true
            ),
        ]
        return all.filter { container.isCommunityEnabled || !$0.requiresCommunity }
    }

    private var quickMenuItems: [SidebarMenuItem] {
        let all: [SidebarMenuItem] = [
            SidebarMenuItem(
                id: "friendsFeed",
                title: "好友动态",
                systemImage: "clock.arrow.circlepath",
                action: .openCircle(.timeline),
                requiresAuth: false,
                requiresCommunity: true
            ),
            SidebarMenuItem(
                id: "dollars",
                title: "Dollars",
                systemImage: "ellipsis.bubble",
                destination: .dollars,
                requiresAuth: true,
                requiresCommunity: true
            ),
            SidebarMenuItem(
                id: "fullSchedule",
                title: "每日放送",
                systemImage: "calendar",
                destination: .fullSchedule,
                requiresAuth: false,
                requiresCommunity: false
            ),
        ]
        return all.filter { item in
            if case .push(let destination) = item.action {
                return destination.isAvailable(in: container.resolvedFeatures)
            }
            return container.isCommunityEnabled || !item.requiresCommunity
        }
    }

    @ViewBuilder
    private func menuGroup(items: [SidebarMenuItem]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: SidebarLayoutMetrics.menuRowSpacing) {
                ForEach(items) { item in
                    sidebarMenuRow(item)
                }
            }
        }
    }

    private func sidebarMenuRow(_ item: SidebarMenuItem) -> some View {
        Button {
            handleTap(on: item)
        } label: {
            HStack(spacing: SidebarLayoutMetrics.menuIconTextGap) {
                Image(systemName: item.systemImage)
                    .font(.system(size: menuIconFontSize, weight: .regular, design: .default))
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .frame(width: menuIconColumnWidth, alignment: .center)
                    .accessibilityHidden(true)

                Text(verbatim: item.title)
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: SidebarLayoutMetrics.menuRowMinHeight)
            .contentShape(.rect)
        }
        .buttonStyle(ChogumiTactileKeyButtonStyle())
        .accessibilityLabel(Text(verbatim: item.title))
    }

    // MARK: - 底部左下角唯一设置液态玻璃圆钮

    private var bottomUtilityBar: some View {
        HStack(spacing: 0) {
            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .font(.system(.body, design: .default, weight: .medium))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .frame(
                        width: SidebarLayoutMetrics.settingsOrbSize,
                        height: SidebarLayoutMetrics.settingsOrbSize
                    )
                    .contentShape(.circle)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "打开设置"))

            Spacer(minLength: 0)
        }
    }

    // MARK: - Helpers

    private func openSettings() {
        router.openSettings()
    }

    private func openUnifiedInbox() {
        loginGate.run {
            let landing = InboxTab.initialTab(
                unreadNotices: container.unreadNoticeCount,
                unreadMessages: container.unreadMessageCount
            )
            perform(.push(landing == .messages ? .pmInbox : .notifications))
        }
    }

    private func handleTap(on item: SidebarMenuItem) {
        if item.requiresAuth {
            loginGate.run {
                perform(item.action)
            }
        } else {
            perform(item.action)
        }
    }

    private func perform(_ action: SidebarMenuAction) {
        router.isSidebarOpen = false
        switch action {
        case .push(let destination):
            router.push(destination)
        case .openCircle(let channel):
            router.openCircle(channel: channel)
        }
    }

    private func resolvedDisplayName(account: SignedInAccount) -> String {
        if let user = container.currentUserProfile.valueOrNil {
            return user.displayName
        }
        return account.username
    }
}
