import LockCore
import SwiftUI

struct RulesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editorMode: RuleEditorView.Mode?
    @State private var pendingDeleteItem: TodoItem?
    @State private var isModeExpanded = false
    @State private var dailyStartDate: Date = RulesView.makeDate(from: TimeOfDay(hour: 7, minute: 0))

    private var compactModeSummary: String {
        switch model.config.mode {
        case .allDaily:
            return "一括クリア · \(Fmt.paddedTime(model.config.dailyStartTime))〜"
        case .perTodo:
            return "時間帯別"
        }
    }

    private var recurringItems: [TodoItem] { model.recurringItems }
    private var oneOffItems: [TodoItem] { model.oneOffItems }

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
                VStack(alignment: .leading, spacing: 20) {
                    if let notice = model.guardNotice {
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

                    // Compact Lock Mode Card (Unified Bordered Surface)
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
                                        .frame(width: 28, height: 28)
                                        .background(
                                            model.isConfigEditBlocked ? theme.warningSoft : theme.accentSoft,
                                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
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

                                lockModeSegmentedControl

                                if model.config.mode == .allDaily {
                                    HStack(spacing: 12) {
                                        Text("1日のロック開始時刻")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(theme.lockInk)
                                        Spacer(minLength: 8)
                                        DatePicker("1日のロック開始時刻", selection: $dailyStartDate, displayedComponents: .hourAndMinute)
                                            .labelsHidden()
                                            .tint(theme.accent)
                                    }
                                    .frame(minHeight: theme.minTouchTarget)
                                }

                                Text(model.config.mode == .allDaily
                                     ? "指定時刻からロックし、その日の全To-Doを証明すると解除されます。"
                                     : "各To-Doの開始時刻ごとにロックし、証明すると次のTo-Doまで解除されます。")
                                    .font(.caption)
                                    .foregroundStyle(theme.lockSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    } footer: {
                        if model.isConfigEditBlocked {
                            Label("ロック中は既存To-Doの編集・削除とモード切替ができません（新規追加は可能です）。", systemImage: "lock.shield.fill")
                                .font(.caption)
                                .foregroundStyle(theme.warning)
                        } else if model.isLockActive && model.developerEditWhileLocked {
                            Label("開発者モードON：ロック中も編集・削除可", systemImage: "hammer.fill")
                                .font(.caption)
                                .foregroundStyle(theme.accentText)
                        } else if !model.config.items.isEmpty {
                            Text("タップで編集 · 「…」または長押しでオン／オフや削除ができます")
                                .font(.caption)
                                .foregroundStyle(theme.lockSecondaryText)
                        }
                    }

                    // Recurring Habits Section
                    todoSection(
                        title: "習慣（くり返し）",
                        emptyMessage: "毎日の勉強・筋トレ・読書などを登録すると、自動でロックが動きます。",
                        emptyActionTitle: "最初の習慣を追加",
                        emptyActionMode: .createRecurring,
                        items: recurringItems
                    )

                    // One-off Section
                    todoSection(
                        title: "今日だけのTo-Do",
                        emptyMessage: "今日だけ片づけたいタスクや、単発の集中ブロックを追加できます。",
                        emptyActionTitle: "今日だけのTo-Doを追加",
                        emptyActionMode: .createOneOff(day: model.todayDayKey),
                        items: oneOffItems
                    )
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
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

    @ViewBuilder
    private func todoSection(
        title: String,
        emptyMessage: String,
        emptyActionTitle: String,
        emptyActionMode: RuleEditorView.Mode,
        items: [TodoItem]
    ) -> some View {
        InsetSection {
            if items.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(emptyMessage)
                        .font(.footnote)
                        .foregroundStyle(theme.lockSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        Haptics.selection()
                        editorMode = emptyActionMode
                    } label: {
                        Label(emptyActionTitle, systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.accentText)
                            .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        InsetRowDivider()
                    }
                    todoItemRow(item)
                }
            }
        } header: {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(theme.lockInk)
                Spacer()
                Text("\(items.count)件")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(theme.lockSecondaryText)
            }
        }
    }

    private var lockModeSegmentedControl: some View {
        HStack(spacing: 4) {
            lockModeSegmentButton(title: "一括クリア", mode: .allDaily)
            lockModeSegmentButton(title: "時間帯別", mode: .perTodo)
        }
        .padding(4)
        .background(theme.lockRingTrack, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func lockModeSegmentButton(title: String, mode: LockMode) -> some View {
        let isSelected = model.config.mode == mode
        return Button {
            guard model.config.mode != mode else { return }
            Haptics.selection()
            _ = model.setLockMode(mode)
        } label: {
            Text(title)
                .font(.subheadline.weight(isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? theme.primaryButtonForeground : theme.lockSecondaryText)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(
                    isSelected ? theme.primaryButtonBackground : Color.clear,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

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

    private func proofBadgeSymbol(_ proof: ProofKind) -> String {
        switch proof {
        case .photo: return "camera.fill"
        case .timer: return "timer"
        case .plain: return "clock.fill"
        }
    }

    private func todoItemRow(_ item: TodoItem) -> some View {
        let timeLabel: String = {
            if case .plain = item.proof {
                return Fmt.paddedTime(item.startTime)
            }
            if model.config.mode == .allDaily {
                return "一括 \(Fmt.paddedTime(model.config.dailyStartTime))"
            }
            return Fmt.paddedTime(item.startTime)
        }()

        let detailMetaLine: String = {
            var parts = [
                Fmt.schedule(item.schedule, today: model.todayDayKey),
                Fmt.proof(item.proof)
            ]
            if let hint = item.trimmedPhotoHint {
                parts.append("写すもの：\(hint)")
            }
            return parts.joined(separator: " · ")
        }()

        return HStack(spacing: 4) {
            Button {
                Haptics.selection()
                if model.isConfigEditBlocked {
                    model.guardNotice = "ロック中は既存ルールを編集できません。"
                } else {
                    editorMode = .edit(item)
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: proofBadgeSymbol(item.proof))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(item.isEnabled ? theme.primaryButtonForeground : theme.lockMutedText)
                        .frame(width: 36, height: 36)
                        .background(
                            item.isEnabled ? theme.primaryButtonBackground : theme.lockRingTrack,
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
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
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(timeLabel)
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(item.isEnabled ? theme.accentText : theme.lockMutedText)
                            Text("· \(detailMetaLine)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(theme.lockSecondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .padding(.leading, 16)
                .padding(.vertical, 12)
                .frame(minHeight: theme.minTouchTarget)
                .contentShape(Rectangle())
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
        .opacity(item.isEnabled ? 1.0 : 0.65)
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
}
