import ChogumiModel
import XCTest

final class LoadAndOutcomeTests: XCTestCase {
    func testLoadAdvancePreservesReadyContentOverPendingAndFailed() {
        let cached: Load<String> = .ready("cached", fromCache: true)
        XCTAssertEqual(cached.advance(to: .pending), cached)
        XCTAssertEqual(cached.advance(to: .failed(.offline)), cached)

        let fresh: Load<String> = .ready("fresh", fromCache: false)
        XCTAssertEqual(cached.advance(to: fresh), fresh)
        XCTAssertEqual(Load<String>.pending.advance(to: .failed(.timeout)), .failed(.timeout))
    }

    func testHiddenFailureOnlySurfacesWhenReadyIsPreserved() {
        let ready: Load<Int> = .ready(42, fromCache: true)
        XCTAssertEqual(ready.hiddenFailure(of: .failed(.offline)), .offline)
        XCTAssertNil(ready.hiddenFailure(of: .pending))
        XCTAssertNil(ready.hiddenFailure(of: .ready(43, fromCache: false)))
        XCTAssertNil(Load<Int>.pending.hiddenFailure(of: .failed(.offline)))
    }

    func testOutcomeForbiddenAsMaps403Only() {
        XCTAssertEqual(
            Outcome<Int>.failed(.http(status: 403)).forbiddenAs(.postingNotAllowed),
            .failed(.rejected(.postingNotAllowed))
        )
        XCTAssertEqual(
            Outcome<Int>.failed(.rejected(.tokenScopeMissing)).forbiddenAs(.postingNotAllowed),
            .failed(.rejected(.tokenScopeMissing))
        )
        XCTAssertEqual(
            Outcome<Int>.failed(.http(status: 500)).forbiddenAs(.postingNotAllowed),
            .failed(.http(status: 500))
        )
        XCTAssertEqual(
            Outcome<Int>.success(7).forbiddenAs(.editNotAllowed),
            .success(7)
        )
    }

    func testOAuthErrorOfAndCallbackFailureMapping() {
        XCTAssertEqual(OAuthError.of("invalid_grant"), .invalidGrant)
        XCTAssertEqual(OAuthError.of("INVALID_AUTHORIZATION_CODE"), .invalidGrant)
        XCTAssertEqual(OAuthError.of("INVALID_REFRESH_TOKEN"), .invalidGrant)
        XCTAssertEqual(OAuthError.of("INVALID_CLIENT_ID"), .invalidClient)
        XCTAssertEqual(OAuthError.of("INVALID_CLIENT_SECRET"), .invalidClient)
        XCTAssertEqual(OAuthError.of("APP_NONEXISTENCE"), .invalidClient)
        XCTAssertEqual(OAuthError.of("REDIRECT_URI_MISMATCH"), .invalidRequest)
        XCTAssertEqual(OAuthError.of("INVALID_RESPONSE_TYPE"), .invalidRequest)
        XCTAssertEqual(OAuthError.of("MISSING_AUTHORIZATION_CODE"), .invalidRequest)
        XCTAssertEqual(OAuthError.of("MISSING_REFRESH_TOKEN"), .invalidRequest)
        XCTAssertEqual(OAuthError.of("INVALID_GRANT_TYPE"), .invalidRequest)
        XCTAssertEqual(OAuthError.of("ACCESS_DENIED"), .accessDenied)
        XCTAssertNil(OAuthError.of("invalid_scope"))
        XCTAssertNil(OAuthError.of(""))
        XCTAssertNil(OAuthError.of(nil))

        XCTAssertEqual(oauthCallbackFailure("access_denied"), .http(status: 403, oauth: .accessDenied))
        XCTAssertEqual(oauthCallbackFailure("invalid_client"), .http(status: 400, oauth: .invalidClient))
        XCTAssertEqual(oauthCallbackFailure("APP_NONEXISTENCE"), .http(status: 400, oauth: .invalidClient))
        XCTAssertEqual(oauthCallbackFailure("invalid_grant"), .http(status: 400, oauth: .invalidGrant))
        XCTAssertEqual(oauthCallbackFailure("INVALID_AUTHORIZATION_CODE"), .http(status: 400, oauth: .invalidGrant))
        XCTAssertEqual(oauthCallbackFailure("invalid_request"), .badResponse)
        XCTAssertEqual(oauthCallbackFailure("unauthorized"), .badResponse)
        XCTAssertEqual(oauthCallbackFailure("invalid_scope"), .badResponse)
        XCTAssertEqual(oauthCallbackFailure(nil), .badResponse)
    }

    func testFailureMayHaveReachedServerClassification() {
        XCTAssertTrue(Failure.timeout.mayHaveReachedServer)
        XCTAssertTrue(Failure.interrupted.mayHaveReachedServer)
        XCTAssertFalse(Failure.offline.mayHaveReachedServer)
        XCTAssertFalse(Failure.http(status: 500).mayHaveReachedServer)
        XCTAssertTrue(Failure.http(status: 500).isServerError)
        XCTAssertTrue(Failure.http(status: 503).isServerError)
        XCTAssertFalse(Failure.http(status: 404).isServerError)
    }
}
