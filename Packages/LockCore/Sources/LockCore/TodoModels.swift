import Foundation

public enum LockMode: String, Codable, CaseIterable, Equatable, Sendable {
    /// モードA: 1日の開始時刻（dailyStartTime）にロックし、その日の全To-Do完了までロック
    case allDaily
    /// モードB: 各To-Doの開始時刻ごとにロックし、そのTo-Doを証明すると次まで解除
    case perTodo
}

public enum TodoSchedule: Codable, Equatable, Sendable {
    case recurring(weekdays: Set<Weekday>)
    case oneOff(day: DayKey)

    public func isActive(on date: Date, calendar: Calendar) -> Bool {
        switch self {
        case let .recurring(weekdays):
            let raw = calendar.component(.weekday, from: date)
            guard let weekday = Weekday(rawValue: raw) else { return false }
            return weekdays.contains(weekday)
        case let .oneOff(day):
            return DayKey(date, calendar: calendar) == day
        }
    }
}

public struct TodoItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var schedule: TodoSchedule
    /// モードBでのロック開始時刻、および1日の表示ソートキー
    public var startTime: TimeOfDay
    public var proof: ProofKind
    /// Optional visual evidence description for `.photo` proof (e.g. "開いたノートとペン").
    public var photoHint: String?
    public var unlock: UnlockDuration
    public var isEnabled: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        schedule: TodoSchedule,
        startTime: TimeOfDay,
        proof: ProofKind,
        photoHint: String? = nil,
        unlock: UnlockDuration = .untilEndOfDay,
        isEnabled: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.schedule = schedule
        self.startTime = startTime
        self.proof = proof
        self.photoHint = photoHint
        self.unlock = unlock
        self.isEnabled = isEnabled
        self.createdAt = createdAt
    }

    public var trimmedPhotoHint: String? {
        guard let raw = photoHint?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return raw
    }

    /// Subject string sent to the AI vision judge, combining title and optional `photoHint`.
    public var aiJudgePromptSubject: String {
        if let hint = trimmedPhotoHint {
            return "\(title)（写真に写すもの: \(hint)）"
        }
        return title
    }
}

/// Pure heuristic identifying vague/placeholder To-Do titles where an AI vision judge
/// benefits from an explicit `photoHint` describing what should appear in the photo.
public enum PhotoTitleClarity {
    private static let vagueTerms: Set<String> = [
        "てきとう", "適当", "てすと", "テスト", "test", "testing",
        "todo", "to-do", "task", "タスク", "たすく",
        "やること", "やる事", "予定", "よてい", "習慣", "しゅうかん",
        "ルーティン", "ルーチン", "るーてぃん", "るーちん", "routine",
        "朝活", "夜活", "朝の習慣", "夜の習慣", "朝ルーティン", "夜ルーティン",
        "集中", "しゅうちゅう", "作業", "さぎょう", "work",
        "ブロック", "ロック", "lock", "block",
        "目標", "もくひょう", "課題", "かだい", "ミッション",
        "がんばる", "頑張る", "やる", "あれ", "それ", "なんか", "なにか", "何か",
        "メモ", "めも", "仮", "かり", "未定", "みてい", "無題", "タイトル",
        "asdf", "qwerty", "qwer", "zxcv", "abcd", "abc", "xyz", "hoge", "fuga", "foo", "bar",
    ]

    private static let concreteShortLatin: Set<String> = [
        "gym", "run", "jog", "box", "art", "sql", "ios", "mac", "app", "web", "toe",
    ]

