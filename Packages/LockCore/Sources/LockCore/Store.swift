import Darwin
import Foundation

/// Persists JSON files under a directory (in production, the shared App Group container).
/// Atomic writes prevent truncated files; `withProcessLock` coordinates read-modify-write
/// across LockApp, LockMonitor, App Intents, and LockWidget via POSIX `flock`.
public final class FileRecordStore: @unchecked Sendable {
    public let baseDirectory: URL
    private let threadLock = NSLock()
    private let lockDepthKey: String

    public init(directory: URL) {
        self.baseDirectory = directory
        self.lockDepthKey = "com.pork.lockcore.processLockDepth.\(directory.standardizedFileURL.path)"
    }

    private var lockFileURL: URL {
        baseDirectory.appendingPathComponent(".store.lock", isDirectory: false)
    }

    private var legacyRuleURL: URL {
        baseDirectory.appendingPathComponent("rule.json", isDirectory: false)
    }

    /// Runs `body` under an exclusive lock that serializes both threads in this process
    /// and separate iOS extension processes accessing the same `baseDirectory`.
    /// Re-entrant on the same thread so nested calls never self-deadlock.
    public func withProcessLock<T>(_ body: () throws -> T) throws -> T {
        let dict = Thread.current.threadDictionary
        let currentDepth = (dict[lockDepthKey] as? Int) ?? 0
        if currentDepth > 0 {
            dict[lockDepthKey] = currentDepth + 1
            defer { dict[lockDepthKey] = currentDepth }
            return try body()
        }

        threadLock.lock()
        defer { threadLock.unlock() }

        try FileManager.default.createDirectory(
            at: baseDirectory,
            withIntermediateDirectories: true
        )

        let fd = open(lockFileURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        if fd >= 0 {
            while flock(fd, LOCK_EX) != 0 {
                if errno == EINTR { continue }
                break
            }
        }
        defer {
            if fd >= 0 {
                _ = flock(fd, LOCK_UN)
                close(fd)
            }
        }

        dict[lockDepthKey] = 1
        defer { dict[lockDepthKey] = nil }
        return try body()
    }

    internal func loadLegacyRule() throws -> LockRule? {
        try readJSON(LockRule.self, from: legacyRuleURL)
    }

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
