import LockCore
import SwiftUI

struct RulesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editorMode: RuleEditorView.Mode?
    @State private var pendingDeleteItem: TodoItem?
    @State private var isModeExpanded = false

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

    private var modeBinding: Binding<LockMode> {
        Binding(
            get: { model.config.mode },
            set: { newMode in
                Haptics.selection()
                _ = model.setLockMode(newMode)
            }
        )
    }

    private var dailyStartBinding: Binding<Date> {
        Binding(
            get: {
                let cal = Calendar.autoupdatingCurrent
                var comps = cal.dateComponents([.year, .month, .day], from: Date())
                comps.hour = model.config.dailyStartTime.hour
                comps.minute = model.config.dailyStartTime.minute
                return cal.date(from: comps) ?? Date()
            },
            set: { date in
                let cal = Calendar.autoupdatingCurrent
                let comps = cal.dateComponents([.hour, .minute], from: date)
                let tod = TimeOfDay(hour: comps.hour ?? 7, minute: comps.minute ?? 0)
                _ = model.updateDailySchedule(startTime: tod, unlock: model.config.dailyUnlock)
            }
        )
    }

    var body: some View {
        NavigationStack {
            List {
                if let notice = model.guardNotice {
                    cardRow {
                        SurfaceCard {
                            HStack(spacing: 10) {
                                Image(systemName: "lock.fill")
                                    .foregroundStyle(theme.warning)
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
                        }
                    }
                }

                if model.isConfigEditBlocked {
                    cardRow {
                        SurfaceCard {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "lock.shield.fill")
                                    .foregroundStyle(theme.warning)
                                    .padding(.top, 2)
                                Text("ロック中は既存To-Doの編集・削除とモード切替ができません（新規追加は可能です）。")
                                    .font(.footnote)
                                    .foregroundStyle(theme.lockSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                } else if model.isLockActive && model.developerEditWhileLocked {
                    cardRow(top: 4, bottom: 4) {
                        HStack(spacing: 8) {
                            Image(systemName: "hammer.fill")
                                .font(.caption)
                                .foregroundStyle(theme.accentText)
                            Text("開発者モードON：ロック中も編集・削除可")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(theme.lockSecondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(theme.accentSoft.opacity(0.65))
                        )
                    }
                }

                // Compact Expandable Lock Mode Summary Bar
                cardRow(top: 6, bottom: 6) {
                    SurfaceCard {
                        VStack(alignment: .leading, spacing: 14) {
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
                                HStack(spacing: 10) {
                                    Image(systemName: model.isConfigEditBlocked ? "lock.fill" : "slider.horizontal.3")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(model.isConfigEditBlocked ? theme.warning : theme.accentText)
                                        .frame(width: 28, height: 28)
                                        .background(
                                            model.isConfigEditBlocked ? theme.warningSoft : theme.accentSoft,
                                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        )
                                        .accessibilityHidden(true)

                                    VStack(alignment: .leading, spacing: 1) {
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
                            .buttonStyle(AppTactileButtonStyle(scale: 0.985))
                            .accessibilityLabel("ロック方式、現在は\(compactModeSummary)")
                            .accessibilityHint(model.isConfigEditBlocked ? "ロック中は変更できません" : "ダブルタップでロック方式の設定を開閉")

                            if isModeExpanded && !model.isConfigEditBlocked {
                                Divider().overlay(theme.lockSurfaceBorder)

                                Picker("ロック方式", selection: modeBinding) {
                                    Text("一括クリア").tag(LockMode.allDaily)
                                    Text("時間帯別").tag(LockMode.perTodo)
                                }
                                .pickerStyle(.segmented)

                                if model.config.mode == .allDaily {
                                    DatePicker("1日のロック開始時刻", selection: dailyStartBinding, displayedComponents: .hourAndMinute)
                                        .foregroundStyle(theme.lockInk)
                                }

                                Text(model.config.mode == .allDaily
                                     ? "指定時刻からロックし、その日の全To-Doを証明すると解除されます。"
                                     : "各To-Doの開始時刻ごとにロックし、証明すると次のTo-Doまで解除されます。")
                                    .font(.caption)
                                    .foregroundStyle(theme.lockSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                if !model.isConfigEditBlocked && !model.config.items.isEmpty {
                    cardRow(top: 0, bottom: 2) {
                        Text("右スワイプでオン／オフ · 左スワイプで削除できます")
                            .font(.caption)
                            .foregroundStyle(theme.lockMutedText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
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
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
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
                consumePendingModeExpansionIfNeeded()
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
        cardRow(top: 12, bottom: 4) {
            HStack {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(theme.lockInk)
                Spacer()
                Text("\(items.count)件")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(theme.lockSecondaryText)
            }
            .padding(.horizontal, 4)
        }

        if items.isEmpty {
            cardRow(top: 4, bottom: 8) {
                SurfaceCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(emptyMessage)
                            .font(.footnote)
                            .foregroundStyle(theme.lockSecondaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        Button {
                            Haptics.selection()
                            editorMode = emptyActionMode
                        } label: {
                            WideLabel(title: emptyActionTitle, systemImage: "plus")
                        }
                        .buttonStyle(AppSecondaryButtonStyle())
                    }
                }
            }
        } else {
            ForEach(items) { item in
                todoItemRow(item)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 20))
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if !model.isConfigEditBlocked {
                            Button(role: .destructive) {
                                Haptics.selection()
                                pendingDeleteItem = item
                            } label: {
                                Label("削除", systemImage: "trash")
                            }
                            .tint(theme.danger)
                        }
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        if !model.isConfigEditBlocked {
                            Button {
                                toggleEnabled(item)
                            } label: {
                                Label(
                                    item.isEnabled ? "オフ" : "オン",
                                    systemImage: item.isEnabled ? "pause.circle.fill" : "play.circle.fill"
                                )
                            }
                            .tint(item.isEnabled ? theme.warning : theme.accent)
                        }
                    }
            }
        }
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

    private func cardRow<Content: View>(
        top: CGFloat = 6,
        bottom: CGFloat = 6,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: top, leading: 20, bottom: bottom, trailing: 20))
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

        let metaLine: String = {
            var parts = [
                timeLabel,
                Fmt.schedule(item.schedule, today: model.todayDayKey),
                Fmt.proof(item.proof)
            ]
            if let hint = item.trimmedPhotoHint {
                parts.append("写すもの：\(hint)")
            }
            return parts.joined(separator: " · ")
        }()

        return SurfaceCard {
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
                        .foregroundStyle(item.isEnabled ? theme.accentText : theme.lockMutedText)
                        .frame(width: 36, height: 36)
                        .background(
                            item.isEnabled ? theme.accentSoft : theme.lockBackgroundTop.opacity(0.65),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(item.title)
                                .font(.body.weight(.medium))
                                .foregroundStyle(item.isEnabled ? theme.lockInk : theme.lockSecondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                            if !item.isEnabled {
                                StatusPill(
                                    title: "オフ",
                                    foreground: theme.lockSecondaryText,
                                    background: theme.lockBackgroundTop.opacity(0.7)
                                )
                            }
                        }
                        Text(metaLine)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(theme.lockSecondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: model.isConfigEditBlocked ? "lock.fill" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.lockMutedText)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: theme.minTouchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(AppTactileButtonStyle(scale: 0.985))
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
}
