import LockCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedDayID: String?
    @State private var cachedSummary: StreakStampSummary?
    @State private var showingShareSheet = false

    private var resolvedSummary: StreakStampSummary {
        cachedSummary ?? StreakStampSummary(records: model.records, currentDay: model.todayDayKey, todayHasUnresolved: model.dayOutcome.unresolvedCount > 0)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        TodoStreakAndStampCard(
                            summary: resolvedSummary,
                            selectedDayID: selectedDayID,
                            onSelectDay: { dayID in
                                Haptics.selection()
                                let nextSelection = (selectedDayID == dayID) ? nil : dayID
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                    selectedDayID = nextSelection
                                }
                                if let nextSelection {
                                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
                                        proxy.scrollTo(nextSelection, anchor: .top)
                                    }
                                }
                            }
                        )

                        if model.records.isEmpty {
                        VStack(spacing: 12) {
                            PadlockMascotView(expression: .welcome, size: 78)
                            Text("まだ記録がありません")
                                .font(.headline)
                                .foregroundStyle(theme.lockInk)
                            Text("To-Doを証明してクリアすると、ここに1日ずつスタンプと達成率が残ります。")
                                .font(.subheadline)
                                .foregroundStyle(theme.lockSecondaryText)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("日ごとの記録")
                                    .font(.headline)
                                    .foregroundStyle(theme.lockInk)
                                Spacer()
                                Text("\(model.records.count)日分")
                                    .font(.caption.weight(.medium).monospacedDigit())
                                    .foregroundStyle(theme.lockMutedText)
                            }
                            .padding(.horizontal, 4)

                            LazyVStack(alignment: .leading, spacing: 20) {
                                ForEach(model.records, id: \.day) { record in
                                    TodoHistoryDayCard(
                                        record: record,
                                        todayDayKey: model.todayDayKey,
                                        todoTitles: model.todoTitleMap,
                                        todaySnapshots: record.day == model.todayDayKey ? model.snapshot.items : [],
                                        isHighlighted: selectedDayID == record.day.value
                                    )
                                    .id(record.day.value)
                                }
                            }
                        }
                    }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .background(LockAtmosphereBackground())
                .refreshable {
                    model.refresh()
                    model.reloadHistory()
                }
                .navigationTitle("記録")
                .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .large)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            Haptics.selection()
                            showingShareSheet = true
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(theme.lockInk)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel("記録カードをシェア")
                    }
                }
                .sheet(isPresented: $showingShareSheet) {
                    ProgressShareSheet(
                        summary: resolvedSummary,
                        todayAchieved: model.snapshot.achievedCount,
                        todayTotal: model.snapshot.totalCount
                    )
                }
                .onAppear {
                    model.reloadHistory()
                    cachedSummary = StreakStampSummary(records: model.records, currentDay: model.todayDayKey, todayHasUnresolved: model.dayOutcome.unresolvedCount > 0)
                }
                .onChange(of: model.snapshot) { _, _ in
                    model.reloadHistory()
                }
                .onChange(of: model.records) { _, newRecords in
                    cachedSummary = StreakStampSummary(records: newRecords, currentDay: model.todayDayKey, todayHasUnresolved: model.dayOutcome.unresolvedCount > 0)
                }
                .onChange(of: model.todayDayKey) { _, newDay in
                    model.reloadHistory()
                    cachedSummary = StreakStampSummary(records: model.records, currentDay: newDay, todayHasUnresolved: model.dayOutcome.unresolvedCount > 0)
                }
            }
        }
    }
}

// MARK: - Streak & 14-Day Stamp Grid

private struct StreakStampSummary {
    enum StampState {
        case proved
        case escaped
        case inProgress
        case empty
    }

    struct StampDay: Identifiable {
        let id: String
        let dayNumber: Int
        let weekdaySymbol: String
        let state: StampState
        let isToday: Bool
        let isFuture: Bool
    }

    let proofStreak: Int
    let bestStreak: Int
    let completedDaysCount: Int
    let totalEscapesCount: Int
    let recent14ClearedCount: Int
    let recent14TrackedCount: Int
    let recent14Days: [StampDay]
    let stateByDayID: [String: StampState]
    let todayStart: Date
    let todayID: String

