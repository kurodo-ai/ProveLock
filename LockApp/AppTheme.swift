import SwiftUI
import UIKit

/// Named theme presets selectable in Settings and persisted via `@AppStorage`.
enum AppThemeID: String, CaseIterable, Identifiable, Codable, Sendable {
    case coolLight
    case dawnNavy
    case charcoal
    case chalkboard

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .coolLight: return "システムカラー"
        case .dawnNavy: return "夜明けネイビー"
        case .charcoal: return "チャコール"
        case .chalkboard: return "黒板グリーン"
        }
    }

    var subtitle: String {
        switch self {
        case .coolLight: return "ライト / ダーク連動"
        case .dawnNavy: return "ディープネイビー"
        case .charcoal: return "ダーク・真鍮"
        case .chalkboard: return "集中・黒板"
        }
    }

    var theme: AppTheme {
        switch self {
        case .coolLight: return .coolLight
        case .dawnNavy: return .dawnNavy
        case .charcoal: return .charcoal
        case .chalkboard: return .chalkboard
        }
    }
}

/// Three-layer design token system (Primitive -> Semantic -> Component)
/// for LockApp. Views read tokens from `@Environment(\.appTheme)` and never
/// embed raw hex values.
struct AppTheme: Equatable, Sendable {
    let id: AppThemeID
    /// True for dark stationery themes so system bars, pickers, and forms
    /// automatically use crisp light-on-dark chrome regardless of OS Light Mode.
    let usesDarkChrome: Bool

    // MARK: - Swatch Preview (Settings Theme Picker)
    let swatchTop: Color
    let swatchBottom: Color
    let swatchDarkTop: Color
    let swatchDarkBottom: Color
    let swatchButton: Color

    // MARK: - Semantic: Primary / Lock / Tab Atmosphere
    let lockBackgroundTop: Color
    let lockBackgroundBottom: Color
    let lockSurface: Color
    let lockSurfaceOpaque: Color
    let lockSurfaceBorder: Color
    let lockInk: Color
    let lockSecondaryText: Color
    let lockMutedText: Color
    let lockRingTrack: Color
    let lockRingFill: Color

    // MARK: - Semantic: Accents & Status
    let accent: Color
    /// High-contrast accent text for pills, streaks, and labels (>= 4.5:1 WCAG AA).
    let accentText: Color
    /// Foreground drawn on top of filled `accent` surfaces (e.g. stamp checkmark).
    let accentForeground: Color
    let accentSoft: Color
    let success: Color
    let successSoft: Color
    let warning: Color
    let warningSoft: Color
    let escapeReadyAccent: Color
    let escapeReadySoft: Color
    let escapeStampFill: Color
    let escapeStampText: Color
    let emptyStampBorder: Color
    let danger: Color

    // MARK: - Semantic: Padlock Mascot
    let mascotGold: Color
    let mascotGoldShadow: Color
    let mascotShackle: Color
    let mascotMouth: Color

    // MARK: - Component Tokens
    let primaryButtonBackground: Color
    let primaryButtonForeground: Color
    let primaryButtonRadius: CGFloat
    let primaryButtonMinHeight: CGFloat
    let secondaryButtonMinHeight: CGFloat
    let cardRadius: CGFloat
    let cardPadding: CGFloat
    let cardBorderWidth: CGFloat
    let stampRadius: CGFloat
    let minTouchTarget: CGFloat

    // MARK: - Presets

