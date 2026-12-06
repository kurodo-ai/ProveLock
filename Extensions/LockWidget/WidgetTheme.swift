import SwiftUI
import UIKit

/// Lightweight 4-theme token mirror for `LockWidget` & `ProveLockLiveActivity`.
/// Matches `AppTheme.swift` 1:1 while avoiding heavy main-app dependencies.
struct WidgetPalette {
    let id: String
    let isDark: Bool
    let backgroundTop: Color
    let backgroundBottom: Color
    let surface: Color
    let border: Color
    let ink: Color
    let secondaryInk: Color
    let mutedInk: Color
    let accent: Color
    let accentText: Color
    let accentSoft: Color
    let warning: Color
    let warningSoft: Color
    let ringTrack: Color
    let mascotGold: Color
    let mascotGoldShadow: Color
    let mascotShackle: Color
    let mascotMouth: Color

    /// Always-dark banner palette for Lock Screen Live Activity (clean contrast over any wallpaper).
    let liveActivityBackground: Color
    let liveActivityInk: Color
    let liveActivitySecondaryInk: Color
    let liveActivityAccent: Color
    let liveActivityTrack: Color

    static func resolve(_ themeID: String) -> WidgetPalette {
        switch themeID {
        case "sagePaper":
            return WidgetPalette(
                id: "sagePaper",
                isDark: false,
                backgroundTop: hex(0xECF2EC),
                backgroundBottom: hex(0xE0E9E0),
                surface: hex(0xFFFFFF, alpha: 0.95),
                border: hex(0x17241D, alpha: 0.09),
                ink: hex(0x17241D),
                secondaryInk: hex(0x485B50),
                mutedInk: hex(0x566A5E),
                accent: hex(0x1E6044),
                accentText: hex(0x195239),
                accentSoft: hex(0x1E6044, alpha: 0.12),
                warning: hex(0x9F4D12),
                warningSoft: hex(0xFDF3E4, alpha: 0.94),
                ringTrack: hex(0x17241D, alpha: 0.10),
                mascotGold: hex(0xE8B64C),
                mascotGoldShadow: hex(0xB38322),
                mascotShackle: hex(0x7F8D86),
                mascotMouth: hex(0x4D2615),
                liveActivityBackground: hex(0x13261E, alpha: 0.96),
                liveActivityInk: hex(0xF4F7F4),
                liveActivitySecondaryInk: hex(0xAEC7BC),
                liveActivityAccent: hex(0x6CC99E),
                liveActivityTrack: hex(0xE8F0EB, alpha: 0.16)
            )
        case "warmLinen":
            return WidgetPalette(
                id: "warmLinen",
                isDark: false,
                backgroundTop: hex(0xF6EFE6),
                backgroundBottom: hex(0xECE1D4),
                surface: hex(0xFFFDF9, alpha: 0.96),
                border: hex(0x241B16, alpha: 0.09),
                ink: hex(0x241B16),
                secondaryInk: hex(0x5E4E45),
                mutedInk: hex(0x736157),
                accent: hex(0xA84320),
                accentText: hex(0x933818),
                accentSoft: hex(0xA84320, alpha: 0.12),
                warning: hex(0x9A530E),
                warningSoft: hex(0xFDF1DF, alpha: 0.94),
                ringTrack: hex(0x241B16, alpha: 0.10),
                mascotGold: hex(0xE8B64C),
                mascotGoldShadow: hex(0xB38322),
                mascotShackle: hex(0x8E837B),
                mascotMouth: hex(0x4D2615),
                liveActivityBackground: hex(0x241B16, alpha: 0.96),
                liveActivityInk: hex(0xFCF8F3),
                liveActivitySecondaryInk: hex(0xC6B7AC),
                liveActivityAccent: hex(0xE8956B),
                liveActivityTrack: hex(0xF6EFE6, alpha: 0.16)
            )
        case "charcoal":
            return WidgetPalette(
                id: "charcoal",
                isDark: true,
                backgroundTop: hex(0x191715),
                backgroundBottom: hex(0x221F1C),
                surface: hex(0x2D2924, alpha: 0.96),
                border: hex(0xF5EDE0, alpha: 0.11),
                ink: hex(0xF6F2EA),
                secondaryInk: hex(0xB8B0A4),
                mutedInk: hex(0x9B9386),
                accent: hex(0xE8B64C),
                accentText: hex(0xF7D788),
                accentSoft: hex(0xE8B64C, alpha: 0.18),
                warning: hex(0xF29052),
                warningSoft: hex(0xF29052, alpha: 0.20),
                ringTrack: hex(0xF5EDE0, alpha: 0.14),
                mascotGold: hex(0xE8B64C),
                mascotGoldShadow: hex(0xB38322),
                mascotShackle: hex(0xA6ABB3),
                mascotMouth: hex(0x4D2615),
                liveActivityBackground: hex(0x191715, alpha: 0.96),
                liveActivityInk: hex(0xF6F2EA),
                liveActivitySecondaryInk: hex(0xB8B0A4),
                liveActivityAccent: hex(0xE8B64C),
                liveActivityTrack: hex(0xF5EDE0, alpha: 0.16)
            )
        case "chalkboard":
            return WidgetPalette(
                id: "chalkboard",
                isDark: true,
                backgroundTop: hex(0x12261F),
                backgroundBottom: hex(0x183229),
                surface: hex(0x214036, alpha: 0.96),
                border: hex(0xE8F0EB, alpha: 0.12),
                ink: hex(0xF4F5EE),
                secondaryInk: hex(0xAEC7BC),
                mutedInk: hex(0x93B1A4),
                accent: hex(0x6CC99E),
                accentText: hex(0xB8EBD2),
                accentSoft: hex(0x6CC99E, alpha: 0.16),
                warning: hex(0xF0C65E),
                warningSoft: hex(0xF0C65E, alpha: 0.20),
                ringTrack: hex(0xE8F0EB, alpha: 0.15),
                mascotGold: hex(0xE8B64C),
                mascotGoldShadow: hex(0xB38322),
                mascotShackle: hex(0x9FB0AC),
                mascotMouth: hex(0x4D2615),
                liveActivityBackground: hex(0x12261F, alpha: 0.96),
                liveActivityInk: hex(0xF4F5EE),
                liveActivitySecondaryInk: hex(0xAEC7BC),
                liveActivityAccent: hex(0x6CC99E),
                liveActivityTrack: hex(0xE8F0EB, alpha: 0.16)
            )
        default: // "coolLight" & legacy "dawnNavy" (Warm Paper Light / Dawn Navy Dark)
            return WidgetPalette(
                id: "coolLight",
                isDark: false,
                backgroundTop: dynamic(light: 0xF3F0E8, dark: 0x0F172A),
                backgroundBottom: dynamic(light: 0xE9E4D8, dark: 0x17233D),
                surface: dynamic(light: 0xFFFFFF, lightAlpha: 0.94, dark: 0x202D4B, darkAlpha: 0.95),
                border: dynamic(light: 0x1B1A17, lightAlpha: 0.09, dark: 0xC7D8FF, darkAlpha: 0.12),
                ink: dynamic(light: 0x1B1A17, dark: 0xF3F6FC),
                secondaryInk: dynamic(light: 0x524F48, dark: 0xA8B7D4),
                mutedInk: dynamic(light: 0x6A665E, dark: 0x8F9FBF),
                accent: dynamic(light: 0x264488, dark: 0x7AB0FF),
                accentText: dynamic(light: 0x203A75, dark: 0xC4DDFF),
                accentSoft: dynamic(light: 0x264488, lightAlpha: 0.11, dark: 0x7AB0FF, darkAlpha: 0.17),
                warning: dynamic(light: 0xA64B12, dark: 0xF5B951),
                warningSoft: dynamic(light: 0xFDF2E4, lightAlpha: 0.92, dark: 0xF5B951, darkAlpha: 0.18),
                ringTrack: dynamic(light: 0x1B1A17, lightAlpha: 0.10, dark: 0xC7D8FF, darkAlpha: 0.14),
                mascotGold: hex(0xE8B64C),
                mascotGoldShadow: hex(0xB38322),
                mascotShackle: dynamic(light: 0x868B94, dark: 0x9BA9C0),
                mascotMouth: hex(0x4D2615),
                liveActivityBackground: hex(0x0F172A, alpha: 0.96),
                liveActivityInk: hex(0xF3F6FC),
                liveActivitySecondaryInk: hex(0xA8B7D4),
                liveActivityAccent: hex(0x7AB0FF),
                liveActivityTrack: hex(0xC7D8FF, alpha: 0.16)
            )
        }
    }

