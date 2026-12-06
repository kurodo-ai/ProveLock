import Foundation
import LockCore
import XCTest

final class LiveJudgeSmokeTests: XCTestCase {
    func testLiveJudgeRejectsBlankImage() async throws {
        let key = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]
        try XCTSkipUnless(key?.isEmpty == false, "ANTHROPIC_API_KEY is unset or empty")
        guard let key else { return }

        let blank = try JPEGFixture.make(width: 256, height: 256)
        let result = try await AnthropicJudge(apiKey: key).judge(todo: "読書", jpeg: blank)
        XCTAssertFalse(result.matches)
    }
}
