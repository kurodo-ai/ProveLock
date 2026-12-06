import Foundation
import LockCore
import SwiftUI
import WidgetKit

// MARK: - Timeline Entry

struct WidgetTodoRow: Identifiable, Hashable {
    enum RowState: Hashable {
        case completedProof
        case completedEscape
        case activeLocked
        case activeTimer
        case activePlain
        case upcoming(String)
        case finishedPlain
    }

    let id: UUID
    let title: String
    let state: RowState
}

struct ProveLockWidgetEntry: TimelineEntry {
    enum StatusKind: Hashable {
        case locked
        case timerRunning
        case plainActive
        case escapeWaiting
        case notYetLocked
        case allClear
        case escapedDone
        case notScheduled
    }

    let date: Date
    let status: StatusKind
    let primaryTitle: String
    let primaryTodoId: UUID?
    let countdownRange: ClosedRange<Date>?
    let nextStartsAt: Date?
    let completedCount: Int
    let totalCount: Int
    let proofStreak: Int
    let rows: [WidgetTodoRow]
    let themeID: String

    private static let homeURL = URL(string: "lockapp://home")!
    private static let escapeURL = URL(string: "lockapp://escape")!

    var deepLinkURL: URL {
        switch status {
        case .locked, .timerRunning:
            if let primaryTodoId,
               let url = URL(string: "lockapp://proof?todoId=\(primaryTodoId.uuidString)") {
                return url
            }
        case .escapeWaiting:
            if let primaryTodoId,
               let url = URL(string: "lockapp://escape?todoId=\(primaryTodoId.uuidString)") {
                return url
            }
            return Self.escapeURL
        default:
            break
        }
        return Self.homeURL
    }

    var badgeText: String {
        switch status {
        case .locked: return "ロック中"
        case .timerRunning: return "計測中"
        case .plainActive: return "集中中"
        case .escapeWaiting: return "待機中"
        case .notYetLocked: return "予定あり"
        case .allClear: return "全クリア"
        case .escapedDone: return "終了"
        case .notScheduled: return "予定なし"
        }
    }

    var padlockExpression: MiniPadlockMark.Expression {
        switch status {
        case .locked: return .locked
        case .timerRunning, .plainActive: return .timer
        case .escapeWaiting: return .escape
        case .allClear: return .unlocked
        case .escapedDone: return .unlockedEscape
        case .notYetLocked: return .upcoming
        case .notScheduled: return .idle
        }
    }

    var isWarningTone: Bool {
        status == .locked || status == .escapeWaiting
    }

    var progressRatio: Double {
        guard totalCount > 0 else { return status == .allClear ? 1.0 : 0.0 }
        return min(1.0, max(0.0, Double(completedCount) / Double(totalCount)))
    }

    static var placeholder: ProveLockWidgetEntry {
        ProveLockWidgetEntry(
            date: Date(),
            status: .locked,
            primaryTitle: "勉強 15分",
            primaryTodoId: nil,
            countdownRange: nil,
            nextStartsAt: nil,
            completedCount: 1,
            totalCount: 3,
            proofStreak: 5,
            rows: [
                WidgetTodoRow(id: UUID(), title: "朝の読書 10分", state: .completedProof),
                WidgetTodoRow(id: UUID(), title: "勉強 15分", state: .activeLocked),
                WidgetTodoRow(id: UUID(), title: "筋トレ 10分", state: .upcoming("21:00")),
            ],
            themeID: "coolLight"
        )
    }
}

// MARK: - Timeline Provider

struct ProveLockWidgetProvider: TimelineProvider {
    private static let appGroupID = "group.com.pork.lockapp"

