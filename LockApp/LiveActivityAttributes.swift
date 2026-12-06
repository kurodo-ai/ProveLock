import ActivityKit
import Foundation

/// Shared ActivityKit schema between `LockApp` and `LockWidget` (`com.pork.lockapp.widget`).
/// Uses native `startedAt...endsAt` intervals so SpringBoard renders 1Hz countdowns
/// on the Lock Screen and Dynamic Island with zero app CPU wakeups.
struct ProveLockActivityAttributes: ActivityAttributes {
    enum Kind: String, Codable, Hashable, Sendable {
        case timer
        case plainBlock
        case escapeWaiting

        var badgeTitle: String {
            switch self {
            case .timer: return "タイマー証明"
            case .plainBlock: return "集中ブロック"
            case .escapeWaiting: return "3分待機中"
            }
        }

        var symbolName: String {
            switch self {
            case .timer: return "timer"
            case .plainBlock: return "lock.fill"
            case .escapeWaiting: return "hourglass"
            }
        }
    }

    struct ContentState: Codable, Hashable, Sendable {
        var kind: Kind
        var title: String
        var startedAt: Date
        var endsAt: Date
        var completedCount: Int
        var totalCount: Int
        var themeID: String

        var timerRange: ClosedRange<Date> {
            let safeEnd = max(startedAt.addingTimeInterval(1), endsAt)
            return startedAt...safeEnd
        }
    }

    /// Optional UUID string of the active To-Do for direct proof deep-linking.
    var todoId: String?

    private static let homeURL = URL(string: "lockapp://home")!
    private static let escapeURL = URL(string: "lockapp://escape")!

    var deepLinkURL: URL {
        deepLinkURL(for: .timer)
    }

    func deepLinkURL(for kind: Kind) -> URL {
        switch kind {
        case .escapeWaiting:
            if let todoId, !todoId.isEmpty,
               let url = URL(string: "lockapp://escape?todoId=\(todoId)") {
                return url
            }
            return Self.escapeURL
        case .timer:
            if let todoId, !todoId.isEmpty,
               let url = URL(string: "lockapp://proof?todoId=\(todoId)") {
                return url
            }
            return Self.homeURL
        case .plainBlock:
            return Self.homeURL
        }
    }
}
