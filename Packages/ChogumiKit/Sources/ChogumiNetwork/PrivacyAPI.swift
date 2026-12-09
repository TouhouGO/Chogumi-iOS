import ChogumiModel
import Foundation

/// 账号隐私与 NSFW 偏好开放接口（`/p1/privacy`）。
///
/// 403 响应体由 `FailureMapper` 按业务语义精确细分（缺少令牌权限归为 `.tokenScopeMissing`，
/// 明确拒绝修改 NSFW 偏好归为 `.nsfwSettingNotAllowed`，其余未知 403 保留 `.http(status: 403)`）；
/// 5xx 原样抛出，由数据层按幂等回退改走网页 `/settings` 表单并回读确认。
public final class PrivacyAPI: Sendable {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func getPrivacy(accessToken: String?) async throws -> P1PrivacyDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/privacy"),
                accessToken: accessToken
            )
        )
    }

    public func patchShowNsfw(accessToken: String?, value: Bool) async throws -> P1PrivacyDTO {
        let payload = try bangumiJSONEncoder().encode(
            P1PrivacyPatchDTO(preferences: P1PrivacyPreferencesPatchDTO(showNsfwSubject: value))
        )
        return try await client.send(
            APIRequest(
                method: "PATCH",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/privacy"),
                headers: ["Content-Type": "application/json"],
                body: payload,
                accessToken: accessToken
            )
        )
    }
}
