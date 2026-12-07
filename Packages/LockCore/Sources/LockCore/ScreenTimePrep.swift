import Foundation

// MARK: - Selection Binary Persistence (FamilyActivitySelection encoded externally as Data)

public protocol SelectionStore: Sendable {
    func loadSelectionData() throws -> Data?
    func saveSelectionData(_ data: Data) throws
    func clearSelectionData() throws
}

extension FileRecordStore: SelectionStore {
    private var selectionURL: URL {
        baseDirectory.appendingPathComponent("selection.bin", isDirectory: false)
    }

    public func loadSelectionData() throws -> Data? {
        do {
            return try Data(contentsOf: selectionURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    public func saveSelectionData(_ data: Data) throws {
        try FileManager.default.createDirectory(
            at: baseDirectory,
            withIntermediateDirectories: true
        )
        try data.write(to: selectionURL, options: .atomic)
    }

    public func clearSelectionData() throws {
        do {
            try FileManager.default.removeItem(at: selectionURL)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // Already absent
        }
    }
}

// MARK: - App Group Storage Resolution & One-Time Migration

public enum SharedStorageMigrator {
    /// Copies Part 1 sandbox files (`todos.json`, `todo-records/`, `rule.json`, `records/`, `selection.bin`)
    /// into an App Group directory non-destructively (never overwrites files already present at `destination`).
    /// Returns the number of files copied.
    @discardableResult
    public static func migrateIfNeeded(
        from source: URL,
        to destination: URL,
        fileManager: FileManager = .default
    ) throws -> Int {
        guard source.standardizedFileURL != destination.standardizedFileURL else { return 0 }
        guard fileManager.fileExists(atPath: source.path) else { return 0 }

        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        var copied = 0

        let topLevelFiles = ["todos.json", "rule.json", "selection.bin"]
        for name in topLevelFiles {
            let src = source.appendingPathComponent(name, isDirectory: false)
            let dst = destination.appendingPathComponent(name, isDirectory: false)
            if fileManager.fileExists(atPath: src.path) && !fileManager.fileExists(atPath: dst.path) {
                try fileManager.copyItem(at: src, to: dst)
                copied += 1
            }
        }

        let subdirs = ["todo-records", "records"]
        for dirName in subdirs {
            let srcDir = source.appendingPathComponent(dirName, isDirectory: true)
            let dstDir = destination.appendingPathComponent(dirName, isDirectory: true)
            guard fileManager.fileExists(atPath: srcDir.path) else { continue }
            try fileManager.createDirectory(at: dstDir, withIntermediateDirectories: true)

            let items = try fileManager.contentsOfDirectory(atPath: srcDir.path)
            for item in items {
                let srcFile = srcDir.appendingPathComponent(item)
                let dstFile = dstDir.appendingPathComponent(item)
                if !fileManager.fileExists(atPath: dstFile.path) {
                    try fileManager.copyItem(at: srcFile, to: dstFile)
                    copied += 1
                }
            }
        }

        return copied
    }
}

// MARK: - DeviceActivity Schedule Planner (Pure Swift, Bounded to iOS 20-Activity Limit)

/// Represents a single daily `DeviceActivitySchedule` registration to wake `LockMonitor`.
/// Because `LockMonitor` always delegates final state evaluation to `TodoLockEngine`,
/// schedules are deduplicated by `(start, end)` time-of-day across active To-Dos.
public struct DeviceActivitySlot: Equatable, Hashable, Sendable {
    public let id: String
    public let start: TimeOfDay
    public let end: TimeOfDay

    public init(id: String, start: TimeOfDay, end: TimeOfDay) {
        self.id = id
        self.start = start
        self.end = end
    }
}

public enum DeviceActivityPlanner {
    /// Apple's `DeviceActivityCenter` caps concurrent monitored activities (~20).
    /// We cap conservatively at 20 deterministic slots.
    public static let maxSlots = 20
    public static let endOfDay = TimeOfDay(hour: 23, minute: 59)

    /// Computes the minimal deduplicated set of daily `DeviceActivitySlot`s required to wake
    /// `LockMonitor` for all enabled To-Dos in `config`.
    /// - Mode A (`allDaily`): 1 slot from `dailyStartTime` -> `23:59` (if any enabled To-Do exists).
    /// - Mode B (`perTodo`): 1 deduplicated slot per unique `(startTime, endTime)` pair among enabled To-Dos.
    ///   - `.plain(until:)` uses `(startTime, until)` when `until > startTime`, so `intervalDidEnd` can clear the shield automatically.
    ///   - `.photo` / `.timer` use `(startTime, 23:59)`.
    /// Resolves Apple's `DeviceActivitySchedule` 15-minute minimum span constraint.
    /// - Intervals already >= 15 minutes keep their exact `(start, end)`.
    /// - Shorter intervals stretch `end` to `start + 15m`, wrapping past midnight (`00:xx`)
    ///   for late-night windows (e.g. `23:50`–`23:59` -> `23:50`–`00:05`) so `LockMonitor`
    ///   is always scheduled and wakes to clear the shield instead of being dropped.
    public static func monitoringBounds(for slot: DeviceActivitySlot) -> (start: TimeOfDay, end: TimeOfDay) {
        let startMinutes = slot.start.hour * 60 + slot.start.minute
        let endMinutes = slot.end.hour * 60 + slot.end.minute
        let rawSpan = endMinutes - startMinutes
        let effectiveEnd: Int
        if rawSpan >= 15 {
            effectiveEnd = endMinutes
        } else {
            effectiveEnd = (startMinutes + 15) % (24 * 60)
        }
        return (
            start: slot.start,
            end: TimeOfDay(hour: effectiveEnd / 60, minute: effectiveEnd % 60)
        )
    }

    public static func plan(
        for config: TodoConfig,
        on today: DayKey = DayKey(Date(), calendar: .autoupdatingCurrent)
    ) -> [DeviceActivitySlot] {
        let enabled = config.pruningExpiredOneOffs(before: today).items.filter(\.isEnabled)
        guard !enabled.isEmpty else { return [] }

        struct WindowKey: Hashable, Comparable {
            let start: TimeOfDay
            let end: TimeOfDay
            let prefix: String
            static func < (lhs: WindowKey, rhs: WindowKey) -> Bool {
                if lhs.start != rhs.start { return lhs.start < rhs.start }
                if lhs.end != rhs.end { return lhs.end < rhs.end }
                return lhs.prefix < rhs.prefix
            }
        }

        switch config.mode {
        case .allDaily:
            var windows = Set<WindowKey>()
            var hasNonPlain = false
            for item in enabled {
                switch item.proof {
                case let .plain(until) where until > item.startTime:
                    windows.insert(WindowKey(start: item.startTime, end: until, prefix: "plain"))
                case .plain:
                    windows.insert(WindowKey(start: item.startTime, end: endOfDay, prefix: "plain"))
                default:
                    hasNonPlain = true
                }
            }
            if hasNonPlain {
                windows.insert(WindowKey(start: config.dailyStartTime, end: endOfDay, prefix: "daily"))
            }
            return windows
                .sorted()
                .prefix(maxSlots)
                .map { w in
                    DeviceActivitySlot(
                        id: slotIdentifier(prefix: w.prefix, start: w.start, end: w.end),
                        start: w.start,
                        end: w.end
                    )
                }

        case .perTodo:
            var windows = Set<WindowKey>()
            for item in enabled {
                let end: TimeOfDay
                switch item.proof {
                case let .plain(until) where until > item.startTime:
                    end = until
                default:
                    end = endOfDay
                }
                windows.insert(WindowKey(start: item.startTime, end: end, prefix: "todo"))
            }

            return windows
                .sorted()
                .prefix(maxSlots)
                .map { w in
                    DeviceActivitySlot(
                        id: slotIdentifier(prefix: w.prefix, start: w.start, end: w.end),
                        start: w.start,
                        end: w.end
                    )
                }
        }
    }

    private static func slotIdentifier(prefix: String, start: TimeOfDay, end: TimeOfDay) -> String {
        let sh = String(format: "%02d", start.hour)
        let sm = String(format: "%02d", start.minute)
        let eh = String(format: "%02d", end.hour)
        let em = String(format: "%02d", end.minute)
        return "lock.\(prefix).\(sh)\(sm)-\(eh)\(em)"
    }
}

// MARK: - Lightweight Shield UI Model for ShieldConfigurationExtension (~6MB memory budget)

public enum ShieldPrimaryAction: Equatable, Sendable {
    case openPhotoProof(todoId: UUID)
    case openTimerProof(todoId: UUID)
    case openEscape(todoId: UUID?)
    case openHome
}

public enum ShieldVisualKind: Equatable, Sendable {
    case photoProof
    case timerIdle
    case timerRunning
    case escapeWaiting
    case plainTimeBlock
    case genericLocked
}

public struct ShieldPresentationModel: Equatable, Sendable {
    public let title: String
    public let subtitle: String
    public let notificationBody: String
    public let primaryButtonLabel: String
    public let secondaryButtonLabel: String
    public let primaryAction: ShieldPrimaryAction
    public let visualKind: ShieldVisualKind
    public let progress: Double?

    public init(
        title: String,
        subtitle: String,
        notificationBody: String? = nil,
        primaryButtonLabel: String,
        secondaryButtonLabel: String,
        primaryAction: ShieldPrimaryAction,
        visualKind: ShieldVisualKind = .genericLocked,
        progress: Double? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.notificationBody = notificationBody ?? subtitle
        self.primaryButtonLabel = primaryButtonLabel
        self.secondaryButtonLabel = secondaryButtonLabel
        self.primaryAction = primaryAction
        self.visualKind = visualKind
        self.progress = progress
    }
}

public extension TodoLockEngine {
    /// Builds a lightweight, copy-ready presentation payload for `ShieldConfigurationExtension`.
    /// Returns `nil` when the app is NOT currently locked.
    func shieldPresentation(
        record: TodoDayRecord,
        now: Date,
        blockedTargetName: String? = nil
    ) -> ShieldPresentationModel? {
        let snap = snapshot(record: record, now: now)
        switch snap.overallState {
        case .notScheduled, .notYetLocked, .unlocked:
            return nil
        case .locked, .timerRunning, .escapeWaiting:
            break
        }

        let active = snap.primaryActiveTodoId.flatMap { id in
            snap.items.first(where: { $0.id == id })
        } ?? snap.items.first(where: { $0.progress.completedAt == nil })

        let targetName = blockedTargetName?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let targetPrefix = (targetName?.isEmpty == false)
            ? "「\(targetName!)」はロック中です。\n"
            : ""

        let remainingCount = max(1, snap.totalCount - snap.completedCount)
        let countSuffix = snap.mode == .allDaily && remainingCount > 1
            ? "（残り\(remainingCount)件）"
            : ""
        let dailyProgress: Double? = (snap.mode == .allDaily && snap.totalCount > 1 && snap.completedCount > 0)
            ? min(1.0, max(0.0, Double(snap.completedCount) / Double(snap.totalCount)))
            : nil

        let openCue = "\n下のボタンを押して、上に届く通知をタップすると開けます。"

        if case let .escapeWaiting(overallUntil) = snap.overallState {
            let escItem = snap.mode == .perTodo
                ? snap.items.first(where: {
                    if case .escapeWaiting = $0.state { return true }
                    return false
                })
                : nil
            let until: Date = {
                if let escItem, case let .escapeWaiting(itemUntil) = escItem.state {
                    return itemUntil
                }
                return overallUntil
            }()
            let remaining = max(0, until.timeIntervalSince(now))
            let totalWait = max(1.0, escapeWaitDuration)
            let escProgress = min(1.0, max(0.0, 1.0 - remaining / totalWait))
            let remainingText = Self.formatExactRemaining(remaining)
            let label = escItem?.item.title ?? (snap.mode == .allDaily ? "今日のすべてのTo-Do" : active?.item.title ?? "今日のロック")
            return ShieldPresentationModel(
                title: "3分待ち中",
                subtitle: "\(targetPrefix)「\(label)」リタイア解除まで\(remainingText)。\n証明に戻ることもできます。\(openCue)",
                notificationBody: "「\(label)」のリタイア解除まで\(remainingText)です。タップして確認します。",
                primaryButtonLabel: "待機状況を見る",
                secondaryButtonLabel: "閉じる",
                primaryAction: .openEscape(todoId: escItem?.id),
                visualKind: .escapeWaiting,
                progress: escProgress
            )
        }

        guard let active else {
            return ShieldPresentationModel(
                title: "ロック中",
                subtitle: "\(targetPrefix)今日のTo-Doを完了すると解除されます。\(openCue)",
                notificationBody: "タップして今日のTo-Doを確認します。",
                primaryButtonLabel: "ProveLock を開く",
                secondaryButtonLabel: "閉じる",
                primaryAction: .openHome,
                visualKind: .genericLocked,
                progress: dailyProgress
            )
        }

        if snap.mode == .allDaily && remainingCount > 1 {
            let isAnyTimerRunning = snap.items.contains {
                if case .timerRunning = $0.state { return true }
                return false
            }
            if !isAnyTimerRunning {
                return ShieldPresentationModel(
                    title: "残り\(remainingCount)件をクリアしましょう",
                    subtitle: "\(targetPrefix)好きな順番で証明すると解除されます（残り\(remainingCount)件）。\(openCue)",
                    notificationBody: "タップして残りの予定（\(remainingCount)件）から選んで証明します。",
                    primaryButtonLabel: "予定を選んで解除",
                    secondaryButtonLabel: "あとで",
                    primaryAction: .openHome,
                    visualKind: .genericLocked,
                    progress: dailyProgress
                )
            }
        }

        switch active.item.proof {
        case .photo:
            return ShieldPresentationModel(
                title: "「\(active.item.title)」を証明しましょう",
                subtitle: "\(targetPrefix)写真で証明すると解除されます\(countSuffix)。\(openCue)",
                notificationBody: "タップして「\(active.item.title)」の写真を撮影します。",
                primaryButtonLabel: "写真で証明する",
                secondaryButtonLabel: "あとで",
                primaryAction: .openPhotoProof(todoId: active.id),
                visualKind: .photoProof,
                progress: dailyProgress
            )

        case let .timer(minutes):
            if case let .timerRunning(endsAt) = active.state {
                let remaining = max(0, endsAt.timeIntervalSince(now))
                let totalSeconds = max(60.0, Double(minutes) * 60.0)
                let timerProgress = min(1.0, max(0.0, 1.0 - remaining / totalSeconds))
                let remainingText = Self.formatShortRemaining(remaining)
                return ShieldPresentationModel(
                    title: "「\(active.item.title)」計測中",
                    subtitle: "\(targetPrefix)\(remainingText) — 完了まで集中しましょう\(countSuffix)。\(openCue)",
                    notificationBody: "「\(active.item.title)」は\(remainingText)です。タップしてタイマーを確認します。",
                    primaryButtonLabel: "タイマーを見る",
                    secondaryButtonLabel: "このまま集中する",
                    primaryAction: .openTimerProof(todoId: active.id),
                    visualKind: .timerRunning,
                    progress: timerProgress
                )
            }
            return ShieldPresentationModel(
                title: "「\(active.item.title)」をはじめる",
                subtitle: "\(targetPrefix)\(minutes)分タイマー完了で解除されます\(countSuffix)。\(openCue)",
                notificationBody: "タップして「\(active.item.title)」の\(minutes)分タイマーを開始します。",
                primaryButtonLabel: "タイマーをはじめる",
                secondaryButtonLabel: "あとで",
                primaryAction: .openTimerProof(todoId: active.id),
                visualKind: .timerIdle,
                progress: dailyProgress
            )

        case let .plain(until):
            let hh = String(format: "%02d", until.hour)
            let mm = String(format: "%02d", until.minute)
            let plainProgress: Double? = {
                if case let .plainActive(endDate) = active.state {
                    var comps = calendar.dateComponents([.year, .month, .day], from: now)
                    comps.hour = active.item.startTime.hour
                    comps.minute = active.item.startTime.minute
                    comps.second = 0
                    guard var startDate = calendar.date(from: comps) else { return nil }
                    if startDate > endDate {
                        startDate = calendar.date(byAdding: .day, value: -1, to: startDate) ?? startDate
                    }
                    let span = endDate.timeIntervalSince(startDate)
                    guard span > 0 else { return nil }
                    return min(1.0, max(0.0, now.timeIntervalSince(startDate) / span))
                }
                return nil
            }()
            return ShieldPresentationModel(
                title: "「\(active.item.title)」の時間です",
                subtitle: "\(targetPrefix)\(hh):\(mm) になると自動で解除されます\(countSuffix)。\(openCue)",
                notificationBody: "「\(active.item.title)」は \(hh):\(mm) までブロック中です。",
                primaryButtonLabel: "状況を見る",
                secondaryButtonLabel: "閉じる",
                primaryAction: .openHome,
                visualKind: .plainTimeBlock,
                progress: plainProgress
            )
        }
    }

    private static func formatShortRemaining(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        if clamped < 60 {
            return "残り\(max(1, Int(ceil(clamped))))秒"
        }
        let totalMinutes = Int(ceil(clamped / 60.0))
        if totalMinutes >= 60 {
            let h = totalMinutes / 60
            let m = totalMinutes % 60
            return m == 0 ? "残り\(h)時間" : "残り\(h)時間\(m)分"
        }
        return "残り\(totalMinutes)分"
    }

    private static func formatExactRemaining(_ seconds: TimeInterval) -> String {
        let total = max(1, Int(ceil(seconds)))
        if total < 60 {
            return "残り\(total)秒"
        }
        let m = total / 60
        let s = total % 60
        return s == 0 ? "残り\(m)分" : "残り\(m)分\(s)秒"
    }
}
