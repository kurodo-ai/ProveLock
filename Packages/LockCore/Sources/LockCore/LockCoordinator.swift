import Foundation

/// The single entry point the UI uses. Every operation loads today's record,
/// settles a finished timer, applies the change through `LockEngine`, saves,
/// and then syncs the shield with the resulting state.
public final class LockCoordinator: @unchecked Sendable {
    // Sendable is upheld by `lock`: all store read-modify-write cycles run
    // inside it. The lock is never held across an `await`.
    private let store: RecordStore
    private let blocker: Blocker
    private let calendar: Calendar
    private let now: () -> Date
    private let lock = NSLock()

    static let photoMaxEdge = 768
    static let photoQuality = 0.7

    public init(
        store: RecordStore,
        blocker: Blocker,
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.blocker = blocker
        self.calendar = calendar
        self.now = now
    }

    // MARK: - Rule

    public func currentRule() throws -> LockRule? {
        try store.loadRule()
    }

    public func saveRule(_ rule: LockRule) throws {
        try lock.withLock {
            try store.saveRule(rule)
            try blocker.scheduleDaily(rule: rule)
            _ = try update { _, _, _ in }
        }
    }

    // MARK: - State

    /// `.notScheduled` while no rule has been saved yet.
    public func state() throws -> LockState {
        try lock.withLock {
            try update { _, _, _ in }
        }
    }

    // MARK: - Actions

    public func startTimer() throws {
        try lock.withLock {
            _ = try update(requiringRule: true) { engine, record, now in
                try engine.startTimer(&record, now: now)
            }
        }
    }

    /// Downscales the photo, asks `judge`, then records the verdict.
    /// If `judge` throws (network, timeout, bad response) the error is passed
    /// on and the day's record is left untouched, so a failed check never
    /// counts as a rejection. The photo is never written anywhere.
    ///
    /// `capturedDay` / `expectedRule`, when given, are the day and rule the UI
    /// took the photo for. If either no longer matches when sending starts
    /// (e.g. midnight passed while the JPEG was being prepared), nothing is
    /// sent or recorded and `.notAllowed` is thrown.
    public func submitPhoto(
        jpeg: Data,
        judge: AIJudge,
        capturedDay: DayKey? = nil,
        expectedRule: LockRule? = nil
    ) async throws -> JudgeVerdict {
        // Check before spending a network round trip (and sending the photo),
        // and remember which day and rule the photo was taken for.
        let (sentRule, sentDay): (LockRule, DayKey) = try lock.withLock {
            guard let rule = try store.loadRule() else { throw LockError.notAllowed }
            let now = self.now()
            let day = DayKey(now, calendar: calendar)
            if let capturedDay, capturedDay != day { throw LockError.notAllowed }
            if let expectedRule, expectedRule != rule { throw LockError.notAllowed }
            let state = try update(at: now) { _, _, _ in }
            guard rule.proof == .photo, state == .locked else { throw LockError.notAllowed }
            return (rule, day)
        }

        let scaled = try JPEGDownscaler.downscale(jpeg, maxEdge: Self.photoMaxEdge, quality: Self.photoQuality)
        let verdict = try await judge.judge(todo: sentRule.title, jpeg: scaled)

        try lock.withLock {
            // A verdict only counts for the day and rule it was asked about.
            // If either changed while waiting, leave record and shield as they are.
            let now = self.now()
            guard DayKey(now, calendar: calendar) == sentDay,
                  try store.loadRule() == sentRule else {
                throw LockError.notAllowed
            }
            _ = try update(requiringRule: true, at: now) { engine, record, now in
                try engine.recordPhotoVerdict(&record, matches: verdict.matches, now: now)
            }
        }
        return verdict
    }

    public func requestEscape() throws {
        try lock.withLock {
            _ = try update(requiringRule: true) { engine, record, now in
                try engine.requestEscape(&record, now: now)
            }
        }
    }

    public func confirmEscape() throws {
        try lock.withLock {
            _ = try update(requiringRule: true) { engine, record, now in
                try engine.confirmEscape(&record, now: now)
            }
        }
    }

    public func cancelEscape() throws {
        try lock.withLock {
            _ = try update(requiringRule: true) { engine, record, _ in
                engine.cancelEscape(&record)
            }
        }
    }

    // MARK: - History

    public func history() throws -> [DayRecord] {
        try store.allRecords()
    }

    // MARK: - Core cycle (call with `lock` held)

    /// load → settle timer → `change` → save (if anything changed) → sync shield.
    /// With no saved rule: throws `.notAllowed` if `requiringRule`, otherwise
    /// reports `.notScheduled` and clears the shield.
    /// If `change` throws after the timer was settled and saved, the shield is
    /// still synced to that saved state before the error is passed on.
    private func update(
        requiringRule: Bool = false,
        at time: Date? = nil,
        _ change: (LockEngine, inout DayRecord, Date) throws -> Void
    ) throws -> LockState {
        guard let rule = try store.loadRule() else {
            if requiringRule { throw LockError.notAllowed }
            blocker.clearShield()
            return .notScheduled
        }

        let engine = LockEngine(rule: rule, calendar: calendar)
        let now = time ?? self.now()
        let today = DayKey(now, calendar: calendar)
        let loaded = try store.loadRecord(for: today)
        var record = loaded ?? .empty(today)

        engine.settleTimer(&record, now: now)
        let settled = record != (loaded ?? .empty(today))
        if settled {
            try store.saveRecord(record)
        }

        let beforeChange = record
        do {
            try change(engine, &record, now)
        } catch {
            if settled {
                try? syncShield(with: engine.state(record: beforeChange, now: now))
            }
            throw error
        }
        if record != beforeChange {
            try store.saveRecord(record)
        }

        let state = engine.state(record: record, now: now)
        try syncShield(with: state)
        return state
    }

    private func syncShield(with state: LockState) throws {
        switch state {
        case .locked, .timerRunning, .escapeWaiting:
            try blocker.applyShield()
        case .notScheduled, .notYetLocked, .unlocked:
            blocker.clearShield()
        }
    }
}