    func placeholder(in context: Context) -> ProveLockWidgetEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (ProveLockWidgetEntry) -> Void) {
        if context.isPreview {
            completion(.placeholder)
            return
        }
        completion(buildEntries(now: Date()).entries.first ?? .placeholder)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ProveLockWidgetEntry>) -> Void) {
        let built = buildEntries(now: Date())
        let entries = built.entries.isEmpty ? [ProveLockWidgetEntry.placeholder] : built.entries
        completion(Timeline(entries: entries, policy: .after(built.nextRefreshDate)))
    }

    private func buildEntries(now: Date) -> (entries: [ProveLockWidgetEntry], nextRefreshDate: Date) {
        let calendar = Calendar.autoupdatingCurrent
        let themeID = loadThemeID()

        guard let groupRoot = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Self.appGroupID
        ) else {
            return ([emptyEntry(at: now, themeID: themeID)], now.addingTimeInterval(15 * 60))
        }

        let dir = groupRoot.appendingPathComponent("LockApp", isDirectory: true)
        let store = FileRecordStore(directory: dir)
        let config = (try? store.loadTodoConfig()) ?? TodoConfig()
        let records = (try? store.allTodoDayRecords()) ?? []
        let todayKey = DayKey(now, calendar: calendar)
        let todayRecord = (try? store.loadTodoDayRecord(for: todayKey)) ?? TodoDayRecord.empty(todayKey)
        let engine = TodoLockEngine(config: config, calendar: calendar)
        let streak = computeProofStreak(records: records, todayDayKey: todayKey, calendar: calendar)

        // Collect today's upcoming state boundary dates so WidgetKit flips automatically on time.
        let initialEntry = makeEntry(
            engine: engine,
            baseRecord: todayRecord,
            at: now,
            streak: streak,
            themeID: themeID,
            calendar: calendar
        )

        var boundaries = collectBoundaries(engine: engine, baseRecord: todayRecord, now: now, calendar: calendar)
        let nextMidnight = calendar.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0, second: 5),
            matchingPolicy: .nextTime
        ) ?? now.addingTimeInterval(3600)

        boundaries = boundaries.filter { $0 > now && $0 < nextMidnight }.sorted()
        var entries: [ProveLockWidgetEntry] = [initialEntry]
        for boundary in boundaries.prefix(8) {
            let entry = makeEntry(
                engine: engine,
                baseRecord: todayRecord,
                at: boundary,
                streak: streak,
                themeID: themeID,
                calendar: calendar
            )
            entries.append(entry)
        }

        let refreshTarget: Date
        if let firstBoundary = boundaries.first {
            refreshTarget = min(nextMidnight, firstBoundary.addingTimeInterval(2))
        } else {
            refreshTarget = min(nextMidnight, now.addingTimeInterval(30 * 60))
        }
        return (entries, refreshTarget)
    }

    private func makeEntry(
        engine: TodoLockEngine,
        baseRecord: TodoDayRecord,
        at date: Date,
        streak: Int,
        themeID: String,
        calendar: Calendar
    ) -> ProveLockWidgetEntry {
        var record = baseRecord
        engine.settleTimers(&record, now: date)
        let snapshot = engine.snapshot(record: record, now: date)

        let activeItem: TodoItemSnapshot? = {
            if let primaryId = snapshot.primaryActiveTodoId,
               let match = snapshot.items.first(where: { $0.id == primaryId }) {
                return match
            }
            return snapshot.items.first { $0.progress.completedAt == nil }
        }()

        let status: ProveLockWidgetEntry.StatusKind
        var countdownRange: ClosedRange<Date>?
        var nextStartsAt: Date?
        var primaryTitle = activeItem?.item.title ?? "今日のTo-Do"
        var primaryTodoId: UUID? = activeItem?.id

        // Determine display status and live interval
        if snapshot.mode == .allDaily, case let .escapeWaiting(until) = snapshot.overallState {
            status = .escapeWaiting
            primaryTitle = "今日のすべてのTo-Do"
            primaryTodoId = nil
            if until > date {
                countdownRange = min(date, until.addingTimeInterval(-TodoLockEngine.escapeWait))...until
            }
        } else if let escItem = snapshot.items.first(where: {
            if case .escapeWaiting = $0.state { return true }
            return false
        }), case let .escapeWaiting(until) = escItem.state {
            status = .escapeWaiting
            primaryTitle = escItem.item.title
            primaryTodoId = escItem.id
            if until > date {
                countdownRange = min(date, until.addingTimeInterval(-TodoLockEngine.escapeWait))...until
            }
        } else if case let .escapeWaiting(until) = snapshot.overallState {
            status = .escapeWaiting
            primaryTitle = "今日のすべてのTo-Do"
            primaryTodoId = nil
            if until > date {
                countdownRange = min(date, until.addingTimeInterval(-TodoLockEngine.escapeWait))...until
            }
        } else if let timerItem = snapshot.items.first(where: {
            if case .timerRunning = $0.state { return true }
            return false
        }), case let .timerRunning(endsAt) = timerItem.state {
            status = .timerRunning
            primaryTitle = timerItem.item.title
            primaryTodoId = timerItem.id
            if endsAt > date {
                let planned: TimeInterval = {
                    if case let .timer(mins) = timerItem.item.proof { return max(60, Double(mins) * 60) }
                    return 900
                }()
                countdownRange = min(date, endsAt.addingTimeInterval(-planned))...endsAt
            }
        } else if let plainItem = snapshot.items.first(where: {
            if case .plainActive = $0.state { return true }
            return false
        }), case let .plainActive(until) = plainItem.state {
            status = .plainActive
            primaryTitle = plainItem.item.title
            primaryTodoId = nil
            if until > date {
                var comps = calendar.dateComponents([.year, .month, .day], from: date)
                comps.hour = plainItem.item.startTime.hour
                comps.minute = plainItem.item.startTime.minute
                comps.second = 0
                let start = calendar.date(from: comps) ?? date
                countdownRange = min(date, start)...until
            }
        } else {
            switch snapshot.overallState {
            case .locked:
                status = .locked
            case let .notYetLocked(startsAt):
                status = .notYetLocked
                nextStartsAt = startsAt
                primaryTitle = activeItem?.item.title ?? "次のロック"
                primaryTodoId = nil
            case .unlocked:
                let usedDayEscape = record.dayEscapedAt != nil
                let onlyEscapes = !snapshot.items.isEmpty && snapshot.items.allSatisfy {
                    if case .completed(_, .escape) = $0.state { return true }
                    return false
                }
                status = (usedDayEscape || onlyEscapes) ? .escapedDone : .allClear
                primaryTitle = status == .allClear ? "すべてクリア！" : "今日の予定終了"
                primaryTodoId = nil
            case .notScheduled:
                status = .notScheduled
                primaryTitle = "今日の予定なし"
                primaryTodoId = nil
            case .timerRunning, .escapeWaiting:
                status = .locked
            }
        }

        // Achieved count excludes escape completions to match main app & Live Activity
        let achievedCount = snapshot.achievedCount

        // Prioritize active/locked and upcoming To-Dos over completed ones so afternoon locked tasks stay visible
        let prioritizedItems: [TodoItemSnapshot] = Array(snapshot.items.enumerated())
            .sorted(by: { lhs, rhs in
                let lp = Self.rowSortPriority(lhs.element.state)
                let rp = Self.rowSortPriority(rhs.element.state)
                if lp != rp { return lp < rp }
                if lp == 2 {
                    let lm = lhs.element.item.startTime.hour * 60 + lhs.element.item.startTime.minute
                    let rm = rhs.element.item.startTime.hour * 60 + rhs.element.item.startTime.minute
                    if lm != rm { return lm < rm }
                }
                return lhs.offset < rhs.offset
            })
            .map(\.element)

        let rows: [WidgetTodoRow] = prioritizedItems.prefix(3).map { itemSnap in
            let rowState: WidgetTodoRow.RowState
            switch itemSnap.state {
            case .completed(_, .escape):
                rowState = .completedEscape
            case .completed:
                rowState = .completedProof
            case .locked:
                rowState = .activeLocked
            case .timerRunning:
                rowState = .activeTimer
            case .plainActive:
                rowState = .activePlain
            case .plainFinished:
                rowState = .finishedPlain
            case .escapeWaiting:
                rowState = .activeLocked
            case .upcoming:
                rowState = .upcoming(formatTime(itemSnap.item.startTime))
            }
            return WidgetTodoRow(id: itemSnap.id, title: itemSnap.item.title, state: rowState)
        }

        return ProveLockWidgetEntry(
            date: date,
            status: status,
            primaryTitle: primaryTitle,
            primaryTodoId: primaryTodoId,
            countdownRange: countdownRange,
            nextStartsAt: nextStartsAt,
            completedCount: achievedCount,
            totalCount: snapshot.totalCount,
            proofStreak: streak,
            rows: rows,
            themeID: themeID
        )
    }

    private static func rowSortPriority(_ state: TodoItemState) -> Int {
        switch state {
        case .escapeWaiting: return 0
        case .locked, .timerRunning, .plainActive: return 1
        case .upcoming: return 2
        case .completed, .plainFinished: return 3
        }
    }

    private func collectBoundaries(
        engine: TodoLockEngine,
        baseRecord: TodoDayRecord,
        now: Date,
        calendar: Calendar
    ) -> [Date] {
        var record = baseRecord
        engine.settleTimers(&record, now: now)
        let snapshot = engine.snapshot(record: record, now: now)
        var dates = Set<Date>()

        switch snapshot.overallState {
        case let .notYetLocked(startsAt): dates.insert(startsAt)
        case let .timerRunning(endsAt): dates.insert(endsAt)
        case let .escapeWaiting(until): dates.insert(until)
        case let .unlocked(until): dates.insert(until)
        case .notScheduled, .locked: break
        }

        for item in snapshot.items {
            switch item.state {
            case let .upcoming(startsAt): dates.insert(startsAt)
            case let .timerRunning(endsAt): dates.insert(endsAt)
            case let .escapeWaiting(until): dates.insert(until)
            case let .plainActive(until): dates.insert(until)
            case .locked, .completed, .plainFinished: break
            }
        }
        return Array(dates)
    }

    private func emptyEntry(at date: Date, themeID: String) -> ProveLockWidgetEntry {
        ProveLockWidgetEntry(
            date: date,
            status: .notScheduled,
            primaryTitle: "ProveLock",
            primaryTodoId: nil,
            countdownRange: nil,
            nextStartsAt: nil,
            completedCount: 0,
            totalCount: 0,
            proofStreak: 0,
            rows: [],
            themeID: themeID
        )
    }

    private func loadThemeID() -> String {
        let defaults = UserDefaults(suiteName: Self.appGroupID)
        return defaults?.string(forKey: "selectedThemeID")
            ?? defaults?.string(forKey: "onboarding.themeID")
            ?? "coolLight"
    }

    private func formatTime(_ tod: TimeOfDay) -> String {
        String(format: "%02d:%02d", tod.hour, tod.minute)
    }

    private func computeProofStreak(
        records: [TodoDayRecord],
        todayDayKey: DayKey,
        calendar: Calendar
    ) -> Int {
        let map = Dictionary(records.map { ($0.day.value, $0) }, uniquingKeysWith: { first, _ in first })
        func escapeCount(_ r: TodoDayRecord) -> Int {
            r.dayEscapeCount + r.items.values.reduce(0) { $0 + $1.escapeCount }
        }
        func isClean(_ r: TodoDayRecord?) -> Bool {
            guard let r, r.totalScheduledCount > 0 else { return false }
            return r.completedCount >= r.totalScheduledCount && r.dayEscapedAt == nil && escapeCount(r) == 0
        }

        let todayStart = calendar.startOfDay(for: Date())
        let todayKey = todayDayKey.value
        if let todayRecord = map[todayKey],
           todayRecord.dayEscapedAt != nil || escapeCount(todayRecord) > 0 {
            return 0
        }
        var offset = isClean(map[todayKey]) ? 0 : 1
        var count = 0
        while let day = calendar.date(byAdding: .day, value: -offset, to: todayStart) {
            let key = DayKey(day, calendar: calendar).value
            guard isClean(map[key]) else { break }
            count += 1
            offset += 1
        }
        return count
    }
}

