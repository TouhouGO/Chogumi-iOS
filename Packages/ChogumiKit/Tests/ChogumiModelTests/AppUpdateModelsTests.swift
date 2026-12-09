import ChogumiModel
import Foundation
import XCTest

final class AppUpdateModelsTests: XCTestCase {
    private func makeRelease(
        versionName: String = "0.2.0",
        versionCode: Int = 200,
        sha256: String = String(repeating: "A", count: 64),
        isPrerelease: Bool = false,
        notes: String? = nil,
        notesKnown: Bool = false
    ) -> AppRelease {
        AppRelease(
            versionName: versionName,
            versionCode: versionCode,
            ipaFileName: "Chogumi-\(versionName)-Release-unsigned.ipa",
            ipaURL: URL(string: "https://github.com/TouhouGO/Chogumi-iOS-Dev/releases/download/v\(versionName)/Chogumi-\(versionName)-Release-unsigned.ipa")!,
            sha256: sha256,
            isPrerelease: isPrerelease,
            notes: notes,
            notesKnown: notesKnown
        )
    }

    func testAppReleaseNormalizesSha256AndWithResolvedNotes() {
        let upper = "0123456789ABCDEF" + String(repeating: "F", count: 48)
        let release = makeRelease(sha256: upper, notes: nil, notesKnown: false)
        XCTAssertEqual(release.sha256, upper.lowercased())
        XCTAssertFalse(release.notesKnown)

        let resolved = release.withResolvedNotes("新增检查更新")
        XCTAssertEqual(resolved.notes, "新增检查更新")
        XCTAssertTrue(resolved.notesKnown)
        XCTAssertEqual(resolved.versionCode, release.versionCode)
    }

    func testUpdateOfferOfRespectsEnabledInstalledAndIgnoredBaseline() {
        let v200 = makeRelease(versionName: "0.2.0", versionCode: 200)
        let v300 = makeRelease(versionName: "0.3.0", versionCode: 300)

        // 自动检查关闭时不返回提示
        XCTAssertNil(updateOfferOf(enabled: false, latest: v200, installedVersionCode: 100, ignoredVersionCode: nil))
        XCTAssertNil(updateOfferOf(enabled: true, latest: nil, installedVersionCode: 100, ignoredVersionCode: nil))

        // 等于或低于当前已装版本时不提示
        XCTAssertNil(updateOfferOf(enabled: true, latest: v200, installedVersionCode: 200, ignoredVersionCode: nil))
        XCTAssertNil(updateOfferOf(enabled: true, latest: v200, installedVersionCode: 250, ignoredVersionCode: nil))

        // 高于已装版本且未忽略时提示
        XCTAssertEqual(
            updateOfferOf(enabled: true, latest: v200, installedVersionCode: 100, ignoredVersionCode: nil),
            v200
        )

        // 忽略 200 后，200 及更早版本不再提示，但更高版本 300 照常提示
        XCTAssertNil(updateOfferOf(enabled: true, latest: v200, installedVersionCode: 100, ignoredVersionCode: 200))
        XCTAssertNil(updateOfferOf(enabled: true, latest: v200, installedVersionCode: 100, ignoredVersionCode: 250))
        XCTAssertEqual(
            updateOfferOf(enabled: true, latest: v300, installedVersionCode: 100, ignoredVersionCode: 200),
            v300
        )
    }

