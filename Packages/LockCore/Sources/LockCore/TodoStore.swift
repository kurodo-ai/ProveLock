import Foundation

public protocol TodoRecordStore: Sendable {
    func loadTodoConfig() throws -> TodoConfig?
    func saveTodoConfig(_ config: TodoConfig) throws
    func loadTodoDayRecord(for day: DayKey) throws -> TodoDayRecord?
    func saveTodoDayRecord(_ record: TodoDayRecord) throws
    func allTodoDayRecords() throws -> [TodoDayRecord]
    func withProcessLock<T>(_ body: () throws -> T) throws -> T
}

public extension TodoRecordStore {
    func withProcessLock<T>(_ body: () throws -> T) throws -> T {
        try body()
    }
}

extension FileRecordStore: TodoRecordStore {
    private var todoConfigURL: URL {
        baseDirectory.appendingPathComponent("todos.json", isDirectory: false)
    }

    private var todoRecordsURL: URL {
        baseDirectory.appendingPathComponent("todo-records", isDirectory: true)
    }

    private func todoRecordURL(for day: DayKey) -> URL {
        todoRecordsURL.appendingPathComponent("\(day.value).json", isDirectory: false)
    }

    public func loadTodoConfig() throws -> TodoConfig? {
        if let config: TodoConfig = try readJSON(TodoConfig.self, from: todoConfigURL) {
            return config
        }
        // Non-destructive migration from legacy single-rule rule.json
        if let legacy = try loadLegacyRule() {
            let migrated = TodoItem(
                title: legacy.title,
                schedule: .recurring(weekdays: legacy.weekdays),
                startTime: legacy.startTime,
                proof: legacy.proof,
                unlock: legacy.unlock
            )
            return TodoConfig(
                mode: .allDaily,
                dailyStartTime: legacy.startTime,
                dailyUnlock: legacy.unlock,
                items: [migrated]
            )
        }
        return nil
    }

    public func saveTodoConfig(_ config: TodoConfig) throws {
        try writeJSON(config, to: todoConfigURL)
    }

    public func loadTodoDayRecord(for day: DayKey) throws -> TodoDayRecord? {
        try readJSON(TodoDayRecord.self, from: todoRecordURL(for: day))
    }

    public func saveTodoDayRecord(_ record: TodoDayRecord) throws {
        try writeJSON(record, to: todoRecordURL(for: record.day))
    }

    public func allTodoDayRecords() throws -> [TodoDayRecord] {
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(
                at: todoRecordsURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
        return try files
            .filter { $0.pathExtension == "json" }
            .compactMap { try readJSON(TodoDayRecord.self, from: $0) }
            .sorted { $0.day.value > $1.day.value }
    }
}
