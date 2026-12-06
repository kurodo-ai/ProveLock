import Foundation

public enum TodoItemState: Equatable, Sendable {
    case upcoming(startsAt: Date)
    case locked
    case timerRunning(endsAt: Date)
    case escapeWaiting(until: Date)
    case completed(at: Date, method: UnlockMethod)
    case plainActive(until: Date)
    case plainFinished
}

public struct TodoItemSnapshot: Equatable, Identifiable, Sendable {
    public var id: UUID { item.id }
    public let item: TodoItem
    public let state: TodoItemState
    public let progress: TodoItemProgress

    public init(item: TodoItem, state: TodoItemState, progress: TodoItemProgress) {
        self.item = item
        self.state = state
        self.progress = progress
    }
}

public struct TodoDaySnapshot: Equatable, Sendable {
    public let day: DayKey
    public let mode: LockMode
    public let overallState: LockState
    /// 今日アクティブなTo-Do（startTime昇順、同刻はcreatedAt昇順、さらにid文字列昇順）
    public let items: [TodoItemSnapshot]
    /// 現在ロックを発動させている最優先To-Do（なければnil）
    public let primaryActiveTodoId: UUID?
    public let completedCount: Int
    public let totalCount: Int

    /// 証明・タイマー・シンプルブロック完了で達成した件数（「今日はやめる」解除は除外）
    public var achievedCount: Int {
        items.filter { item in
            switch item.state {
            case .completed(_, .escape):
                return false
            case .completed, .plainFinished:
                return true
            default:
                return false
            }
        }.count
    }

    public init(
        day: DayKey,
        mode: LockMode,
        overallState: LockState,
        items: [TodoItemSnapshot],
        primaryActiveTodoId: UUID?,
        completedCount: Int,
        totalCount: Int
    ) {
        self.day = day
        self.mode = mode
        self.overallState = overallState
        self.items = items
        self.primaryActiveTodoId = primaryActiveTodoId
        self.completedCount = completedCount
        self.totalCount = totalCount
    }
}

public struct TodoLockEngine: Sendable {
    public let config: TodoConfig
    public let calendar: Calendar
    public static let escapeWait: TimeInterval = 180
    public let escapeWaitDuration: TimeInterval

    public init(
        config: TodoConfig,
        calendar: Calendar,
        escapeWaitDuration: TimeInterval = Self.escapeWait
    ) {
        self.config = config
        self.calendar = calendar
        self.escapeWaitDuration = max(0, escapeWaitDuration)
    }

