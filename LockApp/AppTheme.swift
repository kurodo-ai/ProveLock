import SwiftUI
import UIKit

enum AppThemeID: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Default free brand theme: Crisp Alabaster Paper (Light) / Midnight Ink (Dark), follows OS appearance.
    case coolLight
    /// Pro light theme: porcelain sage paper & deep pine ink.
    case sagePaper
    /// Pro light theme: airy ecru linen & editorial terracotta.
    case warmLinen
    /// Pro dark theme: architectural carbon obsidian & brushed brass.
    case charcoal
    /// Pro dark theme: deep studio slate green & chalk mint.
    case chalkboard

    var id: String { rawValue }

    var isPro: Bool {
        self != .coolLight
    }

    static var proThemes: [AppThemeID] {
        allCases.filter(\.isPro)
    }

    /// Safely resolves persisted raw values, migrating legacy `"dawnNavy"` to the unified brand default.
    static func resolve(rawValue: String) -> AppThemeID {
        if let exact = AppThemeID(rawValue: rawValue) {
            return exact
        }
        return .coolLight
    }

    var displayName: String {
        switch self {
        case .coolLight: return "ProveLock 標準"
        case .sagePaper: return "セージペーパー"
        case .warmLinen: return "ウォームリネン"
        case .charcoal: return "チャコール"
        case .chalkboard: return "黒板グリーン"
        }
    }

    var subtitle: String {
        switch self {
        case .coolLight: return "白磁ペーパー / ミッドナイト（自動連動）"
        case .sagePaper: return "白磁・深森インク"
        case .warmLinen: return "生成り・テラコッタ"
        case .charcoal: return "漆黒・真鍮ゴールド"
        case .chalkboard: return "書斎グリーン・ミント"
        }
    }

    var theme: AppTheme {
        switch self {
        case .coolLight: return .coolLight
        case .sagePaper: return .sagePaper
        case .warmLinen: return .warmLinen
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
    /// Explicit color scheme for fixed light/dark Pro themes; `nil` follows the OS appearance.
    let preferredColorScheme: ColorScheme?
    /// True for dark stationery themes so dark-chrome styling stays consistent.
    var usesDarkChrome: Bool { preferredColorScheme == .dark }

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
    let warningForeground: Color
    let warningSoft: Color
    let escapeReadyAccent: Color
    let escapeReadySoft: Color
    let escapeStampFill: Color
    let escapeStampText: Color
    let emptyStampBorder: Color
    let danger: Color
    let dangerForeground: Color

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

    /// Concentric radius scale derived from `cardRadius` (22pt).
    var innerCardRadius: CGFloat { 14 }
    var controlRadius: CGFloat { 10 }
    var badgeRadius: CGFloat { 8 }

    // MARK: - Presets

    /// Free brand default: Crisp Warm Alabaster (Light) + Deep Midnight Ink (Dark).
    static let coolLight = AppTheme(
        id: .coolLight,
        preferredColorScheme: nil,
        swatchTop: Primitive.hex(0xF7F6F2),
        swatchBottom: Primitive.hex(0xF0EDE6),
        swatchDarkTop: Primitive.hex(0x0B0E14),
        swatchDarkBottom: Primitive.hex(0x111622),
        swatchButton: Primitive.hex(0x13294B),

        lockBackgroundTop: Primitive.dynamic(light: 0xF7F6F2, dark: 0x0B0E14),
        lockBackgroundBottom: Primitive.dynamic(light: 0xF0EDE6, dark: 0x111622),
        lockSurface: Primitive.dynamic(light: 0xFFFFFF, lightAlpha: 0.98, dark: 0x181F2E, darkAlpha: 0.98),
        lockSurfaceOpaque: Primitive.dynamic(light: 0xFFFFFF, dark: 0x181F2E),
        lockSurfaceBorder: Primitive.dynamic(light: 0x101217, lightAlpha: 0.07, dark: 0xDCE6FF, darkAlpha: 0.10),
        lockInk: Primitive.dynamic(light: 0x101217, dark: 0xF5F7FA),
        lockSecondaryText: Primitive.dynamic(light: 0x525660, dark: 0x9CA6BA),
        lockMutedText: Primitive.dynamic(light: 0x6A6F7A, dark: 0x7F8A9E),
        lockRingTrack: Primitive.dynamic(light: 0x101217, lightAlpha: 0.08, dark: 0xDCE6FF, darkAlpha: 0.12),
        lockRingFill: Primitive.dynamic(light: 0x13294B, dark: 0x74AEFF),

        accent: Primitive.dynamic(light: 0x13294B, dark: 0x74AEFF),
        accentText: Primitive.dynamic(light: 0x153363, dark: 0xA8CEFF),
        accentForeground: Primitive.dynamic(light: 0xFFFFFF, dark: 0x091121),
        accentSoft: Primitive.dynamic(light: 0x13294B, lightAlpha: 0.08, dark: 0x74AEFF, darkAlpha: 0.14),
        success: Primitive.dynamic(light: 0x13294B, dark: 0x74AEFF),
        successSoft: Primitive.dynamic(light: 0x13294B, lightAlpha: 0.08, dark: 0x74AEFF, darkAlpha: 0.14),
        warning: Primitive.dynamic(light: 0xB0520B, dark: 0xF5B041),
        warningForeground: Primitive.dynamic(light: 0xFFFFFF, dark: 0x1A1105),
        warningSoft: Primitive.dynamic(light: 0xFEF4E8, lightAlpha: 0.96, dark: 0xF5B041, darkAlpha: 0.16),
        escapeReadyAccent: Primitive.dynamic(light: 0x9A4409, dark: 0xF7B868),
        escapeReadySoft: Primitive.dynamic(light: 0xFEF4E8, lightAlpha: 0.98, dark: 0xEA8538, darkAlpha: 0.22),
        escapeStampFill: Primitive.dynamic(light: 0xE2DFD7, dark: 0x28334D),
        escapeStampText: Primitive.dynamic(light: 0x454852, dark: 0xDCE4F5),
        emptyStampBorder: Primitive.dynamic(light: 0xD8D4CA, dark: 0xDCE6FF, darkAlpha: 0.16),
        danger: Primitive.dynamic(light: 0xC82829, dark: 0xF87171),
        dangerForeground: Primitive.dynamic(light: 0xFFFFFF, dark: 0x1F0909),

        mascotGold: Primitive.hex(0xEAB543),
        mascotGoldShadow: Primitive.hex(0xB8821D),
        mascotShackle: Primitive.dynamic(light: 0x7B828E, dark: 0x9AA6BC),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.dynamic(light: 0x13294B, dark: 0x74AEFF),
        primaryButtonForeground: Primitive.dynamic(light: 0xFFFFFF, dark: 0x091121),
        primaryButtonRadius: 18,
        primaryButtonMinHeight: 54,
        secondaryButtonMinHeight: 50,
        cardRadius: 22,
        cardPadding: 18,
        cardBorderWidth: 0.75,
        stampRadius: 13,
        minTouchTarget: 44
    )

    /// Pro Light Theme: Porcelain Sage Mist & Deep Pine Ink.
    static let sagePaper = AppTheme(
        id: .sagePaper,
        preferredColorScheme: .light,
        swatchTop: Primitive.hex(0xF3F6F3),
        swatchBottom: Primitive.hex(0xE9EFEA),
        swatchDarkTop: Primitive.hex(0xF3F6F3),
        swatchDarkBottom: Primitive.hex(0xE9EFEA),
        swatchButton: Primitive.hex(0x144532),

        lockBackgroundTop: Primitive.hex(0xF3F6F3),
        lockBackgroundBottom: Primitive.hex(0xE9EFEA),
        lockSurface: Primitive.hex(0xFFFFFF, alpha: 0.98),
        lockSurfaceOpaque: Primitive.hex(0xFFFFFF),
        lockSurfaceBorder: Primitive.hex(0x0F1A14, alpha: 0.07),
        lockInk: Primitive.hex(0x0F1A14),
        lockSecondaryText: Primitive.hex(0x46584D),
        lockMutedText: Primitive.hex(0x5E7065),
        lockRingTrack: Primitive.hex(0x0F1A14, alpha: 0.08),
        lockRingFill: Primitive.hex(0x144532),

        accent: Primitive.hex(0x144532),
        accentText: Primitive.hex(0x144532),
        accentForeground: Primitive.hex(0xFFFFFF),
        accentSoft: Primitive.hex(0x144532, alpha: 0.08),
        success: Primitive.hex(0x144532),
        successSoft: Primitive.hex(0x144532, alpha: 0.08),
        warning: Primitive.hex(0xA8500E),
        warningForeground: Primitive.hex(0xFFFFFF),
        warningSoft: Primitive.hex(0xFEF4E7, alpha: 0.96),
        escapeReadyAccent: Primitive.hex(0x95440B),
        escapeReadySoft: Primitive.hex(0xFEF4E7, alpha: 0.98),
        escapeStampFill: Primitive.hex(0xD8E2DB),
        escapeStampText: Primitive.hex(0x2B3F34),
        emptyStampBorder: Primitive.hex(0xC9D7CD),
        danger: Primitive.hex(0xC42B2B),
        dangerForeground: Primitive.hex(0xFFFFFF),

        mascotGold: Primitive.hex(0xEAB543),
        mascotGoldShadow: Primitive.hex(0xB8821D),
        mascotShackle: Primitive.hex(0x7B8A82),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0x144532),
        primaryButtonForeground: Primitive.hex(0xFFFFFF),
        primaryButtonRadius: 18,
        primaryButtonMinHeight: 54,
        secondaryButtonMinHeight: 50,
        cardRadius: 22,
        cardPadding: 18,
        cardBorderWidth: 0.75,
        stampRadius: 13,
        minTouchTarget: 44
    )

    /// Pro Light Theme: Airy Ecru Linen & Editorial Terracotta.
    static let warmLinen = AppTheme(
        id: .warmLinen,
        preferredColorScheme: .light,
        swatchTop: Primitive.hex(0xF8F4EE),
        swatchBottom: Primitive.hex(0xEFE8DE),
        swatchDarkTop: Primitive.hex(0xF8F4EE),
        swatchDarkBottom: Primitive.hex(0xEFE8DE),
        swatchButton: Primitive.hex(0xA83A1C),

        lockBackgroundTop: Primitive.hex(0xF8F4EE),
        lockBackgroundBottom: Primitive.hex(0xEFE8DE),
        lockSurface: Primitive.hex(0xFFFDFB, alpha: 0.98),
        lockSurfaceOpaque: Primitive.hex(0xFFFDFB),
        lockSurfaceBorder: Primitive.hex(0x1D1612, alpha: 0.07),
        lockInk: Primitive.hex(0x1D1612),
        lockSecondaryText: Primitive.hex(0x5B4D45),
        lockMutedText: Primitive.hex(0x73635A),
        lockRingTrack: Primitive.hex(0x1D1612, alpha: 0.08),
        lockRingFill: Primitive.hex(0xA83A1C),

        accent: Primitive.hex(0xA83A1C),
        accentText: Primitive.hex(0x913016),
        accentForeground: Primitive.hex(0xFFFFFF),
        accentSoft: Primitive.hex(0xA83A1C, alpha: 0.09),
        success: Primitive.hex(0xA83A1C),
        successSoft: Primitive.hex(0xA83A1C, alpha: 0.09),
        warning: Primitive.hex(0xA44F0C),
        warningForeground: Primitive.hex(0xFFFFFF),
        warningSoft: Primitive.hex(0xFEF3E4, alpha: 0.96),
        escapeReadyAccent: Primitive.hex(0x904309),
        escapeReadySoft: Primitive.hex(0xFEF3E4, alpha: 0.98),
        escapeStampFill: Primitive.hex(0xE6DDD2),
        escapeStampText: Primitive.hex(0x473931),
        emptyStampBorder: Primitive.hex(0xDBD0C2),
        danger: Primitive.hex(0xC42828),
        dangerForeground: Primitive.hex(0xFFFFFF),

        mascotGold: Primitive.hex(0xEAB543),
        mascotGoldShadow: Primitive.hex(0xB8821D),
        mascotShackle: Primitive.hex(0x8A7F78),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0xA83A1C),
        primaryButtonForeground: Primitive.hex(0xFFFFFF),
        primaryButtonRadius: 18,
        primaryButtonMinHeight: 54,
        secondaryButtonMinHeight: 50,
        cardRadius: 22,
        cardPadding: 18,
        cardBorderWidth: 0.75,
        stampRadius: 13,
        minTouchTarget: 44
    )

    /// Pro Dark Theme: Architectural Carbon Obsidian & Brushed Brass.
    static let charcoal = AppTheme(
        id: .charcoal,
        preferredColorScheme: .dark,
        swatchTop: Primitive.hex(0x0E0E10),
        swatchBottom: Primitive.hex(0x141417),
        swatchDarkTop: Primitive.hex(0x0E0E10),
        swatchDarkBottom: Primitive.hex(0x141417),
        swatchButton: Primitive.hex(0xE6B347),

        lockBackgroundTop: Primitive.hex(0x0E0E10),
        lockBackgroundBottom: Primitive.hex(0x141417),
        lockSurface: Primitive.hex(0x1C1C20, alpha: 0.98),
        lockSurfaceOpaque: Primitive.hex(0x1C1C20),
        lockSurfaceBorder: Primitive.hex(0xFFFFFF, alpha: 0.09),
        lockInk: Primitive.hex(0xF5F5F7),
        lockSecondaryText: Primitive.hex(0xA4A4AE),
        lockMutedText: Primitive.hex(0x888892),
        lockRingTrack: Primitive.hex(0xFFFFFF, alpha: 0.11),
        lockRingFill: Primitive.hex(0xE6B347),

        accent: Primitive.hex(0xE6B347),
        accentText: Primitive.hex(0xF5D27F),
        accentForeground: Primitive.hex(0x11100C),
        accentSoft: Primitive.hex(0xE6B347, alpha: 0.14),
        success: Primitive.hex(0xE6B347),
        successSoft: Primitive.hex(0xE6B347, alpha: 0.14),
        warning: Primitive.hex(0xF2994A),
        warningForeground: Primitive.hex(0x1A1006),
        warningSoft: Primitive.hex(0xF2994A, alpha: 0.16),
        escapeReadyAccent: Primitive.hex(0xF5AD6A),
        escapeReadySoft: Primitive.hex(0xE67E3A, alpha: 0.22),
        escapeStampFill: Primitive.hex(0x2F2F36),
        escapeStampText: Primitive.hex(0xE8E8EE),
        emptyStampBorder: Primitive.hex(0xFFFFFF, alpha: 0.14),
        danger: Primitive.hex(0xF47672),
        dangerForeground: Primitive.hex(0x1C0909),

        mascotGold: Primitive.hex(0xEAB543),
        mascotGoldShadow: Primitive.hex(0xB8821D),
        mascotShackle: Primitive.hex(0x9FA4AE),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0xE6B347),
        primaryButtonForeground: Primitive.hex(0x11100C),
        primaryButtonRadius: 18,
        primaryButtonMinHeight: 54,
        secondaryButtonMinHeight: 50,
        cardRadius: 22,
        cardPadding: 18,
        cardBorderWidth: 0.75,
        stampRadius: 13,
        minTouchTarget: 44
    )

    /// Pro Dark Theme: Deep Studio Forest Slate & Chalk Mint.
    static let chalkboard = AppTheme(
        id: .chalkboard,
        preferredColorScheme: .dark,
        swatchTop: Primitive.hex(0x0B1512),
        swatchBottom: Primitive.hex(0x101E19),
        swatchDarkTop: Primitive.hex(0x0B1512),
        swatchDarkBottom: Primitive.hex(0x101E19),
        swatchButton: Primitive.hex(0x5ED19B),

        lockBackgroundTop: Primitive.hex(0x0B1512),
        lockBackgroundBottom: Primitive.hex(0x101E19),
        lockSurface: Primitive.hex(0x172923, alpha: 0.98),
        lockSurfaceOpaque: Primitive.hex(0x172923),
        lockSurfaceBorder: Primitive.hex(0xE8F5EE, alpha: 0.10),
        lockInk: Primitive.hex(0xF2F6F3),
        lockSecondaryText: Primitive.hex(0x9FB9AE),
        lockMutedText: Primitive.hex(0x839F93),
        lockRingTrack: Primitive.hex(0xE8F5EE, alpha: 0.12),
        lockRingFill: Primitive.hex(0x5ED19B),

        accent: Primitive.hex(0x5ED19B),
        accentText: Primitive.hex(0x9CE6C2),
        accentForeground: Primitive.hex(0x081A12),
        accentSoft: Primitive.hex(0x5ED19B, alpha: 0.14),
        success: Primitive.hex(0x5ED19B),
        successSoft: Primitive.hex(0x5ED19B, alpha: 0.14),
        warning: Primitive.hex(0xF0C056),
        warningForeground: Primitive.hex(0x1A1306),
        warningSoft: Primitive.hex(0xF0C056, alpha: 0.16),
        escapeReadyAccent: Primitive.hex(0xF5B574),
        escapeReadySoft: Primitive.hex(0xE6863E, alpha: 0.22),
        escapeStampFill: Primitive.hex(0x253E35),
        escapeStampText: Primitive.hex(0xE6F1EC),
        emptyStampBorder: Primitive.hex(0xE8F5EE, alpha: 0.15),
        danger: Primitive.hex(0xF2847E),
        dangerForeground: Primitive.hex(0x1C0909),

        mascotGold: Primitive.hex(0xEAB543),
        mascotGoldShadow: Primitive.hex(0xB8821D),
        mascotShackle: Primitive.hex(0x99ABA4),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0x5ED19B),
        primaryButtonForeground: Primitive.hex(0x081A12),
        primaryButtonRadius: 18,
        primaryButtonMinHeight: 54,
        secondaryButtonMinHeight: 50,
        cardRadius: 22,
        cardPadding: 18,
        cardBorderWidth: 0.75,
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
