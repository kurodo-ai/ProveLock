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
    public static func plan(for config: TodoConfig) -> [DeviceActivitySlot] {
        let enabled = config.items.filter(\.isEnabled)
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

public struct ShieldPresentationModel: Equatable, Sendable {
    public let title: String
    public let subtitle: String
    public let primaryButtonLabel: String
    public let secondaryButtonLabel: String
    public let primaryAction: ShieldPrimaryAction

    public init(
        title: String,
        subtitle: String,
        primaryButtonLabel: String,
        secondaryButtonLabel: String,
        primaryAction: ShieldPrimaryAction
    ) {
        self.title = title
        self.subtitle = subtitle
        self.primaryButtonLabel = primaryButtonLabel
        self.secondaryButtonLabel = secondaryButtonLabel
        self.primaryAction = primaryAction
    }
}

public extension TodoLockEngine {
    /// Builds a lightweight, copy-ready presentation payload for `ShieldConfigurationExtension`.
    /// Returns `nil` when the app is NOT currently locked.
    func shieldPresentation(record: TodoDayRecord, now: Date) -> ShieldPresentationModel? {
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

        let remainingCount = max(1, snap.totalCount - snap.completedCount)
        let countSuffix = snap.mode == .allDaily && remainingCount > 1
            ? "（残り\(remainingCount)件）"
            : ""

        let notifyCue = "\n下のボタン後に届く通知をタップすると開きます。"

        if case .escapeWaiting = snap.overallState {
            let escItem = snap.mode == .perTodo
                ? snap.items.first(where: {
                    if case .escapeWaiting = $0.state { return true }
                    return false
                })
                : nil
            let label = escItem?.item.title ?? (snap.mode == .allDaily ? "今日のすべてのTo-Do" : active?.item.title ?? "今日のロック")
            return ShieldPresentationModel(
                title: "3分待ち中",
                subtitle: "「\(label)」の非常解除を待機中です。証明に戻ることもできます。\(notifyCue)",
                primaryButtonLabel: "待機状況を見る",
                secondaryButtonLabel: "閉じる",
                primaryAction: .openEscape(todoId: escItem?.id)
            )
        }

        guard let active else {
            return ShieldPresentationModel(
                title: "ロック中",
                subtitle: "今日のTo-Doを完了すると解除されます。\(notifyCue)",
                primaryButtonLabel: "アプリを開く",
                secondaryButtonLabel: "閉じる",
                primaryAction: .openHome
            )
        }

        switch active.item.proof {
        case .photo:
            return ShieldPresentationModel(
                title: "「\(active.item.title)」が未完了です",
                subtitle: "写真で証明するとロックが解除されます\(countSuffix)。\(notifyCue)",
                primaryButtonLabel: "写真で証明する",
                secondaryButtonLabel: "あとで",
                primaryAction: .openPhotoProof(todoId: active.id)
            )

        case let .timer(minutes):
            let running: Bool
            if case .timerRunning = active.state { running = true } else { running = false }
            return ShieldPresentationModel(
                title: running ? "「\(active.item.title)」計測中" : "「\(active.item.title)」が未完了です",
                subtitle: (running
                    ? "タイマー完了まで集中しましょう\(countSuffix)。"
                    : "\(minutes)分タイマーで集中するとロックが解除されます\(countSuffix)。") + notifyCue,
                primaryButtonLabel: running ? "タイマーを見る" : "タイマーをはじめる",
                secondaryButtonLabel: "あとで",
                primaryAction: .openTimerProof(todoId: active.id)
            )

        case let .plain(until):
            let hh = String(format: "%02d", until.hour)
            let mm = String(format: "%02d", until.minute)
            return ShieldPresentationModel(
                title: "「\(active.item.title)」の時間帯です",
                subtitle: "\(hh):\(mm) になると自動で解除されます\(countSuffix)。\(notifyCue)",
                primaryButtonLabel: "状況を見る",
                secondaryButtonLabel: "閉じる",
                primaryAction: .openHome
            )
        }
    }
}
