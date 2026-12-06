import Combine
import LockCore
import SwiftUI

struct TimerProofView: View {
    let todo: TodoItem

    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var now = Date()
    @State private var showingEscape = false
    @State private var keepScreenAwake = false
    @State private var celebration: UnlockCelebration?
    @ScaledMetric(relativeTo: .largeTitle) private var countdownSize: CGFloat = 52
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var itemSnapshot: TodoItemSnapshot? {
        model.snapshot.items.first { $0.id == todo.id }
    }

    private var plannedMinutes: Int {
        if case let .timer(minutes) = todo.proof { return minutes }
        return 15
    }

    private var timerEndsAt: Date? {
        itemSnapshot?.progress.timerEndsAt
    }

    private var isCompleted: Bool {
        itemSnapshot?.progress.completedAt != nil
    }

    private var timerProgress: Double {
        if isCompleted { return 1.0 }
        guard let endsAt = timerEndsAt else { return 0.0 }
        let rem = max(0, endsAt.timeIntervalSince(now))
        let total = max(1.0, Double(plannedMinutes) * 60.0)
        return min(1.0, max(0.0, 1.0 - rem / total))
    }

    private var canOpenEscape: Bool {
        !isCompleted && model.canRequestEscape(for: todo, now: now)
    }

    var body: some View {
        NavigationStack {
            ViewThatFits(in: .vertical) {
                timerBodyContent(useSpacer: true)
                ScrollView {
                    timerBodyContent(useSpacer: false)
                }
            }
            .background(LockAtmosphereBackground())
            .navigationTitle("タイマー証明")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
            .sheet(isPresented: $showingEscape, onDismiss: {
                model.refresh()
                if itemSnapshot?.progress.timerEndsAt == nil && itemSnapshot?.progress.pausedTimerRemaining == nil {
                    dismiss()
                }
            }) {
                let targetId = model.config.mode == .allDaily ? nil : todo.id
                let title = model.config.mode == .allDaily ? "今日のすべてのTo-Do" : todo.title
                EscapeView(todoId: targetId, targetTitle: title)
            }
            .onReceive(ticker) { tick in
                guard !isCompleted && timerEndsAt != nil else { return }
                now = tick
                model.refreshIfNeeded(at: tick)
            }
            .onChange(of: isCompleted) { _, done in
                if done {
                    keepScreenAwake = false
                    UIApplication.shared.isIdleTimerDisabled = false
                    let payload = model.makeUnlockCelebration(todoTitle: todo.title)
                    Haptics.proofUnlocked(allClear: payload.allClear)
                    celebration = payload
                }
            }
            .onChange(of: timerEndsAt) { _, endsAt in
                if endsAt == nil {
                    keepScreenAwake = false
                    UIApplication.shared.isIdleTimerDisabled = false
                }
            }
            .onDisappear {
                keepScreenAwake = false
                UIApplication.shared.isIdleTimerDisabled = false
            }
        }
        .unlockCelebrationOverlay($celebration)
    }

