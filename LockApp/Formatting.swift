import Foundation
import LockCore

/// Japanese display strings for times, days and rule settings.
enum Fmt {
    private static let japanese = Locale(identifier: "ja_JP")

    private static func formatter(_ format: String, locale: Locale = japanese) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = format
        return formatter
    }

    private static let timeFormatter = formatter("H:mm")
    private static let dayFormatter = formatter("M月d日(E)")
    private static let dayKeyParser = formatter("yyyy-MM-dd", locale: Locale(identifier: "en_US_POSIX"))

    /// "7:05"
    static func time(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    /// "7:05"
    static func time(_ time: TimeOfDay) -> String {
        String(format: "%d:%02d", time.hour, time.minute)
    }

    /// "07:05" (zero-padded for fixed-column vernier alignment)
    static func paddedTime(_ time: TimeOfDay) -> String {
        String(format: "%02d:%02d", time.hour, time.minute)
    }

    /// "11月23日(月)"
    static func day(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    /// "11月23日(月)" for a stored "YYYY-MM-DD" key.
    static func day(_ key: DayKey) -> String {
        guard let date = dayKeyParser.date(from: key.value) else { return key.value }
        return day(date)
    }

    /// "2:59" or "1:02:03" (rounded up so it reaches 0:00 exactly at the end).
    static func countdown(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// "あと1時間12分" / "あと5分" / "まもなく"
    static func roughRemaining(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.up))
        guard minutes > 1 else { return "まもなく" }
        if minutes < 60 { return "あと\(minutes)分" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "あと\(hours)時間" : "あと\(hours)時間\(rest)分"
    }

    // MARK: - Rule wording

    static let weekdayOrder: [Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]

    static func symbol(_ weekday: Weekday) -> String {
        switch weekday {
        case .sunday: return "日"
        case .monday: return "月"
        case .tuesday: return "火"
        case .wednesday: return "水"
        case .thursday: return "木"
        case .friday: return "金"
        case .saturday: return "土"
        }
    }

    /// "毎日" / "平日" / "土・日" / "月・水・金"
    static func weekdays(_ set: Set<Weekday>) -> String {
        if set.count == 7 { return "毎日" }
        if set.isEmpty { return "なし" }
        if set == [.monday, .tuesday, .wednesday, .thursday, .friday] { return "平日" }
        if set == [.saturday, .sunday] { return "土・日" }
        return weekdayOrder.filter(set.contains).map(symbol).joined(separator: "・")
    }

    static func proof(_ proof: ProofKind) -> String {
        switch proof {
        case .photo: return "写真で証明"
        case let .timer(minutes): return "タイマー \(minutes)分"
        case let .plain(until): return "普通のブロック（\(time(until))まで）"
        }
    }

    static func unlock(_ unlock: UnlockDuration) -> String {
        switch unlock {
        case .untilEndOfDay: return "その日の終わりまで"
        case let .minutes(minutes): return "\(minutes)分間"
        }
    }

    static func method(_ method: UnlockMethod) -> String {
        switch method {
        case .timer: return "タイマー"
        case .photo: return "写真"
        case .escape: return "今日はやめる"
        }
    }

    static func schedule(_ schedule: TodoSchedule, today: DayKey) -> String {
        switch schedule {
        case let .recurring(weekdays):
            return self.weekdays(weekdays)
        case let .oneOff(day):
            return day == today ? "今日だけ" : "\(self.day(day))のみ"
        }
    }

    static func lockMode(_ mode: LockMode) -> String {
        switch mode {
        case .allDaily: return "一括クリア"
        case .perTodo: return "時間帯別ロック"
        }
    }
}
