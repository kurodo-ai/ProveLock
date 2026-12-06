import Foundation

/// OS-level app blocking seam (`ScreenTimeBlocker` in production, `NoopBlocker` in tests/queries).
public protocol Blocker: Sendable {
    func applyShield() throws
    func clearShield()
    func scheduleTodos(config: TodoConfig) throws
}

public struct NoopBlocker: Blocker {
    public init() {}
    public func applyShield() throws {}
    public func clearShield() {}
    public func scheduleTodos(config: TodoConfig) throws {}
}