    static let coolLight = AppTheme(
        id: .coolLight,
        usesDarkChrome: false,
        swatchTop: Primitive.hex(0xE6EBF1),
        swatchBottom: Primitive.hex(0xDCE3EC),
        swatchDarkTop: Primitive.hex(0x161B24),
        swatchDarkBottom: Primitive.hex(0x10151E),
        swatchButton: Primitive.hex(0x181C24),

        lockBackgroundTop: Primitive.dynamic(light: 0xE6EBF1, dark: 0x161B24),
        lockBackgroundBottom: Primitive.dynamic(light: 0xDCE3EC, dark: 0x10151E),
        lockSurface: Primitive.dynamic(light: 0xFFFFFF, lightAlpha: 0.72, dark: 0x222A38, darkAlpha: 0.92),
        lockSurfaceOpaque: Primitive.dynamic(light: 0xFFFFFF, dark: 0x222A38),
        lockSurfaceBorder: Primitive.dynamic(light: 0x181C24, lightAlpha: 0.08, dark: 0xFFFFFF, darkAlpha: 0.10),
        lockInk: Primitive.dynamic(light: 0x181C24, dark: 0xF1F5F9),
        lockSecondaryText: Primitive.dynamic(light: 0x525C6E, dark: 0xA3B0C4),
        lockMutedText: Primitive.dynamic(light: 0x525C6E, dark: 0x94A3B8),
        lockRingTrack: Primitive.dynamic(light: 0x181C24, lightAlpha: 0.10, dark: 0xFFFFFF, darkAlpha: 0.14),
        lockRingFill: Primitive.dynamic(light: 0x181C24, dark: 0xF1F5F9),


        accent: Primitive.dynamic(light: 0x1E40AF, dark: 0x60A5FA),
        accentText: Primitive.dynamic(light: 0x1E40AF, dark: 0xBFDBFE),
        accentForeground: Primitive.dynamic(light: 0xFFFFFF, dark: 0x0F172A),
        accentSoft: Primitive.dynamic(light: 0x1E40AF, lightAlpha: 0.11, dark: 0x60A5FA, darkAlpha: 0.15),
        success: Primitive.dynamic(light: 0x1E40AF, dark: 0x60A5FA),
        successSoft: Primitive.dynamic(light: 0x1E40AF, lightAlpha: 0.11, dark: 0x60A5FA, darkAlpha: 0.15),
        warning: Primitive.dynamic(light: 0x9A3412, dark: 0xFCD34D),
        warningSoft: Primitive.dynamic(light: 0xFFF7ED, lightAlpha: 0.85, dark: 0xF59E0B, darkAlpha: 0.18),
        escapeReadyAccent: Primitive.dynamic(light: 0x9A3412, dark: 0xFDBA74),
        escapeReadySoft: Primitive.dynamic(light: 0xFFF7ED, lightAlpha: 0.90, dark: 0xEA580C, darkAlpha: 0.20),
        escapeStampFill: Primitive.dynamic(light: 0xCBD5E1, dark: 0x3A4352),
        escapeStampText: Primitive.dynamic(light: 0x334155, dark: 0xE2E8F0),
        emptyStampBorder: Primitive.dynamic(light: 0xDFDDD5, dark: 0x3B3934),
        danger: Primitive.dynamic(light: 0xB01C1C, dark: 0xF87171),

        mascotGold: Primitive.hex(0xEBB94D),
        mascotGoldShadow: Primitive.hex(0xB58524),
        mascotShackle: Primitive.dynamic(light: 0x8893A2, dark: 0x9AA5B5),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.dynamic(light: 0x181C24, dark: 0xF1F5F9),
        primaryButtonForeground: Primitive.dynamic(light: 0xFFFFFF, dark: 0x11151C),
        primaryButtonRadius: 28,
        primaryButtonMinHeight: 56,
        secondaryButtonMinHeight: 50,
        cardRadius: 24,
        cardPadding: 20,
        cardBorderWidth: 1,
        stampRadius: 13,
        minTouchTarget: 44
    )

