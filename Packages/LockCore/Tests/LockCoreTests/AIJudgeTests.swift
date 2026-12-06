import Foundation
import LockCore
import XCTest

final class AIJudgeTests: XCTestCase {
    func testRequestShape() async throws {
        let jpeg = Data([0xff, 0xd8, 0xff, 0xd9])
        let todo = "英語の本を読む"
        let apiKey = "unit-test-\(UUID().uuidString)"
        let verdict = try await judge(apiKey: apiKey, model: "fixture-haiku", todo: todo, jpeg: jpeg) { request in
            XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.timeoutInterval, 15)
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), apiKey)
            XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
            XCTAssertEqual(request.value(forHTTPHeaderField: "content-type"), "application/json")

            let requestData = try requestBody(request)
            XCTAssertNil(requestData.range(of: Data(apiKey.utf8)))
            let body = try JSONDecoder().decode(MessagesBody.self, from: requestData)
            XCTAssertEqual(body.model, "fixture-haiku")
            XCTAssertGreaterThan(body.max_tokens, 0)
            XCTAssertEqual(body.messages.count, 1)
            let message = try XCTUnwrap(body.messages.first)
            XCTAssertEqual(message.role, "user")
            XCTAssertEqual(message.content.map(\.type), ["image", "text"])
            let image = try XCTUnwrap(message.content.first?.source)
            XCTAssertEqual(image.type, "base64")
            XCTAssertEqual(image.media_type, "image/jpeg")
            XCTAssertEqual(Data(base64Encoded: image.data), jpeg)
            XCTAssertTrue(message.content.last?.text?.contains(todo) == true)
            return try .text(Self.match)
        }
        XCTAssertEqual(verdict, JudgeVerdict(matches: true, reason: "本が写っています"))
    }

    func testParsesMatch() async throws {
        let result = try await judge { _ in try .text(Self.match) }
        XCTAssertEqual(result, JudgeVerdict(matches: true, reason: "本が写っています"))
    }

    func testParsesMismatchWithReasonFromFirstObject() async throws {
        let result = try await judge { _ in
            try .text("""
            判定結果
            ```json
            {"match":false,"reason":"{教材}ではありません"}
            ```
            {"match":true,"reason":"後続のオブジェクト"}
            """)
        }
        XCTAssertEqual(result, JudgeVerdict(matches: false, reason: "{教材}ではありません"))
    }

    func testNonJSONReplyThrowsBadResponse() async {
        await assertJudgeError(.badResponse) { _ in try .text("確認できませんでした") }
    }

    func testMalformedEnvelopeEmptyContentAndWrongMatchTypeThrowBadResponse() async {
        let bodies = [
            Data("not JSON".utf8),
            Data(#"{"content":[]}"#.utf8),
            Data(#"{"content":[{"text":"{\"match\":\"true\",\"reason\":\"text\"}"}]}"#.utf8),
        ]
        for body in bodies {
            await assertJudgeError(.badResponse) { _ in .http(200, body) }
        }
    }

    func testHTTP500ThrowsBadResponse() async {
        await assertJudgeError(.badResponse) { _ in try .text(Self.match, status: 500) }
    }

    func testOfflineThrowsNetwork() async {
        await assertJudgeError(.network) { _ in .failure(.notConnectedToInternet) }
    }

    func testTimeoutThrowsTimeout() async {
        await assertJudgeError(.timeout) { _ in .failure(.timedOut) }
    }

    func testMissingReasonThrowsBadResponseEvenForMatch() async {
        // Major: an incomplete verdict must not authorize photo unlock.
        await assertJudgeError(.badResponse) { _ in try .text(#"{"match":true}"#) }
    }

    func testMissingTextInFirstContentBlockThrowsBadResponse() async {
        // Minor: the wire contract requires the verdict in content[0].text.
        await assertJudgeError(.badResponse) { _ in
            .http(200, try JSONSerialization.data(withJSONObject: [
                "content": [["type": "other"], ["type": "text", "text": Self.match]],
            ]))
        }
    }

    private static let match = #"{"match":true,"reason":"本が写っています"}"#

    private func assertJudgeError(
        _ expected: JudgeError,
        file: StaticString = #filePath,
        line: UInt = #line,
        handler: @escaping JudgeURLProtocol.Handler
    ) async {
        do {
            let verdict = try await judge(handler: handler)
            XCTFail("Expected \(expected), received \(verdict)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? JudgeError, expected, file: file, line: line)
        }
    }

    private func judge(
        apiKey: String = "unit-test-\(UUID().uuidString)",
        model: String = "fixture-haiku",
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
        return try await AnthropicJudge(apiKey: apiKey, session: session, model: model)
            .judge(todo: todo, jpeg: jpeg)
    }

    func testGeminiRequestShapeAndParsing() async throws {
        let jpeg = Data([0xff, 0xd8, 0xff, 0xd9])
        let todo = "数学のノートを進める"
        let apiKey = "gemini-unit-test-\(UUID().uuidString)"
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [JudgeURLProtocol.self]
        let session = URLSession(configuration: configuration)
        JudgeURLProtocol.register({ request in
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
            let thinking = try XCTUnwrap(genCfg["thinkingConfig"] as? [String: Any])
            XCTAssertEqual(thinking["thinkingLevel"] as? String, "minimal")
            let contents = try XCTUnwrap(json["contents"] as? [[String: Any]])
            let parts = try XCTUnwrap(contents.first?["parts"] as? [[String: Any]])
            XCTAssertEqual(parts.count, 2)
            let inline = try XCTUnwrap(parts[0]["inline_data"] as? [String: Any])
            XCTAssertEqual(inline["mime_type"] as? String, "image/jpeg")
            XCTAssertEqual(Data(base64Encoded: inline["data"] as? String ?? ""), jpeg)
            XCTAssertTrue((parts[1]["text"] as? String)?.contains(todo) == true)

            let payload: [String: Any] = [
                "candidates": [[
                    "content": [
                        "parts": [
                            ["text": "内部思考", "thought": true],
                            ["text": "{\"match\":true,\"reason\":\"数学のノートとペンが写っています\"}"]
                        ]
                    ]
                ]]
            ]
            return .http(200, try JSONSerialization.data(withJSONObject: payload))
        }, for: apiKey)
        defer {
            session.invalidateAndCancel()
            JudgeURLProtocol.removeHandler(for: apiKey)
        }

        let verdict = try await GeminiJudge(apiKey: apiKey, session: session)
            .judge(todo: todo, jpeg: jpeg)
        XCTAssertEqual(verdict, JudgeVerdict(matches: true, reason: "数学のノートとペンが写っています"))
    }

    func testGeminiNon2xxThrowsBadResponse() async {
        let apiKey = "gemini-err-\(UUID().uuidString)"
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [JudgeURLProtocol.self]
        let session = URLSession(configuration: configuration)
        JudgeURLProtocol.register({ _ in .http(401, Data("{}".utf8)) }, for: apiKey)
        defer {
            session.invalidateAndCancel()
            JudgeURLProtocol.removeHandler(for: apiKey)
        }
        do {
            _ = try await GeminiJudge(apiKey: apiKey, session: session).judge(todo: "読書", jpeg: Data([1, 2]))
            XCTFail("Expected badResponse")
        } catch let error as JudgeError {
            XCTAssertEqual(error, .badResponse)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

private final class JudgeURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> Stub

    enum Stub {
        case http(Int, Data)
        case failure(URLError.Code)

        static func text(_ text: String, status: Int = 200) throws -> Self {
            let envelope = ["content": [["type": "text", "text": text]]]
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
        let key = request.value(forHTTPHeaderField: "x-api-key") ?? request.value(forHTTPHeaderField: "x-goog-api-key") ?? ""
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

private struct MessagesBody: Decodable {
    struct Message: Decodable {
        struct Content: Decodable {
            struct Source: Decodable {
                let type: String
                let media_type: String
                let data: String
            }

            let type: String
            let source: Source?
            let text: String?
        }

        let role: String
        let content: [Content]
    }

    let model: String
    let max_tokens: Int
    let messages: [Message]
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
