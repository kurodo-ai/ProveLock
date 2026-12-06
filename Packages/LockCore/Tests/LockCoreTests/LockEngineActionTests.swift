import Foundation
import LockCore
import XCTest

final class LockEngineActionTests: XCTestCase {
    private let started = LockFixture.local(7, 10)

    func testStartTimerSetsEndAndFirstAction() throws {
        var record = LockFixture.record(at: started)
        let engine = engine(proof: .timer(minutes: 30))
        try engine.startTimer(&record, now: started)
        XCTAssertEqual(record.firstActionAt, started)
        XCTAssertEqual(record.timerEndsAt, LockFixture.local(7, 40))
        XCTAssertEqual(engine.state(record: record, now: started),
                       .timerRunning(endsAt: LockFixture.local(7, 40)))
    }

    func testStartTimerRejectedWhenNotLockedOrWrongProof() throws {
        var record = LockFixture.record(at: started)
        XCTAssertThrowsError(try engine().startTimer(&record, now: started)) {
            XCTAssertEqual($0 as? LockError, .notAllowed)
        }
        let timer = engine(proof: .timer(minutes: 30))
        XCTAssertThrowsError(try timer.startTimer(&record, now: LockFixture.local(6, 59))) {
            XCTAssertEqual($0 as? LockError, .notAllowed)
        }
        try timer.startTimer(&record, now: started)
        let running = record
        XCTAssertThrowsError(try timer.startTimer(&record, now: started.addingTimeInterval(1))) {
            XCTAssertEqual($0 as? LockError, .notAllowed)
        }
        XCTAssertEqual(record, running)
        timer.settleTimer(&record, now: LockFixture.local(7, 40))
        let unlocked = record
        XCTAssertThrowsError(try timer.startTimer(&record, now: LockFixture.local(7, 41))) {
            XCTAssertEqual($0 as? LockError, .notAllowed)
        }
        XCTAssertEqual(record, unlocked)
    }

    func testSettleTimerUnlocksAtEndAndIsIdempotent() throws {
        let timer = engine(proof: .timer(minutes: 30))
        var record = LockFixture.record(at: started)
        try timer.startTimer(&record, now: started)
        let pending = record
        let end = LockFixture.local(7, 40)

        timer.settleTimer(&record, now: end.addingTimeInterval(-1))
        XCTAssertEqual(record, pending)
        timer.settleTimer(&record, now: end)
        XCTAssertEqual(record.unlockMethod, .timer)
        XCTAssertEqual(record.unlockedAt, end)
        XCTAssertEqual(record.firstActionAt, started)
        XCTAssertNil(record.timerEndsAt)
        XCTAssertEqual(timer.state(record: record, now: end), .unlocked(until: LockFixture.local(0, day: 24)))

        let settled = record
        timer.settleTimer(&record, now: end.addingTimeInterval(60))
        XCTAssertEqual(record, settled)
    }

    func testSettleTimerAfterRelaunchUsesSettlementTime() throws {
        let rule = LockFixture.rule(proof: .timer(minutes: 30), unlock: .minutes(10))
        var record = LockFixture.record(at: started)
        let previous = LockEngine(rule: rule, calendar: LockFixture.calendar)
        try previous.startTimer(&record, now: started)
        let saved = try JSONEncoder().encode(record)
        var restored = try JSONDecoder().decode(DayRecord.self, from: saved)
        let relaunched = LockEngine(rule: rule, calendar: LockFixture.calendar)
        let reopenedAt = LockFixture.local(10)

        relaunched.settleTimer(&restored, now: reopenedAt)
        XCTAssertEqual(restored.unlockedAt, reopenedAt)
        XCTAssertEqual(restored.unlockMethod, .timer)
        XCTAssertEqual(restored.firstActionAt, started)
        XCTAssertNil(restored.timerEndsAt)
        XCTAssertEqual(relaunched.state(record: restored, now: reopenedAt),
                       .unlocked(until: LockFixture.local(10, 10)))
    }

    func testPhotoMatchUnlocks() throws {
        var record = LockFixture.record(at: started)
        let photo = engine()
        try photo.recordPhotoVerdict(&record, matches: true, now: started)
        XCTAssertEqual(record.firstActionAt, started)
        XCTAssertEqual(record.unlockedAt, started)
        XCTAssertEqual(record.unlockMethod, .photo)
        XCTAssertEqual(record.photoRejectedCount, 0)
        XCTAssertEqual(photo.state(record: record, now: started), .unlocked(until: LockFixture.local(0, day: 24)))
    }

    func testPhotoMismatchCountsRejectedAndRetryPreservesFirstAction() throws {
        var record = LockFixture.record(at: started)
        let photo = engine()
        try photo.recordPhotoVerdict(&record, matches: false, now: started)
        XCTAssertEqual(record.photoRejectedCount, 1)
        XCTAssertEqual(record.firstActionAt, started)
        XCTAssertNil(record.unlockedAt)
        XCTAssertNil(record.unlockMethod)
        XCTAssertEqual(photo.state(record: record, now: started), .locked)

        let retry = started.addingTimeInterval(30)
        try photo.recordPhotoVerdict(&record, matches: false, now: retry)
        try photo.recordPhotoVerdict(&record, matches: true, now: retry.addingTimeInterval(30))
        XCTAssertEqual(record.firstActionAt, started)
        XCTAssertEqual(record.photoRejectedCount, 2)
        XCTAssertEqual(record.unlockMethod, .photo)
    }

