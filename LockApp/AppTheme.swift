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
        case .coolLight: return "上質紙・グラファイト"
        case .dawnNavy: return "群青・朝霧"
        case .charcoal: return "墨・磨かれた真鍮"
        case .chalkboard: return "深緑・チョーク"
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
        swatchTop: Primitive.hex(0xF3F0E8),
        swatchBottom: Primitive.hex(0xE9E4D8),
        swatchDarkTop: Primitive.hex(0x17171A),
        swatchDarkBottom: Primitive.hex(0x111114),
        swatchButton: Primitive.hex(0x1B1A17),

        lockBackgroundTop: Primitive.dynamic(light: 0xF3F0E8, dark: 0x17171A),
        lockBackgroundBottom: Primitive.dynamic(light: 0xE9E4D8, dark: 0x111114),
        lockSurface: Primitive.dynamic(light: 0xFFFFFF, lightAlpha: 0.94, dark: 0x232327, darkAlpha: 0.95),
        lockSurfaceOpaque: Primitive.dynamic(light: 0xFFFFFF, dark: 0x232327),
        lockSurfaceBorder: Primitive.dynamic(light: 0x1B1A17, lightAlpha: 0.09, dark: 0xF4F3F0, darkAlpha: 0.10),
        lockInk: Primitive.dynamic(light: 0x1B1A17, dark: 0xF4F3F0),
        lockSecondaryText: Primitive.dynamic(light: 0x524F48, dark: 0xACA9A2),
        lockMutedText: Primitive.dynamic(light: 0x6A665E, dark: 0x908D87),
        lockRingTrack: Primitive.dynamic(light: 0x1B1A17, lightAlpha: 0.10, dark: 0xF4F3F0, darkAlpha: 0.14),
        lockRingFill: Primitive.dynamic(light: 0x1B1A17, dark: 0xF4F3F0),

        accent: Primitive.dynamic(light: 0x264488, dark: 0x78ACF5),
        accentText: Primitive.dynamic(light: 0x203A75, dark: 0xB8D4FC),
        accentForeground: Primitive.dynamic(light: 0xFFFFFF, dark: 0x11151E),
        accentSoft: Primitive.dynamic(light: 0x264488, lightAlpha: 0.10, dark: 0x78ACF5, darkAlpha: 0.15),
        success: Primitive.dynamic(light: 0x264488, dark: 0x78ACF5),
        successSoft: Primitive.dynamic(light: 0x264488, lightAlpha: 0.10, dark: 0x78ACF5, darkAlpha: 0.15),
        warning: Primitive.dynamic(light: 0xA64B12, dark: 0xF2B84B),
        warningSoft: Primitive.dynamic(light: 0xFDF2E4, lightAlpha: 0.92, dark: 0xF2B84B, darkAlpha: 0.16),
        escapeReadyAccent: Primitive.dynamic(light: 0x9A4010, dark: 0xF5A862),
        escapeReadySoft: Primitive.dynamic(light: 0xFDF2E4, lightAlpha: 0.94, dark: 0xE67E35, darkAlpha: 0.20),
        escapeStampFill: Primitive.dynamic(light: 0xDCD7CB, dark: 0x36363C),
        escapeStampText: Primitive.dynamic(light: 0x3D3A33, dark: 0xE6E5E0),
        emptyStampBorder: Primitive.dynamic(light: 0xD5CFC2, dark: 0x3A3A40),
        danger: Primitive.dynamic(light: 0xB42323, dark: 0xF27979),

        mascotGold: Primitive.hex(0xE8B64C),
        mascotGoldShadow: Primitive.hex(0xB38322),
        mascotShackle: Primitive.dynamic(light: 0x868B94, dark: 0x9DA3AE),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.dynamic(light: 0x1B1A17, dark: 0xF4F3F0),
        primaryButtonForeground: Primitive.dynamic(light: 0xFAF8F3, dark: 0x141417),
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
        swatchTop: Primitive.hex(0x0F172A),
        swatchBottom: Primitive.hex(0x17233D),
        swatchDarkTop: Primitive.hex(0x0F172A),
        swatchDarkBottom: Primitive.hex(0x17233D),
        swatchButton: Primitive.hex(0xF3F6FC),

        lockBackgroundTop: Primitive.hex(0x0F172A),
        lockBackgroundBottom: Primitive.hex(0x17233D),
        lockSurface: Primitive.hex(0x202D4B, alpha: 0.95),
        lockSurfaceOpaque: Primitive.hex(0x202D4B),
        lockSurfaceBorder: Primitive.hex(0xC7D8FF, alpha: 0.12),
        lockInk: Primitive.hex(0xF3F6FC),
        lockSecondaryText: Primitive.hex(0xA8B7D4),
        lockMutedText: Primitive.hex(0x8F9FBF),
        lockRingTrack: Primitive.hex(0xC7D8FF, alpha: 0.14),
        lockRingFill: Primitive.hex(0xF3F6FC),

        accent: Primitive.hex(0x7AB0FF),
        accentText: Primitive.hex(0xC4DDFF),
        accentForeground: Primitive.hex(0x0F172A),
        accentSoft: Primitive.hex(0x7AB0FF, alpha: 0.15),
        success: Primitive.hex(0x7AB0FF),
        successSoft: Primitive.hex(0x7AB0FF, alpha: 0.15),
        warning: Primitive.hex(0xF5B951),
        warningSoft: Primitive.hex(0xF5B951, alpha: 0.16),
        escapeReadyAccent: Primitive.hex(0xF7B06B),
        escapeReadySoft: Primitive.hex(0xEA8538, alpha: 0.22),
        escapeStampFill: Primitive.hex(0x314066),
        escapeStampText: Primitive.hex(0xE4ECF9),
        emptyStampBorder: Primitive.hex(0xC7D8FF, alpha: 0.18),
        danger: Primitive.hex(0xF47B7B),

        mascotGold: Primitive.hex(0xE8B64C),
        mascotGoldShadow: Primitive.hex(0xB38322),
        mascotShackle: Primitive.hex(0x9BA9C0),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0xF3F6FC),
        primaryButtonForeground: Primitive.hex(0x0F172A),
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
        swatchTop: Primitive.hex(0x191715),
        swatchBottom: Primitive.hex(0x221F1C),
        swatchDarkTop: Primitive.hex(0x191715),
        swatchDarkBottom: Primitive.hex(0x221F1C),
        swatchButton: Primitive.hex(0xF5EFE4),

        lockBackgroundTop: Primitive.hex(0x191715),
        lockBackgroundBottom: Primitive.hex(0x221F1C),
        lockSurface: Primitive.hex(0x2D2924, alpha: 0.96),
        lockSurfaceOpaque: Primitive.hex(0x2D2924),
        lockSurfaceBorder: Primitive.hex(0xF5EDE0, alpha: 0.11),
        lockInk: Primitive.hex(0xF6F2EA),
        lockSecondaryText: Primitive.hex(0xB8B0A4),
        lockMutedText: Primitive.hex(0x9B9386),
        lockRingTrack: Primitive.hex(0xF5EDE0, alpha: 0.14),
        lockRingFill: Primitive.hex(0xE8B64C),

        accent: Primitive.hex(0xE8B64C),
        accentText: Primitive.hex(0xF7D788),
        accentForeground: Primitive.hex(0x191715),
        accentSoft: Primitive.hex(0xE8B64C, alpha: 0.15),
        success: Primitive.hex(0xE8B64C),
        successSoft: Primitive.hex(0xE8B64C, alpha: 0.15),
        warning: Primitive.hex(0xF29052),
        warningSoft: Primitive.hex(0xF29052, alpha: 0.17),
        escapeReadyAccent: Primitive.hex(0xF5A46C),
        escapeReadySoft: Primitive.hex(0xE6783A, alpha: 0.22),
        escapeStampFill: Primitive.hex(0x433D36),
        escapeStampText: Primitive.hex(0xEFE9DF),
        emptyStampBorder: Primitive.hex(0xF5EDE0, alpha: 0.16),
        danger: Primitive.hex(0xF07872),

        mascotGold: Primitive.hex(0xE8B64C),
        mascotGoldShadow: Primitive.hex(0xB38322),
        mascotShackle: Primitive.hex(0xA6ABB3),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0xF5EFE4),
        primaryButtonForeground: Primitive.hex(0x191715),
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
        swatchTop: Primitive.hex(0x12261F),
        swatchBottom: Primitive.hex(0x183229),
        swatchDarkTop: Primitive.hex(0x12261F),
        swatchDarkBottom: Primitive.hex(0x183229),
        swatchButton: Primitive.hex(0xF6F1E5),

        lockBackgroundTop: Primitive.hex(0x12261F),
        lockBackgroundBottom: Primitive.hex(0x183229),
        lockSurface: Primitive.hex(0x214036, alpha: 0.96),
        lockSurfaceOpaque: Primitive.hex(0x214036),
        lockSurfaceBorder: Primitive.hex(0xE8F0EB, alpha: 0.12),
        lockInk: Primitive.hex(0xF4F5EE),
        lockSecondaryText: Primitive.hex(0xAEC7BC),
        lockMutedText: Primitive.hex(0x93B1A4),
        lockRingTrack: Primitive.hex(0xE8F0EB, alpha: 0.15),
        lockRingFill: Primitive.hex(0xF6F1E5),

        accent: Primitive.hex(0x6CC99E),
        accentText: Primitive.hex(0xB8EBD2),
        accentForeground: Primitive.hex(0x0E221B),
        accentSoft: Primitive.hex(0x6CC99E, alpha: 0.15),
        success: Primitive.hex(0x6CC99E),
        successSoft: Primitive.hex(0x6CC99E, alpha: 0.15),
        warning: Primitive.hex(0xF0C65E),
        warningSoft: Primitive.hex(0xF0C65E, alpha: 0.17),
        escapeReadyAccent: Primitive.hex(0xF5B574),
        escapeReadySoft: Primitive.hex(0xE6863E, alpha: 0.22),
        escapeStampFill: Primitive.hex(0x305548),
        escapeStampText: Primitive.hex(0xE8F1EC),
        emptyStampBorder: Primitive.hex(0xE8F0EB, alpha: 0.17),
        danger: Primitive.hex(0xF28B82),

        mascotGold: Primitive.hex(0xE8B64C),
        mascotGoldShadow: Primitive.hex(0xB38322),
        mascotShackle: Primitive.hex(0x9FB0AC),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0xF6F1E5),
        primaryButtonForeground: Primitive.hex(0x12261F),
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