    private static func hex(_ value: UInt32, alpha: CGFloat = 1) -> Color {
        Color(uiColor: uiColor(value, alpha: alpha))
    }

    private static func dynamic(
        light: UInt32,
        lightAlpha: CGFloat = 1,
        dark: UInt32,
        darkAlpha: CGFloat = 1
    ) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? uiColor(dark, alpha: darkAlpha)
                : uiColor(light, alpha: lightAlpha)
        })
    }

    private static func uiColor(_ value: UInt32, alpha: CGFloat) -> UIColor {
        let r = CGFloat((value >> 16) & 0xFF) / 255
        let g = CGFloat((value >> 8) & 0xFF) / 255
        let b = CGFloat(value & 0xFF) / 255
        return UIColor(red: r, green: g, blue: b, alpha: alpha)
    }
}

/// Exact 1:1 static vector port of `PadlockMascotView` (1000 x 1000 logical canvas)
/// for WidgetKit and Live Activity — zero animations, identical silhouette, bottom brass band,
/// shackle anchor, and mouth expressions to the main app character.
struct MiniPadlockMark: View {
    enum Expression {
        case locked
        case timer
        case escape
        case unlocked
        case unlockedEscape
        case upcoming
        case idle
    }

    let expression: Expression
    let size: CGFloat
    let palette: WidgetPalette

