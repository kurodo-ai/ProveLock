import Foundation

/// Runs the full cycle for multi-To-Do mode: load config & today's record,
/// prune expired one-off schedules, auto-settle finished timers, run the requested
/// change through `TodoLockEngine`, persist, and sync the `Blocker`.
/// Serialized both in-process (`NSLock`) and cross-process (`store.withProcessLock`).
public final class TodoCoordinator: @unchecked Sendable {
    private let store: TodoRecordStore
    private let blocker: Blocker
    private let calendar: Calendar
    private let now: () -> Date
    private let lock = NSLock()
    private var allowConfigEditWhileLocked = false
    private var escapeWaitOverride: TimeInterval?

    public static let photoMaxEdge = 640
    public static let photoQuality = 0.65

    public init(
        store: TodoRecordStore,
        blocker: Blocker,
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.blocker = blocker
        self.calendar = calendar
        self.now = now
    }

    private func withSynchronizedStore<T>(_ body: () throws -> T) throws -> T {
        try lock.withLock {
            try store.withProcessLock(body)
        }
    }

    // MARK: - Queries

    public func config() throws -> TodoConfig {
        var prunedToSchedule: TodoConfig?
        let cfg = try withSynchronizedStore {
            try loadPrunedConfig(at: now(), persistIfChanged: true, prunedToSchedule: &prunedToSchedule)
        }
        if let prunedToSchedule {
            try? blocker.scheduleTodos(config: prunedToSchedule)
        }
        return cfg
    }

    public func snapshot() throws -> TodoDaySnapshot {
        var prunedToSchedule: TodoConfig?
        let snap = try withSynchronizedStore {
            try evaluateAndSync(prunedToSchedule: &prunedToSchedule) { _, _, _ in }
        }
        if let prunedToSchedule {
            try? blocker.scheduleTodos(config: prunedToSchedule)
        }
        return snap
    }

    public func history() throws -> [TodoDayRecord] {
        try withSynchronizedStore {
            try store.allTodoDayRecords()
        }
    }

    public func todayRecord() throws -> TodoDayRecord? {
        try withSynchronizedStore {
            let today = DayKey(now(), calendar: calendar)
            return try store.loadTodoDayRecord(for: today)
        }
    }

    /// Computes today's clean-completion streak by reading only recent consecutive days.
    public func currentProofStreak() throws -> Int {
        try withSynchronizedStore {
            let today = DayKey(now(), calendar: calendar)
            return try ProofStreakCalculator.currentStreak(today: today, calendar: calendar) { day in
                try store.loadTodoDayRecord(for: day)
            }
        }
    }

    // MARK: - Developer Override (defaults to false)

    /// Debug/development helper to temporarily bypass the active-lock config edit guard.
    /// Defaults to `false` so production builds always enforce immutability while locked.
    public func setAllowConfigEditWhileLocked(_ allow: Bool) {
        lock.withLock {
            allowConfigEditWhileLocked = allow
        }
    }

    public var isConfigEditAllowedWhileLocked: Bool {
        lock.withLock { allowConfigEditWhileLocked }
    }

    /// Debug/development helper to shorten or bypass the 3-minute escape wait.
    /// Defaults to `nil` (standard 180s) so production builds always enforce the 3-minute cooldown.
    public func setEscapeWaitOverride(_ seconds: TimeInterval?) {
        lock.withLock {
            escapeWaitOverride = seconds.map { max(0, $0) }
        }
    }

    public var effectiveEscapeWait: TimeInterval {
        lock.withLock { escapeWaitOverride ?? TodoLockEngine.escapeWait }
    }

    /// Debug/development helper to fast-forward an active escape cooldown to ready right now,
    /// or immediately request & confirm escape when `escapeWaitOverride == 0`.
    public func skipEscapeWaitNow(todoId: UUID?) throws {
        try withSynchronizedStore {
            guard escapeWaitOverride != nil else {
                throw LockError.notAllowed
            }
            _ = try evaluateAndSync { engine, record, now in
                switch engine.config.mode {
                case .allDaily:
                    guard todoId == nil else { throw LockError.notAllowed }
                    if record.dayEscapeAvailableAt == nil {
                        try engine.requestEscape(todoId: nil, record: &record, now: now)
                    }
                    record.dayEscapeAvailableAt = now
                case .perTodo:
                    guard let id = todoId else { throw LockError.notAllowed }
                    if record.items[id]?.escapeAvailableAt == nil {
                        try engine.requestEscape(todoId: id, record: &record, now: now)
                    }
                    var prog = record.items[id] ?? .empty(id)
                    prog.escapeAvailableAt = now
                    record.items[id] = prog
                }
            }
        }
    }

    // MARK: - Config Mutations

