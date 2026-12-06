import Foundation

/// Thread-safe multi-To-Do entry point for LockApp.
/// Supports Mode A (allDaily) and Mode B (perTodo), recurring and one-off schedules,
/// active-lock edit guards, and transient photo proof verification.
public final class TodoCoordinator: @unchecked Sendable {
    private let store: TodoRecordStore
    private let blocker: Blocker
    private let calendar: Calendar
    private let now: () -> Date
    private let lock = NSLock()
    private var allowConfigEditWhileLocked = false
    private var escapeWaitOverride: TimeInterval? = nil

    static let photoMaxEdge = 640
    static let photoQuality = 0.65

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

    // MARK: - Queries

    public func config() throws -> TodoConfig {
        try lock.withLock {
            try store.loadTodoConfig() ?? TodoConfig()
        }
    }

    public func snapshot() throws -> TodoDaySnapshot {
        try lock.withLock {
            try evaluateAndSync { _, _, _ in }
        }
    }

    public func history() throws -> [TodoDayRecord] {
        try lock.withLock {
            try store.allTodoDayRecords()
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
        try lock.withLock {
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
        try lock.withLock {
            try ensureUnlockedForConfigEdit()
            var cfg = try store.loadTodoConfig() ?? TodoConfig()
            cfg.mode = mode
            try store.saveTodoConfig(cfg)
            try blocker.scheduleTodos(config: cfg)
            _ = try evaluateAndSync { _, _, _ in }
        }
    }

    public func updateDailySchedule(startTime: TimeOfDay, unlock: UnlockDuration) throws {
        try lock.withLock {
            try ensureUnlockedForConfigEdit()
            var cfg = try store.loadTodoConfig() ?? TodoConfig()
            cfg.dailyStartTime = startTime
            cfg.dailyUnlock = unlock
            try store.saveTodoConfig(cfg)
            try blocker.scheduleTodos(config: cfg)
            _ = try evaluateAndSync { _, _, _ in }
        }
    }

    /// Adding a new To-Do is always permitted, even while locked (it cannot weaken an active lock).
    public func addTodo(_ item: TodoItem) throws {
        try lock.withLock {
            var cfg = try store.loadTodoConfig() ?? TodoConfig()
            cfg.items.append(item)
            try store.saveTodoConfig(cfg)
            try blocker.scheduleTodos(config: cfg)
            _ = try evaluateAndSync { _, _, _ in }
        }
    }

    public func updateTodo(_ item: TodoItem) throws {
        try lock.withLock {
            try ensureUnlockedForConfigEdit()
            var cfg = try store.loadTodoConfig() ?? TodoConfig()
            guard let idx = cfg.items.firstIndex(where: { $0.id == item.id }) else {
                throw LockError.notAllowed
            }
            cfg.items[idx] = item
            try store.saveTodoConfig(cfg)
            try blocker.scheduleTodos(config: cfg)
            _ = try evaluateAndSync { _, _, _ in }
        }
    }

    public func deleteTodo(id: UUID) throws {
        try lock.withLock {
            try ensureUnlockedForConfigEdit()
            var cfg = try store.loadTodoConfig() ?? TodoConfig()
            guard let idx = cfg.items.firstIndex(where: { $0.id == id }) else {
                throw LockError.notAllowed
            }
            cfg.items.remove(at: idx)
            try store.saveTodoConfig(cfg)
            try blocker.scheduleTodos(config: cfg)
            _ = try evaluateAndSync { _, _, _ in }
        }
    }

    // MARK: - Proof & Escape Actions

    public func startTimer(todoId: UUID) throws {
        try lock.withLock {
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
        expectedTitle: String? = nil
    ) async throws -> JudgeVerdict {
        let (sentTitle, sentHint, sentSubject, sentDay): (String, String?, String, DayKey) = try lock.withLock {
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

        let scaled = try JPEGDownscaler.downscale(jpeg, maxEdge: Self.photoMaxEdge, quality: Self.photoQuality)
        let verdict = try await judge.judge(todo: sentSubject, jpeg: scaled)

        try lock.withLock {
            let now = self.now()
            guard DayKey(now, calendar: calendar) == sentDay else {
                throw LockError.notAllowed
            }
            let cfg = try store.loadTodoConfig() ?? TodoConfig()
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
        try lock.withLock {
            _ = try evaluateAndSync { engine, record, now in
                try engine.requestEscape(todoId: todoId, record: &record, now: now)
            }
        }
    }

    public func confirmEscape(todoId: UUID?) throws {
        try lock.withLock {
            _ = try evaluateAndSync { engine, record, now in
                try engine.confirmEscape(todoId: todoId, record: &record, now: now)
            }
        }
    }

    public func cancelEscape(todoId: UUID?) throws {
        try lock.withLock {
            _ = try evaluateAndSync { engine, record, now in
                engine.cancelEscape(todoId: todoId, record: &record, now: now)
            }
        }
    }

    // MARK: - Private Core Cycle (call with `lock` held)

    private func ensureUnlockedForConfigEdit() throws {
        if allowConfigEditWhileLocked { return }
        let snap = try evaluateAndSync { _, _, _ in }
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
        let cfg = try store.loadTodoConfig() ?? TodoConfig()
        let engine = TodoLockEngine(config: cfg, calendar: calendar, escapeWaitDuration: escapeWaitOverride ?? TodoLockEngine.escapeWait)
        let now = time ?? self.now()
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