// MARK: - Widget Configuration

struct ProveLockStatusWidget: Widget {
    static let kind = "ProveLockStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ProveLockWidgetProvider()) { entry in
            ProveLockWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("ProveLock 今日の状況")
        .description("今日のTo-Do達成状況・連続達成日数・ロック開始時刻をひと目で確認できます。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
        ])
    }
}

// MARK: - Family Router

private struct ProveLockWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ProveLockWidgetEntry

    private var palette: WidgetPalette {
        WidgetPalette.resolve(entry.themeID)
    }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallHomeWidgetView(entry: entry, palette: palette)
            case .systemMedium:
                MediumHomeWidgetView(entry: entry, palette: palette)
            case .accessoryCircular:
                CircularLockScreenWidgetView(entry: entry)
            case .accessoryRectangular:
                RectangularLockScreenWidgetView(entry: entry)
            case .accessoryInline:
                InlineLockScreenWidgetView(entry: entry)
            default:
                SmallHomeWidgetView(entry: entry, palette: palette)
            }
        }
        .widgetURL(entry.deepLinkURL)
        .containerBackground(for: .widget) {
            switch family {
            case .systemSmall, .systemMedium:
                LinearGradient(
                    colors: [palette.backgroundTop, palette.backgroundBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            default:
                Color.clear
            }
        }
    }
}

