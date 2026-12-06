import LockCore
import SwiftUI

// MARK: - Backgrounds

enum AtmosphereMode: Equatable {
    case standard
    case locked
    case escapeWaiting
    case allClear
}

/// Atmospheric gradient with optional state canopy so active lock vs. ALL CLEAR
/// carry unmistakably different visual tension on the Home stage.
struct LockAtmosphereBackground: View {
    var mode: AtmosphereMode = .standard
    @Environment(\.appTheme) private var theme

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [theme.lockBackgroundTop, theme.lockBackgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )

            switch mode {
            case .standard:
                EmptyView()
            case .locked:
                // Focused top-stage tension wash: anchors the locked hero visually
                LinearGradient(
                    colors: [
                        theme.danger.opacity(0.14),
                        theme.mascotGold.opacity(0.08),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.52)
                )
            case .escapeWaiting:
                LinearGradient(
                    colors: [
                        theme.warning.opacity(0.18),
                        theme.warning.opacity(0.05),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.50)
                )
            case .allClear:
                LinearGradient(
                    colors: [
                        theme.accent.opacity(0.16),
                        theme.accent.opacity(0.04),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.48)
                )
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Surfaces

/// Concentric 24pt rounded card with a crisp 1pt hairline border (zero drop shadows).
struct SurfaceCard<Content: View>: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous)
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(theme.cardPadding)
            .background(theme.surfaceFill(reduceTransparency: reduceTransparency), in: shape)
            .overlay(
                shape.strokeBorder(
                    theme.lockSurfaceBorder,
                    lineWidth: theme.cardBorderWidth
                )
            )
    }
}

// MARK: - Button Styles

/// Primary action button: solid theme ink background, sleek 28pt pill-squircle, 56pt height.
struct AppPrimaryButtonStyle: ButtonStyle {
    @Environment(\.appTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.primaryButtonRadius, style: .continuous)
        configuration.label
            .font(.headline)
            .foregroundStyle(theme.primaryButtonForeground)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: theme.primaryButtonMinHeight)
            .background(theme.primaryButtonBackground, in: shape)
            .shadow(
                color: isEnabled ? theme.primaryButtonBackground.opacity(configuration.isPressed ? 0.10 : 0.24) : .clear,
                radius: configuration.isPressed ? 4 : 10,
                x: 0,
                y: configuration.isPressed ? 2 : 5
            )
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.985 : 1.0)
            .opacity(isEnabled ? (configuration.isPressed ? 0.86 : 1.0) : 0.42)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Secondary bordered button for supporting actions ("撮り直す", "自分でTo-Doを作成", etc.).
struct AppSecondaryButtonStyle: ButtonStyle {
    @Environment(\.appTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var muted: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.primaryButtonRadius, style: .continuous)
        let fg: Color = muted ? theme.lockSecondaryText : theme.lockInk
        let bg: Color = theme.surfaceFill(reduceTransparency: reduceTransparency)
        let border: Color = theme.lockSurfaceBorder

        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(fg)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: theme.secondaryButtonMinHeight)
            .background(bg, in: shape)
            .overlay(shape.strokeBorder(border, lineWidth: theme.cardBorderWidth))
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.985 : 1.0)
            .opacity(isEnabled ? (configuration.isPressed ? 0.84 : 1.0) : 0.45)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Subtle tactile press feedback for cards, rows, and chips without shifting layout bounds.
struct AppTactileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Centered icon + title label for primary/secondary buttons.
struct WideLabel: View {
    let title: String
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(title)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Compact pill for lock/verification status. Never truncates at accessibility sizes.
struct StatusPill: View {
    let title: String
    let foreground: Color
    let background: Color

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(foreground)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(background, in: Capsule())
    }
}

/// Theme-aware SF Symbol status glyph for To-Do queue rows.
struct TodoStatusGlyph: View {
    let state: TodoItemState
    @Environment(\.appTheme) private var theme

    var body: some View {
        switch state {
        case let .completed(_, method):
            Image(systemName: method == .escape ? "minus.circle.fill" : "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(method == .escape ? theme.warning : theme.success)
                .accessibilityLabel(method == .escape ? "見送り済み" : "証明済み")

        case .plainFinished:
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(theme.success)
                .accessibilityLabel("完了")

        case .locked, .plainActive:
            Image(systemName: "lock.circle.fill")
                .font(.title3)
                .foregroundStyle(theme.danger)
                .accessibilityLabel("ロック中")

        case .timerRunning:
            Image(systemName: "timer.circle.fill")
                .font(.title3)
                .foregroundStyle(theme.accentText)
                .accessibilityLabel("タイマー計測中")

        case .escapeWaiting:
            Image(systemName: "clock.badge.exclamationmark.fill")
                .font(.title3)
                .foregroundStyle(theme.warning)
                .accessibilityLabel("3分待ち中")

        case .upcoming:
            Image(systemName: "circle")
                .font(.title3)
                .foregroundStyle(theme.lockMutedText)
                .accessibilityLabel("予定")
        }
    }
}

/// Opaque on-brand cover shown when the app is not active so the app switcher never captures proof photos.
struct PrivacyCoverView: View {
    var body: some View {
        ZStack {
            LockAtmosphereBackground()
            PadlockMascotView(expression: .locked, size: 104, animate: false)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
