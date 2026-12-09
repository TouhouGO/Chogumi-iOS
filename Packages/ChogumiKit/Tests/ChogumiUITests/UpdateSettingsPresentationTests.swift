import ChogumiModel
import ChogumiUI
import Foundation
import XCTest

final class UpdateSettingsPresentationTests: XCTestCase {
    private let sampleRelease = AppRelease(
        versionName: "0.2.0",
        versionCode: 200,
        ipaFileName: "Chogumi-0.2.0-Release-unsigned.ipa",
        ipaURL: URL(string: "https://github.com/TouhouGO/Chogumi-iOS-Dev/releases/download/v0.2.0/Chogumi-0.2.0-Release-unsigned.ipa")!,
        sha256: String(repeating: "a", count: 64),
        isPrerelease: false,
        notes: "- 新增应用内检查更新",
        notesKnown: true
    )

    func testIntervalDisplayLabelsAndEntryRowState() {
        XCTAssertEqual(UpdateCheckInterval.everyLaunch.displayLabel, "每次打开")
        XCTAssertEqual(UpdateCheckInterval.daily.displayLabel, "每天")
        XCTAssertEqual(UpdateCheckInterval.weekly.displayLabel, "每周")

        let idleRow = SettingsUpdateEntryPresentation.resolveRowState(
            installedVersion: "0.1.0",
            unignoredRelease: nil
        )
        XCTAssertEqual(idleRow.iconSystemName, "arrow.down.circle")
        XCTAssertNil(idleRow.badgeText)
        XCTAssertEqual(idleRow.versionText, "0.1.0")

        let badgeRow = SettingsUpdateEntryPresentation.resolveRowState(
            installedVersion: "0.1.0",
            unignoredRelease: sampleRelease
        )
        XCTAssertEqual(badgeRow.iconSystemName, "arrow.down.circle")
        XCTAssertEqual(badgeRow.badgeText, "0.2.0 可用")
        XCTAssertEqual(badgeRow.versionText, "0.1.0")
    }

    func testProgressFormattingAndNoMiddleDots() {
        XCTAssertEqual(
            UpdateProgressFormatting.installedVersionSummary(versionName: "0.1.0", buildNumber: "1"),
            "0.1.0 (1)"
        )
        XCTAssertEqual(
            UpdateProgressFormatting.installedVersionSummary(versionName: "0.1.0", buildNumber: "  "),
            "0.1.0"
        )

        let mb = Int64(1024 * 1024)
        XCTAssertEqual(
            UpdateProgressFormatting.percentageText(receivedBytes: 16 * mb, totalBytes: 24 * mb),
            "67%"
        )
        XCTAssertNil(UpdateProgressFormatting.percentageText(receivedBytes: 5 * mb, totalBytes: nil))
        XCTAssertEqual(
            UpdateProgressFormatting.progressDetailText(
                receivedBytes: 16 * mb,
                totalBytes: 24 * mb,
                isVerifying: false
            ),
            "16.0 MB / 24.0 MB"
        )
        XCTAssertEqual(
            UpdateProgressFormatting.progressDetailText(
                receivedBytes: 24 * mb,
                totalBytes: 24 * mb,
                isVerifying: true
            ),
            "正在核验 SHA-256 摘要…"
        )
        XCTAssertEqual(
            UpdateProgressFormatting.progressDetailText(
                receivedBytes: 8 * mb,
                totalBytes: nil,
                isVerifying: false
            ),
            "已下载 8.0 MB"
        )

        let verifiedSubtitle = UpdateProgressFormatting.verifiedFileSubtitle(fileSizeBytes: 25 * mb)
        XCTAssertEqual(verifiedSubtitle, "25.0 MB  SHA-256 校验通过")
        XCTAssertFalse(verifiedSubtitle.contains("·"))
        XCTAssertFalse(verifiedSubtitle.contains("•"))
    }