    func testPhotoVerdictRejectedWhenNotLockedOrWrongProof() throws {
        var record = LockFixture.record(at: started)
        let empty = record
        XCTAssertThrowsError(try engine(proof: .timer(minutes: 30))
            .recordPhotoVerdict(&record, matches: true, now: started)) {
            XCTAssertEqual($0 as? LockError, .notAllowed)
        }
        XCTAssertThrowsError(try engine().recordPhotoVerdict(&record, matches: false, now: LockFixture.local(6))) {
            XCTAssertEqual($0 as? LockError, .notAllowed)
        }
        XCTAssertEqual(record, empty)
    }

    func testEscapeNeedsWait() throws {
        var record = LockFixture.record(at: started)
        let photo = engine()
        try photo.requestEscape(&record, now: started)
        let deadline = started.addingTimeInterval(180)
        XCTAssertEqual(record.escapeAvailableAt, deadline)
        for early in [started, started.addingTimeInterval(179)] {
            XCTAssertThrowsError(try photo.confirmEscape(&record, now: early)) {
                XCTAssertEqual($0 as? LockError, .tooEarly)
            }
            XCTAssertEqual(record.escapeAvailableAt, deadline)
            XCTAssertEqual(record.escapeCount, 0)
        }
        try photo.confirmEscape(&record, now: deadline)
        XCTAssertEqual(record.unlockedAt, deadline)
        XCTAssertEqual(record.unlockMethod, .escape)
        XCTAssertEqual(record.escapeCount, 1)
        XCTAssertNil(record.escapeAvailableAt)
    }

    func testEscapeCountedAndRecordedWithoutDailyCap() throws {
        var record = LockFixture.record(at: started)
        let photo = engine(unlock: .minutes(1))
        var now = started
        for count in 1...12 {
            try photo.requestEscape(&record, now: now)
            let deadline = now.addingTimeInterval(180)
            try photo.confirmEscape(&record, now: deadline)
            XCTAssertEqual(record.escapeCount, count)
            XCTAssertEqual(record.unlockMethod, .escape)
            now = deadline.addingTimeInterval(60)
        }
        now = LockFixture.local(7, day: 24)
        try photo.requestEscape(&record, now: now)
        try photo.confirmEscape(&record, now: now.addingTimeInterval(180))
        XCTAssertEqual(record.escapeCount, 1)
        XCTAssertEqual(record.day.value, "2026-11-24")
    }

    func testEscapeAvailableForPlainBlock() throws {
        let plain = engine(proof: .plain(until: TimeOfDay(hour: 8, minute: 0)))
        var record = LockFixture.record(at: started)
        try plain.requestEscape(&record, now: started)
        let deadline = started.addingTimeInterval(180)
        try plain.confirmEscape(&record, now: deadline)
        XCTAssertEqual(plain.state(record: record, now: deadline), .unlocked(until: LockFixture.local(0, day: 24)))
        XCTAssertEqual(record.unlockMethod, .escape)
    }

    func testEscapeDuringTimerClearsTimerWhenConfirmed() throws {
        let timer = engine(proof: .timer(minutes: 30))
        var record = LockFixture.record(at: started)
        try timer.startTimer(&record, now: started)
        try timer.requestEscape(&record, now: started)
        let deadline = started.addingTimeInterval(180)
        XCTAssertEqual(timer.state(record: record, now: started), .escapeWaiting(until: deadline))
        try timer.confirmEscape(&record, now: deadline)
        XCTAssertNil(record.timerEndsAt)
        XCTAssertNil(record.escapeAvailableAt)
        XCTAssertEqual(record.unlockMethod, .escape)
    }

    func testCancelEscapeClearsWait() throws {
        let photo = engine()
        var record = LockFixture.record(at: started)
        try photo.requestEscape(&record, now: started)
        photo.cancelEscape(&record)
        XCTAssertNil(record.escapeAvailableAt)
        XCTAssertEqual(photo.state(record: record, now: started), .locked)
        XCTAssertThrowsError(try photo.confirmEscape(&record, now: started.addingTimeInterval(180))) {
            XCTAssertEqual($0 as? LockError, .notAllowed)
        }
        try photo.requestEscape(&record, now: started.addingTimeInterval(180))
        XCTAssertEqual(record.escapeAvailableAt, started.addingTimeInterval(360))
    }

