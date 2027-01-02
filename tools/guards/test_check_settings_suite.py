"""Unit tests for tools/guards/check_settings_suite.py."""

from __future__ import annotations

from pathlib import Path
import tempfile
import unittest

from tools.guards.check_settings_suite import check_app_icon_bundles, check_file_content


class CheckSettingsSuiteTests(unittest.TestCase):
    def test_project_keeps_ipad_and_iphone_in_both_configurations(self) -> None:
        rel = "Chogumi.xcodeproj/project.pbxproj"
        source = (Path(__file__).resolve().parents[2] / rel).read_text(encoding="utf-8")
        self.assertEqual(check_file_content(rel, source), [])
        for before, after in (
            ('TARGETED_DEVICE_FAMILY = "1,2";', 'TARGETED_DEVICE_FAMILY = 1;'),
            ('PRODUCT_NAME = "$(TARGET_NAME)";', 'TARGETED_DEVICE_FAMILY = 1;'),
            ('UIInterfaceOrientationPortraitUpsideDown ', ''),
            ('Orientations_iPhone = "UIInterfaceOrientationPortrait ', 'Orientations_iPhone = "'),
        ):
            with self.subTest(before=before):
                changed = source.replace(before, after, 1)
                self.assertTrue(check_file_content(rel, changed))

    def test_settings_root_forbids_web_session_ck_and_trailing_counts(self) -> None:
        bad = """
        struct SettingsScreen {
            var body: some View {
                NavigationStack {
                    EmptyView()
                }
                .failureNoticeHost(notices)
            }
            func demo() {
                let a = "网页会话"
                let _ = container.webSessionRepository
                let _ = WebSessionBridge()
                let c = "\\(count) 条"
                let d = "\\(total) 项"
            }
        }
        """
        hits = check_file_content("Chogumi/Features/Settings/SettingsScreen.swift", bad)
        self.assertTrue(any("NavigationStack" in h for h in hits), hits)
        self.assertTrue(any("failureNoticeHost" in h for h in hits), hits)
        self.assertTrue(any("网页会话" in h for h in hits), hits)
        self.assertTrue(any("webSessionRepository" in h for h in hits), hits)
        self.assertTrue(any("WebSessionBridge" in h for h in hits), hits)
        self.assertTrue(any("条" in h for h in hits), hits)
        self.assertTrue(any("项" in h for h in hits), hits)
        self.assertTrue(any("SettingsSection.visibleCases(isAuthenticated:" in h for h in hits), hits)
        self.assertTrue(any("UserProfileEditSheet(" in h for h in hits), hits)
        self.assertTrue(any("SettingsCacheSizeFormatting.format(" in h for h in hits), hits)

        notif_bad = """
        struct SettingsNotificationsView {
            var body: some View {
                NavigationStack {
                    Text("x").font(.system(size: 14))
                }
                .failureNoticeHost(notices)
            }
        }
        """
        notif_hits = check_file_content("Chogumi/Features/Settings/SettingsNotificationsView.swift", notif_bad)
        self.assertTrue(any("NavigationStack" in h for h in notif_hits), notif_hits)
        self.assertTrue(any("failureNoticeHost" in h for h in notif_hits), notif_hits)
        self.assertTrue(any("ChogumiTypography" in h for h in notif_hits), notif_hits)
        self.assertTrue(any("NotificationSettingsViewPolicy.effectiveCommunityOn(" in h for h in notif_hits), notif_hits)

        plist_hits = check_file_content("Chogumi/Info.plist", "<plist><dict></dict></plist>")
        self.assertTrue(any("BGTaskSchedulerPermittedIdentifiers" in h for h in plist_hits), plist_hits)
        self.assertTrue(any("UIBackgroundModes" in h for h in plist_hits), plist_hits)

        airing_source_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiData/AiringReminderSource.swift",
            "public final class AiringReminderSource {}",
        )
        self.assertTrue(any("nsfwControl.showNsfw(" in h for h in airing_source_hits), airing_source_hits)

        coord_hits = check_file_content("Chogumi/App/SystemNotificationCoordinator.swift", "final class Dummy {}")
        self.assertTrue(any("reconcileAiringPostedIds(" in h for h in coord_hits), coord_hits)
        self.assertTrue(any("replaceAiringScheduled(" in h for h in coord_hits), coord_hits)
        self.assertTrue(any("nsfwPreferenceRepository.observeChanges()" in h for h in coord_hits), coord_hits)

        shell_bad = """
        struct MainShellView {
            func demo() {
                let _ = router.isSettingsPresented
                let _ = SettingsSheetView()
            }
        }
        """
        shell_hits = check_file_content("Chogumi/Shell/MainShellView.swift", shell_bad)
        self.assertTrue(any("isSettingsPresented" in h for h in shell_hits), shell_hits)
        self.assertTrue(any("SettingsSheetView" in h for h in shell_hits), shell_hits)

        router_hits = check_file_content("Chogumi/Navigation/AppRouter.swift", "class AppRouter {}")
        self.assertTrue(any("pushingSettingsRoot(" in h for h in router_hits), router_hits)
        self.assertTrue(any("migratingSettingsSubstackOnCommunityDisabled(" in h for h in router_hits), router_hits)

    def test_settings_subpages_require_palette_nsfw_and_session_guards(self) -> None:
        app_hits = check_file_content("Chogumi/Features/Settings/SettingsAppearanceView.swift", "struct Dummy {}")
        self.assertTrue(any("ThemePreset.allCases" in h for h in app_hits), app_hits)
        self.assertTrue(any("ChogumiThemePalette.preset(" in h for h in app_hits), app_hits)
        self.assertTrue(any("AppIconCatalog.allSpecs" in h for h in app_hits), app_hits)
        self.assertTrue(any("container.selectAppIcon(" in h for h in app_hits), app_hits)

        about_hits = check_file_content("Chogumi/Features/Settings/SettingsAboutView.swift", "struct Dummy {}")
        self.assertTrue(any("AppIconCatalog.spec(for: container.currentAppIcon)" in h for h in about_hits), about_hits)

        pbx_hits = check_file_content("Chogumi.xcodeproj/project.pbxproj", "ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;")
        self.assertTrue(any("ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES" in h for h in pbx_hits), pbx_hits)
        self.assertTrue(any("AppIconTvNavy" in h for h in pbx_hits), pbx_hits)

        with tempfile.TemporaryDirectory() as tmp:
            bundle_hits = check_app_icon_bundles(Path(tmp))
            self.assertTrue(any("AppIcon.icon/icon.json" in h for h in bundle_hits), bundle_hits)
            self.assertTrue(any("AppIconPreviewSakuraPink.imageset" in h for h in bundle_hits), bundle_hits)

        content_hits = check_file_content("Chogumi/Features/Settings/ContentSettingsViewModel.swift", "class Dummy {}")
        self.assertTrue(any("NsfwSwitchState" in h for h in content_hits), content_hits)
        self.assertTrue(any("ownsNsfw(" in h for h in content_hits), content_hits)
        self.assertTrue(any("startSessionObserver()" in h for h in content_hits), content_hits)
        self.assertTrue(any("ensureSessionObserver()" in h for h in content_hits), content_hits)

        blocked_hits = check_file_content("Chogumi/Features/Settings/BlockedUsersViewModel.swift", "class Dummy {}")
        self.assertTrue(any("tokenStore.sessions()" in h for h in blocked_hits), blocked_hits)
        self.assertTrue(any("expectedSession: session" in h for h in blocked_hits), blocked_hits)
        self.assertTrue(any("applySession(" in h for h in blocked_hits), blocked_hits)
        self.assertTrue(any("startSessionObserver()" in h for h in blocked_hits), blocked_hits)
        self.assertTrue(any("invalidateInFlightLoad()" in h for h in blocked_hits), blocked_hits)

        muted_hits = check_file_content("Chogumi/Features/Settings/MutedGroupsViewModel.swift", "class Dummy {}")
        self.assertTrue(any("tokenStore.sessions()" in h for h in muted_hits), muted_hits)
        self.assertTrue(any("expectedSession: session" in h for h in muted_hits), muted_hits)
        self.assertTrue(any("applySession(" in h for h in muted_hits), muted_hits)
        self.assertTrue(any("startSessionObserver()" in h for h in muted_hits), muted_hits)

        blocked_view_hits = check_file_content("Chogumi/Features/Settings/BlockedUsersSettingsView.swift", "struct Dummy {}")
        self.assertTrue(any("chogumiSettingsSeparatorLeading" in h for h in blocked_view_hits), blocked_view_hits)
        self.assertTrue(any("chogumiSettingsCardSection" in h for h in blocked_view_hits), blocked_view_hits)
        self.assertTrue(any("ensureSessionObserver()" in h for h in blocked_view_hits), blocked_view_hits)

        muted_view_hits = check_file_content("Chogumi/Features/Settings/MutedGroupsSettingsView.swift", "struct Dummy {}")
        self.assertTrue(any("chogumiSettingsSeparatorLeading" in h for h in muted_view_hits), muted_view_hits)
        self.assertTrue(any("chogumiSettingsCardSection" in h for h in muted_view_hits), muted_view_hits)
        self.assertTrue(any("ensureSessionObserver()" in h for h in muted_view_hits), muted_view_hits)

    def test_settings_root_and_subpages_enforce_monochrome_icons_and_unified_card_chrome(self) -> None:
        bad_root = """
        struct SettingsScreen: View {
            var body: some View {
                Form {
                    Section {
                        settingsIconBox(systemName: "trash", foreground: .primary, background: ChogumiColors.dangerSoft)
                        Text("同步追番进度与收藏记录")
                    }
                    .listRowBackground(ChogumiColors.elevated)
                }
            }
        }
        """
        root_hits = check_file_content("Chogumi/Features/Settings/SettingsScreen.swift", bad_root)
        self.assertTrue(any("settingsIconBox" in h for h in root_hits), root_hits)
        self.assertTrue(any("dangerSoft" in h for h in root_hits), root_hits)
        self.assertTrue(any("同步追番进度与收藏记录" in h for h in root_hits), root_hits)
        self.assertTrue(any("listRowBackground" in h for h in root_hits), root_hits)
        self.assertTrue(any("ChogumiSettingsLeadingIcon(" in h for h in root_hits), root_hits)
        self.assertTrue(any("偏好" in h for h in root_hits), root_hits)
        self.assertTrue(any("连接与通知" in h for h in root_hits), root_hits)
        self.assertTrue(any("支持与存储" in h for h in root_hits), root_hits)

        bad_pres = """
        public enum SettingsLayoutMetrics {
            public static let rowIconBoxSize: CGFloat = 30
            public static let rowIconCornerRadius: CGFloat = 8.5
        }
        extension SettingsSection {
            var systemImage: String { "paintpalette" }
        }
        """
        pres_hits = check_file_content("Packages/ChogumiKit/Sources/ChogumiUI/SettingsPresentation.swift", bad_pres)
        self.assertTrue(any("rowIconBoxSize" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("rowIconCornerRadius" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("paintpalette" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("ChogumiSettingsLeadingIcon" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("chogumiSettingsCardSection" in h for h in pres_hits), pres_hits)
        self.assertTrue(any("listRowSeparatorTint" in h for h in pres_hits), pres_hits)

        bad_subpage = """
        struct SettingsNetworkView: View {
            var body: some View {
                Form { Section { Text("x") }.listRowBackground(ChogumiColors.elevated) }
            }
        }
        """
        net_hits = check_file_content("Chogumi/Features/Settings/SettingsNetworkView.swift", bad_subpage)
        self.assertTrue(any("chogumiSettingsListChrome" in h for h in net_hits), net_hits)
        self.assertTrue(any("chogumiSettingsCardSection" in h for h in net_hits), net_hits)
        self.assertTrue(any("listRowBackground" in h for h in net_hits), net_hits)

    def test_settings_controls_forbid_async_container_update_bindings(self) -> None:
        async_home = """
        struct SettingsHomeProgressView {
            func bad() {
                Task { await container.updateToWatchLimit(5) }
            }
        }
        """
        home_hits = check_file_content("Chogumi/Features/Settings/SettingsHomeProgressView.swift", async_home)
        self.assertTrue(any("container\\.update" in h for h in home_hits), home_hits)
        self.assertTrue(any("container.selectToWatchLimit(" in h for h in home_hits), home_hits)
        self.assertTrue(any("container.selectExploreSearchAll(" in h for h in home_hits), home_hits)
        self.assertTrue(any("列表显示短评" in h for h in home_hits), home_hits)
        self.assertTrue(any("container.selectShowListComments(" in h for h in home_hits), home_hits)

        prefs_hits = check_file_content(
            "Packages/ChogumiKit/Sources/ChogumiData/PreferencesRepository.swift",
            "public struct AppPreferencesSnapshot {}\n",
        )
        self.assertTrue(any("exploreSearchAll" in h for h in prefs_hits), prefs_hits)
        self.assertTrue(any("showListComments" in h for h in prefs_hits), prefs_hits)
        self.assertTrue(any("setShowListComments(" in h for h in prefs_hits), prefs_hits)
        self.assertTrue(any("selectShowListComments(" in h for h in prefs_hits), prefs_hits)
        self.assertTrue(any("encodeNil(forKey: .progressDefaultType)" in h for h in prefs_hits), prefs_hits)
        self.assertTrue(any("contains(.progressDefaultType)" in h for h in prefs_hits), prefs_hits)

        container_hits = check_file_content("Chogumi/App/AppContainer.swift", "final class AppContainer {}\n")
        self.assertTrue(any("func selectShowListComments(" in h for h in container_hits), container_hits)

        async_app = """
        struct SettingsAppearanceView {
            func bad() {
                Task { await container.updateThemeMode(.light) }
            }
        }
        """
        app_hits = check_file_content("Chogumi/Features/Settings/SettingsAppearanceView.swift", async_app)
        self.assertTrue(any("container\\.update" in h for h in app_hits), app_hits)
        self.assertTrue(any("container.selectThemeMode(" in h for h in app_hits), app_hits)


if __name__ == "__main__":
    unittest.main()
