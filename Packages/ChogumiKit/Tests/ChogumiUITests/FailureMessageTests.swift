import ChogumiModel
import ChogumiUI
import XCTest

final class FailureMessageTests: XCTestCase {
    func testAllFailuresHaveNonEmptyChineseMessages() {
        var cases: [Failure] = [
            .offline,
            .timeout,
            .interrupted,
            .http(status: 400),
            .http(status: 401),
            .http(status: 403),
            .http(status: 404),
            .http(status: 429),
            .http(status: 500),
            .http(status: 599),
            .storage,
            .badResponse,
            .notLoggedIn,
            .sessionChanged,
            .unknown,
        ]
        for oauth in OAuthError.allCases {
            cases.append(.http(status: 400, oauth: oauth))
        }
        for reason in RejectReason.allCases {
            cases.append(.rejected(reason))
        }

        for failure in cases {
            let message = failure.userMessage
            XCTAssertFalse(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty message for \(failure)")
            XCTAssertFalse(message.contains("CAPTCHA_ERROR"), "Leaked protocol code in \(message)")
            XCTAssertFalse(message.contains("invalid_grant"), "Leaked OAuth code in \(message)")
        }

        XCTAssertEqual(
            Failure.rejected(.tokenScopeMissing).userMessage,
            "登录授权缺少权限，请在设置里退出后重新登录"
        )
        XCTAssertEqual(
            Failure.rejected(.nsfwSettingNotAllowed).userMessage,
            "当前账号不能修改 NSFW 设置"
        )
        XCTAssertFalse(Failure.rejected(.nsfwSettingNotAllowed).userMessage.contains("60 天"))
        XCTAssertEqual(
            Failure.rejected(.updatePackageMismatch).userMessage,
            "下载的安装包校验摘要与发布信息不一致，已自动清理损坏文件"
        )
        XCTAssertEqual(
            Failure.rejected(.indexUncollectUnavailable).userMessage,
            "暂时无法取消收藏该目录，请前往网页端的目录页取消"
        )
        XCTAssertEqual(
            Failure.http(status: 504).userMessage,
            "服务器暂时出现异常，请稍后再试（HTTP 504）"
        )
    }
}