    init(records: [TodoDayRecord], currentDay: DayKey, todayHasUnresolved: Bool = false) {
        let calendar = Calendar.autoupdatingCurrent
        let map = Dictionary(records.map { ($0.day.value, $0) }, uniquingKeysWith: { first, _ in first })

        func stampState(for record: TodoDayRecord?) -> StampState {
            guard let record else { return .empty }
            if ProofStreakCalculator.isCleanComplete(record) { return .proved }
            if record.day == currentDay && todayHasUnresolved && record.dayEscapedAt == nil {
                return .inProgress
            }
            if record.dayEscapedAt != nil || ProofStreakCalculator.escapeCount(in: record) > 0 { return .escaped }
            if record.completedCount > 0 || !record.items.isEmpty { return .inProgress }
            return .empty
        }

        let todayStart = currentDay.startOfDay(in: calendar) ?? calendar.startOfDay(for: Date())
        self.proofStreak = ProofStreakCalculator.currentStreak(records: records, today: currentDay, calendar: calendar)

        var completedDays = 0
        var totalEscapes = 0
        for record in records {
            totalEscapes += ProofStreakCalculator.escapeCount(in: record)
            if ProofStreakCalculator.isCleanComplete(record) {
                completedDays += 1
            }
        }
        self.completedDaysCount = completedDays
        self.totalEscapesCount = totalEscapes
        self.bestStreak = max(self.proofStreak, ProofStreakCalculator.bestStreak(records: records, calendar: calendar))

        let builtDays: [StampDay] = (0..<14).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: todayStart) else { return nil }
            let key = DayKey(date, calendar: calendar)
            let dayNum = calendar.component(.day, from: date)
            let weekdayVal = Weekday(rawValue: calendar.component(.weekday, from: date)) ?? .sunday
            return StampDay(
                id: key.value,
                dayNumber: dayNum,
                weekdaySymbol: Fmt.symbol(weekdayVal),
                state: stampState(for: map[key.value]),
                isToday: offset == 0,
                isFuture: false
            )
        }
        self.recent14Days = builtDays
        self.recent14ClearedCount = builtDays.filter { $0.state == .proved }.count
        self.recent14TrackedCount = builtDays.filter { $0.state != .empty }.count
        var states: [String: StampState] = [:]
        for (dayID, rec) in map {
            states[dayID] = stampState(for: rec)
        }
        self.stateByDayID = states
        self.todayStart = todayStart
        self.todayID = currentDay.value
    }

    func monthCells(for monthOffset: Int, calendar: Calendar = .autoupdatingCurrent) -> (title: String, leadingEmpty: Int, days: [StampDay]) {
        let baseMonthStart = calendar.date(
            from: calendar.dateComponents([.year, .month], from: todayStart)
        ) ?? todayStart
        let targetMonthStart = calendar.date(byAdding: .month, value: monthOffset, to: baseMonthStart) ?? baseMonthStart
        let comps = calendar.dateComponents([.year, .month], from: targetMonthStart)
        let title = "\(comps.year ?? 2026)年\(comps.month ?? 1)月"

        let firstWeekday = calendar.component(.weekday, from: targetMonthStart) // 1=Sun ... 7=Sat
        let leadingEmpty = (firstWeekday + 5) % 7 // Monday-first alignment
        let dayRange = calendar.range(of: .day, in: .month, for: targetMonthStart) ?? 1..<31

        var days: [StampDay] = []
        for dayNum in dayRange {
            guard let date = calendar.date(byAdding: .day, value: dayNum - 1, to: targetMonthStart) else { continue }
            let key = DayKey(date, calendar: calendar).value
            let weekdayVal = Weekday(rawValue: calendar.component(.weekday, from: date)) ?? .sunday
            days.append(
                StampDay(
                    id: key,
                    dayNumber: dayNum,
                    weekdaySymbol: Fmt.symbol(weekdayVal),
                    state: stateByDayID[key] ?? .empty,
                    isToday: key == todayID,
                    isFuture: date > todayStart
                )
            )
        }
        return (title, leadingEmpty, days)
    }
}

