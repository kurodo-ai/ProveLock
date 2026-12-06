import AppIntents
import Foundation
import LockCore
import WidgetKit

/// Selectable quick-focus durations exposed to Apple Shortcuts & Siri.
enum QuickFocusDurationOption: Int, AppEnum {
    case min15 = 15
    case min30 = 30
    case min60 = 60
    case min90 = 90
    case min120 = 120

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "集中時間")
    }

    static var caseDisplayRepresentations: [QuickFocusDurationOption: DisplayRepresentation] {
        [
            .min15: "15分",
            .min30: "30分",
            .min60: "1時間",
            .min90: "1時間30分",
            .min120: "2時間",
        ]
    }
}

/// Starts a quick timed focus block directly from Apple Shortcuts, Automations, or Siri.
struct StartQuickFocusShortcutIntent: AppIntent {
    static var title: LocalizedStringResource = "今すぐ集中ロックを開始"
    static var description = IntentDescription("指定した時間だけ選択済みのアプリを即座にブロックします。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "集中時間", default: .min30)
    var duration: QuickFocusDurationOption

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let dir = AppModel.resolvedStorageDirectory()
        let store = FileRecordStore(directory: dir)

        if Config.isPart2ScreenTimeEnabled {
            let auth = ScreenTimeBlocker.currentAuthorizationState()
            let selection = ScreenTimeBlocker.selectionSummary(from: store)
            if auth != .approved || selection.isEmpty {
                return .result(dialog: "ブロック対象アプリが未設定です。ProveLock を開いて対象アプリを選んでください。")
            }
        }

        let blocker: Blocker = Config.isPart2ScreenTimeEnabled
            ? ScreenTimeBlocker(store: store)
            : NoopBlocker()
        let coordinator = TodoCoordinator(store: store, blocker: blocker)

        let now = Date()
        let cal = Calendar.autoupdatingCurrent
        let curHour = cal.component(.hour, from: now)
        let curMinute = cal.component(.minute, from: now)
        let startTotal = curHour * 60 + curMinute
        let maxEndTotal = 23 * 60 + 59
        let endTotal = min(startTotal + duration.rawValue, maxEndTotal)

        guard endTotal - startTotal >= 5 else {
            return .result(dialog: "23:55以降は日付をまたぐため今すぐ集中ロックを開始できません。")
        }

        let snap = try coordinator.snapshot()
        switch snap.overallState {
        case .locked, .timerRunning, .escapeWaiting:
            return .result(dialog: "すでにロック中です。")
        case .notScheduled, .notYetLocked, .unlocked:
            break
        }

        let cfg = try coordinator.config()
        if cfg.mode == .allDaily {
            let todayRecord = try coordinator.history().first(where: { $0.day == snap.day })
            if todayRecord?.dayEscapedAt != nil {
                return .result(dialog: "今日は一括クリアを非常解除済みのため即ロックできません。")
            }
        }

        let actualMinutes = endTotal - startTotal
        let durationLabel = (actualMinutes >= 60 && actualMinutes % 60 == 0)
            ? "\(actualMinutes / 60)時間"
            : "\(actualMinutes)分"
        let startTime = TimeOfDay(hour: curHour, minute: curMinute)
        let endTime = TimeOfDay(hour: endTotal / 60, minute: endTotal % 60)
        let todayKey = DayKey(now, calendar: cal)

        let item = TodoItem(
            title: "今すぐ集中 \(durationLabel)",
            schedule: .oneOff(day: todayKey),
            startTime: startTime,
            proof: .plain(until: endTime),
            unlock: .untilEndOfDay,
            isEnabled: true
        )
        try coordinator.addTodo(item)
        _ = try coordinator.snapshot()

        if let endDate = cal.date(bySettingHour: endTime.hour, minute: endTime.minute, second: 0, of: now),
           endDate > now {
            Notifications.scheduleLocal(
                id: "quick-block-\(item.id.uuidString)",
                title: "「\(item.title)」が終わりました",
                at: endDate,
                userInfo: [Notifications.UserInfoKey.route: Notifications.RouteValue.home]
            )
        }

        WidgetCenter.shared.reloadAllTimelines()
        let endLabel = String(format: "%d:%02d", endTime.hour, endTime.minute)
        return .result(dialog: "\(durationLabel)の集中ロックを開始しました（\(endLabel)まで）。")
    }
}

/// Reports today's lock status and To-Do progress without opening the app.
struct CheckProveLockStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "今日のロック状態を確認"
    static var description = IntentDescription("ProveLock の現在のロック状態と今日のTo-Do達成状況を読み上げます。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let dir = AppModel.resolvedStorageDirectory()
        let store = FileRecordStore(directory: dir)
        let coordinator = TodoCoordinator(store: store, blocker: NoopBlocker())
        let snap = try coordinator.snapshot()

        if snap.totalCount == 0 {
            return .result(dialog: "今日のTo-Doはまだ登録されていません。")
        }

        let achieved = snap.achievedCount
        let total = snap.totalCount

        switch snap.overallState {
        case .locked, .timerRunning:
            let nextTitle = snap.items.first(where: { $0.id == snap.primaryActiveTodoId })?.item.title
                ?? snap.items.first(where: { $0.progress.completedAt == nil })?.item.title
            if let nextTitle {
                return .result(dialog: "現在ロック中です。達成は\(achieved)/\(total)件、次の予定は「\(nextTitle)」です。")
            }
            return .result(dialog: "現在ロック中です。達成は\(achieved)/\(total)件です。")
        case .escapeWaiting:
            return .result(dialog: "現在は3分間の解除待機中です。達成は\(achieved)/\(total)件です。")
        case .unlocked:
            if achieved == total {
                return .result(dialog: "今日のTo-Do（\(total)件）はすべてクリア済みです。")
            }
            return .result(dialog: "今日の予定は終了しています。達成は\(achieved)/\(total)件です。")
        case .notYetLocked:
            return .result(dialog: "まだロック開始前です。今日の達成は\(achieved)/\(total)件です。")
        case .notScheduled:
            return .result(dialog: "今日のロック予定はありません。")
        }
    }
}

struct ProveLockShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartQuickFocusShortcutIntent(),
            phrases: [
                "\(.applicationName)で集中ロックを開始",
                "\(.applicationName)で30分集中する",
                "\(.applicationName)をロック",
            ],
            shortTitle: "集中ロックを開始",
            systemImageName: "lock.fill"
        )
        AppShortcut(
            intent: CheckProveLockStatusIntent(),
            phrases: [
                "\(.applicationName)のロック状態を確認",
                "\(.applicationName)の今日の進捗",
            ],
            shortTitle: "ロック状態を確認",
            systemImageName: "checkmark.shield.fill"
        )
    }
}
