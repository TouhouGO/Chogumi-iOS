"""Unit tests for tools.guards.check_app_update (AU1 through AU7)."""

from __future__ import annotations

import ast
import plistlib
import tempfile
import unittest
from pathlib import Path

from tools.guards import check_app_update
from tools.guards.sources import REPO_ROOT


def _write(root: Path, rel: str, content: str) -> Path:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")
    return path


def _write_plist(root: Path, rel: str, payload: dict) -> Path:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(plistlib.dumps(payload))
    return path


COMPLIANT_MODELS = """
import Foundation

public struct AppRelease: Sendable, Equatable, Hashable {
    public let versionName: String
    public let versionCode: Int
    public let ipaFileName: String
    public let ipaURL: URL
    public let sha256: String
    public let isPrerelease: Bool
    public let notes: String?
    public let notesKnown: Bool
}

public enum UpdateCheckInterval: String, Codable, CaseIterable, Sendable {
    case everyLaunch
    case daily
    case weekly
}

public enum ManualUpdateCheck: Sendable, Equatable {
    case idle
    case checking
    case upToDate
}

public enum UpdateDownloadState: Sendable, Equatable {
    case idle
    case downloading(release: AppRelease, receivedBytes: Int64, totalBytes: Int64?, isVerifying: Bool)
    case ready(release: AppRelease, fileURL: URL, fileSizeBytes: Int64)
    case failed(release: AppRelease, failure: Failure)
}

public func updateOfferOf(
    enabled: Bool,
    latest: AppRelease,
    installedVersionCode: Int,
    ignoredVersionCode: Int?
) -> AppRelease? {
    guard enabled else { return nil }
    return latest.versionCode > max(installedVersionCode, ignoredVersionCode ?? 0) ? latest : nil
}

public func updateCheckDue(
    enabled: Bool,
    interval: UpdateCheckInterval,
    isColdLaunch: Bool,
    lastCheckedAtMillis: Int64?,
    nowMillis: Int64
) -> Bool {
    guard enabled else { return false }
    return isColdLaunch || lastCheckedAtMillis == nil || nowMillis >= (lastCheckedAtMillis ?? 0)
}

// Comment mentioning removeLast(2) and dropFirst(2) is safely ignored by mask_swift.
public func releaseNotesTextOf(_ rawMarkdown: String?) -> String? {
    guard let rawMarkdown else { return nil }
    let normalized = rawMarkdown
        .replacingOccurrences(of: "\\r\\n", with: "\\n")
        .replacingOccurrences(of: "\\r", with: "\\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return normalized.isEmpty ? nil : normalized
}
"""

COMPLIANT_ENDPOINTS = """
import Foundation

public enum ReleaseEndpoints {
    public static let defaultRepository = "TouhouGO/Chogumi-iOS-Dev"

    public static func latestManifestURL(repository: String = defaultRepository) -> URL {
        URL(string: "https://github.com/\\(repository)/releases/latest/download/release.json")!
    }
}
"""

COMPLIANT_RELEASE_API = """
import ChogumiModel
import Foundation

public struct ReleaseManifestDTO: Decodable, Sendable {
    public let versionName: String
    public let versionCode: Int
    public let sha256: [String: String]
}

public final class ReleaseAPI: Sendable {
    public init() {}

    public func decodeManifest(_ data: Data, request: inout URLRequest) throws -> AppRelease {
        // Defensive nil clearing of Authorization header is allowed
        request.setValue(nil, forHTTPHeaderField: "Authorization")
        let dto = try JSONDecoder().decode(ReleaseManifestDTO.self, from: data)
        let ipaEntries = dto.sha256.filter { $0.key.hasSuffix(".ipa") && !$0.key.contains("/") }
        guard ipaEntries.count == 1, let entry = ipaEntries.first else {
            throw URLError(.cannotParseResponse)
        }
        return AppRelease(
            versionName: dto.versionName,
            versionCode: dto.versionCode,
            ipaFileName: entry.key,
            ipaURL: ReleaseEndpoints.latestManifestURL(),
            sha256: entry.value.lowercased(),
            isPrerelease: false,
            notes: nil,
            notesKnown: false
        )
    }
}
"""