    func testNewDayPhotoDoesNotInheritYesterdayFields() throws {
        var record = LockFixture.record(at: LockFixture.local(23, 58))
        record.firstActionAt = LockFixture.local(7)
        record.unlockedAt = LockFixture.local(8)
        record.unlockMethod = .escape
        record.timerEndsAt = LockFixture.local(8, day: 24)
        record.escapeAvailableAt = LockFixture.local(8, day: 24)
        record.escapeCount = 4
        record.photoRejectedCount = 5

        let today = LockFixture.local(7, day: 24)
        try engine().recordPhotoVerdict(&record, matches: false, now: today)
        var expected = LockFixture.record(at: today)
        expected.firstActionAt = today
        expected.photoRejectedCount = 1
        XCTAssertEqual(record, expected)
    }

    func testYesterdayEscapeCannotBeConfirmedToday() throws {
        var record = LockFixture.record(at: LockFixture.local(23, 58))
        let photo = engine()
        try photo.requestEscape(&record, now: LockFixture.local(23, 58))
        let now = LockFixture.local(7, day: 24)
        XCTAssertThrowsError(try photo.confirmEscape(&record, now: now)) {
            XCTAssertEqual($0 as? LockError, .notAllowed)
        }
        XCTAssertEqual(photo.state(record: record, now: now), .locked)
    }

    func testTimerSettlementClearsPendingEscapeBeforeRelock() throws {
        let timer = engine(proof: .timer(minutes: 1), unlock: .minutes(3))
        var record = LockFixture.record(at: started)
        try timer.startTimer(&record, now: started)
        try timer.requestEscape(&record, now: started)
        XCTAssertEqual(record.escapeAvailableAt, started.addingTimeInterval(180))

        let timerEnd = started.addingTimeInterval(60)
        timer.settleTimer(&record, now: timerEnd)
        let relock = timerEnd.addingTimeInterval(180)
        XCTAssertNil(record.escapeAvailableAt)
        XCTAssertEqual(timer.state(record: record, now: timerEnd), .unlocked(until: relock))
        XCTAssertEqual(timer.state(record: record, now: relock), .locked)
        XCTAssertThrowsError(try timer.confirmEscape(&record, now: relock)) {
            XCTAssertEqual($0 as? LockError, .notAllowed)
        }
        XCTAssertEqual(record.escapeCount, 0)
    }

    func testPhotoMatchClearsMatureEscapeBeforeRelock() throws {
        let photo = engine(unlock: .minutes(1))
        var record = LockFixture.record(at: started)
        try photo.requestEscape(&record, now: started)

        let deadline = started.addingTimeInterval(180)
        try photo.recordPhotoVerdict(&record, matches: false, now: deadline)
        XCTAssertEqual(record.escapeAvailableAt, deadline)
        XCTAssertEqual(record.photoRejectedCount, 1)
        try photo.recordPhotoVerdict(&record, matches: true, now: deadline)

        let relock = deadline.addingTimeInterval(60)
        XCTAssertNil(record.escapeAvailableAt)
        XCTAssertEqual(photo.state(record: record, now: deadline), .unlocked(until: relock))
        XCTAssertEqual(photo.state(record: record, now: relock), .locked)
        XCTAssertThrowsError(try photo.confirmEscape(&record, now: relock)) {
            XCTAssertEqual($0 as? LockError, .notAllowed)
        }
        XCTAssertEqual(record.escapeCount, 0)
    }

    func testConfirmEscapeRejectsBeforeStartOnUnscheduledDayAndAfterUnlock() throws {
        var pending = LockFixture.record(at: started)
        try engine().requestEscape(&pending, now: started)
        let deadline = started.addingTimeInterval(180)
        let startAtEight = TimeOfDay(hour: 8, minute: 0)
        let cases: [(LockRule, LockState)] = [
            (LockFixture.rule(start: startAtEight), .notYetLocked(startsAt: LockFixture.local(8))),
            (LockFixture.rule(weekdays: [.sunday]), .notScheduled),
            (LockFixture.rule(proof: .plain(until: TimeOfDay(hour: 7, minute: 12))),
             .unlocked(until: LockFixture.local(0, day: 24))),
        ]
        for (rule, expectedState) in cases {
            let engine = LockEngine(rule: rule, calendar: LockFixture.calendar)
            var record = pending
            XCTAssertEqual(engine.state(record: record, now: deadline), expectedState)
            XCTAssertThrowsError(try engine.confirmEscape(&record, now: deadline), "\(expectedState)") {
                XCTAssertEqual($0 as? LockError, .notAllowed)
            }
            XCTAssertEqual(record, pending)
        }
    }

    func testSettleTimerDoesNotRewriteYesterdayRecord() throws {
        // Major: a timer from a different local day cannot be settled into that day's history.
        let timer = engine(proof: .timer(minutes: 30))
        let late = LockFixture.local(23, 50)
        var record = LockFixture.record(at: late)
        try timer.startTimer(&record, now: late)
        let yesterday = record
        let today = LockFixture.local(7, day: 24)

        timer.settleTimer(&record, now: today)

        XCTAssertEqual(record, yesterday, "前日記録の終了時刻・解除情報が書き換わりました")
    }

    private func engine(proof: ProofKind = .photo, unlock: UnlockDuration = .untilEndOfDay) -> LockEngine {
        LockEngine(rule: LockFixture.rule(proof: proof, unlock: unlock), calendar: LockFixture.calendar)
    }
}