private struct TodoStreakAndStampCard: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var streakNumberSize: CGFloat = 42

    private typealias StampState = StreakStampSummary.StampState
    private typealias StampDay = StreakStampSummary.StampDay

    private enum StampViewMode: String, CaseIterable, Identifiable {
        case recent14 = "直近14日"
        case monthly = "月間"
        var id: String { rawValue }
    }

    let summary: StreakStampSummary
    let selectedDayID: String?
    let onSelectDay: (String) -> Void
    @State private var viewMode: StampViewMode = .recent14
    @State private var monthOffset: Int = 0

    private var proofStreak: Int { summary.proofStreak }
    private var bestStreak: Int { summary.bestStreak }
    private var completedDaysCount: Int { summary.completedDaysCount }
    private var totalEscapesCount: Int { summary.totalEscapesCount }
    private var recent14ClearedCount: Int { summary.recent14ClearedCount }
    private var recent14TrackedCount: Int { summary.recent14TrackedCount }
    private var recent14Days: [StampDay] { summary.recent14Days }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Borderless open editorial streak header directly on the atmospheric canvas
            VStack(alignment: .leading, spacing: 16) {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 12) {
                        streakHeader
                        HStack(spacing: 16) {
                            miniStat(value: bestStreak, unit: "日", label: "最高連続")
                            miniStat(value: completedDaysCount, unit: "日", label: "全クリア")
                            miniStat(value: totalEscapesCount, unit: "回", label: "リタイア")
                        }
                    }
                } else {
                    HStack(alignment: .bottom, spacing: 12) {
                        streakHeader
                        Spacer(minLength: 8)
                        HStack(spacing: 12) {
                            miniStat(value: bestStreak, unit: "日", label: "最高連続")
                            miniStat(value: completedDaysCount, unit: "日", label: "全クリア")
                            miniStat(value: totalEscapesCount, unit: "回", label: "リタイア")
                        }
                    }
                }

                if recent14TrackedCount > 0 {
                    let ratio = Double(recent14ClearedCount) / Double(recent14TrackedCount)
                    let pct = Int((ratio * 100.0).rounded())
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("直近14日の全クリア率")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(theme.lockSecondaryText)
                            Spacer()
                            Text("\(pct)%（\(recent14ClearedCount)/\(recent14TrackedCount)日）")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(theme.lockInk)
                                .contentTransition(.numericText())
                        }
                        Capsule()
                            .fill(theme.lockRingTrack)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(theme.accent)
                                    .scaleEffect(x: ratio > 0 ? max(0.03, ratio) : 0, y: 1, anchor: .leading)
                            }
                            .clipShape(Capsule())
                            .frame(height: 6)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("直近14日間の全クリア率 \(pct)パーセント、\(recent14TrackedCount)日中\(recent14ClearedCount)日")
                }

            }
            .padding(.horizontal, 4)
            .padding(.top, 4)

            SurfaceCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text(viewMode == .recent14 ? "直近14日間のスタンプ" : "月間カレンダー")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.lockSecondaryText)
                        Spacer()
                        Picker("表示切替", selection: $viewMode) {
                            ForEach(StampViewMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 164)
                        .labelsHidden()
                        .accessibilityLabel("スタンプ表示切替")
                    }

                    let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 7)
                    if viewMode == .recent14 {
                        let days = recent14Days
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(Array(days.prefix(7).enumerated()), id: \.offset) { _, head in
                                Text(head.weekdaySymbol)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(theme.lockMutedText)
                                    .frame(maxWidth: .infinity)
                            }
                            ForEach(days) { day in
                                stampCell(day)
                            }
                        }
                    } else {
                        let monthData = summary.monthCells(for: monthOffset)
                        HStack {
                            Button {
                                Haptics.selection()
                                monthOffset -= 1
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(theme.lockInk)
                                    .frame(width: 40, height: 32)
                                    .background(theme.lockSurface, in: RoundedRectangle(cornerRadius: theme.badgeRadius, style: .continuous))
                                    .frame(minWidth: theme.minTouchTarget, minHeight: theme.minTouchTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(AppTactileButtonStyle())
                            .accessibilityLabel("前の月")

                            Spacer()
                            Text(monthData.title)
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(theme.lockInk)
                            Spacer()

                            Button {
                                Haptics.selection()
                                monthOffset = min(0, monthOffset + 1)
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(monthOffset < 0 ? theme.lockInk : theme.lockMutedText)
                                    .frame(width: 40, height: 32)
                                    .background(theme.lockSurface, in: RoundedRectangle(cornerRadius: theme.badgeRadius, style: .continuous))
                                    .frame(minWidth: theme.minTouchTarget, minHeight: theme.minTouchTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(AppTactileButtonStyle())
                            .disabled(monthOffset >= 0)
                            .opacity(monthOffset < 0 ? 1 : 0.45)
                            .accessibilityLabel("次の月")
                        }

                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(["月", "火", "水", "木", "金", "土", "日"], id: \.self) { label in
                                Text(label)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(theme.lockMutedText)
                                    .frame(maxWidth: .infinity)
                            }
                            ForEach(0..<monthData.leadingEmpty, id: \.self) { _ in
                                Color.clear.frame(height: 1)
                            }
                            ForEach(monthData.days) { day in
                                stampCell(day)
                            }
                        }
                    }

                    stampLegend
                        .padding(.top, 2)
                }
            }
        }
    }

    @ViewBuilder
    private var stampLegend: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                LazyVGrid(
                    columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                    alignment: .leading,
                    spacing: 8
                ) {
                    legendItems
                }
            } else {
                HStack(spacing: 12) {
                    legendItems
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("スタンプの凡例：チェックは全クリア、マイナスはリタイアあり、色付きは進行中、枠線のみは記録なし")
    }

    @ViewBuilder
    private var legendItems: some View {
        legendItem(label: "全クリア") {
            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(theme.accent)
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(theme.accentForeground)
            }
        }
        legendItem(label: "リタイアあり") {
            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(theme.escapeStampFill)
                Image(systemName: "minus")
                    .font(.caption2.weight(.bold))
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(theme.escapeStampText)
            }
        }
        legendItem(label: "進行中") {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(theme.accentSoft)
        }
        legendItem(label: "記録なし") {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(theme.emptyStampBorder, lineWidth: 1)
        }
    }

    private func legendItem<Icon: View>(label: String, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 4) {
            icon()
                .frame(width: 15, height: 15)
            Text(label)
                .font(.caption2)
                .foregroundStyle(theme.lockSecondaryText)
                .lineLimit(1)
        }
    }

    private var streakHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(proofStreak)")
                    .font(.system(size: min(streakNumberSize, 52), weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(proofStreak > 0 ? theme.accentText : theme.lockInk)
                Text("日連続")
                    .font(.headline)
                    .foregroundStyle(theme.lockInk)
            }
            Text("その日のロックをすべてクリアした連続日数")
                .font(.caption)
                .foregroundStyle(theme.lockSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func miniStat(value: Int, unit: String, label: String) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(value)")
                    .font(.title3.weight(.bold).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(theme.lockInk)
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(theme.lockSecondaryText)
            }
            Text(label)
                .font(.caption2)
                .foregroundStyle(theme.lockSecondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func stampCell(_ day: StampDay) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.stampRadius, style: .continuous)
        let isSelected = selectedDayID == day.id
        let visual = ZStack {
            switch day.state {
            case .proved:
                shape.fill(theme.accent)
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.accentForeground)
            case .escaped:
                shape.fill(theme.escapeStampFill)
                Image(systemName: "minus")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.escapeStampText)
            case .inProgress:
                shape.fill(theme.accentSoft)
                Text("\(day.dayNumber)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(theme.accentText)
            case .empty:
                if day.isFuture {
                    Text("\(day.dayNumber)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(theme.lockMutedText.opacity(0.38))
                } else {
                    shape.strokeBorder(theme.emptyStampBorder, lineWidth: 1)
                    Text("\(day.dayNumber)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(theme.lockMutedText)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay {
            if isSelected {
                shape.strokeBorder(theme.accentText, lineWidth: 2.5)
            } else if day.isToday {
                // Use high-contrast lockInk border so today's stamp ring is always distinct even on filled accent
                shape.strokeBorder(theme.lockInk, lineWidth: 2)
            }
        }

        if day.state != .empty {
            Button {
                onSelectDay(day.id)
            } label: {
                visual
                    .contentShape(shape)
            }
            .buttonStyle(AppTactileButtonStyle(scale: 0.92))
            .accessibilityLabel("\(day.dayNumber)日、\(stampAccessibility(day.state))")
            .accessibilityHint("ダブルタップでこの日の記録を表示")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            visual
                .accessibilityLabel(day.isFuture ? "\(day.dayNumber)日、これからの日付" : "\(day.dayNumber)日、\(stampAccessibility(day.state))")
        }
    }

    private func stampAccessibility(_ state: StampState) -> String {
        switch state {
        case .proved: return "全クリア"
        case .escaped: return "リタイアあり"
        case .inProgress: return "進行中"
        case .empty: return "記録なし"
        }
    }
}

private struct TodoHistoryDayCard: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isExpanded = false

    let record: TodoDayRecord
    let isHighlighted: Bool
    private let relativeBadge: String?
    private let isTodayRecord: Bool
    private let formattedDate: String
    private let escapes: Int
    private let achievedCount: Int
    private let ratio: Double
    private let isAllClean: Bool
    private let breakdownRows: [BreakdownRow]

    private struct BreakdownRow: Identifiable {
        let id: UUID
        let title: String
        let statusLabel: String
        let icon: String
        let isPositive: Bool
        let isWarning: Bool
        let sortRank: Int
        let timestamp: Date
    }

    init(
        record: TodoDayRecord,
        todayDayKey: DayKey,
        todoTitles: [UUID: String],
        todaySnapshots: [TodoItemSnapshot] = [],
        isHighlighted: Bool = false
    ) {
        self.record = record
        self.isHighlighted = isHighlighted

        let calendar = Calendar.autoupdatingCurrent
        let isToday = record.day == todayDayKey
        self.isTodayRecord = isToday
        if isToday {
            self.relativeBadge = "今日"
        } else if let todayStart = todayDayKey.startOfDay(in: calendar),
                  let yesterday = calendar.date(byAdding: .day, value: -1, to: todayStart),
                  DayKey(yesterday, calendar: calendar) == record.day {
            self.relativeBadge = "昨日"
        } else {
            self.relativeBadge = nil
        }

        // Include year automatically when the record is from a different calendar year
        let todayYear = String(todayDayKey.value.prefix(4))
        let recordYear = String(record.day.value.prefix(4))
        self.formattedDate = recordYear != todayYear
            ? "\(recordYear)年\(Fmt.day(record.day))"
            : Fmt.day(record.day)

        var itemEscapes = 0
        var escapedItems = 0
        var rows: [BreakdownRow] = []
        let liveById = Dictionary(uniqueKeysWithValues: todaySnapshots.map { ($0.id, $0) })
        rows.reserveCapacity(max(record.items.count, todaySnapshots.count))
        var seenIds = Set<UUID>()

        for progress in record.items.values {
            seenIds.insert(progress.todoId)
            itemEscapes += progress.escapeCount
            if progress.completionMethod == .escape {
                escapedItems += 1
            }
            let title = liveById[progress.todoId]?.item.title ?? todoTitles[progress.todoId] ?? "削除済みの予定"
            if let completedAt = progress.completedAt {
                switch progress.completionMethod {
                case .photo:
                    rows.append(BreakdownRow(
                        id: progress.todoId,
                        title: title,
                        statusLabel: "写真クリア",
                        icon: "checkmark.circle.fill",
                        isPositive: true,
                        isWarning: false,
                        sortRank: 0,
                        timestamp: completedAt
                    ))
                case .timer:
                    rows.append(BreakdownRow(
                        id: progress.todoId,
                        title: title,
                        statusLabel: "タイマークリア",
                        icon: "timer",
                        isPositive: true,
                        isWarning: false,
                        sortRank: 0,
                        timestamp: completedAt
                    ))
                case .escape:
                    rows.append(BreakdownRow(
                        id: progress.todoId,
                        title: title,
                        statusLabel: "リタイア",
                        icon: "minus.circle.fill",
                        isPositive: false,
                        isWarning: true,
                        sortRank: 1,
                        timestamp: completedAt
                    ))
                case nil:
                    rows.append(BreakdownRow(
                        id: progress.todoId,
                        title: title,
                        statusLabel: "達成",
                        icon: "checkmark.circle.fill",
                        isPositive: true,
                        isWarning: false,
                        sortRank: 0,
                        timestamp: completedAt
                    ))
                }
            } else if progress.escapeCount > 0 {
                rows.append(BreakdownRow(
                    id: progress.todoId,
                    title: title,
                    statusLabel: "リタイア \(progress.escapeCount)回",
                    icon: "minus.circle.fill",
                    isPositive: false,
                    isWarning: true,
                    sortRank: 1,
                    timestamp: progress.firstActionAt ?? .distantFuture
                ))
            } else {
                let liveState = liveById[progress.todoId]?.state
                let (label, iconName): (String, String) = {
                    switch liveState {
                    case .timerRunning: return ("計測中", "timer")
                    case .plainActive: return ("ロック中", "lock.fill")
                    case .escapeWaiting: return ("3分待ち中", "clock")
                    default: return ("未完了", "circle")
                    }
                }()
                rows.append(BreakdownRow(
                    id: progress.todoId,
                    title: title,
                    statusLabel: label,
                    icon: iconName,
                    isPositive: false,
                    isWarning: false,
                    sortRank: 2,
                    timestamp: progress.firstActionAt ?? .distantFuture
                ))
            }
        }

        if isToday {
            for snap in todaySnapshots where !seenIds.contains(snap.id) {
                let (label, iconName): (String, String) = {
                    switch snap.state {
                    case .timerRunning: return ("計測中", "timer")
                    case .plainActive: return ("ロック中", "lock.fill")
                    case .escapeWaiting: return ("3分待ち中", "clock")
                    case .locked: return ("ロック中", "lock.fill")
                    case .upcoming: return ("予定", "clock")
                    case .plainFinished: return ("完了", "checkmark.circle.fill")
                    case .completed: return ("達成", "checkmark.circle.fill")
                    }
                }()
                rows.append(BreakdownRow(
                    id: snap.id,
                    title: snap.item.title,
                    statusLabel: label,
                    icon: iconName,
                    isPositive: false,
                    isWarning: false,
                    sortRank: 2,
                    timestamp: .distantFuture
                ))
            }
        }

        rows.sort { lhs, rhs in
            if lhs.sortRank != rhs.sortRank { return lhs.sortRank < rhs.sortRank }
            if lhs.timestamp != rhs.timestamp { return lhs.timestamp < rhs.timestamp }
            return lhs.title < rhs.title
        }

        let totalEscapes = record.dayEscapeCount + itemEscapes
        let achieved = max(0, record.completedCount - escapedItems)
        self.escapes = totalEscapes
        self.achievedCount = achieved
        self.ratio = record.totalScheduledCount > 0
            ? min(1, Double(achieved) / Double(record.totalScheduledCount))
            : 0
        self.isAllClean = record.totalScheduledCount > 0
            && record.completedCount >= record.totalScheduledCount
            && record.dayEscapedAt == nil
            && totalEscapes == 0
        self.breakdownRows = rows
        self._isExpanded = State(initialValue: isHighlighted && rows.count > 3)
    }

    var body: some View {
        let rows = breakdownRows
        let visibleRows = isExpanded ? rows : Array(rows.prefix(3))
        let sheetShape = RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous)

        VStack(alignment: .leading, spacing: 8) {
            // Open date section header on the atmospheric canvas so every day is unmistakable at a glance
            dayHeader
                .padding(.horizontal, 4)

            // Compact inset sheet strictly for that single day's bar & items
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Capsule()
                        .fill(theme.lockRingTrack)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(isAllClean ? theme.accent : (ratio > 0 ? theme.accent.opacity(0.8) : theme.warning))
                                .scaleEffect(x: ratio > 0 ? max(0.03, ratio) : 0, y: 1, anchor: .leading)
                        }
                        .clipShape(Capsule())
                        .frame(height: 5)
                        .accessibilityHidden(true)

                    if escapes > 0 || record.dayEscapedAt != nil {
                        HStack(spacing: 12) {
                            if escapes > 0 {
                                Label("リタイア \(escapes)回", systemImage: "minus.circle")
                                    .foregroundStyle(theme.warning)
                            }
                            if record.dayEscapedAt != nil {
                                Text("一括リタイアあり")
                                    .foregroundStyle(theme.warning)
                            }
                        }
                        .font(.caption.weight(.medium).monospacedDigit())
                    }
                }

                if !rows.isEmpty {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(visibleRows) { row in
                            HStack(spacing: 8) {
                                Image(systemName: row.icon)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(
                                        row.isPositive ? theme.accentText :
                                        row.isWarning ? theme.warning : theme.lockMutedText
                                    )
                                    .frame(width: 14)

                                Text(row.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(theme.lockInk)
                                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)

                                Spacer(minLength: 6)

                                Text(row.statusLabel)
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(
                                        row.isPositive ? theme.accentText :
                                        row.isWarning ? theme.warning : theme.lockSecondaryText
                                    )
                            }
                        }

                        if rows.count > 3 {
                            Button {
                                Haptics.selection()
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                    isExpanded.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(isExpanded ? "折りたたむ" : "ほか \(rows.count - 3)件を見る")
                                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                        .font(.caption2.weight(.semibold))
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(theme.accentText)
                                .frame(minHeight: theme.minTouchTarget)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    Text("達成 \(achievedCount) / \(record.totalScheduledCount)件")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(theme.lockSecondaryText)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                sheetShape.fill(
                    isHighlighted
                        ? theme.surfaceFill(reduceTransparency: reduceTransparency)
                        : theme.surfaceFill(reduceTransparency: reduceTransparency)
                )
            )
            .overlay(
                sheetShape.fill(isHighlighted ? theme.accentSoft.opacity(0.32) : .clear)
                    .allowsHitTesting(false)
            )
            .overlay(
                sheetShape.strokeBorder(
                    isHighlighted ? theme.accent : theme.lockSurfaceBorder,
                    lineWidth: isHighlighted ? 1.5 : 1
                )
            )
        }
        .onChange(of: isHighlighted) { _, highlighted in
            if highlighted && breakdownRows.count > 3 {
                isExpanded = true
            }
        }
    }

    @ViewBuilder
    private var dayHeader: some View {
        let titleGroup = HStack(alignment: .center, spacing: 6) {
            if let relativeBadge {
                Text(relativeBadge)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(isTodayRecord ? theme.accentForeground : theme.lockSecondaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        isTodayRecord ? theme.accent : theme.lockRingTrack,
                        in: Capsule()
                    )
            }
            Text(formattedDate)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(isHighlighted ? theme.accentText : theme.lockInk)
        }

        let statusBadge = Group {
            if isAllClean {
                Label("全クリア", systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.accentText)
            } else {
                Text("\(achievedCount) / \(record.totalScheduledCount) 達成")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(theme.lockSecondaryText)
            }
        }

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                titleGroup
                statusBadge
            }
        } else {
            HStack(alignment: .center, spacing: 8) {
                titleGroup
                Spacer(minLength: 8)
                statusBadge
            }
        }
    }
}

