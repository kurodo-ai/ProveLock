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
                // Restrained crimson top canopy: creates focused tension without muddying the paper canvas
                LinearGradient(
                    colors: [
                        theme.danger.opacity(0.065),
                        theme.danger.opacity(0.02),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.36)
                )
            case .escapeWaiting:
                LinearGradient(
                    colors: [
                        theme.warning.opacity(0.10),
                        theme.warning.opacity(0.03),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.38)
                )
            case .allClear:
                LinearGradient(
                    colors: [
                        theme.success.opacity(0.09),
                        theme.success.opacity(0.025),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.38)
                )
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Surfaces

/// Crisp sculpted card with whisper-thin hairline and subtle ambient lift in Light mode.
struct SurfaceCard<Content: View>: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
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
            .shadow(
                color: colorScheme == .light ? Color.black.opacity(0.038) : .clear,
                radius: 10,
                x: 0,
                y: 3
            )
    }
}

/// Unified inset-grouped section card sharing SurfaceCard's exact corner radius,
/// surface fill, and 1pt hairline border across all 4 tabs (Today / Rules / History / Settings).
struct InsetSection<Header: View, Footer: View, Content: View>: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let fill: Color?
    let borderColor: Color?
    let header: Header?
    let footer: Footer?
    let content: Content

    init(
        fill: Color? = nil,
        borderColor: Color? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder header: () -> Header,
        @ViewBuilder footer: () -> Footer
    ) {
        self.fill = fill
        self.borderColor = borderColor
        self.content = content()
        self.header = header()
        self.footer = footer()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            if let header {
                header
                    .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill ?? theme.surfaceFill(reduceTransparency: reduceTransparency), in: shape)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    borderColor ?? theme.lockSurfaceBorder,
                    lineWidth: theme.cardBorderWidth
                )
            )
            .shadow(
                color: colorScheme == .light ? Color.black.opacity(0.038) : .clear,
                radius: 10,
                x: 0,
                y: 3
            )

            if let footer {
                footer
                    .padding(.horizontal, 4)
            }
        }
        .geometryGroup()
    }
}

extension InsetSection where Header == InsetSectionHeaderText, Footer == InsetSectionFooterText {
    init(
        title: String? = nil,
        footer footerText: String? = nil,
        fill: Color? = nil,
        borderColor: Color? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.fill = fill
        self.borderColor = borderColor
        self.content = content()
        self.header = title.map { InsetSectionHeaderText(title: $0) }
        self.footer = footerText.map { InsetSectionFooterText(text: $0) }
    }
}

extension InsetSection where Header == EmptyView {
    init(
        fill: Color? = nil,
        borderColor: Color? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.fill = fill
        self.borderColor = borderColor
        self.content = content()
        self.header = nil
        self.footer = footer()
    }
}

extension InsetSection where Footer == EmptyView {
    init(
        fill: Color? = nil,
        borderColor: Color? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder header: () -> Header
    ) {
        self.fill = fill
        self.borderColor = borderColor
        self.content = content()
        self.header = header()
        self.footer = nil
    }
}

struct InsetSectionHeaderText: View {
    let title: String
    @Environment(\.appTheme) private var theme

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(theme.lockSecondaryText)
    }
}

struct InsetSectionFooterText: View {
    let text: String
    @Environment(\.appTheme) private var theme

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(theme.lockSecondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Crisp 1pt hairline divider separating rows inside an `InsetSection`.
struct InsetRowDivider: View {
    @Environment(\.appTheme) private var theme
    var horizontalInset: CGFloat = 16

    var body: some View {
        Rectangle()
            .fill(theme.lockSurfaceBorder)
            .frame(height: 0.75)
            .padding(.horizontal, horizontalInset)
    }
}

/// Trailing disclosure chevron for NavigationLink and drill-down rows inside `InsetSection`.
struct InsetDisclosureChevron: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(theme.lockMutedText)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Standard row padding and 44pt+ tap target for rows inside `InsetSection`.
    func insetSectionRow(verticalPadding: CGFloat = 10) -> some View {
        self
            .padding(.horizontal, 16)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
    }
}

// MARK: - Button Styles

/// Primary action button: razor-sharp solid ink surface with clean squircle radius (no blurry glow).
struct AppPrimaryButtonStyle: ButtonStyle {
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.primaryButtonRadius, style: .continuous)
        configuration.label
            .font(.headline.weight(.semibold))
            .foregroundStyle(theme.primaryButtonForeground)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: theme.primaryButtonMinHeight)
            .background(theme.primaryButtonBackground, in: shape)
            .shadow(
                color: isEnabled && colorScheme == .light ? Color.black.opacity(configuration.isPressed ? 0.04 : 0.10) : .clear,
                radius: configuration.isPressed ? 1 : 3,
                x: 0,
                y: configuration.isPressed ? 1 : 1.5
            )
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.985 : 1.0)
            .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1.0) : 0.42)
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

/// Refined precision status badge for the Home hero stage (crisp dot + label in a hairline capsule).
struct HeroStatusBadge: View {
    let title: String
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.11), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(tint.opacity(0.24), lineWidth: 0.75)
        )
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
                .accessibilityLabel(method == .escape ? "リタイア済み" : "証明済み")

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