COMPLIANT_APP_UPDATES = """
import ChogumiModel
import ChogumiNetwork
import CryptoKit
import Foundation

@MainActor
public final class AppUpdates {
    private let checkLock = AsyncSerialLock()
    private var activeAttemptID: UUID?

    public func verifyAndStage(data: Data, targetURL: URL) throws -> String {
        let partialURL = URL(fileURLWithPath: targetURL.path + ".part")
        try data.write(to: partialURL)
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
"""

COMPLIANT_SETTINGS_SCREEN = """
import ChogumiUI
import SwiftUI

struct SettingsScreen: View {
    var body: some View {
        Form {
            categoriesSection
            storageAndAboutSection
        }
    }

    private var categoriesSection: some View {
        Section {
            ForEach(SettingsSection.visibleCases(isAuthenticated: true)) { section in
                NavigationLink(value: AppRouteDestination.settingsSection(section)) {
                    Text(verbatim: section.title)
                }
            }
        }
    }

    private var storageAndAboutSection: some View {
        Section {
            NavigationLink(value: AppRouteDestination.settingsUpdate) {
                Text(verbatim: "版本更新")
            }
            NavigationLink(value: AppRouteDestination.settingsAbout) {
                Text(verbatim: "关于 Chogumi")
            }
        }
    }
}
"""

COMPLIANT_SETTINGS_UPDATE_VIEW = """
import ChogumiModel
import ChogumiUI
import SwiftUI

struct SettingsUpdateView: View {
    let container: AppContainer

    private var preferences: AppPreferencesSnapshot {
        container.preferences ?? AppPreferencesSnapshot()
    }

    var body: some View {
        Form {
            Section {
                Toggle(
                    isOn: UpdateSettingsControlBindings.distinctBinding(
                        readLive: { preferences.autoCheckUpdates },
                        writeOptimistic: { container.selectAutoCheckUpdates($0) }
                    )
                ) {
                    Text(verbatim: "自动检查更新")
                        .font(ChogumiTypography.bodyReading)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(Text(verbatim: "版本更新"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        SettingsUpdateView(container: AppContainer())
    }
}
#endif
"""

COMPLIANT_APP_UPDATE_SHEET = """
import ChogumiModel
import ChogumiUI
import SwiftUI
import UIKit

struct AppUpdateSheet: View {
    let isDownloading: Bool
    let fileURL: URL?

    var body: some View {
        VStack {
            HStack {
                Text(verbatim: "发现新版本 0.2.0")
                    .font(ChogumiTypography.sectionTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                Button(action: {}) {
                    Image(systemName: "xmark")
                }
                .accessibilityLabel(Text(verbatim: "暂时关闭"))
            }

            ChogumiPrimaryButton("下载更新", systemImage: "arrow.down.circle.fill", expands: true) {}

            HStack {
                ChogumiSecondaryButton("不再提示", systemImage: "bell.slash", expands: true) {}
                ChogumiSecondaryButton("忽略此版", systemImage: "eye.slash", expands: true) {}
            }
        }
        .interactiveDismissDisabled(isDownloading)
    }

    func makeShareController(url: URL) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
}
"""


def _seed_compliant_repo(root: Path) -> None:
    _write(root, check_app_update.KIT_PACKAGE_REL, 'let name = "ChogumiKit"\n')
    _write(root, check_app_update.APP_UPDATE_MODELS_REL, COMPLIANT_MODELS)
    _write(root, check_app_update.RELEASE_ENDPOINTS_REL, COMPLIANT_ENDPOINTS)
    _write(root, check_app_update.RELEASE_API_REL, COMPLIANT_RELEASE_API)
    _write(root, check_app_update.APP_UPDATES_REL, COMPLIANT_APP_UPDATES)
    _write(root, check_app_update.SETTINGS_SCREEN_REL, COMPLIANT_SETTINGS_SCREEN)
    _write(root, check_app_update.SETTINGS_UPDATE_VIEW_REL, COMPLIANT_SETTINGS_UPDATE_VIEW)
    _write(root, "Chogumi/Shell/AppUpdateSheet.swift", COMPLIANT_APP_UPDATE_SHEET)
    _write(root, "ChogumiWidgets/ToWatchWidget.swift", "import ChogumiModel\nimport ChogumiUI\n")
    _write_plist(
        root,
        check_app_update.INFO_PLIST_REL,
        {
            "CFBundleURLTypes": [{"CFBundleURLSchemes": ["chogumi"]}],
            "UIBackgroundModes": ["fetch"],
        },
    )