// MARK: - Editorial Achievement Share Card Sheet

private struct ProgressShareSheet: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let summary: StreakStampSummary
    let todayAchieved: Int
    let todayTotal: Int

    @State private var renderedImage: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    ShareProgressCardCanvas(
                        theme: theme,
                        summary: summary,
                        todayAchieved: todayAchieved,
                        todayTotal: todayTotal
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(theme.lockSurfaceBorder, lineWidth: 1)
                    )

                    if let renderedImage {
                        let image = Image(uiImage: renderedImage)
                        ShareLink(
                            item: image,
                            preview: SharePreview(
                                "ProveLock \(summary.proofStreak)日連続クリア",
                                image: image
                            )
                        ) {
                            WideLabel(title: "画像を保存・シェアする", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(AppPrimaryButtonStyle())
                    } else {
                        ProgressView()
                            .padding(.vertical, 12)
                    }

                    Text("名前や個別のTo-Do名は含まれず、連続日数とスタンプ実績だけが画像化されます。")
                        .font(.caption)
                        .foregroundStyle(theme.lockSecondaryText)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(LockAtmosphereBackground())
            .navigationTitle("達成カードをシェア")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
            .task {
                renderShareImage()
            }
        }
    }

    @MainActor
    private func renderShareImage() {
        let card = ShareProgressCardCanvas(
            theme: theme,
            summary: summary,
            todayAchieved: todayAchieved,
            todayTotal: todayTotal
        )
        .frame(width: 360)
        .environment(\.appTheme, theme)

        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}

