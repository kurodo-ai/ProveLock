import Foundation
import LockCore

#if canImport(FamilyControls) && canImport(ManagedSettings)
import FamilyControls
import ManagedSettings
#endif

/// Single source of truth for applying/clearing ManagedSettings shields and Strict Protection
/// across both `LockApp` (`ScreenTimeBlocker`) and `LockMonitor` (`ExtensionShieldBlocker`).
enum SharedShieldApplier {
    @discardableResult
    static func apply(using store: SelectionStore) throws -> Bool {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && !targetEnvironment(simulator)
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
        applyStrictProtection(to: managed, isShieldActive: hasShieldTarget)
        return hasShieldTarget
        #else
        return false
        #endif
    }

    static func clear() {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && !targetEnvironment(simulator)
        let managed = ManagedSettingsStore()
        managed.shield.applications = nil
        managed.shield.applicationCategories = nil
        managed.shield.webDomains = nil
        applyStrictProtection(to: managed, isShieldActive: false)
        #endif
    }

    static func syncStrictProtection(isShieldActive: Bool) {
        #if canImport(FamilyControls) && canImport(ManagedSettings) && !targetEnvironment(simulator)
        applyStrictProtection(isShieldActive: isShieldActive)
        #endif
    }

    #if canImport(FamilyControls) && canImport(ManagedSettings) && !targetEnvironment(simulator)
    static func applyStrictProtection(to managed: ManagedSettingsStore = ManagedSettingsStore(), isShieldActive: Bool) {
        let mode = StrictProtectionPolicy.loadMode(from: UserDefaults(suiteName: AppGroupConfig.identifier))
        let enforce = StrictProtectionPolicy.shouldEnforce(mode: mode, isShieldActive: isShieldActive)
        managed.application.denyAppRemoval = enforce ? true : nil
        managed.dateAndTime.requireAutomaticDateAndTime = enforce ? true : nil
    }
    #endif
}
