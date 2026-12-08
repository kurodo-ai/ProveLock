import Foundation
import LockCore
import ManagedSettings
import UserNotifications

/// `ShieldActionDelegate` (`com.pork.lockapp.shield-action`).
/// Fires an immediate local notification carrying `lockapp.route = "proof"` and `lockapp.todoId`
/// so tapping the banner opens the exact proof sheet in ProveLock.
final class ShieldActionExtension: ShieldActionDelegate {
    private static let appGroupID = AppGroupConfig.identifier

    override func handle(
        action: ShieldAction,
        for application: ApplicationToken,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        handleAction(action, completionHandler: completionHandler)
    }

    override func handle(
        action: ShieldAction,
        for webDomain: WebDomainToken,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        handleAction(action, completionHandler: completionHandler)
    }

    override func handle(
        action: ShieldAction,
        for category: ActivityCategoryToken,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        handleAction(action, completionHandler: completionHandler)
    }

    private func handleAction(
        _ action: ShieldAction,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        if action == .primaryButtonPressed {
            postProofNotification {
                completionHandler(.close)
            }
        } else {
            completionHandler(.close)
        }
    }

    private func postProofNotification(completion: @escaping () -> Void) {
        let model = loadPresentation()
        let content = UNMutableNotificationContent()
        content.title = "ProveLock：\(model.primaryButtonLabel)"
        content.body = model.notificationBody
        content.sound = .default

        var userInfo: [String: String] = ["lockapp.route": "home"]
        switch model.primaryAction {
        case let .openPhotoProof(todoId), let .openTimerProof(todoId):
            userInfo["lockapp.route"] = "proof"
            userInfo["lockapp.todoId"] = todoId.uuidString
        case let .openEscape(todoId):
            userInfo["lockapp.route"] = "escape"
            if let todoId {
                userInfo["lockapp.todoId"] = todoId.uuidString
            }
        case .openHome:
            userInfo["lockapp.route"] = "home"
        }
        content.userInfo = userInfo

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: "shield-proof", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request) { _ in
            completion()
        }
    }

    private func loadPresentation() -> ShieldPresentationModel {
        let fallback = ShieldPresentationModel(
            title: "ProveLock でロック中",
            subtitle: "ProveLock を開いてロックを解除しよう。",
            primaryButtonLabel: "解除を進める",
            secondaryButtonLabel: "閉じる",
            primaryAction: .openHome
        )
        guard let groupRoot = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Self.appGroupID
        ) else {
            return fallback
        }
        let dir = groupRoot.appendingPathComponent("LockApp", isDirectory: true)
        let store = FileRecordStore(directory: dir)
        let now = Date()
        let cal = Calendar.autoupdatingCurrent
        let day = DayKey(now, calendar: cal)

        guard let rawConfig = try? store.loadTodoConfig(),
              let record = (try? store.loadTodoDayRecord(for: day)) ?? .some(TodoDayRecord(day: day)) else {
            return fallback
        }
        let config = rawConfig.pruningExpiredOneOffs(before: day)
        let engine = TodoLockEngine(config: config, calendar: cal)
        return engine.shieldPresentation(record: record, now: now) ?? fallback
    }
}
