import ChogumiModel
import ChogumiNetwork
import Foundation
import XCTest

final class SearchAPITests: XCTestCase {
    func testBrowseSubjectsBuildsRepeatedTagsAndQueryItems() async throws {
        let transport = StubHTTPTransport { request, _, _ in
            let url = request.url!
            let json = """
            {"data":[{"id":1,"name":"Frieren","nameCN":"葬送的芙莉莲","type":2,"rating":{"rank":12,"count":[1,2,3,4,5,6,7,8,9,10],"score":8.8,"total":1000},"nsfw":false}],"total":5}
            """
            return (Data(json.utf8), StubHTTPTransport.response(url: url, status: 200))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/1.0")
        let nextAPI = NextAPI(client: client)

        let page = try await nextAPI.browseSubjects(
            type: SubjectType.anime.rawValue,
            sort: "rank",
            tags: ["TV", "奇幻", "日本"],
            year: 2023,
            month: 10,
            page: 2,
            tagsCat: "subject",
            accessToken: "tok-1"
        )
        XCTAssertEqual(page.total, 5)
        XCTAssertEqual(page.data.first?.nameCN, "葬送的芙莉莲")

        let recorded = try XCTUnwrap(transport.recordedRequests.first)
        XCTAssertEqual(recorded.urlRequest.httpMethod, "GET")
        XCTAssertEqual(recorded.urlRequest.value(forHTTPHeaderField: "Authorization"), "Bearer tok-1")
        let components = try XCTUnwrap(URLComponents(url: recorded.urlRequest.url!, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.host, "next.bgm.tv")
        XCTAssertEqual(components.path, "/p1/subjects")
        let queryItems = components.queryItems ?? []
        let tagValues = queryItems.filter { $0.name == "tags" }.compactMap(\.value)
        XCTAssertEqual(tagValues, ["TV", "奇幻", "日本"])
        XCTAssertEqual(queryItems.first(where: { $0.name == "tagsCat" })?.value, "subject")
        XCTAssertEqual(queryItems.first(where: { $0.name == "page" })?.value, "2")
        XCTAssertEqual(queryItems.first(where: { $0.name == "year" })?.value, "2023")
        XCTAssertEqual(queryItems.first(where: { $0.name == "month" })?.value, "10")
    }

    func testChannelTagsAlwaysOmitsAuthorizationHeader() async throws {
        let transport = StubHTTPTransport { request, _, _ in
            let url = request.url!
            let json = """
            {"data":[{"name":"TV","count":25000},{"name":"科幻","count":18000}],"total":2}
            """
            return (Data(json.utf8), StubHTTPTransport.response(url: url, status: 200))
        }
        let nextAPI = NextAPI(client: APIClient(transport: transport, userAgent: "Chogumi/1.0"))
        let result = try await nextAPI.channelTags(type: 2, limit: 100, offset: 0)
        XCTAssertEqual(result.data.map(\.name), ["TV", "科幻"])

        let req = try XCTUnwrap(transport.recordedRequests.first)
        XCTAssertNil(req.urlRequest.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(req.urlRequest.url?.path(), "/p1/channels/2/tags")
    }

    func testV0AndP1SearchRequestBodiesAndPolymorphicInfobox() async throws {
        let transport = StubHTTPTransport { request, _, _ in
            let path = request.url?.path() ?? ""
            if path.contains("/v0/search/subjects") {
                let json = """
                {
                  "data": [{
                    "id": 400602,
                    "type": 2,
                    "name": "葬送のフリーレン",
                    "name_cn": "葬送的芙莉莲",
                    "date": "2023-09-29",
                    "meta_tags": ["TV", "奇幻"],
                    "infobox": [
                      {"key": "中文名", "value": "葬送的芙莉莲"},
                      {"key": "放送开始", "value": [{"v": "2023年9月29日"}, {"k": "备注", "v": "首播两小时"}]}
                    ]
                  }],
                  "total": 1,
                  "limit": 20,
                  "offset": 0
                }
                """
                return (Data(json.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
            }
            let json = """
            {"data":[],"total":0}
            """
            return (Data(json.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/1.0")
        let subjectAPI = SubjectAPI(client: client)
        let nextAPI = NextAPI(client: client)

        let v0DTO = V0SearchRequestDTO(
            keyword: "芙莉莲",
            sort: "date",
            filter: V0SearchFilterDTO(
                type: [2],
                tag: ["公路"],
                airDate: [">=2023-01-01", "<=2023-12-31"],
                nsfw: false,
                metaTags: ["TV"]
            )
        )
        let v0Page = try await subjectAPI.searchSubjects(v0DTO, limit: 20, offset: 0)
        XCTAssertEqual(v0Page.data.count, 1)
        let infobox = try XCTUnwrap(v0Page.data.first?.infobox)
        XCTAssertEqual(infobox[0].value, .text("葬送的芙莉莲"))
        XCTAssertEqual(infobox[1].value, .list([V0InfoboxEntryDTO(k: nil, v: "2023年9月29日"), V0InfoboxEntryDTO(k: "备注", v: "首播两小时")]))

        let v0BodyData = try XCTUnwrap(transport.recordedRequests[0].urlRequest.httpBody)
        let v0JSON = try XCTUnwrap(JSONSerialization.jsonObject(with: v0BodyData) as? [String: Any])
        let v0Filter = try XCTUnwrap(v0JSON["filter"] as? [String: Any])
        XCTAssertNotNil(v0Filter["air_date"])
        XCTAssertNotNil(v0Filter["meta_tags"])

        let p1DTO = P1SearchSubjectRequestDTO(
            keyword: "芙莉莲",
            sort: "rank",
            filter: P1SubjectSearchFilterDTO(type: [2], metaTags: ["TV"], date: [">=2023-01-01"], nsfw: false)
        )
        _ = try await nextAPI.searchSubjects(p1DTO, limit: 20, offset: 0)
        let p1BodyData = try XCTUnwrap(transport.recordedRequests[1].urlRequest.httpBody)
        let p1JSON = try XCTUnwrap(JSONSerialization.jsonObject(with: p1BodyData) as? [String: Any])
        let p1Filter = try XCTUnwrap(p1JSON["filter"] as? [String: Any])
        XCTAssertNotNil(p1Filter["metaTags"])
        XCTAssertNotNil(p1Filter["date"])
    }
}
