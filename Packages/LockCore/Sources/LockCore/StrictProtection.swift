import Foundation

/// AppBlock-style tamper resistance backed by `ManagedSettingsStore`:
/// - `application.denyAppRemoval`
/// - `dateAndTime.requireAutomaticDateAndTime`
public enum StrictProtectionMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case off
    case whileLocked
    case alwaysOn

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "オフ"
        case .whileLocked: return "ロック中のみ"
        case .alwaysOn: return "常時オン"
        }
    }

    public var shortDescription: String {
        switch self {
        case .off:
            return "アプリ削除や時刻変更の制限をかけません。"
        case .whileLocked:
            return "ロック発動中だけアプリ削除と時刻変更を禁止し、解除すると自動で戻ります。"
        case .alwaysOn:
            return "ロック外でも常にアプリ削除と時刻変更を禁止します。オフにするにはロック外で3分待ちが必要です。"
        }
    }
}

public enum StrictProtectionPolicy: Sendable {
    public static let appGroupDefaultsKey = "provelock.strictProtectionMode"
    public static let weakenRequestDefaultsKey = "provelock.strictWeakenRequestedAt"
    public static let weakenTargetDefaultsKey = "provelock.strictWeakenTargetMode"
    public static let alwaysOnWeakenWaitSeconds: TimeInterval = 180

    public enum ChangeDecision: Equatable, Sendable {
        case allowedImmediately
        case blockedWhileLocked
        case requiresWait(seconds: TimeInterval)
    }

    /// Whether `denyAppRemoval` and `requireAutomaticDateAndTime` should be active right now.
    public static func shouldEnforce(mode: StrictProtectionMode, isShieldActive: Bool) -> Bool {
        switch mode {
        case .off:
            return false
        case .whileLocked:
            return isShieldActive
        case .alwaysOn:
            return true
        }
    }

    public static func strengthRank(of mode: StrictProtectionMode) -> Int {
        switch mode {
        case .off: return 0
        case .whileLocked: return 1
        case .alwaysOn: return 2
        }
    }

    public static func isWeakening(from current: StrictProtectionMode, to target: StrictProtectionMode) -> Bool {
        strengthRank(of: target) < strengthRank(of: current)
    }

    /// Determines whether changing from `current` to `target` is allowed right away,
    /// blocked by an active lock, or requires the 3-minute friction wait (for weakening `.alwaysOn`).
    public static func evaluateChange(
        from current: StrictProtectionMode,
        to target: StrictProtectionMode,
        isLocked: Bool,
        allowInstantOverride: Bool = false
    ) -> ChangeDecision {
        guard current != target else { return .allowedImmediately }
        if allowInstantOverride { return .allowedImmediately }

        if isWeakening(from: current, to: target) {
            if isLocked {
                return .blockedWhileLocked
            }
            if current == .alwaysOn {
                return .requiresWait(seconds: alwaysOnWeakenWaitSeconds)
            }
        }
        return .allowedImmediately
    }

    /// Reads the shared mode from App Group UserDefaults (used by both `LockApp` and `LockMonitor`).
    public static func loadMode(from defaults: UserDefaults?) -> StrictProtectionMode {
        guard let raw = defaults?.string(forKey: appGroupDefaultsKey),
              let mode = StrictProtectionMode(rawValue: raw) else {
            return .off
        }
        return mode
    }
}
