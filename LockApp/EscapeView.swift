import Combine
import LockCore
import SwiftUI

/// 3-minute deliberate escape sheet (works for both Mode A day-escape and Mode B per-todo escape).
struct EscapeView: View {
    let todoId: UUID?
    let targetTitle: String

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var countdownSize: CGFloat = 46

    @State private var now = Date()
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var targetProofKind: ProofKind? {
        guard let todoId,
              let snap = model.snapshot.items.first(where: { $0.id == todoId }) else {
            return nil
        }
        return snap.item.proof
    }

    private var isPlainBlockTarget: Bool {
        if case .plain = targetProofKind { return true }
        return false
    }

    private var escapeExplanationText: String {
        let scopeNote = todoId != nil
            ? "「\(targetTitle)」のロックだけを解除します（ほかの予定のロックはそのままです）。"
            : "今日のロックをまとめて解除します。"
        switch targetProofKind {
        case .plain:
            return "途中で解除したいときは、3分間待ってからリタイアできます。\(scopeNote)リタイア回数は記録に残ります。"
        case .timer:
            return "集中が続かない日や中断したいときは、3分間待ってからリタイアできます。\(scopeNote)リタイア回数は記録に残ります。"
        case .photo, nil:
            return "どうしても難しい日やAIの誤判定が起きたときは、3分間待ってからリタイアできます。\(scopeNote)リタイア回数は記録に残ります。"
        }
    }

    private var waitingUntil: Date? {
        if let todoId {
            if let snap = model.snapshot.items.first(where: { $0.id == todoId }),
               case let .escapeWaiting(until) = snap.state { return until }
            return nil
        } else {
            if case let .escapeWaiting(until) = model.snapshot.overallState { return until }
            return nil
        }
    }

    private var escapeProgress: Double {
        guard let until = waitingUntil else { return 0 }
        let rem = max(0, until.timeIntervalSince(now))
        if rem <= 0 { return 1.0 }
        let totalWait = max(1.0, model.effectiveEscapeWait)
        return min(1.0, max(0.0, 1.0 - rem / totalWait))
    }

    private var isEscapeReady: Bool {
        guard let until = waitingUntil else { return false }
        return now >= until
    }

    var body: some View {
        NavigationStack {
            ViewThatFits(in: .vertical) {
                escapeBodyContent(useSpacer: true)
                ScrollView {
                    escapeBodyContent(useSpacer: false)
                }
            }
            .background(LockAtmosphereBackground())
            .navigationTitle("リタイア（3分待ち）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
            .onReceive(ticker) { tick in
                guard let until = waitingUntil, now < until else { return }
                now = tick
                model.refreshIfNeeded(at: tick)
            }
        }
    }

    private func escapeBodyContent(useSpacer: Bool) -> some View {
        VStack(spacing: 24) {
            if useSpacer { Spacer(minLength: 12) }

            let ringSize: CGFloat = dynamicTypeSize.isAccessibilitySize ? 148 : 182
            let mascotSize: CGFloat = dynamicTypeSize.isAccessibilitySize ? 92 : 114
            ZStack {
                Circle()
                    .stroke(theme.lockRingTrack, lineWidth: 10)

                Circle()
                    .trim(from: 0, to: escapeProgress)
                    .stroke(
                        isEscapeReady ? theme.escapeReadyAccent : theme.warning,
                        style: StrokeStyle(lineWidth: 10, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .linear(duration: 0.9), value: escapeProgress)

                PadlockMascotView(expression: .escapeWaiting, size: mascotSize, isDecorative: false, interactive: true)
                    .frame(width: mascotSize, height: mascotSize)
            }
            .frame(width: ringSize, height: ringSize)
            .accessibilityElement(children: .combine)
            .accessibilityValue(
                waitingUntil != nil
                    ? "\(Int(round(escapeProgress * 100)))パーセント経過"
                    : "3分待機前"
            )

            VStack(spacing: 12) {
                    Text(targetTitle)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(theme.lockInk)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)

                    if let until = waitingUntil {
                        let rem = max(0, until.timeIntervalSince(now))
                        let ready = rem <= 0

                        Text(ready ? "0:00" : Fmt.countdown(rem))
                            .font(.system(size: countdownSize, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .foregroundStyle(ready ? theme.escapeReadyAccent : theme.lockInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)

                        Text(ready
                             ? (model.developerInstantEscape ? "待機スキップ済み（DEBUG）。ロックを解除できます。" : "3分経過しました。ロックを解除できます。")
                             : (isPlainBlockTarget
                                ? "3分待つとロックを解除できます。途中でやめてロック画面に戻ることもできます。"
                                : "3分待つとロックを解除できます。途中でやめて証明に戻ることもできます。"))
                            .font(.footnote)
                            .foregroundStyle(theme.lockSecondaryText)
                            .multilineTextAlignment(.center)
                    } else {
                        Text(escapeExplanationText)
                            .font(.subheadline)
                            .foregroundStyle(theme.lockSecondaryText)
                            .multilineTextAlignment(.center)
                    }
            }
            .padding(.horizontal, 8)

            if useSpacer { Spacer() }

            VStack(spacing: 12) {
                #if DEBUG
                if model.developerInstantEscape {
                    Button {
                        if model.developerInstantEscapeNow(todoId: todoId) {
                            Haptics.escapeUnlocked()
                            dismiss()
                        }
                    } label: {
                        WideLabel(title: "DEBUG: 待ち時間なしですぐ解除", systemImage: "bolt.fill")
                    }
                    .buttonStyle(AppPrimaryButtonStyle())
                }
                #endif

                if let until = waitingUntil {
                    let ready = now >= until
                    Button {
                        if model.confirmEscape(todoId: todoId) {
                            Haptics.escapeUnlocked()
                            if todoId != nil && model.isLockActive {
                                model.guardNotice = "「\(targetTitle)」をリタイアしました（記録に残ります）。ほかの予定はロック中です。"
                            }
                            dismiss()
                        }
                    } label: {
                        WideLabel(title: ready ? "ロックを解除する" : "3分経過後に解除できます")
                    }
                    .buttonStyle(AppPrimaryButtonStyle())
                    .disabled(!ready)

                    Button {
                        Haptics.selection()
                        model.cancelEscape(todoId: todoId)
                        dismiss()
                    } label: {
                        WideLabel(title: isPlainBlockTarget ? "やめてロック画面に戻る" : "やめて証明に戻る")
                    }
                    .buttonStyle(AppSecondaryButtonStyle())
                } else {
                    if model.developerInstantEscape {
                        Button {
                            Haptics.escapeStarted()
                            now = Date()
                            _ = model.requestEscape(todoId: todoId)
                        } label: {
                            WideLabel(title: "リタイアを開始する（DEBUG: 0秒）")
                        }
                        .buttonStyle(AppSecondaryButtonStyle())
                    } else {
                        Button {
                            Haptics.escapeStarted()
                            now = Date()
                            _ = model.requestEscape(todoId: todoId)
                        } label: {
                            WideLabel(title: "リタイアの3分待ちを始める")
                        }
                        .buttonStyle(AppPrimaryButtonStyle())
                    }


                }
            }
        }
        .padding(24)
    }
}
