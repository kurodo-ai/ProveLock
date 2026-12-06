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

        let auth = ScreenTimeBlocker.currentAuthorizationState()
        let selection = ScreenTimeBlocker.selectionSummary(from: store)
        if auth != .approved || selection.isEmpty {
            return .result(dialog: "ブロック対象アプリが未設定です。ProveLock を開いて対象アプリを選んでください。")
        }

        let coordinator = TodoCoordinator(store: store, blocker: ScreenTimeBlocker(store: store))

        let now = Date()
        let cal = Calendar.autoupdatingCurrent
        guard let plan = QuickFocusBuilder.make(minutes: duration.rawValue, now: now, calendar: cal) else {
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
            if (try coordinator.todayRecord())?.dayEscapedAt != nil {
                return .result(dialog: "今日は一括クリアをリタイア済みのため即ロックできません。")
            }
        }

        try coordinator.addTodo(plan.item)
        let updatedSnapshot = try coordinator.snapshot()

        if let endDate = cal.date(bySettingHour: plan.endTime.hour, minute: plan.endTime.minute, second: 0, of: now),
           endDate > now {
            Notifications.scheduleLocal(
                id: "quick-block-\(plan.item.id.uuidString)",
                title: "「\(plan.item.title)」が終わりました",
                at: endDate,
                userInfo: [Notifications.UserInfoKey.route: Notifications.RouteValue.home]
            )
        }

        let themeID = UserDefaults(suiteName: Config.appGroupIdentifier)?.string(forKey: "selectedThemeID")
            ?? UserDefaults.standard.string(forKey: "selectedThemeID")
            ?? AppThemeID.coolLight.rawValue
        LiveActivityManager.shared.syncLiveActivity(
            snapshot: updatedSnapshot,
            themeID: themeID,
            escapeWaitDuration: coordinator.effectiveEscapeWait
        )
        WidgetCenter.shared.reloadAllTimelines()

        let endLabel = String(format: "%d:%02d", plan.endTime.hour, plan.endTime.minute)
        return .result(dialog: "\(plan.durationLabel)の集中ロックを開始しました（\(endLabel)まで）。")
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
            return .result(dialog: "現在はリタイア解除の3分待ち中です。達成は\(achieved)/\(total)件です。")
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
