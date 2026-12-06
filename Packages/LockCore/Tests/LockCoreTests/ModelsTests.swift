import Foundation
import LockCore
import XCTest

final class ModelsTests: XCTestCase {
    func testRuleRoundTripsThroughJSON() throws {
        let rules = [
            LockFixture.rule(proof: .photo),
            LockFixture.rule(proof: .timer(minutes: 30), unlock: .minutes(15)),
            LockFixture.rule(proof: .plain(until: TimeOfDay(hour: 8, minute: 15))),
        ]

        for rule in rules {
            let data = try JSONEncoder().encode(rule)
            XCTAssertEqual(try JSONDecoder().decode(LockRule.self, from: data), rule)
        }
    }

    func testDayKeyUsesCalendarTimeZone() {
        let instant = LockFixture.utc("2026-11-22T16:00:00Z")
        XCTAssertEqual(DayKey(instant, calendar: LockFixture.calendar).value, "2026-11-23")
        XCTAssertEqual(DayKey(instant, calendar: LockFixture.calendar(in: "UTC")).value, "2026-11-22")
    }

    func testDayKeyKeepsGregorianDigitsInOtherCalendars() {
        let instant = LockFixture.utc("2026-11-22T16:00:00Z")
        for identifier: Calendar.Identifier in [.japanese, .buddhist, .islamicCivil] {
            var calendar = Calendar(identifier: identifier)
            calendar.timeZone = LockFixture.calendar.timeZone
            XCTAssertEqual(DayKey(instant, calendar: calendar).value, "2026-11-23", "\(identifier)")
        }
    }

    func testTimeOfDayOrdering() {
        let seven = TimeOfDay(hour: 7, minute: 0)
        let sevenThirty = TimeOfDay(hour: 7, minute: 30)
        let eight = TimeOfDay(hour: 8, minute: 0)
        XCTAssertLessThan(seven, sevenThirty)
        XCTAssertLessThan(sevenThirty, eight)
        XCTAssertLessThan(TimeOfDay(hour: 0, minute: 0), TimeOfDay(hour: 23, minute: 59))
        XCTAssertFalse(seven < seven)
    }

    func testWeekdayRawValuesAgreeWithCalendar() {
        let calendar = LockFixture.calendar
        let sunday = LockFixture.local(9, day: 22)
        XCTAssertEqual(Weekday.allCases, [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday])
        for (offset, weekday) in Weekday.allCases.enumerated() {
            let date = calendar.date(byAdding: .day, value: offset, to: sunday)!
            XCTAssertEqual(weekday.rawValue, calendar.component(.weekday, from: date))
        }
    }

    func testEmptyRecordDefaultsAndRoundTrip() throws {
        let day = DayKey(LockFixture.local(7), calendar: LockFixture.calendar)
        let record = DayRecord.empty(day)
        XCTAssertEqual(record.day, day)
        XCTAssertNil(record.firstActionAt)
        XCTAssertNil(record.unlockedAt)
        XCTAssertNil(record.unlockMethod)
        XCTAssertNil(record.timerEndsAt)
        XCTAssertNil(record.escapeAvailableAt)
        XCTAssertEqual(record.escapeCount, 0)
        XCTAssertEqual(record.photoRejectedCount, 0)
        XCTAssertEqual(try JSONDecoder().decode(DayRecord.self, from: JSONEncoder().encode(record)), record)
    }
}

enum LockFixture {
    static var calendar: Calendar { calendar(in: "Asia/Tokyo") }

    static func calendar(in timeZone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZone)!
        return calendar
    }

    static func utc(_ timestamp: String) -> Date {
        ISO8601DateFormatter().date(from: timestamp)!
    }

    static func local(_ hour: Int, _ minute: Int = 0, second: Int = 0, day: Int = 23) -> Date {
        calendar.date(from: DateComponents(
            year: 2026, month: 11, day: day, hour: hour, minute: minute, second: second
        ))!
    }

    static func rule(
        proof: ProofKind = .photo,
        unlock: UnlockDuration = .untilEndOfDay,
        weekdays: Set<Weekday> = [.monday, .tuesday],
        start: TimeOfDay = TimeOfDay(hour: 7, minute: 0),
        title: String = "読書"
    ) -> LockRule {
        LockRule(title: title, weekdays: weekdays, startTime: start, proof: proof, unlock: unlock)
    }

    static func record(at date: Date) -> DayRecord {
        .empty(DayKey(date, calendar: calendar))
    }
}
