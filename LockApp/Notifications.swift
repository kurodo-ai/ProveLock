import Foundation
import LockCore
import UserNotifications

/// Local notifications for the end of a timer, the end of the escape wait,
/// and Part 2 shield-action handoffs (tapping a notification opens the proof sheet directly).
@MainActor
enum Notifications {
    enum ID {
        static let timerEnd = "timer-end"
        static let escapeReady = "escape-ready"
        static let shieldProof = "shield-proof"
    }

    enum UserInfoKey {
        static let route = "lockapp.route"
        static let todoId = "lockapp.todoId"
    }

    enum RouteValue {
        static let home = "home"
        static let proof = "proof"
        static let escape = "escape"
    }

    private static let delegateBridge = NotificationDelegateBridge()
    private static var routeHandler: (@MainActor ([String: String]) -> Void)?
    private static var bufferedUserInfo: [String: String]?

    /// Bumped by every schedule / cancel per ID. A schedule whose turn comes
    /// after a newer schedule or cancel for the same ID does nothing.
    private static var generations: [String: Int] = [:]

    /// The last queued operation per ID. Operations on one ID run strictly in
    /// call order, so an `add` that is still in flight always finishes before
    /// a later cancel's removal (no request is left behind) and before a
    /// later schedule's `add` (an old request never overwrites a new one).
    private static var tails: [String: Task<Void, Never>] = [:]

    /// Installs the `UNUserNotificationCenter` delegate once and delivers any buffered tap payload.
    static func installRouteHandler(_ handler: @escaping @MainActor ([String: String]) -> Void) {
        routeHandler = handler
        UNUserNotificationCenter.current().delegate = delegateBridge
        if let pending = bufferedUserInfo {
            bufferedUserInfo = nil
            handler(pending)
        }
    }

    fileprivate static func dispatchTap(userInfo: [String: String]) {
        if let handler = routeHandler {
            handler(userInfo)
        } else {
            bufferedUserInfo = userInfo
        }
    }

    /// Standard payload used by both main-app notifications and Part 2 `LockShieldAction`.
    static func proofUserInfo(todoId: UUID?) -> [String: String] {
        var dict: [String: String] = [UserInfoKey.route: RouteValue.proof]
        if let todoId {
            dict[UserInfoKey.todoId] = todoId.uuidString
        }
        return dict
    }

    /// Asks for permission the first time only; later calls do nothing.
    static func requestAuthorizationIfNeeded() {
        Task {
            _ = await authorize()
        }
    }

    /// Schedules (or replaces) a one-shot notification at `date`.
    static func scheduleLocal(
        id: String,
        title: String,
        at date: Date,
        userInfo: [String: String] = [:]
    ) {
        let generation = bump(id)
        enqueue(id) {
            guard await authorize(), generations[id] == generation else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.sound = .default
            content.userInfo = userInfo
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, date.timeIntervalSinceNow),
                repeats: false
            )
            let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    /// Removes a notification that has not been shown yet, including one
    /// whose scheduling is still waiting for permission or still being added.
    static func cancel(id: String) {
        bump(id)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        // Again once every earlier operation on this ID has finished, in case
        // an `add` was already under way. A schedule made after this cancel
        // is queued behind this removal, so it is not affected.
        enqueue(id) {
            center.removePendingNotificationRequests(withIdentifiers: [id])
        }
    }

    /// Replaces all pending 5-minute pre-lock warning notifications.
    /// Does not prompt for permission if undecided; only schedules when already authorized.
    static func syncPreLockReminders(_ reminders: [PreLockReminder], enabled: Bool) {
        let id = "prelock-batch"
        let generation = bump(id)
        enqueue(id) {
            let center = UNUserNotificationCenter.current()
            let existing = await center.pendingNotificationRequests()
                .map(\.identifier)
                .filter { $0.hasPrefix(PreLockReminderPlanner.notificationIDPrefix) }
            if !existing.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: existing)
            }
            guard enabled, !reminders.isEmpty, generations[id] == generation else { return }
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional || status == .ephemeral else { return }

            for reminder in reminders {
                let interval = reminder.fireDate.timeIntervalSinceNow
                guard interval >= 5 else { continue }
                let content = UNMutableNotificationContent()
                content.title = reminder.title
                content.body = reminder.body
                content.sound = .default
                content.userInfo = [UserInfoKey.route: RouteValue.home]
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
                let request = UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
                try? await center.add(request)
            }
        }
    }

    private static func enqueue(_ id: String, _ operation: @escaping @MainActor () async -> Void) {
        let previous = tails[id]
        tails[id] = Task {
            await previous?.value
            await operation()
        }
    }

    @discardableResult
    private static func bump(_ id: String) -> Int {
        let next = (generations[id] ?? 0) + 1
        generations[id] = next
        return next
    }

    /// `true` when notifications may be shown. Prompts once if undecided.
    private static func authorize() async -> Bool {
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
    }
}

private final class NotificationDelegateBridge: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        var payload: [String: String] = [:]
        for (key, value) in response.notification.request.content.userInfo {
            if let key = key as? String, let value = value as? String {
                payload[key] = value
            }
        }
        let sendablePayload = payload
        await MainActor.run {
            Notifications.dispatchTap(userInfo: sendablePayload)
        }
    }
}
