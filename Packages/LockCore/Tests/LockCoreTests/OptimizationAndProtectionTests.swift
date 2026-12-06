import Foundation
import XCTest
@testable import LockCore

final class OptimizationAndProtectionTests: XCTestCase {

    // MARK: - StrictProtectionPolicy

    func testStrictProtectionEnforcementMatrix() {
        XCTAssertFalse(StrictProtectionPolicy.shouldEnforce(mode: .off, isShieldActive: false))
        XCTAssertFalse(StrictProtectionPolicy.shouldEnforce(mode: .off, isShieldActive: true))

        XCTAssertFalse(StrictProtectionPolicy.shouldEnforce(mode: .whileLocked, isShieldActive: false))
        XCTAssertTrue(StrictProtectionPolicy.shouldEnforce(mode: .whileLocked, isShieldActive: true))

        XCTAssertTrue(StrictProtectionPolicy.shouldEnforce(mode: .alwaysOn, isShieldActive: false))
        XCTAssertTrue(StrictProtectionPolicy.shouldEnforce(mode: .alwaysOn, isShieldActive: true))
    }

    func testStrictProtectionWeakeningGuards() {
        // Strengthening is always immediate, even while locked.
        XCTAssertEqual(
            StrictProtectionPolicy.evaluateChange(from: .off, to: .whileLocked, isLocked: true),
            .allowedImmediately
        )
        XCTAssertEqual(
            StrictProtectionPolicy.evaluateChange(from: .whileLocked, to: .alwaysOn, isLocked: true),
            .allowedImmediately
        )

        // Weakening is blocked while locked.
        XCTAssertEqual(
            StrictProtectionPolicy.evaluateChange(from: .whileLocked, to: .off, isLocked: true),
            .blockedWhileLocked
        )
        XCTAssertEqual(
            StrictProtectionPolicy.evaluateChange(from: .alwaysOn, to: .whileLocked, isLocked: true),
            .blockedWhileLocked
        )

        // Weakening `.alwaysOn` while unlocked requires the 3-minute friction wait.
        XCTAssertEqual(
            StrictProtectionPolicy.evaluateChange(from: .alwaysOn, to: .off, isLocked: false),
            .requiresWait(seconds: 180)
        )
        XCTAssertEqual(
            StrictProtectionPolicy.evaluateChange(from: .alwaysOn, to: .whileLocked, isLocked: false),
            .requiresWait(seconds: 180)
        )

        // Turning off `.whileLocked` while unlocked is immediate.
        XCTAssertEqual(
            StrictProtectionPolicy.evaluateChange(from: .whileLocked, to: .off, isLocked: false),
            .allowedImmediately
        )

        // Developer override bypasses waits & lock guards.
        XCTAssertEqual(
            StrictProtectionPolicy.evaluateChange(from: .alwaysOn, to: .off, isLocked: true, allowInstantOverride: true),
            .allowedImmediately
        )
    }

    // MARK: - PhotoQualityGate

    func testPhotoQualityGateRejectsDarkBrightAndFlat() {
        XCTAssertEqual(PhotoQualityGate.evaluate(lumaSamples: Array(repeating: 4, count: 1024)), .tooDark)
        XCTAssertEqual(PhotoQualityGate.evaluate(lumaSamples: Array(repeating: 252, count: 1024)), .tooBright)
        XCTAssertEqual(PhotoQualityGate.evaluate(lumaSamples: Array(repeating: 128, count: 1024)), .tooFlat)
    }

    func testPhotoQualityGateAcceptsDetailedScene() {
        let samples: [UInt8] = (0..<1024).map { idx in
            UInt8((idx * 37) % 220 + 20)
        }
        XCTAssertNil(PhotoQualityGate.evaluate(lumaSamples: samples))
    }

    // MARK: - PhotoJudgeQuota

