import LockCore
import SwiftUI

struct RulesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var editorMode: RuleEditorView.Mode?
    @State private var pendingDeleteItem: TodoItem?
    @State private var isModeExpanded = false
    @State private var dailyStartDate: Date = RulesView.makeDate(from: TimeOfDay(hour: 7, minute: 0))

    private static let mondayFirstWeekdays: [Weekday] = [
        .monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday
    ]

    private var compactModeSummary: String {
        switch model.config.mode {
        case .allDaily:
            return "一括クリア · \(Fmt.paddedTime(model.config.dailyStartTime))〜"
        case .perTodo:
            return "時間帯別ロック"
        }
    }

    private var sortedRecurringItems: [TodoItem] {
        sortForSchedule(model.recurringItems)
    }

    private var sortedOneOffItems: [TodoItem] {
        sortForSchedule(model.oneOffItems)
    }

    private var enabledItemsCount: Int {
        model.config.items.filter(\.isEnabled).count
    }

    private var todayScheduledCount: Int {
        model.snapshot.totalCount
    }

    private var todayWeekday: Weekday {
        let raw = Calendar.autoupdatingCurrent.component(.weekday, from: Date())
        return Weekday(rawValue: raw) ?? .monday
    }

    private var earliestEnabledStartTime: TimeOfDay? {
        let enabled = model.config.items.filter(\.isEnabled)
        guard !enabled.isEmpty else { return nil }
        return enabled.map { effectiveStartTime(for: $0) }.min()
    }

    private func effectiveStartTime(for item: TodoItem) -> TimeOfDay {
        if case .plain = item.proof {
            return item.startTime
        }
        if model.config.mode == .allDaily {
            return model.config.dailyStartTime
        }
        return item.startTime
    }

    private func sortForSchedule(_ items: [TodoItem]) -> [TodoItem] {
        items.sorted { lhs, rhs in
            if lhs.isEnabled != rhs.isEnabled {
                return lhs.isEnabled
            }
            let lt = effectiveStartTime(for: lhs)
            let rt = effectiveStartTime(for: rhs)
            if lt != rt {
                return lt < rt
            }
            return lhs.title < rhs.title
        }
    }

    private static func makeDate(from time: TimeOfDay) -> Date {
        let cal = Calendar.autoupdatingCurrent
        var comps = cal.dateComponents([.year, .month, .day], from: Date())
        comps.hour = time.hour
        comps.minute = time.minute
        comps.second = 0
        return cal.date(from: comps) ?? Date()
    }

    private static func timeOfDay(from date: Date) -> TimeOfDay {
        let comps = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
        return TimeOfDay(hour: comps.hour ?? 7, minute: comps.minute ?? 0)
    }

    private func syncDailyStartDateFromModel() {
        let current = Self.timeOfDay(from: dailyStartDate)
        if current != model.config.dailyStartTime {
            dailyStartDate = Self.makeDate(from: model.config.dailyStartTime)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    scheduleOverviewHeader

                    if let notice = model.guardNotice {
                        guardNoticeBanner(notice)
                    }

                    lockModeCard

                    recurringSection

                    oneOffSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 32)
            }
            .background(LockAtmosphereBackground())
            .navigationTitle("予定・習慣")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.selection()
                        editorMode = .createRecurring
                    } label: {
                        Label("ルールを追加", systemImage: "plus")
                    }
                }
            }
            .onAppear {
                syncDailyStartDateFromModel()
                consumePendingModeExpansionIfNeeded()
            }
            .onChange(of: model.config.dailyStartTime) { _, _ in
                syncDailyStartDateFromModel()
            }
            .onChange(of: dailyStartDate) { _, newDate in
                guard !model.isConfigEditBlocked else { return }
                let tod = Self.timeOfDay(from: newDate)
                guard tod != model.config.dailyStartTime else { return }
                _ = model.updateDailySchedule(startTime: tod, unlock: model.config.dailyUnlock)
            }
            .onChange(of: model.expandLockModeOnRulesAppear) { _, _ in
                consumePendingModeExpansionIfNeeded()
            }
            .onChange(of: model.isConfigEditBlocked) { _, blocked in
                if blocked && isModeExpanded {
                    isModeExpanded = false
                }
            }
            .sheet(item: $editorMode, onDismiss: { model.refresh() }) { mode in
                RuleEditorView(mode: mode)
            }
            .confirmationDialog(
                pendingDeleteItem.map { "「\($0.title)」を削除しますか？" } ?? "",
                isPresented: Binding(
                    get: { pendingDeleteItem != nil },
                    set: { if !$0 { pendingDeleteItem = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let item = pendingDeleteItem {
                    Button("削除する", role: .destructive) {
                        Haptics.selection()
                        _ = model.deleteTodo(id: item.id)
                        pendingDeleteItem = nil
                    }
                }
                Button("キャンセル", role: .cancel) {
                    pendingDeleteItem = nil
                }
            } message: {
                Text("この操作は取り消せません。")
            }
        }
    }

    // MARK: - Open Editorial Schedule Overview (Directly on Atmospheric Canvas)

    private var scheduleOverviewHeader: some View {
        let timingLabel: String = {
            if model.config.mode == .allDaily {
                return "一括開始"
            }
            return "最初のロック"
        }()

        let timingValue: String = {
            if model.config.mode == .allDaily {
                return Fmt.paddedTime(model.config.dailyStartTime)
            }
            if let earliest = earliestEnabledStartTime {
                return Fmt.paddedTime(earliest)
            }
            return "—"
        }()

        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    todayCountHero
                    HStack(spacing: 18) {
                        overviewMiniStat(value: "\(enabledItemsCount)件", label: "有効ルール", emphasize: false)
                        overviewMiniStat(value: timingValue, label: timingLabel, emphasize: true)
                    }
                }
            } else {
                HStack(alignment: .bottom, spacing: 12) {
                    todayCountHero
                    Spacer(minLength: 8)
                    HStack(spacing: 16) {
                        overviewMiniStat(value: "\(enabledItemsCount)件", label: "有効ルール", emphasize: false)
                        overviewMiniStat(value: timingValue, label: timingLabel, emphasize: true)
                    }
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    private var todayCountHero: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("今日の予定")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.lockSecondaryText)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(todayScheduledCount)")
                    .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(theme.lockInk)
                    .contentTransition(.numericText())
                Text("件")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.lockSecondaryText)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("今日の予定 \(todayScheduledCount)件")
    }

    private func overviewMiniStat(value: String, label: String, emphasize: Bool) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(emphasize ? theme.accentText : theme.lockInk)
                .contentTransition(.numericText())
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(theme.lockMutedText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label) \(value)")
    }

    // MARK: - Guard Notice & Lock Mode Card

    private func guardNoticeBanner(_ notice: String) -> some View {
        InsetSection(
            fill: theme.warningSoft,
            borderColor: theme.warning.opacity(0.35)
        ) {
            HStack(spacing: 10) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(theme.warning)
                    .accessibilityHidden(true)
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(theme.lockInk)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button {
                    model.guardNotice = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.lockSecondaryText)
                        .frame(minWidth: theme.minTouchTarget, minHeight: theme.minTouchTarget)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("閉じる")
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
        }
    }

    private var lockModeCard: some View {
        InsetSection {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    Haptics.selection()
                    if model.isConfigEditBlocked {
                        model.guardNotice = "ロック中はロック方式を変更できません。"
                    } else {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
                            isModeExpanded.toggle()
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: model.isConfigEditBlocked ? "lock.fill" : "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(model.isConfigEditBlocked ? theme.warning : theme.accentText)
                            .frame(width: 32, height: 32)
                            .background(
                                model.isConfigEditBlocked ? theme.warningSoft : theme.accentSoft,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("ロック方式")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.lockSecondaryText)
                            Text(compactModeSummary)
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(theme.lockInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }

                        Spacer(minLength: 6)

                        if model.isConfigEditBlocked {
                            StatusPill(
                                title: "ロック中",
                                foreground: theme.warning,
                                background: theme.warningSoft
                            )
                        } else {
                            HStack(spacing: 4) {
                                Text(isModeExpanded ? "閉じる" : "変更")
                                    .font(.caption.weight(.semibold))
                                Image(systemName: isModeExpanded ? "chevron.up" : "chevron.down")
                                    .font(.caption2.weight(.bold))
                            }
                            .foregroundStyle(theme.accentText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(theme.accentSoft, in: Capsule())
                        }
                    }
                    .frame(minHeight: theme.minTouchTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("ロック方式、現在は\(compactModeSummary)")
                .accessibilityHint(model.isConfigEditBlocked ? "ロック中は変更できません" : "ダブルタップでロック方式の設定を開閉")

                if isModeExpanded && !model.isConfigEditBlocked {
                    Rectangle()
                        .fill(theme.lockSurfaceBorder)
                        .frame(height: 1)

                    VStack(spacing: 10) {
                        lockModeOptionCard(
                            mode: .allDaily,
                            title: "一括クリア",
                            description: "指定時刻からロックし、その日の全To-Doを証明すると解除されます。"
                        )
                        lockModeOptionCard(
                            mode: .perTodo,
                            title: "時間帯別ロック",
                            description: "各To-Doの開始時刻ごとにロックし、証明すると次のTo-Doまで解除されます。"
                        )
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        } footer: {
            if model.isConfigEditBlocked {
                Label("ロック中は既存ルールの編集・削除とモード切替ができません（新規追加は可能です）。", systemImage: "lock.shield.fill")
                    .font(.caption)
                    .foregroundStyle(theme.warning)
            } else if model.isLockActive && model.developerEditWhileLocked {
                Label("開発者モードON：ロック中も編集・削除可", systemImage: "hammer.fill")
                    .font(.caption)
                    .foregroundStyle(theme.accentText)
            }
        }
    }

    private func lockModeOptionCard(
        mode: LockMode,
        title: String,
        description: String
    ) -> some View {
        let isSelected = model.config.mode == mode
        let cardShape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                guard model.config.mode != mode else { return }
                Haptics.selection()
                withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86)) {
                    _ = model.setLockMode(mode)
                }
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? theme.accentText : theme.lockMutedText)
                        .contentTransition(.symbolEffect(.replace))
                        .padding(.top, 1)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.subheadline.weight(isSelected ? .bold : .semibold))
                            .foregroundStyle(theme.lockInk)
                        Text(description)
                            .font(.caption)
                            .foregroundStyle(theme.lockSecondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title)、\(description)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if mode == .allDaily && isSelected {
                Rectangle()
                    .fill(theme.accent.opacity(0.20))
                    .frame(height: 1)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "clock.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.accentText)
                            .accessibilityHidden(true)
                        Text("1日のロック開始時刻")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(theme.lockInk)
                        Spacer(minLength: 8)
                        DatePicker("1日のロック開始時刻", selection: $dailyStartDate, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .tint(theme.accent)
                    }
                    .frame(minHeight: 36)

                    HStack(spacing: 6) {
                        dailyStartPresetChip(hour: 6, minute: 0)
                        dailyStartPresetChip(hour: 7, minute: 0)
                        dailyStartPresetChip(hour: 8, minute: 0)
                        dailyStartPresetChip(hour: 9, minute: 0)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isSelected ? theme.accentSoft : theme.lockBackgroundTop.opacity(0.55),
            in: cardShape
        )
        .overlay(
            cardShape.strokeBorder(
                isSelected ? theme.accent : theme.lockSurfaceBorder,
                lineWidth: isSelected ? 1.5 : 1
            )
        )
    }

    private func dailyStartPresetChip(hour: Int, minute: Int) -> some View {
        let preset = TimeOfDay(hour: hour, minute: minute)
        let isActive = model.config.dailyStartTime == preset
        let label = Fmt.paddedTime(preset)

        return Button {
            guard !model.isConfigEditBlocked, model.config.dailyStartTime != preset else { return }
            Haptics.selection()
            dailyStartDate = Self.makeDate(from: preset)
            _ = model.updateDailySchedule(startTime: preset, unlock: model.config.dailyUnlock)
        } label: {
            Text(label)
                .font(.caption.weight(isActive ? .bold : .semibold).monospacedDigit())
                .foregroundStyle(isActive ? theme.primaryButtonForeground : theme.lockSecondaryText)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(
                    isActive ? theme.primaryButtonBackground : theme.surfaceFill(reduceTransparency: true),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isActive ? Color.clear : theme.lockSurfaceBorder,
                            lineWidth: 1
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(AppTactileButtonStyle(scale: 0.96))
        .accessibilityLabel("開始時刻を\(label)に設定")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    // MARK: - Recurring Habits Section

    private var recurringSection: some View {
        let items = sortedRecurringItems
        return InsetSection {
            if items.isEmpty {
                VStack(spacing: 14) {
                    PadlockMascotView(expression: .welcome, size: 54, animate: false)

                    VStack(spacing: 4) {
                        Text("まだ習慣が登録されていません")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(theme.lockInk)
                        Text("毎日の勉強・筋トレ・読書などを登録すると、決まった時刻に自動でロックが動きます。")
                            .font(.caption)
                            .foregroundStyle(theme.lockSecondaryText)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        Haptics.selection()
                        editorMode = .createRecurring
                    } label: {
                        WideLabel(title: "最初の習慣を追加", systemImage: "plus")
                    }
                    .buttonStyle(AppPrimaryButtonStyle())
                }
                .padding(20)
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        InsetRowDivider()
                    }
                    timelineRuleRow(item)
                }
            }
        } header: {
            sectionHeader(
                title: "習慣（くり返し）",
                count: items.count,
                showAddButton: !items.isEmpty,
                addMode: .createRecurring
            )
        }
    }

    // MARK: - One-Off Section

    private var oneOffSection: some View {
        let items = sortedOneOffItems
        return InsetSection {
            if items.isEmpty {
                Button {
                    Haptics.selection()
                    editorMode = .createOneOff(day: model.todayDayKey)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "calendar.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.accentText)
                            .frame(width: 34, height: 34)
                            .background(theme.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("今日だけのTo-Doを追加")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.lockInk)
                            Text("単発タスクや今日の集中ブロック")
                                .font(.caption)
                                .foregroundStyle(theme.lockSecondaryText)
                        }

                        Spacer(minLength: 8)

                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(theme.accentText)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(AppTactileButtonStyle(scale: 0.985))
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        InsetRowDivider()
                    }
                    timelineRuleRow(item)
                }
            }
        } header: {
            sectionHeader(
                title: "今日だけのTo-Do",
                count: items.count,
                showAddButton: !items.isEmpty,
                addMode: .createOneOff(day: model.todayDayKey)
            )
        }
    }

    private func sectionHeader(
        title: String,
        count: Int,
        showAddButton: Bool,
        addMode: RuleEditorView.Mode
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(theme.lockInk)

            if count > 0 {
                Text("\(count)件")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(theme.lockMutedText)
            }

            Spacer(minLength: 8)

            if showAddButton {
                Button {
                    Haptics.selection()
                    editorMode = addMode
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                            .font(.caption2.weight(.bold))
                        Text("追加")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(theme.accentText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title)を追加")
            }
        }
    }

    // MARK: - Timeline-Anchored Rule Row

    private func proofBadgeSymbol(_ proof: ProofKind) -> String {
        switch proof {
        case .photo: return "camera.fill"
        case .timer: return "timer"
        case .plain: return "clock.fill"
        }
    }

    private func compactProofLabel(_ proof: ProofKind) -> String {
        switch proof {
        case .photo: return "写真"
        case let .timer(minutes): return "\(minutes)分"
        case let .plain(until): return "〜\(Fmt.time(until))"
        }
    }

    private func timelineRuleRow(_ item: TodoItem) -> some View {
        let startTime = effectiveStartTime(for: item)
        let usesDailyStart: Bool = {
            if case .plain = item.proof { return false }
            return model.config.mode == .allDaily
        }()

        return HStack(alignment: .center, spacing: 4) {
            Button {
                Haptics.selection()
                if model.isConfigEditBlocked {
                    model.guardNotice = "ロック中は既存ルールを編集できません。"
                } else {
                    editorMode = .edit(item)
                }
            } label: {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text(Fmt.paddedTime(startTime))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(item.isEnabled ? theme.lockInk : theme.lockMutedText)
                            proofMicroPill(item.proof, enabled: item.isEnabled)
                            if usesDailyStart {
                                Text("一括")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(theme.lockSecondaryText)
                            }
                        }

                        rowTitleAndMeta(item, showVisualWeekdays: false)
                    }
                    .padding(.leading, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget, alignment: .leading)
                    .contentShape(Rectangle())
                } else {
                    HStack(alignment: .center, spacing: 12) {
                        // Left Time Rail
                        VStack(alignment: .leading, spacing: 5) {
                            Text(Fmt.paddedTime(startTime))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(item.isEnabled ? theme.lockInk : theme.lockMutedText)
                            proofMicroPill(item.proof, enabled: item.isEnabled)
                        }
                        .frame(width: 68, alignment: .leading)

                        // Crisp 36pt architectural timeline hairline
                        Rectangle()
                            .fill(theme.lockSurfaceBorder)
                            .frame(width: 1, height: 36)

                        // Content Column
                        rowTitleAndMeta(item, showVisualWeekdays: true)

                        Spacer(minLength: 4)
                    }
                    .padding(.leading, 16)
                    .padding(.vertical, 13)
                    .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)

            if model.isConfigEditBlocked {
                Image(systemName: "lock.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.lockMutedText)
                    .padding(.trailing, 16)
                    .accessibilityHidden(true)
            } else {
                Menu {
                    Button {
                        Haptics.selection()
                        editorMode = .edit(item)
                    } label: {
                        Label("編集", systemImage: "pencil")
                    }
                    Button {
                        toggleEnabled(item)
                    } label: {
                        Label(
                            item.isEnabled ? "オフにする" : "オンにする",
                            systemImage: item.isEnabled ? "pause.circle" : "play.circle"
                        )
                    }
                    Divider()
                    Button(role: .destructive) {
                        Haptics.selection()
                        pendingDeleteItem = item
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.lockSecondaryText)
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .padding(.trailing, 6)
                .accessibilityLabel("\(item.title)の操作メニュー")
            }
        }
        .opacity(item.isEnabled ? 1.0 : 0.58)
        .contextMenu {
            if !model.isConfigEditBlocked {
                Button {
                    Haptics.selection()
                    editorMode = .edit(item)
                } label: {
                    Label("編集", systemImage: "pencil")
                }
                Button {
                    toggleEnabled(item)
                } label: {
                    Label(
                        item.isEnabled ? "オフにする" : "オンにする",
                        systemImage: item.isEnabled ? "pause.circle" : "play.circle"
                    )
                }
                Button(role: .destructive) {
                    Haptics.selection()
                    pendingDeleteItem = item
                } label: {
                    Label("削除", systemImage: "trash")
                }
            }
        }
    }

    private func proofMicroPill(_ proof: ProofKind, enabled: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: proofBadgeSymbol(proof))
                .font(.system(size: 9, weight: .bold))
            Text(compactProofLabel(proof))
                .font(.caption2.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(enabled ? theme.accentText : theme.lockMutedText)
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(
            enabled ? theme.accentSoft : theme.lockRingTrack,
            in: Capsule()
        )
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func rowTitleAndMeta(_ item: TodoItem, showVisualWeekdays: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(item.title)
                    .font(.body.weight(item.isEnabled ? .semibold : .medium))
                    .foregroundStyle(item.isEnabled ? theme.lockInk : theme.lockSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if !item.isEnabled {
                    StatusPill(
                        title: "オフ",
                        foreground: theme.lockSecondaryText,
                        background: theme.lockRingTrack
                    )
                }
            }

            switch item.schedule {
            case let .recurring(weekdays):
                if showVisualWeekdays {
                    weekdayMiniStrip(weekdays, enabled: item.isEnabled)
                } else {
                    Text(Fmt.weekdays(weekdays))
                        .font(.caption)
                        .foregroundStyle(theme.lockSecondaryText)
                }
            case let .oneOff(day):
                HStack(spacing: 6) {
                    Text(Fmt.schedule(.oneOff(day: day), today: model.todayDayKey))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(day == model.todayDayKey ? theme.accentText : theme.lockSecondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            day == model.todayDayKey ? theme.accentSoft : theme.lockRingTrack,
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                        )
                    Text(Fmt.proof(item.proof))
                        .font(.caption)
                        .foregroundStyle(theme.lockSecondaryText)
                        .lineLimit(1)
                }
            }

            if let hint = item.trimmedPhotoHint {
                HStack(spacing: 4) {
                    Image(systemName: "camera.viewfinder")
                        .font(.caption2)
                        .foregroundStyle(theme.lockMutedText)
                        .accessibilityHidden(true)
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(theme.lockSecondaryText)
                        .lineLimit(1)
                }
            }
        }
    }

    private func weekdayMiniStrip(_ weekdays: Set<Weekday>, enabled: Bool) -> some View {
        HStack(spacing: 3) {
            ForEach(Self.mondayFirstWeekdays, id: \.self) { day in
                let isActive = weekdays.contains(day)
                let isToday = day == todayWeekday
                Text(Fmt.symbol(day))
                    .font(.system(size: 10, weight: isActive ? .bold : .medium))
                    .foregroundStyle(
                        isActive
                            ? (enabled ? theme.accentText : theme.lockSecondaryText)
                            : theme.lockMutedText.opacity(0.45)
                    )
                    .frame(width: 19, height: 19)
                    .background(
                        isActive
                            ? (enabled ? theme.accentSoft : theme.lockRingTrack)
                            : Color.clear,
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(
                                isToday && isActive && enabled ? theme.accent.opacity(0.45) : Color.clear,
                                lineWidth: 1
                            )
                    )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Fmt.weekdays(weekdays))
    }

    // MARK: - Actions

    private func consumePendingModeExpansionIfNeeded() {
        guard model.expandLockModeOnRulesAppear else { return }
        model.expandLockModeOnRulesAppear = false
        guard !model.isConfigEditBlocked else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
            isModeExpanded = true
        }
    }

    private func toggleEnabled(_ item: TodoItem) {
        Haptics.selection()
        var updated = item
        updated.isEnabled.toggle()
        _ = model.updateTodo(updated)
    }
}
