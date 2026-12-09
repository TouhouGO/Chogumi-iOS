import ChogumiNetwork
import Foundation
import Synchronization

struct RecordedRequest: Sendable {
    let urlRequest: URLRequest
    let followRedirects: Bool
}

final class StubHTTPTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest, Bool, Int) async throws -> (Data, HTTPURLResponse)

    private struct State: Sendable {
        var requests: [RecordedRequest] = []
    }

    private let state = Mutex(State())
    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    var recordedRequests: [RecordedRequest] {
        state.withLock { $0.requests }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let index = state.withLock { state in
            let current = state.requests.count
            state.requests.append(RecordedRequest(urlRequest: request, followRedirects: followRedirects))
            return current
        }
        return try await handler(request, followRedirects, index)
    }

    static func response(
        url: URL,
        status: Int,
        headers: [String: String] = [:]
    ) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }
}
