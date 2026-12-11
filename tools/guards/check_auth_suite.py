"""Static architecture and UI continuity guards for LaunchFlowCoordinatorView, LoginScreen, LoginCoverWallView, ChogumiFormTextField, and ExpandingGlassPrimitives (A1-A10)."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from tools.guards.sources import (
    REPO_ROOT,
    format_violations,
    mask_swift,
    strip_debug_blocks,
)

LAUNCH_FLOW_REL = "Chogumi/Features/Auth/LaunchFlowCoordinatorView.swift"
LOGIN_SCREEN_REL = "Chogumi/Features/Auth/LoginScreen.swift"
LOGIN_COVER_WALL_REL = "Chogumi/Features/Auth/LoginCoverWallView.swift"
SETTINGS_NETWORK_REL = "Chogumi/Features/Settings/SettingsNetworkView.swift"
EXPANDING_GLASS_REL = "Packages/ChogumiKit/Sources/ChogumiUI/ExpandingGlassPrimitives.swift"
FORM_TEXT_FIELD_REL = "Packages/ChogumiKit/Sources/ChogumiUI/ChogumiFormTextField.swift"

REQUIRED_TOKENS_BY_FILE: dict[str, list[tuple[str, str]]] = {
    LAUNCH_FLOW_REL: [
        (
            "CoverWallMotionPolicy.loginPresentationTransition(",
            "[A6] LaunchFlowCoordinatorView must resolve LoginScreen presentation transition via CoverWallMotionPolicy.loginPresentationTransition(reducedMotion:viewportHeight:)",
        ),
        (
            "fullViewportHeight",
            "[A6] LaunchFlowCoordinatorView must measure full physical viewport height (ignoring safe areas) so full-screen LoginScreen slides completely off-screen at progress 0",
        ),
        (
            "CoverWallMotionPolicy.resolvedContainerSafeAreaInsets(",
            "[A6] LaunchFlowCoordinatorView must resolve resting container safe-area insets (excluding .keyboard) for full-bleed LoginScreen continuity",
        ),
        (
            ".ignoresSafeArea(.all)",
            "[A6/A9] LaunchFlowCoordinatorView must expand LoginScreen across both .container and .keyboard safe areas outside .transition(loginTransition) so third-party IME XPC height handshakes never trigger IgnoresSafeAreaLayout thrashing inside LoginScreen",
        ),
    ],
    LOGIN_SCREEN_REL: [
        (
            "containerSafeAreaInsets",
            "[A6] LoginScreen must accept resting containerSafeAreaInsets so topBar and bottom stage stay locked across transition and rest",
        ),
        (
            "CoverWallMotionPolicy.resolvedBottomStageInset(",
            "[A6] LoginScreen must resolve bottom stage padding via CoverWallMotionPolicy.resolvedBottomStageInset(containerBottomSafeArea:effectiveKeyboardOverlap:)",
        ),
        (
            "CoverWallMotionPolicy.keyboardBottomOverlap(",
            "[A9] LoginScreen must compute software keyboard overlap from UIKeyboardFrameEndUserInfoKey via CoverWallMotionPolicy.keyboardBottomOverlap rather than synchronous safe-area onGeometryChange layout probes",
        ),
        (
            "UIResponder.keyboardWillChangeFrameNotification",
            "[A9] LoginScreen must observe UIResponder.keyboardWillChangeFrameNotification and coalesce updates outside UIKeyboardTaskQueue layout passes",
        ),
        (
            "UIResponder.keyboardWillHideNotification",
            "[A9] LoginScreen must observe UIResponder.keyboardWillHideNotification",
        ),
        (
            "DispatchQueue.main.async",
            "[A9] LoginScreen must flush keyboard overlap mutations asynchronously after becomeFirstResponder / UIKeyboardTaskQueue unwinds",
        ),
        (
            ".ignoresSafeArea(.keyboard",
            "[A2] LoginScreen topBar, foreground action stage, and inner panel ScrollView must isolate raw keyboard safe area so rising keyboards never push top buttons or jitter on responder handoff",
        ),
        (
            "IntrinsicHeightScrollLayout",
            "[A2] LoginScreen expandedPanel must wrap a single unconditional ScrollView in IntrinsicHeightScrollLayout so UITextField identity never swaps across heights or Dynamic Type",
        ),
        (
            ".scrollBounceBehavior(.basedOnSize)",
            "[A2] LoginScreen expandedPanel ScrollView must remain inert when content fits and scroll smoothly when capped by keyboard + notice height",
        ),
        (
            ".scrollDismissesKeyboard(.never)",
            "[A9] LoginScreen compact inner panel ScrollView must use `.scrollDismissesKeyboard(.never)` so taller third-party IMEs clamping card height never trigger resignFirstResponder mid-XPC-attach",
        ),
        (
            "ChogumiFormTextField(",
            "[A9] LoginScreen credential inputs must use single-instance UIKit `ChogumiFormTextField` instead of SwiftUI TextField/SecureField @FocusState pairs",
        ),
        (
            "ChogumiFormFocusGroup<",
            "[A9] LoginScreen must coordinate return-key focus progression and dismissal via non-@Observable `ChogumiFormFocusGroup`",
        ),
        (
            "loginInputWell(",
            "[A3] LoginScreen credential rows must render consistent concentric rounded input wells",
        ),
        (
            "LoginKeyboardOverlapState",
            "[A7] LoginScreen must stabilize keyboard bottom overlap via LoginKeyboardOverlapState so responder switches between email and password never bounce 27pt on AutoFill bar teardown",
        ),
        (
            "markExplicitDismiss()",
            "[A7] LoginScreen dismissKeyboard() must call keyboardOverlapState.markExplicitDismiss() so explicit keyboard dismissal releases immediately without hold delay",
        ),
        (
            "case .smoothPresent:",
            "[A7] LoginScreen applyKeyboardOverlapState must animate `.smoothPresent` so tapping an input lifts the login panel smoothly alongside the rising software keyboard",
        ),
        (
            "UIScene.willDeactivateNotification",
            "[A8] LoginScreen must resign active text responder on UIScene.willDeactivateNotification before app-switching so suspended third-party IME extensions never deadlock against SecureField System IME on foreground return",
        ),
        (
            "focusGroup.resignAll()",
            "[A8/A9] LoginScreen dismissal and scene deactivation must synchronously resign active UITextField responders via `focusGroup.resignAll()`",
        ),
        (
            "beginResponderHandoff(",
            "[A8] LoginScreen togglePasswordVisibility() must call `overlapState.beginResponderHandoff(now:)` so in-place visual mask toggles never bounce the card",
        ),
    ],
    SETTINGS_NETWORK_REL: [
        (
            "UIScene.willDeactivateNotification",
            "[A8] SettingsNetworkView (reachable from LoginScreen) must resign active text responder on UIScene.willDeactivateNotification before app-switching",
        ),
        (
            "ChogumiFormTextField(",
            "[A9] SettingsNetworkView proxy inputs must use single-instance UIKit `ChogumiFormTextField` rather than dual SecureField/TextField ZStack + @FocusState",
        ),
        (
            "ChogumiFormFocusGroup<",
            "[A9] SettingsNetworkView must manage proxy field focus via non-@Observable `ChogumiFormFocusGroup`",
        ),
    ],
    LOGIN_COVER_WALL_REL: [
        (
            "CoverWallMotionPolicy.shouldPauseDrift(",
            "[A4] LoginCoverWallView must derive pause state via CoverWallMotionPolicy.shouldPauseDrift(reducedMotion:isSceneActive:isExternallyPaused:)",
        ),
        (
            "CoverWallClock(",
            "[A4] LoginCoverWallView must use single-pass CoverWallClock initialized on frame 0 without waiting for .onAppear",
        ),
        (
            "CoverWallColumnStripView(",
            "[A9] LoginCoverWallView must isolate static poster strips into Equatable `CoverWallColumnStripView` so 120Hz TimelineView ticks never diff 54 SubjectPoster subtrees on RunLoop.main during third-party IME XPC handshakes",
        ),
        (
            ".equatable()",
            "[A9] LoginCoverWallView must attach `.equatable()` to `CoverWallColumnStripView` inside `TimelineView(.animation)`",
        ),
        (
            ".animation(nil, value: offsetY)",
            "[A4] LoginCoverWallView must scope non-animated updates strictly to `.animation(nil, value: offsetY)` so cyclic wrap-around never animates while preserving ancestor LoginScreen slide transitions",
        ),
        (
            ".clipped()",
            "[A4] LoginCoverWallView GeometryReader must apply `.clipped()` so tilted (-8 deg) overscan poster columns never protrude outside the sliding LoginScreen container edge",
        ),
        (
            ".ignoresSafeArea(.keyboard",
            "[A4] LoginCoverWallView must ignore ONLY `.keyboard` safe area inside full-bleed LoginScreen (never `.ignoresSafeArea()` / `.container`, which pins the wall to window y=0 when 0 < slideOffsetY < 62pt and snaps 186px across the top safe-area boundary)",
        ),
    ],
    EXPANDING_GLASS_REL: [
        (
            "public enum CoverWallMotionPolicy",
            "[A5] ExpandingGlassPrimitives.swift must expose pure testable CoverWallMotionPolicy",
        ),
        (
            "public struct CoverWallClock:",
            "[A5] ExpandingGlassPrimitives.swift must expose pure testable CoverWallClock",
        ),
        (
            "public struct FullScreenCoverSlideModifier: ViewModifier, Animatable",
            "[A6] ExpandingGlassPrimitives.swift must expose FullScreenCoverSlideModifier driving cohesive full-viewport LoginScreen presentation and dismissal",
        ),
        (
            ".geometryGroup()",
            "[A6] FullScreenCoverSlideModifier must isolate child TimelineView(.animation) display-list ticks behind `.geometryGroup()` before `.offset(y:)` so 120Hz drift ticks never cancel the outer container slide animation",
        ),
        (
            "loginPresentationTransition(",
            "[A6] CoverWallMotionPolicy must expose loginPresentationTransition(reducedMotion:viewportHeight:) without translucent opacity bleed",
        ),
        (
            "coverSlideOffsetY(",
            "[A6] CoverWallMotionPolicy must expose coverSlideOffsetY(progress:viewportHeight:fallbackHeight:) for deterministic full-viewport slide math",
        ),
        (
            "resolvedContainerSafeAreaInsets(",
            "[A6] CoverWallMotionPolicy must expose resolvedContainerSafeAreaInsets(fullViewportRect:safeStageRect:) for deterministic container safe-area math",
        ),
        (
            "resolvedBottomStageInset(",
            "[A6] CoverWallMotionPolicy must expose resolvedBottomStageInset(containerBottomSafeArea:effectiveKeyboardOverlap:) for full-bleed bottom stage math",
        ),
        (
            "keyboardBottomOverlap(",
            "[A9] CoverWallMotionPolicy must expose pure testable `keyboardBottomOverlap(endFrameInViewport:viewportBounds:)`",
        ),
        (
            "public struct LoginKeyboardOverlapState:",
            "[A7] ExpandingGlassPrimitives.swift must expose pure testable LoginKeyboardOverlapState absorbing transient responder-handoff AutoFill height drops",
        ),
        (
            "case smoothPresent",
            "[A7] LoginKeyboardOverlapTransition must expose `.smoothPresent` for smooth initial keyboard presentation from rest",
        ),
        (
            "resetForSceneDeactivation(",
            "[A8] LoginKeyboardOverlapState must expose `resetForSceneDeactivation()` clearing active overlap and pending settle timers when leaving foreground active state",
        ),
        (
            "beginResponderHandoff(",
            "[A8] LoginKeyboardOverlapState must expose `beginResponderHandoff(now:)` holding overlap across in-place secure-entry toggles",
        ),
        (
            "public struct IntrinsicHeightScrollLayout: Layout",
            "[A5] ExpandingGlassPrimitives.swift must expose IntrinsicHeightScrollLayout for stable-identity bounded form scrolling",
        ),
        (
            "isPrimarySurfaceInteractive(isExpanded:",
            "[A5] PrimaryGlassSurfaceView must disable interactive Liquid Glass bounce when expanded into a form panel",
        ),
        (
            "resolvedGlassMergeSpacing(",
            "[A5] ExpandingGlassActionCluster must keep GlassEffectContainer merge spacing strictly below HStack item spacing",
        ),
        (
            "GlassEffectContainer(spacing: resolvedMergeSpacing)",
            "[A5] ExpandingGlassActionCluster must bind GlassEffectContainer(spacing:) to resolvedMergeSpacing rather than raw HStack spacing",
        ),
    ],
    FORM_TEXT_FIELD_REL: [
        (
            "public struct ChogumiFormFieldConfiguration:",
            "[A9] ChogumiFormTextField.swift must expose pure testable `ChogumiFormFieldConfiguration`",
        ),
        (
            "public enum ChogumiMaskedTextBuffer",
            "[A9] ChogumiFormTextField.swift must expose pure cross-platform `ChogumiMaskedTextBuffer` for in-app visual password masking without UIKit `isSecureTextEntry = true`",
        ),
        (
            "masksTextVisually",
            "[A9] ChogumiFormFieldConfiguration must express hidden password/token presentation via `masksTextVisually` instead of native `isSecureTextEntry`",
        ),
        (
            "public final class ChogumiFormFocusGroup<",
            "[A9] ChogumiFormTextField.swift must expose non-@Observable `ChogumiFormFocusGroup`",
        ),
        (
            "public struct ChogumiFormTextField<",
            "[A9] ChogumiFormTextField.swift must expose single-instance UIKit `ChogumiFormTextField`",
        ),
        (
            "markedTextRange == nil",
            "[A9] ChogumiFormTextField must guard `markedTextRange == nil` so active third-party Chinese IME pre-edit composition buffers are never overwritten mid-stroke",
        ),
        (
            "textField.unmarkText()",
            "[A9] ChogumiFormTextField must commit active `markedTextRange` via `unmarkText()` before toggling visual masking so provisional IME input is never lost",
        ),
        (
            "ChogumiFormTextSyncPolicy.resolveDownwardSync(",
            "[A9] ChogumiFormTextField must guard post-`unmarkText()` downward sync via `ChogumiFormTextSyncPolicy` so stale pre-flush Binding values do not overwrite committed composition text",
        ),
        (
            "func applyVisualMasking(",
            "[A9] ChogumiPassthroughTextField must toggle in-app visual masking on a single UITextField without touching `isSecureTextEntry = true` or swapping responders",
        ),
        (
            "textField.isSecureTextEntry = false",
            "[A9] ChogumiFormTextField must explicitly keep `textField.isSecureTextEntry = false` permanently so UIKit never enters the iOS 27+ `App->InputUI->kbd` secure candidate / AutoFill flow",
        ),
        (
            "override public func canPerformAction(",
            "[A9] ChogumiPassthroughTextField must override `canPerformAction(_:withSender:)` to block copy/cut/share/lookup/writing-tools while visually masked",
        ),
        (
            "ChogumiFormTextFieldLayout.resolvedSize(",
            "[A9] ChogumiFormTextField.sizeThatFits must sanitize infinite/non-finite vertical proposals via ChogumiFormTextFieldLayout.resolvedSize",
        ),
        (
            "scheduleDeferredInputViewReload(",
            "[A9] ChogumiFormTextField must defer `reloadInputViews()` off `updateUIView` layout passes via `scheduleDeferredInputViewReload`",
        ),
        (
            "suppressesPasswordAutoFill",
            "[A9] ChogumiFormFieldConfiguration must expose `suppressesPasswordAutoFill` to opt credential and masked fields out of iOS Password AutoFill heuristics on iOS 27.2+",
        ),
        (
            ".oneTimeCode",
            "[A9] ChogumiFormTextField must resolve `suppressesPasswordAutoFill` fields to `UITextContentType.oneTimeCode` so iOS 27.2+ Password AutoFill heuristics (`kb-autofill-key`) do not attach and freeze credential inputs",
        ),
    ],
}

FORBIDDEN_PATTERNS_BY_FILE: dict[str, list[tuple[re.Pattern[str], str]]] = {
    LAUNCH_FLOW_REL: [
        (
            re.compile(r"\.move\s*\(\s*edge\s*:\s*\.bottom\s*\)\s*\.combined\s*\(\s*with\s*:\s*\.opacity\s*\)"),
            "[A6] LaunchFlowCoordinatorView must not combine `.move(edge: .bottom)` with `.opacity` on uncomposited LoginScreen (causes ghost bleed and safe-area height shortfall)",
        ),
    ],
    LOGIN_SCREEN_REL: [
        (
            re.compile(r"isPaused\s*:\s*[^,)\n]*\b(?:isPanelExpanded|isSubmitting|isMoreMenuExpanded|focusedField)\b"),
            "[A1] LoginScreen must never pause LoginCoverWallView when opening the login panel, focusing inputs, or submitting credentials",
        ),
        (
            re.compile(r"\bisDefocused\s*:"),
            "[A1] LoginScreen must not defocus/blur out LoginCoverWallView when opening the login panel",
        ),
        (
            re.compile(r"if\s+dynamicTypeSize\.isAccessibilitySize\s*\{"),
            "[A2] LoginScreen expandedPanel must not conditionally wrap ScrollView by dynamicTypeSize (swapping branches destroys UITextField focus)",
        ),
        (
            re.compile(r"\.ignoresSafeArea\s*\(\s*(?:\)|\.all\b|\.container\b)"),
            "[A6] LoginScreen sits inside an already full-bleed `.ignoresSafeArea(.container)` host and slides via `.offset(y:)`; subviews inside LoginScreen must only ignore `.keyboard` (never `.ignoresSafeArea()` or `.container`, which pins children to window y=0 when 0 < offsetY < topSafeArea and causes a 62pt mid-slide snap)",
        ),
        (
            re.compile(r"\.scrollDismissesKeyboard\s*\(\s*\.(?:interactively|immediately)\s*\)"),
            "[A8/A9] LoginScreen compact inner panel ScrollView must use `.scrollDismissesKeyboard(.never)` (never `.interactively` or `.immediately`, which races against becomeFirstResponder when taller third-party IMEs clamp panel height)",
        ),
        (
            re.compile(r"\bSecureField\s*\(|\bTextField\s*\(|@FocusState\b|\.focused\s*\("),
            "[A9] LoginScreen must use single-instance UIKit `ChogumiFormTextField` + `ChogumiFormFocusGroup` rather than SwiftUI `TextField` / `SecureField` / `@FocusState` (eliminates dual-field responder & third-party IME XPC deadlocks)",
        ),
        (
            re.compile(r"\.asciiCapable\b"),
            "[A9] LoginScreen must never use `.asciiCapable` (triggers WeChat / third-party Chinese IME XPC mode-switch deadlock when transitioning out of `isSecureTextEntry`)",
        ),
        (
            re.compile(r"\.onGeometryChange\s*\("),
            "[A9] LoginScreen must not attach synchronous `.onGeometryChange` layout probes (read keyboard frame via async-coalesced `UIResponder.keyboardWillChangeFrameNotification` instead)",
        ),
        (
            re.compile(r"\btextContentType\s*(?::|=|\()\s*\.(?:emailAddress|username|password|newPassword)\b"),
            "[A9] LoginScreen must not pass credential `textContentType` (`.emailAddress` / `.username` / `.password` / `.newPassword`); rely on `ChogumiFormFieldConfiguration.resolve(...)` to suppress iOS 27.2+ Password AutoFill heuristics via `.oneTimeCode`",
        ),
        (
            re.compile(r"\bisSecureTextEntry[ \t]*=(?![ \t]*false\b)"),
            "[A9] LoginScreen must never enable UIKit `isSecureTextEntry = true` (use `ChogumiFormTextField` visual masking to prevent iOS 27+ secure candidate flow deadlocks)",
        ),
    ],
    SETTINGS_NETWORK_REL: [
        (
            re.compile(r"\bSecureField\s*\(|\bTextField\s*\(|@FocusState\b|\.focused\s*\("),
            "[A9] SettingsNetworkView must use single-instance UIKit `ChogumiFormTextField` + `ChogumiFormFocusGroup` rather than SwiftUI `TextField` / `SecureField` / `@FocusState`",
        ),
        (
            re.compile(r"\.asciiCapable\b"),
            "[A9] SettingsNetworkView must never use `.asciiCapable`",
        ),
        (
            re.compile(r"\btextContentType\s*(?::|=|\()\s*\.(?:emailAddress|username|password|newPassword)\b"),
            "[A9] SettingsNetworkView must not pass credential `textContentType` (`.emailAddress` / `.username` / `.password` / `.newPassword`); rely on `ChogumiFormFieldConfiguration.resolve(...)` to suppress iOS 27.2+ Password AutoFill heuristics via `.oneTimeCode`",
        ),
        (
            re.compile(r"\bisSecureTextEntry[ \t]*=(?![ \t]*false\b)"),
            "[A9] SettingsNetworkView must never enable UIKit `isSecureTextEntry = true` (use `ChogumiFormTextField` visual masking)",
        ),
    ],
    FORM_TEXT_FIELD_REL: [
        (
            re.compile(r"\.asciiCapable\b"),
            "[A9] ChogumiFormTextField must never set `.asciiCapable` (causes third-party Chinese IME XPC deadlocks after secure entry)",
        ),
        (
            re.compile(r"@Observable\b|ObservableObject\b"),
            "[A9] ChogumiFormFocusGroup must stay non-observable so responder transitions never synchronously invalidate parent SwiftUI view bodies mid-XPC-handshake",
        ),
        (
            re.compile(r"\bUITextInputMode\s*\.\s*activeInputModes\b"),
            "[A9] ChogumiFormTextField must never query `UITextInputMode.activeInputModes` (causes re-entrant UIKeyboardInputModeController stalls, cross-IME XPC deadlocks on iOS 27+, and undeclared ActiveKeyboards Required Reason API usage)",
        ),
        (
            re.compile(r"\boverride\b[^\n{]*\bvar\s+textInputMode\b"),
            "[A9] ChogumiPassthroughTextField must never override `UIResponder.textInputMode` to force cross-IME mode switches mid-becomeFirstResponder",
        ),
        (
            re.compile(r"\btextContentType\s*(?::|=|\()\s*\.(?:emailAddress|username|password|newPassword)\b"),
            "[A9] ChogumiFormTextField must never hardcode credential `textContentType` (`.emailAddress` / `.username` / `.password` / `.newPassword`)",
        ),
        (
            re.compile(r"\bisSecureTextEntry[ \t]*=(?![ \t]*false\b)"),
            "[A9] ChogumiFormTextField must never enable UIKit `isSecureTextEntry = true` or bind it dynamically (triggers iOS 27.3+ `App->InputUI->kbd` secure candidate flow deadlock even with `.oneTimeCode`; keep `isSecureTextEntry = false` and mask visually via `ChogumiMaskedTextBuffer`)",
        ),
        (
            re.compile(r"\bfunc\s+applySecureTextEntry\b"),
            "[A9] ChogumiPassthroughTextField must use `applyVisualMasking` rather than toggling native `isSecureTextEntry`",
        ),
    ],
    LOGIN_COVER_WALL_REL: [
        (
            re.compile(r"\.ignoresSafeArea\s*\(\s*(?:\)|\.all\b|\.container\b)"),
            "[A6] LoginCoverWallView slides inside `.offset(y:)` and must only ignore `.keyboard` (never `.ignoresSafeArea()` or `.container`, which causes IgnoresSafeAreaLayout to pin the poster wall to window y=0 when 0 < offsetY < topSafeArea and snap 62pt across the boundary)",
        ),
        (
            re.compile(r"\.progressiveDefocus\s*\("),
            "[A4] LoginCoverWallView must not apply full-screen .progressiveDefocus (which smears out tiles and scales full-screen edges to 0.96)",
        ),
        (
            re.compile(r"minimumInterval\s*:\s*1\.0\s*/\s*60\.0"),
            "[A4] LoginCoverWallView TimelineView(.animation) must run at native display refresh rate (120Hz ProMotion) without a 60fps throttle",
        ),
        (
            re.compile(r"\.onChange\s*\(\s*of\s*:\s*context\.date\b"),
            "[A4] LoginCoverWallView must never mutate @State from TimelineView context.date",
        ),
        (
            re.compile(r"\.disablesAnimations\s*=\s*true"),
            "[A4] LoginCoverWallView must NEVER set `transaction.disablesAnimations = true` (which strips ancestor LoginScreen slide transitions off the poster wall, causing instant frame-0 poster pop and top-down ghost box dismissal); use `.animation(nil, value: offsetY)` on each column instead",
        ),
    ],
    EXPANDING_GLASS_REL: [
        (
            re.compile(r"GlassEffectContainer\s*\(\s*spacing\s*:\s*glassSpacing\s*\)"),
            "[A5] GlassEffectContainer(spacing:) must not equal HStack glassSpacing (causes SDF bridge twitching on adjacent taps)",
        ),
        (
            re.compile(r"\.glassEffect\(\s*\.regular\.interactive\(\s*\)\s*,\s*in\s*:\s*menuShape\s*\)"),
            "[A5] SecondaryExpandedMenuView multi-row container must use non-interactive `.glassEffect(.regular, in: menuShape)`",
        ),
        (
            re.compile(r"\.regular(?:\.tint\([^)]*\))?\.interactive\(\s*\)"),
            "[A5] PrimaryGlassSurfaceView must not apply unconditional `.interactive()` when expanded into a multi-field form panel; pass `interactive(isInteractive)` outside single-button triggers",
        ),
    ],
}

SINGLE_BUTTON_INTERACTIVE_OK_BLOCKS = (
    "SecondaryTriggerSlotView",
    "ExpandingGlassCancelButton",
)

SECONDARY_MENU_LAYOUT_RE = re.compile(
    r"\bstruct\s+ExpandingGlassActionCluster\b[^\{]*\{.*?\bvar\s+body:\s*some\s+View\s*\{\s*"
    r"GlassEffectContainer\(spacing:\s*resolvedMergeSpacing\)\s*\{\s*"
    r"VStack\(alignment:\s*\.leading,\s*spacing:\s*glassSpacing\)\s*\{\s*"
    r"if\s+[^{}]*\{\s*SecondaryExpandedMenuView\(.*?\}\s*"
    r"HStack\(alignment:\s*\.bottom,\s*spacing:\s*glassSpacing\)",
    re.DOTALL,
)


def _mask_allowed_single_button_blocks(code: str) -> str:
    """Allow `.regular.interactive()` inside single-button trigger/cancel structs while checking multi-control containers."""
    chars = list(code)
    for struct_name in SINGLE_BUTTON_INTERACTIVE_OK_BLOCKS:
        pattern = re.compile(rf"\bstruct\s+{re.escape(struct_name)}\b[^{{]*\{{")
        for match in pattern.finditer(code):
            open_idx = match.end() - 1
            depth = 0
            for idx in range(open_idx, len(code)):
                if code[idx] == "{":
                    depth += 1
                elif code[idx] == "}":
                    depth -= 1
                    if depth == 0:
                        for blank_idx in range(open_idx, idx + 1):
                            if chars[blank_idx] != "\n":
                                chars[blank_idx] = " "
                        break
    return "".join(chars)


def _check_launch_flow_login_modifier_order(rel: str, prod_code: str) -> list[str]:
    """Ensure `if isLoginPresented { LoginScreen(...) }` is wrapped inside an outer `ZStack { ... }.ignoresSafeArea(.all)` so `_TransitionTraitKey` runs in full viewport AND `.keyboard` safe-area updates never thrash LoginScreen layout."""
    violations: list[str] = []
    cond_pattern = re.compile(
        r"\bZStack\s*\{[^{}]*\bif\s+isLoginPresented\s*\{[^{}]*\bLoginScreen\s*\(",
        re.DOTALL,
    )
    cond_match = cond_pattern.search(prod_code)
    if cond_match is None:
        violations.append(
            f"{rel}: `if isLoginPresented {{ LoginScreen(...) }}` must be enclosed inside a dedicated outer `ZStack {{ ... }}.ignoresSafeArea(.all)` so `_TransitionTraitKey` mounts `FullScreenCoverSlideModifier` inside the already-expanded full-viewport container ([A6/A9])"
        )
        return violations

    # Find matching closing brace of that ZStack
    open_brace_idx = prod_code.find("{", cond_match.start())
    depth = 0
    close_brace_idx = -1
    for idx in range(open_brace_idx, len(prod_code)):
        if prod_code[idx] == "{":
            depth += 1
        elif prod_code[idx] == "}":
            depth -= 1
            if depth == 0:
                close_brace_idx = idx
                break

    if close_brace_idx == -1:
        violations.append(f"{rel}: unbalanced braces around `LoginScreen` host `ZStack` ([A6])")
        return violations

    zstack_body = prod_code[open_brace_idx : close_brace_idx + 1]
    if ".transition(loginTransition)" not in zstack_body.replace(" ", ""):
        violations.append(
            f"{rel}: `LoginScreen` inside `if isLoginPresented` must attach `.transition(loginTransition)` ([A6])"
        )
    if re.search(r"\.ignoresSafeArea\s*\(", zstack_body) is not None:
        line_no = prod_code.count("\n", 0, open_brace_idx) + 1
        violations.append(
            f"{rel}:{line_no}: `.ignoresSafeArea(.all)` must sit OUTSIDE the `ZStack` enclosing `if isLoginPresented` (placing it inside `if isLoginPresented` still lets SwiftUI's `if`-branch transition wrap `FullScreenCoverSlideModifier` outside `.ignoresSafeArea`) ([A6])"
        )

    after_zstack = prod_code[close_brace_idx + 1 : close_brace_idx + 240]
    if re.search(r"\.ignoresSafeArea\s*\(\s*\.container\s*\)", after_zstack) is not None:
        line_no = prod_code.count("\n", 0, close_brace_idx) + 1
        violations.append(
            f"{rel}:{line_no}: `LoginScreen` host `ZStack` must use `.ignoresSafeArea(.all)` rather than `.ignoresSafeArea(.container)` so `.keyboard` safe-area invalidations never thrash `LoginScreen` during third-party IME XPC handshakes ([A9])"
        )
    if re.search(r"\.ignoresSafeArea\s*\(\s*\.all\s*\)", after_zstack) is None:
        line_no = prod_code.count("\n", 0, close_brace_idx) + 1
        violations.append(
            f"{rel}:{line_no}: `ZStack` enclosing `if isLoginPresented` must attach `.ignoresSafeArea(.all)` immediately outside its closing brace ([A6/A9])"
        )
    return violations


def check_file_content(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_code = mask_swift(strip_debug_blocks(text), keep_strings=True)

    for token, reason in REQUIRED_TOKENS_BY_FILE.get(rel, []):
        if token not in prod_code:
            violations.append(f"{rel}: missing required `{token}` ({reason})")

    if rel == LAUNCH_FLOW_REL:
        violations.extend(_check_launch_flow_login_modifier_order(rel, prod_code))
    if rel == EXPANDING_GLASS_REL and not SECONDARY_MENU_LAYOUT_RE.search(prod_code):
        violations.append(f"{rel}: [A10] The secondary menu must occupy its own row above the login action row")

    scan_code = (
        _mask_allowed_single_button_blocks(prod_code)
        if rel == EXPANDING_GLASS_REL
        else prod_code
    )
    for pattern, reason in FORBIDDEN_PATTERNS_BY_FILE.get(rel, []):
        for match in pattern.finditer(scan_code):
            line_no = scan_code.count("\n", 0, match.start()) + 1
            violations.append(f"{rel}:{line_no}: forbidden pattern `{pattern.pattern}` ({reason})")

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []
    tracked = sorted(set(REQUIRED_TOKENS_BY_FILE) | set(FORBIDDEN_PATTERNS_BY_FILE))
    for rel in tracked:
        path = repo_root / rel
        if not path.exists():
            violations.append(f"{rel}: required auth contract file is missing")
            continue
        violations.extend(check_file_content(rel, path.read_text(encoding="utf-8")))
    return violations


def main() -> int:
    return format_violations("auth_suite", run())


if __name__ == "__main__":
    sys.exit(main())