    func testUpdateCheckDueHandlesColdLaunchIntervalsAndBackwardClock() {
        let baseNow: Int64 = 1_700_000_000_000
        let dayMs = UpdateCheckInterval.daily.intervalMillis
        let weekMs = UpdateCheckInterval.weekly.intervalMillis

        XCTAssertEqual(UpdateCheckInterval.default, .daily)
        XCTAssertEqual(UpdateCheckInterval.everyLaunch.intervalMillis, 0)
        XCTAssertEqual(dayMs, 86_400_000)
        XCTAssertEqual(weekMs, 604_800_000)

        // 开关关闭时一律不触发
        XCTAssertFalse(
            updateCheckDue(
                enabled: false,
                interval: .everyLaunch,
                isColdLaunch: true,
                lastCheckedAtMillis: nil,
                nowMillis: baseNow
            )
        )

        // everyLaunch：仅冷启动触发，后台切回前台不触发
        XCTAssertTrue(
            updateCheckDue(
                enabled: true,
                interval: .everyLaunch,
                isColdLaunch: true,
                lastCheckedAtMillis: baseNow,
                nowMillis: baseNow
            )
        )
        XCTAssertFalse(
            updateCheckDue(
                enabled: true,
                interval: .everyLaunch,
                isColdLaunch: false,
                lastCheckedAtMillis: nil,
                nowMillis: baseNow
            )
        )

        // daily：从未查过触发，未满 24h 不触发，满 24h 触发，系统时间回拨也触发
        XCTAssertTrue(
            updateCheckDue(
                enabled: true,
                interval: .daily,
                isColdLaunch: false,
                lastCheckedAtMillis: nil,
                nowMillis: baseNow
            )
        )
        XCTAssertFalse(
            updateCheckDue(
                enabled: true,
                interval: .daily,
                isColdLaunch: true,
                lastCheckedAtMillis: baseNow - dayMs + 1,
                nowMillis: baseNow
            )
        )
        XCTAssertTrue(
            updateCheckDue(
                enabled: true,
                interval: .daily,
                isColdLaunch: false,
                lastCheckedAtMillis: baseNow - dayMs,
                nowMillis: baseNow
            )
        )
        XCTAssertTrue(
            updateCheckDue(
                enabled: true,
                interval: .daily,
                isColdLaunch: false,
                lastCheckedAtMillis: baseNow + 60_000,
                nowMillis: baseNow
            )
        )

        // weekly：满 7 天才触发
        XCTAssertFalse(
            updateCheckDue(
                enabled: true,
                interval: .weekly,
                isColdLaunch: true,
                lastCheckedAtMillis: baseNow - weekMs + 1,
                nowMillis: baseNow
            )
        )
        XCTAssertTrue(
            updateCheckDue(
                enabled: true,
                interval: .weekly,
                isColdLaunch: false,
                lastCheckedAtMillis: baseNow - weekMs,
                nowMillis: baseNow
            )
        )
    }

    func testReleaseNotesTextOfNormalizesCRLFAndStripsMarkdownFormatting() {
        XCTAssertNil(releaseNotesTextOf(nil))
        XCTAssertNil(releaseNotesTextOf(""))
        XCTAssertNil(releaseNotesTextOf("\r\n"))
        XCTAssertNil(releaseNotesTextOf("   \r\n\t\r  "))
        XCTAssertNil(releaseNotesTextOf("##    \r\n>   "))

        // 单字符簇 CRLF 边界不会吞掉尾字或崩溃
        XCTAssertEqual(releaseNotesTextOf("修复闪退\r\n"), "修复闪退")
        XCTAssertEqual(releaseNotesTextOf("第一行\r第二行"), "第一行\n第二行")

        let raw = """
        > ## 新增与改进\r
        * 支持应用内 **SHA-256** 校验与 `release.json` 解析\r
        + 修复 __深色模式__ 细节，详见 [更新说明](https://github.com/TouhouGO/Chogumi-iOS-Dev)\r
        - 附 ![预览图](https://example.com/preview.png) 说明\r
        \r
        \r
        ```swift\r
        let x = 1\r
        ```\r
        """

        let expected = """
        新增与改进
        - 支持应用内 SHA-256 校验与 release.json 解析
        - 修复 深色模式 细节，详见 更新说明
        - 附 预览图 说明

        let x = 1
        """

        XCTAssertEqual(releaseNotesTextOf(raw), expected)
    }
}
