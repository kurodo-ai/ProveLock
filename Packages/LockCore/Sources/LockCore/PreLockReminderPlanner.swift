import Foundation

/// A scheduled local notification reminding the user 5 minutes before a lock window starts.
public struct PreLockReminder: Equatable, Sendable {
    public let id: String
    public let fireDate: Date
    public let title: String
    public let body: String

    public init(id: String, fireDate: Date, title: String, body: String) {
        self.id = id
        self.fireDate = fireDate
        self.title = title
        self.body = body
    }
}

/// Computes upcoming 5-minute pre-lock warning notifications from `TodoConfig`.
public enum PreLockReminderPlanner: Sendable {
    public static let leadMinutes = 5
    public static let notificationIDPrefix = "prelock-"

    public static func plan(
        config: TodoConfig,
        now: Date,
        completedTodayIds: Set<UUID> = [],
        calendar: Calendar = .autoupdatingCurrent,
        limit: Int = 12
    ) -> [PreLockReminder] {
        guard limit > 0 else { return [] }
        let engine = TodoLockEngine(config: config, calendar: calendar)
        let todayKey = DayKey(now, calendar: calendar)

        var reminders: [PreLockReminder] = []
        var seenKeys: Set<String> = []

        // Plan across today and tomorrow so evening/morning transitions always have warnings queued.
        for dayOffset in 0...1 {
            guard let targetDate = calendar.date(byAdding: .day, value: dayOffset, to: now) else { continue }
            let dayKey = DayKey(targetDate, calendar: calendar)
            let items = engine.todayItems(on: targetDate).filter { item in
                !(dayKey == todayKey && completedTodayIds.contains(item.id))
            }
            guard !items.isEmpty else { continue }

            let startOfDay = calendar.startOfDay(for: targetDate)

            func addReminder(at start: TimeOfDay, title: String, body: String) {
                guard let startDate = calendar.date(
                    bySettingHour: start.hour,
                    minute: start.minute,
                    second: 0,
                    of: startOfDay
                ) else { return }
                let fireDate = startDate.addingTimeInterval(-Double(leadMinutes * 60))
                guard fireDate > now else { return }

                let dedupeKey = "\(dayKey.value)-\(start.hour)-\(start.minute)"
                guard seenKeys.insert(dedupeKey).inserted else { return }
                reminders.append(
                    PreLockReminder(
                        id: "\(notificationIDPrefix)\(dedupeKey)",
                        fireDate: fireDate,
                        title: title,
                        body: body
                    )
                )
            }

            switch config.mode {
            case .allDaily:
                let proofItems = items.filter {
                    if case .plain = $0.proof { return false }
                    return true
                }
                let plainItems = items.filter {
                    if case .plain = $0.proof { return true }
                    return false
                }

                if !proofItems.isEmpty {
                    let subtitle = proofItems.count == 1
                        ? "「\(proofItems[0].title)」のロックが始まります。"
                        : "今日の予定（\(proofItems.count)件）のロックが始まります。"
                    addReminder(
                        at: config.dailyStartTime,
                        title: "あと\(leadMinutes)分でロックが始まります",
                        body: subtitle
                    )
                }
                for item in plainItems {
                    addReminder(
                        at: item.startTime,
                        title: "あと\(leadMinutes)分で時間ロックが始まります",
                        body: "「\(item.title)」の時間ロックが始まります。"
                    )
                }

            case .perTodo:
                // Group items starting at the same minute into one clean notification.
                let grouped = Dictionary(grouping: items) { $0.startTime }
                let sortedTimes = grouped.keys.sorted {
                    ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute)
                }
                for time in sortedTimes {
                    guard let group = grouped[time], !group.isEmpty else { continue }
                    let body: String
                    if group.count == 1 {
                        body = "「\(group[0].title)」のロックが始まります。"
                    } else {
                        body = "「\(group[0].title)」ほか\(group.count - 1)件のロックが始まります。"
                    }
                    addReminder(
                        at: time,
                        title: "あと\(leadMinutes)分でロックが始まります",
                        body: body
                    )
                }
            }
        }

        return reminders
            .sorted { $0.fireDate < $1.fireDate }
            .prefix(limit)
            .map { $0 }
    }
}
