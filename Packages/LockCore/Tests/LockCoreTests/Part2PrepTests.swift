import Foundation
import XCTest
@testable import LockCore

final class Part2PrepTests: XCTestCase {
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return cal
    }()

    private func date(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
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

    func testSelectionDataRoundTripAndClear() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LockCoreSelectionTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = FileRecordStore(directory: dir)
        XCTAssertNil(try store.loadSelectionData())

        let payload = Data("mock-family-activity-selection-plist".utf8)
        try store.saveSelectionData(payload)
        XCTAssertEqual(try store.loadSelectionData(), payload)

        try store.clearSelectionData()
        XCTAssertNil(try store.loadSelectionData())
        // Clearing when already absent is a no-op
        XCTAssertNoThrow(try store.clearSelectionData())
    }

    func testSharedStorageMigrationIsNonDestructive() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("LockCoreMigrateTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let src = root.appendingPathComponent("sandbox", isDirectory: true)
        let dst = root.appendingPathComponent("appgroup", isDirectory: true)

        let srcStore = FileRecordStore(directory: src)
        let item = TodoItem(
            title: "勉強 15分",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 7, minute: 0),
            proof: .photo
        )
        try srcStore.saveTodoConfig(TodoConfig(mode: .perTodo, items: [item]))
        let day = DayKey(date(year: 2026, month: 11, day: 24, hour: 8, minute: 0), calendar: calendar)
        try srcStore.saveTodoDayRecord(.empty(day))

        let copied1 = try SharedStorageMigrator.migrateIfNeeded(from: src, to: dst)
        XCTAssertEqual(copied1, 2)

        let dstStore = FileRecordStore(directory: dst)
        XCTAssertEqual(try dstStore.loadTodoConfig()?.items.first?.title, "勉強 15分")
        XCTAssertNotNil(try dstStore.loadTodoDayRecord(for: day))

        // Mutate destination, then re-run migration: must NOT overwrite destination!
        let newItem = TodoItem(
            title: "筋トレ 10分",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 18, minute: 0),
            proof: .timer(minutes: 10)
        )
        try dstStore.saveTodoConfig(TodoConfig(mode: .perTodo, items: [newItem]))
        let copied2 = try SharedStorageMigrator.migrateIfNeeded(from: src, to: dst)
        XCTAssertEqual(copied2, 0)
        XCTAssertEqual(try dstStore.loadTodoConfig()?.items.first?.title, "筋トレ 10分")
    }

    func testDeviceActivityPlannerAllDailyAndPerTodoAnd20SlotCap() {
        let allDays = Set(Weekday.allCases)

        // Empty config -> no schedules
        XCTAssertEqual(DeviceActivityPlanner.plan(for: TodoConfig(mode: .allDaily, items: [])), [])

        // Mode A: single daily slot regardless of item count
        let item1 = TodoItem(title: "A", schedule: .recurring(weekdays: allDays), startTime: TimeOfDay(hour: 7, minute: 0), proof: .photo)
        let item2 = TodoItem(title: "B", schedule: .recurring(weekdays: allDays), startTime: TimeOfDay(hour: 18, minute: 0), proof: .timer(minutes: 10))
        let dailyCfg = TodoConfig(mode: .allDaily, dailyStartTime: TimeOfDay(hour: 6, minute: 30), items: [item1, item2])
        let dailySlots = DeviceActivityPlanner.plan(for: dailyCfg)
        XCTAssertEqual(dailySlots.count, 1)
        XCTAssertEqual(dailySlots.first?.start, TimeOfDay(hour: 6, minute: 30))
        XCTAssertEqual(dailySlots.first?.end, DeviceActivityPlanner.endOfDay)

        // Mode B: deduplicates identical windows, preserves plain block end time, ignores disabled items
        let dupPhoto = TodoItem(title: "A2", schedule: .recurring(weekdays: allDays), startTime: TimeOfDay(hour: 7, minute: 0), proof: .photo)
        let plain = TodoItem(title: "夜ブロック", schedule: .recurring(weekdays: allDays), startTime: TimeOfDay(hour: 21, minute: 0), proof: .plain(until: TimeOfDay(hour: 23, minute: 0)))
        var disabled = TodoItem(title: "OFF", schedule: .recurring(weekdays: allDays), startTime: TimeOfDay(hour: 12, minute: 0), proof: .photo)
        disabled.isEnabled = false
        let perCfg = TodoConfig(mode: .perTodo, items: [item1, dupPhoto, item2, plain, disabled])
        let perSlots = DeviceActivityPlanner.plan(for: perCfg)
        XCTAssertEqual(perSlots.count, 3)
        XCTAssertEqual(perSlots[0].start, TimeOfDay(hour: 7, minute: 0))
        XCTAssertEqual(perSlots[0].end, DeviceActivityPlanner.endOfDay)
        XCTAssertEqual(perSlots[1].start, TimeOfDay(hour: 18, minute: 0))
        XCTAssertEqual(perSlots[2].start, TimeOfDay(hour: 21, minute: 0))
        XCTAssertEqual(perSlots[2].end, TimeOfDay(hour: 23, minute: 0))

        // Cap at 20 slots even if user creates 25 distinct start times
        let many = (0..<25).map { idx in
            TodoItem(
                title: "Item \(idx)",
                schedule: .recurring(weekdays: allDays),
                startTime: TimeOfDay(hour: idx / 2, minute: (idx % 2) * 30),
                proof: .photo
            )
        }
        XCTAssertEqual(DeviceActivityPlanner.plan(for: TodoConfig(mode: .perTodo, items: many)).count, 20)

        // Mode A with ONLY a plain time block: schedules only the plain window, never dailyStartTime
        let plainOnlyCfg = TodoConfig(mode: .allDaily, dailyStartTime: TimeOfDay(hour: 6, minute: 30), items: [plain])
        let plainOnlySlots = DeviceActivityPlanner.plan(for: plainOnlyCfg)
        XCTAssertEqual(plainOnlySlots.count, 1)
        XCTAssertEqual(plainOnlySlots[0].start, TimeOfDay(hour: 21, minute: 0))
        XCTAssertEqual(plainOnlySlots[0].end, TimeOfDay(hour: 23, minute: 0))

        // Mode A mixed (photo + plain): schedules BOTH dailyStartTime->23:59 and plain window
        let mixedDailyCfg = TodoConfig(mode: .allDaily, dailyStartTime: TimeOfDay(hour: 6, minute: 30), items: [item1, plain])
        let mixedDailySlots = DeviceActivityPlanner.plan(for: mixedDailyCfg)
        XCTAssertEqual(mixedDailySlots.count, 2)
        XCTAssertEqual(mixedDailySlots[0].start, TimeOfDay(hour: 6, minute: 30))
        XCTAssertEqual(mixedDailySlots[0].end, DeviceActivityPlanner.endOfDay)
        XCTAssertEqual(mixedDailySlots[1].start, TimeOfDay(hour: 21, minute: 0))
        XCTAssertEqual(mixedDailySlots[1].end, TimeOfDay(hour: 23, minute: 0))
    }

    func testShieldPresentationModelReflectsProofModeAndLockState() throws {
        let allDays = Set(Weekday.allCases)
        let photoTodo = TodoItem(title: "勉強 15分", schedule: .recurring(weekdays: allDays), startTime: TimeOfDay(hour: 7, minute: 0), proof: .photo)
        let timerTodo = TodoItem(title: "筋トレ 10分", schedule: .recurring(weekdays: allDays), startTime: TimeOfDay(hour: 18, minute: 0), proof: .timer(minutes: 10))
        let engine = TodoLockEngine(config: TodoConfig(mode: .allDaily, dailyStartTime: TimeOfDay(hour: 7, minute: 0), items: [photoTodo, timerTodo]), calendar: calendar)

        let before = date(year: 2026, month: 11, day: 24, hour: 6, minute: 0)
        let day = DayKey(before, calendar: calendar)
        var rec = TodoDayRecord.empty(day)

        // Not yet locked -> nil
        XCTAssertNil(engine.shieldPresentation(record: rec, now: before))

        // Locked with 2 remaining in allDaily -> openHome so user can prove in any order
        let lockedTime = date(year: 2026, month: 11, day: 24, hour: 8, minute: 0)
        let p1 = try XCTUnwrap(engine.shieldPresentation(record: rec, now: lockedTime))
        XCTAssertEqual(p1.primaryAction, .openHome)
        XCTAssertTrue(p1.title.contains("あと2件"))
        XCTAssertFalse(p1.subtitle.contains("好きな順番"))
        XCTAssertFalse(p1.subtitle.contains("下のボタン"))

        // Complete photo -> primary shifts to timer To-Do
        try engine.recordPhotoVerdict(todoId: photoTodo.id, matches: true, record: &rec, now: lockedTime)
        let p2 = try XCTUnwrap(engine.shieldPresentation(record: rec, now: lockedTime))
        XCTAssertEqual(p2.primaryAction, .openTimerProof(todoId: timerTodo.id))
        XCTAssertEqual(p2.primaryButtonLabel, "タイマーを始める")

        // Start timer -> copy updates to running
        try engine.startTimer(todoId: timerTodo.id, record: &rec, now: lockedTime)
        let p3 = try XCTUnwrap(engine.shieldPresentation(record: rec, now: lockedTime))
        XCTAssertEqual(p3.primaryButtonLabel, "タイマーを見る")

        // Escape waiting -> openEscape(todoId: nil) in allDaily mode + notification handoff cue
        try engine.requestEscape(todoId: nil, record: &rec, now: lockedTime)
        let p4 = try XCTUnwrap(engine.shieldPresentation(record: rec, now: lockedTime))
        XCTAssertEqual(p4.primaryAction, .openEscape(todoId: nil))
        XCTAssertEqual(p4.title, "3分待ち中")
        XCTAssertFalse(p1.subtitle.contains("下のボタン"))
        XCTAssertFalse(p4.subtitle.contains("下のボタン"))
        XCTAssertEqual(p1.visualKind, .genericLocked)
        XCTAssertEqual(p2.visualKind, .timerIdle)
        XCTAssertEqual(p3.visualKind, .timerRunning)
        XCTAssertEqual(p3.secondaryButtonLabel, "このまま集中する")
        XCTAssertEqual(p4.visualKind, .escapeWaiting)
        XCTAssertFalse(p1.notificationBody.contains("下のボタン"))
        XCTAssertFalse(p4.notificationBody.contains("下のボタン"))

        // Blocked target context + live timer progress
        let midTimer = date(year: 2026, month: 11, day: 24, hour: 8, minute: 4)
        var recTimer = TodoDayRecord.empty(day)
        try engine.recordPhotoVerdict(todoId: photoTodo.id, matches: true, record: &recTimer, now: lockedTime)
        try engine.startTimer(todoId: timerTodo.id, record: &recTimer, now: lockedTime)
        let pRunning = try XCTUnwrap(engine.shieldPresentation(record: recTimer, now: midTimer, blockedTargetName: "Instagram"))
        XCTAssertTrue(pRunning.subtitle.contains("Instagram"))
        XCTAssertTrue(pRunning.subtitle.contains("残り6分"))
        XCTAssertEqual(pRunning.progress ?? -1, 0.4, accuracy: 0.01)
    }

    func testTodoCoordinatorDispatchesScheduleTodosThroughBlockerProtocol() throws {
        final class RecordingBlocker: Blocker, @unchecked Sendable {
            var scheduledConfigs: [TodoConfig] = []
            func applyShield() throws {}
            func clearShield() {}
            func scheduleTodos(config: TodoConfig) throws {
                scheduledConfigs.append(config)
            }
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lockcore-dispatch-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileRecordStore(directory: dir)
        let blocker = RecordingBlocker()
        let coord = TodoCoordinator(store: store, blocker: blocker)
        let item = TodoItem(
            title: "動的ディスパッチ確認",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: 9, minute: 0),
            proof: .timer(minutes: 15)
        )
        try coord.addTodo(item)
        XCTAssertEqual(blocker.scheduledConfigs.count, 1)
        XCTAssertEqual(blocker.scheduledConfigs.first?.items.count, 1)
    }
}
