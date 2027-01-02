"""Static contract guards for the iOS 26 Settings suite and 10 curated theme presets."""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

from tools.guards.sources import (
    REPO_ROOT,
    format_violations,
    mask_swift,
    strip_debug_blocks,
)

REQUIRED_TOKENS_BY_FILE: dict[str, list[tuple[str, str]]] = {
    "Packages/ChogumiKit/Sources/ChogumiModel/PreferencesModels.swift": [
        ("public enum ThemePreset:", "ThemePreset enum must live in ChogumiModel"),
        ("public enum AppIcon:", "AppIcon enum must live in ChogumiModel"),
        ("public enum SettingsSection:", "SettingsSection enum must live in ChogumiModel"),
        ("case notifications", "SettingsSection must include .notifications"),
        ("public static func visibleCases(isAuthenticated:", "SettingsSection must expose guest-safe visibleCases(isAuthenticated:)"),
        ("public enum NsfwSwitchState:", "4-state NsfwSwitchState must live in ChogumiModel"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiModel/SystemNotificationsModels.swift": [
        ("public struct NotificationSettings:", "NotificationSettings model must live in ChogumiModel"),
        ("public func noticeRoundOf(", "Community notice round pure state machine must live in ChogumiModel"),
        ("public func messageRoundOf(", "Unread message round pure state machine must live in ChogumiModel"),
        ("public func airingRemindersOf(", "Airing reminder matcher must live in ChogumiModel"),
        ("public func reconcileAiringPostedIds(", "Scheduled-vs-pending airing delivery reconciler must live in ChogumiModel"),
        ("public func plannedAiringNotifications(", "7-day rolling airing notification planner must live in ChogumiModel"),
        ("public func plannedDailyDigestNotifications(", "7-day rolling daily digest planner must live in ChogumiModel"),
        ("public func nextDailyMillisOf(", "DST-safe daily reminder calculator must live in ChogumiModel"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiData/PreferencesRepository.swift": [
        ("public var themePreset: ThemePreset", "AppPreferencesSnapshot must persist themePreset"),
        ("public var exploreSearchAll: Bool", "AppPreferencesSnapshot must persist exploreSearchAll"),
        ("public var showListComments: Bool", "AppPreferencesSnapshot must persist shared showListComments preference"),
        ("public var notifications: NotificationSettings", "AppPreferencesSnapshot must persist notifications settings"),
        ("container.encodeNil(forKey: .progressDefaultType)", "AppPreferencesSnapshot must encode explicit JSON null when progressDefaultType == nil so '全部作品' persists across restarts"),
        ("container.contains(.progressDefaultType)", "AppPreferencesSnapshot must distinguish missing progressDefaultType key (.anime default) from explicit null ('全部作品')"),
        ("public func setThemePreset(", "PreferencesRepository must expose setThemePreset(_:)"),
        ("public func setExploreSearchAll(", "PreferencesRepository must expose setExploreSearchAll(_:)"),
        ("public func setShowListComments(", "PreferencesRepository must expose setShowListComments(_:)"),
        ("public func setCommunityNotifications(", "PreferencesRepository must expose setCommunityNotifications(_:)"),
        ("public func setAiringNotifications(", "PreferencesRepository must expose setAiringNotifications(_:)"),
        ("public final class PreferencesMutationCoordinator", "PreferencesRepository.swift must define synchronous optimistic PreferencesMutationCoordinator"),
        ("public func selectShowListComments(", "PreferencesMutationCoordinator must expose synchronous optimistic selectShowListComments(_:currentSnapshot:)"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiData/SystemNoticeLedger.swift": [
        ("public actor SystemNoticeLedger", "SystemNoticeLedger must be actor-isolated in ChogumiData"),
        ("public func recordRound(", "SystemNoticeLedger must persist community round baseline and deferred ids"),
        ("public func forgetCommunity()", "SystemNoticeLedger must support clearing community baselines on disable or account switch"),
        ("public func markAiringPosted(", "SystemNoticeLedger must record posted airing reminders per account and date"),
        ("public func replaceAiringScheduled(", "SystemNoticeLedger must persist scheduled airing entries for grace-window deduplication"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiData/AiringReminderSource.swift": [
        ("public final class AiringReminderSource:", "AiringReminderSource must live in ChogumiData"),
        ("public func loadLocalSnapshot()", "AiringReminderSource must expose session-pinned zero-network local snapshot"),
        ("public func resolveWatchedActionTarget(", "AiringReminderSource must validate episode match before watched action"),
        ("nsfwControl.showNsfw(", "AiringReminderSource must filter cached .doing collections and watched actions by NsfwControlling"),
        ("advanceResolvedAndWaitOutcome(", "WatchedActionRunner must await EpTapCoordinator.advanceResolvedAndWaitOutcome before releasing background callbacks"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/SystemNotificationsPresentation.swift": [
        ("public enum SystemNotificationIdentifiers", "System notification identifiers must be centralized in ChogumiUI"),
        ("public static func airingEntry(", "SystemNotificationIdentifiers must parse scheduled/delivered airing identifiers for reconciliation"),
        ("public enum SystemNotificationCopy", "System notification copy builders must live in ChogumiUI"),
        ("public enum SystemNotificationPayload", "Session-bound notification payload codec must live in ChogumiUI"),
        ("public enum NotificationSettingsViewPolicy", "Notification settings switch and subtitle policy must live in ChogumiUI"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/DesignTokens.swift": [
        ("public static func preset(_ preset: ThemePreset)", "ChogumiThemePalette must define all 10 curated theme presets"),
        ("public static func contrastRatio(", "ChogumiThemePalette must expose WCAG contrastRatio helper for tests"),
        ("public static func uiAccent(in palette: ChogumiThemePalette)", "ChogumiColors must expose dynamic UIKit accent color for native UITabBar"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/SettingsPresentation.swift": [
        ("public enum SettingsLayoutMetrics", "settings layout geometry constants must live in shared SettingsPresentation.swift"),
        ("public static let rootIconSlotWidth: CGFloat = 26", "SettingsLayoutMetrics must lock 26pt bare root icon slot width"),
        ("public static let rootRowIconTitleSpacing: CGFloat = 14", "SettingsLayoutMetrics must lock 14pt icon-to-title spacing so separators start at 56pt"),
        ("public struct ChogumiSettingsLeadingIcon: View", "shared bare monochrome root leading icon primitive must live in SettingsPresentation.swift"),
        (".symbolRenderingMode(.monochrome)", "ChogumiSettingsLeadingIcon must enforce monochrome SF Symbol rendering"),
        ("func chogumiSettingsListChrome()", "shared Settings list/form chrome modifier must live in SettingsPresentation.swift"),
        ("func chogumiSettingsCardSection()", "shared Settings card background + separator tint + header textCase modifier must live in SettingsPresentation.swift"),
        (".listRowBackground(ChogumiColors.elevated)", "chogumiSettingsCardSection must apply elevated card background"),
        (".listRowSeparatorTint(ChogumiColors.strokeSubtle)", "chogumiSettingsCardSection must apply unified subtle separator tint"),
        (".textCase(nil)", "chogumiSettingsCardSection must disable forced uppercase section headers"),
        ("func chogumiSettingsSeparatorLeading()", "shared separator leading alignment modifier must live in SettingsPresentation.swift"),
        (".alignmentGuide(.listRowSeparatorLeading)", "chogumiSettingsSeparatorLeading must align row dividers to title leading edge"),
        ('"circle.lefthalf.filled"', "SettingsSection.appearance must map to circle.lefthalf.filled"),
        ('"square.stack"', "SettingsSection.homeAndProgress must map to square.stack"),
        ('"bubble.left"', "SettingsSection.ratingsAndCommunity must map to bubble.left"),
        ('"hand.raised"', "SettingsSection.contentFilter must map to hand.raised"),
        ('"bell"', "SettingsSection.notifications must map to bell"),
        ("public enum SettingsCacheSizeFormatting", "cache byte formatting must live in shared SettingsPresentation.swift"),
        ("public enum SettingsAboutCatalog", "About catalog and license texts must live in shared SettingsPresentation.swift"),
        ("public enum SettingsNavigationStackPolicy", "Settings navigation stack transition policy must live in testable SettingsPresentation.swift"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/UpdateSettingsPresentation.swift": [
        ("public enum SettingsUpdateEntryPresentation", "SettingsUpdateEntryPresentation must live in shared UpdateSettingsPresentation.swift"),
        ('"arrow.down.circle"', "SettingsUpdateEntryPresentation root icon must use monochrome outline arrow.down.circle"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/AppIconPresentation.swift": [
        ("public enum AppIconCatalog", "AppIconCatalog single source of truth must live in ChogumiUI"),
        ("public final class AppIconSwitchCoordinator", "Serialized AppIconSwitchCoordinator must live in ChogumiUI"),
    ],
    "Chogumi/App/AppContainer.swift": [
        ("var themePalette: ChogumiThemePalette", "AppContainer must derive live themePalette from persisted preferences"),
        ("func selectThemePreset(", "AppContainer must expose synchronous optimistic selectThemePreset(_:)"),
        ("let appIconCoordinator: AppIconSwitchCoordinator", "AppContainer must own AppIconSwitchCoordinator"),
        ("func selectAppIcon(", "AppContainer must expose selectAppIcon(_:)"),
        ("func selectToWatchLimit(", "AppContainer must expose synchronous optimistic selectToWatchLimit(_:)"),
        ("func selectProgressDefaultType(", "AppContainer must expose synchronous optimistic selectProgressDefaultType(_:)"),
        ("func selectExploreSearchAll(", "AppContainer must expose synchronous optimistic selectExploreSearchAll(_:)"),
        ("func selectShowListComments(", "AppContainer must expose synchronous optimistic selectShowListComments(_:)"),
        ("func selectCoverQuality(", "AppContainer must expose synchronous optimistic selectCoverQuality(_:)"),
        ("func totalImageCacheBytes()", "AppContainer must expose combined 3-tier image cache byte measurement"),
        ("func clearAllImageCaches()", "AppContainer must expose combined 3-tier image cache clearing"),
    ],
    "Chogumi/ChogumiApp.swift": [
        (".environment(\\.chogumiThemePalette, container.themePalette)", "AppRootView must inject live themePalette into the SwiftUI environment"),
        ("@UIApplicationDelegateAdaptor(ChogumiAppDelegate.self)", "ChogumiApp must attach ChogumiAppDelegate so UNUserNotificationCenter.delegate installs before launch finishes"),
        (".backgroundTask(.appRefresh(SystemNotificationIdentifiers.backgroundRefreshTaskId))", "ChogumiApp must register the BGAppRefreshTask handler via SwiftUI .backgroundTask"),
    ],
    "Chogumi/App/ChogumiNotificationDelegate.swift": [
        ("func installAtLaunch()", "ChogumiNotificationDelegate must install delegate and register categories at launch"),
        ("SystemNotificationIdentifiers.markReadActionId", "ChogumiNotificationDelegate must register the mark-read notification action"),
        ("SystemNotificationIdentifiers.markWatchedActionId", "ChogumiNotificationDelegate must register the mark-watched notification action"),
    ],
    "Chogumi/App/SystemNotificationCoordinator.swift": [
        ("AsyncSerialLock()", "SystemNotificationCoordinator must serialize community and airing operations with AsyncSerialLock"),
        ("noticeRoundOf(", "SystemNotificationCoordinator must delegate community decisions to noticeRoundOf"),
        ("messageRoundOf(", "SystemNotificationCoordinator must delegate unread message decisions to messageRoundOf"),
        ("reconcileAiringPostedIds(", "SystemNotificationCoordinator must reconcile fired/dismissed scheduled airing reminders before grace-window catch-up"),
        ("replaceAiringScheduled(", "SystemNotificationCoordinator must persist submitted scheduled airing entries to ledger"),
        ("nsfwPreferenceRepository.observeChanges()", "SystemNotificationCoordinator must reconcile and prune airing reminders when NSFW preference changes"),
        ("plannedAiringNotifications(", "SystemNotificationCoordinator must schedule rolling airing reminders via plannedAiringNotifications"),
        ("plannedDailyDigestNotifications(", "SystemNotificationCoordinator must schedule rolling daily digests via plannedDailyDigestNotifications"),
        ("withUnreadSnapshot(", "SystemNotificationCoordinator must re-verify session ownership via withUnreadSnapshot before committing"),
        ("WatchedActionRunner.runWithTimeout(", "SystemNotificationCoordinator must await watched-action commit via shared WatchedActionRunner"),
        ("payload.sessionGeneration", "SystemNotificationCoordinator must verify payload sessionGeneration before executing actions"),
    ],
    "Chogumi/Info.plist": [
        ("BGTaskSchedulerPermittedIdentifiers", "Info.plist must declare BGTaskSchedulerPermittedIdentifiers for background notification refresh"),
        ("io.github.touhougo.chogumi.notifications.refresh", "Info.plist must include the exact background refresh task identifier"),
        ("UIBackgroundModes", "Info.plist must declare UIBackgroundModes fetch for BGAppRefreshTask"),
    ],
    "Chogumi/Shell/MainShellView.swift": [
        (".environment(\\.chogumiThemePalette, container.themePalette)", "chogumiShellEnvironment must inject live themePalette across UIHostingController boundaries"),
    ],
    "Chogumi/Navigation/AppRouter.swift": [
        ("case settings", "AppRouteDestination must declare independent full-screen .settings route"),
        ("case settingsSection(SettingsSection)", "AppRouteDestination must declare strong-typed .settingsSection route"),
        ("func openSettings()", "AppRouter must expose openSettings() pushing the independent Settings screen"),
        ("SettingsNavigationStackPolicy.pushingSettingsRoot(", "AppRouter.openSettings must delegate duplicate-open prevention to tested SettingsNavigationStackPolicy"),
        ("SettingsNavigationStackPolicy.migratingSettingsSubstackOnCommunityDisabled(", "AppRouter.applyFeatures must delegate Focus-mode Settings stack migration to tested SettingsNavigationStackPolicy"),
    ],
    "Chogumi/Navigation/AppDestinationRegistry.swift": [
        ("SettingsScreen(container: container, router: router)", "AppDestinationRegistry must route .settings to independent SettingsScreen"),
        ("case .settingsSection(let section):", "AppDestinationRegistry must route all four SettingsSection subpages inside the NavigationStack"),
        ("router.openSettings()", "AppDestinationRegistry navigation actions must push independent SettingsScreen via router.openSettings()"),
    ],
    "Chogumi/Shell/PersonalSidebarView.swift": [
        ("router.openSettings()", "PersonalSidebarView settings orb must push independent SettingsScreen via router.openSettings()"),
    ],
    "Chogumi/Shell/NativeTabBarController.swift": [
        ("ChogumiColors.uiAccent(in: themePalette)", "NativeTabBarController must sync live themePalette accent tint to native UITabBar"),
    ],
    "Chogumi/Features/Settings/SettingsScreen.swift": [
        ("SettingsSection.visibleCases(isAuthenticated:", "SettingsScreen must filter root SettingsSection rows by login state (hiding notifications for guests)"),
        ("AppRouteDestination.settingsSection(", "SettingsScreen must push subpages via typed AppRouteDestination.settingsSection"),
        ("AppRouteDestination.settingsNetwork", "SettingsScreen must push Network via typed AppRouteDestination.settingsNetwork"),
        ("AppRouteDestination.settingsUpdate", "SettingsScreen must push Update via typed AppRouteDestination.settingsUpdate"),
        ("AppRouteDestination.settingsAbout", "SettingsScreen must push About via typed AppRouteDestination.settingsAbout"),
        ("UserProfileEditSheet(", "SettingsScreen must reuse UserProfileEditSheet for profile editing"),
        ("SettingsCacheSizeFormatting.format(", "SettingsScreen must format image cache bytes via SettingsCacheSizeFormatting"),
        ("model.clearImageCache()", "SettingsScreen must clear image caches via SettingsViewModel after confirmation"),
        ("retrySessionInitialization()", "SettingsScreen must preserve session initializationError retry"),
        (".chogumiSettingsListChrome()", "SettingsScreen must apply shared chogumiSettingsListChrome()"),
        (".chogumiSettingsCardSection()", "SettingsScreen sections must apply shared chogumiSettingsCardSection()"),
        (".chogumiSettingsSeparatorLeading()", "SettingsScreen icon/avatar rows must align separators via chogumiSettingsSeparatorLeading()"),
        ("ChogumiSettingsLeadingIcon(", "SettingsScreen rows must render bare monochrome ChogumiSettingsLeadingIcon"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SettingsScreen Form must enable soft top scroll edge feathering"),
        ('"偏好"', "SettingsScreen must render the 偏好 section header"),
        ('"连接与通知"', "SettingsScreen must render the 连接与通知 section header"),
        ('"支持与存储"', "SettingsScreen must render the 支持与存储 section header"),
        ('"person.crop.circle"', "SettingsScreen guest login row must use person.crop.circle"),
        ('"globe"', "SettingsScreen network row must use globe"),
        ('"trash"', "SettingsScreen image cache row must use trash"),
        ('"info.circle"', "SettingsScreen about row must use info.circle"),
        ('"rectangle.portrait.and.arrow.right"', "SettingsScreen sign-out row must use rectangle.portrait.and.arrow.right"),
    ],
    "Chogumi/Features/Settings/SettingsNotificationsView.swift": [
        ("NotificationSettingsViewPolicy.effectiveCommunityOn(", "SettingsNotificationsView must derive community toggle state from NotificationSettingsViewPolicy"),
        ("NotificationSettingsViewPolicy.effectiveAiringOn(", "SettingsNotificationsView must derive airing toggle state from NotificationSettingsViewPolicy"),
        ("CommunityCheckInterval.allCases", "SettingsNotificationsView must expose all CommunityCheckInterval options"),
        ("AiringReminderMode.allCases", "SettingsNotificationsView must expose all AiringReminderMode options"),
        ("SettingsNotificationTimeFormatting.date(", "SettingsNotificationsView must convert dailyMinute via SettingsNotificationTimeFormatting"),
        ("displayedComponents: .hourAndMinute", "SettingsNotificationsView must use native SwiftUI DatePicker(.hourAndMinute) for daily digest time"),
        (".chogumiSettingsListChrome()", "SettingsNotificationsView must apply shared chogumiSettingsListChrome()"),
        (".chogumiSettingsCardSection()", "SettingsNotificationsView sections must apply shared chogumiSettingsCardSection()"),
        (".chogumiSettingsSeparatorLeading()", "SettingsNotificationsView icon rows must align separators via chogumiSettingsSeparatorLeading()"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SettingsNotificationsView Form must enable soft top scroll edge feathering"),
        ("container.selectCommunityCheckInterval(", "SettingsNotificationsView must update interval synchronously via container.selectCommunityCheckInterval"),
        ("container.selectAiringReminderMode(", "SettingsNotificationsView must update airing mode synchronously via container.selectAiringReminderMode"),
        ("container.selectAiringDailyMinute(", "SettingsNotificationsView must update daily minute synchronously via container.selectAiringDailyMinute"),
    ],
    "Chogumi/Features/Settings/SettingsAppearanceView.swift": [
        ("ThemePreset.allCases", "SettingsAppearanceView must present all 10 ThemePreset swatches"),
        ("ChogumiThemePalette.preset(", "SettingsAppearanceView must resolve swatch colors from ChogumiThemePalette.preset"),
        ("AppIconCatalog.allSpecs", "SettingsAppearanceView must present all 5 AppIcon choices from AppIconCatalog.allSpecs"),
        ("container.selectAppIcon(", "SettingsAppearanceView must switch app icons via container.selectAppIcon"),
        ("ReadingTextSize.allCases", "SettingsAppearanceView must expose ReadingTextSize control"),
        ("CoverQuality.allCases", "SettingsAppearanceView must expose CoverQuality control"),
        (".chogumiSettingsListChrome()", "SettingsAppearanceView must apply shared chogumiSettingsListChrome()"),
        (".chogumiSettingsCardSection()", "SettingsAppearanceView sections must apply shared chogumiSettingsCardSection()"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SettingsAppearanceView must enable soft top scroll edge feathering"),
        ("container.selectThemeMode(", "SettingsAppearanceView segmented Picker must update themeMode synchronously to prevent _UILiquidLensView snap-back"),
        ("container.selectReadingTextSize(", "SettingsAppearanceView segmented Picker must update readingTextSize synchronously"),
        ("container.selectCoverQuality(", "SettingsAppearanceView segmented Picker must update coverQuality synchronously"),
    ],
    "Chogumi/Features/Settings/SettingsHomeProgressView.swift": [
        ("ToWatchLimit.options", "SettingsHomeProgressView must use ToWatchLimit.options"),
        ("SubjectType.contentDomains", "SettingsHomeProgressView must list SubjectType.contentDomains"),
        (".chogumiSettingsListChrome()", "SettingsHomeProgressView must apply shared chogumiSettingsListChrome()"),
        (".chogumiSettingsCardSection()", "SettingsHomeProgressView sections must apply shared chogumiSettingsCardSection()"),
        (".chogumiSettingsSeparatorLeading()", "SettingsHomeProgressView icon rows must align separators via chogumiSettingsSeparatorLeading()"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SettingsHomeProgressView must enable soft top scroll edge feathering"),
        ("container.selectToWatchLimit(", "SettingsHomeProgressView segmented Picker must update toWatchLimit synchronously to prevent _UILiquidLensView snap-back"),
        ("container.selectProgressDefaultType(", "SettingsHomeProgressView must update progressDefaultType synchronously"),
        ("container.selectExploreSearchAll(", "SettingsHomeProgressView must update exploreSearchAll synchronously"),
        ('"列表显示短评"', "SettingsHomeProgressView must expose the shared 列表显示短评 toggle"),
        ("container.selectShowListComments(", "SettingsHomeProgressView must update showListComments synchronously"),
    ],
    "Chogumi/Features/Settings/SettingsRatingsCommunityView.swift": [
        ("snapshot.features", "SettingsRatingsCommunityView must derive dependent toggle enablement from AppFeatures"),
        ("features.publicRatings", "SettingsRatingsCommunityView must gate Cover Scores on features.publicRatings"),
        ("features.community", "SettingsRatingsCommunityView must gate Friend Marks on features.community"),
        (".chogumiSettingsListChrome()", "SettingsRatingsCommunityView must apply shared chogumiSettingsListChrome()"),
        (".chogumiSettingsCardSection()", "SettingsRatingsCommunityView sections must apply shared chogumiSettingsCardSection()"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SettingsRatingsCommunityView must enable soft top scroll edge feathering"),
        ("container.selectShowPublicRatings(", "SettingsRatingsCommunityView Toggle must update showPublicRatings synchronously"),
        ("container.selectExperienceMode(", "SettingsRatingsCommunityView Toggle must update experienceMode synchronously"),
    ],
    "Chogumi/Features/Settings/ContentSettingsViewModel.swift": [
        ("NsfwSwitchState", "ContentSettingsViewModel must use the 4-state NsfwSwitchState model"),
        ("nsfwPreferenceRepository", "ContentSettingsViewModel must read/write via NsfwPreferenceRepository"),
        ("ownsNsfw(", "ContentSettingsViewModel must gate async NSFW callbacks by session + round ownership"),
        ("func startSessionObserver()", "ContentSettingsViewModel must allow restarting session observation after storage initialization failure"),
        ("func ensureSessionObserver()", "ContentSettingsViewModel must recover session observation when session state restores"),
        ("allowNsfw: value", "ContentSettingsViewModel.setShowNsfw must optimistically update allowNsfw synchronously"),
        ("nsfwState = .editable(optimisticPreference, isPending: true)", "ContentSettingsViewModel.setShowNsfw must apply optimisticPreference synchronously while pending"),
    ],
    "Chogumi/Features/Settings/SettingsContentFilterView.swift": [
        ("AppRouteDestination.settingsMutedGroups", "SettingsContentFilterView must push MutedGroups via typed AppRouteDestination"),
        ("AppRouteDestination.settingsBlockedUsers", "SettingsContentFilterView must push BlockedUsers via typed AppRouteDestination"),
        ("ensureSessionObserver()", "SettingsContentFilterView must reattach session observation when session state restores"),
        (".chogumiSettingsListChrome()", "SettingsContentFilterView must apply shared chogumiSettingsListChrome()"),
        (".chogumiSettingsCardSection()", "SettingsContentFilterView sections must apply shared chogumiSettingsCardSection()"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SettingsContentFilterView must enable soft top scroll edge feathering"),
    ],
    "Chogumi/Features/Settings/MutedGroupsViewModel.swift": [
        ("tokenStore.sessions()", "MutedGroupsViewModel must observe TokenStore.sessions() for exact session generation tracking"),
        ("expectedSession: session", "MutedGroupsViewModel unmute must pass the bound active session to prevent cross-account leaks"),
        ("func applySession(", "MutedGroupsViewModel must cancel tasks and reset on session change"),
        ("func startSessionObserver()", "MutedGroupsViewModel must allow restarting session observation after storage initialization failure"),
        ("func ensureSessionObserver()", "MutedGroupsViewModel must recover session observation when session state restores"),
    ],
    "Chogumi/Features/Settings/MutedGroupsSettingsView.swift": [
        (".chogumiSettingsListChrome()", "MutedGroupsSettingsView must apply shared chogumiSettingsListChrome()"),
        (".chogumiSettingsCardSection()", "MutedGroupsSettingsView sections must apply shared chogumiSettingsCardSection()"),
        (".chogumiSettingsSeparatorLeading()", "MutedGroupsSettingsView must align list separators to the title leading edge via chogumiSettingsSeparatorLeading()"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "MutedGroupsSettingsView must enable soft top scroll edge feathering"),
        ("ensureSessionObserver()", "MutedGroupsSettingsView must reattach session observation when session state restores"),
    ],
    "Chogumi/Features/Settings/BlockedUsersViewModel.swift": [
        ("tokenStore.sessions()", "BlockedUsersViewModel must observe TokenStore.sessions() for exact session generation tracking"),
        ("expectedSession: session", "BlockedUsersViewModel reads and unblocks must pass the bound active session to prevent cross-account leaks"),
        ("func applySession(", "BlockedUsersViewModel must cancel tasks and reset on session change"),
        ("func startSessionObserver()", "BlockedUsersViewModel must allow restarting session observation after storage initialization failure"),
        ("func ensureSessionObserver()", "BlockedUsersViewModel must recover session observation when session state restores"),
        ("invalidateInFlightLoad()", "BlockedUsersViewModel must invalidate in-flight list refreshes when an unblock succeeds"),
    ],
    "Chogumi/Features/Settings/BlockedUsersSettingsView.swift": [
        (".chogumiSettingsListChrome()", "BlockedUsersSettingsView must apply shared chogumiSettingsListChrome()"),
        (".chogumiSettingsCardSection()", "BlockedUsersSettingsView sections must apply shared chogumiSettingsCardSection()"),
        (".chogumiSettingsSeparatorLeading()", "BlockedUsersSettingsView must align list separators to the title leading edge via chogumiSettingsSeparatorLeading()"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "BlockedUsersSettingsView must enable soft top scroll edge feathering"),
        ("ensureSessionObserver()", "BlockedUsersSettingsView must reattach session observation when session state restores"),
    ],
    "Chogumi/Features/Settings/SettingsNetworkView.swift": [
        (".chogumiSettingsListChrome()", "SettingsNetworkView must apply shared chogumiSettingsListChrome()"),
        (".chogumiSettingsCardSection()", "SettingsNetworkView sections must apply shared chogumiSettingsCardSection()"),
        (".chogumiSettingsSeparatorLeading()", "SettingsNetworkView icon rows must align separators via chogumiSettingsSeparatorLeading()"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SettingsNetworkView must enable soft top scroll edge feathering"),
    ],
    "Chogumi/Features/Settings/SettingsUpdateView.swift": [
        (".chogumiSettingsListChrome()", "SettingsUpdateView must apply shared chogumiSettingsListChrome()"),
        (".chogumiSettingsCardSection()", "SettingsUpdateView sections must apply shared chogumiSettingsCardSection()"),
        (".chogumiSettingsSeparatorLeading()", "SettingsUpdateView icon rows must align separators via chogumiSettingsSeparatorLeading()"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SettingsUpdateView must enable soft top scroll edge feathering"),
    ],
    "Chogumi/Features/Settings/SettingsAboutView.swift": [
        ("AppIconCatalog.spec(for: container.currentAppIcon)", "SettingsAboutView hero must render the live selected Chogumi app icon"),
        ("SettingsAboutCatalog", "SettingsAboutView must source legal/attribution rows from SettingsAboutCatalog"),
        ("SettingsLicenseDetailSheet", "SettingsAboutView must allow reading license notices in-app"),
        (".chogumiSettingsListChrome()", "SettingsAboutView must apply shared chogumiSettingsListChrome()"),
        (".chogumiSettingsCardSection()", "SettingsAboutView card sections must apply shared chogumiSettingsCardSection()"),
        (".chogumiSettingsSeparatorLeading()", "SettingsAboutView license icon rows must align separators via chogumiSettingsSeparatorLeading()"),
        (".scrollEdgeEffectStyle(.soft, for: .top)", "SettingsAboutView must enable soft top scroll edge feathering"),
    ],
    "Chogumi.xcodeproj/project.pbxproj": [
        ("ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;", "Xcode project must designate AppIcon as the primary app icon"),
        ("ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES", "Xcode project must declare ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES"),
        ("AppIconSakuraRainbow", "Xcode project must register AppIconSakuraRainbow alternate icon"),
        ("AppIconTvNavy", "Xcode project must register AppIconTvNavy alternate icon"),
        ("AppIconTvPink", "Xcode project must register AppIconTvPink alternate icon"),
        ("AppIconTvOnPink", "Xcode project must register AppIconTvOnPink alternate icon"),
    ],
}

APP_ICON_BUNDLES: list[tuple[str, str]] = [
    ("AppIcon", "AppIconPreviewSakuraPink"),
    ("AppIconSakuraRainbow", "AppIconPreviewSakuraRainbow"),
    ("AppIconTvNavy", "AppIconPreviewTvNavy"),
    ("AppIconTvPink", "AppIconPreviewTvPink"),
    ("AppIconTvOnPink", "AppIconPreviewTvOnPink"),
]

FORBIDDEN_PATTERNS_BY_FILE: dict[str, list[tuple[re.Pattern[str], str]]] = {
    "Packages/ChogumiKit/Sources/ChogumiUI/SettingsPresentation.swift": [
        (re.compile(r"\browIconBoxSize\b"), "colored icon-box size constant is forbidden; use bare monochrome ChogumiSettingsLeadingIcon"),
        (re.compile(r"\browIconCornerRadius\b"), "colored icon-box corner radius constant is forbidden; use bare monochrome ChogumiSettingsLeadingIcon"),
        (re.compile(r'"(?:paintpalette|slider\.horizontal\.3|sparkles|bell\.badge)"'), "SettingsSection.systemImage must use the approved monochrome symbols (circle.lefthalf.filled / square.stack / bubble.left / hand.raised / bell)"),
    ],
    "Packages/ChogumiKit/Sources/ChogumiUI/UpdateSettingsPresentation.swift": [
        (re.compile(r'"arrow\.down\.circle\.fill"'), "SettingsUpdateEntryPresentation root icon must remain outline arrow.down.circle rather than filled"),
    ],
    "Chogumi/Shell/MainShellView.swift": [
        (re.compile(r"\bisSettingsPresented\b"), "Settings must be pushed as an independent full-screen route, not a floating modal sheet"),
        (re.compile(r"\bSettingsSheetView\b"), "SettingsSheetView floating modal sheet is forbidden; push SettingsScreen instead"),
    ],
    "Chogumi/Features/Settings/SettingsScreen.swift": [
        (re.compile(r"\bNavigationStack\b"), "SettingsScreen is pushed inside the tab NavigationStack and must not nest another NavigationStack"),
        (re.compile(r"\.failureNoticeHost\("), "SettingsScreen must rely on the root failureNoticeHost instead of mounting a duplicate host"),
        (re.compile(r"\bsettingsIconBox\b"), "colored rounded-square settingsIconBox is forbidden; use bare monochrome ChogumiSettingsLeadingIcon"),
        (re.compile(r"\bChogumiColors\.dangerSoft\b"), "SettingsScreen sign-out row must use bare destructive icon without dangerSoft box"),
        (re.compile(r'"同步追番进度与收藏记录"'), "SettingsScreen guest login row must stay single-line without legacy subtitle clutter"),
        (re.compile(r"\.listRowBackground\s*\(\s*ChogumiColors\.elevated\s*\)"), "SettingsScreen must apply shared .chogumiSettingsCardSection() instead of raw .listRowBackground(ChogumiColors.elevated)"),
        (re.compile(r'"网页会话"'), "SettingsScreen must not include a Web Session / Cookie detection row"),
        (re.compile(r"\bwebSessionRepository\b"), "SettingsScreen must not perform Web Session Cookie status checks"),
        (re.compile(r"\bWebSessionBridge\b"), "SettingsScreen must not embed a Web Session Cookie login bridge"),
        (re.compile(r'"[^"]*\s条"'), "SettingsScreen root category rows must not display trailing item counts"),
        (re.compile(r'"[^"]*\s项"'), "SettingsScreen root category rows must not display trailing item counts"),
    ],
    "Chogumi/Features/Settings/SettingsNotificationsView.swift": [
        (re.compile(r"\bNavigationStack\b"), "SettingsNotificationsView is pushed inside the tab NavigationStack and must not nest another NavigationStack"),
        (re.compile(r"\.failureNoticeHost\("), "SettingsNotificationsView must rely on the root failureNoticeHost"),
        (re.compile(r"\.font\(\s*\.system\(\s*size:"), "SettingsNotificationsView must use Dynamic Type ChogumiTypography tokens instead of fixed font sizes"),
        (re.compile(r"\bcontainer\.update[A-Z]\w*\s*\("), "SettingsNotificationsView must use synchronous container.select* methods instead of async container.update* in bindings"),
        (re.compile(r"\bsettingsIconBox\b"), "colored rounded-square settingsIconBox is forbidden"),
        (re.compile(r"\.listRowBackground\s*\(\s*ChogumiColors\.elevated\s*\)"), "SettingsNotificationsView must apply shared .chogumiSettingsCardSection() instead of raw .listRowBackground(ChogumiColors.elevated)"),
    ],
    "Chogumi/Features/Settings/SettingsHomeProgressView.swift": [
        (re.compile(r"\bcontainer\.update[A-Z]\w*\s*\("), "SettingsHomeProgressView must use synchronous container.select* methods so segmented Picker never snaps back"),
        (re.compile(r"\bsettingsIconBox\b"), "colored rounded-square settingsIconBox is forbidden"),
        (re.compile(r"\.listRowBackground\s*\(\s*ChogumiColors\.elevated\s*\)"), "SettingsHomeProgressView must apply shared .chogumiSettingsCardSection() instead of raw .listRowBackground(ChogumiColors.elevated)"),
    ],
    "Chogumi/Features/Settings/SettingsAppearanceView.swift": [
        (re.compile(r"\bcontainer\.update[A-Z]\w*\s*\("), "SettingsAppearanceView must use synchronous container.select* methods so segmented Pickers never snap back"),
        (re.compile(r"\bsettingsIconBox\b"), "colored rounded-square settingsIconBox is forbidden"),
        (re.compile(r"\.listRowBackground\s*\(\s*ChogumiColors\.elevated\s*\)"), "SettingsAppearanceView must apply shared .chogumiSettingsCardSection() instead of raw .listRowBackground(ChogumiColors.elevated)"),
    ],
    "Chogumi/Features/Settings/SettingsRatingsCommunityView.swift": [
        (re.compile(r"\bcontainer\.update[A-Z]\w*\s*\("), "SettingsRatingsCommunityView must use synchronous container.select* methods so Toggles never snap back"),
        (re.compile(r"\bsettingsIconBox\b"), "colored rounded-square settingsIconBox is forbidden"),
        (re.compile(r"\.listRowBackground\s*\(\s*ChogumiColors\.elevated\s*\)"), "SettingsRatingsCommunityView must apply shared .chogumiSettingsCardSection() instead of raw .listRowBackground(ChogumiColors.elevated)"),
    ],
    "Chogumi/Features/Settings/SettingsContentFilterView.swift": [
        (re.compile(r"\bsettingsIconBox\b"), "colored rounded-square settingsIconBox is forbidden"),
        (re.compile(r"\.listRowBackground\s*\(\s*ChogumiColors\.elevated\s*\)"), "SettingsContentFilterView must apply shared .chogumiSettingsCardSection() instead of raw .listRowBackground(ChogumiColors.elevated)"),
    ],
    "Chogumi/Features/Settings/MutedGroupsSettingsView.swift": [
        (re.compile(r"\bsettingsIconBox\b"), "colored rounded-square settingsIconBox is forbidden"),
        (re.compile(r"\.listRowBackground\s*\(\s*ChogumiColors\.elevated\s*\)"), "MutedGroupsSettingsView must apply shared .chogumiSettingsCardSection() instead of raw .listRowBackground(ChogumiColors.elevated)"),
    ],
    "Chogumi/Features/Settings/BlockedUsersSettingsView.swift": [
        (re.compile(r"\bsettingsIconBox\b"), "colored rounded-square settingsIconBox is forbidden"),
        (re.compile(r"\.listRowBackground\s*\(\s*ChogumiColors\.elevated\s*\)"), "BlockedUsersSettingsView must apply shared .chogumiSettingsCardSection() instead of raw .listRowBackground(ChogumiColors.elevated)"),
    ],
    "Chogumi/Features/Settings/SettingsNetworkView.swift": [
        (re.compile(r"\bsettingsIconBox\b"), "colored rounded-square settingsIconBox is forbidden"),
        (re.compile(r"\.listRowBackground\s*\(\s*ChogumiColors\.elevated\s*\)"), "SettingsNetworkView must apply shared .chogumiSettingsCardSection() instead of raw .listRowBackground(ChogumiColors.elevated)"),
    ],
    "Chogumi/Features/Settings/SettingsUpdateView.swift": [
        (re.compile(r"\bsettingsIconBox\b"), "colored rounded-square settingsIconBox is forbidden"),
        (re.compile(r"\.listRowBackground\s*\(\s*ChogumiColors\.elevated\s*\)"), "SettingsUpdateView must apply shared .chogumiSettingsCardSection() instead of raw .listRowBackground(ChogumiColors.elevated)"),
    ],
    "Chogumi/Features/Settings/SettingsAboutView.swift": [
        (re.compile(r"\bsettingsIconBox\b"), "colored rounded-square settingsIconBox is forbidden"),
        (re.compile(r"\.listRowBackground\s*\(\s*ChogumiColors\.elevated\s*\)"), "SettingsAboutView card sections must apply shared .chogumiSettingsCardSection() instead of raw .listRowBackground(ChogumiColors.elevated)"),
    ],
}


def check_device_support(project: str) -> list[str]:
    """设备族统一由项目设置，主应用独立声明两种设备的旋转方向。"""
    violations = []
    phone = {"UIInterfaceOrientationPortrait", "UIInterfaceOrientationLandscapeLeft",
             "UIInterfaceOrientationLandscapeRight"}
    pad = phone | {"UIInterfaceOrientationPortraitUpsideDown"}
    configs = re.findall(r"isa = XCBuildConfiguration;(.*?)\n\s*name = (Debug|Release);", project, re.S)
    seen = set()
    for block, name in configs:
        settings = dict(re.findall(r'^\s*(\w+) = "?([^";\n]+)"?;', block, re.M))
        bundle = settings.get("PRODUCT_BUNDLE_IDENTIFIER", "project")
        seen.add((bundle, name))
        family = settings.get("TARGETED_DEVICE_FAMILY")
        if family != ("1,2" if bundle == "project" else None):
            violations.append(f"{bundle} {name}: 主应用和小组件须继承项目的 iPhone、iPad 设备族")
        if bundle == "io.github.touhougo.chogumi":
            for device, expected in (("iPhone", phone), ("iPad", pad)):
                key = f"INFOPLIST_KEY_UISupportedInterfaceOrientations_{device}"
                if set(settings.get(key, "").split()) != expected:
                    violations.append(f"{name}: {device} 旋转方向与全屏约定不符")
    for bundle in ("project", "io.github.touhougo.chogumi", "io.github.touhougo.chogumi.widgets"):
        for name in ("Debug", "Release"):
            if (bundle, name) not in seen:
                violations.append(f"缺少 {bundle} 的 {name} 配置")
    return violations


def check_file_content(rel: str, text: str) -> list[str]:
    violations: list[str] = []
    prod_code = (
        text
        if rel.endswith(".plist") or rel.endswith(".pbxproj")
        else mask_swift(strip_debug_blocks(text), keep_strings=True)
    )

    if rel == "Chogumi.xcodeproj/project.pbxproj":
        violations.extend(check_device_support(text))

    for token, reason in REQUIRED_TOKENS_BY_FILE.get(rel, []):
        if token not in prod_code:
            violations.append(f"{rel}: missing required `{token}` ({reason})")

    for pattern, reason in FORBIDDEN_PATTERNS_BY_FILE.get(rel, []):
        if pattern.search(prod_code):
            violations.append(f"{rel}: forbidden pattern `{pattern.pattern}` ({reason})")

    return violations


def check_app_icon_bundles(repo_root: Path) -> list[str]:
    violations: list[str] = []
    icons_root = repo_root / "Chogumi/Resources/AppIcons"
    assets_root = repo_root / "Chogumi/Resources/Assets.xcassets"

    for bundle_name, preview_name in APP_ICON_BUNDLES:
        bundle_dir = icons_root / f"{bundle_name}.icon"
        icon_json_path = bundle_dir / "icon.json"
        if not icon_json_path.exists():
            violations.append(f"Chogumi/Resources/AppIcons/{bundle_name}.icon/icon.json: missing Icon Composer bundle")
        else:
            try:
                doc = json.loads(icon_json_path.read_text(encoding="utf-8"))
            except json.JSONDecodeError as exc:
                violations.append(f"{icon_json_path.relative_to(repo_root)}: invalid JSON ({exc})")
                doc = {}
            groups = doc.get("groups", [])
            if not groups:
                violations.append(f"{icon_json_path.relative_to(repo_root)}: groups must be non-empty")
            fill_specs = doc.get("fill-specializations", [])
            if not any(spec.get("appearance") == "dark" for spec in fill_specs if isinstance(spec, dict)):
                violations.append(f"{icon_json_path.relative_to(repo_root)}: missing dark fill specialization")
            assets_dir = bundle_dir / "Assets"
            for group in groups:
                for layer in group.get("layers", []):
                    for image_name in [layer.get("image-name")] + [
                        spec.get("value")
                        for spec in layer.get("image-name-specializations", [])
                        if isinstance(spec, dict)
                    ]:
                        if image_name and not (assets_dir / image_name).exists():
                            violations.append(
                                f"Chogumi/Resources/AppIcons/{bundle_name}.icon/Assets/{image_name}: missing referenced vector asset"
                            )

        imageset_dir = assets_root / f"{preview_name}.imageset"
        contents_path = imageset_dir / "Contents.json"
        if not contents_path.exists():
            violations.append(f"Chogumi/Resources/Assets.xcassets/{preview_name}.imageset/Contents.json: missing preview imageset")
        else:
            try:
                contents = json.loads(contents_path.read_text(encoding="utf-8"))
            except json.JSONDecodeError as exc:
                violations.append(f"{contents_path.relative_to(repo_root)}: invalid JSON ({exc})")
                contents = {}
            images = contents.get("images", [])
            has_dark = False
            for entry in images:
                fname = entry.get("filename")
                if not fname or not (imageset_dir / fname).exists():
                    violations.append(
                        f"Chogumi/Resources/Assets.xcassets/{preview_name}.imageset/{fname}: missing preview PNG"
                    )
                for app in entry.get("appearances", []):
                    if app.get("appearance") == "luminosity" and app.get("value") == "dark":
                        has_dark = True
            if not has_dark:
                violations.append(
                    f"Chogumi/Resources/Assets.xcassets/{preview_name}.imageset: missing dark luminosity preview variant"
                )

    return violations


def run(repo_root: Path = REPO_ROOT) -> list[str]:
    violations: list[str] = []
    tracked = sorted(set(REQUIRED_TOKENS_BY_FILE) | set(FORBIDDEN_PATTERNS_BY_FILE))
    for rel in tracked:
        path = repo_root / rel
        if not path.exists():
            violations.append(f"{rel}: required file does not exist")
            continue
        violations.extend(check_file_content(rel, path.read_text(encoding="utf-8")))
    violations.extend(check_app_icon_bundles(repo_root))
    return violations


def main() -> int:
    violations = run()
    if violations:
        print(format_violations("settings_suite", violations), file=sys.stderr)
        return 1
    print("[guard:settings_suite] OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