    func testPhotoJudgeQuotaCooldownDailyCapAndReset() {
        let t0 = Date(timeIntervalSince1970: 1_796_400_000)
        let day1 = DayKey(t0, calendar: .current)
        let day2 = DayKey(t0.addingTimeInterval(86_400), calendar: .current)

        var quota = PhotoJudgeQuota(day: day1)
        XCTAssertEqual(quota.check(for: day1, now: t0, dailyLimit: 2, cooldownSeconds: 4), .allowed(remainingAfterThis: 1))

        quota.recordAttempt(for: day1, now: t0)
        // 1.5s later -> cooldown
        XCTAssertEqual(
            quota.check(for: day1, now: t0.addingTimeInterval(1.5), dailyLimit: 2, cooldownSeconds: 4),
            .cooldown(remainingSeconds: 3)
        )
        // 5s later -> allowed
        XCTAssertEqual(
            quota.check(for: day1, now: t0.addingTimeInterval(5), dailyLimit: 2, cooldownSeconds: 4),
            .allowed(remainingAfterThis: 0)
        )

        quota.recordAttempt(for: day1, now: t0.addingTimeInterval(5))
        // Limit reached
        XCTAssertEqual(
            quota.check(for: day1, now: t0.addingTimeInterval(30), dailyLimit: 2, cooldownSeconds: 4),
            .dailyLimitReached(limit: 2)
        )

        // Next day resets automatically
        XCTAssertEqual(
            quota.check(for: day2, now: t0.addingTimeInterval(86_400), dailyLimit: 2, cooldownSeconds: 4),
            .allowed(remainingAfterThis: 1)
        )
    }

    // MARK: - Gemini Cost Optimization Payload

    func testGeminiRequestIncludesCostOptimizationFields() throws {
        let judge = GeminiJudge(apiKey: "test-key")
        let request = try judge.makeRequest(todo: "読書", jpeg: Data([0xff, 0xd8, 0xff, 0xd9]))
        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let genCfg = try XCTUnwrap(json["generationConfig"] as? [String: Any])

        XCTAssertEqual(genCfg["mediaResolution"] as? String, "MEDIA_RESOLUTION_LOW")
        XCTAssertEqual(genCfg["maxOutputTokens"] as? Int, 120)
        XCTAssertEqual(genCfg["responseMimeType"] as? String, "application/json")
        let schema = try XCTUnwrap(genCfg["responseSchema"] as? [String: Any])
        XCTAssertEqual(schema["type"] as? String, "OBJECT")
        XCTAssertEqual(schema["required"] as? [String], ["match", "reason"])
    }

    // MARK: - PreLockReminderPlanner

    func testPreLockReminderPlannerSchedulesFiveMinutesBeforeAndSkipsCompleted() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))

        let now = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 19, minute: 0)))
        let doneItem = TodoItem(title: "英語", schedule: .recurring(weekdays: Set(Weekday.allCases)), startTime: TimeOfDay(hour: 19, minute: 30), proof: .photo)
        let upcomingItem = TodoItem(title: "数学", schedule: .recurring(weekdays: Set(Weekday.allCases)), startTime: TimeOfDay(hour: 20, minute: 0), proof: .timer(minutes: 25))
        let config = TodoConfig(mode: .perTodo, items: [doneItem, upcomingItem])

        let reminders = PreLockReminderPlanner.plan(
            config: config,
            now: now,
            completedTodayIds: [doneItem.id],
            calendar: cal
        )

        // Today's doneItem (19:25) should be skipped, today's upcomingItem (19:55) should fire first,
        // and tomorrow's 19:25 + 19:55 should follow.
        XCTAssertEqual(reminders.count, 3)
        let firstComponents = cal.dateComponents([.day, .hour, .minute], from: reminders[0].fireDate)
        XCTAssertEqual(firstComponents.day, 5)
        XCTAssertEqual(firstComponents.hour, 19)
        XCTAssertEqual(firstComponents.minute, 55)
        XCTAssertTrue(reminders[0].body.contains("数学"))
    }
}
