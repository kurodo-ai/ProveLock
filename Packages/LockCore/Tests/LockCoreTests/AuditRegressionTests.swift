import Foundation
import LockCore
import XCTest

final class AuditRegressionTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return cal
    }

    private func date(year: Int = 2026, month: Int = 12, day: Int, hour: Int, minute: Int = 0) -> Date {
        var comps = DateComponents()
        comps.calendar = calendar
        comps.timeZone = calendar.timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        return calendar.date(from: comps)!
    }

    // #1: Expired .oneOff items must not occupy the 20 DeviceActivity slots and must be auto-pruned.
    func testExpiredOneOffItemsAreIgnoredByPlannerAndPrunedByCoordinator() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LockCorePruneTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let today = DayKey(date(day: 25, hour: 9), calendar: calendar)
        let expiredDays = (1...22).map { DayKey(date(day: $0, hour: 9), calendar: calendar) }

        var items: [TodoItem] = expiredDays.enumerated().map { idx, d in
            TodoItem(
                title: "今すぐ集中 \(idx)",
                schedule: .oneOff(day: d),
                startTime: TimeOfDay(hour: 6 + (idx / 4), minute: (idx % 4) * 15),
                proof: .plain(until: TimeOfDay(hour: 6 + (idx / 4), minute: min(59, (idx % 4) * 15 + 15)))
            )
        }
        let eveningRecurring = TodoItem(
            title: "夜の勉強",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 22, minute: 0),
            proof: .photo
        )
        let todayOneOff = TodoItem(
            title: "今日の単発",
            schedule: .oneOff(day: today),
            startTime: TimeOfDay(hour: 15, minute: 0),
            proof: .photo
        )
        items.append(contentsOf: [eveningRecurring, todayOneOff])

        let rawConfig = TodoConfig(mode: .perTodo, items: items)
        let slots = DeviceActivityPlanner.plan(for: rawConfig, on: today)
        XCTAssertEqual(slots.count, 2)
        XCTAssertEqual(slots.map(\.start), [TimeOfDay(hour: 15, minute: 0), TimeOfDay(hour: 22, minute: 0)])

        // Coordinator automatically prunes expired one-offs from disk on refresh/snapshot
        let store = FileRecordStore(directory: dir)
        try store.saveTodoConfig(rawConfig)
        let coordinator = TodoCoordinator(
            store: store,
            blocker: NoopBlocker(),
            calendar: calendar,
            now: { self.date(day: 25, hour: 9) }
        )
        _ = try coordinator.snapshot()
        let persisted = try XCTUnwrap(store.loadTodoConfig())
        XCTAssertEqual(persisted.items.map(\.title), ["夜の勉強", "今日の単発"])
    }

    // #2: Cross-process / concurrent file locking prevents lost writes and supports re-entrancy.
    func testFileRecordStoreProcessLockSerializesConcurrentWritesAndAllowsReentry() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LockCoreFlockTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = FileRecordStore(directory: dir)

        // Re-entrancy must not deadlock
        let nestedResult = try store.withProcessLock {
            try store.withProcessLock { 42 }
        }
        XCTAssertEqual(nestedResult, 42)

        // Concurrent read-modify-write from two distinct FileRecordStore instances pointing to the same directory
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "lockcore.concurrent.test", attributes: .concurrent)
        for idx in 0..<20 {
            group.enter()
            queue.async {
                defer { group.leave() }
                let workerStore = FileRecordStore(directory: dir)
                try? workerStore.withProcessLock {
                    var cfg = (try? workerStore.loadTodoConfig()) ?? TodoConfig()
                    cfg.items.append(TodoItem(
                        title: "Item \(idx)",
                        schedule: .recurring(weekdays: Set(Weekday.allCases)),
                        startTime: TimeOfDay(hour: 7, minute: 0),
                        proof: .photo
                    ))
                    try workerStore.saveTodoConfig(cfg)
                }
            }
        }
        group.wait()

        let finalConfig = try XCTUnwrap(store.loadTodoConfig())
        XCTAssertEqual(finalConfig.items.count, 20)
    }

    // #4: Late-night <15m slots wrap across midnight instead of being dropped.
    func testMonitoringBoundsWrapsLateNightShortSlotsAcrossMidnight() {
        let lateSlot = DeviceActivitySlot(
            id: "lock.todo.2350-2359",
            start: TimeOfDay(hour: 23, minute: 50),
            end: TimeOfDay(hour: 23, minute: 59)
        )
        let resolvedLate = DeviceActivityPlanner.monitoringBounds(for: lateSlot)
        XCTAssertEqual(resolvedLate.start, TimeOfDay(hour: 23, minute: 50))
        XCTAssertEqual(resolvedLate.end, TimeOfDay(hour: 0, minute: 5))

        let normalSlot = DeviceActivitySlot(
            id: "lock.todo.0900-1000",
            start: TimeOfDay(hour: 9, minute: 0),
            end: TimeOfDay(hour: 10, minute: 0)
        )
        let resolvedNormal = DeviceActivityPlanner.monitoringBounds(for: normalSlot)
        XCTAssertEqual(resolvedNormal.start, TimeOfDay(hour: 9, minute: 0))
        XCTAssertEqual(resolvedNormal.end, TimeOfDay(hour: 10, minute: 0))
    }

    // #6: Preprocessed JPEG bypasses second decode/encode in TodoCoordinator.submitPhoto.
    func testSubmitPhotoPreprocessedSkipsSecondEncode() async throws {
        final class CapturingJudge: AIJudge, @unchecked Sendable {
            var receivedData: Data?
            func judge(todo: String, jpeg: Data) async throws -> JudgeVerdict {
                receivedData = jpeg
                return JudgeVerdict(matches: true, reason: "OK")
            }
        }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LockCorePreprocTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = FileRecordStore(directory: dir)
        let todo = TodoItem(
            title: "読書",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 7, minute: 0),
            proof: .photo
        )
        try store.saveTodoConfig(TodoConfig(mode: .perTodo, items: [todo]))

        let coordinator = TodoCoordinator(
            store: store,
            blocker: NoopBlocker(),
            calendar: calendar,
            now: { self.date(day: 25, hour: 8) }
        )
        let judge = CapturingJudge()
        let alreadyEncoded = Data([0xff, 0xd8, 0x11, 0x22, 0x33, 0xff, 0xd9])

        _ = try await coordinator.submitPhoto(
            todoId: todo.id,
            jpeg: alreadyEncoded,
            judge: judge,
            isPreprocessed: true
        )
        XCTAssertEqual(judge.receivedData, alreadyEncoded)
    }

    // #7 & #9: ProofStreakCalculator loads only recent days and respects todayDayKey (fixes midnight widget drift).
    func testProofStreakCalculatorReadsOnlyRecentDaysAndHandlesEscapes() {
        let d23 = DayKey(date(day: 23, hour: 9), calendar: calendar)
        let d24 = DayKey(date(day: 24, hour: 9), calendar: calendar)
        let d25 = DayKey(date(day: 25, hour: 9), calendar: calendar)

        let records: [String: TodoDayRecord] = [
            d23.value: TodoDayRecord(day: d23, totalScheduledCount: 1, completedCount: 1),
            d24.value: TodoDayRecord(day: d24, totalScheduledCount: 2, completedCount: 2),
        ]

        var loadedKeys: [String] = []
        let streak = ProofStreakCalculator.currentStreak(today: d25, calendar: calendar) { key in
            loadedKeys.append(key.value)
            return records[key.value]
        }
        // Today (25) not done yet -> walks 24 (clean), 23 (clean), stops at 22 (missing)
        XCTAssertEqual(streak, 2)
        XCTAssertEqual(loadedKeys.filter { $0 == d25.value }.count, 1)
        XCTAssertFalse(loadedKeys.contains("2026-12-21"))

        // If today had an escape, streak immediately drops to 0
        var withEscape = records
        withEscape[d25.value] = TodoDayRecord(day: d25, dayEscapedAt: date(day: 25, hour: 10), dayEscapeCount: 1, totalScheduledCount: 1, completedCount: 0)
        let escapedStreak = ProofStreakCalculator.currentStreak(
            records: Array(withEscape.values),
            today: d25,
            calendar: calendar
        )
        XCTAssertEqual(escapedStreak, 0)
    }

    // #9: QuickFocusBuilder shared logic
    func testQuickFocusBuilderClampsAndRejectsAfter2355() {
        let plan = QuickFocusBuilder.make(minutes: 60, now: date(day: 25, hour: 14, minute: 0), calendar: calendar)
        XCTAssertEqual(plan?.actualMinutes, 60)
        XCTAssertEqual(plan?.durationLabel, "1時間")
        XCTAssertEqual(plan?.endTime, TimeOfDay(hour: 15, minute: 0))

        let clamped = QuickFocusBuilder.make(minutes: 30, now: date(day: 25, hour: 23, minute: 45), calendar: calendar)
        XCTAssertEqual(clamped?.actualMinutes, 14)
        XCTAssertEqual(clamped?.endTime, TimeOfDay(hour: 23, minute: 59))

        let tooLate = QuickFocusBuilder.make(minutes: 15, now: date(day: 25, hour: 23, minute: 55), calendar: calendar)
        XCTAssertNil(tooLate)
    }

    // Regression: switching lock mode must release store process lock BEFORE calling blocker.scheduleTodos,
    // so LockMonitor waking up during DeviceActivityCenter.startMonitoring can never deadlock on flock.
    func testScheduleTodosRunsOutsideProcessLockSoLockMonitorCannotDeadlock() throws {
        final class ReentrantProbeBlocker: Blocker, @unchecked Sendable {
            let store: FileRecordStore
            var scheduleCalls = 0
            var crossThreadLockSucceeded = false

            init(store: FileRecordStore) {
                self.store = store
            }

            func applyShield() throws {}
            func clearShield() {}

            func scheduleTodos(config: TodoConfig) throws {
                scheduleCalls += 1
                let sem = DispatchSemaphore(value: 0)
                let storeRef = store
                DispatchQueue.global().async {
                    let ok = (try? storeRef.withProcessLock { true }) ?? false
                    self.crossThreadLockSucceeded = ok
                    sem.signal()
                }
                let waited = sem.wait(timeout: .now() + 2.0)
                if waited == .timedOut {
                    crossThreadLockSucceeded = false
                }
            }
        }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("provelock-lockmode-deadlock-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = FileRecordStore(directory: dir)
        let blocker = ReentrantProbeBlocker(store: store)
        let coordinator = TodoCoordinator(
            store: store,
            blocker: blocker,
            calendar: calendar,
            now: { self.date(day: 25, hour: 6, minute: 0) }
        )

        let todo = TodoItem(
            title: "朝の勉強",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 8, minute: 0),
            proof: .photo
        )
        try coordinator.addTodo(todo)
        XCTAssertTrue(blocker.crossThreadLockSucceeded, "addTodo must release process lock before scheduleTodos")

        blocker.crossThreadLockSucceeded = false
        try coordinator.setLockMode(.allDaily)
        XCTAssertTrue(blocker.crossThreadLockSucceeded, "setLockMode(.allDaily) must release process lock before scheduleTodos")

        blocker.crossThreadLockSucceeded = false
        try coordinator.setLockMode(.perTodo)
        XCTAssertTrue(blocker.crossThreadLockSucceeded, "setLockMode(.perTodo) must release process lock before scheduleTodos")
        XCTAssertEqual(blocker.scheduleCalls, 3)
    }
}
