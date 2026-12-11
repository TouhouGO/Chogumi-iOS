"""Unit tests for tools/guards/check_auth_suite.py (A1-A10)."""

from __future__ import annotations

import ast
from pathlib import Path
import tempfile
import unittest

from tools.guards import check_auth_suite
from tools.guards.sources import REPO_ROOT


def _write(root: Path, rel: str, content: str) -> Path:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")
    return path


class CheckAuthSuiteTests(unittest.TestCase):
    def test_python39_syntax_compatibility(self) -> None:
        for rel in (
            "tools/guards/check_auth_suite.py",
            "tools/guards/test_check_auth_suite.py",
        ):
            source = (REPO_ROOT / rel).read_text(encoding="utf-8")
            ast.parse(source, filename=rel, feature_version=(3, 9))

    def test_real_repository_passes_auth_suite_guard(self) -> None:
        violations = check_auth_suite.run(REPO_ROOT)
        self.assertEqual(violations, [], f"Expected zero auth_suite violations, got: {violations}")

    def test_login_action_row_rejects_an_overlaid_secondary_menu(self) -> None:
        path = check_auth_suite.EXPANDING_GLASS_REL
        production = (REPO_ROOT / path).read_text(encoding="utf-8")
        overlapping = production.replace(
            "VStack(alignment: .leading, spacing: glassSpacing)",
            "ZStack(alignment: .bottomLeading)",
            1,
        )
        self.assertFalse(any("[A10]" in hit for hit in check_auth_suite.check_file_content(path, production)))
        self.assertTrue(any("[A10]" in hit for hit in check_auth_suite.check_file_content(path, overlapping)))

    def test_missing_files_fail_loudly(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            violations = check_auth_suite.run(Path(tmp))
            self.assertEqual(len(violations), 6)
            self.assertTrue(all("missing" in item for item in violations), violations)

    def test_launch_flow_rejects_opacity_combined_slide_and_missing_viewport_height(self) -> None:
        bad_launch = """
        struct LaunchFlowCoordinatorView: View {
            var loginTransition: AnyTransition {
                .move(edge: .bottom).combined(with: .opacity)
            }
            var body: some View { EmptyView() }
        }
        """
        hits = check_auth_suite.check_file_content(check_auth_suite.LAUNCH_FLOW_REL, bad_launch)
        self.assertTrue(any("[A6]" in h and "combined" in h for h in hits), hits)
        self.assertTrue(any("loginPresentationTransition(" in h for h in hits), hits)
        self.assertTrue(any("fullViewportHeight" in h for h in hits), hits)

    def test_login_screen_rejects_wall_pause_defocus_conditional_scroll_and_missing_keyboard_stabilizer(self) -> None:
        bad_login = """
        struct LoginScreen: View {
            var body: some View {
                LoginCoverWallView(
                    coverRawURLs: coverWall.coverRawURLs,
                    coverQuality: coverWall.coverQuality,
                    isPaused: model.isPanelExpanded,
                    isDefocused: model.isPanelExpanded
                )
                if dynamicTypeSize.isAccessibilitySize {
                    ScrollView(.vertical) { EmptyView() }
                }
            }
        }
        """
        hits = check_auth_suite.check_file_content(check_auth_suite.LOGIN_SCREEN_REL, bad_login)
        self.assertTrue(any("[A1]" in h and "isPaused" in h for h in hits), hits)
        self.assertTrue(any("[A1]" in h and "isDefocused" in h for h in hits), hits)
        self.assertTrue(any("[A2]" in h and "dynamicTypeSize" in h for h in hits), hits)
        self.assertTrue(any("IntrinsicHeightScrollLayout" in h for h in hits), hits)
        self.assertTrue(any(".ignoresSafeArea(.keyboard" in h for h in hits), hits)
        self.assertTrue(any("ChogumiFormTextField(" in h for h in hits), hits)
        self.assertTrue(any("ChogumiFormFocusGroup<" in h for h in hits), hits)
        self.assertTrue(any("UIResponder.keyboardWillChangeFrameNotification" in h for h in hits), hits)
        self.assertTrue(any(".scrollDismissesKeyboard(.never)" in h for h in hits), hits)
        self.assertTrue(any("loginInputWell(" in h for h in hits), hits)
        self.assertTrue(any("LoginKeyboardOverlapState" in h for h in hits), hits)
        self.assertTrue(any("markExplicitDismiss()" in h for h in hits), hits)
        self.assertTrue(any("focusGroup.resignAll()" in h for h in hits), hits)
        self.assertTrue(any("beginResponderHandoff(" in h for h in hits), hits)

        forbidden_ime = """
        struct LoginScreen: View {
            @FocusState private var focused: Bool
            var body: some View {
                ScrollView {
                    SecureField("", text: $pwd)
                    TextField("", text: $captcha).keyboardType(.asciiCapable)
                }
                .scrollDismissesKeyboard(.immediately)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in }
            }
        }
        """
        ime_hits = check_auth_suite.check_file_content(check_auth_suite.LOGIN_SCREEN_REL, forbidden_ime)
        self.assertTrue(any("ChogumiFormTextField" in h and "SecureField" in h for h in ime_hits), ime_hits)
        self.assertTrue(any("asciiCapable" in h for h in ime_hits), ime_hits)
        self.assertTrue(any("scrollDismissesKeyboard(.never)" in h for h in ime_hits), ime_hits)
        self.assertTrue(any("onGeometryChange" in h for h in ime_hits), ime_hits)

    def test_login_cover_wall_rejects_disables_animations_defocus_60fps_cap_and_date_onchange(self) -> None:
        bad_wall = """
        struct LoginCoverWallView: View {
            var body: some View {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: false)) { context in
                    Color.clear
                        .onChange(of: context.date) { _, _ in }
                }
                .transaction { transaction in
                    transaction.disablesAnimations = true
                }
                .progressiveDefocus(true)
            }
        }
        """
        hits = check_auth_suite.check_file_content(check_auth_suite.LOGIN_COVER_WALL_REL, bad_wall)
        self.assertTrue(any("progressiveDefocus" in h for h in hits), hits)
        self.assertTrue(any("minimumInterval" in h for h in hits), hits)
        self.assertTrue(any("context\\.date" in h for h in hits), hits)
        self.assertTrue(any("disablesAnimations" in h for h in hits), hits)
        self.assertTrue(any("CoverWallMotionPolicy.shouldPauseDrift(" in h for h in hits), hits)
        self.assertTrue(any("CoverWallClock(" in h for h in hits), hits)
        self.assertTrue(any("CoverWallColumnStripView(" in h for h in hits), hits)
        self.assertTrue(any(".equatable()" in h for h in hits), hits)
        self.assertTrue(any(".animation(nil, value: offsetY)" in h for h in hits), hits)
        self.assertTrue(any(".clipped()" in h for h in hits), hits)
        self.assertTrue(any(".ignoresSafeArea(.keyboard" in h for h in hits), hits)

    def test_expanding_glass_rejects_container_interactive_and_equal_merge_spacing(self) -> None:
        bad_glass = """
        public struct ExpandingGlassActionCluster {
            var body: some View {
                GlassEffectContainer(spacing: glassSpacing) {
                    EmptyView()
                }
            }
        }
        private struct SecondaryTriggerSlotView: View {
            var body: some View {
                Color.clear.glassEffect(.regular.interactive(), in: .circle)
            }
        }
        private struct SecondaryExpandedMenuView: View {
            var body: some View {
                Color.clear.glassEffect(.regular.interactive(), in: menuShape)
            }
        }
        private struct PrimaryGlassSurfaceView: View {
            var body: some View {
                Color.clear.glassEffect(.regular.tint(primaryTint).interactive(), in: shape)
            }
        }
        """
        hits = check_auth_suite.check_file_content(check_auth_suite.EXPANDING_GLASS_REL, bad_glass)
        self.assertTrue(any("GlassEffectContainer\\s*\\(\\s*spacing\\s*:\\s*glassSpacing" in h for h in hits), hits)
        self.assertTrue(any("menuShape" in h for h in hits), hits)
        self.assertTrue(any("PrimaryGlassSurfaceView must not apply unconditional" in h for h in hits), hits)
        # Single-button SecondaryTriggerSlotView at line 11 must NOT be flagged:
        self.assertFalse(any(":11:" in h for h in hits), hits)

    def test_launch_flow_rejects_wrong_safe_area_order_and_container_only_ignores_safe_area(self) -> None:
        inside_if_branch = """
        struct LaunchFlowCoordinatorView: View {
            @State private var fullViewportHeight: CGFloat = 0
            var isLoginPresented: Bool { true }
            var containerSafeAreaInsets: EdgeInsets {
                CoverWallMotionPolicy.resolvedContainerSafeAreaInsets(fullViewportRect: .zero, safeStageRect: .zero)
            }
            var loginTransition: AnyTransition {
                CoverWallMotionPolicy.loginPresentationTransition(reducedMotion: false, viewportHeight: fullViewportHeight)
            }
            var body: some View {
                ZStack {
                    if isLoginPresented {
                        LoginScreen(container: container, containerSafeAreaInsets: containerSafeAreaInsets) {}
                            .transition(loginTransition)
                            .ignoresSafeArea(.all)
                    }
                }
            }
        }
        """
        hits = check_auth_suite.check_file_content(check_auth_suite.LAUNCH_FLOW_REL, inside_if_branch)
        self.assertTrue(any("OUTSIDE the `ZStack` enclosing `if isLoginPresented`" in h for h in hits), hits)

        container_only_ignore = """
        struct LaunchFlowCoordinatorView: View {
            @State private var fullViewportHeight: CGFloat = 0
            var isLoginPresented: Bool { true }
            var containerSafeAreaInsets: EdgeInsets {
                CoverWallMotionPolicy.resolvedContainerSafeAreaInsets(fullViewportRect: .zero, safeStageRect: .zero)
            }
            var loginTransition: AnyTransition {
                CoverWallMotionPolicy.loginPresentationTransition(reducedMotion: false, viewportHeight: fullViewportHeight)
            }
            var body: some View {
                ZStack {
                    if isLoginPresented {
                        LoginScreen(container: container, containerSafeAreaInsets: containerSafeAreaInsets) {}
                            .transition(loginTransition)
                    }
                }
                .ignoresSafeArea(.container)
            }
        }
        """
        container_hits = check_auth_suite.check_file_content(check_auth_suite.LAUNCH_FLOW_REL, container_only_ignore)
        self.assertTrue(any("third-party IME XPC handshakes" in h for h in container_hits), container_hits)

    def test_form_text_field_rejects_text_input_mode_override_active_input_modes_and_native_secure_entry(self) -> None:
        bad_field = """
        public final class ChogumiPassthroughTextField: UITextField {
            override public var textInputMode: UITextInputMode? {
                UITextInputMode.activeInputModes.first
            }
            func applySecureTextEntry(_ secure: Bool) {
                isSecureTextEntry = secure
                isSecureTextEntry = true
                textContentType = .password
            }
        }
        """
        hits = check_auth_suite.check_file_content(check_auth_suite.FORM_TEXT_FIELD_REL, bad_field)
        self.assertTrue(any("activeInputModes" in h for h in hits), hits)
        self.assertTrue(any("textInputMode" in h and "override" in h for h in hits), hits)
        self.assertTrue(any("ChogumiFormTextFieldLayout.resolvedSize(" in h for h in hits), hits)
        self.assertTrue(any("scheduleDeferredInputViewReload(" in h for h in hits), hits)
        self.assertTrue(any("suppressesPasswordAutoFill" in h for h in hits), hits)
        self.assertTrue(any(".oneTimeCode" in h for h in hits), hits)
        self.assertTrue(any("textContentType" in h and "hardcode credential" in h for h in hits), hits)
        self.assertTrue(any("ChogumiMaskedTextBuffer" in h for h in hits), hits)
        self.assertTrue(any("masksTextVisually" in h for h in hits), hits)
        self.assertTrue(any("applyVisualMasking(" in h for h in hits), hits)
        self.assertTrue(any("textField.isSecureTextEntry = false" in h for h in hits), hits)
        self.assertTrue(any("canPerformAction(" in h for h in hits), hits)
        self.assertEqual(
            sum(1 for h in hits if "never enable UIKit `isSecureTextEntry = true`" in h),
            2,
            hits,
        )
        self.assertTrue(any("must use `applyVisualMasking`" in h for h in hits), hits)

    def test_login_and_settings_network_reject_credential_text_content_types(self) -> None:
        bad_login = """
        struct LoginScreen: View {
            var body: some View {
                ChogumiFormTextField(text: $email, prompt: "邮箱地址", fieldID: .email, focusGroup: focusGroup, configuration: .resolve(.email), textContentType: .emailAddress)
                ChogumiFormTextField(text: $pwd, prompt: "密码", fieldID: .password, focusGroup: focusGroup, configuration: .resolve(.password(isRevealed: false)), textContentType: .password)
            }
        }
        """
        login_hits = check_auth_suite.check_file_content(check_auth_suite.LOGIN_SCREEN_REL, bad_login)
        self.assertEqual(
            sum(1 for h in login_hits if "credential `textContentType`" in h),
            2,
            login_hits,
        )

        bad_network = """
        struct SettingsNetworkView: View {
            var body: some View {
                ChogumiFormTextField(text: $user, prompt: "用户名", fieldID: .username, focusGroup: focusGroup, configuration: .resolve(.proxyUsername), textContentType: .username)
                ChogumiFormTextField(text: $pwd, prompt: "密码", fieldID: .password, focusGroup: focusGroup, configuration: .resolve(.password(isRevealed: false)), textContentType: .newPassword)
            }
        }
        """
        network_hits = check_auth_suite.check_file_content(check_auth_suite.SETTINGS_NETWORK_REL, bad_network)
        self.assertEqual(
            sum(1 for h in network_hits if "credential `textContentType`" in h),
            2,
            network_hits,
        )

    def test_synthetic_compliant_repo_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(
                root,
                check_auth_suite.LAUNCH_FLOW_REL,
                """
                struct LaunchFlowCoordinatorView: View {
                    @State private var fullViewportHeight: CGFloat = 0
                    var isLoginPresented: Bool { true }
                    var containerSafeAreaInsets: EdgeInsets {
                        CoverWallMotionPolicy.resolvedContainerSafeAreaInsets(fullViewportRect: .zero, safeStageRect: .zero)
                    }
                    var loginTransition: AnyTransition {
                        CoverWallMotionPolicy.loginPresentationTransition(reducedMotion: false, viewportHeight: fullViewportHeight)
                    }
                    var body: some View {
                        ZStack {
                            if isLoginPresented {
                                LoginScreen(container: container, containerSafeAreaInsets: containerSafeAreaInsets) {}
                                    .transition(loginTransition)
                            }
                        }
                        .allowsHitTesting(isLoginPresented)
                        .ignoresSafeArea(.all)
                    }
                }
                """,
            )
            _write(
                root,
                check_auth_suite.LOGIN_SCREEN_REL,
                """
                struct LoginScreen: View {
                    enum Field: Hashable { case email, password, captcha }
                    var containerSafeAreaInsets = EdgeInsets()
                    @State private var focusGroup = ChogumiFormFocusGroup<Field>()
                    @State private var keyboardOverlapState = LoginKeyboardOverlapState()
                    func dismissKeyboard() {
                        keyboardOverlapState.markExplicitDismiss()
                        focusGroup.resignAll()
                    }
                    func handoff() { keyboardOverlapState.beginResponderHandoff(now: 0) }
                    func apply(_ t: LoginKeyboardOverlapTransition) {
                        switch t {
                        case .smoothPresent: break
                        default: break
                        }
                    }
                    func schedule() {
                        _ = CoverWallMotionPolicy.keyboardBottomOverlap(endFrameInViewport: .zero, viewportBounds: .zero)
                        DispatchQueue.main.async {}
                    }
                    var body: some View {
                        ZStack {
                            LoginCoverWallView(coverRawURLs: [], coverQuality: .auto)
                                .ignoresSafeArea(.keyboard, edges: .bottom)
                            IntrinsicHeightScrollLayout {
                                ScrollView(.vertical) {
                                    loginInputWell(radius: 16) {
                                        ChogumiFormTextField(text: $captcha, prompt: "验证码", fieldID: .captcha, focusGroup: focusGroup, configuration: .resolve(.captcha))
                                    }
                                }
                                .scrollBounceBehavior(.basedOnSize)
                                .scrollDismissesKeyboard(.never)
                                .ignoresSafeArea(.keyboard)
                            }
                            .padding(
                                .bottom,
                                CoverWallMotionPolicy.resolvedBottomStageInset(
                                    containerBottomSafeArea: containerSafeAreaInsets.bottom,
                                    effectiveKeyboardOverlap: keyboardOverlapState.effectiveOverlap
                                )
                            )
                            topBar.ignoresSafeArea(.keyboard, edges: .bottom)
                        }
                        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { _ in }
                        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in }
                        .onReceive(NotificationCenter.default.publisher(for: UIScene.willDeactivateNotification)) { _ in
                            focusGroup.resignAll()
                        }
                    }
                }
                """,
            )
            _write(
                root,
                check_auth_suite.SETTINGS_NETWORK_REL,
                """
                struct SettingsNetworkView: View {
                    enum Field: Hashable { case password }
                    @State private var focusGroup = ChogumiFormFocusGroup<Field>()
                    @State private var isPasswordRevealed = false
                    var body: some View {
                        Form {
                            ChogumiFormTextField(
                                text: $pwd,
                                prompt: "密码",
                                fieldID: .password,
                                focusGroup: focusGroup,
                                configuration: .resolve(.password(isRevealed: isPasswordRevealed))
                            )
                        }
                        .onReceive(NotificationCenter.default.publisher(for: UIScene.willDeactivateNotification)) { _ in }
                    }
                }
                """,
            )
            _write(
                root,
                check_auth_suite.LOGIN_COVER_WALL_REL,
                """
                struct LoginCoverWallView: View {
                    @State private var clock = CoverWallClock()
                    var isAnimationPaused: Bool {
                        CoverWallMotionPolicy.shouldPauseDrift(reducedMotion: false, isSceneActive: true, isExternallyPaused: false)
                    }
                    var body: some View {
                        GeometryReader { _ in
                            TimelineView(.animation(paused: isAnimationPaused)) { _ in
                                CoverWallColumnStripView()
                                    .equatable()
                                    .offset(y: offsetY)
                                    .animation(nil, value: offsetY)
                            }
                        }
                        .clipped()
                        .ignoresSafeArea(.keyboard, edges: .bottom)
                    }
                }
                """,
            )
            _write(
                root,
                check_auth_suite.EXPANDING_GLASS_REL,
                """
                public enum CoverWallMotionPolicy {
                    public static func coverSlideOffsetY(progress: CGFloat, viewportHeight: CGFloat, fallbackHeight: CGFloat = 1024) -> CGFloat { 0 }
                    public static func resolvedContainerSafeAreaInsets(fullViewportRect: CGRect, safeStageRect: CGRect) -> EdgeInsets { EdgeInsets() }
                    public static func resolvedBottomStageInset(containerBottomSafeArea: CGFloat, effectiveKeyboardOverlap: CGFloat) -> CGFloat { 0 }
                    public static func keyboardBottomOverlap(endFrameInViewport: CGRect, viewportBounds: CGRect) -> CGFloat { 0 }
                    public static func loginPresentationTransition(reducedMotion: Bool, viewportHeight: CGFloat) -> AnyTransition { .opacity }
                }
                public struct CoverWallClock: Equatable {}
                public struct FullScreenCoverSlideModifier: ViewModifier, Animatable {
                    public var animatableData: CGFloat = 0
                    public func body(content: Content) -> some View { content.geometryGroup() }
                }
                public enum LoginKeyboardOverlapTransition {
                    case immediate
                    case smoothPresent
                    case smoothStep
                    case smoothDismiss
                }
                public struct LoginKeyboardOverlapState: Equatable {
                    public mutating func resetForSceneDeactivation() {}
                    public mutating func beginResponderHandoff(now: TimeInterval) {}
                }
                public struct IntrinsicHeightScrollLayout: Layout {}
                public enum ExpandingGlassClusterLayout {
                    public static func isPrimarySurfaceInteractive(isExpanded: Bool) -> Bool { !isExpanded }
                    public static func resolvedGlassMergeSpacing(itemSpacing: CGFloat) -> CGFloat { 8 }
                }
                public struct ExpandingGlassActionCluster {
                    var body: some View {
                        GlassEffectContainer(spacing: resolvedMergeSpacing) {
                            VStack(alignment: .leading, spacing: glassSpacing) {
                                if isSecondaryExpanded {
                                    SecondaryExpandedMenuView(items: items)
                                }
                                HStack(alignment: .bottom, spacing: glassSpacing) {
                                    Color.clear.glassEffect(.regular.interactive(isPrimarySurfaceInteractive(isExpanded: true)), in: shape)
                                }
                            }
                        }
                    }
                }
                """,
            )
            _write(
                root,
                check_auth_suite.FORM_TEXT_FIELD_REL,
                """
                public struct ChogumiFormFieldConfiguration: Equatable {
                    public let masksTextVisually: Bool = true
                    public let suppressesPasswordAutoFill: Bool = true
                }
                public enum ChogumiMaskedTextBuffer {}
                public final class ChogumiFormFocusGroup<FieldID: Hashable> {}
                public struct ChogumiFormTextField<FieldID: Hashable> {
                    private var resolvedTextContentType: UITextContentType? {
                        configuration.suppressesPasswordAutoFill ? .oneTimeCode : textContentType
                    }
                    func setup(_ textField: UITextField) {
                        textField.isSecureTextEntry = false
                    }
                    func size() {
                        _ = ChogumiFormTextFieldLayout.resolvedSize(proposedWidth: nil, proposedHeight: nil, intrinsicSize: .zero, minHeight: 44)
                    }
                    func sync() {
                        textField.unmarkText()
                        _ = ChogumiFormTextSyncPolicy.resolveDownwardSync()
                        if markedTextRange == nil {}
                        scheduleDeferredInputViewReload(on: textField)
                    }
                }
                final class ChogumiPassthroughTextField {
                    override public func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool { false }
                    func applyVisualMasking(_ masked: Bool) {}
                }
                """,
            )
            self.assertEqual(check_auth_suite.run(root), [])


if __name__ == "__main__":
    unittest.main()

