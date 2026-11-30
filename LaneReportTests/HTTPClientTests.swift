import XCTest

/// Intercepts requests in-process — no network.
private final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler:
        ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: APIError.decoding("no stub"))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class HTTPClientTests: XCTestCase {
    private struct Greeting: Decodable { let hello: String }

    private var client: HTTPClient!
    private var capturedRequest: URLRequest?

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        client = HTTPClient(session: URLSession(configuration: config))
        StubURLProtocol.handler = { [weak self] request in
            self?.capturedRequest = request
            let url = request.url!
            let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data("{\"hello\":\"world\"}".utf8))
        }
    }

    override func tearDown() {
        StubURLProtocol.handler = nil
        super.tearDown()
    }

    private func stub(_ status: Int, body: String = "{}") {
        StubURLProtocol.handler = { [weak self] request in
            self?.capturedRequest = request
            let response = HTTPURLResponse(
                url: request.url!, statusCode: status,
                httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }
    }

    func testDecodesSuccessfulResponse() async throws {
        let g: Greeting = try await client.get(URL(string: "https://api.test/x")!)
        XCTAssertEqual(g.hello, "world")
    }

    func testNon2xxThrowsHTTPErrorWithBody() async {
        stub(404, body: "not here")
        do {
            let _: Greeting = try await client.get(URL(string: "https://api.test/x")!)
            XCTFail("expected throw")
        } catch let APIError.http(code, msg) {
            XCTAssertEqual(code, 404)
            XCTAssertEqual(msg, "not here")
        } catch {
            XCTFail("wrong error type: \(error)")
        }
    }

    func testMalformedJSONThrowsDecodingError() async {
        stub(200, body: "not json")
        do {
            let _: Greeting = try await client.get(URL(string: "https://api.test/x")!)
            XCTFail("expected throw")
        } catch let APIError.decoding(msg) {
            XCTAssertFalse(msg.isEmpty)
        } catch {
            XCTFail("wrong error type: \(error)")
        }
    }

    func testSendsAcceptAndUserAgentAndCustomHeaders() async throws {
        stub(200, body: "{\"hello\":\"x\"}")
        let _: Greeting = try await client.get(
            URL(string: "https://api.test/x")!,
            headers: ["Authorization": "Bearer tok"])
        let req = try XCTUnwrap(capturedRequest)
        XCTAssertEqual(req.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
        XCTAssertNotNil(req.value(forHTTPHeaderField: "User-Agent"))
    }

    func testURLBuilderEncodesQueryItems() throws {
        let url = try APIClientDefaults.url(
            "https://api.test", "/repos/x/runs",
            query: ["per_page": "1", "q": "a b"])
        XCTAssertEqual(url.host(), "api.test")
        XCTAssertEqual(url.path, "/repos/x/runs")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertTrue(items?.contains(URLQueryItem(name: "per_page", value: "1")) == true)
        XCTAssertTrue(items?.contains(URLQueryItem(name: "q", value: "a b")) == true)
    }

    func testURLBuilderRejectsMalformedBase() {
        XCTAssertThrowsError(try APIClientDefaults.url("ht!tp://%%%", "/x")) {
            guard case APIError.badURL = $0 else {
                return XCTFail("expected badURL, got \($0)")
            }
        }
    }
}
