import Foundation
import LockCore
import XCTest

final class LockCoordinatorTests: XCTestCase {
    func testNoRuleClearsShieldAndReportsNotScheduled() throws {
        let fixture = try fixture(at: LockFixture.local(9))
        XCTAssertNil(try fixture.coordinator.currentRule())
        XCTAssertEqual(try fixture.coordinator.state(), .notScheduled)
        XCTAssertEqual(fixture.blocker.events, [.cleared])
    }

    func testLockedAppliesShield() throws {
        let fixture = try fixture(at: LockFixture.local(9, 30))
        let rule = LockFixture.rule()
        try fixture.coordinator.saveRule(rule)
        XCTAssertEqual(fixture.blocker.events, [.scheduled(rule), .applied])
        XCTAssertEqual(try fixture.coordinator.state(), .locked)
        XCTAssertEqual(fixture.blocker.events.last, .applied)
        XCTAssertTrue(try fixture.coordinator.history().isEmpty)
    }

    func testNotYetLockedDoesNotApplyShield() throws {
        let fixture = try fixture(at: LockFixture.local(6, 59))
        let rule = LockFixture.rule()
        try fixture.coordinator.saveRule(rule)
        XCTAssertEqual(try fixture.coordinator.state(), .notYetLocked(startsAt: LockFixture.local(7)))
        XCTAssertEqual(fixture.blocker.events, [.scheduled(rule), .cleared, .cleared])
    }

    func testSaveRuleSchedulesDailyAndPersistsRule() throws {
        let fixture = try fixture(at: LockFixture.local(9, day: 22))
        let rule = LockFixture.rule(proof: .timer(minutes: 30))
        try fixture.coordinator.saveRule(rule)
        XCTAssertEqual(try fixture.coordinator.currentRule(), rule)
        XCTAssertEqual(try fixture.store.loadRule(), rule)
        XCTAssertEqual(fixture.blocker.events, [.scheduled(rule), .cleared])
        XCTAssertEqual(try fixture.coordinator.state(), .notScheduled)
    }

    func testStateSettlesFinishedTimerAndClearsShield() throws {
        let started = LockFixture.local(7, 10)
        let end = LockFixture.local(7, 40)
        let fixture = try fixture(at: started)
        try fixture.coordinator.saveRule(LockFixture.rule(proof: .timer(minutes: 30), unlock: .minutes(10)))
        try fixture.coordinator.startTimer()
        XCTAssertEqual(fixture.blocker.events.last, .applied)
        XCTAssertEqual(try fixture.coordinator.state(), .timerRunning(endsAt: end))
        XCTAssertEqual(try fixture.store.loadRecord(for: fixture.day)?.timerEndsAt, end)

        let reopened = LockFixture.local(9)
        fixture.clock.set(reopened)
        let (relaunched, blocker) = fixture.relaunch()
        XCTAssertEqual(try relaunched.state(), .unlocked(until: LockFixture.local(9, 10)))
        XCTAssertEqual(blocker.events, [.cleared])
        let record = try XCTUnwrap(fixture.store.loadRecord(for: fixture.day))
        XCTAssertEqual(record.unlockedAt, reopened)
        XCTAssertEqual(record.firstActionAt, started)
        XCTAssertEqual(record.unlockMethod, .timer)
        XCTAssertNil(record.timerEndsAt)

        fixture.clock.set(LockFixture.local(9, 10))
        XCTAssertEqual(try relaunched.state(), .locked)
        XCTAssertEqual(blocker.events.last, .applied)
    }

    func testRelaunchUsesNewTimeZoneAndKeepsYesterdayHistory() throws {
        let instant = LockFixture.utc("2026-11-22T16:00:00Z")
        let losAngeles = LockFixture.calendar(in: "America/Los_Angeles")
        let fixture = try fixture(at: instant, calendar: losAngeles)
        try fixture.coordinator.saveRule(LockFixture.rule(unlock: .minutes(720), weekdays: [.sunday, .monday]))
        var yesterday = DayRecord.empty(DayKey(instant, calendar: losAngeles))
        yesterday.firstActionAt = instant
        yesterday.unlockedAt = instant
        yesterday.unlockMethod = .photo
        yesterday.photoRejectedCount = 3
        try fixture.store.saveRecord(yesterday)
        XCTAssertEqual(try fixture.coordinator.state(), .unlocked(until: instant.addingTimeInterval(12 * 3600)))

        let (tokyo, blocker) = fixture.relaunch(calendar: LockFixture.calendar)
        XCTAssertEqual(try tokyo.state(), .notYetLocked(startsAt: LockFixture.local(7)))
        XCTAssertEqual(blocker.events.last, .cleared)
        fixture.clock.set(LockFixture.local(7))
        XCTAssertEqual(try tokyo.state(), .locked)
        XCTAssertEqual(blocker.events.last, .applied)
        XCTAssertEqual(try tokyo.history(), [yesterday])
    }