    static let dawnNavy = AppTheme(
        id: .dawnNavy,
        usesDarkChrome: true,
        swatchTop: Primitive.hex(0x12182B),
        swatchBottom: Primitive.hex(0x1B2440),
        swatchDarkTop: Primitive.hex(0x12182B),
        swatchDarkBottom: Primitive.hex(0x1B2440),
        swatchButton: Primitive.hex(0xF8FAFC),

        lockBackgroundTop: Primitive.hex(0x12182B),
        lockBackgroundBottom: Primitive.hex(0x1B2440),
        lockSurface: Primitive.hex(0x222D4C, alpha: 0.94),
        lockSurfaceOpaque: Primitive.hex(0x222D4C),
        lockSurfaceBorder: Primitive.hex(0xFFFFFF, alpha: 0.12),
        lockInk: Primitive.hex(0xF4F6FB),
        lockSecondaryText: Primitive.hex(0xA9B6D1),
        lockMutedText: Primitive.hex(0x99A7C4),
        lockRingTrack: Primitive.hex(0xFFFFFF, alpha: 0.14),
        lockRingFill: Primitive.hex(0xF8FAFC),


        accent: Primitive.hex(0x60A5FA),
        accentText: Primitive.hex(0xBFDBFE),
        accentForeground: Primitive.hex(0x0F172A),
        accentSoft: Primitive.hex(0x60A5FA, alpha: 0.15),
        success: Primitive.hex(0x60A5FA),
        successSoft: Primitive.hex(0x60A5FA, alpha: 0.15),
        warning: Primitive.hex(0xFCD34D),
        warningSoft: Primitive.hex(0xF59E0B, alpha: 0.18),
        escapeReadyAccent: Primitive.hex(0xFDBA74),
        escapeReadySoft: Primitive.hex(0xEA580C, alpha: 0.22),
        escapeStampFill: Primitive.hex(0x334166),
        escapeStampText: Primitive.hex(0xE2E8F0),
        emptyStampBorder: Primitive.hex(0xFFFFFF, alpha: 0.16),
        danger: Primitive.hex(0xF87171),

        mascotGold: Primitive.hex(0xEBB94D),
        mascotGoldShadow: Primitive.hex(0xB58524),
        mascotShackle: Primitive.hex(0x9AA8BE),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0xF8FAFC),
        primaryButtonForeground: Primitive.hex(0x12182B),
        primaryButtonRadius: 28,
        primaryButtonMinHeight: 56,
        secondaryButtonMinHeight: 50,
        cardRadius: 24,
        cardPadding: 20,
        cardBorderWidth: 1,
        stampRadius: 13,
        minTouchTarget: 44
    )

    static let charcoal = AppTheme(
        id: .charcoal,
        usesDarkChrome: true,
        swatchTop: Primitive.hex(0x1B1917),
        swatchBottom: Primitive.hex(0x25221F),
        swatchDarkTop: Primitive.hex(0x1B1917),
        swatchDarkBottom: Primitive.hex(0x25221F),
        swatchButton: Primitive.hex(0xEBB94D),

        lockBackgroundTop: Primitive.hex(0x1B1917),
        lockBackgroundBottom: Primitive.hex(0x25221F),
        lockSurface: Primitive.hex(0x2E2A26, alpha: 0.96),
        lockSurfaceOpaque: Primitive.hex(0x2E2A26),
        lockSurfaceBorder: Primitive.hex(0xFFFFFF, alpha: 0.11),
        lockInk: Primitive.hex(0xF7F4EE),
        lockSecondaryText: Primitive.hex(0xBEB7AC),
        lockMutedText: Primitive.hex(0xABA397),
        lockRingTrack: Primitive.hex(0xFFFFFF, alpha: 0.14),
        lockRingFill: Primitive.hex(0xEBB94D),


        accent: Primitive.hex(0xEBB94D),
        accentText: Primitive.hex(0xFDE08D),
        accentForeground: Primitive.hex(0x1B1917),
        accentSoft: Primitive.hex(0xEBB94D, alpha: 0.15),
        success: Primitive.hex(0xEBB94D),
        successSoft: Primitive.hex(0xEBB94D, alpha: 0.15),
        warning: Primitive.hex(0xFCD34D),
        warningSoft: Primitive.hex(0xF59E0B, alpha: 0.18),
        escapeReadyAccent: Primitive.hex(0xFDBA74),
        escapeReadySoft: Primitive.hex(0xEA580C, alpha: 0.22),
        escapeStampFill: Primitive.hex(0x443E38),
        escapeStampText: Primitive.hex(0xEDE8E0),
        emptyStampBorder: Primitive.hex(0xFFFFFF, alpha: 0.16),
        danger: Primitive.hex(0xF87171),

        mascotGold: Primitive.hex(0xEBB94D),
        mascotGoldShadow: Primitive.hex(0xB58524),
        mascotShackle: Primitive.hex(0xA4AAB4),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0xEBB94D),
        primaryButtonForeground: Primitive.hex(0x1B1917),
        primaryButtonRadius: 28,
        primaryButtonMinHeight: 56,
        secondaryButtonMinHeight: 50,
        cardRadius: 24,
        cardPadding: 20,
        cardBorderWidth: 1,
        stampRadius: 13,
        minTouchTarget: 44
    )

    static let chalkboard = AppTheme(
        id: .chalkboard,
        usesDarkChrome: true,
        swatchTop: Primitive.hex(0x132A22),
        swatchBottom: Primitive.hex(0x1B392F),
        swatchDarkTop: Primitive.hex(0x132A22),
        swatchDarkBottom: Primitive.hex(0x1B392F),
        swatchButton: Primitive.hex(0xFBF7EE),

        lockBackgroundTop: Primitive.hex(0x132A22),
        lockBackgroundBottom: Primitive.hex(0x1B392F),
        lockSurface: Primitive.hex(0x214438, alpha: 0.96),
        lockSurfaceOpaque: Primitive.hex(0x214438),
        lockSurfaceBorder: Primitive.hex(0xFFFFFF, alpha: 0.12),
        lockInk: Primitive.hex(0xF4F7F2),
        lockSecondaryText: Primitive.hex(0xB0CBBF),
        lockMutedText: Primitive.hex(0x9EBCAE),
        lockRingTrack: Primitive.hex(0xFFFFFF, alpha: 0.15),
        lockRingFill: Primitive.hex(0xFBF7EE),


        accent: Primitive.hex(0x4ADE80),
        accentText: Primitive.hex(0xBBF7D0),
        accentForeground: Primitive.hex(0x0F261E),
        accentSoft: Primitive.hex(0x4ADE80, alpha: 0.14),
        success: Primitive.hex(0x4ADE80),
        successSoft: Primitive.hex(0x4ADE80, alpha: 0.14),
        warning: Primitive.hex(0xFCD34D),
        warningSoft: Primitive.hex(0xF59E0B, alpha: 0.18),
        escapeReadyAccent: Primitive.hex(0xFDBA74),
        escapeReadySoft: Primitive.hex(0xEA580C, alpha: 0.24),
        escapeStampFill: Primitive.hex(0x2F5648),
        escapeStampText: Primitive.hex(0xE6F0EC),
        emptyStampBorder: Primitive.hex(0xFFFFFF, alpha: 0.16),
        danger: Primitive.hex(0xFCA5A5),

        mascotGold: Primitive.hex(0xEBB94D),
        mascotGoldShadow: Primitive.hex(0xB58524),
        mascotShackle: Primitive.hex(0x9FB0AC),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0xFBF7EE),
        primaryButtonForeground: Primitive.hex(0x132A22),
        primaryButtonRadius: 28,
        primaryButtonMinHeight: 56,
        secondaryButtonMinHeight: 50,
        cardRadius: 24,
        cardPadding: 20,
        cardBorderWidth: 1,
        stampRadius: 13,
        minTouchTarget: 44
    )

    func surfaceFill(reduceTransparency: Bool) -> Color {
        reduceTransparency ? lockSurfaceOpaque : lockSurface
    }

    // MARK: - Primitive Palette Helpers

    private enum Primitive {
        static func hex(_ value: UInt32, alpha: CGFloat = 1) -> Color {
            Color(uiColor: uiColor(value, alpha: alpha))
        }

        static func dynamic(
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
}

// MARK: - Environment

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = .coolLight
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}

