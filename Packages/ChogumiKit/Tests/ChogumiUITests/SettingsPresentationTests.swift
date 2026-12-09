import ChogumiModel
import ChogumiUI
import SwiftUI
import Testing

struct SettingsPresentationTests {
    @Test
    func allTenThemePresetsPreservePureBlackDarkWarmLightAndMeetWcagContrast() {
        let defaultLight = ChogumiThemeColorRamp.defaultLight
        let defaultDark = ChogumiThemeColorRamp.defaultDark

        for preset in ThemePreset.allCases {
            let palette = ChogumiThemePalette.preset(preset)

            // Every preset preserves warm light canvas and pure black dark canvas + neutral charcoal elevated surface.
            #expect(palette.light.canvas == defaultLight.canvas)
            #expect(palette.light.elevated == defaultLight.elevated)
            #expect(palette.dark.canvas == defaultDark.canvas)
            #expect(palette.dark.elevated == defaultDark.elevated)
            #expect(palette.dark.canvas.red == 0)
            #expect(palette.dark.canvas.green == 0)
            #expect(palette.dark.canvas.blue == 0)

            // WCAG AA >= 4.5:1 across canvas, elevated surface, and onAccent foreground in both light and dark modes.
            let lightOnCanvas = ChogumiThemePalette.contrastRatio(foreground: palette.light.accent, background: palette.light.canvas)
            let lightOnElevated = ChogumiThemePalette.contrastRatio(foreground: palette.light.accent, background: palette.light.elevated)
            let lightOnAccent = ChogumiThemePalette.contrastRatio(foreground: palette.light.onAccent, background: palette.light.accent)

            let darkOnCanvas = ChogumiThemePalette.contrastRatio(foreground: palette.dark.accent, background: palette.dark.canvas)
            let darkOnElevated = ChogumiThemePalette.contrastRatio(foreground: palette.dark.accent, background: palette.dark.elevated)
            let darkOnAccent = ChogumiThemePalette.contrastRatio(foreground: palette.dark.onAccent, background: palette.dark.accent)

            #expect(lightOnCanvas >= 4.5)
            #expect(lightOnElevated >= 4.5)
            #expect(lightOnAccent >= 4.5)
            #expect(darkOnCanvas >= 4.5)
            #expect(darkOnElevated >= 4.5)
            #expect(darkOnAccent >= 4.5)
        }
    }

    @Test
    func allPresetsAndSectionsHaveDistinctLocalizedLabelsAndApprovedMonochromeSymbols() {
        let presetLabels = ThemePreset.allCases.map(PreferencesAndStatsDisplayText.label(for:))
        #expect(Set(presetLabels).count == ThemePreset.allCases.count)
        #expect(presetLabels.allSatisfy { !$0.isEmpty })

        for section in SettingsSection.allCases {
            #expect(!section.title.isEmpty)
            #expect(!section.systemImage.isEmpty)
        }

        #expect(SettingsSection.appearance.systemImage == "circle.lefthalf.filled")
        #expect(SettingsSection.homeAndProgress.systemImage == "square.stack")
        #expect(SettingsSection.ratingsAndCommunity.systemImage == "bubble.left")
        #expect(SettingsSection.contentFilter.systemImage == "hand.raised")
        #expect(SettingsSection.notifications.systemImage == "bell")
    }

    @Test
    func preferenceAndConnectionSlicesFollowAuthenticationState() {
        let guestVisible = SettingsSection.visibleCases(isAuthenticated: false)
        #expect(
            SettingsSection.preferenceSections(from: guestVisible) == [
                .appearance,
                .homeAndProgress,
                .ratingsAndCommunity,
                .contentFilter,
            ]
        )
        #expect(SettingsSection.connectionSections(from: guestVisible).isEmpty)

