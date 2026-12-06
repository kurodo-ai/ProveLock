import Foundation

public enum LockCoreVersion {
    public static let current = "0.1.0"
}

/// Shared App Group identifier used across LockApp and all extensions.
public enum AppGroupConfig {
    public static let identifier = "group.com.pork.lockapp"
}

public enum LockState: Equatable, Sendable {
    case notScheduled
    case notYetLocked(startsAt: Date)
    case locked
    case timerRunning(endsAt: Date)
    case escapeWaiting(until: Date)
    case unlocked(until: Date)
}

public enum LockError: Error, Equatable, Sendable {
    case notAllowed
    case tooEarly
}

/// A wall-clock time of day (no date, no time zone). Interpreted in the
/// calendar/time zone the device is currently in.
public struct TimeOfDay: Codable, Equatable, Hashable, Comparable, Sendable {
    public var hour: Int    // 0...23
    public var minute: Int  // 0...59

    public init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    public static func < (lhs: TimeOfDay, rhs: TimeOfDay) -> Bool {
        (lhs.hour, lhs.minute) < (rhs.hour, rhs.minute)
    }
}

/// Raw values match `Calendar.Component.weekday` (Sunday = 1 ... Saturday = 7).
public enum Weekday: Int, Codable, CaseIterable, Hashable, Sendable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday
}

public enum ProofKind: Codable, Equatable, Sendable {
    case photo
    case timer(minutes: Int)
    case plain(until: TimeOfDay)
}

public enum UnlockDuration: Codable, Equatable, Sendable {
    case untilEndOfDay
    case minutes(Int)
}

/// Kept solely to migrate legacy single-rule `rule.json` files into `TodoConfig`.
public struct LockRule: Codable, Equatable, Sendable {
    public var title: String
    public var weekdays: Set<Weekday>
    public var startTime: TimeOfDay
    public var proof: ProofKind
    public var unlock: UnlockDuration

    public init(
        title: String,
        weekdays: Set<Weekday>,
        startTime: TimeOfDay,
        proof: ProofKind,
        unlock: UnlockDuration
    ) {
        self.title = title
        self.weekdays = weekdays
        self.startTime = startTime
        self.proof = proof
        self.unlock = unlock
    }
}

/// "YYYY-MM-DD" for the local day of `date` in `calendar`'s time zone.
///
/// The digits are always Gregorian (even if the device uses e.g. the Japanese
/// calendar) so keys sort chronologically and are stable as file names; only
/// the time zone is taken from `calendar`.
public struct DayKey: Codable, Hashable, Sendable {
    public let value: String

    public init(_ date: Date, calendar: Calendar) {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        value = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Parses `"YYYY-MM-DD"` back into the start of that day in `calendar.timeZone`.
    public func startOfDay(in calendar: Calendar) -> Date? {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        return gregorian.date(from: comps)
    }
}

public enum UnlockMethod: String, Codable, Sendable {
    case timer
    case photo
    case escape
}
