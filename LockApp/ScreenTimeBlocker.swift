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
final class ScreenTimeBlocker: Blocker, @unchecked Sendable {
    private let store: SelectionStore
    static let appGroupID = AppGroupConfig.identifier

    init(store: SelectionStore) {
        self.store = store
    }

    func applyShield() throws {
        _ = try SharedShieldApplier.apply(using: store)
    }

    func clearShield() {
        SharedShieldApplier.clear()
    }

    /// Dedicated serial background queue for synchronous `DeviceActivityCenter` XPC calls
    /// so switching lock modes or editing rules can never stall or deadlock the main thread.
    private static let monitoringQueue = DispatchQueue(
        label: "com.provelock.device-activity-sync",
        qos: .userInitiated
    )
    private static let pendingSlotsLock = NSLock()
    private static var pendingSlots: [DeviceActivitySlot]?
    private static var isMonitoringSyncScheduled = false

    func scheduleTodos(config: TodoConfig) throws {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !targetEnvironment(simulator)
        let slots = DeviceActivityPlanner.plan(for: config)
        let shouldDispatch: Bool = Self.pendingSlotsLock.withLock {
            Self.pendingSlots = slots
            if Self.isMonitoringSyncScheduled {
                return false
            }
            Self.isMonitoringSyncScheduled = true
            return true
        }
        guard shouldDispatch else { return }

        Self.monitoringQueue.async {
            while true {
                let nextSlots: [DeviceActivitySlot]? = Self.pendingSlotsLock.withLock {
                    let batch = Self.pendingSlots
                    Self.pendingSlots = nil
                    if batch == nil {
                        Self.isMonitoringSyncScheduled = false
                    }
                    return batch
                }
                guard let nextSlots else { break }
                if nextSlots.isEmpty {
                    Self.clearScheduledMonitoring()
                } else {
                    Self.syncMonitoring(slots: nextSlots)
                }
            }
        }
        #endif
    }

    #if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity) && !targetEnvironment(simulator)
    private static func clearScheduledMonitoring() {
        let center = DeviceActivityCenter()
        let ours = center.activities.filter { $0.rawValue.hasPrefix("lock.") }
        if !ours.isEmpty {
            center.stopMonitoring(ours)
        }
    }

    private static func syncMonitoring(slots: [DeviceActivitySlot]) {
        let center = DeviceActivityCenter()
        let desiredNames = Set(slots.map { DeviceActivityName($0.id) })
        let obsolete = center.activities.filter {
            $0.rawValue.hasPrefix("lock.") && !desiredNames.contains($0)
        }
        if !obsolete.isEmpty {
            center.stopMonitoring(obsolete)
        }

        for slot in slots {
            // Apple's DeviceActivitySchedule requires intervals >= 15m; late-night <15m windows
            // wrap past midnight (e.g. 23:50 -> 00:05) so LockMonitor always wakes to clear.
            let bounds = DeviceActivityPlanner.monitoringBounds(for: slot)
            let name = DeviceActivityName(slot.id)
            let schedule = DeviceActivitySchedule(
                intervalStart: DateComponents(hour: bounds.start.hour, minute: bounds.start.minute),
                intervalEnd: DateComponents(hour: bounds.end.hour, minute: bounds.end.minute),
                repeats: true
            )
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
