import SwiftUI
import UIKit

enum AppThemeID: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Default free brand theme: Warm Paper (Light) / Dawn Navy (Dark), follows OS appearance.
    case coolLight
    /// Pro light theme: soft sage washi paper & deep forest ink.
    case sagePaper
    /// Pro light theme: warm natural linen & terracotta ink.
    case warmLinen
    /// Pro dark theme: warm obsidian charcoal & brushed brass.
    case charcoal
    /// Pro dark theme: schoolhouse slate green & chalk accents.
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
        case .coolLight: return "クリーンホワイト / ダーク（自動連動）"
        case .sagePaper: return "淡い和紙・森インク"
        case .warmLinen: return "生成り手帳・テラコッタ"
        case .charcoal: return "墨・磨かれた真鍮"
        case .chalkboard: return "深緑・チョーク"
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

    /// Concentric radius scale derived from `cardRadius` (24pt).
    var innerCardRadius: CGFloat { 14 }
    var controlRadius: CGFloat { 10 }
    var badgeRadius: CGFloat { 8 }

    // MARK: - Presets

    /// Free brand default: Crisp iOS Utility Light + Obsidian Dark (follows OS appearance).
    static let coolLight = AppTheme(
        id: .coolLight,
        preferredColorScheme: nil,
        swatchTop: Primitive.hex(0xF2F4F7),
        swatchBottom: Primitive.hex(0xF2F4F7),
        swatchDarkTop: Primitive.hex(0x0B0D12),
        swatchDarkBottom: Primitive.hex(0x11151E),
        swatchButton: Primitive.hex(0x1D63ED),

        lockBackgroundTop: Primitive.dynamic(light: 0xF2F4F7, dark: 0x0B0D12),
        lockBackgroundBottom: Primitive.dynamic(light: 0xF2F4F7, dark: 0x11151E),
        lockSurface: Primitive.dynamic(light: 0xFFFFFF, lightAlpha: 1.0, dark: 0x171B24, darkAlpha: 1.0),
        lockSurfaceOpaque: Primitive.dynamic(light: 0xFFFFFF, dark: 0x171B24),
        lockSurfaceBorder: Primitive.dynamic(light: 0x0F172A, lightAlpha: 0.08, dark: 0xE2E8F0, darkAlpha: 0.12),
        lockInk: Primitive.dynamic(light: 0x0F172A, dark: 0xF8FAFC),
        lockSecondaryText: Primitive.dynamic(light: 0x475569, dark: 0x94A3B8),
        lockMutedText: Primitive.dynamic(light: 0x64748B, dark: 0x64748B),
        lockRingTrack: Primitive.dynamic(light: 0x0F172A, lightAlpha: 0.09, dark: 0xE2E8F0, darkAlpha: 0.14),
        lockRingFill: Primitive.dynamic(light: 0x1D63ED, dark: 0x4F8BFF),

        accent: Primitive.dynamic(light: 0x1D63ED, dark: 0x4F8BFF),
        accentText: Primitive.dynamic(light: 0x1752C9, dark: 0x7EB0FF),
        accentForeground: Primitive.dynamic(light: 0xFFFFFF, dark: 0x081020),
        accentSoft: Primitive.dynamic(light: 0x1D63ED, lightAlpha: 0.10, dark: 0x4F8BFF, darkAlpha: 0.16),
        success: Primitive.dynamic(light: 0x15803D, dark: 0x34D399),
        successSoft: Primitive.dynamic(light: 0x15803D, lightAlpha: 0.11, dark: 0x34D399, darkAlpha: 0.16),
        warning: Primitive.dynamic(light: 0xC25E0A, dark: 0xF5B951),
        warningForeground: Primitive.dynamic(light: 0xFFFFFF, dark: 0x1C1408),
        warningSoft: Primitive.dynamic(light: 0xFEF3E7, lightAlpha: 1.0, dark: 0xF5B951, darkAlpha: 0.16),
        escapeReadyAccent: Primitive.dynamic(light: 0xB45309, dark: 0xF7B06B),
        escapeReadySoft: Primitive.dynamic(light: 0xFEF3E7, lightAlpha: 1.0, dark: 0xEA8538, darkAlpha: 0.22),
        escapeStampFill: Primitive.dynamic(light: 0xE2E8F0, dark: 0x2A3244),
        escapeStampText: Primitive.dynamic(light: 0x334155, dark: 0xE2E8F0),
        emptyStampBorder: Primitive.dynamic(light: 0xCBD5E1, dark: 0x94A3B8, darkAlpha: 0.24),
        danger: Primitive.dynamic(light: 0xDC2626, dark: 0xF87171),
        dangerForeground: Primitive.dynamic(light: 0xFFFFFF, dark: 0x1A0B0B),

        mascotGold: Primitive.hex(0xE8B64C),
        mascotGoldShadow: Primitive.hex(0xB38322),
        mascotShackle: Primitive.dynamic(light: 0x868B94, dark: 0x9BA9C0),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.dynamic(light: 0x1D63ED, dark: 0x4F8BFF),
        primaryButtonForeground: Primitive.dynamic(light: 0xFFFFFF, dark: 0x081020),
        primaryButtonRadius: 14,
        primaryButtonMinHeight: 50,
        secondaryButtonMinHeight: 46,
        cardRadius: 18,
        cardPadding: 16,
        cardBorderWidth: 1,
        stampRadius: 10,
        minTouchTarget: 44
    )

    /// Pro Light Theme: Soft Sage Washi Paper & Forest Ink.
    static let sagePaper = AppTheme(
        id: .sagePaper,
        preferredColorScheme: .light,
        swatchTop: Primitive.hex(0xE6EFE7),
        swatchBottom: Primitive.hex(0xD7E5D9),
        swatchDarkTop: Primitive.hex(0xE6EFE7),
        swatchDarkBottom: Primitive.hex(0xD7E5D9),
        swatchButton: Primitive.hex(0x1A5C3F),

        lockBackgroundTop: Primitive.hex(0xE6EFE7),
        lockBackgroundBottom: Primitive.hex(0xD7E5D9),
        lockSurface: Primitive.hex(0xFFFFFF, alpha: 0.96),
        lockSurfaceOpaque: Primitive.hex(0xFFFFFF),
        lockSurfaceBorder: Primitive.hex(0x17241D, alpha: 0.13),
        lockInk: Primitive.hex(0x17241D),
        lockSecondaryText: Primitive.hex(0x43564B),
        lockMutedText: Primitive.hex(0x52675B),
        lockRingTrack: Primitive.hex(0x17241D, alpha: 0.11),
        lockRingFill: Primitive.hex(0x1A5C3F),

        accent: Primitive.hex(0x1A5C3F),
        accentText: Primitive.hex(0x164E35),
        accentForeground: Primitive.hex(0xFFFFFF),
        accentSoft: Primitive.hex(0x1A5C3F, alpha: 0.12),
        success: Primitive.hex(0x1A5C3F),
        successSoft: Primitive.hex(0x1A5C3F, alpha: 0.12),
        warning: Primitive.hex(0x9F4D12),
        warningForeground: Primitive.hex(0xFFFFFF),
        warningSoft: Primitive.hex(0xFDF3E4, alpha: 0.95),
        escapeReadyAccent: Primitive.hex(0x93420D),
        escapeReadySoft: Primitive.hex(0xFDF3E4, alpha: 0.96),
        escapeStampFill: Primitive.hex(0xCCDAD0),
        escapeStampText: Primitive.hex(0x2B3D33),
        emptyStampBorder: Primitive.hex(0xBDD0C2),
        danger: Primitive.hex(0xB32828),
        dangerForeground: Primitive.hex(0xFFFFFF),

        mascotGold: Primitive.hex(0xE8B64C),
        mascotGoldShadow: Primitive.hex(0xB38322),
        mascotShackle: Primitive.hex(0x7F8D86),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0x1A5C3F),
        primaryButtonForeground: Primitive.hex(0xFFFFFF),
        primaryButtonRadius: 28,
        primaryButtonMinHeight: 56,
        secondaryButtonMinHeight: 50,
        cardRadius: 24,
        cardPadding: 20,
        cardBorderWidth: 1,
        stampRadius: 13,
        minTouchTarget: 44
    )

    /// Pro Light Theme: Warm Natural Linen & Terracotta Ink.
    static let warmLinen = AppTheme(
        id: .warmLinen,
        preferredColorScheme: .light,
        swatchTop: Primitive.hex(0xF2E8DC),
        swatchBottom: Primitive.hex(0xE5D6C4),
        swatchDarkTop: Primitive.hex(0xF2E8DC),
        swatchDarkBottom: Primitive.hex(0xE5D6C4),
        swatchButton: Primitive.hex(0xA63D1A),

        lockBackgroundTop: Primitive.hex(0xF2E8DC),
        lockBackgroundBottom: Primitive.hex(0xE5D6C4),
        lockSurface: Primitive.hex(0xFFFDF9, alpha: 0.97),
        lockSurfaceOpaque: Primitive.hex(0xFFFDF9),
        lockSurfaceBorder: Primitive.hex(0x241B16, alpha: 0.13),
        lockInk: Primitive.hex(0x241B16),
        lockSecondaryText: Primitive.hex(0x57483F),
        lockMutedText: Primitive.hex(0x6D5C52),
        lockRingTrack: Primitive.hex(0x241B16, alpha: 0.11),
        lockRingFill: Primitive.hex(0xA63D1A),

        accent: Primitive.hex(0xA63D1A),
        accentText: Primitive.hex(0x8F3314),
        accentForeground: Primitive.hex(0xFFFFFF),
        accentSoft: Primitive.hex(0xA63D1A, alpha: 0.12),
        success: Primitive.hex(0xA63D1A),
        successSoft: Primitive.hex(0xA63D1A, alpha: 0.12),
        warning: Primitive.hex(0x9A530E),
        warningForeground: Primitive.hex(0xFFFFFF),
        warningSoft: Primitive.hex(0xFDF1DF, alpha: 0.95),
        escapeReadyAccent: Primitive.hex(0x8D490A),
        escapeReadySoft: Primitive.hex(0xFDF1DF, alpha: 0.96),
        escapeStampFill: Primitive.hex(0xDDD0C0),
        escapeStampText: Primitive.hex(0x44352C),
        emptyStampBorder: Primitive.hex(0xD1C1AE),
        danger: Primitive.hex(0xB32626),
        dangerForeground: Primitive.hex(0xFFFFFF),

        mascotGold: Primitive.hex(0xE8B64C),
        mascotGoldShadow: Primitive.hex(0xB38322),
        mascotShackle: Primitive.hex(0x8E837B),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0xA63D1A),
        primaryButtonForeground: Primitive.hex(0xFFFFFF),
        primaryButtonRadius: 28,
        primaryButtonMinHeight: 56,
        secondaryButtonMinHeight: 50,
        cardRadius: 24,
        cardPadding: 20,
        cardBorderWidth: 1,
        stampRadius: 13,
        minTouchTarget: 44
    )

    /// Pro Dark Theme: Warm Obsidian Charcoal & Brushed Brass.
    static let charcoal = AppTheme(
        id: .charcoal,
        preferredColorScheme: .dark,
        swatchTop: Primitive.hex(0x141210),
        swatchBottom: Primitive.hex(0x1D1A17),
        swatchDarkTop: Primitive.hex(0x141210),
        swatchDarkBottom: Primitive.hex(0x1D1A17),
        swatchButton: Primitive.hex(0xE8B64C),

        lockBackgroundTop: Primitive.hex(0x141210),
        lockBackgroundBottom: Primitive.hex(0x1D1A17),
        lockSurface: Primitive.hex(0x2C2823, alpha: 0.96),
        lockSurfaceOpaque: Primitive.hex(0x2C2823),
        lockSurfaceBorder: Primitive.hex(0xF5EDE0, alpha: 0.15),
        lockInk: Primitive.hex(0xF6F2EA),
        lockSecondaryText: Primitive.hex(0xBDB5A8),
        lockMutedText: Primitive.hex(0x9E9689),
        lockRingTrack: Primitive.hex(0xF5EDE0, alpha: 0.15),
        lockRingFill: Primitive.hex(0xE8B64C),

        accent: Primitive.hex(0xE8B64C),
        accentText: Primitive.hex(0xF7D788),
        accentForeground: Primitive.hex(0x191715),
        accentSoft: Primitive.hex(0xE8B64C, alpha: 0.16),
        success: Primitive.hex(0xE8B64C),
        successSoft: Primitive.hex(0xE8B64C, alpha: 0.16),
        warning: Primitive.hex(0xF29052),
        warningForeground: Primitive.hex(0x1C120A),
        warningSoft: Primitive.hex(0xF29052, alpha: 0.18),
        escapeReadyAccent: Primitive.hex(0xF5A46C),
        escapeReadySoft: Primitive.hex(0xE6783A, alpha: 0.24),
        escapeStampFill: Primitive.hex(0x433D36),
        escapeStampText: Primitive.hex(0xEFE9DF),
        emptyStampBorder: Primitive.hex(0xF5EDE0, alpha: 0.18),
        danger: Primitive.hex(0xF07872),
        dangerForeground: Primitive.hex(0x1A0B0B),

        mascotGold: Primitive.hex(0xE8B64C),
        mascotGoldShadow: Primitive.hex(0xB38322),
        mascotShackle: Primitive.hex(0xA6ABB3),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0xE8B64C),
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

    /// Pro Dark Theme: Schoolhouse Slate Green & Chalk Mint.
    static let chalkboard = AppTheme(
        id: .chalkboard,
        preferredColorScheme: .dark,
        swatchTop: Primitive.hex(0x0E201A),
        swatchBottom: Primitive.hex(0x152D25),
        swatchDarkTop: Primitive.hex(0x0E201A),
        swatchDarkBottom: Primitive.hex(0x152D25),
        swatchButton: Primitive.hex(0x6CC99E),

        lockBackgroundTop: Primitive.hex(0x0E201A),
        lockBackgroundBottom: Primitive.hex(0x152D25),
        lockSurface: Primitive.hex(0x214237, alpha: 0.96),
        lockSurfaceOpaque: Primitive.hex(0x214237),
        lockSurfaceBorder: Primitive.hex(0xE8F0EB, alpha: 0.15),
        lockInk: Primitive.hex(0xF4F5EE),
        lockSecondaryText: Primitive.hex(0xB2CBC0),
        lockMutedText: Primitive.hex(0x95B3A6),
        lockRingTrack: Primitive.hex(0xE8F0EB, alpha: 0.16),
        lockRingFill: Primitive.hex(0x6CC99E),

        accent: Primitive.hex(0x6CC99E),
        accentText: Primitive.hex(0xBCEFD6),
        accentForeground: Primitive.hex(0x0C1D16),
        accentSoft: Primitive.hex(0x6CC99E, alpha: 0.16),
        success: Primitive.hex(0x6CC99E),
        successSoft: Primitive.hex(0x6CC99E, alpha: 0.16),
        warning: Primitive.hex(0xF0C65E),
        warningForeground: Primitive.hex(0x1C1408),
        warningSoft: Primitive.hex(0xF0C65E, alpha: 0.18),
        escapeReadyAccent: Primitive.hex(0xF5B574),
        escapeReadySoft: Primitive.hex(0xE6863E, alpha: 0.24),
        escapeStampFill: Primitive.hex(0x305548),
        escapeStampText: Primitive.hex(0xE8F1EC),
        emptyStampBorder: Primitive.hex(0xE8F0EB, alpha: 0.19),
        danger: Primitive.hex(0xF28B82),
        dangerForeground: Primitive.hex(0x1A0B0B),

        mascotGold: Primitive.hex(0xE8B64C),
        mascotGoldShadow: Primitive.hex(0xB38322),
        mascotShackle: Primitive.hex(0x9FB0AC),
        mascotMouth: Primitive.hex(0x4D2615),

        primaryButtonBackground: Primitive.hex(0x6CC99E),
        primaryButtonForeground: Primitive.hex(0x0C1D16),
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
