import DeviceActivity
import FamilyControls
import Foundation
import LockCore
import ManagedSettings
import WidgetKit

/// Background `DeviceActivityMonitor` extension (`com.pork.lockapp.monitor`).
/// Evaluates `TodoCoordinator.snapshot()` at every scheduled interval boundary
/// so `LockCore` remains the single source of truth for shield state.
final class LockMonitorExtension: DeviceActivityMonitor {
    private static let appGroupID = "group.com.pork.lockapp"

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        syncShieldState(event: "intervalDidStart", activity: activity.rawValue)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        syncShieldState(event: "intervalDidEnd", activity: activity.rawValue)
    }

    private func syncShieldState(event: String, activity: String) {
        guard let groupRoot = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Self.appGroupID
        ) else {
            return
        }
        let dir = groupRoot.appendingPathComponent("LockApp", isDirectory: true)
        let store = FileRecordStore(directory: dir)
        let blocker = ExtensionShieldBlocker(store: store)
        let coordinator = TodoCoordinator(store: store, blocker: blocker)
        let snapshot = try? coordinator.snapshot()

        if let defaults = UserDefaults(suiteName: Self.appGroupID) {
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
        let managed = ManagedSettingsStore()
        var hasShieldTarget = false
        if let data = try store.loadSelectionData(),
           let selection = try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: data) {
            managed.shield.applications = selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
            managed.shield.applicationCategories = selection.categoryTokens.isEmpty
                ? nil
                : .specific(selection.categoryTokens)
            managed.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
            hasShieldTarget = !selection.applicationTokens.isEmpty
                || !selection.categoryTokens.isEmpty
                || !selection.webDomainTokens.isEmpty
        }
        lastShieldActive = hasShieldTarget
        applyStrictProtection(to: managed, isShieldActive: hasShieldTarget)
    }

    func clearShield() {
        let managed = ManagedSettingsStore()
        managed.shield.applications = nil
        managed.shield.applicationCategories = nil
        managed.shield.webDomains = nil
        lastShieldActive = false
        applyStrictProtection(to: managed, isShieldActive: false)
    }

    private func applyStrictProtection(to managed: ManagedSettingsStore, isShieldActive: Bool) {
        let mode = StrictProtectionPolicy.loadMode(from: UserDefaults(suiteName: "group.com.pork.lockapp"))
        let enforce = StrictProtectionPolicy.shouldEnforce(mode: mode, isShieldActive: isShieldActive)
        managed.application.denyAppRemoval = enforce ? true : nil
        managed.dateAndTime.requireAutomaticDateAndTime = enforce ? true : nil
    }

    func scheduleDaily(rule: LockRule) throws {}
    func scheduleTodos(config: TodoConfig) throws {}
}
