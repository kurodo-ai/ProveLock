import Foundation
import LockCore
import XCTest

final class LockEngineStateTests: XCTestCase {
    func testNotScheduledOnUnlistedWeekday() {
        let now = LockFixture.local(7, day: 22)
        XCTAssertEqual(engine().state(record: LockFixture.record(at: now), now: now), .notScheduled)
    }

    func testNotYetLockedBeforeStartTime() {
        let now = LockFixture.local(6, 59)
        XCTAssertEqual(engine().state(record: LockFixture.record(at: now), now: now),
                       .notYetLocked(startsAt: LockFixture.local(7)))
    }

    func testLockedAfterStartTime() {
        let start = LockFixture.local(7)
        let record = LockFixture.record(at: start)
        XCTAssertEqual(engine().state(record: record, now: start.addingTimeInterval(-1)),
                       .notYetLocked(startsAt: start))
        XCTAssertEqual(engine().state(record: record, now: start), .locked)
    }

    func testLockedWhenRuleSavedAfterStartTime() {
        let now = LockFixture.local(9, 30)
        XCTAssertEqual(engine().state(record: LockFixture.record(at: now), now: now), .locked)
    }

    func testUnlockedUntilEndOfDay() {
        let now = LockFixture.local(12)
        var record = LockFixture.record(at: now)
        record.unlockedAt = LockFixture.local(7, 30)
        record.unlockMethod = .photo
        XCTAssertEqual(engine().state(record: record, now: now), .unlocked(until: LockFixture.local(0, day: 24)))
    }

    func testTimedUnlockExpiresAndRelocks() {
        var record = LockFixture.record(at: LockFixture.local(7))
        record.unlockedAt = LockFixture.local(7)
        record.unlockMethod = .photo
        let engine = engine(LockFixture.rule(unlock: .minutes(30)))

        XCTAssertEqual(engine.state(record: record, now: LockFixture.local(7, 29)),
                       .unlocked(until: LockFixture.local(7, 30)))
        XCTAssertEqual(engine.state(record: record, now: LockFixture.local(7, 30)), .locked)
        XCTAssertEqual(engine.state(record: record, now: LockFixture.local(7, 31)), .locked)
    }

    func testTimerRunning() {
        let now = LockFixture.local(7)
        let end = LockFixture.local(7, 30)
        var record = LockFixture.record(at: now)
        record.timerEndsAt = end
        let engine = engine(LockFixture.rule(proof: .timer(minutes: 30)))
        XCTAssertEqual(engine.state(record: record, now: now), .timerRunning(endsAt: end))
        XCTAssertEqual(engine.state(record: record, now: end), .locked)
    }

    func testEscapeWaiting() {
        let now = LockFixture.local(7)
        let deadline = now.addingTimeInterval(180)
        var record = LockFixture.record(at: now)
        record.escapeAvailableAt = deadline
        XCTAssertEqual(engine().state(record: record, now: now), .escapeWaiting(until: deadline))
        XCTAssertEqual(engine().state(record: record, now: deadline), .locked)
    }

    func testPlainBlockUnlocksAtEndTime() {
        let now = LockFixture.local(7, 30)
        let record = LockFixture.record(at: now)
        let engine = engine(LockFixture.rule(proof: .plain(until: TimeOfDay(hour: 8, minute: 0))))
        XCTAssertEqual(engine.state(record: record, now: now), .locked)
        XCTAssertEqual(engine.state(record: record, now: LockFixture.local(7, 59, second: 59)), .locked)
        XCTAssertEqual(engine.state(record: record, now: LockFixture.local(8)),
                       .unlocked(until: LockFixture.local(0, day: 24)))
    }

    func testNewDayStartsFresh() {
        let today = LockFixture.local(7, day: 24)
        var yesterday = LockFixture.record(at: LockFixture.local(23, 59))
        yesterday.unlockedAt = LockFixture.local(23, 59)
        yesterday.unlockMethod = .photo
        yesterday.timerEndsAt = today.addingTimeInterval(600)
        yesterday.escapeAvailableAt = today.addingTimeInterval(120)
        let engine = engine(LockFixture.rule(unlock: .minutes(720)))
        XCTAssertEqual(engine.state(record: yesterday, now: LockFixture.local(0, day: 24)),
                       .notYetLocked(startsAt: today))
        XCTAssertEqual(engine.state(record: yesterday, now: today), .locked)
    }

    func testStatePriorityWithOverlappingFields() {
        let now = LockFixture.local(8)
        let wait = now.addingTimeInterval(120)
        let timer = now.addingTimeInterval(600)
        let tomorrow = LockFixture.local(0, day: 24)
        var record = LockFixture.record(at: now)
        record.unlockedAt = LockFixture.local(7, 45)
        record.unlockMethod = .photo
        record.escapeAvailableAt = wait
        record.timerEndsAt = timer

        XCTAssertEqual(engine(LockFixture.rule(weekdays: [.sunday])).state(record: record, now: now),
                       .notScheduled)
        let late = engine(LockFixture.rule(start: TimeOfDay(hour: 9, minute: 0)))
        XCTAssertEqual(late.state(record: record, now: now), .notYetLocked(startsAt: LockFixture.local(9)))
        let plain = engine(LockFixture.rule(proof: .plain(until: TimeOfDay(hour: 8, minute: 0)),
                                           unlock: .minutes(30)))
        XCTAssertEqual(plain.state(record: record, now: now), .unlocked(until: LockFixture.local(8, 15)))

        record.unlockedAt = nil
        record.unlockMethod = nil
        XCTAssertEqual(plain.state(record: record, now: now), .unlocked(until: tomorrow))
        XCTAssertEqual(engine().state(record: record, now: now), .escapeWaiting(until: wait))
        XCTAssertEqual(engine().state(record: record, now: wait), .timerRunning(endsAt: timer))
    }

    func testDifferentTimeZoneReevaluatesLocalStartAndRecordDay() {
        let now = LockFixture.utc("2026-11-22T16:00:00Z")
        let rule = LockFixture.rule(weekdays: [.sunday, .monday])
        let losAngeles = LockFixture.calendar(in: "America/Los_Angeles")
        var record = DayRecord.empty(DayKey(now, calendar: losAngeles))
        record.unlockedAt = now
        record.unlockMethod = .photo

        let westCoast = LockEngine(rule: rule, calendar: losAngeles)
        XCTAssertEqual(westCoast.state(record: record, now: now),
                       .unlocked(until: LockFixture.utc("2026-11-23T08:00:00Z")))
        XCTAssertEqual(engine(rule).state(record: record, now: now), .notYetLocked(startsAt: LockFixture.local(7)))
        XCTAssertEqual(engine(rule).state(record: record, now: LockFixture.local(7)), .locked)
    }

    func testEndOfDayOnDSTChangeUsesNextLocalMidnight() {
        let now = LockFixture.utc("2026-11-01T17:00:00Z")
        let calendar = LockFixture.calendar(in: "America/New_York")
        let engine = LockEngine(rule: LockFixture.rule(weekdays: [.sunday]), calendar: calendar)
        var record = DayRecord.empty(DayKey(now, calendar: calendar))
        record.unlockedAt = now
        record.unlockMethod = .photo
        XCTAssertEqual(engine.state(record: record, now: now),
                       .unlocked(until: LockFixture.utc("2026-11-02T05:00:00Z")))
    }

    private func engine(_ rule: LockRule = LockFixture.rule()) -> LockEngine {
        LockEngine(rule: rule, calendar: LockFixture.calendar)
    }
}
