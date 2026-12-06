import Foundation
import LockCore

#if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !targetEnvironment(simulator)
import DeviceActivity
import FamilyControls
import ManagedSettings
#endif

enum ScreenTimeAuthorizationState: Equatable, Sendable {
    case notDetermined
    case approved
    case denied
    case unavailable

    var badgeText: String {
        switch self {
        case .notDetermined: return "未設定"
        case .approved: return "許可済み"
        case .denied: return "拒否されています"
        case .unavailable: return "シミュレーター / 未対応"
        }
    }
}

struct ScreenTimeSelectionSummary: Equatable, Sendable {
    let applicationCount: Int
    let categoryCount: Int
    let webDomainCount: Int

    static let empty = ScreenTimeSelectionSummary(applicationCount: 0, categoryCount: 0, webDomainCount: 0)

    var totalSelectedGroups: Int {
        applicationCount + categoryCount + webDomainCount
    }

    var isEmpty: Bool {
        totalSelectedGroups == 0
    }

    var shortLabel: String {
        if isEmpty { return "未選択" }
        var parts: [String] = []
        if applicationCount > 0 { parts.append("アプリ \(applicationCount)") }
        if categoryCount > 0 { parts.append("カテゴリ \(categoryCount)") }
        if webDomainCount > 0 { parts.append("Web \(webDomainCount)") }
        return parts.joined(separator: " · ")
    }
}

/// Real Screen Time `Blocker` implementation backed by `FamilyControls`,
/// `ManagedSettings`, and `DeviceActivity`.
/// Safe to compile during Part 1; only wired into `AppModel.live()` once
/// `Config.isPart2ScreenTimeEnabled == true` with valid paid entitlements.
final class ScreenTimeBlocker: Blocker, @unchecked Sendable {
    private let store: SelectionStore
    static let appGroupID = "group.com.pork.lockapp"

    init(store: SelectionStore) {
        self.store = store
    }

    func applyShield() throws {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !targetEnvironment(simulator)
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
        Self.applyStrictProtection(to: managed, isShieldActive: hasShieldTarget)
        #endif
    }

    func clearShield() {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !targetEnvironment(simulator)
        let managed = ManagedSettingsStore()
        managed.shield.applications = nil
        managed.shield.applicationCategories = nil
        managed.shield.webDomains = nil
        Self.applyStrictProtection(to: managed, isShieldActive: false)
        #endif
    }

    /// Re-applies `denyAppRemoval` and `requireAutomaticDateAndTime` immediately after the user changes
    /// Strict Protection settings without disturbing active app shields.
    static func syncStrictProtection(isShieldActive: Bool) {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !targetEnvironment(simulator)
        let managed = ManagedSettingsStore()
        applyStrictProtection(to: managed, isShieldActive: isShieldActive)
        #endif
    }

    #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !targetEnvironment(simulator)
    private static func applyStrictProtection(to managed: ManagedSettingsStore, isShieldActive: Bool) {
        let mode = StrictProtectionPolicy.loadMode(from: UserDefaults(suiteName: appGroupID))
        let enforce = StrictProtectionPolicy.shouldEnforce(mode: mode, isShieldActive: isShieldActive)
        managed.application.denyAppRemoval = enforce ? true : nil
        managed.dateAndTime.requireAutomaticDateAndTime = enforce ? true : nil
    }
    #endif

    func scheduleDaily(rule: LockRule) throws {
        // Legacy v0.1 single-rule hook; multi-To-Do apps use `scheduleTodos(config:)`.
        #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !targetEnvironment(simulator)
        guard !rule.weekdays.isEmpty else {
            clearScheduledMonitoring()
            return
        }
        let slot = DeviceActivitySlot(
            id: "lock.legacy.daily",
            start: rule.startTime,
            end: DeviceActivityPlanner.endOfDay
        )
        try syncMonitoring(slots: [slot])
        #endif
    }

    func scheduleTodos(config: TodoConfig) throws {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !targetEnvironment(simulator)
        let slots = DeviceActivityPlanner.plan(for: config)
        try syncMonitoring(slots: slots)
        #endif
    }

    #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !targetEnvironment(simulator)
    private func clearScheduledMonitoring() {
        let center = DeviceActivityCenter()
        let ours = center.activities.filter { $0.rawValue.hasPrefix("lock.") }
        if !ours.isEmpty {
            center.stopMonitoring(ours)
        }
    }

    private func syncMonitoring(slots: [DeviceActivitySlot]) throws {
        let center = DeviceActivityCenter()
        let desiredNames = Set(slots.map { DeviceActivityName($0.id) })
        let obsolete = center.activities.filter {
            $0.rawValue.hasPrefix("lock.") && !desiredNames.contains($0)
        }
        if !obsolete.isEmpty {
            center.stopMonitoring(obsolete)
        }

        for slot in slots {
            // Apple's DeviceActivitySchedule rejects intervals shorter than 15 minutes (`intervalTooShort`).
            // Keep `start` exact so `intervalDidStart` wakes LockMonitor on time, and ensure at least 15m span.
            let startMinutes = slot.start.hour * 60 + slot.start.minute
            let endMinutes = slot.end.hour * 60 + slot.end.minute
            let safeEndMinutes = min(23 * 60 + 59, max(endMinutes, startMinutes + 15))
            guard safeEndMinutes - startMinutes >= 15 else {
                // Late-night <15m window (e.g. 23:46-23:59): foreground applyShield() handles immediate lock
                continue
            }

            let name = DeviceActivityName(slot.id)
            let schedule = DeviceActivitySchedule(
                intervalStart: DateComponents(hour: slot.start.hour, minute: slot.start.minute),
                intervalEnd: DateComponents(hour: safeEndMinutes / 60, minute: safeEndMinutes % 60),
                repeats: true
            )
            // Isolate per-slot errors so a single edge-case schedule never blocks adding/updating To-Dos
            try? center.startMonitoring(name, during: schedule)
        }
    }
    #endif

    // MARK: - Authorization & Selection Helpers

    @MainActor
    static func currentAuthorizationState() -> ScreenTimeAuthorizationState {
        #if canImport(FamilyControls) && !targetEnvironment(simulator)
        switch AuthorizationCenter.shared.authorizationStatus {
        case .approved: return .approved
        case .denied: return .denied
        case .notDetermined: return .notDetermined
        default: return .notDetermined
        }
        #else
        return .unavailable
        #endif
    }

    @MainActor
    static func requestIndividualAuthorization() async throws -> ScreenTimeAuthorizationState {
        #if canImport(FamilyControls) && !targetEnvironment(simulator)
        try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
        return currentAuthorizationState()
        #else
        return .unavailable
        #endif
    }

    static func selectionSummary(from store: SelectionStore) -> ScreenTimeSelectionSummary {
        #if canImport(FamilyControls) && !targetEnvironment(simulator)
        guard let data = try? store.loadSelectionData(),
              let selection = try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: data) else {
            return .empty
        }
        return ScreenTimeSelectionSummary(
            applicationCount: selection.applicationTokens.count,
            categoryCount: selection.categoryTokens.count,
            webDomainCount: selection.webDomainTokens.count
        )
        #else
        return .empty
        #endif
    }
}