    private var openAmount: CGFloat {
        switch expression {
        case .unlocked, .unlockedEscape, .idle: return 1.0
        default: return 0.0
        }
    }

    private var bodyTiltDegrees: Double {
        switch expression {
        case .escape: return -3.0
        case .unlocked: return 2.0
        default: return 0.0
        }
    }

    var body: some View {
        let scale = size / 1000.0
        let bodyWidth = 620 * scale
        let bodyHeight = 470 * scale
        let cornerRadius = 88 * scale
        let bandHeight = 78 * scale
        let bodyShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            // 1. Matte steel shackle (exact 1000x1000 geometry & open-hinge pivot)
            WidgetPadlockShackleShape()
                .stroke(
                    palette.mascotShackle,
                    style: StrokeStyle(
                        lineWidth: max(2.2, 78 * scale),
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
                .frame(width: size, height: size)
                .rotationEffect(
                    .radians(0.32 * openAmount),
                    anchor: UnitPoint(x: 0.665, y: 0.425)
                )
                .offset(
                    x: 10 * scale * openAmount,
                    y: -60 * scale * openAmount
                )

            // 2. Machined brass gold body + deeper bottom band + subtle top sheen
            ZStack(alignment: .bottom) {
                bodyShape
                    .fill(palette.mascotGold)

                Rectangle()
                    .fill(palette.mascotGoldShadow)
                    .frame(height: bandHeight)
            }
            .frame(width: bodyWidth, height: bodyHeight)
            .overlay(alignment: .top) {
                LinearGradient(
                    colors: [Color.white.opacity(0.28), Color.white.opacity(0.0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 54 * scale)
            }
            .clipShape(bodyShape)
            .offset(y: 120 * scale)

            // 3. Expressive eye-less mouth (exact 1000x1000 coordinates)
            mouthView(scale: scale)
                .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(bodyTiltDegrees), anchor: .center)
        .frame(width: size * 0.84, height: size * 0.88)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func mouthView(scale: CGFloat) -> some View {
        switch expression {
        case .unlocked:
            // Big joyful filled D-smile (exact PadlockMascotView.unlockedProof)
            WidgetMouthShape { s in
                var p = Path()
                let left = CGPoint(x: 426 * s, y: 556 * s)
                let right = CGPoint(x: 574 * s, y: 556 * s)
                p.move(to: left)
                p.addQuadCurve(to: right, control: CGPoint(x: 500 * s, y: 564 * s))
                p.addCurve(
                    to: left,
                    control1: CGPoint(x: 570 * s, y: 642 * s),
                    control2: CGPoint(x: 430 * s, y: 642 * s)
                )
                p.closeSubpath()
                return p
            }
            .fill(palette.mascotMouth)

        case .unlockedEscape:
            // Quiet subtle frown (exact PadlockMascotView.unlockedEscape)
            WidgetMouthShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 446 * s, y: 586 * s))
                p.addQuadCurve(
                    to: CGPoint(x: 554 * s, y: 586 * s),
                    control: CGPoint(x: 500 * s, y: 574 * s)
                )
                return p
            }
            .stroke(palette.mascotMouth, style: StrokeStyle(lineWidth: max(1.6, 28 * scale), lineCap: .round))

        case .locked:
            // Confident smirk: right corner subtly raised (exact PadlockMascotView.locked)
            WidgetMouthShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 428 * s, y: 584 * s))
                p.addQuadCurve(
                    to: CGPoint(x: 574 * s, y: 568 * s),
                    control: CGPoint(x: 524 * s, y: 590 * s)
                )
                return p
            }
            .stroke(palette.mascotMouth, style: StrokeStyle(lineWidth: max(1.6, 30 * scale), lineCap: .round))