    public static func needsPhotoHint(title: String, photoHint: String?) -> Bool {
        if let hint = photoHint?.trimmingCharacters(in: .whitespacesAndNewlines), !hint.isEmpty {
            return false
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        // Strip common time/count suffixes and punctuation so "タスク1" / "作業 30分" normalize cleanly.
        var normalized = trimmed.lowercased()
        let patterns = [
            #"\d+\s*(分|時間|秒|回|ページ|頁|問|個|km|m|min|mins|h|hr|hrs)"#,
            #"[0-9０-９]+"#,
            #"[\s　・/\-_:：#＃!！?？。、,.~〜()（）「」『』\[\]【】]+"#,
        ]
        for pattern in patterns {
            normalized = normalized.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }

        if normalized.count <= 1 {
            return true
        }
        if Set(normalized).count == 1 {
            return true
        }
        if vagueTerms.contains(normalized) {
            return true
        }

        // Check multi-token Japanese/English phrases composed solely of generic modifiers + vague terms
        let strippedTokens = trimmed
            .lowercased()
            .replacingOccurrences(of: #"\d+\s*(分|時間|秒|回|ページ|頁|問|個|min|h)"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"[0-9０-９・/\-_:：#＃!！?？。、,.~〜()（）「」『』\[\]【】]+"#, with: " ", options: .regularExpression)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        let fillerModifiers: Set<String> = ["朝", "昼", "夜", "今日", "毎日", "平日", "休日", "の", "を", "する"]
        if !strippedTokens.isEmpty,
           strippedTokens.allSatisfy({ vagueTerms.contains($0) || fillerModifiers.contains($0) || Set($0).count == 1 }) {
            return true
        }

        // Pure ASCII short gibberish (<= 3 letters, not a known concrete short word)
        if normalized.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.letters.contains($0) }) {
            if normalized.count <= 3 && !concreteShortLatin.contains(normalized) {
                return true
            }
        }

        return false
    }
}

public struct TodoConfig: Codable, Equatable, Sendable {
    public var mode: LockMode
    public var dailyStartTime: TimeOfDay
    public var dailyUnlock: UnlockDuration
    public var items: [TodoItem]

    public init(
        mode: LockMode = .perTodo,
        dailyStartTime: TimeOfDay = TimeOfDay(hour: 7, minute: 0),
        dailyUnlock: UnlockDuration = .untilEndOfDay,
        items: [TodoItem] = []
    ) {
        self.mode = mode
        self.dailyStartTime = dailyStartTime
        self.dailyUnlock = dailyUnlock
        self.items = items
    }
}

public struct TodoItemProgress: Codable, Equatable, Sendable {
    public var todoId: UUID
    public var firstActionAt: Date?
    public var completedAt: Date?
    public var completionMethod: UnlockMethod?
    public var timerEndsAt: Date?
    public var pausedTimerRemaining: TimeInterval?
    public var escapeAvailableAt: Date?
    public var escapeCount: Int
    public var photoRejectedCount: Int

    public init(
        todoId: UUID,
        firstActionAt: Date? = nil,
        completedAt: Date? = nil,
        completionMethod: UnlockMethod? = nil,
        timerEndsAt: Date? = nil,
        pausedTimerRemaining: TimeInterval? = nil,
        escapeAvailableAt: Date? = nil,
        escapeCount: Int = 0,
        photoRejectedCount: Int = 0
    ) {
        self.todoId = todoId
        self.firstActionAt = firstActionAt
        self.completedAt = completedAt
        self.completionMethod = completionMethod
        self.timerEndsAt = timerEndsAt
        self.pausedTimerRemaining = pausedTimerRemaining
        self.escapeAvailableAt = escapeAvailableAt
        self.escapeCount = escapeCount
        self.photoRejectedCount = photoRejectedCount
    }

    public static func empty(_ todoId: UUID) -> TodoItemProgress {
        TodoItemProgress(todoId: todoId)
    }
}

public struct TodoDayRecord: Codable, Equatable, Sendable {
    public var day: DayKey
    public var items: [UUID: TodoItemProgress]
    /// モードAで「今日は全部やめる」3分待ちを使う場合の解除可能時刻・確定時刻・回数
    public var dayEscapeAvailableAt: Date?
    public var dayEscapedAt: Date?
    public var dayEscapeCount: Int
    public var totalScheduledCount: Int
    public var completedCount: Int

    public init(
        day: DayKey,
        items: [UUID: TodoItemProgress] = [:],
        dayEscapeAvailableAt: Date? = nil,
        dayEscapedAt: Date? = nil,
        dayEscapeCount: Int = 0,
        totalScheduledCount: Int = 0,
        completedCount: Int = 0
    ) {
        self.day = day
        self.items = items
        self.dayEscapeAvailableAt = dayEscapeAvailableAt
        self.dayEscapedAt = dayEscapedAt
        self.dayEscapeCount = dayEscapeCount
        self.totalScheduledCount = totalScheduledCount
        self.completedCount = completedCount
    }

    public static func empty(_ day: DayKey) -> TodoDayRecord {
        TodoDayRecord(day: day)
    }
}