    func testSubmitPhotoMatchUnlocksDownscalesAndPersistsOnlyRecord() async throws {
        let now = LockFixture.local(7, 10)
        let fixture = try fixture(at: now)
        let rule = LockFixture.rule(title: "日本語の本を読む")
        try fixture.coordinator.saveRule(rule)
        let input = try JPEGFixture.make(width: 4_032, height: 3_024)
        let accepted = JudgeVerdict(matches: true, reason: "本が写っています")
        let judge = StubJudge { todo, jpeg in
            XCTAssertEqual(todo, rule.title)
            let image = try JPEGFixture.image(jpeg)
            XCTAssertEqual(image.width, 768)
            XCTAssertEqual(image.height, 576)
            return accepted
        }

        let verdict = try await fixture.coordinator.submitPhoto(
            jpeg: input, judge: judge, capturedDay: fixture.day, expectedRule: rule
        )
        XCTAssertEqual(verdict, accepted)
        XCTAssertEqual(fixture.blocker.events.last, .cleared)
        XCTAssertEqual(try fixture.coordinator.state(), .unlocked(until: LockFixture.local(0, day: 24)))
        let record = try XCTUnwrap(fixture.store.loadRecord(for: fixture.day))
        XCTAssertEqual(record.firstActionAt, now)
        XCTAssertEqual(record.unlockedAt, now)
        XCTAssertEqual(record.unlockMethod, .photo)
        XCTAssertEqual(record.photoRejectedCount, 0)
        XCTAssertEqual(Set(try FileManager.default.subpathsOfDirectory(atPath: fixture.directory.path)),
                       ["records", "records/2026-11-23.json", "rule.json"])
        let recordURL = fixture.directory.appendingPathComponent("records/2026-11-23.json")
        let recordData = try Data(contentsOf: recordURL)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: recordData) as? [String: Any])
        XCTAssertEqual(Set(object.keys),
                       ["day", "firstActionAt", "unlockedAt", "unlockMethod", "escapeCount", "photoRejectedCount"])
    }

    func testSubmitPhotoRejectsPreviousCaptureDayBeforeDecodingOrSending() async throws {
        let beforeMidnight = LockFixture.local(23, 59, second: 59)
        let fixture = try fixture(at: beforeMidnight)
        let rule = LockFixture.rule(start: TimeOfDay(hour: 0, minute: 0))
        try fixture.coordinator.saveRule(rule)
        fixture.clock.set(LockFixture.local(0, day: 24))

        let shieldEvents = fixture.blocker.events
        let judge = StubJudge { _, _ in
            XCTFail("A photo from the previous day must not reach the judge")
            return JudgeVerdict(matches: true, reason: "fixture match")
        }
        do {
            _ = try await fixture.coordinator.submitPhoto(
                jpeg: Data(), judge: judge, capturedDay: fixture.day, expectedRule: rule
            )
            XCTFail("Expected the previous capture day to be rejected")
        } catch {
            XCTAssertEqual(error as? LockError, .notAllowed)
        }
        XCTAssertEqual(fixture.blocker.events, shieldEvents)
        XCTAssertTrue(try fixture.coordinator.history().isEmpty)
    }

    func testSubmitPhotoRejectsChangedRuleBeforeDecodingOrSending() async throws {
        let fixture = try fixture(at: LockFixture.local(8))
        let capturedRule = LockFixture.rule()
        try fixture.coordinator.saveRule(capturedRule)
        let replacement = LockFixture.rule(start: TimeOfDay(hour: 6, minute: 30))
        try fixture.coordinator.saveRule(replacement)

        let shieldEvents = fixture.blocker.events
        let judge = StubJudge { _, _ in
            XCTFail("A photo for a previous rule must not reach the judge")
            return JudgeVerdict(matches: true, reason: "fixture match")
        }
        do {
            _ = try await fixture.coordinator.submitPhoto(
                jpeg: Data(), judge: judge, capturedDay: fixture.day, expectedRule: capturedRule
            )
            XCTFail("Expected the previous rule to be rejected")
        } catch {
            XCTAssertEqual(error as? LockError, .notAllowed)
        }
        XCTAssertEqual(try fixture.coordinator.currentRule(), replacement)
        XCTAssertEqual(fixture.blocker.events, shieldEvents)
        XCTAssertTrue(try fixture.coordinator.history().isEmpty)
    }

    func testSubmitPhotoMismatchStaysLocked() async throws {
        let fixture = try fixture(at: LockFixture.local(7, 10))
        try fixture.coordinator.saveRule(LockFixture.rule())
        let mismatch = JudgeVerdict(matches: false, reason: "読書の証拠を確認できません")
        let jpeg = try JPEGFixture.make(width: 64, height: 64)
        let verdict = try await fixture.coordinator.submitPhoto(jpeg: jpeg, judge: StubJudge { _, _ in mismatch })

        XCTAssertEqual(verdict, mismatch)
        XCTAssertEqual(fixture.blocker.events.last, .applied)
        XCTAssertEqual(try fixture.coordinator.state(), .locked)
        let record = try XCTUnwrap(fixture.store.loadRecord(for: fixture.day))
        XCTAssertEqual(record.photoRejectedCount, 1)
        XCTAssertEqual(record.firstActionAt, LockFixture.local(7, 10))
        XCTAssertNil(record.unlockedAt)
        XCTAssertNil(record.unlockMethod)
    }

    func testJudgeFailureDoesNotCountAsRejectedAndAllowsRetryAndEscape() async throws {
        let now = LockFixture.local(7, 10)
        let fixture = try fixture(at: now)
        try fixture.coordinator.saveRule(LockFixture.rule())
        let jpeg = try JPEGFixture.make(width: 64, height: 64)
        let errors: [JudgeError] = [.network, .timeout, .badResponse]
        for error in errors {
            do {
                _ = try await fixture.coordinator.submitPhoto(jpeg: jpeg, judge: StubJudge { _, _ in throw error })
                XCTFail("Expected \(error)")
            } catch let actual {
                XCTAssertEqual(actual as? JudgeError, error)
            }
            XCTAssertNil(try fixture.store.loadRecord(for: fixture.day))
            XCTAssertEqual(try fixture.coordinator.state(), .locked)
        }

        let retry = JudgeVerdict(matches: false, reason: "証拠を確認できません")
        let result = try await fixture.coordinator.submitPhoto(jpeg: jpeg, judge: StubJudge { _, _ in retry })
        XCTAssertEqual(result, retry)
        let afterRetry = try XCTUnwrap(fixture.store.loadRecord(for: fixture.day))
        XCTAssertEqual(afterRetry.photoRejectedCount, 1)
        do {
            _ = try await fixture.coordinator.submitPhoto(jpeg: jpeg, judge: StubJudge { _, _ in
                throw JudgeError.timeout
            })
            XCTFail("Expected timeout")
        } catch {
            XCTAssertEqual(error as? JudgeError, .timeout)
        }
        XCTAssertEqual(try fixture.store.loadRecord(for: fixture.day), afterRetry)

        try fixture.coordinator.requestEscape()
        XCTAssertEqual(try fixture.coordinator.state(), .escapeWaiting(until: now.addingTimeInterval(180)))
        fixture.clock.set(now.addingTimeInterval(180))
        try fixture.coordinator.confirmEscape()
        XCTAssertEqual(fixture.blocker.events.last, .cleared)
        XCTAssertEqual(try fixture.store.loadRecord(for: fixture.day)?.unlockMethod, .escape)
        XCTAssertEqual(try fixture.store.loadRecord(for: fixture.day)?.photoRejectedCount, 1)
    }

    func testLockedTimerRuleDoesNotSendPhoto() async throws {
        let fixture = try fixture(at: LockFixture.local(8))
        try fixture.coordinator.saveRule(LockFixture.rule(proof: .timer(minutes: 30)))
        let jpeg = try JPEGFixture.make(width: 64, height: 64)
        let judge = StubJudge { _, _ in
            XCTFail("A timer rule must not send a photo")
            throw JudgeError.badResponse
        }
        do {
            _ = try await fixture.coordinator.submitPhoto(jpeg: jpeg, judge: judge)
            XCTFail("Expected a photo to be disallowed")
        } catch {
            XCTAssertEqual(error as? LockError, .notAllowed)
        }
        XCTAssertTrue(try fixture.coordinator.history().isEmpty)
    }

    func testEscapeFlowSurvivesRestart() throws {
        let now = LockFixture.local(7, 10)
        let fixture = try fixture(at: now)
        let deadline = now.addingTimeInterval(180)
        try fixture.coordinator.saveRule(LockFixture.rule())
        try fixture.coordinator.requestEscape()
        XCTAssertEqual(try fixture.store.loadRecord(for: fixture.day)?.escapeAvailableAt, deadline)

        fixture.clock.set(now.addingTimeInterval(179))
        let (beforeDeadline, waitingBlocker) = fixture.relaunch()
        XCTAssertEqual(try beforeDeadline.state(), .escapeWaiting(until: deadline))
        XCTAssertThrowsError(try beforeDeadline.confirmEscape()) { XCTAssertEqual($0 as? LockError, .tooEarly) }
        XCTAssertEqual(waitingBlocker.events.last, .applied)

        fixture.clock.set(deadline)
        let (afterDeadline, newBlocker) = fixture.relaunch()
        try afterDeadline.confirmEscape()
        XCTAssertEqual(newBlocker.events, [.cleared])
        XCTAssertEqual(try afterDeadline.state(), .unlocked(until: LockFixture.local(0, day: 24)))
        let record = try XCTUnwrap(fixture.store.loadRecord(for: fixture.day))
        XCTAssertEqual(record.unlockedAt, deadline)
        XCTAssertEqual(record.unlockMethod, .escape)
        XCTAssertEqual(record.escapeCount, 1)
        XCTAssertNil(record.escapeAvailableAt)
    }

    func testHistoryNewestFirst() throws {
        let fixture = try fixture(at: LockFixture.local(7, 10))
        let yesterday = LockFixture.record(at: LockFixture.local(7, day: 22))
        let today = LockFixture.record(at: LockFixture.local(7))
        let tomorrow = LockFixture.record(at: LockFixture.local(7, day: 24))
        for record in [today, yesterday, tomorrow] {
            try fixture.store.saveRecord(record)
        }
        XCTAssertEqual(try fixture.coordinator.history(), [tomorrow, today, yesterday])
    }

    func testPhotoResultFromYesterdayDoesNotUnlockToday() async throws {
        // Major: a photo taken for yesterday cannot satisfy today's lock.
        let fixture = try fixture(at: LockFixture.local(23, 59))
        try fixture.coordinator.saveRule(LockFixture.rule(start: TimeOfDay(hour: 0, minute: 0)))
        let jpeg = try JPEGFixture.make(width: 64, height: 64)
        let midnight = LockFixture.local(0, day: 24)
        let judge = StubJudge { _, _ in
            fixture.clock.set(midnight)
            return JudgeVerdict(matches: true, reason: "本が写っています")
        }

        do {
            _ = try await fixture.coordinator.submitPhoto(jpeg: jpeg, judge: judge)
            XCTFail("The verdict must be rejected after the local day changes")
        } catch {
            XCTAssertEqual(error as? LockError, .notAllowed)
        }
        XCTAssertEqual(fixture.clock.read(), midnight)
        XCTAssertEqual(fixture.blocker.events.last, .applied)
        XCTAssertEqual(try fixture.coordinator.state(), .locked)
        XCTAssertTrue(try fixture.coordinator.history().isEmpty, "今日の記録に前日の写真判定を書き込みました")
    }

    func testPhotoResultForOldRuleDoesNotUnlockEditedRule() async throws {
        // Major: the photo was evaluated against the previous title.
        let fixture = try fixture(at: LockFixture.local(8))
        try fixture.coordinator.saveRule(LockFixture.rule(title: "読書"))
        let jpeg = try JPEGFixture.make(width: 64, height: 64)
        let replacement = LockFixture.rule(title: "筋トレ")
        let judge = StubJudge { todo, _ in
            XCTAssertEqual(todo, "読書")
            try fixture.coordinator.saveRule(replacement)
            return JudgeVerdict(matches: true, reason: "本が写っています")
        }

        do {
            _ = try await fixture.coordinator.submitPhoto(jpeg: jpeg, judge: judge)
            XCTFail("The verdict must be rejected after the rule changes")
        } catch {
            XCTAssertEqual(error as? LockError, .notAllowed)
        }
        XCTAssertEqual(try fixture.coordinator.currentRule(), replacement)
        XCTAssertEqual(fixture.blocker.events.last, .applied)
        XCTAssertEqual(try fixture.coordinator.state(), .locked)
        XCTAssertNil(try fixture.store.loadRecord(for: fixture.day), "変更後のルールに旧ルールの写真判定を書き込みました")
    }

    func testExpiredTimerReleasesShieldDuringEscapeConfirmation() throws {
        // Major: settling the timer persists the unlock even if the pending action fails.
        let start = LockFixture.local(7, 10)
        let fixture = try fixture(at: start)
        try fixture.coordinator.saveRule(LockFixture.rule(proof: .timer(minutes: 1)))
        try fixture.coordinator.startTimer()
        try fixture.coordinator.requestEscape()
        XCTAssertEqual(fixture.blocker.events.last, .applied)

        let refreshedAt = start.addingTimeInterval(180)
        fixture.clock.set(refreshedAt)
        XCTAssertThrowsError(try fixture.coordinator.confirmEscape()) {
            XCTAssertEqual($0 as? LockError, .notAllowed)
        }
        let record = try XCTUnwrap(fixture.store.loadRecord(for: fixture.day))
        XCTAssertEqual(record.unlockedAt, refreshedAt)
        XCTAssertEqual(record.unlockMethod, .timer)
        XCTAssertNil(record.timerEndsAt)
        XCTAssertNil(record.escapeAvailableAt)
        XCTAssertEqual(record.escapeCount, 0)
        XCTAssertEqual(fixture.blocker.events.last, .cleared, "解除の保存後もシールドが適用されたままです")
    }

    private func fixture(at now: Date, calendar: Calendar = LockFixture.calendar) throws -> CoordinatorFixture {
        CoordinatorFixture(directory: try temporaryStoreDirectory(), now: now, calendar: calendar)
    }
}

