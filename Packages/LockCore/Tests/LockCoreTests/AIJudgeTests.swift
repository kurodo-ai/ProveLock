import Foundation
import LockCore
import XCTest

final class AIJudgeTests: XCTestCase {
    func testGeminiRequestShapeAndThoughtFiltering() async throws {
        let jpeg = Data([0xff, 0xd8, 0xff, 0xd9])
        let todo = "数学の参考書"
        let apiKey = "gemini-test-\(UUID().uuidString)"
        let verdict = try await runGemini(apiKey: apiKey, todo: todo, jpeg: jpeg) { request in
            XCTAssertEqual(
                request.url?.absoluteString,
                "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent"
            )
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.timeoutInterval, 20)
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), apiKey)
            XCTAssertEqual(request.value(forHTTPHeaderField: "content-type"), "application/json")
            XCTAssertNil(request.url?.query)

            let bodyData = try requestBody(request)
            XCTAssertNil(bodyData.range(of: Data(apiKey.utf8)))
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
            let genCfg = try XCTUnwrap(json["generationConfig"] as? [String: Any])
            XCTAssertEqual(genCfg["responseMimeType"] as? String, "application/json")
            XCTAssertEqual(genCfg["mediaResolution"] as? String, "MEDIA_RESOLUTION_LOW")
            let thinking = try XCTUnwrap(genCfg["thinkingConfig"] as? [String: Any])
            XCTAssertEqual(thinking["thinkingLevel"] as? String, "minimal")
            let contents = try XCTUnwrap(json["contents"] as? [[String: Any]])
            let parts = try XCTUnwrap(contents.first?["parts"] as? [[String: Any]])
            XCTAssertEqual(parts.count, 2)
            let inline = try XCTUnwrap(parts[0]["inline_data"] as? [String: Any])
            XCTAssertEqual(inline["mime_type"] as? String, "image/jpeg")
            XCTAssertEqual(Data(base64Encoded: inline["data"] as? String ?? ""), jpeg)
            XCTAssertTrue((parts[1]["text"] as? String)?.contains(todo) == true)

            return try .geminiParts([
                ["text": "内部思考", "thought": true],
                ["text": #"{"match":true,"reason":"数学のノートとペンが写っています"}"#],
            ])
        }
        XCTAssertEqual(verdict, JudgeVerdict(matches: true, reason: "数学のノートとペンが写っています"))
    }

    func testGeminiParsesMismatchFromFirstBalancedJSONObject() async throws {
        let result = try await runGemini { _ in
            try .geminiText("""
            判定結果
            ```json
            {"match":false,"reason":"{教材}ではありません"}
            ```
            {"match":true,"reason":"後続のオブジェクト"}
            """)
        }
        XCTAssertEqual(result, JudgeVerdict(matches: false, reason: "{教材}ではありません"))
    }

    func testGeminiErrorsAndMalformedResponses() async {
        await assertGeminiError(.badResponse) { _ in try .geminiText("確認できませんでした") }
        await assertGeminiError(.badResponse) { _ in .http(200, Data("not JSON".utf8)) }
        await assertGeminiError(.badResponse) { _ in .http(200, Data(#"{"candidates":[]}"#.utf8)) }
        await assertGeminiError(.badResponse) { _ in try .geminiText(#"{"match":true}"#) }
        await assertGeminiError(.badResponse) { _ in .http(401, Data("{}".utf8)) }
        await assertGeminiError(.badResponse) { _ in .http(500, Data("{}".utf8)) }
        await assertGeminiError(.network) { _ in .failure(.notConnectedToInternet) }
        await assertGeminiError(.timeout) { _ in .failure(.timedOut) }
    }

    func testProxyPhotoJudgeRequestAndResponse() async throws {
        let jpeg = Data([0xff, 0xd8, 0x01, 0xff, 0xd9])
        let token = "proxy-token-\(UUID().uuidString)"
        let endpoint = try XCTUnwrap(URL(string: "https://judge.example.com/v1/judge"))

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [JudgeURLProtocol.self]
        let session = URLSession(configuration: configuration)
        JudgeURLProtocol.register({ request in
            XCTAssertEqual(request.url, endpoint)
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "authorization"), "Bearer \(token)")
            XCTAssertNil(request.value(forHTTPHeaderField: "x-goog-api-key"))

            let bodyData = try requestBody(request)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
            XCTAssertEqual(json["todo"] as? String, "英単語 15分")
            XCTAssertEqual(Data(base64Encoded: json["jpegBase64"] as? String ?? ""), jpeg)

            return .http(200, Data(#"{"match":true,"reason":"単語帳が写っています"}"#.utf8))
        }, for: "Bearer \(token)")
        defer {
            session.invalidateAndCancel()
            JudgeURLProtocol.removeHandler(for: "Bearer \(token)")
        }

        let verdict = try await ProxyPhotoJudge(endpoint: endpoint, clientToken: token, session: session)
            .judge(todo: "英単語 15分", jpeg: jpeg)
        XCTAssertEqual(verdict, JudgeVerdict(matches: true, reason: "単語帳が写っています"))
    }

    func testProxyPhotoJudgePropagatesTimeoutAndBadResponse() async throws {
        let token = "proxy-err-\(UUID().uuidString)"
        let endpoint = try XCTUnwrap(URL(string: "https://judge.example.com/v1/judge"))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [JudgeURLProtocol.self]
        let session = URLSession(configuration: configuration)
        JudgeURLProtocol.register({ _ in .failure(.timedOut) }, for: "Bearer \(token)")
        defer {
            session.invalidateAndCancel()
            JudgeURLProtocol.removeHandler(for: "Bearer \(token)")
        }

        do {
            _ = try await ProxyPhotoJudge(endpoint: endpoint, clientToken: token, session: session)
                .judge(todo: "読書", jpeg: Data([1, 2]))
            XCTFail("Expected timeout")
        } catch let error as JudgeError {
            XCTAssertEqual(error, .timeout)
        }
    }

    // MARK: - Helpers

    private func assertGeminiError(
        _ expected: JudgeError,
        file: StaticString = #filePath,
        line: UInt = #line,
        handler: @escaping JudgeURLProtocol.Handler
    ) async {
        do {
            let verdict = try await runGemini(handler: handler)
            XCTFail("Expected \(expected), received \(verdict)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? JudgeError, expected, file: file, line: line)
        }
    }

    private func runGemini(
        apiKey: String = "gemini-unit-\(UUID().uuidString)",
        todo: String = "読書",
        jpeg: Data = Data([0xff, 0xd8, 0xff, 0xd9]),
        handler: @escaping JudgeURLProtocol.Handler
    ) async throws -> JudgeVerdict {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [JudgeURLProtocol.self]
        let session = URLSession(configuration: configuration)
        JudgeURLProtocol.register(handler, for: apiKey)
        defer {
            session.invalidateAndCancel()
            JudgeURLProtocol.removeHandler(for: apiKey)
        }
        return try await GeminiJudge(apiKey: apiKey, session: session).judge(todo: todo, jpeg: jpeg)
    }
}

private final class JudgeURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> Stub

    enum Stub {
        case http(Int, Data)
        case failure(URLError.Code)

        static func geminiText(_ text: String, status: Int = 200) throws -> Self {
            try geminiParts([["text": text]], status: status)
        }

        static func geminiParts(_ parts: [[String: Any]], status: Int = 200) throws -> Self {
            let envelope: [String: Any] = ["candidates": [["content": ["parts": parts]]]]
            return .http(status, try JSONSerialization.data(withJSONObject: envelope))
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]

    static func register(_ handler: @escaping Handler, for key: String) {
        lock.withLock { handlers[key] = handler }
    }

    static func removeHandler(for key: String) {
        lock.withLock { handlers[key] = nil }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let key = request.value(forHTTPHeaderField: "x-goog-api-key")
            ?? request.value(forHTTPHeaderField: "authorization")
            ?? ""
        guard let handler = Self.lock.withLock({ Self.handlers[key] }) else {
            XCTFail("The mock did not receive the expected request")
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        do {
            switch try handler(request) {
            case let .http(status, data):
                let response = try XCTUnwrap(HTTPURLResponse(
                    url: try XCTUnwrap(request.url),
                    statusCode: status,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                ))
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            case let .failure(code):
                client?.urlProtocol(self, didFailWithError: URLError(code))
            }
        } catch {
            XCTFail("Could not handle the mocked request: \(error)")
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private func requestBody(_ request: URLRequest) throws -> Data {
    if let data = request.httpBody { return data }
    let stream = try XCTUnwrap(request.httpBodyStream, "The request has no body")
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4_096)
    while true {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count < 0 { throw stream.streamError ?? URLError(.cannotDecodeRawData) }
        if count == 0 { return data }
        data.append(contentsOf: buffer.prefix(count))
    }
}