    func testSheetStageResolutionDismissLockAndStableStageIdentity() {
        XCTAssertNil(AppUpdateSheetStage.resolveStage(activeOffer: nil, downloadState: .idle))

        let offerStage = AppUpdateSheetStage.resolveStage(activeOffer: sampleRelease, downloadState: .idle)
        XCTAssertEqual(offerStage, .offer(sampleRelease))
        XCTAssertEqual(offerStage?.isInteractiveDismissDisabled, false)
        XCTAssertEqual(offerStage?.stageIdentity, "offer:200")
        XCTAssertEqual(AppUpdateSheetStage.offerTitle(for: sampleRelease), "发现新版本 0.2.0")

        let preRelease = AppRelease(
            versionName: "0.3.0",
            versionCode: 300,
            ipaFileName: "Chogumi-0.3.0-Release-unsigned.ipa",
            ipaURL: sampleRelease.ipaURL,
            sha256: sampleRelease.sha256,
            isPrerelease: true
        )
        XCTAssertEqual(AppUpdateSheetStage.offerTitle(for: preRelease), "发现预发布版 0.3.0")

        let dlEarly = AppUpdateSheetStage.resolveStage(
            activeOffer: sampleRelease,
            downloadState: .downloading(
                release: sampleRelease,
                receivedBytes: 1024,
                totalBytes: 4096,
                isVerifying: false
            )
        )
        let dlLate = AppUpdateSheetStage.resolveStage(
            activeOffer: sampleRelease,
            downloadState: .downloading(
                release: sampleRelease,
                receivedBytes: 4096,
                totalBytes: 4096,
                isVerifying: true
            )
        )
        XCTAssertEqual(dlEarly?.isInteractiveDismissDisabled, true)
        XCTAssertEqual(dlEarly?.stageIdentity, dlLate?.stageIdentity)

        let localFile = URL(fileURLWithPath: "/tmp/Chogumi-0.2.0-Release-unsigned.ipa")
        let readyStage = AppUpdateSheetStage.resolveStage(
            activeOffer: nil,
            downloadState: .ready(release: sampleRelease, fileURL: localFile, fileSizeBytes: 4096)
        )
        XCTAssertEqual(readyStage?.isInteractiveDismissDisabled, false)
        XCTAssertEqual(readyStage?.stageIdentity, "ready:200")

        let failedStage = AppUpdateSheetStage.resolveStage(
            activeOffer: nil,
            downloadState: .failed(release: sampleRelease, failure: .http(status: 504, oauth: nil))
        )
        XCTAssertEqual(failedStage?.isInteractiveDismissDisabled, false)
        XCTAssertEqual(failedStage?.stageIdentity, "failed:200")
    }

    @MainActor
    func testDistinctBindingReadsLiveValueImmediatelyOnSameInstanceAfterSet() {
        var liveInterval: UpdateCheckInterval = .daily
        var intervalWriteCount = 0
        let intervalBinding = UpdateSettingsControlBindings.distinctBinding(
            readLive: { liveInterval },
            writeOptimistic: { nextValue in
                intervalWriteCount += 1
                liveInterval = nextValue
            }
        )

        intervalBinding.wrappedValue = .weekly
        XCTAssertEqual(intervalBinding.wrappedValue, .weekly)
        XCTAssertEqual(intervalWriteCount, 1)

        // Setting the same live value again on the same Binding instance must be a no-op,
        // while switching back to the initial value must still write through.
        intervalBinding.wrappedValue = .weekly
        XCTAssertEqual(intervalWriteCount, 1)
        intervalBinding.wrappedValue = .daily
        XCTAssertEqual(intervalBinding.wrappedValue, .daily)
        XCTAssertEqual(intervalWriteCount, 2)

        var livePrerelease = false
        var liveAutoCheck = true
        let prereleaseBinding = UpdateSettingsControlBindings.distinctBinding(
            readLive: { livePrerelease },
            writeOptimistic: { livePrerelease = $0 }
        )
        let autoCheckBinding = UpdateSettingsControlBindings.distinctBinding(
            readLive: { liveAutoCheck },
            writeOptimistic: { liveAutoCheck = $0 }
        )

        prereleaseBinding.wrappedValue = true
        autoCheckBinding.wrappedValue = false
        XCTAssertTrue(prereleaseBinding.wrappedValue)
        XCTAssertFalse(autoCheckBinding.wrappedValue)
    }
}
