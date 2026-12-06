import Foundation
import LockCore
import XCTest

final class FileRecordStoreTests: XCTestCase {
    func testRuleRoundTrip() throws {
        let directory = try temporaryStoreDirectory()
        let rule = LockFixture.rule(proof: .timer(minutes: 30), unlock: .minutes(12))
        try FileRecordStore(directory: directory).saveRule(rule)
        XCTAssertEqual(try FileRecordStore(directory: directory).loadRule(), rule)
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("rule.json").path))
    }

    func testMissingReturnsNil() throws {
        let directory = try temporaryStoreDirectory().appendingPathComponent("not-created")
        let store = FileRecordStore(directory: directory)
        XCTAssertNil(try store.loadRule())
        XCTAssertNil(try store.loadRecord(for: LockFixture.record(at: LockFixture.local(7)).day))
        XCTAssertEqual(try store.allRecords(), [])
    }

    func testRecordsListedNewestFirst() throws {
        let directory = try temporaryStoreDirectory()
        let store = FileRecordStore(directory: directory)
        let dates = ["2026-11-23T00:00:00Z", "2025-12-31T00:00:00Z", "2026-12-01T00:00:00Z"]
        let records = dates.map { LockFixture.record(at: LockFixture.utc($0)) }
        for record in records {
            try store.saveRecord(record)
        }
        try Data("ignored".utf8).write(to: directory.appendingPathComponent("records/note.txt"))

        XCTAssertEqual(try FileRecordStore(directory: directory).allRecords(), [records[2], records[0], records[1]])
    }

    func testSaveReplacesSameDayAndRoundTripsRecord() throws {
        let directory = try temporaryStoreDirectory()
        let store = FileRecordStore(directory: directory)
        let now = LockFixture.local(7, 10)
        var record = LockFixture.record(at: now)
        try store.saveRecord(record)
        record.firstActionAt = now
        record.unlockedAt = now.addingTimeInterval(180)
        record.unlockMethod = .escape
        record.escapeCount = 1
        record.photoRejectedCount = 2
        try store.saveRecord(record)

        let freshStore = FileRecordStore(directory: directory)
        XCTAssertEqual(try freshStore.loadRecord(for: record.day), record)
        XCTAssertEqual(try freshStore.allRecords(), [record])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(
            atPath: directory.appendingPathComponent("records").path
        ), ["2026-11-23.json"])
    }

    func testCorruptFilesThrowInsteadOfCrashing() throws {
        let directory = try temporaryStoreDirectory()
        let store = FileRecordStore(directory: directory)
        let record = LockFixture.record(at: LockFixture.local(8))
        try store.saveRecord(record)
        let corrupt = Data("{".utf8)
        try corrupt.write(to: directory.appendingPathComponent("rule.json"))
        try corrupt.write(to: directory.appendingPathComponent("records/2026-11-23.json"))

        XCTAssertThrowsError(try store.loadRule()) { XCTAssertTrue($0 is DecodingError) }
        XCTAssertThrowsError(try store.loadRecord(for: record.day)) { XCTAssertTrue($0 is DecodingError) }
        XCTAssertThrowsError(try store.allRecords()) { XCTAssertTrue($0 is DecodingError) }
    }
}

extension XCTestCase {
    func temporaryStoreDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LockCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock {
            try FileManager.default.removeItem(at: directory)
        }
        return directory
    }
}