// MARK: - Home Screen: Small

private struct SmallHomeWidgetView: View {
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    let entry: ProveLockWidgetEntry
    let palette: WidgetPalette

    var body: some View {
        if !showsBackground {
            standByBody
        } else {
            standardSmallBody
        }
    }

    /// High-contrast, large-typography presentation for iPhone StandBy (horizontal charging dock).
    private var standByBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                MiniPadlockMark(expression: entry.padlockExpression, size: 42, palette: palette)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.badgeText)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(entry.isWarningTone ? palette.warning : palette.accentText)
                        .widgetAccentable()
                        .lineLimit(1)
                    if entry.proofStreak > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "flame.fill")
                                .font(.caption2)
                                .accessibilityHidden(true)
                            Text("\(entry.proofStreak)日連続")
                                .font(.caption2.weight(.bold).monospacedDigit())
                        }
                        .foregroundStyle(palette.mascotGold)
                        .widgetAccentable()
                    }
                }
                Spacer(minLength: 0)
            }

            Spacer(minLength: 0)

            if let range = entry.countdownRange {
                Text(timerInterval: range, countsDown: true)
                    .font(.system(size: 32, weight: .bold).monospacedDigit())
                    .contentTransition(.numericText(countsDown: true))
                    .foregroundStyle(entry.isWarningTone ? palette.warning : palette.accentText)
                    .widgetAccentable()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text(entry.primaryTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
            } else {
                Text(entry.primaryTitle)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                if let startsAt = entry.nextStartsAt {
                    Text("\(startsAt, style: .time) からロック")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                } else if entry.totalCount > 0 {
                    Text("達成 \(entry.completedCount) / \(entry.totalCount)")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(palette.accentText)
                        .widgetAccentable()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var standardSmallBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(entry.badgeText)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(entry.isWarningTone ? palette.warning : palette.accentText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule().fill(entry.isWarningTone ? palette.warningSoft : palette.accentSoft)
                    )
                    .lineLimit(1)
                    .widgetAccentable()

                Spacer(minLength: 2)

                if entry.proofStreak > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "flame.fill")
                            .font(.caption2)
                            .accessibilityHidden(true)
                        Text("\(entry.proofStreak)")
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .contentTransition(.numericText())
                    }
                    .foregroundStyle(palette.mascotGold)
                    .widgetAccentable()
                    .accessibilityLabel("\(entry.proofStreak)日連続")
                }
            }

            HStack(alignment: .center, spacing: 8) {
                MiniPadlockMark(expression: entry.padlockExpression, size: 46, palette: palette)

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.primaryTitle)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)

                    if let range = entry.countdownRange {
                        Text(timerInterval: range, countsDown: true)
                            .font(.caption.weight(.bold).monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                            .foregroundStyle(entry.isWarningTone ? palette.warning : palette.accentText)
                            .lineLimit(1)
                    } else if let startsAt = entry.nextStartsAt {
                        Text("\(startsAt, style: .time)〜")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    if entry.status == .locked && entry.countdownRange == nil {
                        HStack(spacing: 3) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 9, weight: .bold))
                                .accessibilityHidden(true)
                            Text("タップして証明")
                                .font(.caption2.weight(.bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(palette.accentText)
                        .widgetAccentable()
                        Spacer(minLength: 2)
                        if entry.totalCount > 0 {
                            Text("\(entry.completedCount)/\(entry.totalCount)")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(palette.secondaryInk)
                        }
                    } else {
                        Text(entry.totalCount > 0 ? "達成 \(entry.completedCount)/\(entry.totalCount)" : "タップして追加")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.secondaryInk)
                        Spacer()
                    }
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.ringTrack)
                        Capsule()
                            .fill(entry.isWarningTone ? palette.warning : palette.accent)
                            .frame(width: max(entry.progressRatio > 0 ? 6 : 0, geo.size.width * entry.progressRatio))
                            .widgetAccentable()
                    }
                }
                .frame(height: 5)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(smallAccessibilityLabel)
    }

    private var smallAccessibilityLabel: String {
        var parts = ["ProveLock", entry.badgeText, entry.primaryTitle]
        if entry.totalCount > 0 {
            parts.append("\(entry.totalCount)件中\(entry.completedCount)件達成")
        }
        if entry.proofStreak > 0 {
            parts.append("\(entry.proofStreak)日連続")
        }
        return parts.joined(separator: "、")
    }
}