    public func setLockMode(_ mode: LockMode) throws {
        let updatedConfig: TodoConfig = try withSynchronizedStore {
            let now = self.now()
            try ensureUnlockedForConfigEdit(at: now)
            var cfg = try loadPrunedConfig(at: now, persistIfChanged: false)
            cfg.mode = mode
            try store.saveTodoConfig(cfg)
            _ = try evaluateAndSync(at: now) { _, _, _ in }
            return cfg
        }
        // Schedule DeviceActivity AFTER releasing `flock` so LockMonitor can never deadlock on store lock.
        try blocker.scheduleTodos(config: updatedConfig)
    }

    public func updateDailySchedule(startTime: TimeOfDay, unlock: UnlockDuration) throws {
        let updatedConfig: TodoConfig = try withSynchronizedStore {
            let now = self.now()
            try ensureUnlockedForConfigEdit(at: now)
            var cfg = try loadPrunedConfig(at: now, persistIfChanged: false)
            cfg.dailyStartTime = startTime
            cfg.dailyUnlock = unlock
            try store.saveTodoConfig(cfg)
            _ = try evaluateAndSync(at: now) { _, _, _ in }
            return cfg
        }
        try blocker.scheduleTodos(config: updatedConfig)
    }

    /// Adding a new To-Do is always permitted, even while locked (it cannot weaken an active lock).
    public func addTodo(_ item: TodoItem) throws {
        let updatedConfig: TodoConfig = try withSynchronizedStore {
            let now = self.now()
            var cfg = try loadPrunedConfig(at: now, persistIfChanged: false)
            cfg.items.append(item)
            try store.saveTodoConfig(cfg)
            _ = try evaluateAndSync(at: now) { _, _, _ in }
            return cfg
        }
        try blocker.scheduleTodos(config: updatedConfig)
    }

    public func updateTodo(_ item: TodoItem) throws {
        let updatedConfig: TodoConfig = try withSynchronizedStore {
            let now = self.now()
            try ensureUnlockedForConfigEdit(at: now)
            var cfg = try loadPrunedConfig(at: now, persistIfChanged: false)
            guard let idx = cfg.items.firstIndex(where: { $0.id == item.id }) else {
                throw LockError.notAllowed
            }
            cfg.items[idx] = item
            try store.saveTodoConfig(cfg)
            _ = try evaluateAndSync(at: now) { _, _, _ in }
            return cfg
        }
        try blocker.scheduleTodos(config: updatedConfig)
    }

    public func deleteTodo(id: UUID) throws {
        let updatedConfig: TodoConfig = try withSynchronizedStore {
            let now = self.now()
            try ensureUnlockedForConfigEdit(at: now)
            var cfg = try loadPrunedConfig(at: now, persistIfChanged: false)
            guard let idx = cfg.items.firstIndex(where: { $0.id == id }) else {
                throw LockError.notAllowed
            }
            cfg.items.remove(at: idx)
            try store.saveTodoConfig(cfg)
            _ = try evaluateAndSync(at: now) { _, _, _ in }
            return cfg
        }
        try blocker.scheduleTodos(config: updatedConfig)
    }

    // MARK: - Proof & Escape Actions

    public func startTimer(todoId: UUID) throws {
        try withSynchronizedStore {
            _ = try evaluateAndSync { engine, record, now in
                try engine.startTimer(todoId: todoId, record: &record, now: now)
            }
        }
    }

    public func submitPhoto(
        todoId: UUID,
        jpeg: Data,
        judge: AIJudge,
        capturedDay: DayKey? = nil,
        expectedTitle: String? = nil,
        isPreprocessed: Bool = false
    ) async throws -> JudgeVerdict {
        let (sentTitle, sentHint, sentSubject, sentDay): (String, String?, String, DayKey) = try withSynchronizedStore {
            let now = self.now()
            let day = DayKey(now, calendar: calendar)
            if let capturedDay, capturedDay != day { throw LockError.notAllowed }

            let snap = try evaluateAndSync(at: now) { _, _, _ in }
            guard let itemSnap = snap.items.first(where: { $0.id == todoId }),
                  itemSnap.item.proof == .photo,
                  itemSnap.progress.completedAt == nil else {
                throw LockError.notAllowed
            }
            if let expectedTitle, expectedTitle != itemSnap.item.title {
                throw LockError.notAllowed
            }
            return (itemSnap.item.title, itemSnap.item.trimmedPhotoHint, itemSnap.item.aiJudgePromptSubject, day)
        }

        let payload: Data
        if isPreprocessed {
            payload = jpeg
        } else {
            payload = try JPEGDownscaler.downscale(jpeg, maxEdge: Self.photoMaxEdge, quality: Self.photoQuality)
        }
        let verdict = try await judge.judge(todo: sentSubject, jpeg: payload)

        try withSynchronizedStore {
            let now = self.now()
            guard DayKey(now, calendar: calendar) == sentDay else {
                throw LockError.notAllowed
            }
            let cfg = try loadPrunedConfig(at: now, persistIfChanged: false)
            let engine = TodoLockEngine(config: cfg, calendar: calendar, escapeWaitDuration: escapeWaitOverride ?? TodoLockEngine.escapeWait)
            guard let currentItem = engine.todayItems(on: now).first(where: { $0.id == todoId }),
                  currentItem.title == sentTitle,
                  currentItem.trimmedPhotoHint == sentHint,
                  currentItem.proof == .photo else {
                throw LockError.notAllowed
            }
            _ = try evaluateAndSync(at: now) { engine, record, now in
                try engine.recordPhotoVerdict(todoId: todoId, matches: verdict.matches, record: &record, now: now)
            }
        }
        return verdict
    }

