import CoreGraphics
import Foundation
import ImageIO
import LockCore
import UniformTypeIdentifiers
import XCTest

final class TodoCoreTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return cal
    }

    private func date(year: Int = 2026, month: Int = 11, day: Int = 24, hour: Int, minute: Int = 0, second: Int = 0) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        return calendar.date(from: comps)!
    }

    private func makeTestJPEG(width: Int = 1200, height: Int = 900) -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(red: 0.85, green: 0.35, blue: 0.1, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cg = ctx.makeImage()!
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cg, nil)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    private final class SpyBlocker: Blocker, @unchecked Sendable {
        enum Event: Equatable { case applied, cleared, scheduledTodos(Int) }
        private let lock = NSLock()
        private var _events: [Event] = []
        var events: [Event] { lock.withLock { _events } }
        func applyShield() throws { lock.withLock { _events.append(.applied) } }
        func clearShield() { lock.withLock { _events.append(.cleared) } }
        func scheduleTodos(config: TodoConfig) throws {
            lock.withLock { _events.append(.scheduledTodos(config.items.count)) }
        }
    }

    private final class StubJudge: AIJudge, @unchecked Sendable {
        let handler: @Sendable (String, Data) async throws -> JudgeVerdict
        init(_ handler: @escaping @Sendable (String, Data) async throws -> JudgeVerdict) {
            self.handler = handler
        }
        func judge(todo: String, jpeg: Data) async throws -> JudgeVerdict {
            try await handler(todo, jpeg)
        }
    }

    private func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lockcore-todo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    // MARK: - Mode B (perTodo)

    func testPerTodoSequentialLockingAndUnlockingAcrossAllDay() throws {
        // 2026-11-24 is Tuesday
        let day = DayKey(date(hour: 12), calendar: calendar)
        let study = TodoItem(
            title: "朝の勉強",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 7, minute: 0),
            proof: .photo
        )
        let workout = TodoItem(
            title: "筋トレ 25分",
            schedule: .recurring(weekdays: [.tuesday, .thursday]),
            startTime: TimeOfDay(hour: 18, minute: 0),
            proof: .timer(minutes: 25)
        )
        let reading = TodoItem(
            title: "読書 20分",
            schedule: .oneOff(day: day),
            startTime: TimeOfDay(hour: 22, minute: 0),
            proof: .photo
        )
        let config = TodoConfig(mode: .perTodo, items: [reading, workout, study])
        let engine = TodoLockEngine(config: config, calendar: calendar)
        var record = TodoDayRecord.empty(day)

        // 06:30 -> notYetLocked until 07:00
        let snap0630 = engine.snapshot(record: record, now: date(hour: 6, minute: 30))
        XCTAssertEqual(snap0630.overallState, .notYetLocked(startsAt: date(hour: 7, minute: 0)))
        XCTAssertEqual(snap0630.items.map(\.item.title), ["朝の勉強", "筋トレ 25分", "読書 20分"])
        XCTAssertNil(snap0630.primaryActiveTodoId)

        // 07:05 -> study locked
        let snap0705 = engine.snapshot(record: record, now: date(hour: 7, minute: 5))
        XCTAssertEqual(snap0705.overallState, .locked)
        XCTAssertEqual(snap0705.primaryActiveTodoId, study.id)

        // Prove study -> unlocked until 18:00
        try engine.recordPhotoVerdict(todoId: study.id, matches: true, record: &record, now: date(hour: 7, minute: 20))
        let snap0720 = engine.snapshot(record: record, now: date(hour: 7, minute: 20))
        XCTAssertEqual(snap0720.overallState, .unlocked(until: date(hour: 18, minute: 0)))
        XCTAssertEqual(snap0720.completedCount, 1)
        XCTAssertEqual(snap0720.totalCount, 3)

        // 18:00 -> workout locked
        let snap1800 = engine.snapshot(record: record, now: date(hour: 18, minute: 0))
        XCTAssertEqual(snap1800.overallState, .locked)
        XCTAssertEqual(snap1800.primaryActiveTodoId, workout.id)

        // Start 25m timer -> timerRunning until 18:25
        try engine.startTimer(todoId: workout.id, record: &record, now: date(hour: 18, minute: 0))
        let snap1810 = engine.snapshot(record: record, now: date(hour: 18, minute: 10))
        XCTAssertEqual(snap1810.overallState, .timerRunning(endsAt: date(hour: 18, minute: 25)))
        XCTAssertEqual(snap1810.primaryActiveTodoId, workout.id)

        // 18:25 -> settle timers -> unlocked until 22:00
        engine.settleTimers(&record, now: date(hour: 18, minute: 25))
        let snap1825 = engine.snapshot(record: record, now: date(hour: 18, minute: 25))
        XCTAssertEqual(snap1825.overallState, .unlocked(until: date(hour: 22, minute: 0)))
        XCTAssertEqual(snap1825.completedCount, 2)

        // Proactive early completion of 22:00 reading at 20:00 -> all done, unlocked until tomorrow
        try engine.recordPhotoVerdict(todoId: reading.id, matches: true, record: &record, now: date(hour: 20, minute: 0))
        let snap2000 = engine.snapshot(record: record, now: date(hour: 20, minute: 0))
        XCTAssertEqual(snap2000.overallState, .unlocked(until: date(day: 25, hour: 0, minute: 0)))
        XCTAssertEqual(snap2000.completedCount, 3)

        // Next day (Wednesday 11/25): one-off reading and Tue/Thu workout are gone; only study remains
        let nextDayItems = engine.todayItems(on: date(day: 25, hour: 9))
        XCTAssertEqual(nextDayItems.map(\.title), ["朝の勉強"])
    }

    func testPerTodoPlainAndItemEscape() throws {
        let day = DayKey(date(hour: 12), calendar: calendar)
        let plainBlock = TodoItem(
            title: "深夜ブロック",
            schedule: .oneOff(day: day),
            startTime: TimeOfDay(hour: 21, minute: 0),
            proof: .plain(until: TimeOfDay(hour: 23, minute: 0))
        )
        let engine = TodoLockEngine(config: TodoConfig(mode: .perTodo, items: [plainBlock]), calendar: calendar)
        var record = TodoDayRecord.empty(day)

        // 21:30 -> plainActive -> overallState .locked
        let snap2130 = engine.snapshot(record: record, now: date(hour: 21, minute: 30))
        XCTAssertEqual(snap2130.overallState, .locked)
        XCTAssertEqual(snap2130.items.first?.state, .plainActive(until: date(hour: 23, minute: 0)))

        // Escape wait 180s
        try engine.requestEscape(todoId: plainBlock.id, record: &record, now: date(hour: 21, minute: 30))
        XCTAssertThrowsError(try engine.confirmEscape(todoId: plainBlock.id, record: &record, now: date(hour: 21, minute: 32, second: 59))) { error in
            XCTAssertEqual(error as? LockError, .tooEarly)
        }
        try engine.confirmEscape(todoId: plainBlock.id, record: &record, now: date(hour: 21, minute: 33))
        let snap2133 = engine.snapshot(record: record, now: date(hour: 21, minute: 33))
        XCTAssertEqual(snap2133.overallState, .unlocked(until: date(day: 25, hour: 0)))
        XCTAssertEqual(record.items[plainBlock.id]?.escapeCount, 1)
    }

    // MARK: - Mode A (allDaily)

    func testAllDailyRequiresAllTodosBeforeUnlockAndSupportsDayEscape() throws {
        let day = DayKey(date(hour: 12), calendar: calendar)
        let t1 = TodoItem(title: "英語", schedule: .oneOff(day: day), startTime: TimeOfDay(hour: 8, minute: 0), proof: .photo)
        let t2 = TodoItem(title: "運動", schedule: .oneOff(day: day), startTime: TimeOfDay(hour: 19, minute: 0), proof: .timer(minutes: 15))
        let config = TodoConfig(mode: .allDaily, dailyStartTime: TimeOfDay(hour: 7, minute: 0), items: [t1, t2])
        let engine = TodoLockEngine(config: config, calendar: calendar)
        var record = TodoDayRecord.empty(day)

        // 06:50 -> notYetLocked
        XCTAssertEqual(engine.snapshot(record: record, now: date(hour: 6, minute: 50)).overallState, .notYetLocked(startsAt: date(hour: 7, minute: 0)))

        // 07:00 -> locked
        XCTAssertEqual(engine.snapshot(record: record, now: date(hour: 7, minute: 0)).overallState, .locked)

        // Complete t1 only -> STILL locked!
        try engine.recordPhotoVerdict(todoId: t1.id, matches: true, record: &record, now: date(hour: 7, minute: 15))
        let snapPartial = engine.snapshot(record: record, now: date(hour: 7, minute: 15))
        XCTAssertEqual(snapPartial.overallState, .locked)
        XCTAssertEqual(snapPartial.completedCount, 1)
        XCTAssertEqual(snapPartial.primaryActiveTodoId, t2.id)

        // Start & finish t2 -> unlocked until end of day!
        try engine.startTimer(todoId: t2.id, record: &record, now: date(hour: 7, minute: 20))
        XCTAssertEqual(engine.snapshot(record: record, now: date(hour: 7, minute: 25)).overallState, .timerRunning(endsAt: date(hour: 7, minute: 35)))
        engine.settleTimers(&record, now: date(hour: 7, minute: 35))
        let snapDone = engine.snapshot(record: record, now: date(hour: 7, minute: 35))
        XCTAssertEqual(snapDone.overallState, .unlocked(until: date(day: 25, hour: 0)))
        XCTAssertEqual(snapDone.completedCount, 2)

        // Day escape test on fresh record
        var rec2 = TodoDayRecord.empty(day)
        try engine.requestEscape(todoId: nil, record: &rec2, now: date(hour: 8, minute: 0))
        XCTAssertEqual(engine.snapshot(record: rec2, now: date(hour: 8, minute: 1)).overallState, .escapeWaiting(until: date(hour: 8, minute: 3)))
        engine.cancelEscape(todoId: nil, record: &rec2)
        XCTAssertEqual(engine.snapshot(record: rec2, now: date(hour: 8, minute: 1)).overallState, .locked)

        try engine.requestEscape(todoId: nil, record: &rec2, now: date(hour: 8, minute: 2))
        try engine.confirmEscape(todoId: nil, record: &rec2, now: date(hour: 8, minute: 5))
        XCTAssertEqual(engine.snapshot(record: rec2, now: date(hour: 8, minute: 5)).overallState, .unlocked(until: date(day: 25, hour: 0)))
        XCTAssertEqual(rec2.dayEscapeCount, 1)
    }

    // MARK: - Coordinator Edit Guard & Photo Submission Invariants

    func testCoordinatorEnforcesLockActiveEditGuardButAllowsAddTodo() throws {
        let dir = try tempDir()
        let store = FileRecordStore(directory: dir)
        let blocker = SpyBlocker()
        var currentTime = date(hour: 6, minute: 30)
        let coordinator = TodoCoordinator(store: store, blocker: blocker, calendar: calendar, now: { currentTime })

        let day = DayKey(currentTime, calendar: calendar)
        let t1 = TodoItem(title: "朝の勉強", schedule: .oneOff(day: day), startTime: TimeOfDay(hour: 7, minute: 0), proof: .photo)
        try coordinator.addTodo(t1)
        // Before 07:00 (notYetLocked), switching mode & updating succeeds
        try coordinator.setLockMode(.allDaily)
        try coordinator.setLockMode(.perTodo)

        // Advance to 07:05 -> locked!
        currentTime = date(hour: 7, minute: 5)
        XCTAssertEqual(try coordinator.snapshot().overallState, .locked)
        XCTAssertEqual(blocker.events.last, .applied)

        // Guarded mutations MUST fail while locked
        XCTAssertThrowsError(try coordinator.setLockMode(.allDaily)) { XCTAssertEqual($0 as? LockError, .notAllowed) }
        XCTAssertThrowsError(try coordinator.updateDailySchedule(startTime: TimeOfDay(hour: 9, minute: 0), unlock: .untilEndOfDay)) { XCTAssertEqual($0 as? LockError, .notAllowed) }
        var edited = t1
        edited.title = "別のこと"
        XCTAssertThrowsError(try coordinator.updateTodo(edited)) { XCTAssertEqual($0 as? LockError, .notAllowed) }
        XCTAssertThrowsError(try coordinator.deleteTodo(id: t1.id)) { XCTAssertEqual($0 as? LockError, .notAllowed) }

        // Adding a new To-Do while locked IS allowed!
        let t2 = TodoItem(title: "夜の読書", schedule: .oneOff(day: day), startTime: TimeOfDay(hour: 22, minute: 0), proof: .photo)
        try coordinator.addTodo(t2)
        XCTAssertEqual(try coordinator.config().items.count, 2)
    }

    func testSubmitPhotoPreservesStalenessAndNetworkErrorInvariants() async throws {
        let dir = try tempDir()
        let store = FileRecordStore(directory: dir)
        let blocker = SpyBlocker()
        let nowBox = NSLock()
        var currentTime = date(hour: 8, minute: 0)
        let coordinator = TodoCoordinator(store: store, blocker: blocker, calendar: calendar, now: { nowBox.withLock { currentTime } })

        let day = DayKey(date(hour: 8), calendar: calendar)
        let todo = TodoItem(title: "ノートまとめ", schedule: .oneOff(day: day), startTime: TimeOfDay(hour: 7, minute: 0), proof: .photo)
        try coordinator.addTodo(todo)
        let jpeg = makeTestJPEG()

        // 1. Network error leaves photoRejectedCount at 0
        let failingJudge = StubJudge { _, _ in throw JudgeError.network }
        do {
            _ = try await coordinator.submitPhoto(todoId: todo.id, jpeg: jpeg, judge: failingJudge)
            XCTFail("Expected network error")
        } catch let err as JudgeError {
            XCTAssertEqual(err, .network)
        }
        XCTAssertEqual(try store.loadTodoDayRecord(for: day)?.items[todo.id]?.photoRejectedCount ?? 0, 0)

        // 2. Wrong capturedDay rejects before calling judge
        let wrongDay = DayKey(date(day: 23, hour: 8), calendar: calendar)
        let neverJudge = StubJudge { _, _ in XCTFail("Should not call judge"); return JudgeVerdict(matches: true, reason: "ok") }
        do {
            _ = try await coordinator.submitPhoto(todoId: todo.id, jpeg: jpeg, judge: neverJudge, capturedDay: wrongDay)
            XCTFail("Expected notAllowed")
        } catch let err as LockError {
            XCTAssertEqual(err, .notAllowed)
        }

        // 3. Mismatch increments photoRejectedCount and verifies image downscale <= 768px
        let rejectJudge = StubJudge { title, scaled in
            XCTAssertEqual(title, "ノートまとめ")
            let src = CGImageSourceCreateWithData(scaled as CFData, nil)!
            let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as! [CFString: Any]
            let w = props[kCGImagePropertyPixelWidth] as! Int
            let h = props[kCGImagePropertyPixelHeight] as! Int
            XCTAssertLessThanOrEqual(max(w, h), 768)
            return JudgeVerdict(matches: false, reason: "床しか写っていません")
        }
        let v1 = try await coordinator.submitPhoto(todoId: todo.id, jpeg: jpeg, judge: rejectJudge, capturedDay: day, expectedTitle: "ノートまとめ")
        XCTAssertFalse(v1.matches)
        XCTAssertEqual(try store.loadTodoDayRecord(for: day)?.items[todo.id]?.photoRejectedCount, 1)

        // 4. Match unlocks and clears shield
        let passJudge = StubJudge { _, _ in JudgeVerdict(matches: true, reason: "ノートを確認しました") }
        let v2 = try await coordinator.submitPhoto(todoId: todo.id, jpeg: jpeg, judge: passJudge, capturedDay: day, expectedTitle: "ノートまとめ")
        XCTAssertTrue(v2.matches)
        XCTAssertEqual(try coordinator.snapshot().overallState, .unlocked(until: date(day: 25, hour: 0)))
        XCTAssertEqual(blocker.events.last, .cleared)
    }

    // MARK: - Store Legacy Migration & Descending History

    func testFileRecordStoreNonDestructiveMigrationFromLegacyRule() throws {
        let dir = try tempDir()
        let store = FileRecordStore(directory: dir)
        let legacy = LockRule(
            title: "旧ルール勉強",
            weekdays: [.monday, .tuesday],
            startTime: TimeOfDay(hour: 7, minute: 30),
            proof: .photo,
            unlock: .untilEndOfDay
        )
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode(legacy).write(to: dir.appendingPathComponent("rule.json"))

        // todos.json does not exist yet -> loads migrated TodoConfig non-destructively
        let migrated = try XCTUnwrap(store.loadTodoConfig())
        XCTAssertEqual(migrated.mode, .allDaily)
        XCTAssertEqual(migrated.dailyStartTime, TimeOfDay(hour: 7, minute: 30))
        XCTAssertEqual(migrated.items.count, 1)
        XCTAssertEqual(migrated.items.first?.title, "旧ルール勉強")
        XCTAssertEqual(migrated.items.first?.schedule, .recurring(weekdays: [.monday, .tuesday]))
        // Legacy rule.json stays intact
        let persistedLegacy = try JSONDecoder().decode(LockRule.self, from: Data(contentsOf: dir.appendingPathComponent("rule.json")))
        XCTAssertEqual(persistedLegacy, legacy)

        // Descending history check
        let d1 = DayKey(date(day: 22, hour: 9), calendar: calendar)
        let d2 = DayKey(date(day: 24, hour: 9), calendar: calendar)
        try store.saveTodoDayRecord(.empty(d1))
        try store.saveTodoDayRecord(.empty(d2))
        XCTAssertEqual(try store.allTodoDayRecords().map(\.day), [d2, d1])
    }

    func testEscapeAllowedWhileTimerRunningInBothModes() throws {
        let todo = TodoItem(
            title: "筋トレ 25分",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 9, minute: 0),
            proof: .timer(minutes: 25)
        )
        let now = date(year: 2026, month: 11, day: 24, hour: 9, minute: 10)
        let day = DayKey(now, calendar: calendar)

        // Mode B (perTodo)
        let perEngine = TodoLockEngine(config: TodoConfig(mode: .perTodo, items: [todo]), calendar: calendar)
        var perRec = TodoDayRecord.empty(day)
        try perEngine.startTimer(todoId: todo.id, record: &perRec, now: now)
        if case .timerRunning = perEngine.snapshot(record: perRec, now: now).overallState {} else {
            XCTFail("Expected timerRunning in perTodo")
        }
        try perEngine.requestEscape(todoId: todo.id, record: &perRec, now: now)
        if case .escapeWaiting = perEngine.snapshot(record: perRec, now: now).overallState {} else {
            XCTFail("Expected escapeWaiting after requesting escape during running timer in perTodo")
        }
        XCTAssertNil(perRec.items[todo.id]?.timerEndsAt)

        // Mode A (allDaily)
        let allEngine = TodoLockEngine(
            config: TodoConfig(mode: .allDaily, dailyStartTime: TimeOfDay(hour: 7, minute: 0), items: [todo]),
            calendar: calendar
        )
        var allRec = TodoDayRecord.empty(day)
        try allEngine.startTimer(todoId: todo.id, record: &allRec, now: now)
        try allEngine.requestEscape(todoId: nil, record: &allRec, now: now)
        if case .escapeWaiting = allEngine.snapshot(record: allRec, now: now).overallState {} else {
            XCTFail("Expected escapeWaiting after requesting escape during running timer in allDaily")
        }
        XCTAssertNil(allRec.items[todo.id]?.timerEndsAt)
    }

    func testDeveloperOverrideAllowsConfigEditWhileLocked() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LockCoreDevOverrideTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = FileRecordStore(directory: dir)
        let blocker = NoopBlocker()
        let now = date(year: 2026, month: 11, day: 23, hour: 9, minute: 0)
        let coord = TodoCoordinator(store: store, blocker: blocker, calendar: calendar, now: { now })

        let item = TodoItem(
            title: "朝の勉強",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 7, minute: 0),
            proof: .photo
        )
        try coord.addTodo(item)

        // Default: locked -> edits, mode switch, and deletes are blocked
        XCTAssertFalse(coord.isConfigEditAllowedWhileLocked)
        XCTAssertThrowsError(try coord.setLockMode(.allDaily))
        XCTAssertThrowsError(try coord.deleteTodo(id: item.id))

        // Enable developer override: edits, mode switch, and delete succeed while locked
        coord.setAllowConfigEditWhileLocked(true)
        XCTAssertTrue(coord.isConfigEditAllowedWhileLocked)
        try coord.setLockMode(.allDaily)
        var updated = item
        updated.title = "勉強 15分"
        try coord.updateTodo(updated)
        XCTAssertEqual(try coord.config().items.first?.title, "勉強 15分")

        // Disable override again: guard is immediately restored
        coord.setAllowConfigEditWhileLocked(false)
        XCTAssertThrowsError(try coord.deleteTodo(id: item.id))
    }

    func testDeveloperEscapeWaitOverrideDefaultsTo180AndCanBypass() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LockCoreDevEscapeTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = FileRecordStore(directory: dir)
        let blocker = NoopBlocker()
        let now = date(year: 2026, month: 11, day: 23, hour: 9, minute: 0)
        let coord = TodoCoordinator(store: store, blocker: blocker, calendar: calendar, now: { now })

        let item = TodoItem(
            title: "朝の勉強",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 7, minute: 0),
            proof: .photo
        )
        try coord.addTodo(item)

        // Default: standard 180-second wait, immediate confirm fails with tooEarly
        XCTAssertEqual(coord.effectiveEscapeWait, TodoLockEngine.escapeWait)
        XCTAssertThrowsError(try coord.skipEscapeWaitNow(todoId: item.id))
        try coord.requestEscape(todoId: item.id)
        XCTAssertThrowsError(try coord.confirmEscape(todoId: item.id))

        // Enable developer escape override (0s): skipEscapeWaitNow unlocks immediately
        coord.setEscapeWaitOverride(0)
        XCTAssertEqual(coord.effectiveEscapeWait, 0)
        try coord.skipEscapeWaitNow(todoId: item.id)
        try coord.confirmEscape(todoId: item.id)

        if case .unlocked = try coord.snapshot().overallState {} else {
            XCTFail("Expected unlocked state after developer instant escape")
        }
    }

    func testCancelEscapeRestoresRemainingTimerInPerTodoMode() throws {
        let allDays = Set(Weekday.allCases)
        let day = DayKey(date(hour: 8, minute: 0), calendar: calendar)
        let timerItem = TodoItem(
            title: "集中30分",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 8, minute: 0),
            proof: .timer(minutes: 30)
        )
        let engine = TodoLockEngine(config: TodoConfig(mode: .perTodo, items: [timerItem]), calendar: calendar)
        var record = TodoDayRecord.empty(day)

        try engine.startTimer(todoId: timerItem.id, record: &record, now: date(hour: 8, minute: 0))
        try engine.requestEscape(todoId: timerItem.id, record: &record, now: date(hour: 8, minute: 29))
        XCTAssertNil(record.items[timerItem.id]?.timerEndsAt)
        XCTAssertEqual(record.items[timerItem.id]?.pausedTimerRemaining, 60)

        engine.cancelEscape(todoId: timerItem.id, record: &record, now: date(hour: 8, minute: 30))
        XCTAssertEqual(record.items[timerItem.id]?.timerEndsAt, date(hour: 8, minute: 31))
        XCTAssertNil(record.items[timerItem.id]?.pausedTimerRemaining)
        XCTAssertEqual(
            engine.snapshot(record: record, now: date(hour: 8, minute: 30)).overallState,
            LockState.timerRunning(endsAt: date(hour: 8, minute: 31))
        )
    }

    func testCancelEscapeRestoresRemainingTimerInAllDailyMode() throws {
        let allDays = Set(Weekday.allCases)
        let day = DayKey(date(hour: 8, minute: 0), calendar: calendar)
        let timerItem = TodoItem(
            title: "集中30分",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 8, minute: 0),
            proof: .timer(minutes: 30)
        )
        let engine = TodoLockEngine(
            config: TodoConfig(mode: .allDaily, dailyStartTime: TimeOfDay(hour: 8, minute: 0), items: [timerItem]),
            calendar: calendar
        )
        var record = TodoDayRecord.empty(day)

        try engine.startTimer(todoId: timerItem.id, record: &record, now: date(hour: 8, minute: 0))
        try engine.requestEscape(todoId: nil, record: &record, now: date(hour: 8, minute: 29))
        engine.cancelEscape(todoId: nil, record: &record, now: date(hour: 8, minute: 30))

        XCTAssertEqual(record.items[timerItem.id]?.timerEndsAt, date(hour: 8, minute: 31))
        XCTAssertEqual(
            engine.snapshot(record: record, now: date(hour: 8, minute: 30)).overallState,
            LockState.timerRunning(endsAt: date(hour: 8, minute: 31))
        )
    }

    func testAllDailyPlainBlockLocksOnOwnWindowBeforeDailyStart() throws {
        let allDays = Set(Weekday.allCases)
        let day = DayKey(date(hour: 8, minute: 0), calendar: calendar)
        let plainItem = TodoItem(
            title: "朝ブロック",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 7, minute: 0),
            proof: .plain(until: TimeOfDay(hour: 8, minute: 0))
        )
        let engine = TodoLockEngine(
            config: TodoConfig(mode: .allDaily, dailyStartTime: TimeOfDay(hour: 9, minute: 0), items: [plainItem]),
            calendar: calendar
        )
        let record = TodoDayRecord.empty(day)

        XCTAssertEqual(
            engine.snapshot(record: record, now: date(hour: 6, minute: 30)).overallState,
            LockState.notYetLocked(startsAt: date(hour: 7, minute: 0))
        )
        XCTAssertEqual(
            engine.snapshot(record: record, now: date(hour: 7, minute: 30)).overallState,
            LockState.locked
        )
        let doneSnap = engine.snapshot(record: record, now: date(hour: 8, minute: 0))
        XCTAssertEqual(doneSnap.completedCount, 1)
    }

    func testAllDailyFuturePlainBlockDoesNotLockAtDailyStart() throws {
        let allDays = Set(Weekday.allCases)
        let day = DayKey(date(hour: 9, minute: 0), calendar: calendar)
        let plainItem = TodoItem(
            title: "夜ブロック",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 20, minute: 0),
            proof: .plain(until: TimeOfDay(hour: 21, minute: 0))
        )
        let engine = TodoLockEngine(
            config: TodoConfig(mode: .allDaily, dailyStartTime: TimeOfDay(hour: 9, minute: 0), items: [plainItem]),
            calendar: calendar
        )
        let record = TodoDayRecord.empty(day)

        // Before dailyStart (8:00) and at/after dailyStart (9:00, 15:00): NOT locked yet, starts at 20:00
        for hour in [8, 9, 15] {
            let snap = engine.snapshot(record: record, now: date(hour: hour, minute: 0))
            XCTAssertEqual(snap.overallState, LockState.notYetLocked(startsAt: date(hour: 20, minute: 0)))
            XCTAssertNil(snap.primaryActiveTodoId)
            XCTAssertEqual(snap.items.first?.state, TodoItemState.upcoming(startsAt: date(hour: 20, minute: 0)))
        }

        // At block start (20:00): locked on the plain block
        let activeSnap = engine.snapshot(record: record, now: date(hour: 20, minute: 0))
        XCTAssertEqual(activeSnap.overallState, LockState.locked)
        XCTAssertEqual(activeSnap.primaryActiveTodoId, plainItem.id)
        XCTAssertEqual(activeSnap.items.first?.state, TodoItemState.plainActive(until: date(hour: 21, minute: 0)))

        // At block end (21:00): unlocked
        let finishedSnap = engine.snapshot(record: record, now: date(hour: 21, minute: 0))
        if case .unlocked = finishedSnap.overallState {} else {
            XCTFail("Expected unlocked at 21:00, got \(finishedSnap.overallState)")
        }
        XCTAssertEqual(finishedSnap.completedCount, 1)
    }

    func testAllDailyMixedProofAndFuturePlainBlockTransitionsCleanly() throws {
        let allDays = Set(Weekday.allCases)
        let day = DayKey(date(hour: 9, minute: 0), calendar: calendar)
        let photoItem = TodoItem(
            title: "朝の勉強",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 9, minute: 0),
            proof: .photo
        )
        let plainItem = TodoItem(
            title: "夜の集中",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 20, minute: 0),
            proof: .plain(until: TimeOfDay(hour: 21, minute: 0))
        )
        let engine = TodoLockEngine(
            config: TodoConfig(mode: .allDaily, dailyStartTime: TimeOfDay(hour: 9, minute: 0), items: [photoItem, plainItem]),
            calendar: calendar
        )
        var record = TodoDayRecord.empty(day)

        // 8:00: upcoming at dailyStart 9:00
        XCTAssertEqual(
            engine.snapshot(record: record, now: date(hour: 8, minute: 0)).overallState,
            LockState.notYetLocked(startsAt: date(hour: 9, minute: 0))
        )

        // 9:00: locked on photoItem
        let nineSnap = engine.snapshot(record: record, now: date(hour: 9, minute: 0))
        XCTAssertEqual(nineSnap.overallState, LockState.locked)
        XCTAssertEqual(nineSnap.primaryActiveTodoId, photoItem.id)

        // Complete photoItem at 10:00 -> unlocks until 20:00 plain block (not locked at 10:00!)
        try engine.recordPhotoVerdict(todoId: photoItem.id, matches: true, record: &record, now: date(hour: 10, minute: 0))
        let tenSnap = engine.snapshot(record: record, now: date(hour: 10, minute: 0))
        XCTAssertEqual(tenSnap.overallState, LockState.notYetLocked(startsAt: date(hour: 20, minute: 0)))
        XCTAssertNil(tenSnap.primaryActiveTodoId)

        // 20:00: plain block activates
        let eveningSnap = engine.snapshot(record: record, now: date(hour: 20, minute: 0))
        XCTAssertEqual(eveningSnap.overallState, LockState.locked)
        XCTAssertEqual(eveningSnap.primaryActiveTodoId, plainItem.id)

        // 21:00: all done -> unlocked
        let nightSnap = engine.snapshot(record: record, now: date(hour: 21, minute: 0))
        if case .unlocked = nightSnap.overallState {} else {
            XCTFail("Expected unlocked at 21:00, got \(nightSnap.overallState)")
        }
        XCTAssertEqual(nightSnap.completedCount, 2)
    }

    func testEarlyTimerBeforeDailyStartDoesNotLockOverallState() throws {
        let allDays = Set(Weekday.allCases)
        let day = DayKey(date(hour: 8, minute: 0), calendar: calendar)
        let timerItem = TodoItem(
            title: "夜の読書",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 9, minute: 0),
            proof: .timer(minutes: 30)
        )
        let engine = TodoLockEngine(
            config: TodoConfig(mode: .allDaily, dailyStartTime: TimeOfDay(hour: 9, minute: 0), items: [timerItem]),
            calendar: calendar
        )
        var record = TodoDayRecord.empty(day)

        // Start early at 8:00 (ends 8:30, before dailyStart 9:00)
        try engine.startTimer(todoId: timerItem.id, record: &record, now: date(hour: 8, minute: 0))
        let earlySnap = engine.snapshot(record: record, now: date(hour: 8, minute: 10))
        XCTAssertEqual(earlySnap.overallState, LockState.notYetLocked(startsAt: date(hour: 9, minute: 0)))
        XCTAssertNil(earlySnap.primaryActiveTodoId)
        XCTAssertEqual(earlySnap.items.first?.state, TodoItemState.timerRunning(endsAt: date(hour: 8, minute: 30)))

        // Finishes early at 8:30 -> unlocked for the day
        engine.settleTimers(&record, now: date(hour: 8, minute: 30))
        let settledSnap = engine.snapshot(record: record, now: date(hour: 8, minute: 30))
        if case .unlocked = settledSnap.overallState {} else {
            XCTFail("Expected unlocked after early timer completion, got \(settledSnap.overallState)")
        }

        // Straddling case: start at 8:45 (ends 9:15) -> notYetLocked at 8:50, timerRunning at 9:00
        var record2 = TodoDayRecord.empty(day)
        try engine.startTimer(todoId: timerItem.id, record: &record2, now: date(hour: 8, minute: 45))
        XCTAssertEqual(
            engine.snapshot(record: record2, now: date(hour: 8, minute: 50)).overallState,
            LockState.notYetLocked(startsAt: date(hour: 9, minute: 0))
        )
        XCTAssertEqual(
            engine.snapshot(record: record2, now: date(hour: 9, minute: 0)).overallState,
            LockState.timerRunning(endsAt: date(hour: 9, minute: 15))
        )
    }

    func testEarlyTimerBeforeItemStartInPerTodoModeDoesNotLockOverallState() throws {
        let allDays = Set(Weekday.allCases)
        let day = DayKey(date(hour: 8, minute: 0), calendar: calendar)
        let timerItem = TodoItem(
            title: "夜タイマー",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 20, minute: 0),
            proof: .timer(minutes: 30)
        )
        let engine = TodoLockEngine(
            config: TodoConfig(mode: .perTodo, items: [timerItem]),
            calendar: calendar
        )
        var record = TodoDayRecord.empty(day)

        try engine.startTimer(todoId: timerItem.id, record: &record, now: date(hour: 19, minute: 45))
        let beforeStart = engine.snapshot(record: record, now: date(hour: 19, minute: 50))
        XCTAssertEqual(beforeStart.overallState, LockState.notYetLocked(startsAt: date(hour: 20, minute: 0)))
        XCTAssertEqual(beforeStart.items.first?.state, TodoItemState.timerRunning(endsAt: date(hour: 20, minute: 15)))

        let atStart = engine.snapshot(record: record, now: date(hour: 20, minute: 0))
        XCTAssertEqual(atStart.overallState, LockState.timerRunning(endsAt: date(hour: 20, minute: 15)))
        XCTAssertEqual(atStart.primaryActiveTodoId, timerItem.id)
    }

    func testPerTodoEscapeRejectedForEarlyTimerEvenWhenAnotherItemIsLocked() throws {
        let allDays = Set(Weekday.allCases)
        let day = DayKey(date(hour: 8, minute: 0), calendar: calendar)
        let morningBlock = TodoItem(
            title: "朝ブロック",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 7, minute: 30),
            proof: .plain(until: TimeOfDay(hour: 8, minute: 30))
        )
        let nineTimer = TodoItem(
            title: "9時タイマー",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 9, minute: 0),
            proof: .timer(minutes: 90)
        )
        let engine = TodoLockEngine(
            config: TodoConfig(mode: .perTodo, items: [morningBlock, nineTimer]),
            calendar: calendar
        )
        var record = TodoDayRecord.empty(day)

        // Start 9:00 timer early at 8:00 while morningBlock (7:30-8:30) is actively locked
        try engine.startTimer(todoId: nineTimer.id, record: &record, now: date(hour: 8, minute: 0))
        XCTAssertEqual(engine.snapshot(record: record, now: date(hour: 8, minute: 0)).overallState, LockState.locked)

        // Requesting escape for nineTimer before its own 9:00 start MUST fail
        XCTAssertThrowsError(try engine.requestEscape(todoId: nineTimer.id, record: &record, now: date(hour: 8, minute: 0))) {
            XCTAssertEqual($0 as? LockError, .notAllowed)
        }
        // Requesting escape for the actually locked morningBlock succeeds
        XCTAssertNoThrow(try engine.requestEscape(todoId: morningBlock.id, record: &record, now: date(hour: 8, minute: 0)))

        // At 9:00 (nineTimer's own lock window), requesting escape for nineTimer succeeds
        XCTAssertNoThrow(try engine.requestEscape(todoId: nineTimer.id, record: &record, now: date(hour: 9, minute: 0)))
    }

    func testPhotoHintForwardsCombinedSubjectToJudgeAndDecodesLegacyJSON() async throws {
        // Legacy JSON without `photoHint` key must still decode cleanly as nil.
        let legacyItem = TodoItem(
            title: "夜ルーティン",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 21, minute: 0),
            proof: .photo
        )
        let encoded = try JSONEncoder().encode(legacyItem)
        let decoded = try JSONDecoder().decode(TodoItem.self, from: encoded)
        XCTAssertNil(decoded.photoHint)
        XCTAssertEqual(decoded.aiJudgePromptSubject, "夜ルーティン")

        // Item with `photoHint` sends both title and visual target to the AI judge.
        let dir = try tempDir()
        let store = FileRecordStore(directory: dir)
        let blocker = SpyBlocker()
        let now = date(hour: 21, minute: 10)
        let coord = TodoCoordinator(store: store, blocker: blocker, calendar: calendar, now: { now })
        let hinted = TodoItem(
            title: "夜ルーティン",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 21, minute: 0),
            proof: .photo,
            photoHint: "開いたノートとペン"
        )
        try coord.addTodo(hinted)

        let lock = NSLock()
        var receivedSubject: String?
        let judge = StubJudge { todo, _ in
            lock.withLock { receivedSubject = todo }
            return JudgeVerdict(matches: true, reason: "ノートとペンが確認できました。")
        }

        let verdict = try await coord.submitPhoto(
            todoId: hinted.id,
            jpeg: makeTestJPEG(),
            judge: judge,
            capturedDay: DayKey(now, calendar: calendar),
            expectedTitle: "夜ルーティン"
        )
        XCTAssertTrue(verdict.matches)
        XCTAssertEqual(receivedSubject, "夜ルーティン（写真に写すもの: 開いたノートとペン）")
    }

    func testPhotoTitleClarityFlagsVagueTitlesAndAllowsConcreteOrHintedTitles() {
        // Vague titles without photoHint should trigger warning
        XCTAssertTrue(PhotoTitleClarity.needsPhotoHint(title: "あああ", photoHint: nil))
        XCTAssertTrue(PhotoTitleClarity.needsPhotoHint(title: "タスク1", photoHint: nil))
        XCTAssertTrue(PhotoTitleClarity.needsPhotoHint(title: "夜ルーティン", photoHint: nil))
        XCTAssertTrue(PhotoTitleClarity.needsPhotoHint(title: "作業 30分", photoHint: nil))
        XCTAssertTrue(PhotoTitleClarity.needsPhotoHint(title: "123", photoHint: nil))
        XCTAssertTrue(PhotoTitleClarity.needsPhotoHint(title: "テスト", photoHint: nil))
        XCTAssertTrue(PhotoTitleClarity.needsPhotoHint(title: "abc", photoHint: nil))

        // Providing photoHint clears the warning even for vague titles
        XCTAssertFalse(PhotoTitleClarity.needsPhotoHint(title: "夜ルーティン", photoHint: "開いたノートとペン"))
        XCTAssertFalse(PhotoTitleClarity.needsPhotoHint(title: "タスク1", photoHint: "パソコンの作業画面"))

        // Concrete titles should not false-positive
        XCTAssertFalse(PhotoTitleClarity.needsPhotoHint(title: "勉強 15分", photoHint: nil))
        XCTAssertFalse(PhotoTitleClarity.needsPhotoHint(title: "読書", photoHint: nil))
        XCTAssertFalse(PhotoTitleClarity.needsPhotoHint(title: "筋トレ 10分", photoHint: nil))
        XCTAssertFalse(PhotoTitleClarity.needsPhotoHint(title: "数学ワーク", photoHint: nil))
        XCTAssertFalse(PhotoTitleClarity.needsPhotoHint(title: "朝活 英語音読", photoHint: nil))
        XCTAssertFalse(PhotoTitleClarity.needsPhotoHint(title: "", photoHint: nil))
    }

    func testSnapshotAchievedCountExcludesEscapeCompletions() throws {
        let allDays = Set(Weekday.allCases)
        let photoItem = TodoItem(
            title: "単語帳",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 8, minute: 0),
            proof: .photo
        )
        let escapeItem = TodoItem(
            title: "筋トレ",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 9, minute: 0),
            proof: .photo
        )
        let plainItem = TodoItem(
            title: "集中ブロック",
            schedule: .recurring(weekdays: allDays),
            startTime: TimeOfDay(hour: 9, minute: 30),
            proof: .plain(until: TimeOfDay(hour: 10, minute: 0))
        )
        let config = TodoConfig(mode: .perTodo, items: [photoItem, escapeItem, plainItem])
        let engine = TodoLockEngine(config: config, calendar: calendar)
        let now = date(hour: 11, minute: 0)
        var record = TodoDayRecord.empty(DayKey(now, calendar: calendar))
        record.items[photoItem.id] = TodoItemProgress(
            todoId: photoItem.id,
            completedAt: date(hour: 8, minute: 20),
            completionMethod: .photo
        )
        record.items[escapeItem.id] = TodoItemProgress(
            todoId: escapeItem.id,
            completedAt: date(hour: 9, minute: 10),
            completionMethod: .escape
        )

        let snap = engine.snapshot(record: record, now: now)
        XCTAssertEqual(snap.totalCount, 3)
        XCTAssertEqual(snap.completedCount, 3)
        XCTAssertEqual(snap.achievedCount, 2)
    }
}
