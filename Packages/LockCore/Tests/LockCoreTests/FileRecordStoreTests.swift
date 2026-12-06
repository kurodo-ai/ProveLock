import Foundation
import LockCore
import XCTest

final class FileRecordStoreTests: XCTestCase {
    private var tokyoCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return cal
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> DayKey {
        var comps = DateComponents()
        comps.calendar = tokyoCalendar
        comps.timeZone = tokyoCalendar.timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 9
        return DayKey(tokyoCalendar.date(from: comps)!, calendar: tokyoCalendar)
    }

    func testTodoConfigRoundTrip() throws {
        let directory = try temporaryStoreDirectory()
        let item = TodoItem(
            title: "読書 15分",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 7, minute: 30),
            proof: .timer(minutes: 15),
            unlock: .minutes(30)
        )
        let config = TodoConfig(mode: .perTodo, items: [item])
        try FileRecordStore(directory: directory).saveTodoConfig(config)
        XCTAssertEqual(try FileRecordStore(directory: directory).loadTodoConfig(), config)
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("todos.json").path))
    }

    func testMissingReturnsNil() throws {
        let directory = try temporaryStoreDirectory().appendingPathComponent("not-created")
        let store = FileRecordStore(directory: directory)
        XCTAssertNil(try store.loadTodoConfig())
        XCTAssertNil(try store.loadTodoDayRecord(for: day(2026, 11, 23)))
        XCTAssertEqual(try store.allTodoDayRecords(), [])
    }

    func testRecordsListedNewestFirstAndIgnoresNonJSON() throws {
        let directory = try temporaryStoreDirectory()
        let store = FileRecordStore(directory: directory)
        let records = [
            TodoDayRecord.empty(day(2026, 11, 23)),
            TodoDayRecord.empty(day(2025, 12, 31)),
            TodoDayRecord.empty(day(2026, 12, 1)),
        ]
        for record in records {
            try store.saveTodoDayRecord(record)
        }
        try Data("ignored".utf8).write(to: directory.appendingPathComponent("todo-records/note.txt"))

        XCTAssertEqual(
            try FileRecordStore(directory: directory).allTodoDayRecords(),
            [records[2], records[0], records[1]]
        )
    }

    func testSaveReplacesSameDayAndRoundTripsRecord() throws {
        let directory = try temporaryStoreDirectory()
        let store = FileRecordStore(directory: directory)
        let today = day(2026, 11, 23)
        let todoId = UUID()
        var record = TodoDayRecord.empty(today)
        try store.saveTodoDayRecord(record)

        record.totalScheduledCount = 1
        record.completedCount = 1
        record.items[todoId] = TodoItemProgress(
            todoId: todoId,
            firstActionAt: Date(timeIntervalSince1970: 1_700_000_000),
            completedAt: Date(timeIntervalSince1970: 1_700_000_180),
            completionMethod: .photo,
            photoRejectedCount: 2
        )
        try store.saveTodoDayRecord(record)

        let freshStore = FileRecordStore(directory: directory)
        XCTAssertEqual(try freshStore.loadTodoDayRecord(for: today), record)
        XCTAssertEqual(try freshStore.allTodoDayRecords(), [record])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(
            atPath: directory.appendingPathComponent("todo-records").path
        ), ["2026-11-23.json"])
    }

    func testCorruptFilesThrowInsteadOfCrashing() throws {
        let directory = try temporaryStoreDirectory()
        let store = FileRecordStore(directory: directory)
        let today = day(2026, 11, 23)
        try store.saveTodoDayRecord(.empty(today))
        let corrupt = Data("{".utf8)
        try corrupt.write(to: directory.appendingPathComponent("todos.json"))
        try corrupt.write(to: directory.appendingPathComponent("todo-records/2026-11-23.json"))

        XCTAssertThrowsError(try store.loadTodoConfig()) { XCTAssertTrue($0 is DecodingError) }
        XCTAssertThrowsError(try store.loadTodoDayRecord(for: today)) { XCTAssertTrue($0 is DecodingError) }
        XCTAssertThrowsError(try store.allTodoDayRecords()) { XCTAssertTrue($0 is DecodingError) }
    }
}

extension XCTestCase {
    func temporaryStoreDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LockCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        return directory
    }
}