        let signedInVisible = SettingsSection.visibleCases(isAuthenticated: true)
        #expect(
            SettingsSection.preferenceSections(from: signedInVisible) == [
                .appearance,
                .homeAndProgress,
                .ratingsAndCommunity,
                .contentFilter,
            ]
        )
        #expect(SettingsSection.connectionSections(from: signedInVisible) == [.notifications])
    }

    @MainActor
    @Test
    func leadingIconSlotAndSeparatorLeadingAlignAtTitleEdge() {
        final class MeasurementBox: @unchecked Sendable {
            var iconSize: CGSize = .zero
            var separatorLeading: CGFloat = -1
        }

        struct SeparatorProbeLayout: Layout {
            let box: MeasurementBox

            func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
                if let iconView = subviews.first {
                    let iconSize = iconView.sizeThatFits(.unspecified)
                    if subviews.count > 1 {
                        let rowDimensions = subviews[1].dimensions(
                            in: ProposedViewSize(width: 360, height: 54)
                        )
                        box.iconSize = iconSize
                        box.separatorLeading = rowDimensions[.listRowSeparatorLeading]
                    }
                }
                return CGSize(width: 360, height: 54)
            }

            func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {}
        }

        let box = MeasurementBox()
        let probe = SeparatorProbeLayout(box: box) {
            ChogumiSettingsLeadingIcon(systemName: SettingsSection.appearance.systemImage)

            HStack(spacing: SettingsLayoutMetrics.rootRowIconTitleSpacing) {
                ChogumiSettingsLeadingIcon(systemName: SettingsSection.appearance.systemImage)

                Text(verbatim: SettingsSection.appearance.title)
                    .chogumiSettingsSeparatorLeading()

                Spacer()
            }
        }

        let renderer = ImageRenderer(content: probe)
        _ = renderer.cgImage

        #expect(SettingsLayoutMetrics.rootIconSlotWidth == 26)
        #expect(SettingsLayoutMetrics.rootRowIconTitleSpacing == 14)
        #expect(SettingsLayoutMetrics.profileAvatarSize == 44)
        #expect(box.iconSize == CGSize(width: 26, height: 26))
        // 26pt bare icon slot + 14pt spacing = 40pt inside row content (56pt from 16pt card leading edge).
        #expect(box.separatorLeading == 40)
    }

    @Test
    func cacheSizeFormattingHandlesZeroNegativeAndPositiveBytes() {
        #expect(SettingsCacheSizeFormatting.format(bytes: 0) == "0 MB")
        #expect(SettingsCacheSizeFormatting.format(bytes: -128) == "0 MB")
        let formattedMB = SettingsCacheSizeFormatting.format(bytes: 12 * 1024 * 1024)
        #expect(!formattedMB.isEmpty)
        #expect(formattedMB != "0 MB")
    }

    @Test
    func aboutCatalogContainsGplAndRuntimeAttributions() {
        #expect(SettingsAboutCatalog.licenses.contains { $0.id == "gpl-3.0" })
        #expect(SettingsAboutCatalog.licenses.contains { $0.id == "cc-by-4.0" })
        #expect(SettingsAboutCatalog.thirdPartyNotices.contains { $0.id == "bangumi-data" })
        #expect(SettingsAboutCatalog.thirdPartyNotices.contains { $0.id == "simple-icons" })
        #expect(SettingsAboutCatalog.thirdPartyNotices.contains { $0.id == "bangumi-smileys" })
        #expect(SettingsAboutCatalog.ownerHomepageURL.scheme == "https")
    }

    @Test
    func decodedImageMemoryCacheClearAllResetsByteCount() {
        DecodedImageMemoryCache.shared.clearAll()
        #expect(DecodedImageMemoryCache.shared.totalMemoryBytes == 0)
    }

    private enum SampleRoute: Equatable {
        case subject(Int)
        case topic(Int)
        case group(String)
        case user(String)
        case settings
        case settingsSection(SettingsSection)
        case settingsAbout
        case settingsMutedGroups

        var requiresCommunity: Bool {
            switch self {
            case .topic, .group: true
            case .subject, .user, .settings, .settingsSection, .settingsAbout, .settingsMutedGroups: false
            }
        }
    }

    @Test
    func pushingSettingsRootPreventsDuplicateConsecutivePush() {
        let fromEmpty = SettingsNavigationStackPolicy.pushingSettingsRoot(
            into: [SampleRoute](),
            settingsRoot: .settings
        )
        #expect(fromEmpty == [.settings])

        let duplicate = SettingsNavigationStackPolicy.pushingSettingsRoot(
            into: fromEmpty,
            settingsRoot: .settings
        )
        #expect(duplicate == [.settings])

        let nestedStack: [SampleRoute] = [.settings, .settingsSection(.contentFilter), .user("alice")]
        let afterNestedRoute = SettingsNavigationStackPolicy.pushingSettingsRoot(
            into: nestedStack,
            settingsRoot: .settings
        )
        #expect(afterNestedRoute == [.settings, .settingsSection(.contentFilter), .user("alice"), .settings])
    }

    @Test
    func migratingSettingsSubstackFromCirclePreservesSettingsOnEmptyAndPopulatedFallback() {
        let circleStack: [SampleRoute] = [.group("anime"), .settings, .settingsSection(.ratingsAndCommunity)]

        // Empty fallback stack receives the migrated settings substack directly.
        let migratedEmpty = SettingsNavigationStackPolicy.migratingSettingsSubstackOnCommunityDisabled(
            activeTabStack: circleStack,
            activeTabRequiresCommunity: true,
            fallbackTabStack: [],
            settingsRoot: .settings,
            requiresCommunity: \.requiresCommunity
        )
        #expect(migratedEmpty == [.settings, .settingsSection(.ratingsAndCommunity)])

        // Already-populated fallback stack keeps non-community entries, strips community entries, and appends migrated settings.
        let populatedFallback: [SampleRoute] = [.subject(42), .topic(9)]
        let migratedPopulated = SettingsNavigationStackPolicy.migratingSettingsSubstackOnCommunityDisabled(
            activeTabStack: circleStack,
            activeTabRequiresCommunity: true,
            fallbackTabStack: populatedFallback,
            settingsRoot: .settings,
            requiresCommunity: \.requiresCommunity
        )
        #expect(migratedPopulated == [.subject(42), .settings, .settingsSection(.ratingsAndCommunity)])

        // Fallback stack that already contains an older settings chain replaces that chain instead of duplicating .settings.
        let fallbackWithOldSettings: [SampleRoute] = [.subject(42), .settings, .settingsAbout]
        let migratedReplaced = SettingsNavigationStackPolicy.migratingSettingsSubstackOnCommunityDisabled(
            activeTabStack: circleStack,
            activeTabRequiresCommunity: true,
            fallbackTabStack: fallbackWithOldSettings,
            settingsRoot: .settings,
            requiresCommunity: \.requiresCommunity
        )
        #expect(migratedReplaced == [.subject(42), .settings, .settingsSection(.ratingsAndCommunity)])
    }

    @Test
    func migratingSettingsSubstackStripsCommunityRoutesAfterSettingsAndSkipsWhenInactive() {
        let circleWithTrailingCommunity: [SampleRoute] = [
            .settings,
            .settingsSection(.contentFilter),
            .settingsMutedGroups,
            .group("noise"),
        ]
        let stripped = SettingsNavigationStackPolicy.migratingSettingsSubstackOnCommunityDisabled(
            activeTabStack: circleWithTrailingCommunity,
            activeTabRequiresCommunity: true,
            fallbackTabStack: [.subject(7)],
            settingsRoot: .settings,
            requiresCommunity: \.requiresCommunity
        )
        #expect(stripped == [.subject(7), .settings, .settingsSection(.contentFilter), .settingsMutedGroups])

        // Circle without settings only sanitizes community entries from the fallback stack.
        let circleOnlyCommunity: [SampleRoute] = [.group("anime")]
        let fallbackMixed: [SampleRoute] = [.subject(7), .topic(12)]
        let circleWithoutSettings = SettingsNavigationStackPolicy.migratingSettingsSubstackOnCommunityDisabled(
            activeTabStack: circleOnlyCommunity,
            activeTabRequiresCommunity: true,
            fallbackTabStack: fallbackMixed,
            settingsRoot: .settings,
            requiresCommunity: \.requiresCommunity
        )
        #expect(circleWithoutSettings == [.subject(7)])

        // Non-community active tab does not migrate settings onto fallback.
        let nonCommunityStack: [SampleRoute] = [.settings, .settingsSection(.ratingsAndCommunity)]
        let nonCommunityActive = SettingsNavigationStackPolicy.migratingSettingsSubstackOnCommunityDisabled(
            activeTabStack: nonCommunityStack,
            activeTabRequiresCommunity: false,
            fallbackTabStack: fallbackMixed,
            settingsRoot: .settings,
            requiresCommunity: \.requiresCommunity
        )
        #expect(nonCommunityActive == [.subject(7)])
    }
}
