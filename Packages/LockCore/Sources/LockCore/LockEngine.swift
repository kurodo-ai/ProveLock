import Foundation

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

/// Pure state machine: derives `LockState` from a rule + today's record and
/// applies user actions to the record. No I/O, no clock — `now` and
/// `calendar` are always injected.
public struct LockEngine: Sendable {
    public let rule: LockRule
    public let calendar: Calendar
    public static let escapeWait: TimeInterval = 180

    public init(rule: LockRule, calendar: Calendar) {
        self.rule = rule
        self.calendar = calendar
    }

    // MARK: - State

    public func state(record: DayRecord, now: Date) -> LockState {
        let record = todaysRecord(record, now: now)

        guard isScheduled(on: now) else { return .notScheduled }

        let startsAt = date(of: rule.startTime, sameDayAs: now)
        if now < startsAt { return .notYetLocked(startsAt: startsAt) }

        if let until = unlockExpiry(record, now: now), now < until {
            return .unlocked(until: until)
        }

        if case let .plain(until: end) = rule.proof, now >= date(of: end, sameDayAs: now) {
            return .unlocked(until: startOfNextDay(after: now))
        }

        if let escapeAt = record.escapeAvailableAt, escapeAt > now {
            return .escapeWaiting(until: escapeAt)
        }

        if let endsAt = record.timerEndsAt, endsAt > now {
            return .timerRunning(endsAt: endsAt)
        }

        return .locked
    }

    // MARK: - Actions

    public func startTimer(_ record: inout DayRecord, now: Date) throws {
        record = todaysRecord(record, now: now)
        guard case let .timer(minutes) = rule.proof,
              state(record: record, now: now) == .locked else {
            throw LockError.notAllowed
        }
        record.timerEndsAt = now.addingTimeInterval(TimeInterval(minutes) * 60)
        record.firstActionAt = record.firstActionAt ?? now
    }

    /// Unlocks once a running timer has reached its end. Safe to call at any
    /// time (e.g. on every relaunch); does nothing before the end, and never
    /// rewrites a record from another day.
    public func settleTimer(_ record: inout DayRecord, now: Date) {
        guard record.day == DayKey(now, calendar: calendar),
              let endsAt = record.timerEndsAt, now >= endsAt else { return }
        record.unlockMethod = .timer
        record.unlockedAt = now
        record.timerEndsAt = nil
        // A pending escape is moot once unlocked; dropping it prevents a stale
        // wait from being confirmed instantly after a timed unlock expires.
        record.escapeAvailableAt = nil
    }

    public func recordPhotoVerdict(_ record: inout DayRecord, matches: Bool, now: Date) throws {
        record = todaysRecord(record, now: now)
        guard rule.proof == .photo,
              state(record: record, now: now) == .locked else {
            throw LockError.notAllowed
        }
        record.firstActionAt = record.firstActionAt ?? now
        if matches {
            record.unlockMethod = .photo
            record.unlockedAt = now
            record.escapeAvailableAt = nil
        } else {
            record.photoRejectedCount += 1
        }
    }

    public func requestEscape(_ record: inout DayRecord, now: Date) throws {
        record = todaysRecord(record, now: now)
        switch state(record: record, now: now) {
        case .locked, .timerRunning:
            record.escapeAvailableAt = now.addingTimeInterval(Self.escapeWait)
        default:
            throw LockError.notAllowed
        }
    }

    public func confirmEscape(_ record: inout DayRecord, now: Date) throws {
        record = todaysRecord(record, now: now)
        switch state(record: record, now: now) {
        case .locked, .timerRunning, .escapeWaiting:
            break
        default:
            throw LockError.notAllowed
        }
        guard let availableAt = record.escapeAvailableAt else { throw LockError.notAllowed }
        guard now >= availableAt else { throw LockError.tooEarly }

        record.unlockMethod = .escape
        record.unlockedAt = now
        record.escapeCount += 1
        record.escapeAvailableAt = nil
        record.timerEndsAt = nil
    }

    public func cancelEscape(_ record: inout DayRecord) {
        record.escapeAvailableAt = nil
    }

    // MARK: - Helpers

    /// A record from another day is never carried over.
    private func todaysRecord(_ record: DayRecord, now: Date) -> DayRecord {
        let today = DayKey(now, calendar: calendar)
        return record.day == today ? record : .empty(today)
    }

    private func isScheduled(on now: Date) -> Bool {
        guard let weekday = Weekday(rawValue: calendar.component(.weekday, from: now)) else { return false }
        return rule.weekdays.contains(weekday)
    }

    private func unlockExpiry(_ record: DayRecord, now: Date) -> Date? {
        guard let unlockedAt = record.unlockedAt else { return nil }
        switch rule.unlock {
        case .untilEndOfDay:
            return startOfNextDay(after: now)
        case let .minutes(minutes):
            return unlockedAt.addingTimeInterval(TimeInterval(minutes) * 60)
        }
    }

    /// `time` on the local day containing `day`, in `calendar`'s time zone.
    private func date(of time: TimeOfDay, sameDayAs day: Date) -> Date {
        if let date = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) {
            return date
        }
        // Out-of-range values or an unusual DST gap: fall back to an offset from midnight.
        return calendar.startOfDay(for: day)
            .addingTimeInterval(TimeInterval(time.hour * 3600 + time.minute * 60))
    }

    private func startOfNextDay(after date: Date) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
    }
}