class CheckAppUpdateTests(unittest.TestCase):
    def test_python39_syntax_compatibility(self) -> None:
        guards_dir = REPO_ROOT / "tools" / "guards"
        for filename in ("check_app_update.py", "test_check_app_update.py"):
            source = (guards_dir / filename).read_text(encoding="utf-8")
            ast.parse(source, filename=filename, feature_version=(3, 9))

    def test_compliant_synthetic_repo_passes_all_rules(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_compliant_repo(root)
            # Extension on UpdateCheckInterval in ChogumiUI is allowed
            _write(
                root,
                "Packages/ChogumiKit/Sources/ChogumiUI/UpdateSettingsPresentation.swift",
                "import ChogumiModel\npub" + "lic extension UpdateCheckInterval { var label: String { rawValue } }\n",
            )
            self.assertEqual(check_app_update.run(root), [])

    def test_missing_files_fail_loudly_never_silent_pass(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            violations = check_app_update.run(root)
            self.assertTrue(any("AppUpdateModels.swift" in v for v in violations), violations)
            self.assertTrue(any("ReleaseEndpoints.swift" in v for v in violations), violations)
            self.assertTrue(any("ReleaseAPI.swift" in v for v in violations), violations)
            self.assertTrue(any("AppUpdates.swift" in v for v in violations), violations)
            self.assertTrue(any("SettingsUpdateView.swift" in v for v in violations), violations)
            self.assertTrue(any("AppUpdateSheet.swift" in v for v in violations), violations)

    def test_au1_domain_ssot_and_crlf_safety(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_compliant_repo(root)
            self.assertEqual(check_app_update.check_au1_domain_ssot(root), [])

            # Negative 1: Parallel model or duplicate pure function outside ChogumiModel/
            _write(
                root,
                "Chogumi/Features/Settings/UpdateSettingsViewModel.swift",
                "enum ManualUpdateCheck { case idle }\nfunc releaseNotesTextOf(_ s: String?) -> String? { s }\n",
            )
            hits = check_app_update.check_au1_domain_ssot(root)
            self.assertTrue(any("AU1" in h and "ManualUpdateCheck" in h for h in hits), hits)
            self.assertTrue(any("AU1" in h and "releaseNotesTextOf" in h for h in hits), hits)
            (root / "Chogumi/Features/Settings/UpdateSettingsViewModel.swift").unlink()

            # Negative 2: Second Markdown stripper in AppUpdateSheet.swift
            _write(
                root,
                "Chogumi/Shell/AppUpdateSheet.swift",
                COMPLIANT_APP_UPDATE_SHEET
                + '\nfunc stripMd(_ s: String) -> String { s.replacingOccurrences(of: "**", with: "") }\n',
            )
            hits = check_app_update.check_au1_domain_ssot(root)
            self.assertTrue(any("AU1" in h and "Markdown stripper" in h for h in hits), hits)
            _write(root, "Chogumi/Shell/AppUpdateSheet.swift", COMPLIANT_APP_UPDATE_SHEET)

            # Negative 3: CRLF two-step removeLast(2) / dropFirst(2) or missing \r\n normalization
            bad_crlf = COMPLIANT_MODELS.replace(
                '.replacingOccurrences(of: "\\r\\n", with: "\\n")',
                "",
            ) + "\nfunc badTrim(_ s: String) -> Substring { s.dropFirst(2) }\n"
            _write(root, check_app_update.APP_UPDATE_MODELS_REL, bad_crlf)
            hits = check_app_update.check_au1_domain_ssot(root)
            self.assertTrue(any("dropFirst(2)" in h for h in hits), hits)
            self.assertTrue(any("\\r\\n" in h for h in hits), hits)

    def test_au2_package_and_widget_isolation(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_compliant_repo(root)
            _write(
                root,
                "ChogumiWidgets/SafeComment.swift",
                "// Comment mentioning ChogumiNetRoute, AppUpdates, ReleaseAPI, AppUpdateSheet is safe\n"
                "import ChogumiModel\n",
            )
            self.assertEqual(check_app_update.check_au2_package_and_widget_isolation(root), [])

            # Negative 1: ChogumiKit referencing ChogumiNetRoute
            _write(
                root,
                "Packages/ChogumiKit/Sources/ChogumiNetwork/BadImport.swift",
                "import ChogumiNetRoute\n",
            )
            hits = check_app_update.check_au2_package_and_widget_isolation(root)
            self.assertTrue(any("AU2" in h and "ChogumiNetRoute" in h for h in hits), hits)
            (root / "Packages/ChogumiKit/Sources/ChogumiNetwork/BadImport.swift").unlink()

            # Negative 2: ChogumiWidgets referencing AppUpdates / ReleaseAPI / AppUpdateSheet / ChogumiNetRoute
            _write(
                root,
                "ChogumiWidgets/LeakyWidget.swift",
                "import ChogumiNetRoute\nlet a = AppUpdates.self\nlet b = ReleaseAPI.self\nlet c = AppUpdateSheet.self\n",
            )
            hits = check_app_update.check_au2_package_and_widget_isolation(root)
            self.assertEqual(len(hits), 4, hits)

    def test_au3_safe_json_decoder_and_auth_free_endpoints(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_compliant_repo(root)
            self.assertEqual(check_app_update.check_au3_release_api_and_endpoints(root), [])

            # Negative 1: JSONSerialization, is Bool, .apk suffix, or missing JSONDecoder in ReleaseAPI
            _write(
                root,
                check_app_update.RELEASE_API_REL,
                """
                import Foundation
                public final class ReleaseAPI {
                    func bad(_ data: Data, _ num: NSNumber) throws {
                        let obj = try JSONSerialization.jsonObject(with: data)
                        let _ = num is Bool
                        let _ = "chogumi.apk"
                        _ = obj
                    }
                }
                """,
            )
            hits = check_app_update.check_au3_release_api_and_endpoints(root)
            self.assertTrue(any("JSONSerialization" in h for h in hits), hits)
            self.assertTrue(any("is Bool" in h for h in hits), hits)
            self.assertTrue(any("JSONDecoder" in h for h in hits), hits)
            self.assertTrue(any(".apk" in h for h in hits), hits)
            self.assertTrue(any('.ipa' in h for h in hits), hits)
            _write(root, check_app_update.RELEASE_API_REL, COMPLIANT_RELEASE_API)

            # Positive variant: defensive setValue(nil, forHTTPHeaderField: "Authorization"/"Cookie") in ReleaseEndpoints
            defensive_ep = (
                COMPLIANT_ENDPOINTS
                + '\nfunc scrub(_ req: inout URLRequest) {\n'
                + '    req.setValue(nil, forHTTPHeaderField: "Authorization")\n'
                + '    req.setValue(nil, forHTTPHeaderField: "Cookie")\n'
                + '}\n'
            )
            _write(root, check_app_update.RELEASE_ENDPOINTS_REL, defensive_ep)
            self.assertEqual(check_app_update.check_au3_release_api_and_endpoints(root), [])

            # Negative 2: Authorization or Cookie attached in ReleaseEndpoints
            _write(
                root,
                check_app_update.RELEASE_ENDPOINTS_REL,
                COMPLIANT_ENDPOINTS
                + '\nlet h1 = "Authorization"\nlet h2 = "Cookie"\nlet b = "Bearer token"\n',
            )
            hits = check_app_update.check_au3_release_api_and_endpoints(root)
            self.assertEqual(len(hits), 3, hits)

    def test_au4_settings_placement_and_sync_optimistic_bindings(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_compliant_repo(root)
            self.assertEqual(
                check_app_update.check_au4_settings_placement_and_sync_bindings(root), []
            )

            # Positive variant: helper property invoked inside storageAndAboutSection
            helper_settings = COMPLIANT_SETTINGS_SCREEN.replace(
                'NavigationLink(value: AppRouteDestination.settingsUpdate) {\n                Text(verbatim: "版本更新")\n            }',
                "appUpdateRow",
            ) + '\nprivate var appUpdateRow: some View { Text(verbatim: "版本更新") }\n'
            _write(root, check_app_update.SETTINGS_SCREEN_REL, helper_settings)
            self.assertEqual(
                check_app_update.check_au4_settings_placement_and_sync_bindings(root), []
            )

            # Negative 1: Placed inside categoriesSection instead of storageAndAboutSection
            misplaced_settings = """
            import SwiftUI
            struct SettingsScreen: View {
                var categoriesSection: some View {
                    Section {
                        NavigationLink(value: AppRouteDestination.settingsUpdate) {
                            Text(verbatim: "版本更新")
                        }
                    }
                }
                var storageAndAboutSection: some View {
                    Section {
                        Text(verbatim: "关于 Chogumi")
                    }
                }
            }
            """
            _write(root, check_app_update.SETTINGS_SCREEN_REL, misplaced_settings)
            hits = check_app_update.check_au4_settings_placement_and_sync_bindings(root)
            self.assertTrue(any("categoriesSection" in h for h in hits), hits)
            self.assertTrue(any("storageAndAboutSection" in h for h in hits), hits)
            _write(root, check_app_update.SETTINGS_SCREEN_REL, COMPLIANT_SETTINGS_SCREEN)

            # Negative 2: Nested NavigationStack, missing soft edge, and async Task { await container.update... } in Binding
            bad_update_view = """
            import SwiftUI
            struct SettingsUpdateView: View {
                let container: AppContainer
                var body: some View {
                    NavigationStack {
                        Form {
                            Toggle(
                                isOn: Binding(
                                    get: { true },
                                    set: { val in Task { await container.updateAutoCheckUpdates(val) } }
                                )
                            ) {
                                Text(verbatim: "自动检查更新")
                            }
                        }
                    }
                    .failureNoticeHost(notices)
                }
            }
            """
            _write(root, check_app_update.SETTINGS_UPDATE_VIEW_REL, bad_update_view)
            hits = check_app_update.check_au4_settings_placement_and_sync_bindings(root)
            self.assertTrue(any("NavigationStack" in h for h in hits), hits)
            self.assertTrue(any("failureNoticeHost" in h for h in hits), hits)
            self.assertTrue(any("scrollEdgeEffectStyle" in h for h in hits), hits)
            self.assertTrue(any("navigationTitle" in h for h in hits), hits)
            self.assertTrue(any("updateAutoCheckUpdates" in h for h in hits), hits)
            self.assertTrue(any("Task" in h and "Binding" in h for h in hits), hits)
            self.assertTrue(any("Binding(get:)" in h for h in hits), hits)
            self.assertTrue(any("distinctBinding" in h for h in hits), hits)

            # Negative 3: Value-captured current parameter in Binding factory
            stale_capture_view = """
            import SwiftUI
            struct SettingsUpdateView: View {
                let container: AppContainer
                var body: some View {
                    Form {
                        Picker("检查间隔", selection: intervalBinding(current: .daily)) {
                            EmptyView()
                        }
                    }
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    .navigationTitle(Text(verbatim: "版本更新"))
                }
                private func intervalBinding(current: UpdateCheckInterval) -> Binding<UpdateCheckInterval> {
                    Binding(
                        get: { current },
                        set: { container.selectUpdateCheckInterval($0) }
                    )
                }
            }
            """
            _write(root, check_app_update.SETTINGS_UPDATE_VIEW_REL, stale_capture_view)
            stale_hits = check_app_update.check_au4_settings_placement_and_sync_bindings(root)
            self.assertTrue(any("value-captured" in h for h in stale_hits), stale_hits)
            self.assertTrue(any("Binding(get:)" in h for h in stale_hits), stale_hits)
            self.assertTrue(any("distinctBinding" in h for h in stale_hits), stale_hits)

    def test_au5_update_sheet_buttons_dismiss_lock_and_share_export(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_compliant_repo(root)
            self.assertEqual(
                check_app_update.check_au5_update_sheet_and_share_export(root), []
            )

            # Positive variant: ShareLink instead of UIActivityViewController
            share_link_sheet = COMPLIANT_APP_UPDATE_SHEET.replace(
                "func makeShareController(url: URL) -> UIActivityViewController {\n"
                "        UIActivityViewController(activityItems: [url], applicationActivities: nil)\n"
                "    }",
                'var shareRow: some View { ShareLink(item: URL(fileURLWithPath: "/tmp/a.ipa")) { Image(systemName: "square.and.arrow.up") } }',
            )
            _write(root, "Chogumi/Shell/AppUpdateSheet.swift", share_link_sheet)
            self.assertEqual(
                check_app_update.check_au5_update_sheet_and_share_export(root), []
            )

            # Negative 1: Bare text Button("..."), bare text label closure, missing ChogumiSecondaryButton, hardcoded interactiveDismissDisabled(false), missing share
            bad_sheet = """
            import SwiftUI
            struct AppUpdateSheet: View {
                var body: some View {
                    VStack {
                        Button("下载更新") {}
                        Button(action: {}) {
                            Text(verbatim: "忽略此版")
                        }
                        ChogumiPrimaryButton("重试下载") {}
                    }
                    .interactiveDismissDisabled(false)
                }
            }
            """
            _write(root, "Chogumi/Shell/AppUpdateSheet.swift", bad_sheet)
            hits = check_app_update.check_au5_update_sheet_and_share_export(root)
            self.assertTrue(any("ChogumiSecondaryButton" in h for h in hits), hits)
            self.assertTrue(any('bare text `Button("...")`' in h for h in hits), hits)
            self.assertTrue(any("Button(action:)" in h for h in hits), hits)
            self.assertTrue(any("text-only `ChogumiPrimaryButton`" in h for h in hits), hits)
            self.assertTrue(any("interactiveDismissDisabled(false)" in h for h in hits), hits)
            self.assertTrue(any("UIActivityViewController" in h for h in hits), hits)
            _write(root, "Chogumi/Shell/AppUpdateSheet.swift", COMPLIANT_APP_UPDATE_SHEET)

            # Negative 2: Hardcoded third-party sideloader schemes in Info.plist
            _write_plist(
                root,
                check_app_update.INFO_PLIST_REL,
                {
                    "LSApplicationQueriesSchemes": ["sidestore", "feather", "trollstore"],
                },
            )
            plist_hits = check_app_update.check_au5_update_sheet_and_share_export(root)
            self.assertEqual(len(plist_hits), 3, plist_hits)

    def test_au6_sha256_part_staging_and_attempt_isolation(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_compliant_repo(root)
            self.assertEqual(check_app_update.check_au6_sha256_and_part_staging(root), [])

            # Positive variant: appendingPathExtension("part")
            ext_variant = COMPLIANT_APP_UPDATES.replace(
                'URL(fileURLWithPath: targetURL.path + ".part")',
                'targetURL.appendingPathExtension("part")',
            )
            _write(root, check_app_update.APP_UPDATES_REL, ext_variant)
            self.assertEqual(check_app_update.check_au6_sha256_and_part_staging(root), [])

            # Negative: Missing CryptoKit, SHA256, .part, AsyncSerialLock, and attempt UUID/lock
            _write(
                root,
                check_app_update.APP_UPDATES_REL,
                "import Foundation\npublic final class AppUpdates {}\n",
            )
            hits = check_app_update.check_au6_sha256_and_part_staging(root)
            self.assertTrue(any("import CryptoKit" in h for h in hits), hits)
            self.assertTrue(any("SHA256" in h for h in hits), hits)
            self.assertTrue(any(".part" in h for h in hits), hits)
            self.assertTrue(any("AsyncSerialLock" in h for h in hits), hits)
            self.assertTrue(any("attempt token/lock" in h for h in hits), hits)

            # Negative 2: Reading currentPreferencesProvider before awaiting preferencesRepository.snapshot()
            stale_pre_await = (
                COMPLIANT_APP_UPDATES
                + "\nextension AppUpdates {\n"
                + "    func readEffectivePreferences() async {\n"
                + "        let opt = currentPreferencesProvider?()\n"
                + "        _ = try? await preferencesRepository.snapshot()\n"
                + "        _ = opt\n"
                + "    }\n"
                + "}\n"
            )
            _write(root, check_app_update.APP_UPDATES_REL, stale_pre_await)
            order_hits = check_app_update.check_au6_sha256_and_part_staging(root)
            self.assertTrue(
                any("after" in h.lower() and "currentPreferencesProvider" in h for h in order_hits),
                order_hits,
            )

            # Negative 3: Unserialized moveItem outside withActiveAttempt
            unserialized_move = (
                COMPLIANT_APP_UPDATES
                + "\nextension AppUpdates {\n"
                + "    func badPromote(a: URL, b: URL) throws {\n"
                + "        try FileManager.default.moveItem(at: a, to: b)\n"
                + "    }\n"
                + "}\n"
            )
            _write(root, check_app_update.APP_UPDATES_REL, unserialized_move)
            move_hits = check_app_update.check_au6_sha256_and_part_staging(root)
            self.assertTrue(any("withActiveAttempt" in h for h in move_hits), move_hits)

    def test_au7_visual_redlines(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_compliant_repo(root)
            # Positive: Double.rounded() math calls, middle dots in doc comments, and middle dots inside #if DEBUG fixtures must pass!
            safe_math_and_comments = (
                COMPLIANT_SETTINGS_UPDATE_VIEW
                + "\n/// 双空格分隔，禁用 \u00B7 中点符号\n"
                + "func pct(_ received: Int64, _ total: Int64) -> Int {\n"
                + "    let raw = (Double(received) / Double(max(1, total)) * 100.0).rounded()\n"
                + "    let half = raw.rounded(.toNearestOrAwayFromZero)\n"
                + "    return Int(half)\n"
                + "}\n"
                + "#if DEBUG\n"
                + 'let debugSample = "0.1.0 \u00B7 debug fixture"\n'
                + "#endif\n"
            )
            _write(root, check_app_update.SETTINGS_UPDATE_VIEW_REL, safe_math_and_comments)
            self.assertEqual(check_app_update.check_au7_visual_redlines(root), [])

            # Negative: Production string literal middle dot, escaped middle dot, .rounded font design, and hardcoded Color(red:)
            bad_visual = (
                COMPLIANT_SETTINGS_UPDATE_VIEW
                + '\nlet badDot = "0.1.0 \u00B7 24 MB"\n'
                + 'let badEsc = "0.1.0 \\u{2022} 24 MB"\n'
                + "let badFont1 = Font.system(.body, design: .rounded)\n"
                + "let badFont2 = Font.Design.rounded\n"
                + "let badColor = Color(red: 0.2, green: 0.3, blue: 0.4)\n"
            )
            _write(root, check_app_update.SETTINGS_UPDATE_VIEW_REL, bad_visual)
            hits = check_app_update.check_au7_visual_redlines(root)
            self.assertTrue(any("U+00B7" in h for h in hits), hits)
            self.assertTrue(any("escaped middle-dot" in h for h in hits), hits)
            self.assertEqual(len([h for h in hits if ".rounded" in h]), 2, hits)
            self.assertTrue(any("Color(red:)" in h for h in hits), hits)


if __name__ == "__main__":
    unittest.main()
