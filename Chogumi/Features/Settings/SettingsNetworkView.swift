import ChogumiNetRoute
import ChogumiUI
import SwiftUI
import UIKit

/// 设置 › 网络：原生 iOS 26 分组表单，管理设备级直连（ECH）、应用内代理（HTTP / SOCKS5 与钥匙串认证）
/// 以及四站点分层连接诊断、只读登录态核对与脱敏报告复制；同时支持从登录页以弹窗形式打开。
struct SettingsNetworkView: View {
    private static let proxyKindPickerMaxWidth: CGFloat = 168

    private enum FocusField: Hashable {
        case host
        case port
        case username
        case password
    }

    let container: AppContainer
    let presentsCloseButton: Bool

    @State private var isPasswordRevealed = false
    @State private var hasActiveFocus = false
    @State private var focusGroup = ChogumiFormFocusGroup<FocusField>()
    @State private var copiedRoundKey: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(container: AppContainer, presentsCloseButton: Bool = false) {
        self.container = container
        self.presentsCloseButton = presentsCloseButton
    }

    private var controller: NetRouteController {
        container.netRouteController
    }

    private var capabilities: NetworkRouteCapabilities {
        controller.capabilities
    }

    var body: some View {
        Form {
            if capabilities.isAnyRouteEnabled {
                routingSection
            }
            connectivitySection
        }
        .chogumiSettingsListChrome()
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(Text(verbatim: "网络"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if hasActiveFocus {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: dismissKeyboard) {
                        Image(systemName: "keyboard.chevron.compact.down")
                    }
                    .accessibilityLabel(Text(verbatim: "收起键盘"))
                }
            }

            if presentsCloseButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: dismissSheet) {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel(Text(verbatim: "完成"))
                }
            }
        }
        .alert("开启直连？", isPresented: directConfirmAlertBinding) {
            Button("取消", role: .cancel) {
                controller.cancelEnableDirect()
            }
            Button("开启") {
                controller.confirmEnableDirect()
            }
        } message: {
            Text(verbatim: directConfirmMessage)
        }
        .onAppear {
            focusGroup.onActiveFocusChanged = { isActive in
                hasActiveFocus = isActive
            }
        }
        .task {
            await controller.refreshLocalAuthStatus().value
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScene.willDeactivateNotification)) { _ in
            handleSceneWillDeactivate()
        }
        .onDisappear {
            focusGroup.onActiveFocusChanged = nil
            if focusGroup.activeField == .host {
                controller.commitHostSanitization()
            }
            focusGroup.resignAll()
            hasActiveFocus = false
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion),
            value: controller.mode
        )
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion),
            value: controller.draft.authEnabled
        )
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion),
            value: controller.proxyStatus
        )
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion),
            value: controller.directState
        )
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion),
            value: controller.diagnosticState
        )
    }

    // MARK: - Section 1: 连接方式

    private var routingSection: some View {
        Section {
            if capabilities.allowsDirectECH {
                directToggleRow

                if controller.mode == .direct, case .failed(let reason) = controller.directState {
                    directFailureRow(reason: reason)
                }
            }

            if capabilities.allowsProxy {
                proxyToggleRow

                if controller.mode == .proxy {
                    proxyTypeRow
                    proxyHostRow
                    proxyPortRow
                    proxyAuthToggleRow

                    if controller.draft.authEnabled {
                        proxyUsernameRow
                        proxyPasswordRow
                    }

                    proxyStatusRow

                    if controller.proxyStatus == .noLocalNetwork {
                        localNetworkSettingsRow
                    }

                    proxyActionsRow
                }
            }
        } header: {
            Text(verbatim: "连接方式")
        } footer: {
            Text(verbatim: routingSectionFooter)
        }
        .chogumiSettingsCardSection()
    }

    private var directToggleRow: some View {
        Toggle(isOn: directToggleBinding) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                Text(verbatim: "直连")
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                directStatusSubtitle
            }
        }
    }

    @ViewBuilder
    private var directStatusSubtitle: some View {
        if controller.mode == .direct {
            switch controller.directState {
            case .starting:
                HStack(spacing: ChogumiSpacing.xxs) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(verbatim: "正在启动直连…")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }

            case .active:
                HStack(spacing: ChogumiSpacing.xxs) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.positive)
                        .accessibilityHidden(true)
                    Text(verbatim: "已通过加密通道直连 bgm.tv")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.positive)
                }

            case .failed:
                Text(verbatim: "直连异常")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.danger)

            case .idle:
                Text(verbatim: "用加密握手（ECH）藏起要访问的网站名，不会被识别拦截。")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }
        } else {
            Text(verbatim: "用加密握手（ECH）藏起要访问的网站名，不会被识别拦截。")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)
        }
    }

    private func directFailureRow(reason: String) -> some View {
        let message = reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "直连引擎未能启动，当前请求不会自动改走系统网络。"
            : reason

        return HStack(spacing: ChogumiSpacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(ChogumiTypography.meta.weight(.semibold))
                .foregroundStyle(ChogumiColors.danger)
                .accessibilityHidden(true)

            Text(verbatim: message)
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.danger)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: retryDirect) {
                SwiftUI.Label {
                    Text(verbatim: "重试")
                } icon: {
                    Image(systemName: "arrow.clockwise")
                }
                .font(ChogumiTypography.actionCompact)
                .foregroundStyle(ChogumiColors.danger)
                .padding(.horizontal, ChogumiSpacing.sm)
                .padding(.vertical, ChogumiSpacing.xs)
                .background(ChogumiColors.dangerSoft, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var proxyToggleRow: some View {
        Toggle(isOn: proxyToggleBinding) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                Text(verbatim: "代理")
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Text(verbatim: "通过指定 HTTP 或 SOCKS5 代理发出请求。")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }
        }
    }

    @ViewBuilder
    private var proxyTypeRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker(selection: proxyKindBinding) {
                ForEach(ProxyKind.allCases, id: \.self) { kind in
                    Text(verbatim: kind.displayLabel).tag(kind)
                }
            } label: {
                Text(verbatim: "类型")
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)
            }
        } else {
            HStack(spacing: ChogumiSpacing.sm) {
                Text(verbatim: "类型")
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Spacer(minLength: ChogumiSpacing.sm)

                Picker("代理类型", selection: proxyKindBinding) {
                    ForEach(ProxyKind.allCases, id: \.self) { kind in
                        Text(verbatim: kind.displayLabel).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: Self.proxyKindPickerMaxWidth)
            }
        }
    }

    private var proxyHostRow: some View {
        HStack(spacing: ChogumiSpacing.sm) {
            Text(verbatim: "地址")
                .font(ChogumiTypography.bodyReading)
                .foregroundStyle(ChogumiColors.inkPrimary)

            ChogumiFormTextField(
                text: proxyHostBinding,
                prompt: "127.0.0.1 或 192.168.1.10",
                fieldID: .host,
                focusGroup: focusGroup,
                configuration: .resolve(.proxyHost),
                keyboardType: .URL,
                returnKeyType: .next,
                textAlignment: .right,
                minHeight: ChogumiControlMetrics.secondaryButtonMinHeight,
                accessibilityLabel: "代理地址",
                onEditingEnded: {
                    controller.commitHostSanitization()
                },
                onReturn: {
                    controller.commitHostSanitization()
                    focusGroup.focus(.port)
                }
            )

            if !controller.draft.host.isEmpty {
                Button(action: clearProxyHost) {
                    Image(systemName: "xmark.circle.fill")
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "清空代理地址"))
            }
        }
    }

    private var proxyPortRow: some View {
        HStack(spacing: ChogumiSpacing.sm) {
            Text(verbatim: "端口")
                .font(ChogumiTypography.bodyReading)
                .foregroundStyle(ChogumiColors.inkPrimary)

            ChogumiFormTextField(
                text: proxyPortBinding,
                prompt: "7890",
                fieldID: .port,
                focusGroup: focusGroup,
                configuration: .resolve(.proxyPort),
                keyboardType: .numberPad,
                textAlignment: .right,
                minHeight: ChogumiControlMetrics.secondaryButtonMinHeight,
                accessibilityLabel: "代理端口"
            )

            if !controller.draft.portText.isEmpty {
                Button(action: clearProxyPort) {
                    Image(systemName: "xmark.circle.fill")
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "清空代理端口"))
            }
        }
    }

    private var proxyAuthToggleRow: some View {
        Toggle(isOn: proxyAuthEnabledBinding) {
            Text(verbatim: "身份验证")
                .font(ChogumiTypography.bodyReading)
                .foregroundStyle(ChogumiColors.inkPrimary)
        }
    }

    private var proxyUsernameRow: some View {
        HStack(spacing: ChogumiSpacing.sm) {
            Text(verbatim: "用户名")
                .font(ChogumiTypography.bodyReading)
                .foregroundStyle(ChogumiColors.inkPrimary)

            ChogumiFormTextField(
                text: proxyUsernameBinding,
                prompt: "输入代理账号",
                fieldID: .username,
                focusGroup: focusGroup,
                configuration: .resolve(.proxyUsername),
                keyboardType: .default,
                textContentType: .username,
                returnKeyType: .next,
                textAlignment: .right,
                minHeight: ChogumiControlMetrics.secondaryButtonMinHeight,
                accessibilityLabel: "代理用户名",
                onReturn: {
                    focusGroup.focus(.password)
                }
            )
        }
    }

    private var proxyPasswordRow: some View {
        HStack(spacing: ChogumiSpacing.sm) {
            Text(verbatim: "密码")
                .font(ChogumiTypography.bodyReading)
                .foregroundStyle(ChogumiColors.inkPrimary)

            ChogumiFormTextField(
                text: proxyPasswordBinding,
                prompt: "输入代理密码",
                fieldID: .password,
                focusGroup: focusGroup,
                configuration: .resolve(.password(isRevealed: isPasswordRevealed)),
                keyboardType: .default,
                textContentType: .password,
                returnKeyType: .done,
                textAlignment: .right,
                minHeight: ChogumiControlMetrics.secondaryButtonMinHeight,
                accessibilityLabel: "代理密码",
                onReturn: submitProxyFormIfEligible
            )

            Button(action: togglePasswordVisibility) {
                Image(systemName: isPasswordRevealed ? "eye.slash" : "eye")
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: isPasswordRevealed ? "隐藏密码" : "显示密码"))
        }
    }

    @ViewBuilder
    private var proxyStatusRow: some View {
        switch controller.proxyStatus {
        case .fillIn:
            let hint = draftValidationHint
            HStack(spacing: ChogumiSpacing.xs) {
                if let symbol = hint.symbol {
                    Image(systemName: symbol)
                        .font(ChogumiTypography.meta.weight(.semibold))
                        .foregroundStyle(hint.color)
                        .accessibilityHidden(true)
                }
                Text(verbatim: hint.text)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(hint.color)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .connecting:
            HStack(spacing: ChogumiSpacing.xs) {
                ProgressView()
                    .controlSize(.small)
                Text(verbatim: "正在测试代理连接…")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }

        case .connected:
            HStack(spacing: ChogumiSpacing.xs) {
                Image(systemName: "checkmark.circle.fill")
                    .font(ChogumiTypography.meta.weight(.semibold))
                    .foregroundStyle(ChogumiColors.positive)
                    .accessibilityHidden(true)

                Text(verbatim: connectedProxySummaryText)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.positive)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .changed:
            let hint = changedDraftHint
            HStack(spacing: ChogumiSpacing.xs) {
                Image(systemName: hint.symbol)
                    .font(ChogumiTypography.meta.weight(.semibold))
                    .foregroundStyle(hint.color)
                    .accessibilityHidden(true)

                Text(verbatim: hint.text)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(hint.color)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .unreachable(let message):
            HStack(alignment: .top, spacing: ChogumiSpacing.xs) {
                Image(systemName: "xmark.circle.fill")
                    .font(ChogumiTypography.meta.weight(.semibold))
                    .foregroundStyle(ChogumiColors.danger)
                    .accessibilityHidden(true)

                Text(verbatim: message)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .noLocalNetwork:
            HStack(spacing: ChogumiSpacing.xs) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(ChogumiTypography.meta.weight(.semibold))
                    .foregroundStyle(ChogumiColors.danger)
                    .accessibilityHidden(true)

                Text(verbatim: "没有访问局域网的权限")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var localNetworkSettingsRow: some View {
        Button(action: openSystemSettings) {
            HStack(spacing: ChogumiSpacing.sm) {
                Image(systemName: "gearshape")
                    .font(ChogumiTypography.body.weight(.medium))
                    .foregroundStyle(ChogumiColors.accent)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: "前往系统设置")
                        .font(ChogumiTypography.body)
                        .fontWeight(.medium)
                        .foregroundStyle(ChogumiColors.accent)

                    Text(verbatim: "在「本地网络」中允许 Chogumi 访问局域网代理")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .chogumiSettingsSeparatorLeading()

                Image(systemName: "chevron.right")
                    .font(ChogumiTypography.meta.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var proxyActionsRow: some View {
        VStack(spacing: ChogumiSpacing.xs) {
            ChogumiPrimaryButton(variant: .solidAccent, expands: true, action: submitProxyForm) {
                HStack(spacing: ChogumiSpacing.xs) {
                    if controller.isProxyConnecting {
                        ProgressView()
                            .controlSize(.small)
                            .tint(ChogumiColors.onAccent)
                    } else {
                        Image(systemName: isApplyingChangedProxy ? "checkmark" : "link")
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: proxyPrimaryButtonTitle)
                }
            }
            .disabled(!controller.canConnectOrApplyProxy)

            if controller.canRevertProxyDraft {
                ChogumiSecondaryButton(
                    "恢复上次可用配置",
                    systemImage: "arrow.uturn.backward",
                    variant: .surfacePill,
                    expands: true,
                    action: revertProxyDraft
                )
            }
        }
        .padding(.vertical, ChogumiSpacing.xxs)
    }

    // MARK: - Section 2: 连接诊断

    private var connectivitySection: some View {
        Section {
            diagnosticHeaderRow
            diagnosticTilesRow
            diagnosticAuthRow

            if case .completed(let completed) = controller.diagnosticState {
                DiagnosticVerdictCardView(
                    completed: completed,
                    directSupported: capabilities.allowsDirectECH,
                    isCopied: copiedRoundKey == completed.copyKey,
                    expandsButtons: dynamicTypeSize.isAccessibilitySize,
                    onEnableDirect: enableDirectFromDiagnosis,
                    onCopyReport: { copyDiagnosticReport(completed) }
                )
                .padding(.vertical, ChogumiSpacing.xxs)
            }
        } header: {
            Text(verbatim: "连接诊断")
        }
        .chogumiSettingsCardSection()
    }

    @ViewBuilder
    private var diagnosticHeaderRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                diagnosticHeaderSummary
                diagnosticRunButton(expands: true)
            }
            .padding(.vertical, ChogumiSpacing.xxs)
        } else {
            HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                diagnosticHeaderSummary
                    .frame(maxWidth: .infinity, alignment: .leading)

                diagnosticRunButton(expands: false)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.vertical, ChogumiSpacing.xxs)
        }
    }

    private var diagnosticHeaderSummary: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
            HStack(spacing: ChogumiSpacing.xs) {
                Text(verbatim: "当前线路")
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Text(verbatim: controller.routeSummaryTitle)
                    .font(ChogumiTypography.meta)
                    .fontWeight(.semibold)
                    .foregroundStyle(currentRouteBadgeColor)
                    .lineLimit(1)
            }

            Text(verbatim: "用现在的线路（\(controller.routeSummaryTitle)）测 bgm.tv 各站点与登录态")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func diagnosticRunButton(expands: Bool) -> some View {
        ChogumiSecondaryButton(variant: .surfacePill, expands: expands, action: runConnectivityCheck) {
            HStack(spacing: ChogumiSpacing.xxs) {
                if controller.isCheckingConnectivity {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: controller.hasCompletedDiagnosticRound ? "arrow.clockwise" : "play.fill")
                        .accessibilityHidden(true)
                }
                Text(verbatim: connectivityButtonTitle)
                    .lineLimit(1)
            }
            .transaction { $0.animation = nil }
        }
        .disabled(controller.isCheckingConnectivity)
    }

    private var diagnosticTilesRow: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: ChogumiSpacing.xs),
                GridItem(.flexible(), spacing: ChogumiSpacing.xs),
            ],
            spacing: ChogumiSpacing.xs
        ) {
            ForEach(HostProbeTarget.allCases) { target in
                ConnectivityHostTileView(
                    target: target,
                    state: controller.diagnosticState.siteState(for: target)
                )
            }
        }
        .padding(.vertical, ChogumiSpacing.xxs)
    }

    private var diagnosticAuthRow: some View {
        let isWaitingOnlineAuth: Bool = {
            guard case .running(_, _, let auth) = controller.diagnosticState, auth == nil else {
                return false
            }
            return controller.localAuthStatus != .guest
        }()
        let shownAuth: AuthCheckResult? = {
            switch controller.diagnosticState {
            case .idle:
                return controller.localAuthStatus
            case .running(_, _, let auth):
                return auth ?? controller.localAuthStatus
            case .completed(let completed):
                return completed.auth
            }
        }()

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            Text(verbatim: "登录态")
                .font(ChogumiTypography.bodyReading)
                .foregroundStyle(ChogumiColors.inkPrimary)

            if isWaitingOnlineAuth {
                HStack(spacing: ChogumiSpacing.xs) {
                    ProgressView()
                        .controlSize(.small)
                    Text(verbatim: "等待接口响应后核对登录凭据…")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let shownAuth {
                    ChogumiFlowLayout(
                        horizontalSpacing: ChogumiSpacing.xs,
                        verticalSpacing: ChogumiSpacing.xxs
                    ) {
                        ForEach(NetworkDiagnosticCopy.authChips(for: shownAuth)) { chip in
                            DiagnosticAuthStatusChip(spec: chip)
                        }
                    }
                }
            } else if let shownAuth {
                Text(verbatim: NetworkDiagnosticCopy.authSubtitle(for: shownAuth))
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                ChogumiFlowLayout(
                    horizontalSpacing: ChogumiSpacing.xs,
                    verticalSpacing: ChogumiSpacing.xxs
                ) {
                    ForEach(NetworkDiagnosticCopy.authChips(for: shownAuth)) { chip in
                        DiagnosticAuthStatusChip(spec: chip)
                    }
                }
            } else {
                HStack(spacing: ChogumiSpacing.xs) {
                    ProgressView()
                        .controlSize(.small)
                    Text(verbatim: "正在读取本机登录凭据状态…")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
            }
        }
        .padding(.vertical, ChogumiSpacing.xxs)
    }

    // MARK: - Bindings

    private var directToggleBinding: Binding<Bool> {
        Binding(
            get: { controller.mode == .direct },
            set: { enabled in
                dismissKeyboard()
                if enabled {
                    controller.requestEnableDirect()
                } else {
                    controller.disableDirect()
                }
            }
        )
    }

    private var directConfirmAlertBinding: Binding<Bool> {
        Binding(
            get: { controller.isDirectConfirmAlertPresented },
            set: { presented in
                if !presented {
                    controller.cancelEnableDirect()
                }
            }
        )
    }

    private var proxyToggleBinding: Binding<Bool> {
        Binding(
            get: { controller.mode == .proxy },
            set: { enabled in
                dismissKeyboard()
                controller.setProxyToggle(enabled)
            }
        )
    }

    private var proxyKindBinding: Binding<ProxyKind> {
        Binding(
            get: { controller.draft.kind },
            set: { controller.updateProxyKind($0) }
        )
    }

    private var proxyHostBinding: Binding<String> {
        Binding(
            get: { controller.draft.host },
            set: { controller.updateProxyHost($0) }
        )
    }

    private var proxyPortBinding: Binding<String> {
        Binding(
            get: { controller.draft.portText },
            set: { controller.updateProxyPortText($0) }
        )
    }

    private var proxyAuthEnabledBinding: Binding<Bool> {
        Binding(
            get: { controller.draft.authEnabled },
            set: { enabled in
                if !enabled {
                    if focusGroup.activeField == .username || focusGroup.activeField == .password {
                        focusGroup.resignAll()
                    }
                    isPasswordRevealed = false
                }
                controller.setProxyAuthEnabled(enabled)
            }
        )
    }

    private var proxyUsernameBinding: Binding<String> {
        Binding(
            get: { controller.draft.username },
            set: { controller.updateProxyUsername($0) }
        )
    }

    private var proxyPasswordBinding: Binding<String> {
        Binding(
            get: { controller.draft.password },
            set: { controller.updateProxyPassword($0) }
        )
    }

    // MARK: - 派生展示文案与语义色

    private var isApplyingChangedProxy: Bool {
        if controller.proxyStatus == .changed {
            return true
        }
        return controller.confirmedProxy != nil && controller.canRevertProxyDraft
    }

    private var proxyPrimaryButtonTitle: String {
        if controller.isProxyConnecting {
            return "连接中…"
        }
        return isApplyingChangedProxy ? "应用" : "连接"
    }

    private var connectedProxySummaryText: String {
        guard let confirmed = controller.confirmedProxy else {
            return "代理已连接"
        }
        return "代理已连接（\(confirmed.kind.displayLabel) \(confirmed.host):\(confirmed.port)）"
    }

    private var draftValidationHint: (text: String, color: Color, symbol: String?) {
        switch controller.draft.validatedConfig() {
        case .valid:
            return ("配置已填好，点击下方「连接」测试并生效", ChogumiColors.inkSecondary, nil)
        case .invalid(.invalidHost):
            return ("代理地址格式无效，请检查主机名或 IP", ChogumiColors.danger, "exclamationmark.triangle.fill")
        case .invalid(.invalidPort):
            return ("端口须在 1 到 65535 之间", ChogumiColors.danger, "exclamationmark.triangle.fill")
        case .invalid(.missingCredentials):
            return ("已开启身份验证，请填写用户名和密码", ChogumiColors.warning, "exclamationmark.triangle.fill")
        case .invalid(.emptyHost), .invalid(.emptyPort):
            return ("填好地址和端口后点击「连接」", ChogumiColors.inkSecondary, nil)
        }
    }

    private var changedDraftHint: (text: String, color: Color, symbol: String) {
        switch controller.draft.validatedConfig() {
        case .valid:
            return ("配置已修改，应用后生效", ChogumiColors.warning, "exclamationmark.triangle.fill")
        case .invalid(.emptyHost):
            return ("请填写代理地址", ChogumiColors.danger, "exclamationmark.triangle.fill")
        case .invalid(.invalidHost):
            return ("代理地址格式无效，请检查主机名或 IP", ChogumiColors.danger, "exclamationmark.triangle.fill")
        case .invalid(.emptyPort):
            return ("请填写代理端口", ChogumiColors.danger, "exclamationmark.triangle.fill")
        case .invalid(.invalidPort):
            return ("端口须在 1 到 65535 之间", ChogumiColors.danger, "exclamationmark.triangle.fill")
        case .invalid(.missingCredentials):
            return ("已开启身份验证，请填写用户名和密码", ChogumiColors.warning, "exclamationmark.triangle.fill")
        }
    }

    private var directConfirmMessage: String {
        if controller.mode == .proxy {
            return "把要访问的网站名加密（ECH），经 Cloudflare 直接连上 bgm.tv。实验性功能，晚高峰可能变慢；人机验证页和系统浏览器授权不走直连。开启后会自动关闭当前代理。"
        }
        return "把要访问的网站名加密（ECH），经 Cloudflare 直接连上 bgm.tv。实验性功能，晚高峰可能变慢；人机验证页和系统浏览器授权不走直连。"
    }

    private var routingSectionFooter: String {
        var parts: [String] = []
        if capabilities.allowsDirectECH && capabilities.allowsProxy {
            parts.append("默认使用系统网络；直连与代理互斥。")
            parts.append("直连仅作用于 bgm.tv 域名，免配置 DoH；人机验证页与系统浏览器授权不走直连。")
            parts.append("应用内代理覆盖接口、图片与站内人机验证，连不上时不会回退到系统网络；系统浏览器授权与外部链接始终跟随系统网络。")
        } else if capabilities.allowsProxy {
            parts.append("默认使用系统网络。")
            parts.append("应用内代理覆盖接口、图片与站内人机验证，连不上时不会回退到系统网络；系统浏览器授权与外部链接始终跟随系统网络。")
        } else if capabilities.allowsDirectECH {
            parts.append("默认使用系统网络。")
            parts.append("直连仅作用于 bgm.tv 域名，免配置 DoH；人机验证页与系统浏览器授权始终跟随系统网络。")
        }
        if capabilities.allowsProxy && controller.mode == .proxy && controller.draft.authEnabled {
            parts.append("代理账号与密码仅保存在本机钥匙串中。")
        }
        return parts.joined()
    }

    private var currentRouteBadgeColor: Color {
        switch controller.mode {
        case .system:
            return ChogumiColors.inkSecondary
        case .direct:
            if case .failed = controller.directState {
                return ChogumiColors.danger
            }
            return ChogumiColors.accent
        case .proxy:
            guard controller.isProxyRouteActive else {
                return ChogumiColors.inkSecondary
            }
            switch controller.proxyStatus {
            case .changed:
                return ChogumiColors.warning
            case .connected, .connecting, .unreachable, .noLocalNetwork, .fillIn:
                return ChogumiColors.accent
            }
        }
    }

    private var connectivityButtonTitle: String {
        if controller.isCheckingConnectivity {
            return "诊断中…"
        }
        return controller.hasCompletedDiagnosticRound ? "再测一次" : "开始诊断"
    }

    // MARK: - Actions

    private func dismissSheet() {
        dismissKeyboard()
        dismiss()
    }

    private func dismissKeyboard() {
        if focusGroup.activeField == .host {
            controller.commitHostSanitization()
        }
        focusGroup.resignAll()
        hasActiveFocus = false
    }

    private func handleSceneWillDeactivate() {
        let active = focusGroup.activeField
        if active == .host {
            controller.commitHostSanitization()
        }
        if active != nil || hasActiveFocus {
            focusGroup.resignAll()
            hasActiveFocus = false
        }
    }

    private func retryDirect() {
        controller.retryDirect()
    }

    private func clearProxyHost() {
        controller.updateProxyHost("")
    }

    private func clearProxyPort() {
        controller.updateProxyPortText("")
    }

    private func togglePasswordVisibility() {
        isPasswordRevealed.toggle()
    }

    private func submitProxyForm() {
        dismissKeyboard()
        controller.connectOrApplyProxy()
    }

    private func submitProxyFormIfEligible() {
        dismissKeyboard()
        if controller.canConnectOrApplyProxy {
            controller.connectOrApplyProxy()
        }
    }

    private func revertProxyDraft() {
        dismissKeyboard()
        controller.revertProxyDraft()
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    private func runConnectivityCheck() {
        dismissKeyboard()
        controller.runConnectivityCheck()
    }

    private func enableDirectFromDiagnosis() {
        dismissKeyboard()
        controller.requestEnableDirect()
    }

    private func copyDiagnosticReport(_ completed: DiagnosticCompletedRound) {
        let versionSummary = UpdateProgressFormatting.installedVersionSummary(
            versionName: container.appVersion,
            buildNumber: container.appBuildNumber
        )
        let report = formatDiagnosticReport(
            appVersion: versionSummary,
            checkedAtMillis: completed.checkedAtMillis,
            timeZone: .current,
            results: completed.sites,
            auth: completed.auth,
            diagnosis: completed.diagnosis
        )
        UIPasteboard.general.string = report
        copiedRoundKey = completed.copyKey
    }
}

/// 连接诊断 2×2 常驻站点单元：通过隐形等高槽位锁死四态高度，展示 HTTP 状态胶囊、耗时或分层失败原因且零高度跳变。
private struct ConnectivityHostTileView: View {
    let target: HostProbeTarget
    let state: DiagnosticSiteState?

    private var completedResult: SiteProbeResult? {
        if case .done(let result) = state {
            return result
        }
        return nil
    }

    private var tileSurfaceColor: Color {
        switch completedResult {
        case .serverError, .networkFailed:
            ChogumiColors.dangerSoft
        case .blocked:
            ChogumiColors.warningSoft
        case .ok, nil:
            ChogumiColors.surface
        }
    }

    private var tileBorderColor: Color {
        switch completedResult {
        case .serverError, .networkFailed:
            ChogumiColors.danger.opacity(0.24)
        case .blocked:
            ChogumiColors.warning.opacity(0.28)
        case .ok, nil:
            ChogumiColors.strokeSubtle
        }
    }

    private var footerLatencyMs: Int? {
        switch completedResult {
        case .serverError(_, let latencyMs), .blocked(_, let latencyMs):
            latencyMs
        case .ok, .networkFailed, nil:
            nil
        }
    }

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.md)

        VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
            HStack(spacing: ChogumiSpacing.xxs) {
                Text(verbatim: target.displayTitle)
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .lineLimit(1)

                Spacer(minLength: ChogumiSpacing.xxs)

                ZStack(alignment: .trailing) {
                    DiagnosticStatusPill(
                        text: "HTTP 502",
                        foreground: .clear,
                        background: .clear
                    )
                    .hidden()
                    .accessibilityHidden(true)

                    statusPillView
                }
            }

            ZStack(alignment: .leading) {
                Text(verbatim: "8888 ms")
                    .font(ChogumiTypography.cardTitle)
                    .monospacedDigit()
                    .lineLimit(1)
                    .hidden()
                    .accessibilityHidden(true)

                outcomeValueView
            }
            .frame(minHeight: ChogumiSpacing.lg)

            if let footerLatencyMs {
                MetaText(
                    [target.host, "\(footerLatencyMs) ms"],
                    font: ChogumiTypography.meta,
                    color: ChogumiColors.inkTertiary
                )
            } else {
                Text(verbatim: target.host)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(ChogumiSpacing.sm)
        .background {
            shape
                .fill(tileSurfaceColor)
                .strokeBorder(
                    tileBorderColor,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: accessibilityDescription))
    }

    @ViewBuilder
    private var statusPillView: some View {
        switch completedResult {
        case .ok(let statusCode, _):
            DiagnosticStatusPill(
                text: "\(statusCode)",
                foreground: ChogumiColors.positive,
                background: ChogumiColors.positiveSoft
            )

        case .serverError(let statusCode, _):
            DiagnosticStatusPill(
                text: "HTTP \(statusCode)",
                foreground: ChogumiColors.danger,
                background: ChogumiColors.dangerSoft
            )

        case .blocked(let statusCode, _):
            DiagnosticStatusPill(
                text: "HTTP \(statusCode)",
                foreground: ChogumiColors.warning,
                background: ChogumiColors.warningSoft
            )

        case .networkFailed:
            DiagnosticStatusPill(
                text: "失败",
                foreground: ChogumiColors.danger,
                background: ChogumiColors.dangerSoft
            )

        case nil:
            EmptyView()
        }
    }

    @ViewBuilder
    private var outcomeValueView: some View {
        switch state {
        case nil:
            Text(verbatim: "—")
                .font(ChogumiTypography.cardTitle)
                .foregroundStyle(ChogumiColors.inkTertiary)
                .lineLimit(1)

        case .pending:
            HStack(spacing: ChogumiSpacing.xxs) {
                ProgressView()
                    .controlSize(.small)
                Text(verbatim: "诊断中…")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .lineLimit(1)
            }

        case .done(let result):
            switch result {
            case .ok(_, let latencyMs):
                Text(verbatim: "\(latencyMs) ms")
                    .font(ChogumiTypography.cardTitle)
                    .monospacedDigit()
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)

            case .serverError:
                Text(verbatim: "服务端异常")
                    .font(ChogumiTypography.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(ChogumiColors.danger)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

            case .blocked(let statusCode, _):
                Text(verbatim: statusCode == 429 ? "请求限流" : "访问受限")
                    .font(ChogumiTypography.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(ChogumiColors.warning)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

            case .networkFailed(let reason):
                Text(verbatim: reason.displayTitle)
                    .font(ChogumiTypography.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(ChogumiColors.danger)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
    }

    private var accessibilityDescription: String {
        switch state {
        case nil:
            "\(target.displayTitle)，\(target.host)，未测"
        case .pending:
            "\(target.displayTitle)，\(target.host)，诊断中"
        case .done(let result):
            switch result {
            case .ok(let statusCode, let latencyMs):
                "\(target.displayTitle)，\(target.host)，HTTP \(statusCode)，耗时 \(latencyMs) 毫秒"
            case .serverError(let statusCode, let latencyMs):
                "\(target.displayTitle)，\(target.host)，服务端异常 HTTP \(statusCode)，耗时 \(latencyMs) 毫秒"
            case .blocked(let statusCode, let latencyMs):
                "\(target.displayTitle)，\(target.host)，\(statusCode == 429 ? "请求限流" : "访问受限") HTTP \(statusCode)，耗时 \(latencyMs) 毫秒"
            case .networkFailed(let reason):
                "\(target.displayTitle)，\(target.host)，\(reason.displayTitle)"
            }
        }
    }
}

/// 站点卡片右上角紧凑状态码微囊。
private struct DiagnosticStatusPill: View {
    let text: String
    let foreground: Color
    let background: Color

    var body: some View {
        Text(verbatim: text)
            .font(ChogumiTypography.numericBadge)
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, ChogumiSpacing.xs)
            .padding(.vertical, ChogumiSpacing.xxs)
            .background(background, in: Capsule())
    }
}

/// 登录态核对语义标签（只读展示令牌状态与网页会话本机就绪态）。
private struct DiagnosticAuthStatusChip: View {
    let spec: NetworkDiagnosticCopy.AuthChipSpec

    private var foregroundColor: Color {
        switch spec.tone {
        case .ok:
            ChogumiColors.positive
        case .warning:
            ChogumiColors.warning
        case .error:
            ChogumiColors.danger
        case .neutral:
            ChogumiColors.inkSecondary
        }
    }

    private var backgroundColor: Color {
        switch spec.tone {
        case .ok:
            ChogumiColors.positiveSoft
        case .warning:
            ChogumiColors.warningSoft
        case .error:
            ChogumiColors.dangerSoft
        case .neutral:
            ChogumiColors.surface
        }
    }

    var body: some View {
        HStack(spacing: ChogumiSpacing.xxs) {
            Image(systemName: spec.symbolName)
                .font(ChogumiTypography.badge)
                .foregroundStyle(foregroundColor)
                .accessibilityHidden(true)

            Text(verbatim: spec.label)
                .font(ChogumiTypography.badge)
                .foregroundStyle(foregroundColor)
                .lineLimit(1)
        }
        .padding(.horizontal, ChogumiSpacing.sm)
        .padding(.vertical, ChogumiSpacing.xxs)
        .background {
            ChogumiCornerShape(radius: ChogumiRadius.sm)
                .fill(backgroundColor)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
        }
        .accessibilityElement(children: .combine)
    }
}

/// 整轮诊断完成后的归因结论与操作卡片（支持一键唤起直连确认弹窗与原地复制脱敏报告）。
private struct DiagnosticVerdictCardView: View {
    let completed: DiagnosticCompletedRound
    let directSupported: Bool
    let isCopied: Bool
    let expandsButtons: Bool
    let onEnableDirect: @MainActor () -> Void
    let onCopyReport: @MainActor () -> Void

    private var diagnosis: NetworkDiagnosis {
        completed.diagnosis
    }

    private var toneAccentColor: Color {
        switch diagnosis.tone {
        case .ok:
            ChogumiColors.positive
        case .warning:
            ChogumiColors.warning
        case .error:
            ChogumiColors.danger
        }
    }

    private var toneSurfaceColor: Color {
        switch diagnosis.tone {
        case .ok:
            ChogumiColors.positiveSoft
        case .warning:
            ChogumiColors.warningSoft
        case .error:
            ChogumiColors.dangerSoft
        }
    }

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.md)

        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                Image(systemName: NetworkDiagnosticCopy.verdictSymbolName(for: diagnosis.verdict))
                    .font(ChogumiTypography.cardTitle)
                    .foregroundStyle(toneAccentColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: NetworkDiagnosticCopy.verdictTitle(for: diagnosis))
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(
                        verbatim: NetworkDiagnosticCopy.verdictBody(
                            for: diagnosis,
                            auth: completed.auth,
                            directSupported: directSupported
                        )
                    )
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if expandsButtons {
                VStack(spacing: ChogumiSpacing.xs) {
                    actionButtons
                }
            } else {
                ChogumiFlowLayout(
                    horizontalSpacing: ChogumiSpacing.xs,
                    verticalSpacing: ChogumiSpacing.xs
                ) {
                    actionButtons
                }
            }
        }
        .padding(ChogumiSpacing.md)
        .background {
            shape
                .fill(toneSurfaceColor)
                .strokeBorder(
                    toneAccentColor.opacity(0.26),
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        if diagnosis.primaryAction == .enableDirect {
            ChogumiPrimaryButton(
                "打开直连",
                systemImage: "bolt.fill",
                variant: .solidAccent,
                expands: expandsButtons,
                action: onEnableDirect
            )
        }

        ChogumiSecondaryButton(
            isCopied ? "已复制" : "复制诊断结果",
            systemImage: isCopied ? "checkmark" : "doc.on.doc",
            variant: .surfacePill,
            expands: expandsButtons,
            action: onCopyReport
        )
    }
}

#if DEBUG
#Preview("Settings Network") {
    let container = AppContainer()
    NavigationStack {
        SettingsNetworkView(container: container)
    }
}

#Preview("Settings Network Sheet") {
    let container = AppContainer()
    NavigationStack {
        SettingsNetworkView(container: container, presentsCloseButton: true)
    }
}
#endif
