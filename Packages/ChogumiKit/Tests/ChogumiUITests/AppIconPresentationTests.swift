import ChogumiModel
import ChogumiUI
import Foundation
import Testing

struct AppIconPresentationTests {
    @Test
    func appIconCatalogCoversAllFiveIconsWithUniqueAssetsAndNoMiddleDots() {
        let forbiddenDots = CharacterSet(charactersIn: "·•・⋅∙‧･")
        let specs = AppIconCatalog.allSpecs
        #expect(specs.count == 5)
        #expect(specs.map(\.icon) == AppIcon.allCases)
        #expect(AppIconCatalog.spec(for: .sakuraPink).alternateIconName == nil)
        #expect(
            AppIconCatalog.alternateIconNames == [
                "AppIconSakuraRainbow",
                "AppIconTvNavy",
                "AppIconTvPink",
                "AppIconTvOnPink",
            ]
        )
        #expect(Set(specs.map(\.previewAssetName)).count == 5)
        #expect(Set(specs.map(\.displayName)).count == 5)
        #expect(Set(specs.map(\.shortLabel)).count == 5)

        for spec in specs {
            #expect(!spec.displayName.isEmpty)
            #expect(!spec.shortLabel.isEmpty)
            #expect(spec.displayName.rangeOfCharacter(from: forbiddenDots) == nil)
            #expect(spec.shortLabel.rangeOfCharacter(from: forbiddenDots) == nil)
        }
    }

    @Test
    func appIconCatalogRoundTripsAlternateIconNamesAndFallsBackToDefault() {
        #expect(AppIconCatalog.icon(forAlternateIconName: nil) == .sakuraPink)
        #expect(AppIconCatalog.icon(forAlternateIconName: "") == .sakuraPink)
        #expect(AppIconCatalog.icon(forAlternateIconName: "UnknownLegacyIcon") == .sakuraPink)

        for icon in AppIcon.allCases {
            let name = AppIconCatalog.spec(for: icon).alternateIconName
            #expect(AppIconCatalog.icon(forAlternateIconName: name) == icon)
        }
    }

    @Test
    @MainActor
    func switchCoordinatorAppliesIconSkipsRedundantAndSyncsFromSystem() async {
        let client = FakeAppIconClient(initialName: nil)
        let coordinator = AppIconSwitchCoordinator(client: client)
        #expect(coordinator.currentIcon == .sakuraPink)
        #expect(coordinator.supportsAlternateIcons)

        // Selecting already-active icon is a no-op (avoids redundant system alert).
        let noop = await coordinator.select(.sakuraPink)
        #expect(noop == .unchanged(.sakuraPink))
        #expect(client.recordedCalls.isEmpty)

        // Switching to alternate icon calls setAlternateIconName with exact name.
        let switched = await coordinator.select(.tvNavy)
        #expect(switched == .applied(.tvNavy))
        #expect(coordinator.currentIcon == .tvNavy)
        #expect(client.recordedCalls == ["AppIconTvNavy"])

        // Switching back to primary icon passes nil.
        let backToDefault = await coordinator.select(.sakuraPink)
        #expect(backToDefault == .applied(.sakuraPink))
        #expect(coordinator.currentIcon == .sakuraPink)
        #expect(client.recordedCalls == ["AppIconTvNavy", nil])

        // Foreground system sync reflects external state.
        client.currentAlternateIconName = "AppIconTvOnPink"
        coordinator.syncFromSystem()
        #expect(coordinator.currentIcon == .tvOnPink)
    }

    @Test
    @MainActor
    func switchCoordinatorCoalescesRapidTapsToLatestChoice() async {
        let client = FakeAppIconClient(initialName: nil, holdFirstCall: true)
        let coordinator = AppIconSwitchCoordinator(client: client)

        let firstTask = Task {
            await coordinator.select(.tvNavy)
        }
        await client.waitUntilFirstCallEntered()

        // While tvNavy is in flight, tap tvPink then sakuraRainbow: intermediate tvPink must be coalesced away.
        let queued1 = await coordinator.select(.tvPink)
        let queued2 = await coordinator.select(.sakuraRainbow)
        #expect(queued1 == .unchanged(.tvPink))
        #expect(queued2 == .unchanged(.sakuraRainbow))
        #expect(coordinator.currentIcon == .sakuraRainbow)

        // Foreground sync during an active switch must not clobber optimistic state.
        coordinator.syncFromSystem()
        #expect(coordinator.currentIcon == .sakuraRainbow)

        client.releaseFirstCall(error: nil)
        let outcome = await firstTask.value
        #expect(outcome == .applied(.sakuraRainbow))
        #expect(coordinator.currentIcon == .sakuraRainbow)
        #expect(!coordinator.isSwitching)
        #expect(client.recordedCalls == ["AppIconTvNavy", "AppIconSakuraRainbow"])
    }

    @Test
    @MainActor
    func switchCoordinatorRollsBackToActualSystemIconOnFailureAndReportsAttempted() async {
        let client = FakeAppIconClient(initialName: "AppIconTvNavy", nextError: StubIconError())
        let coordinator = AppIconSwitchCoordinator(client: client)
        #expect(coordinator.currentIcon == .tvNavy)

        let outcome = await coordinator.select(.tvPink)
        guard case .failed(let attempted, let current, let message) = outcome else {
            Issue.record("Expected failure outcome, got \(outcome)")
            return
        }
        #expect(attempted == .tvPink)
        #expect(current == .tvNavy)
        #expect(!message.isEmpty)
        #expect(coordinator.currentIcon == .tvNavy)
        #expect(!coordinator.isSwitching)
    }

    @Test
    @MainActor
    func switchCoordinatorHandlesUnsupportedEnvironmentGracefully() async {
        let client = FakeAppIconClient(initialName: nil, supportsAlternateIcons: false)
        let coordinator = AppIconSwitchCoordinator(client: client)
        #expect(!coordinator.supportsAlternateIcons)

        let outcome = await coordinator.select(.tvPink)
        #expect(outcome == .unsupported(current: .sakuraPink))
        #expect(coordinator.currentIcon == .sakuraPink)
        #expect(client.recordedCalls.isEmpty)
    }
}