// MARK: - Home Screen: Medium

private struct MediumHomeWidgetView: View {
    let entry: ProveLockWidgetEntry
    let palette: WidgetPalette

    var body: some View {
        HStack(spacing: 14) {
            // Left summary column
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    MiniPadlockMark(expression: entry.padlockExpression, size: 44, palette: palette)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.badgeText)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(entry.isWarningTone ? palette.warning : palette.accentText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill(entry.isWarningTone ? palette.warningSoft : palette.accentSoft)
                            )
                            .widgetAccentable()

                        if entry.proofStreak > 0 {
                            HStack(spacing: 2) {
                                Image(systemName: "flame.fill")
                                    .font(.caption2)
                                    .accessibilityHidden(true)
                                Text("\(entry.proofStreak)日連続")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .contentTransition(.numericText())
                            }
                            .foregroundStyle(palette.mascotGold)
                            .widgetAccentable()
                        }
                    }
                }

                Spacer(minLength: 0)

                if let range = entry.countdownRange {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("残り時間")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(palette.secondaryInk)
                        Text(timerInterval: range, countsDown: true)
                            .font(.title3.weight(.bold).monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                            .foregroundStyle(palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                } else if let startsAt = entry.nextStartsAt {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("次のロック")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(palette.secondaryInk)
                        Text(startsAt, style: .time)
                            .font(.title3.weight(.bold).monospacedDigit())
                            .foregroundStyle(palette.ink)
                            .lineLimit(1)
                    }
                } else if entry.status == .locked {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.primaryTitle)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(palette.ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.82)
                        HStack(spacing: 3) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 9, weight: .bold))
                                .accessibilityHidden(true)
                            Text("タップして証明")
                                .font(.caption2.weight(.bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(palette.accentText)
                        .widgetAccentable()
                    }
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("今日の達成")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(palette.secondaryInk)
                        Text(entry.totalCount > 0 ? "\(entry.completedCount) / \(entry.totalCount)" : "0件")
                            .font(.title3.weight(.bold).monospacedDigit())
                            .contentTransition(.numericText())
                            .foregroundStyle(palette.ink)
                    }
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.ringTrack)
                        Capsule()
                            .fill(entry.isWarningTone ? palette.warning : palette.accent)
                            .frame(width: max(entry.progressRatio > 0 ? 6 : 0, geo.size.width * entry.progressRatio))
                            .widgetAccentable()
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: 118, maxHeight: .infinity, alignment: .leading)

            // Hairline divider
            Rectangle()
                .fill(palette.border)
                .frame(width: 1)
                .padding(.vertical, 2)

            // Right today checklist column
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    Text("今日のTo-Do")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(palette.secondaryInk)
                    Spacer(minLength: 4)
                    if entry.totalCount > 0 {
                        Text("\(entry.completedCount)/\(entry.totalCount)")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.mutedInk)
                    }
                }

                if entry.rows.isEmpty {
                    Spacer(minLength: 0)
                    Text("予定はありません")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.ink)
                    Text("タップして今すぐ集中ロックやTo-Doを追加")
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                } else {
                    ForEach(entry.rows) { row in
                        HStack(spacing: 6) {
                            Image(systemName: iconName(for: row.state))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(iconColor(for: row.state))
                                .frame(width: 14)
                                .accessibilityHidden(true)

                            Text(row.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isDimmed(row.state) ? palette.secondaryInk : palette.ink)
                                .strikethrough(isDimmed(row.state), color: palette.secondaryInk)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            if case let .upcoming(timeStr) = row.state {
                                Text(timeStr)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(palette.mutedInk)
                            }
                        }
                    }
                    if entry.totalCount > entry.rows.count {
                        Text("ほか \(entry.totalCount - entry.rows.count)件")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(palette.mutedInk)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(mediumAccessibilityLabel)
    }

    private var mediumAccessibilityLabel: String {
        var parts = ["ProveLock", entry.badgeText, entry.primaryTitle]
        if entry.totalCount > 0 {
            parts.append("\(entry.totalCount)件中\(entry.completedCount)件達成")
        }
        if entry.proofStreak > 0 {
            parts.append("\(entry.proofStreak)日連続")
        }
        return parts.joined(separator: "、")
    }

    private func iconName(for state: WidgetTodoRow.RowState) -> String {
        switch state {
        case .completedProof, .finishedPlain: return "checkmark.circle.fill"
        case .completedEscape: return "minus.circle.fill"
        case .activeLocked: return "lock.fill"
        case .activeTimer: return "timer"
        case .activePlain: return "bolt.shield.fill"
        case .upcoming: return "clock"
        }
    }

    private func iconColor(for state: WidgetTodoRow.RowState) -> Color {
        switch state {
        case .completedProof, .finishedPlain: return palette.accent
        case .completedEscape: return palette.mutedInk
        case .activeLocked: return palette.warning
        case .activeTimer, .activePlain: return palette.accentText
        case .upcoming: return palette.secondaryInk
        }
    }

    private func isDimmed(_ state: WidgetTodoRow.RowState) -> Bool {
        switch state {
        case .completedProof, .completedEscape, .finishedPlain: return true
        default: return false
        }
    }
}

