"""Unit tests for tools.guards.check_netroute (NR1 through NR10)."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from tools.guards import check_netroute
from tools.guards.sources import REPO_ROOT


def _write(root: Path, rel: str, content: str) -> Path:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")
    return path


class CheckNetRouteTests(unittest.TestCase):
    def test_nr1_widgetkit_isolation_pbxproj_and_sources(self) -> None:
        compliant_pbx = """
        /* Begin PBXFrameworksBuildPhase section */
        \t\tFW1 /* Frameworks */ = {
        \t\t\tisa = PBXFrameworksBuildPhase;
        \t\t\tfiles = (
        \t\t\t\tF1 /* ChogumiModel in Frameworks */,
        \t\t\t\tF2 /* ChogumiUI in Frameworks */,
        \t\t\t);
        \t\t};
        /* End PBXFrameworksBuildPhase section */
        /* Begin PBXNativeTarget section */
        \t\tWT1 /* ChogumiWidgetsExtension */ = {
        \t\t\tisa = PBXNativeTarget;
        \t\t\tbuildConfigurationList = CL1 /* Build configuration list */;
        \t\t\tbuildPhases = (
        \t\t\t\tFW1 /* Frameworks */,
        \t\t\t);
        \t\t\tpackageProductDependencies = (
        \t\t\t\tP1 /* ChogumiModel */,
        \t\t\t\tP2 /* ChogumiUI */,
        \t\t\t);
        \t\t};
        /* End PBXNativeTarget section */
        /* Begin XCBuildConfiguration section */
        \t\tBC1 /* Debug */ = {
        \t\t\tisa = XCBuildConfiguration;
        \t\t\tbuildSettings = {
        \t\t\t\tPRODUCT_NAME = ChogumiWidgetsExtension;
        \t\t\t};
        \t\t};
        /* End XCBuildConfiguration section */
        /* Begin XCConfigurationList section */
        \t\tCL1 /* Build configuration list */ = {
        \t\t\tisa = XCConfigurationList;
        \t\t\tbuildConfigurations = (
        \t\t\t\tBC1 /* Debug */,
        \t\t\t);
        \t\t};
        /* End XCConfigurationList section */
        /* Begin PBXFileSystemSynchronizedBuildFileExceptionSet section */
        \t\tEX1 = {
        \t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;
        \t\t\tmembershipExceptions = (
        \t\t\t\tWidgets/Shared/MarkEpisodeWatchedIntent.swift,
        \t\t\t);
        \t\t\ttarget = WT1 /* ChogumiWidgetsExtension */;
        \t\t};
        /* End PBXFileSystemSynchronizedBuildFileExceptionSet section */
        """

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, check_netroute.PBXPROJ_REL, compliant_pbx)
            _write(
                root,
                "ChogumiWidgets/ToWatchWidget.swift",
                "// Comment mentioning ChogumiNetRoute and ChogumiECHCore is ignored\n"
                "import ChogumiModel\nimport ChogumiUI\n",
            )
            self.assertEqual(check_netroute.check_widgetkit_isolation(root), [])

            # Injecting ChogumiNetRoute into widget native target dependencies must fail.
            _write(
                root,
                check_netroute.PBXPROJ_REL,
                compliant_pbx.replace("P2 /* ChogumiUI */,", "P2 /* ChogumiUI */,\n\t\t\t\tP3 /* ChogumiNetRoute */,"),
            )
            violations = check_netroute.check_widgetkit_isolation(root)
            self.assertTrue(any("PBXNativeTarget" in v and "ChogumiNetRoute" in v for v in violations))

            # Injecting ChogumiECHCore into widget Frameworks build phase must fail.
            _write(
                root,
                check_netroute.PBXPROJ_REL,
                compliant_pbx.replace("F2 /* ChogumiUI in Frameworks */,", "F2 /* ChogumiUI in Frameworks */,\n\t\t\t\tF3 /* ChogumiECHCore in Frameworks */,"),
            )
            violations = check_netroute.check_widgetkit_isolation(root)
            self.assertTrue(any("Frameworks build phase" in v and "ChogumiECHCore" in v for v in violations))

            # Adding NetRoute file to widget synchronized exception set must fail.
            _write(
                root,
                check_netroute.PBXPROJ_REL,
                compliant_pbx.replace("Widgets/Shared/MarkEpisodeWatchedIntent.swift,", "Features/Settings/SettingsNetworkView.swift,"),
            )
            violations = check_netroute.check_widgetkit_isolation(root)
            self.assertTrue(any("synchronized exception set" in v for v in violations))

            # Importing ChogumiNetRoute or ChogumiECHCore in ChogumiWidgets/*.swift must fail.
            _write(root, check_netroute.PBXPROJ_REL, compliant_pbx)
            _write(
                root,
                "ChogumiWidgets/BadWidget.swift",
                "import ChogumiNetRoute\nimport ChogumiECHCore\n",
            )
            violations = check_netroute.check_widgetkit_isolation(root)
            self.assertEqual(len(violations), 2)

    def test_nr2_one_way_decoupling_kit_and_app_features(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, check_netroute.KIT_PACKAGE_REL, 'let name = "ChogumiKit"\n')
            _write(root, "Packages/ChogumiKit/Sources/ChogumiNetwork/HTTPTransport.swift", "import Foundation\n")
            _write(root, "Packages/ChogumiKit/Tests/ChogumiNetworkTests/SampleTests.swift", "import XCTest\n")
            _write(root, "Chogumi/App/AppContainer.swift", "import ChogumiNetRoute\n")
            _write(root, "Chogumi/Navigation/AppRouter.swift", "import ChogumiNetRoute\n")
            _write(root, "Chogumi/Features/Settings/SettingsNetworkView.swift", "import ChogumiNetRoute\n")
            _write(root, "Chogumi/Features/Auth/LoginScreen.swift", "import ChogumiNetRoute\n")
            _write(root, "Chogumi/Features/Today/TodayScreen.swift", "import ChogumiUI\n")
            self.assertEqual(check_netroute.check_one_way_decoupling(root), [])

            # ChogumiKit manifest referencing ChogumiNetRoute must fail.
            _write(root, check_netroute.KIT_PACKAGE_REL, 'let dep = "../ChogumiNetRoute"\n')
            violations = check_netroute.check_one_way_decoupling(root)
            self.assertTrue(any("ChogumiKit" in v and "ChogumiNetRoute" in v for v in violations))
            _write(root, check_netroute.KIT_PACKAGE_REL, 'let name = "ChogumiKit"\n')

            # ChogumiKit source importing ChogumiNetRoute must fail.
            _write(
                root,
                "Packages/ChogumiKit/Sources/ChogumiData/BadRepo.swift",
                "import ChogumiNetRoute\n",
            )
            violations = check_netroute.check_one_way_decoupling(root)
            self.assertTrue(any("BadRepo.swift" in v and "one-way decoupling" in v for v in violations))
            (root / "Packages/ChogumiKit/Sources/ChogumiData/BadRepo.swift").unlink()

            # Forbidden feature module importing ChogumiNetRoute must fail.
            _write(
                root,
                "Chogumi/Features/Progress/ProgressScreen.swift",
                "import ChogumiNetRoute\n",
            )
            violations = check_netroute.check_one_way_decoupling(root)
            self.assertTrue(any("ProgressScreen.swift" in v and "allowed boundary" in v for v in violations))
            (root / "Chogumi/Features/Progress/ProgressScreen.swift").unlink()

            # Even allowed boundary directory must never import ChogumiECHCore directly.
            _write(root, "Chogumi/App/AppContainer.swift", "import ChogumiNetRoute\nimport ChogumiECHCore\n")
            violations = check_netroute.check_one_way_decoupling(root)
            self.assertTrue(any("AppContainer.swift" in v and "ChogumiECHCore" in v for v in violations))

    def test_nr3_fail_closed_native_proxy_and_no_urlsession_shared(self) -> None:
        compliant_builder = """
        import Network
        public enum ProxyConfigurationBuilder {
            public static func makeConfiguration() -> ProxyConfiguration {
                // Comment mentioning allowFailover = true and URLSession.shared is safe
                var configuration = ProxyConfiguration(socksv5Proxy: .hostPort(host: "127.0.0.1", port: 1080))
                configuration.allowFailover = false
                return configuration
            }
        }
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, check_netroute.PROXY_BUILDER_REL, compliant_builder)
            self.assertEqual(check_netroute.check_fail_closed_native_proxy(root), [])

            # Setting allowFailover = true must fail.
            _write(
                root,
                check_netroute.PROXY_BUILDER_REL,
                compliant_builder.replace("configuration.allowFailover = false", "configuration.allowFailover = true"),
            )
            violations = check_netroute.check_fail_closed_native_proxy(root)
            self.assertTrue(any("fail-closed" in v for v in violations))
            self.assertTrue(any("explicitly lock `.allowFailover = false`" in v for v in violations))

            # Dynamic and multiline allowFailover assignments must fail.
            _write(
                root,
                check_netroute.PROXY_BUILDER_REL,
                compliant_builder
                + "\nfunc bad(_ cfg: inout ProxyConfiguration, _ f: Bool) {\n"
                + "    cfg.allowFailover = f\n"
                + "    cfg.allowFailover =\n        true\n"
                + "}\n",
            )
            violations = check_netroute.check_fail_closed_native_proxy(root)
            self.assertEqual(len([v for v in violations if "fail-closed" in v]), 2)

            # Using URLSession.shared must fail.
            _write(root, check_netroute.PROXY_BUILDER_REL, compliant_builder)
            _write(
                root,
                "Packages/ChogumiNetRoute/Sources/ChogumiNetRoute/BadTransport.swift",
                "import Foundation\nlet s = URLSession.shared\n",
            )
            violations = check_netroute.check_fail_closed_native_proxy(root)
            self.assertTrue(any("URLSession.shared" in v for v in violations))

    def test_nr4_keychain_only_proxy_secrets(self) -> None:
        compliant_storage = """
        import Foundation
        import Security

        public struct NetRoutePersistedConfig: Codable {
            public var mode: RouteMode
            public var confirmedProxy: ProxyConfig?
            public var draftNonSecret: ProxyDraftNonSecret?
            public var cachedECHConfigBase64: String?
        }

        public final class FileNetRouteConfigStore {
            func save(_ config: NetRoutePersistedConfig) {}
        }

        public final class KeychainProxyCredentialStore {
            func save() {
                let attrs: [String: Any] = [
                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                ]
                _ = attrs
            }
        }
        """
        compliant_models = """
        public struct ProxyConfig: Codable {
            public let kind: String
            public let host: String
            public let port: Int
            public let authEnabled: Bool
        }
        public struct ProxyDraftNonSecret: Codable {
            public var kind: String
            public var host: String
            public var portText: String
            public var authEnabled: Bool
        }
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, check_netroute.NETROUTE_STORAGE_REL, compliant_storage)
            _write(root, check_netroute.NETROUTE_MODELS_REL, compliant_models)
            self.assertEqual(check_netroute.check_keychain_only_proxy_secrets(root), [])

            # UserDefaults usage must fail.
            _write(
                root,
                "Packages/ChogumiNetRoute/Sources/ChogumiNetRoute/BadDefaults.swift",
                "let d = UserDefaults.standard\n",
            )
            violations = check_netroute.check_keychain_only_proxy_secrets(root)
            self.assertTrue(any("UserDefaults" in v for v in violations))
            (root / "Packages/ChogumiNetRoute/Sources/ChogumiNetRoute/BadDefaults.swift").unlink()

            # Persisting password in NetRoutePersistedConfig must fail.
            _write(
                root,
                check_netroute.NETROUTE_STORAGE_REL,
                compliant_storage.replace(
                    "public var cachedECHConfigBase64: String?",
                    "public var cachedECHConfigBase64: String?\n    public var proxyPassword: String?",
                ),
            )
            violations = check_netroute.check_keychain_only_proxy_secrets(root)
            self.assertTrue(any("NetRoutePersistedConfig" in v and "Password" in v for v in violations))

            # Persisting username in ProxyConfig must fail.
            _write(root, check_netroute.NETROUTE_STORAGE_REL, compliant_storage)
            _write(
                root,
                check_netroute.NETROUTE_MODELS_REL,
                compliant_models.replace("public let authEnabled: Bool", "public let authEnabled: Bool\n    public let username: String?"),
            )
            violations = check_netroute.check_keychain_only_proxy_secrets(root)
            self.assertTrue(any("ProxyConfig" in v and "username" in v for v in violations))
            _write(root, check_netroute.NETROUTE_MODELS_REL, compliant_models)

            # Non-ThisDeviceOnly Keychain accessibility must fail.
            _write(
                root,
                check_netroute.NETROUTE_STORAGE_REL,
                compliant_storage.replace(
                    "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly",
                    "kSecAttrAccessibleAfterFirstUnlock",
                ),
            )
            violations = check_netroute.check_keychain_only_proxy_secrets(root)
            self.assertTrue(any("ThisDeviceOnly" in v for v in violations))

            # Plaintext file fallback inside KeychainProxyCredentialStore must fail.
            _write(
                root,
                check_netroute.NETROUTE_STORAGE_REL,
                compliant_storage.replace(
                    "_ = attrs",
                    "_ = attrs\n        if status == errSecMissingEntitlement { try? Data().write(to: fallbackURL) }",
                ),
            )
            violations = check_netroute.check_keychain_only_proxy_secrets(root)
            self.assertTrue(any("plaintext file fallback" in v for v in violations))

    def test_nr5_zero_mirror_ui_and_dead_code_in_v1(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, check_netroute.SETTINGS_NETWORK_VIEW_REL, 'struct SettingsNetworkView { let title = "网络" }\n')
            _write(
                root,
                check_netroute.NETROUTE_MODELS_REL,
                "public enum RouteMode { case system; case direct; case proxy }\n",
            )
            self.assertEqual(check_netroute.check_zero_mirror_v1(root), [])

            _write(
                root,
                check_netroute.SETTINGS_NETWORK_VIEW_REL,
                'struct SettingsNetworkView { let label = "镜像站" }\n',
            )
            _write(
                root,
                check_netroute.NETROUTE_MODELS_REL,
                "public enum RouteMode { case system; case mirror }\nlet mirrorRootDomain = \"example.com\"\n",
            )
            violations = check_netroute.check_zero_mirror_v1(root)
            joined = "\n".join(violations)
            self.assertIn("镜像", joined)
            self.assertIn("case mirror", joined)
            self.assertIn("mirrorRootDomain", joined)

    def test_nr6_go_ech_core_host_scope_and_fail_closed(self) -> None:
        compliant_engine = """
        package ech
        func AllowedHost(host string) bool {
            if host == "bgm.tv" { return true }
            return strings.HasSuffix(host, ".bgm.tv")
        }
        func ValidateURL(rawURL string) (string, int, string) {
            if !strings.EqualFold(u.Scheme, "https") { return "", 2, "" }
            if !AllowedHost(host) { return "", 2, "" }
            return rawURL, 0, ""
        }
        func (e *Engine) RoundTrip(r Request) Response {
            _, code, _ := ValidateURL(r.URL)
            _ = code
            return Response{}
        }
        """
        compliant_edges = """
        package ech
        // InsecureSkipVerify: true in a comment must be ignored
        func (u *upstream) handshake(ctx context.Context, host, addr string) (net.Conn, error) {
            tc := tls.Client(raw, &tls.Config{
                ServerName: host,
                EncryptedClientHelloConfigList: *u.ech.Load(),
                MinVersion: tls.VersionTLS13,
                InsecureSkipVerify: false,
            })
            return tc, nil
        }
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, check_netroute.GO_ECH_ENGINE_REL, compliant_engine)
            _write(root, check_netroute.GO_ECH_EDGES_REL, compliant_edges)
            # Test file with InsecureSkipVerify: true must be permitted.
            _write(
                root,
                "Packages/ChogumiNetRoute/go/ech/engine_test.go",
                "package ech\nvar testTLS = &tls.Config{InsecureSkipVerify: true}\n",
            )
            self.assertEqual(check_netroute.check_go_ech_core(root), [])

            # Removing EncryptedClientHelloConfigList must fail.
            _write(
                root,
                check_netroute.GO_ECH_EDGES_REL,
                compliant_edges.replace("EncryptedClientHelloConfigList: *u.ech.Load(),", ""),
            )
            violations = check_netroute.check_go_ech_core(root)
            self.assertTrue(any("EncryptedClientHelloConfigList" in v for v in violations))

            # Adding InsecureSkipVerify: true in production Go file must fail.
            _write(
                root,
                check_netroute.GO_ECH_EDGES_REL,
                compliant_edges.replace(
                    "MinVersion: tls.VersionTLS13,",
                    "MinVersion: tls.VersionTLS13,\n                InsecureSkipVerify: true,",
                ),
            )
            violations = check_netroute.check_go_ech_core(root)
            self.assertTrue(any("InsecureSkipVerify" in v for v in violations))

            # Dropping ValidateURL call from RoundTrip must fail.
            _write(root, check_netroute.GO_ECH_EDGES_REL, compliant_edges)
            _write(
                root,
                check_netroute.GO_ECH_ENGINE_REL,
                compliant_engine.replace("_, code, _ := ValidateURL(r.URL)", "code := 0"),
            )
            violations = check_netroute.check_go_ech_core(root)
            self.assertTrue(any("ValidateURL" in v and "RoundTrip" in v for v in violations))

    def test_nr7_local_network_permission_and_build_channel_gating(self) -> None:
        compliant_plist = (
            '<?xml version="1.0" encoding="UTF-8"?>\n'
            '<plist version="1.0"><dict>'
            "<key>NSLocalNetworkUsageDescription</key>"
            "<string>用于连接局域网代理。</string>"
            "</dict></plist>\n"
        )
        compliant_package = """
        let channel = ProcessInfo.processInfo.environment["CHOGUMI_NETWORK_CHANNEL"]
        let includeECHCoreBinary = channel == "full"
        let channelSettings: [SwiftSetting] = [.define("CHOGUMI_DISABLE_DIRECT_ECH"), .define("CHOGUMI_DISABLE_NETWORK_ROUTING")]
        let target = Target.target(name: "ChogumiNetRoute", swiftSettings: strict + channelSettings)
        """
        compliant_cap = """
        public struct NetworkRouteCapabilities {
            public static var buildDefault: Self {
                #if CHOGUMI_DISABLE_NETWORK_ROUTING
                return Self()
                #elseif CHOGUMI_DISABLE_DIRECT_ECH
                return Self()
                #else
                return Self()
                #endif
            }
        }
        """
        compliant_ech = """
        #if !CHOGUMI_DISABLE_DIRECT_ECH && !CHOGUMI_DISABLE_NETWORK_ROUTING
        import ChogumiECHCore
        #endif
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, check_netroute.INFO_PLIST_REL, compliant_plist)
            _write(root, check_netroute.NETROUTE_PACKAGE_REL, compliant_package)
            _write(root, check_netroute.NETROUTE_CAPABILITIES_REL, compliant_cap)
            _write(root, check_netroute.DIRECT_ECH_ENGINE_REL, compliant_ech)
            self.assertEqual(check_netroute.check_permissions_and_build_gating(root), [])

            # Empty NSLocalNetworkUsageDescription must fail.
            _write(
                root,
                check_netroute.INFO_PLIST_REL,
                compliant_plist.replace("用于连接局域网代理。", "   "),
            )
            violations = check_netroute.check_permissions_and_build_gating(root)
            self.assertTrue(any("NSLocalNetworkUsageDescription" in v for v in violations))
            _write(root, check_netroute.INFO_PLIST_REL, compliant_plist)

            _write(root, check_netroute.BASE_XCCONFIG_REL, "CHOGUMI_NETROUTE_SWIFT_FLAGS =\n")
            violations = check_netroute.check_permissions_and_build_gating(root)
            self.assertTrue(any("parallel App-only" in v for v in violations))
            (root / check_netroute.BASE_XCCONFIG_REL).unlink()

            _write(root, check_netroute.NETROUTE_PACKAGE_REL, compliant_package.replace("strict + channelSettings", "strict"))
            violations = check_netroute.check_permissions_and_build_gating(root)
            self.assertTrue(any("swiftSettings: strict + channelSettings" in v for v in violations))
            _write(root, check_netroute.NETROUTE_PACKAGE_REL, compliant_package)

            # Missing CHOGUMI_DISABLE_DIRECT_ECH gate must fail.
            _write(
                root,
                check_netroute.NETROUTE_CAPABILITIES_REL,
                compliant_cap.replace("#elseif CHOGUMI_DISABLE_DIRECT_ECH", "#elseif SOME_OTHER_FLAG"),
            )
            violations = check_netroute.check_permissions_and_build_gating(root)
            self.assertTrue(any("CHOGUMI_DISABLE_DIRECT_ECH" in v for v in violations))
            _write(root, check_netroute.NETROUTE_CAPABILITIES_REL, compliant_cap)

            # Ungated import ChogumiECHCore must fail.
            _write(root, check_netroute.DIRECT_ECH_ENGINE_REL, "import ChogumiECHCore\n")
            violations = check_netroute.check_permissions_and_build_gating(root)
            self.assertTrue(any("import ChogumiECHCore" in v for v in violations))

    def test_nr8_middle_dots_and_task_sleep(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, check_netroute.SETTINGS_NETWORK_VIEW_REL, 'let s = "系统网络"\n')
            _write(root, "Packages/ChogumiNetRoute/Sources/ChogumiNetRoute/Clean.swift", 'let ok = "直连"\n')
            _write(
                root,
                "Packages/ChogumiNetRoute/Tests/ChogumiNetRouteTests/CleanTests.swift",
                "// Comment mentioning Task.sleep is ignored\nfunc testFast() {}\n",
            )
            self.assertEqual(check_netroute.check_middle_dots_and_test_determinism(root), [])

            _write(
                root,
                check_netroute.SETTINGS_NETWORK_VIEW_REL,
                'let bad = "直连 \u00B7 代理"\n',
            )
            _write(
                root,
                "Packages/ChogumiNetRoute/Sources/ChogumiNetRoute/DotSource.swift",
                'let bad2 = "HTTP \u2022 SOCKS5"\n',
            )
            _write(
                root,
                "Packages/ChogumiNetRoute/Tests/ChogumiNetRouteTests/BadTests.swift",
                'let bad3 = "a\u30FBb"\nfunc testSlow() async throws { try await Task.sleep(for: .milliseconds(10)) }\n',
            )
            violations = check_netroute.check_middle_dots_and_test_determinism(root)
            joined = "\n".join(violations)
            self.assertIn("U+00B7", joined)
            self.assertIn("U+2022", joined)
            self.assertIn("U+30FB", joined)
            self.assertIn("Task.sleep", joined)

    def test_nr9_about_go_attribution_gated(self) -> None:
        compliant_about = """
        struct SettingsAboutView {
            var resolvedLicenses: [String] {
                guard container.netRouteController.capabilities.allowsDirectECH else {
                    return SettingsAboutCatalog.licenses
                }
                return ["BSD-3-Clause (Go Standard Library)"]
            }
            var resolvedThirdPartyNotices: [String] {
                guard container.netRouteController.capabilities.allowsDirectECH else {
                    return SettingsAboutCatalog.thirdPartyNotices
                }
                return ["Go Standard Library", "BSD-3-Clause"]
            }
        }
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, check_netroute.SETTINGS_ABOUT_VIEW_REL, compliant_about)
            self.assertEqual(check_netroute.check_about_go_attribution(root), [])

            _write(root, check_netroute.SETTINGS_ABOUT_VIEW_REL, "struct SettingsAboutView {}\n")
            self.assertEqual(len(check_netroute.check_about_go_attribution(root)), 2)

            ungated = compliant_about.replace("capabilities.allowsDirectECH", "capabilities.allowsProxy", 1)
            _write(root, check_netroute.SETTINGS_ABOUT_VIEW_REL, ungated)
            violations = check_netroute.check_about_go_attribution(root)
            self.assertEqual(len(violations), 1)
            self.assertIn("resolvedLicenses", violations[0])

    def test_nr10_diagnostic_contract_and_redaction(self) -> None:
        compliant_models = """
        public enum HostProbeTarget: String {
            case main, api, next, image
            var probePath: String {
                switch self {
                case .main: "/"
                case .api: "/v0/episodes?subject_id=1&limit=1"
                case .next: "/p1/channels/2/tags?limit=1"
                case .image: "/pic/user/l/icon.jpg"
                }
            }
        }
        """
        compliant_diag = """
        public func diagnoseNetwork(sites: [HostProbeTarget: SiteProbeResult]) -> NetworkDiagnosis { fatalError() }
        public func formatDiagnosticReport(
            appVersion: String,
            checkedAtMillis: Int64,
            timeZone: TimeZone,
            results: [HostProbeTarget: SiteProbeResult],
            auth: AuthCheckResult,
            diagnosis: NetworkDiagnosis
        ) -> String { "" }
        """
        compliant_prober = """
        public struct DefaultNetRouteProber {
            static let authCheckURL = URL(string: "https://api.bgm.tv/v0/me")!
            func check(latestSession: Int, currentSession: Int, latestToken: String, currentToken: String) -> Bool {
                if latestSession == currentSession && latestToken == currentToken {
                    return true
                }
                return false
            }
        }
        """
        compliant_web_repo = """
        public actor WebSessionRepository {
            public func localStatus(knownSession: AccountSession? = nil) async -> WebSessionStatus {
                return .ready
            }
            public func readLocalAuthDiagnosticSnapshot() async -> LocalAuthDiagnosticSnapshot {
                return .guest
            }
        }
        """
        compliant_view = """
        struct SettingsNetworkView {
            func render() {
                _ = DiagnosticVerdictCardView.self
                let report = formatDiagnosticReport(appVersion: "1.0")
                UIPasteboard.general.string = report
            }
        }
        """

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write(root, check_netroute.NETROUTE_MODELS_REL, compliant_models)
            _write(root, check_netroute.NETROUTE_DIAGNOSTICS_REL, compliant_diag)
            _write(root, check_netroute.NETROUTE_PROBER_REL, compliant_prober)
            _write(root, check_netroute.WEB_SESSION_REPO_REL, compliant_web_repo)
            _write(root, check_netroute.SETTINGS_NETWORK_VIEW_REL, compliant_view)
            self.assertEqual(check_netroute.check_diagnostic_contract_and_redaction(root), [])

            # Regressing image probe path back to "/" must fail.
            _write(
                root,
                check_netroute.NETROUTE_MODELS_REL,
                compliant_models.replace('"/pic/user/l/icon.jpg"', '"/"'),
            )
            violations = check_netroute.check_diagnostic_contract_and_redaction(root)
            self.assertTrue(any("/pic/user/l/icon.jpg" in v for v in violations))
            _write(root, check_netroute.NETROUTE_MODELS_REL, compliant_models)

            # Passing ProxyConfig or AccountSession into formatDiagnosticReport must fail.
            _write(
                root,
                check_netroute.NETROUTE_DIAGNOSTICS_REL,
                compliant_diag.replace("diagnosis: NetworkDiagnosis", "diagnosis: NetworkDiagnosis, proxy: ProxyConfig?"),
            )
            violations = check_netroute.check_diagnostic_contract_and_redaction(root)
            self.assertTrue(any("formatDiagnosticReport" in v and "ProxyConfig" in v for v in violations))
            _write(root, check_netroute.NETROUTE_DIAGNOSTICS_REL, compliant_diag)

            # Dropping latestToken == currentToken check or calling clearSession in prober must fail.
            _write(
                root,
                check_netroute.NETROUTE_PROBER_REL,
                compliant_prober.replace(
                    "latestSession == currentSession && latestToken == currentToken",
                    "latestSession == currentSession",
                )
                + "\nfunc bad() { clearSession() }\n",
            )
            violations = check_netroute.check_diagnostic_contract_and_redaction(root)
            self.assertTrue(any("latestToken == currentToken" in v for v in violations))
            self.assertTrue(any("clearSession" in v for v in violations))
            _write(root, check_netroute.NETROUTE_PROBER_REL, compliant_prober)

            # Mutating sealedWebCookie inside localStatus must fail.
            _write(
                root,
                check_netroute.WEB_SESSION_REPO_REL,
                compliant_web_repo.replace("return .ready", "session.sealedWebCookie = nil\nreturn .unreadable"),
            )
            violations = check_netroute.check_diagnostic_contract_and_redaction(root)
            self.assertTrue(any("localStatus" in v and "sealedWebCookie" in v for v in violations))
            _write(root, check_netroute.WEB_SESSION_REPO_REL, compliant_web_repo)

            # Emitting failureNotices.post toast in SettingsNetworkView must fail.
            _write(
                root,
                check_netroute.SETTINGS_NETWORK_VIEW_REL,
                compliant_view.replace("UIPasteboard.general.string = report", "UIPasteboard.general.string = report\nfailureNotices.post(message: \"ok\")"),
            )
            violations = check_netroute.check_diagnostic_contract_and_redaction(root)
            self.assertTrue(any("failureNotices.post" in v for v in violations))

    def test_real_repo_passes_netroute_guard(self) -> None:
        self.assertEqual(check_netroute.run(REPO_ROOT), [])


if __name__ == "__main__":
    unittest.main()