private struct StubIconError: Error {}

@MainActor
private final class FakeAppIconClient: AppIconPlatformClient {
    var supportsAlternateIcons: Bool
    var currentAlternateIconName: String?
    var recordedCalls: [String?] = []
    var nextError: (any Error)?

    private var holdFirstCall: Bool
    private var firstCallEntered = false
    private var entryWaiter: CheckedContinuation<Void, Never>?
    private var releaseWaiter: CheckedContinuation<(any Error)?, Never>?

    init(
        initialName: String?,
        supportsAlternateIcons: Bool = true,
        holdFirstCall: Bool = false,
        nextError: (any Error)? = nil
    ) {
        self.currentAlternateIconName = initialName
        self.supportsAlternateIcons = supportsAlternateIcons
        self.holdFirstCall = holdFirstCall
        self.nextError = nextError
    }

    func waitUntilFirstCallEntered() async {
        if firstCallEntered { return }
        await withCheckedContinuation { continuation in
            entryWaiter = continuation
        }
    }

    func releaseFirstCall(error: (any Error)?) {
        releaseWaiter?.resume(returning: error)
        releaseWaiter = nil
    }

    func setAlternateIconName(_ alternateIconName: String?) async throws {
        recordedCalls.append(alternateIconName)
        if holdFirstCall {
            holdFirstCall = false
            firstCallEntered = true
            entryWaiter?.resume()
            entryWaiter = nil
            let injectedError = await withCheckedContinuation { continuation in
                releaseWaiter = continuation
            }
            if let injectedError {
                throw injectedError
            }
            currentAlternateIconName = alternateIconName
            return
        }
        if let error = nextError {
            nextError = nil
            throw error
        }
        currentAlternateIconName = alternateIconName
    }
}