        case .timer:
            // Focused short straight bar (exact PadlockMascotView.timerRunning)
            WidgetMouthShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 460 * s, y: 580 * s))
                p.addLine(to: CGPoint(x: 540 * s, y: 580 * s))
                return p
            }
            .stroke(palette.mascotMouth, style: StrokeStyle(lineWidth: max(1.6, 28 * scale), lineCap: .round))

        case .escape:
            // Grumpy frown (exact PadlockMascotView.escapeWaiting)
            WidgetMouthShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 414 * s, y: 596 * s))
                p.addQuadCurve(
                    to: CGPoint(x: 586 * s, y: 606 * s),
                    control: CGPoint(x: 500 * s, y: 544 * s)
                )
                return p
            }
            .stroke(palette.mascotMouth, style: StrokeStyle(lineWidth: max(1.6, 32 * scale), lineCap: .round))

        case .upcoming:
            // Neutral calm bar (exact PadlockMascotView.notYetLocked)
            WidgetMouthShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 446 * s, y: 580 * s))
                p.addLine(to: CGPoint(x: 554 * s, y: 580 * s))
                return p
            }
            .stroke(palette.mascotMouth, style: StrokeStyle(lineWidth: max(1.6, 28 * scale), lineCap: .round))

        case .idle:
            // Relaxed off-day smile (exact PadlockMascotView.notScheduled)
            WidgetMouthShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 426 * s, y: 568 * s))
                p.addQuadCurve(
                    to: CGPoint(x: 574 * s, y: 568 * s),
                    control: CGPoint(x: 500 * s, y: 626 * s)
                )
                return p
            }
            .stroke(palette.mascotMouth, style: StrokeStyle(lineWidth: max(1.6, 28 * scale), lineCap: .round))
        }
    }
}

private struct WidgetPadlockShackleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 1000.0
        var path = Path()
        path.move(to: CGPoint(x: 335 * s, y: 415 * s))
        path.addLine(to: CGPoint(x: 335 * s, y: 315 * s))
        path.addArc(
            center: CGPoint(x: 500 * s, y: 315 * s),
            radius: 165 * s,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: 665 * s, y: 505 * s))
        return path
    }
}

private struct WidgetMouthShape: Shape {
    let builder: @Sendable (CGFloat) -> Path

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 1000.0
        return builder(s)
    }
}
