import DeviceActivity
import FamilyControls
import Foundation
import LockCore
import ManagedSettings
import WidgetKit

/// Runs in the background whenever a scheduled `DeviceActivitySchedule` starts or ends.
/// Delegates all state evaluation to `TodoLockEngine` so the app and extension never drift.
final class LockMonitorExtension: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        syncShieldFromSharedStore(event: "intervalDidStart", activity: activity.rawValue)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        syncShieldFromSharedStore(event: "intervalDidEnd", activity: activity.rawValue)
    }

    private func syncShieldFromSharedStore(event: String, activity: String) {
        guard let groupRoot = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: AppGroupConfig.identifier
        ) else {
            return
        }

        let dir = groupRoot.appendingPathComponent("LockApp", isDirectory: true)
        let store = FileRecordStore(directory: dir)
        let blocker = ExtensionShieldBlocker(store: store)
        let coordinator = TodoCoordinator(store: store, blocker: blocker)
        let snapshot = try? coordinator.snapshot()

        if let defaults = UserDefaults(suiteName: AppGroupConfig.identifier) {
            defaults.set(event, forKey: "lockmonitor.lastEvent")
            defaults.set(activity, forKey: "lockmonitor.lastActivity")
            defaults.set(Date().timeIntervalSince1970, forKey: "lockmonitor.lastTimestamp")
            defaults.set(Self.describeState(snapshot?.overallState), forKey: "lockmonitor.lastState")
            defaults.set(blocker.lastShieldActive, forKey: "lockmonitor.lastShieldActive")
            defaults.synchronize()
        }

        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func describeState(_ state: LockState?) -> String {
        guard let state else { return "error" }
        switch state {
        case .notScheduled: return "notScheduled"
        case .notYetLocked: return "notYetLocked"
        case .locked: return "locked"
        case .timerRunning: return "timerRunning"
        case .escapeWaiting: return "escapeWaiting"
        case .unlocked: return "unlocked"
        }
    }
}

private final class ExtensionShieldBlocker: Blocker, @unchecked Sendable {
    private let store: SelectionStore
    private(set) var lastShieldActive = false

    init(store: SelectionStore) {
        self.store = store
    }

    func applyShield() throws {
        lastShieldActive = try SharedShieldApplier.apply(using: store)
    }

    func clearShield() {
        SharedShieldApplier.clear()
        lastShieldActive = false
    }

    func scheduleTodos(config: TodoConfig) throws {}
}