private struct CoordinatorFixture: Sendable {
    let directory: URL
    let store: FileRecordStore
    let clock: TestClock
    let blocker: SpyBlocker
    let coordinator: LockCoordinator
    let day: DayKey

    init(directory: URL, now: Date, calendar: Calendar) {
        let store = FileRecordStore(directory: directory)
        let clock = TestClock(now)
        let blocker = SpyBlocker()
        self.directory = directory
        self.store = store
        self.clock = clock
        self.blocker = blocker
        coordinator = LockCoordinator(store: store, blocker: blocker, calendar: calendar, now: clock.read)
        day = DayKey(now, calendar: calendar)
    }

    func relaunch(calendar: Calendar = LockFixture.calendar) -> (LockCoordinator, SpyBlocker) {
        let blocker = SpyBlocker()
        let store = FileRecordStore(directory: directory)
        return (LockCoordinator(store: store, blocker: blocker, calendar: calendar, now: clock.read), blocker)
    }
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var time: Date

    init(_ time: Date) { self.time = time }

    func read() -> Date { lock.withLock { time } }

    func set(_ time: Date) { lock.withLock { self.time = time } }
}

private final class SpyBlocker: Blocker, @unchecked Sendable {
    enum Event: Equatable {
        case scheduled(LockRule)
        case applied
        case cleared
    }

    private let lock = NSLock()
    private var recorded: [Event] = []
    var events: [Event] { lock.withLock { recorded } }

    func applyShield() throws { lock.withLock { recorded.append(.applied) } }
    func clearShield() { lock.withLock { recorded.append(.cleared) } }
    func scheduleDaily(rule: LockRule) throws { lock.withLock { recorded.append(.scheduled(rule)) } }
}

private struct StubJudge: AIJudge {
    let verdict: @Sendable (String, Data) throws -> JudgeVerdict

    func judge(todo: String, jpeg: Data) async throws -> JudgeVerdict {
        try verdict(todo, jpeg)
    }
}
