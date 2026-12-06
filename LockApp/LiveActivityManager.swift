import ActivityKit
import Foundation
import LockCore
import WidgetKit

/// Coordinates ActivityKit Live Activities and WidgetKit timeline reloads for `LockApp`.
/// Deduplicates updates so repeated `refresh()` calls never spam SpringBoard IPC.
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    private struct DesiredActivity: Equatable {
        let todoId: String?
        let state: ProveLockActivityAttributes.ContentState
    }

    private var lastDesired: DesiredActivity?
    private var lastWidgetReloadSignature: String?

    private init() {}

    /// Synchronizes the active Live Activity (timer proof, plain focus block, or 3-minute escape wait)
    /// with the latest `TodoDaySnapshot`.
    func syncLiveActivity(
        snapshot: TodoDaySnapshot,
        themeID: String,
        escapeWaitDuration: TimeInterval,
        now: Date = Date()
    ) {
        let desired = Self.resolveDesiredActivity(
            snapshot: snapshot,
            themeID: themeID,
            escapeWaitDuration: escapeWaitDuration,
            now: now
        )

        guard desired != lastDesired || (desired != nil && Activity<ProveLockActivityAttributes>.activities.isEmpty) else {
            return
        }
        lastDesired = desired

        Task { @MainActor in
            await apply(desired: desired)
        }
    }

    /// Reloads WidgetKit timelines only when the visible summary signature has changed (or `force == true`).
    func reloadWidgetsIfNeeded(signature: String, force: Bool = false) {
        guard force || signature != lastWidgetReloadSignature else { return }
        lastWidgetReloadSignature = signature
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Resolution

    private static func resolveDesiredActivity(
        snapshot: TodoDaySnapshot,
        themeID: String,
        escapeWaitDuration: TimeInterval,
        now: Date
    ) -> DesiredActivity? {
        let calendar = Calendar.autoupdatingCurrent
        let waitSeconds = max(1, escapeWaitDuration)
        let achievedCount = snapshot.achievedCount

        // 1. Priority: 3-minute escape waiting (day-level in allDaily, item-level in perTodo)
        if snapshot.mode == .allDaily, case let .escapeWaiting(until) = snapshot.overallState, until > now {
            let startedAt = min(now, until.addingTimeInterval(-waitSeconds))
            return DesiredActivity(
                todoId: nil,
                state: ProveLockActivityAttributes.ContentState(
                    kind: .escapeWaiting,
                    title: "今日のすべてのTo-Do",
                    startedAt: startedAt,
                    endsAt: until,
                    completedCount: achievedCount,
                    totalCount: snapshot.totalCount,
                    themeID: themeID
                )
            )
        }

        if let escItem = snapshot.items.first(where: {
            if case let .escapeWaiting(until) = $0.state { return until > now }
            return false
        }), case let .escapeWaiting(until) = escItem.state {
            let startedAt = min(now, until.addingTimeInterval(-waitSeconds))
            return DesiredActivity(
                todoId: escItem.id.uuidString,
                state: ProveLockActivityAttributes.ContentState(
                    kind: .escapeWaiting,
                    title: escItem.item.title,
                    startedAt: startedAt,
                    endsAt: until,
                    completedCount: achievedCount,
                    totalCount: snapshot.totalCount,
                    themeID: themeID
                )
            )
        }

        if case let .escapeWaiting(until) = snapshot.overallState, until > now {
            let startedAt = min(now, until.addingTimeInterval(-waitSeconds))
            return DesiredActivity(
                todoId: nil,
                state: ProveLockActivityAttributes.ContentState(
                    kind: .escapeWaiting,
                    title: "今日のすべてのTo-Do",
                    startedAt: startedAt,
                    endsAt: until,
                    completedCount: achievedCount,
                    totalCount: snapshot.totalCount,
                    themeID: themeID
                )
            )
        }

        // 2. Priority: Running timer proof
        if let timerItem = snapshot.items.first(where: {
            if case let .timerRunning(endsAt) = $0.state { return endsAt > now }
            return false
        }), case let .timerRunning(endsAt) = timerItem.state {
            let plannedSeconds: TimeInterval = {
                if case let .timer(minutes) = timerItem.item.proof {
                    return max(60, Double(minutes) * 60)
                }
                return 900
            }()
            let startedAt = min(now, endsAt.addingTimeInterval(-plannedSeconds))
            return DesiredActivity(
                todoId: timerItem.id.uuidString,
                state: ProveLockActivityAttributes.ContentState(
                    kind: .timer,
                    title: timerItem.item.title,
                    startedAt: startedAt,
                    endsAt: endsAt,
                    completedCount: achievedCount,
                    totalCount: snapshot.totalCount,
                    themeID: themeID
                )
            )
        }

        // 3. Priority: Active plain focus block (timed block without proof)
        if let plainItem = snapshot.items.first(where: {
            if case let .plainActive(until) = $0.state { return until > now }
            return false
        }), case let .plainActive(until) = plainItem.state {
            let startComps = calendar.dateComponents([.year, .month, .day], from: now)
            var fullComps = startComps
            fullComps.hour = plainItem.item.startTime.hour
            fullComps.minute = plainItem.item.startTime.minute
            fullComps.second = 0
            let scheduledStart = calendar.date(from: fullComps) ?? now
            let startedAt = min(now, scheduledStart)
            return DesiredActivity(
                todoId: nil,
                state: ProveLockActivityAttributes.ContentState(
                    kind: .plainBlock,
                    title: plainItem.item.title,
                    startedAt: startedAt,
                    endsAt: until,
                    completedCount: achievedCount,
                    totalCount: snapshot.totalCount,
                    themeID: themeID
                )
            )
        }

        return nil
    }

    // MARK: - ActivityKit Execution

    private func apply(desired: DesiredActivity?) async {
        let existing = Activity<ProveLockActivityAttributes>.activities

        guard let desired else {
            for activity in existing {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            return
        }

        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            return
        }

        let content = ActivityContent(state: desired.state, staleDate: desired.state.endsAt)

        // Reuse existing activity if its deep-link target matches; end any stale duplicates.
        if let match = existing.first(where: { $0.attributes.todoId == desired.todoId }) {
            for other in existing where other.id != match.id {
                await other.end(nil, dismissalPolicy: .immediate)
            }
            await match.update(content)
            return
        }

        // Target changed (e.g. switched from timer to escape wait): end old activities first.
        for activity in existing {
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        let attributes = ProveLockActivityAttributes(todoId: desired.todoId)
        _ = try? Activity<ProveLockActivityAttributes>.request(
            attributes: attributes,
            content: content,
            pushType: nil
        )
    }
}
