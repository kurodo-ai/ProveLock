import ActivityKit
import SwiftUI
import WidgetKit

struct ProveLockLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ProveLockActivityAttributes.self) { context in
            LockScreenLiveActivityView(
                attributes: context.attributes,
                state: context.state
            )
            .widgetURL(context.attributes.deepLinkURL(for: context.state.kind))
            .activityBackgroundTint(WidgetPalette.resolve(context.state.themeID).liveActivityBackground)
            .activitySystemActionForegroundColor(WidgetPalette.resolve(context.state.themeID).liveActivityInk)
        } dynamicIsland: { context in
            let palette = WidgetPalette.resolve(context.state.themeID)
            let isEscape = context.state.kind == .escapeWaiting
            let tintColor = isEscape ? palette.warning : palette.mascotGold

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        MiniPadlockMark(
                            expression: isEscape ? .escape : .timer,
                            size: 34,
                            palette: palette
                        )
                        Text(context.state.kind.badgeTitle)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(isEscape ? palette.warning : palette.liveActivityAccent)
                            .lineLimit(1)
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: context.state.timerRange, countsDown: true)
                        .font(.title3.weight(.bold).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                        .foregroundStyle(palette.liveActivityInk)
                        .multilineTextAlignment(.trailing)
                        .minimumScaleFactor(0.85)
                        .frame(minWidth: 58, alignment: .trailing)
                }

                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(palette.liveActivityInk)
                        .lineLimit(1)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        ProgressView(timerInterval: context.state.timerRange, countsDown: true) {
                            EmptyView()
                        } currentValueLabel: {
                            EmptyView()
                        }
                        .tint(tintColor)

                        HStack {
                            Text("ProveLock")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(palette.liveActivitySecondaryInk)
                            Spacer()
                            if context.state.totalCount > 0 {
                                Text("達成 \(context.state.completedCount)/\(context.state.totalCount)")
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(palette.liveActivitySecondaryInk)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            } compactLeading: {
                Image(systemName: context.state.kind.symbolName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tintColor)
                    .accessibilityLabel(context.state.kind.badgeTitle)
            } compactTrailing: {
                Text(timerInterval: context.state.timerRange, countsDown: true)
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .contentTransition(.numericText(countsDown: true))
                    .foregroundStyle(palette.liveActivityInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: 54)
            } minimal: {
                Image(systemName: context.state.kind.symbolName)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(tintColor)
                    .accessibilityLabel("ProveLock \(context.state.kind.badgeTitle)")
            }
            .widgetURL(context.attributes.deepLinkURL(for: context.state.kind))
            .keylineTint(tintColor)
        }
    }
}

private struct LockScreenLiveActivityView: View {
    let attributes: ProveLockActivityAttributes
    let state: ProveLockActivityAttributes.ContentState

    private var palette: WidgetPalette {
        WidgetPalette.resolve(state.themeID)
    }

    private var isEscape: Bool {
        state.kind == .escapeWaiting
    }

    private var accentTone: Color {
        isEscape ? palette.warning : palette.mascotGold
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                MiniPadlockMark(
                    expression: isEscape ? .escape : .timer,
                    size: 48,
                    palette: palette
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(state.kind.badgeTitle)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(isEscape ? palette.warning : palette.liveActivityAccent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill(isEscape ? palette.warningSoft : palette.accentSoft)
                            )
                            .accessibilityLabel("ProveLock、\(state.kind.badgeTitle)")

                        if state.totalCount > 0 {
                            Text("\(state.completedCount)/\(state.totalCount)")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(palette.liveActivitySecondaryInk)
                                .accessibilityLabel("\(state.totalCount)件中\(state.completedCount)件達成")
                        }
                    }

                    Text(state.title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(palette.liveActivityInk)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                VStack(alignment: .trailing, spacing: 1) {
                    Text("残り")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(palette.liveActivitySecondaryInk)
                    Text(timerInterval: state.timerRange, countsDown: true)
                        .font(.title2.weight(.bold).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                        .foregroundStyle(palette.liveActivityInk)
                        .multilineTextAlignment(.trailing)
                        .minimumScaleFactor(0.85)
                        .frame(minWidth: 68, alignment: .trailing)
                }
            }

            ProgressView(timerInterval: state.timerRange, countsDown: true) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(accentTone)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}
