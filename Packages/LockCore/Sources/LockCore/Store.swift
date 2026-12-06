import Foundation

public protocol RecordStore: Sendable {
    func loadRule() throws -> LockRule?
    func saveRule(_ rule: LockRule) throws
    func loadRecord(for day: DayKey) throws -> DayRecord?
    func saveRecord(_ record: DayRecord) throws
    func allRecords() throws -> [DayRecord]
}

/// JSON files under `directory`:
/// - `rule.json`
/// - `records/<YYYY-MM-DD>.json` (one file per day)
///
/// One file per record and `.atomic` writes keep readers (e.g. an app
/// extension sharing the App Group folder) from ever seeing a half-written file.
/// Missing files load as `nil`; unreadable or corrupt files throw.
public final class FileRecordStore: RecordStore, @unchecked Sendable {
    // Immutable after init; every call builds its own coder, so instances are
    // safe to share across threads.
    internal let baseDirectory: URL
    private var directory: URL { baseDirectory }

    public init(directory: URL) {
        self.baseDirectory = directory
    }

    private var ruleURL: URL { directory.appendingPathComponent("rule.json", isDirectory: false) }
    private var recordsURL: URL { directory.appendingPathComponent("records", isDirectory: true) }

    private func recordURL(for day: DayKey) -> URL {
        recordsURL.appendingPathComponent("\(day.value).json", isDirectory: false)
    }

    // MARK: - Rule

    public func loadRule() throws -> LockRule? {
        try readJSON(LockRule.self, from: ruleURL)
    }

    public func saveRule(_ rule: LockRule) throws {
        try writeJSON(rule, to: ruleURL)
    }

    // MARK: - Records

    public func loadRecord(for day: DayKey) throws -> DayRecord? {
        try readJSON(DayRecord.self, from: recordURL(for: day))
    }

    public func saveRecord(_ record: DayRecord) throws {
        try writeJSON(record, to: recordURL(for: record.day))
    }

    /// Newest day first.
    public func allRecords() throws -> [DayRecord] {
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(
                at: recordsURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
        return try files
            .filter { $0.pathExtension == "json" }
            .compactMap { try readJSON(DayRecord.self, from: $0) }
            .sorted { $0.day.value > $1.day.value }
    }

    // MARK: - I/O

    internal func readJSON<T: Decodable>(_ type: T.Type, from url: URL) throws -> T? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        return try JSONDecoder().decode(type, from: data)
    }

    internal func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
