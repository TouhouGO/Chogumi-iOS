import ChogumiModel
import Testing

struct SettingsAndThemeModelsTests {
    @Test
    func themePresetCoversTenDistinctCasesWithCobaltDefault() {
        #expect(ThemePreset.allCases.count == 10)
        #expect(ThemePreset.default == .cobalt)
        #expect(Set(ThemePreset.allCases.map(\.rawValue)).count == 10)
        for preset in ThemePreset.allCases {
            #expect(ThemePreset(rawValue: preset.rawValue) == preset)
        }
    }

    @Test
    func appIconPreservesCanonicalFiveIconOrderWithSakuraPinkDefault() {
        #expect(
            AppIcon.allCases == [
                .sakuraPink,
                .sakuraRainbow,
                .tvNavy,
                .tvPink,
                .tvOnPink,
            ]
        )
        #expect(AppIcon.default == .sakuraPink)
        #expect(Set(AppIcon.allCases.map(\.rawValue)).count == 5)
        for icon in AppIcon.allCases {
            #expect(AppIcon(rawValue: icon.rawValue) == icon)
        }
    }

    @Test
    func settingsSectionPreservesCanonicalFiveSectionOrderAndGuestFiltering() {
        #expect(
            SettingsSection.allCases == [
                .appearance,
                .homeAndProgress,
                .ratingsAndCommunity,
                .contentFilter,
                .notifications,
            ]
        )
        #expect(
            SettingsSection.visibleCases(isAuthenticated: false) == [
                .appearance,
                .homeAndProgress,
                .ratingsAndCommunity,
                .contentFilter,
            ]
        )
        #expect(
            SettingsSection.visibleCases(isAuthenticated: true) == SettingsSection.allCases
        )
    }

    @Test
    func nsfwSwitchStateDistinguishesFourStatesAndDisablesUncertainOrLocked() {
        let loggedOut = NsfwSwitchState.loggedOut
        #expect(!loggedOut.isChecked)
        #expect(!loggedOut.isEnabled)
        #expect(!loggedOut.isPending)

        let loading = NsfwSwitchState.unavailable(isLoading: true)
        #expect(!loading.isChecked)
        #expect(!loading.isEnabled)

        let failed = NsfwSwitchState.unavailable(isLoading: false, failure: .offline)
        #expect(!failed.isChecked)
        #expect(!failed.isEnabled)

        let lockedPref = NsfwPreference(allowNsfw: true, showNsfwSubject: true, canSetNsfwSubject: false)
        let locked = NsfwSwitchState.from(lockedPref)
        #expect(locked == .locked(lockedPref))
        #expect(locked.isChecked)
        #expect(!locked.isEnabled)
        #expect(!locked.isPending)

        let editablePref = NsfwPreference(allowNsfw: false, showNsfwSubject: false, canSetNsfwSubject: true)
        let editable = NsfwSwitchState.from(editablePref)
        #expect(editable == .editable(editablePref, isPending: false))
        #expect(!editable.isChecked)
        #expect(editable.isEnabled)
        #expect(!editable.isPending)

        let pending = NsfwSwitchState.editable(editablePref, isPending: true)
        #expect(!pending.isEnabled)
        #expect(pending.isPending)
    }
}
