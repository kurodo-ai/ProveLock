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
                backgroundTop: hex(0xF3F6F3),
                backgroundBottom: hex(0xE9EFEA),
                surface: hex(0xFFFFFF, alpha: 0.98),
                border: hex(0x0F1A14, alpha: 0.07),
                ink: hex(0x0F1A14),
                secondaryInk: hex(0x46584D),
                mutedInk: hex(0x5E7065),
                accent: hex(0x144532),
                accentText: hex(0x144532),
                accentSoft: hex(0x144532, alpha: 0.08),
                warning: hex(0xA8500E),
                warningSoft: hex(0xFEF4E7, alpha: 0.96),
                ringTrack: hex(0x0F1A14, alpha: 0.08),
                mascotGold: hex(0xEAB543),
                mascotGoldShadow: hex(0xB8821D),
                mascotShackle: hex(0x7B8A82),
                mascotMouth: hex(0x4D2615),
                liveActivityBackground: hex(0x0F1A14, alpha: 0.96),
                liveActivityInk: hex(0xF3F7F4),
                liveActivitySecondaryInk: hex(0xA7C0B2),
                liveActivityAccent: hex(0x5ED19B),
                liveActivityTrack: hex(0xE8F5EE, alpha: 0.16)
            )
        case "warmLinen":
            return WidgetPalette(
                id: "warmLinen",
                isDark: false,
                backgroundTop: hex(0xF8F4EE),
                backgroundBottom: hex(0xEFE8DE),
                surface: hex(0xFFFDFB, alpha: 0.98),
                border: hex(0x1D1612, alpha: 0.07),
                ink: hex(0x1D1612),
                secondaryInk: hex(0x5B4D45),
                mutedInk: hex(0x73635A),
                accent: hex(0xA83A1C),
                accentText: hex(0x913016),
                accentSoft: hex(0xA83A1C, alpha: 0.09),
                warning: hex(0xA44F0C),
                warningSoft: hex(0xFEF3E4, alpha: 0.96),
                ringTrack: hex(0x1D1612, alpha: 0.08),
                mascotGold: hex(0xEAB543),
                mascotGoldShadow: hex(0xB8821D),
                mascotShackle: hex(0x8A7F78),
                mascotMouth: hex(0x4D2615),
                liveActivityBackground: hex(0x1D1612, alpha: 0.96),
                liveActivityInk: hex(0xFCF8F3),
                liveActivitySecondaryInk: hex(0xC6B7AC),
                liveActivityAccent: hex(0xE8956B),
                liveActivityTrack: hex(0xF6EFE6, alpha: 0.16)
            )
        case "charcoal":
            return WidgetPalette(
                id: "charcoal",
                isDark: true,
                backgroundTop: hex(0x0E0E10),
                backgroundBottom: hex(0x141417),
                surface: hex(0x1C1C20, alpha: 0.98),
                border: hex(0xFFFFFF, alpha: 0.09),
                ink: hex(0xF5F5F7),
                secondaryInk: hex(0xA4A4AE),
                mutedInk: hex(0x888892),
                accent: hex(0xE6B347),
                accentText: hex(0xF5D27F),
                accentSoft: hex(0xE6B347, alpha: 0.14),
                warning: hex(0xF2994A),
                warningSoft: hex(0xF2994A, alpha: 0.16),
                ringTrack: hex(0xFFFFFF, alpha: 0.11),
                mascotGold: hex(0xEAB543),
                mascotGoldShadow: hex(0xB8821D),
                mascotShackle: hex(0x9FA4AE),
                mascotMouth: hex(0x4D2615),
                liveActivityBackground: hex(0x121215, alpha: 0.96),
                liveActivityInk: hex(0xF5F5F7),
                liveActivitySecondaryInk: hex(0xA4A4AE),
                liveActivityAccent: hex(0xE6B347),
                liveActivityTrack: hex(0xFFFFFF, alpha: 0.14)
            )
        case "chalkboard":
            return WidgetPalette(
                id: "chalkboard",
                isDark: true,
                backgroundTop: hex(0x0B1512),
                backgroundBottom: hex(0x101E19),
                surface: hex(0x172923, alpha: 0.98),
                border: hex(0xE8F5EE, alpha: 0.10),
                ink: hex(0xF2F6F3),
                secondaryInk: hex(0x9FB9AE),
                mutedInk: hex(0x839F93),
                accent: hex(0x5ED19B),
                accentText: hex(0x9CE6C2),
                accentSoft: hex(0x5ED19B, alpha: 0.14),
                warning: hex(0xF0C056),
                warningSoft: hex(0xF0C056, alpha: 0.16),
                ringTrack: hex(0xE8F5EE, alpha: 0.12),
                mascotGold: hex(0xEAB543),
                mascotGoldShadow: hex(0xB8821D),
                mascotShackle: hex(0x99ABA4),
                mascotMouth: hex(0x4D2615),
                liveActivityBackground: hex(0x0E1B17, alpha: 0.96),
                liveActivityInk: hex(0xF2F6F3),
                liveActivitySecondaryInk: hex(0x9FB9AE),
                liveActivityAccent: hex(0x5ED19B),
                liveActivityTrack: hex(0xE8F5EE, alpha: 0.14)
            )
        default: // "coolLight" & legacy "dawnNavy" (Crisp Alabaster Light / Midnight Ink Dark)
            return WidgetPalette(
                id: "coolLight",
                isDark: false,
                backgroundTop: dynamic(light: 0xF7F6F2, dark: 0x0B0E14),
                backgroundBottom: dynamic(light: 0xF0EDE6, dark: 0x111622),
                surface: dynamic(light: 0xFFFFFF, lightAlpha: 0.98, dark: 0x181F2E, darkAlpha: 0.98),
                border: dynamic(light: 0x101217, lightAlpha: 0.07, dark: 0xDCE6FF, darkAlpha: 0.10),
                ink: dynamic(light: 0x101217, dark: 0xF5F7FA),
                secondaryInk: dynamic(light: 0x525660, dark: 0x9CA6BA),
                mutedInk: dynamic(light: 0x6A6F7A, dark: 0x7F8A9E),
                accent: dynamic(light: 0x13294B, dark: 0x74AEFF),
                accentText: dynamic(light: 0x153363, dark: 0xA8CEFF),
                accentSoft: dynamic(light: 0x13294B, lightAlpha: 0.08, dark: 0x74AEFF, darkAlpha: 0.14),
                warning: dynamic(light: 0xB0520B, dark: 0xF5B041),
                warningSoft: dynamic(light: 0xFEF4E8, lightAlpha: 0.96, dark: 0xF5B041, darkAlpha: 0.16),
                ringTrack: dynamic(light: 0x101217, lightAlpha: 0.08, dark: 0xDCE6FF, darkAlpha: 0.12),
                mascotGold: hex(0xEAB543),
                mascotGoldShadow: hex(0xB8821D),
                mascotShackle: dynamic(light: 0x7B828E, dark: 0x9AA6BC),
                mascotMouth: hex(0x4D2615),
                liveActivityBackground: hex(0x0B0E14, alpha: 0.96),
                liveActivityInk: hex(0xF5F7FA),
                liveActivitySecondaryInk: hex(0x9CA6BA),
                liveActivityAccent: hex(0x74AEFF),
                liveActivityTrack: hex(0xDCE6FF, alpha: 0.14)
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
