import Foundation
import Testing

@testable import ZeitApp

/// The review page's API, exercised through requests as the page sends them,
/// and the request parsing beneath it.
@Suite
struct SampleReviewAPITests {
    private let moment = Date(timeIntervalSince1970: 1_767_610_800)
    private let sampleName = "2026-02-27T01-34-27"

    /// Runs `body` with an API over a store holding one sample with one screenshot.
    private func withAPI(_ body: (SampleReviewAPI, SampleStore) async throws -> Void) async throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SampleStore(directory: root)
        let dir = root.appendingPathComponent(sampleName)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("png".utf8).write(to: dir.appendingPathComponent("screen_1.png"))
        try Data(#"{"model": "v", "prompt": "p", "response": "r", "timestamp": "2026-02-27T06:34:27Z"}"#.utf8)
            .write(to: dir.appendingPathComponent("vision.json"))
        try Data(#"{"model": "t", "provider": "mlx", "prompt": "p", "response": "{}", "parsed_activity": "work_coding"}"#.utf8)
            .write(to: dir.appendingPathComponent("classification.json"))

        let api = SampleReviewAPI(
            store: store,
            currentActivityTypes: { ActivityCatalog.starterSet },
            now: { [moment] in moment }
        )
        try await body(api, store)
    }

    private func request(_ method: String, _ path: String, body: String = "") -> HTTPRequest {
        HTTPRequest(method: method, path: path, headers: [:], body: Data(body.utf8))
    }

    @Test
    func theIndexListsSamplesWithTheConfiguredTypes() async throws {
        try await withAPI { api, _ in
            let response = await api.respond(to: request("GET", "/api/samples"))
            let index = try #require(try JSONSerialization.jsonObject(with: response.body) as? [String: Any])
            let samples = try #require(index["samples"] as? [[String: Any]])

            #expect(response.status == 200)
            #expect(samples.map { $0["id"] as? String } == [sampleName])
            #expect(samples.first?["screen_count"] as? Int == 1)
            #expect((index["activity_types"] as? [Any])?.count == ActivityCatalog.starterSet.count)
            #expect((index["collection"] as? [String: Int]) == ["count": 1])
        }
    }

    @Test
    func aVerdictIsSavedAndAnswered() async throws {
        try await withAPI { api, store in
            let response = await api.respond(to: request(
                "PUT", "/api/samples/\(sampleName)/review",
                body: #"{"verdict": "incorrect", "note": "Personal repo"}"#
            ))

            let id = try #require(SampleID(rawValue: sampleName))
            let expected = SampleReview(verdict: .incorrect(note: "Personal repo", expectedActivity: nil), reviewedAt: moment)
            #expect(response.status == 200)
            #expect(try SampleStore.decoder.decode(SampleReview.self, from: response.body) == expected)
            #expect(try store.review(of: id) == expected)

            let cleared = await api.respond(to: request("DELETE", "/api/samples/\(sampleName)/review"))
            #expect(cleared.status == 204)
            #expect(try store.review(of: id) == nil)
        }
    }

    @Test
    func aDeletedSampleLeavesTheIndex() async throws {
        try await withAPI { api, store in
            let response = await api.respond(to: request("DELETE", "/api/samples/\(sampleName)"))

            #expect(response.status == 204)
            #expect(store.ids().isEmpty)
            #expect(await api.respond(to: request("DELETE", "/api/samples/\(sampleName)")).status == 404)
        }
    }

    struct RouteCase: CustomTestStringConvertible, Sendable {
        let method: String
        let path: String
        let body: String
        let status: Int
        var testDescription: String { "\(method) \(path) → \(status)" }
    }

    @Test(arguments: [
        RouteCase(method: "GET", path: "/", body: "", status: 200),
        RouteCase(method: "GET", path: "/api/samples/2026-02-27T01-34-27/screens/1", body: "", status: 200),
        RouteCase(method: "GET", path: "/api/samples/2026-02-27T01-34-27/screens/2", body: "", status: 404),
        RouteCase(method: "GET", path: "/api/samples/../screens/1", body: "", status: 404),
        RouteCase(method: "PUT", path: "/api/samples/2026-02-27T01-34-28/review", body: #"{"verdict": "correct"}"#, status: 404),
        RouteCase(method: "PUT", path: "/api/samples/2026-02-27T01-34-27/review", body: #"{"verdict": "incorrect", "note": ""}"#, status: 400),
        RouteCase(method: "POST", path: "/api/samples", body: "", status: 405),
        RouteCase(method: "GET", path: "/api/samples/2026-02-27T01-34-27", body: "", status: 405),
        RouteCase(method: "DELETE", path: "/api/samples/..", body: "", status: 404),
        RouteCase(method: "GET", path: "/favicon.ico", body: "", status: 404),
    ])
    func routesAnswerWithTheirStatus(_ testCase: RouteCase) async throws {
        try await withAPI { api, _ in
            let response = await api.respond(to: request(testCase.method, testCase.path, body: testCase.body))
            #expect(response.status == testCase.status)
        }
    }

    // MARK: - Request parsing

    @Test
    func aRequestIsReadOnceItsBodyHasArrived() throws {
        let head = "PUT /api/samples/x/review?from=page HTTP/1.1\r\nHost: 127.0.0.1:8080\r\nContent-Length: 5\r\n\r\n"

        guard case .incomplete = HTTPRequest.parse(Data(head.utf8) + Data("abc".utf8)) else {
            Issue.record("A partial body should wait for more bytes")
            return
        }
        guard case .complete(let request) = HTTPRequest.parse(Data(head.utf8) + Data("abcde".utf8)) else {
            Issue.record("A full body should complete the request")
            return
        }
        #expect(request.method == "PUT")
        #expect(request.path == "/api/samples/x/review")
        #expect(request.headers["host"] == "127.0.0.1:8080")
        #expect(request.body == Data("abcde".utf8))
    }

    @Test
    func aRequestWithoutItsHeadersEndIsIncomplete() {
        guard case .incomplete = HTTPRequest.parse(Data("GET / HTTP/1.1\r\nHost: x".utf8)) else {
            Issue.record("Headers without their blank line should wait for more bytes")
            return
        }
    }

    @Test(arguments: [
        "NONSENSE\r\n\r\n",
        "GET / HTTP/1.1\r\nno colon here\r\n\r\n",
        "PUT / HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n",
    ])
    func aMalformedRequestIsInvalid(_ raw: String) {
        guard case .invalid = HTTPRequest.parse(Data(raw.utf8)) else {
            Issue.record("Expected \(raw.debugDescription) to be invalid")
            return
        }
    }
}