// MARK: - Lock Screen: Accessory Circular

private struct CircularLockScreenWidgetView: View {
    let entry: ProveLockWidgetEntry

    var body: some View {
        Group {
            if let range = entry.countdownRange {
                ProgressView(timerInterval: range, countsDown: true) {
                    Image(systemName: entry.status == .escapeWaiting ? "hourglass" : "timer")
                        .accessibilityHidden(true)
                } currentValueLabel: {
                    Text(timerInterval: range, countsDown: true)
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                .progressViewStyle(.circular)
            } else {
                Gauge(value: entry.progressRatio, in: 0...1) {
                    Image(systemName: entry.status == .allClear ? "checkmark" : "lock.fill")
                        .accessibilityHidden(true)
                } currentValueLabel: {
                    if entry.totalCount > 0 {
                        Text("\(entry.completedCount)/\(entry.totalCount)")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .minimumScaleFactor(0.75)
                    } else {
                        Image(systemName: "lock.open")
                            .font(.caption.weight(.bold))
                            .accessibilityHidden(true)
                    }
                }
                .gaugeStyle(.accessoryCircular)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(circularAccessibilityLabel)
    }

    private var circularAccessibilityLabel: String {
        if entry.totalCount > 0 {
            return "ProveLock、\(entry.badgeText)、\(entry.totalCount)件中\(entry.completedCount)件達成"
        }
        return "ProveLock、\(entry.badgeText)"
    }
}

// MARK: - Lock Screen: Accessory Rectangular

private struct RectangularLockScreenWidgetView: View {
    let entry: ProveLockWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: headerSymbol)
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
                Text(entry.badgeText)
                    .font(.caption2.weight(.bold))
                Spacer(minLength: 2)
                if entry.proofStreak > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "flame.fill")
                            .font(.caption2)
                            .accessibilityHidden(true)
                        Text("\(entry.proofStreak)日")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                    }
                }
            }
            .widgetAccentable()

            Text(entry.primaryTitle)
                .font(.headline.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            if let range = entry.countdownRange {
                HStack(spacing: 4) {
                    Text("残り")
                    Text(timerInterval: range, countsDown: true)
                        .monospacedDigit()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            } else if let startsAt = entry.nextStartsAt {
                Text("\(startsAt, style: .time)からロック")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if entry.totalCount > 0 {
                Text("\(entry.completedCount) / \(entry.totalCount) 達成")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Text("タップしてTo-Doを追加")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var headerSymbol: String {
        switch entry.status {
        case .locked: return "lock.fill"
        case .timerRunning: return "timer"
        case .plainActive: return "bolt.shield.fill"
        case .escapeWaiting: return "hourglass"
        case .allClear: return "checkmark.seal.fill"
        case .escapedDone: return "lock.open.fill"
        case .notYetLocked: return "clock.fill"
        case .notScheduled: return "lock.open"
        }
    }
}

// MARK: - Lock Screen: Accessory Inline

private struct InlineLockScreenWidgetView: View {
    let entry: ProveLockWidgetEntry

    var body: some View {
        if let range = entry.countdownRange {
            Label {
                Text("\(entry.primaryTitle) \(Text(timerInterval: range, countsDown: true))")
            } icon: {
                Image(systemName: entry.status == .escapeWaiting ? "hourglass" : "timer")
            }
        } else if entry.status == .allClear {
            Label(
                entry.proofStreak > 0 ? "全クリア・\(entry.proofStreak)日連続" : "今日すべてクリア",
                systemImage: "checkmark.seal.fill"
            )
        } else if entry.status == .locked {
            Label(
                "\(entry.primaryTitle) (\(entry.completedCount)/\(entry.totalCount))",
                systemImage: "lock.fill"
            )
        } else if let startsAt = entry.nextStartsAt {
            Label {
                Text("次 \(Text(startsAt, style: .time)) ロック")
            } icon: {
                Image(systemName: "clock.fill")
            }
        } else {
            Label("ProveLock", systemImage: "lock.open")
        }
    }
}
