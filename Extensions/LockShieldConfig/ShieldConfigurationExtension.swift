import Foundation
import LockCore
import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Lightweight `ShieldConfigurationDataSource` (`com.pork.lockapp.shield-config`).
/// Strictly avoids SwiftUI to stay well beneath Apple's ~5-6MB shield extension memory limit,
/// while syncing its palette with the active 4-theme selection stored in the App Group.
final class ShieldConfigurationExtension: ShieldConfigurationDataSource {
    private static let appGroupID = "group.com.pork.lockapp"

    private struct ShieldPalette {
        let blurStyle: UIBlurEffect.Style
        let background: UIColor
        let ink: UIColor
        let secondaryInk: UIColor
        let primaryButtonBackground: UIColor
        let primaryButtonForeground: UIColor

        static func resolve(themeID: String) -> ShieldPalette {
            switch themeID {
            case "dawnNavy":
                return ShieldPalette(
                    blurStyle: .systemMaterialDark,
                    background: uiColor(0x12182B, alpha: 0.96),
                    ink: uiColor(0xF4F6FB),
                    secondaryInk: uiColor(0xA9B6D1),
                    primaryButtonBackground: uiColor(0xF8FAFC),
                    primaryButtonForeground: uiColor(0x12182B)
                )
            case "charcoal":
                return ShieldPalette(
                    blurStyle: .systemMaterialDark,
                    background: uiColor(0x1B1917, alpha: 0.96),
                    ink: uiColor(0xF7F4EE),
                    secondaryInk: uiColor(0xBEB7AC),
                    primaryButtonBackground: uiColor(0xEBB94D),
                    primaryButtonForeground: uiColor(0x1B1917)
                )
            case "chalkboard":
                return ShieldPalette(
                    blurStyle: .systemMaterialDark,
                    background: uiColor(0x132A22, alpha: 0.96),
                    ink: uiColor(0xF4F7F2),
                    secondaryInk: uiColor(0xB0CBBF),
                    primaryButtonBackground: uiColor(0xFBF7EE),
                    primaryButtonForeground: uiColor(0x132A22)
                )
            default: // "coolLight" (System Color: follows Light / Dark Mode)
                return ShieldPalette(
                    blurStyle: .systemMaterial,
                    background: dynamicColor(light: 0xE6EBF1, lightAlpha: 0.96, dark: 0x161B24, darkAlpha: 0.96),
                    ink: dynamicColor(light: 0x181C24, dark: 0xF1F5F9),
                    secondaryInk: dynamicColor(light: 0x525C6E, dark: 0xA3B0C4),
                    primaryButtonBackground: dynamicColor(light: 0x181C24, dark: 0xF1F5F9),
                    primaryButtonForeground: dynamicColor(light: 0xFFFFFF, dark: 0x11151C)
                )
            }
        }

        private static func uiColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> UIColor {
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            return UIColor(red: r, green: g, blue: b, alpha: alpha)
        }

        private static func dynamicColor(
            light: UInt32,
            lightAlpha: CGFloat = 1.0,
            dark: UInt32,
            darkAlpha: CGFloat = 1.0
        ) -> UIColor {
            UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? uiColor(dark, alpha: darkAlpha)
                    : uiColor(light, alpha: lightAlpha)
            }
        }
    }

    override func configuration(shielding application: Application) -> ShieldConfiguration {
        makeShieldConfiguration()
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        makeShieldConfiguration()
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        makeShieldConfiguration()
    }

    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        makeShieldConfiguration()
    }

    private func makeShieldConfiguration() -> ShieldConfiguration {
        let model = loadPresentation()
        let palette = ShieldPalette.resolve(themeID: loadSelectedThemeID())
        let icon = UIImage(named: "ShieldPadlock", in: Bundle(for: Self.self), compatibleWith: nil)
            ?? UIImage(systemName: "lock.fill")

        return ShieldConfiguration(
            backgroundBlurStyle: palette.blurStyle,
            backgroundColor: palette.background,
            icon: icon,
            title: ShieldConfiguration.Label(text: model.title, color: palette.ink),
            subtitle: ShieldConfiguration.Label(text: model.subtitle, color: palette.secondaryInk),
            primaryButtonLabel: ShieldConfiguration.Label(
                text: model.primaryButtonLabel,
                color: palette.primaryButtonForeground
            ),
            primaryButtonBackgroundColor: palette.primaryButtonBackground,
            secondaryButtonLabel: ShieldConfiguration.Label(
                text: model.secondaryButtonLabel,
                color: palette.secondaryInk
            )
        )
    }

    private func loadSelectedThemeID() -> String {
        let defaults = UserDefaults(suiteName: Self.appGroupID)
        return defaults?.string(forKey: "selectedThemeID")
            ?? defaults?.string(forKey: "onboarding.themeID")
            ?? "coolLight"
    }

    private func loadPresentation() -> ShieldPresentationModel {
        let fallback = ShieldPresentationModel(
            title: "ProveLock でロック中",
            subtitle: "設定したTo-Doを証明するとロックが解除されます。",
            primaryButtonLabel: "ProveLock を開く",
            secondaryButtonLabel: "閉じる",
            primaryAction: .openHome
        )
        guard let groupRoot = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Self.appGroupID
        ) else {
            return fallback
        }
        let dir = groupRoot.appendingPathComponent("LockApp", isDirectory: true)
        let store = FileRecordStore(directory: dir)
        let now = Date()
        let cal = Calendar.autoupdatingCurrent
        let day = DayKey(now, calendar: cal)

        guard let config = try? store.loadTodoConfig(),
              let record = (try? store.loadTodoDayRecord(for: day)) ?? .some(TodoDayRecord(day: day)) else {
            return fallback
        }
        let engine = TodoLockEngine(config: config, calendar: cal)
        return engine.shieldPresentation(record: record, now: now) ?? fallback
    }
}