private struct ShareProgressCardCanvas: View {
    let theme: AppTheme
    let summary: StreakStampSummary
    let todayAchieved: Int
    let todayTotal: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("PROVELOCK")
                    .font(.caption.weight(.heavy))
                    .tracking(2.4)
                    .foregroundStyle(theme.accentText)
                Spacer()
                Text(summary.todayID.replacingOccurrences(of: "-", with: "."))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(theme.lockSecondaryText)
            }

            HStack(alignment: .center, spacing: 16) {
                PadlockMascotView(
                    expression: summary.proofStreak > 0 ? .unlockedProof : .welcome,
                    size: 82
                )
                VStack(alignment: .leading, spacing: 4) {
                    Text("STREAK")
                        .font(.caption2.weight(.bold))
                        .tracking(1.6)
                        .foregroundStyle(theme.lockMutedText)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(summary.proofStreak)")
                            .font(.system(size: 52, weight: .bold).monospacedDigit())
                            .foregroundStyle(theme.accentText)
                        Text("日連続")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(theme.lockInk)
                    }
                    if todayTotal > 0 {
                        Text("今日の達成 \(todayAchieved) / \(todayTotal)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(theme.lockSecondaryText)
                    }
                }
            }

            HStack(spacing: 10) {
                statPill(title: "最高連続", value: "\(summary.bestStreak)日")
                statPill(title: "全クリアした日", value: "\(summary.completedDaysCount)日")
                let rate = summary.recent14TrackedCount > 0
                    ? Int((Double(summary.recent14ClearedCount) / Double(summary.recent14TrackedCount) * 100).rounded())
                    : 0
                statPill(title: "14日全クリア率", value: "\(rate)%")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("LAST 14 DAYS")
                    .font(.caption2.weight(.bold))
                    .tracking(1.4)
                    .foregroundStyle(theme.lockMutedText)
                HStack(spacing: 4) {
                    ForEach(summary.recent14Days) { day in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(miniFill(for: day.state))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(day.state == .empty ? theme.emptyStampBorder : .clear, lineWidth: 1)
                            )
                            .frame(height: 18)
                    }
                }
            }
        }
        .padding(24)
        .background(
            ZStack {
                LinearGradient(colors: [theme.lockBackgroundTop, theme.lockBackgroundBottom], startPoint: .top, endPoint: .bottom)
                LinearGradient(
                    colors: [theme.accent.opacity(0.14), .clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        )
    }

    private func statPill(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(theme.lockSecondaryText)
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(theme.lockInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(theme.lockSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.lockSurfaceBorder, lineWidth: 1)
        )
    }

    private func miniFill(for state: StreakStampSummary.StampState) -> Color {
        switch state {
        case .proved: return theme.accent
        case .escaped: return theme.escapeStampFill
        case .inProgress: return theme.accentSoft
        case .empty: return .clear
        }
    }
}