    public func requestEscape(todoId: UUID?) throws {
        try withSynchronizedStore {
            _ = try evaluateAndSync { engine, record, now in
                try engine.requestEscape(todoId: todoId, record: &record, now: now)
            }
        }
    }

    public func confirmEscape(todoId: UUID?) throws {
        try withSynchronizedStore {
            _ = try evaluateAndSync { engine, record, now in
                try engine.confirmEscape(todoId: todoId, record: &record, now: now)
            }
        }
    }

    public func cancelEscape(todoId: UUID?) throws {
        try withSynchronizedStore {
            _ = try evaluateAndSync { engine, record, now in
                engine.cancelEscape(todoId: todoId, record: &record, now: now)
            }
        }
    }

    // MARK: - Private Core Cycle (call with `withSynchronizedStore` held)

    private func loadPrunedConfig(
        at now: Date,
        persistIfChanged: Bool,
        prunedToSchedule: inout TodoConfig?
    ) throws -> TodoConfig {
        let raw = try store.loadTodoConfig() ?? TodoConfig()
        let today = DayKey(now, calendar: calendar)
        let pruned = raw.pruningExpiredOneOffs(before: today)
        if persistIfChanged && pruned != raw {
            try store.saveTodoConfig(pruned)
            prunedToSchedule = pruned
        }
        return pruned
    }

    private func loadPrunedConfig(at now: Date, persistIfChanged: Bool) throws -> TodoConfig {
        var ignored: TodoConfig?
        return try loadPrunedConfig(at: now, persistIfChanged: persistIfChanged, prunedToSchedule: &ignored)
    }

    private func ensureUnlockedForConfigEdit(at now: Date) throws {
        if allowConfigEditWhileLocked { return }
        var ignored: TodoConfig?
        let snap = try evaluateAndSync(at: now, prunedToSchedule: &ignored) { _, _, _ in }
        switch snap.overallState {
        case .locked, .timerRunning, .escapeWaiting:
            throw LockError.notAllowed
        case .notScheduled, .notYetLocked, .unlocked:
            break
        }
    }

    private func evaluateAndSync(
        at time: Date? = nil,
        _ change: (TodoLockEngine, inout TodoDayRecord, Date) throws -> Void
    ) throws -> TodoDaySnapshot {
        var ignored: TodoConfig?
        return try evaluateAndSync(at: time, prunedToSchedule: &ignored, change)
    }

    private func evaluateAndSync(
        at time: Date? = nil,
        prunedToSchedule: inout TodoConfig?,
        _ change: (TodoLockEngine, inout TodoDayRecord, Date) throws -> Void
    ) throws -> TodoDaySnapshot {
        let now = time ?? self.now()
        let cfg = try loadPrunedConfig(at: now, persistIfChanged: true, prunedToSchedule: &prunedToSchedule)
        let engine = TodoLockEngine(config: cfg, calendar: calendar, escapeWaitDuration: escapeWaitOverride ?? TodoLockEngine.escapeWait)
        let today = DayKey(now, calendar: calendar)

        let loaded = try store.loadTodoDayRecord(for: today)
        var record = loaded ?? .empty(today)

        engine.settleTimers(&record, now: now)
        let settled = loaded != nil && record != loaded!
        let timerAutoSettled = (loaded == nil && record.items.values.contains { $0.completedAt != nil }) || settled
        if timerAutoSettled {
            try store.saveTodoDayRecord(record)
        }

        let beforeChange = record
        do {
            try change(engine, &record, now)
        } catch {
            if timerAutoSettled {
                let settledSnap = engine.snapshot(record: beforeChange, now: now)
                try? syncShield(with: settledSnap.overallState)
            }
            throw error
        }

        if record != beforeChange {
            try store.saveTodoDayRecord(record)
        }

        let snap = engine.snapshot(record: record, now: now)
        try syncShield(with: snap.overallState)
        return snap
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