// MARK: - Haptics

/// Restrained, intentional tactile feedback for key milestones.
@MainActor
enum Haptics {
    private static let rigidGenerator = UIImpactFeedbackGenerator(style: .rigid)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let heavyGenerator = UIImpactFeedbackGenerator(style: .heavy)
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let selectionGenerator = UISelectionFeedbackGenerator()

    static func prepareInteractive() {
        rigidGenerator.prepare()
        mediumGenerator.prepare()
        heavyGenerator.prepare()
        lightGenerator.prepare()
        selectionGenerator.prepare()
    }

    /// Pre-warmed landing thud used in launch choreography (zero on-frame allocation).
    static func launchLanded() {
        mediumGenerator.impactOccurred(intensity: 0.72)
        mediumGenerator.prepare()
    }

    /// Mechanical "Locked In" switch click (2-beat ratchet).
    static func timerStarted() {
        let rigid = UIImpactFeedbackGenerator(style: .rigid)
        rigid.prepare()
        rigid.impactOccurred(intensity: 0.85)
        LockSoundEngine.shared.play(.timerStart)

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(45))
            let med = UIImpactFeedbackGenerator(style: .medium)
            med.impactOccurred(intensity: 0.9)
        }
    }

    static func photoConfirmed() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        LockSoundEngine.shared.play(.pinClick)
    }

    static func warning() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.warning)
    }

    static func escapeStarted() {
        let generator = UIImpactFeedbackGenerator(style: .soft)
        generator.impactOccurred()
    }

    /// Synchronized 0.50s 3-pin tumbler buildup -> explosive heavy shackle pop.
    static func proofUnlocked(allClear: Bool = false) {
        let pin = UIImpactFeedbackGenerator(style: .rigid)
        let heavy = UIImpactFeedbackGenerator(style: .heavy)
        let notify = UINotificationFeedbackGenerator()
        pin.prepare()
        heavy.prepare()
        notify.prepare()

        LockSoundEngine.shared.play(allClear ? .allClearUnlock : .unlockPop)

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            pin.impactOccurred(intensity: 0.50)

            try? await Task.sleep(for: .milliseconds(160))
            pin.impactOccurred(intensity: 0.72)

            try? await Task.sleep(for: .milliseconds(150))
            pin.impactOccurred(intensity: 0.92)

            // 500ms total: BOOM! Heavy shackle spring release
            try? await Task.sleep(for: .milliseconds(110))
            heavy.impactOccurred(intensity: 1.0)
            notify.notificationOccurred(.success)

            // Secondary resonant aftershock synced to the echo shockwave ring on ALL CLEAR
            if allClear {
                try? await Task.sleep(for: .milliseconds(135))
                let aftershock = UIImpactFeedbackGenerator(style: .medium)
                aftershock.impactOccurred(intensity: 0.72)
            }
        }
    }

    static func unlocked() {
        proofUnlocked(allClear: false)
    }

    /// Understated, dry mechanical slide for 3-minute escape unlock.
    static func escapeUnlocked() {
        let generator = UIImpactFeedbackGenerator(style: .soft)
        generator.impactOccurred(intensity: 0.75)
        LockSoundEngine.shared.play(.escapeUnlock)
    }

    /// Heavy steel shackle slam when lock engages (uses pre-warmed generator for zero frame hitch).
    static func lockSlammed() {
        heavyGenerator.impactOccurred(intensity: 0.95)
        heavyGenerator.prepare()
        LockSoundEngine.shared.play(.lockSlam)
    }

    /// Double crisp micro-rattle when tapping a locked padlock.
    static func lockedRattle() {
        rigidGenerator.impactOccurred(intensity: 0.88)
        LockSoundEngine.shared.play(.rattle)

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(64))
            rigidGenerator.impactOccurred(intensity: 0.72)
            rigidGenerator.prepare()
        }
    }

    /// Light spring pop when tapping an unlocked padlock.
    static func unlockedBounce() {
        lightGenerator.impactOccurred(intensity: 0.88)
        lightGenerator.prepare()
        LockSoundEngine.shared.play(.pinClick)
    }

    static func rejected() {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.error)
        LockSoundEngine.shared.play(.reject)
    }

    static func selection() {
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }
}
