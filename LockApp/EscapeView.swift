import Combine
import LockCore
import SwiftUI

struct EscapeView: View {
    let todoId: UUID?
    let targetTitle: String

    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var now = Date()
    @ScaledMetric(relativeTo: .largeTitle) private var countdownSize: CGFloat = 48
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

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

    var body: some View {
        NavigationStack {
            ViewThatFits(in: .vertical) {
                escapeBodyContent(useSpacer: true)
                ScrollView {
                    escapeBodyContent(useSpacer: false)
                }
            }
            .background(LockAtmosphereBackground())
            .navigationTitle("今日はやめる")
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
        VStack(spacing: 22) {
                if useSpacer { Spacer(minLength: 10) }

                PadlockMascotView(expression: .escapeWaiting, size: 112, isDecorative: false, interactive: true)
                    .frame(width: 112, height: 112)

                SurfaceCard {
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
                                .foregroundStyle(theme.lockInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)

                            let totalWait = max(1.0, model.effectiveEscapeWait)
                            ProgressView(value: ready ? 1.0 : min(1, max(0, 1.0 - rem / totalWait)))
                                .tint(theme.warning)

                            Text(ready
                                 ? (model.developerInstantEscape ? "待機スキップ済み（DEBUG）。ロックを解除できます。" : "3分経過しました。ロックを解除できます。")
                                 : "3分待つとロックを解除できます。途中でやめて証明に戻ることもできます。")
                                .font(.footnote)
                                .foregroundStyle(theme.lockSecondaryText)
                                .multilineTextAlignment(.center)
                        } else {
                            Text("どうしても難しい日やAIの誤判定が起きたときは、3分間待ってから解除できます。使った回数は記録に残ります。")
                                .font(.subheadline)
                                .foregroundStyle(theme.lockSecondaryText)
                                .multilineTextAlignment(.center)
                        }
                    }
                }

                if useSpacer { Spacer() }

                VStack(spacing: 10) {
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
                            WideLabel(title: "やめて証明に戻る")
                        }
                        .buttonStyle(AppSecondaryButtonStyle())
                    } else {
                        if model.developerInstantEscape {
                            Button {
                                Haptics.escapeStarted()
                                now = Date()
                                _ = model.requestEscape(todoId: todoId)
                            } label: {
                                WideLabel(title: "非常解除を開始する（DEBUG: 0秒）")
                            }
                            .buttonStyle(AppSecondaryButtonStyle())
                        } else {
                            Button {
                                Haptics.escapeStarted()
                                now = Date()
                                _ = model.requestEscape(todoId: todoId)
                            } label: {
                                WideLabel(title: "3分待ちをはじめる")
                            }
                            .buttonStyle(AppPrimaryButtonStyle())
                        }

                        Button {
                            dismiss()
                        } label: {
                            WideLabel(title: "今日に戻る")
                        }
                        .buttonStyle(AppSecondaryButtonStyle())
                    }
                }
            }
            .padding(24)
    }
}