    private func timerBodyContent(useSpacer: Bool) -> some View {
        VStack(spacing: 24) {
                if useSpacer { Spacer(minLength: 12) }

                let ringSize: CGFloat = dynamicTypeSize.isAccessibilitySize ? 148 : 182
                let mascotSize: CGFloat = dynamicTypeSize.isAccessibilitySize ? 92 : 114
                ZStack {
                    Circle()
                        .stroke(theme.lockRingTrack, lineWidth: 10)

                    Circle()
                        .trim(from: 0, to: timerProgress)
                        .stroke(
                            theme.accent,
                            style: StrokeStyle(lineWidth: 10, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .linear(duration: 0.9), value: timerProgress)

                    PadlockMascotView(
                        expression: isCompleted ? .unlockedProof : (timerEndsAt != nil ? .timerRunning : .locked),
                        size: mascotSize,
                        isDecorative: false,
                        interactive: true
                    )
                    .frame(width: mascotSize, height: mascotSize)
                }
                .frame(width: ringSize, height: ringSize)
                .accessibilityElement(children: .combine)
                .accessibilityValue("\(Int(round(timerProgress * 100)))パーセント完了")

                VStack(spacing: 12) {
                        Text(todo.title)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(theme.lockInk)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)

                        if isCompleted {
                            let outcome = model.dayOutcome
                            VStack(spacing: 6) {
                                HStack(spacing: 6) {
                                    Image(systemName: "checkmark.seal.fill")
                                    Text("証明クリア")
                                }
                                .font(.headline)
                                .foregroundStyle(theme.accentText)

                                VStack(spacing: 4) {
                                    Text(outcome.proofCompletionSummary)
                                        .font(.footnote.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(theme.lockInk)
                                        .multilineTextAlignment(.center)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if model.proofStreak > 0 {
                                        Label("\(model.proofStreak)日連続", systemImage: "flame.fill")
                                            .font(.caption.weight(.bold).monospacedDigit())
                                            .foregroundStyle(theme.accentText)
                                    }
                                }
                            }
                        } else if let endsAt = timerEndsAt {
                            let maxDuration = Double(plannedMinutes) * 60.0
                            let rem = min(maxDuration, max(0, endsAt.timeIntervalSince(now)))

                            Text(Fmt.countdown(rem))
                                .font(.system(size: countdownSize, weight: .bold))
                                .monospacedDigit()
                                .contentTransition(.numericText(countsDown: true))
                                .foregroundStyle(theme.lockInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)

                            Text("\(Fmt.time(endsAt)) に完了 · 閉じても計測継続")
                                .font(.footnote)
                                .foregroundStyle(theme.lockSecondaryText)
                                .multilineTextAlignment(.center)

                            Button {
                                Haptics.selection()
                                keepScreenAwake.toggle()
                                UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: keepScreenAwake ? "sun.max.fill" : "moon.zzz")
                                    Text(keepScreenAwake ? "画面スリープ防止：ON" : "画面を点けたままにする")
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(keepScreenAwake ? theme.accentText : theme.lockSecondaryText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule()
                                        .fill(keepScreenAwake ? theme.accentSoft : theme.lockBackgroundTop.opacity(0.6))
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            keepScreenAwake ? theme.accent.opacity(0.35) : theme.lockSurfaceBorder,
                                            lineWidth: 1
                                        )
                                )
                            }
                            .buttonStyle(AppTactileButtonStyle(scale: 0.96))
                            .frame(minHeight: theme.minTouchTarget)
                            .accessibilityAddTraits(keepScreenAwake ? .isSelected : [])
                        } else {
                            Text("\(plannedMinutes):00")
                                .font(.system(size: countdownSize, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(theme.lockInk)

                            Text("アプリを閉じても計測は続きます。完了すると通知でお知らせします。")
                                .font(.footnote)
                                .foregroundStyle(theme.lockSecondaryText)
                                .multilineTextAlignment(.center)
                        }
                }
                .padding(.horizontal, 8)

                if useSpacer { Spacer() }

                VStack(spacing: 8) {
                    if isCompleted {
                        Button {
                            Haptics.selection()
                            dismiss()
                        } label: {
                            WideLabel(title: "今日に戻る")
                        }
                        .buttonStyle(AppPrimaryButtonStyle())
                    } else if timerEndsAt == nil {
                        Button {
                            Haptics.timerStarted()
                            now = Date()
                            _ = model.startTimer(todoId: todo.id)
                        } label: {
                            WideLabel(title: "タイマーを開始する", systemImage: "play.fill")
                        }
                        .buttonStyle(AppPrimaryButtonStyle())
                    } else {
                        Button {
                            dismiss()
                        } label: {
                            WideLabel(title: "今日タブに戻って待つ（計測は続きます）")
                        }
                        .buttonStyle(AppSecondaryButtonStyle())
                    }

                    if canOpenEscape {
                        Button {
                            Haptics.selection()
                            showingEscape = true
                        } label: {
                            Text(timerEndsAt != nil ? "タイマーを中断してリタイア（3分待ち）" : "リタイアする（3分待ち）")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(theme.lockMutedText)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(24)
    }
}
