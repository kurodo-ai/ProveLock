import Foundation

/// The OS-level app blocking behind a seam: `NoopBlocker` before Apple
/// Developer Program enrollment (Part 1), `ScreenTimeBlocker` after (Part 2).
public protocol Blocker: Sendable {
    func applyShield() throws
    func clearShield()
    func scheduleDaily(rule: LockRule) throws
    func scheduleTodos(config: TodoConfig) throws
}

public struct NoopBlocker: Blocker {
    public init() {}
    public func applyShield() throws {}
    public func clearShield() {}
    public func scheduleDaily(rule: LockRule) throws {}
}

public extension Blocker {
    func scheduleTodos(config: TodoConfig) throws {}
}