    public func todayItems(on date: Date) -> [TodoItem] {
        config.items
            .filter { $0.isEnabled && $0.schedule.isActive(on: date, calendar: calendar) }
            .sorted { lhs, rhs in
                if lhs.startTime != rhs.startTime { return lhs.startTime < rhs.startTime }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    public func settleTimers(_ record: inout TodoDayRecord, now: Date) {
        let active = todayItems(on: now)
        for item in active {
            guard var prog = record.items[item.id] else { continue }
            if prog.completedAt == nil, let endsAt = prog.timerEndsAt, now >= endsAt {
                prog.completedAt = endsAt
                prog.completionMethod = .timer
                prog.timerEndsAt = nil
                prog.escapeAvailableAt = nil
                record.items[item.id] = prog
            }
        }
        refreshCounts(&record, todayItems: active, now: now)
    }

    public func snapshot(record: TodoDayRecord, now: Date) -> TodoDaySnapshot {
        let day = DayKey(now, calendar: calendar)
        let active = todayItems(on: now)
        guard !active.isEmpty else {
            return TodoDaySnapshot(
                day: day,
                mode: config.mode,
                overallState: .notScheduled,
                items: [],
                primaryActiveTodoId: nil,
                completedCount: 0,
                totalCount: 0
            )
        }

        switch config.mode {
        case .allDaily:
            return snapshotAllDaily(day: day, active: active, record: record, now: now)
        case .perTodo:
            return snapshotPerTodo(day: day, active: active, record: record, now: now)
        }
    }

    // MARK: - Actions

    public func startTimer(todoId: UUID, record: inout TodoDayRecord, now: Date) throws {
        let active = todayItems(on: now)
        guard let item = active.first(where: { $0.id == todoId }),
              case let .timer(minutes) = item.proof,
              minutes > 0 else {
            throw LockError.notAllowed
        }
        var prog = record.items[todoId] ?? .empty(todoId)
        guard prog.completedAt == nil, prog.timerEndsAt == nil else {
            throw LockError.notAllowed
        }
        if prog.firstActionAt == nil {
            prog.firstActionAt = now
        }
        prog.timerEndsAt = now.addingTimeInterval(TimeInterval(minutes) * 60)
        prog.pausedTimerRemaining = nil
        prog.escapeAvailableAt = nil
        record.items[todoId] = prog
        if config.mode == .allDaily {
            record.dayEscapeAvailableAt = nil
        }
        refreshCounts(&record, todayItems: active, now: now)
    }

    public func recordPhotoVerdict(todoId: UUID, matches: Bool, record: inout TodoDayRecord, now: Date) throws {
        let active = todayItems(on: now)
        guard let item = active.first(where: { $0.id == todoId }),
              item.proof == .photo else {
            throw LockError.notAllowed
        }
        var prog = record.items[todoId] ?? .empty(todoId)
        guard prog.completedAt == nil else {
            throw LockError.notAllowed
        }
        if prog.firstActionAt == nil {
            prog.firstActionAt = now
        }
        if matches {
            prog.completedAt = now
            prog.completionMethod = .photo
            prog.timerEndsAt = nil
            prog.pausedTimerRemaining = nil
            prog.escapeAvailableAt = nil
        } else {
            prog.photoRejectedCount += 1
        }
        record.items[todoId] = prog
        refreshCounts(&record, todayItems: active, now: now)
        if config.mode == .allDaily && record.completedCount >= record.totalScheduledCount {
            record.dayEscapeAvailableAt = nil
        }
    }

    public func requestEscape(todoId: UUID?, record: inout TodoDayRecord, now: Date) throws {
        let snap = snapshot(record: record, now: now)
        switch config.mode {
        case .allDaily:
            guard todoId == nil else {
                throw LockError.notAllowed
            }
            switch snap.overallState {
            case .locked, .timerRunning:
                for key in record.items.keys {
                    if let endsAt = record.items[key]?.timerEndsAt {
                        record.items[key]?.pausedTimerRemaining = max(1, endsAt.timeIntervalSince(now))
                    }
                    record.items[key]?.timerEndsAt = nil
                }
                record.dayEscapeAvailableAt = now.addingTimeInterval(escapeWaitDuration)
            default:
                throw LockError.notAllowed
            }

        case .perTodo:
            guard let id = todoId,
                  let itemSnap = snap.items.first(where: { $0.id == id }) else {
                throw LockError.notAllowed
            }
            let itemStart = date(of: itemSnap.item.startTime, sameDayAs: now)
            switch itemSnap.state {
            case .locked, .plainActive:
                var prog = record.items[id] ?? .empty(id)
                prog.escapeAvailableAt = now.addingTimeInterval(escapeWaitDuration)
                record.items[id] = prog
            case .timerRunning:
                guard now >= itemStart else {
                    throw LockError.notAllowed
                }
                var prog = record.items[id] ?? .empty(id)
                if let endsAt = prog.timerEndsAt {
                    prog.pausedTimerRemaining = max(1, endsAt.timeIntervalSince(now))
                }
                prog.timerEndsAt = nil
                prog.escapeAvailableAt = now.addingTimeInterval(escapeWaitDuration)
                record.items[id] = prog
            default:
                throw LockError.notAllowed
            }
        }
    }

    public func confirmEscape(todoId: UUID?, record: inout TodoDayRecord, now: Date) throws {
        let active = todayItems(on: now)
        switch config.mode {
        case .allDaily:
            guard todoId == nil, let availableAt = record.dayEscapeAvailableAt else {
                throw LockError.notAllowed
            }
            guard now >= availableAt else {
                throw LockError.tooEarly
            }
            for key in record.items.keys {
                record.items[key]?.pausedTimerRemaining = nil
            }
            record.dayEscapedAt = now
            record.dayEscapeAvailableAt = nil
            record.dayEscapeCount += 1
            refreshCounts(&record, todayItems: active, now: now)

        case .perTodo:
            guard let id = todoId,
                  active.contains(where: { $0.id == id }),
                  var prog = record.items[id],
                  let availableAt = prog.escapeAvailableAt else {
                throw LockError.notAllowed
            }
            guard now >= availableAt else {
                throw LockError.tooEarly
            }
            prog.completedAt = now
            prog.completionMethod = .escape
            prog.escapeAvailableAt = nil
            prog.timerEndsAt = nil
            prog.pausedTimerRemaining = nil
            prog.escapeCount += 1
            record.items[id] = prog
            refreshCounts(&record, todayItems: active, now: now)
        }
    }

    public func cancelEscape(todoId: UUID?, record: inout TodoDayRecord, now: Date = Date()) {
        switch config.mode {
        case .allDaily:
            if todoId == nil {
                record.dayEscapeAvailableAt = nil
                for key in record.items.keys {
                    if let remaining = record.items[key]?.pausedTimerRemaining, remaining > 0 {
                        record.items[key]?.timerEndsAt = now.addingTimeInterval(remaining)
                        record.items[key]?.pausedTimerRemaining = nil
                    }
                }
            }
        case .perTodo:
            if let id = todoId, var prog = record.items[id] {
                prog.escapeAvailableAt = nil
                if let remaining = prog.pausedTimerRemaining, remaining > 0 {
                    prog.timerEndsAt = now.addingTimeInterval(remaining)
                    prog.pausedTimerRemaining = nil
                }
                record.items[id] = prog
            }
        }
    }

    // MARK: - Private Mode Evaluation

    private func snapshotAllDaily(
        day: DayKey,
        active: [TodoItem],
        record: TodoDayRecord,
        now: Date
    ) -> TodoDaySnapshot {
        let dailyStart = date(of: config.dailyStartTime, sameDayAs: now)
        let nextDay = startOfNextDay(after: now)

        let escapedUntil: Date? = record.dayEscapedAt.map {
            unlockExpiry(from: $0, unlock: config.dailyUnlock, now: now)
        }
        let isDayEscapedActive = escapedUntil.map { now < $0 } ?? false

        var itemSnaps: [TodoItemSnapshot] = []
        var completedCount = 0
        var latestCompletedAt: Date? = nil
        var earliestTimer: (UUID, Date)? = nil
        var firstLockedProofId: UUID? = nil
        var activePlainId: UUID? = nil
        var earliestUpcomingStart: Date? = nil

        for item in active {
            let prog = record.items[item.id] ?? .empty(item.id)
            let itemState: TodoItemState

            if let completedAt = prog.completedAt, let method = prog.completionMethod {
                itemState = .completed(at: completedAt, method: method)
                completedCount += 1
                if latestCompletedAt == nil || completedAt > latestCompletedAt! {
                    latestCompletedAt = completedAt
                }
            } else if case let .plain(until) = item.proof {
                let plainStart = date(of: item.startTime, sameDayAs: now)
                let plainEnd = date(of: until, sameDayAs: now)
                if now >= plainEnd {
                    itemState = .plainFinished
                    completedCount += 1
                    if latestCompletedAt == nil || plainEnd > latestCompletedAt! {
                        latestCompletedAt = plainEnd
                    }
                } else if now < plainStart {
                    itemState = .upcoming(startsAt: plainStart)
                    if earliestUpcomingStart == nil || plainStart < earliestUpcomingStart! {
                        earliestUpcomingStart = plainStart
                    }
                } else if isDayEscapedActive, let until = escapedUntil {
                    itemState = .upcoming(startsAt: until)
                } else if let escUntil = record.dayEscapeAvailableAt {
                    itemState = .escapeWaiting(until: escUntil)
                    if activePlainId == nil { activePlainId = item.id }
                } else {
                    itemState = .plainActive(until: plainEnd)
                    if activePlainId == nil { activePlainId = item.id }
                }
            } else if let timerEndsAt = prog.timerEndsAt {
                itemState = .timerRunning(endsAt: timerEndsAt)
                if now >= dailyStart {
                    if earliestTimer == nil || timerEndsAt < earliestTimer!.1 {
                        earliestTimer = (item.id, timerEndsAt)
                    }
                    if firstLockedProofId == nil { firstLockedProofId = item.id }
                } else {
                    if earliestUpcomingStart == nil || dailyStart < earliestUpcomingStart! {
                        earliestUpcomingStart = dailyStart
                    }
                }
            } else if now < dailyStart {
                itemState = .upcoming(startsAt: dailyStart)
                if earliestUpcomingStart == nil || dailyStart < earliestUpcomingStart! {
                    earliestUpcomingStart = dailyStart
                }
            } else if isDayEscapedActive, let until = escapedUntil {
                itemState = .upcoming(startsAt: until)
            } else if let escUntil = record.dayEscapeAvailableAt {
                itemState = .escapeWaiting(until: escUntil)
                if firstLockedProofId == nil { firstLockedProofId = item.id }
            } else {
                itemState = .locked
                if firstLockedProofId == nil { firstLockedProofId = item.id }
            }

            itemSnaps.append(TodoItemSnapshot(item: item, state: itemState, progress: prog))
        }

        let allDone = completedCount >= active.count
        let overallState: LockState
        let primaryActiveId: UUID?

        if allDone {
            let base = latestCompletedAt ?? dailyStart
            let until = unlockExpiry(from: base, unlock: config.dailyUnlock, now: now)
            if now < until {
                overallState = .unlocked(until: until)
                primaryActiveId = nil
            } else if now < dailyStart {
                overallState = .notYetLocked(startsAt: dailyStart)
                primaryActiveId = nil
            } else {
                overallState = .locked
                primaryActiveId = active.first?.id
            }
        } else if isDayEscapedActive, let until = escapedUntil {
            overallState = .unlocked(until: until)
            primaryActiveId = nil
        } else if let (timerId, endsAt) = earliestTimer {
            overallState = .timerRunning(endsAt: endsAt)
            primaryActiveId = timerId
        } else if let escUntil = record.dayEscapeAvailableAt,
                  let activeId = firstLockedProofId ?? activePlainId {
            overallState = .escapeWaiting(until: escUntil)
            primaryActiveId = activeId
        } else if let lockedId = firstLockedProofId ?? activePlainId {
            overallState = .locked
            primaryActiveId = lockedId
        } else {
            overallState = .notYetLocked(startsAt: earliestUpcomingStart ?? dailyStart)
            primaryActiveId = nil
        }

        _ = nextDay
        return TodoDaySnapshot(
            day: day,
            mode: .allDaily,
            overallState: overallState,
            items: itemSnaps,
            primaryActiveTodoId: primaryActiveId,
            completedCount: completedCount,
            totalCount: active.count
        )
    }

    private func snapshotPerTodo(
        day: DayKey,
        active: [TodoItem],
        record: TodoDayRecord,
        now: Date
    ) -> TodoDaySnapshot {
        var itemSnaps: [TodoItemSnapshot] = []
        var completedCount = 0
        var earliestTimer: (UUID, Date)? = nil
        var earliestEscape: (UUID, Date)? = nil
        var firstLockedId: UUID? = nil
        var earliestUpcoming: Date? = nil

        for item in active {
            let prog = record.items[item.id] ?? .empty(item.id)
            let itemStart = date(of: item.startTime, sameDayAs: now)
            let itemState: TodoItemState

            if let completedAt = prog.completedAt, let method = prog.completionMethod {
                itemState = .completed(at: completedAt, method: method)
                completedCount += 1
            } else if case let .plain(until) = item.proof {
                let plainEnd = date(of: until, sameDayAs: now)
                if now < itemStart {
                    itemState = .upcoming(startsAt: itemStart)
                    if earliestUpcoming == nil || itemStart < earliestUpcoming! {
                        earliestUpcoming = itemStart
                    }
                } else if now >= plainEnd {
                    itemState = .plainFinished
                    completedCount += 1
                } else if let escUntil = prog.escapeAvailableAt {
                    itemState = .escapeWaiting(until: escUntil)
                    if earliestEscape == nil || escUntil < earliestEscape!.1 {
                        earliestEscape = (item.id, escUntil)
                    }
                } else {
                    itemState = .plainActive(until: plainEnd)
                    if firstLockedId == nil { firstLockedId = item.id }
                }
            } else if let timerEndsAt = prog.timerEndsAt {
                itemState = .timerRunning(endsAt: timerEndsAt)
                if now >= itemStart {
                    if earliestTimer == nil || timerEndsAt < earliestTimer!.1 {
                        earliestTimer = (item.id, timerEndsAt)
                    }
                } else {
                    if earliestUpcoming == nil || itemStart < earliestUpcoming! {
                        earliestUpcoming = itemStart
                    }
                }
            } else if let escUntil = prog.escapeAvailableAt {
                itemState = .escapeWaiting(until: escUntil)
                if earliestEscape == nil || escUntil < earliestEscape!.1 {
                    earliestEscape = (item.id, escUntil)
                }
            } else if now < itemStart {
                itemState = .upcoming(startsAt: itemStart)
                if earliestUpcoming == nil || itemStart < earliestUpcoming! {
                    earliestUpcoming = itemStart
                }
            } else {
                itemState = .locked
                if firstLockedId == nil { firstLockedId = item.id }
            }

            itemSnaps.append(TodoItemSnapshot(item: item, state: itemState, progress: prog))
        }

        let overallState: LockState
        let primaryActiveId: UUID?

        if let (timerId, endsAt) = earliestTimer {
            overallState = .timerRunning(endsAt: endsAt)
            primaryActiveId = timerId
        } else if let (escId, until) = earliestEscape {
            overallState = .escapeWaiting(until: until)
            primaryActiveId = escId
        } else if let lockedId = firstLockedId {
            overallState = .locked
            primaryActiveId = lockedId
        } else if let nextStartsAt = earliestUpcoming {
            if completedCount > 0 {
                overallState = .unlocked(until: nextStartsAt)
            } else {
                overallState = .notYetLocked(startsAt: nextStartsAt)
            }
            primaryActiveId = nil
        } else {
            overallState = .unlocked(until: startOfNextDay(after: now))
            primaryActiveId = nil
        }

        return TodoDaySnapshot(
            day: day,
            mode: .perTodo,
            overallState: overallState,
            items: itemSnaps,
            primaryActiveTodoId: primaryActiveId,
            completedCount: completedCount,
            totalCount: active.count
        )
    }

    private func refreshCounts(_ record: inout TodoDayRecord, todayItems: [TodoItem], now: Date) {
        record.totalScheduledCount = todayItems.count
        var done = 0
        for item in todayItems {
            if record.items[item.id]?.completedAt != nil {
                done += 1
            } else if case let .plain(until) = item.proof, now >= date(of: until, sameDayAs: now) {
                done += 1
            }
        }
        record.completedCount = done
    }

    private func unlockExpiry(from base: Date, unlock: UnlockDuration, now: Date) -> Date {
        switch unlock {
        case .untilEndOfDay:
            return startOfNextDay(after: now)
        case let .minutes(minutes):
            return base.addingTimeInterval(TimeInterval(minutes) * 60)
        }
    }

    private func date(of time: TimeOfDay, sameDayAs day: Date) -> Date {
        if let date = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) {
            return date
        }
        return calendar.startOfDay(for: day)
            .addingTimeInterval(TimeInterval(time.hour * 3600 + time.minute * 60))
    }

    private func startOfNextDay(after date: Date) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
    }
}
