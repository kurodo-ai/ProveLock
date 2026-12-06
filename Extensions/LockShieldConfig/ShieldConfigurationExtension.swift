import Foundation
import LockCore
import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Lightweight `ShieldConfigurationDataSource` (`com.pork.lockapp.shield-config`).
/// Pure UIKit + CoreGraphics (zero SwiftUI) to stay comfortably beneath Apple's ~5-6MB extension
/// memory ceiling, while rendering ProveLock's "Locked In Stationery" palette and state-aware
/// eyeless brass padlock medallion across all 4 themes and Light/Dark Mode.
final class ShieldConfigurationExtension: ShieldConfigurationDataSource {
    private static let appGroupID = AppGroupConfig.identifier

    private struct EmblemColors {
        let surface: UIColor
        let border: UIColor
        let ringTrack: UIColor
        let accent: UIColor
        let warning: UIColor
        let shackle: UIColor
        let brassTop: UIColor
        let brassBottom: UIColor
        let brassBand: UIColor
        let mouth: UIColor
    }

    private struct ShieldPalette {
        let isDynamic: Bool
        let blurStyle: UIBlurEffect.Style
        let background: UIColor
        let ink: UIColor
        let secondaryInk: UIColor
        let primaryButtonBackground: UIColor
        let primaryButtonForeground: UIColor
        let emblemLight: EmblemColors
        let emblemDark: EmblemColors

        static func resolve(themeID: String) -> ShieldPalette {
            let brassTop = uiColor(0xF2C65E)
            let brassBottom = uiColor(0xE8B64C)
            let brassBand = uiColor(0xB38322)
            let mouth = uiColor(0x4D2615)

            switch themeID {
            case "sagePaper":
                let emblem = EmblemColors(
                    surface: uiColor(0xFFFFFF, alpha: 0.95),
                    border: uiColor(0x17241D, alpha: 0.10),
                    ringTrack: uiColor(0x17241D, alpha: 0.10),
                    accent: uiColor(0x1E6044),
                    warning: uiColor(0x9F4D12),
                    shackle: uiColor(0x7F8D86),
                    brassTop: brassTop,
                    brassBottom: brassBottom,
                    brassBand: brassBand,
                    mouth: mouth
                )
                return ShieldPalette(
                    isDynamic: false,
                    blurStyle: .systemMaterialLight,
                    background: uiColor(0xECF2EC, alpha: 0.95),
                    ink: uiColor(0x17241D),
                    secondaryInk: uiColor(0x485B50),
                    primaryButtonBackground: uiColor(0x17241D),
                    primaryButtonForeground: uiColor(0xF7FAF7),
                    emblemLight: emblem,
                    emblemDark: emblem
                )

            case "warmLinen":
                let emblem = EmblemColors(
                    surface: uiColor(0xFFFDF9, alpha: 0.96),
                    border: uiColor(0x241B16, alpha: 0.10),
                    ringTrack: uiColor(0x241B16, alpha: 0.10),
                    accent: uiColor(0xA84320),
                    warning: uiColor(0x9A530E),
                    shackle: uiColor(0x8E837B),
                    brassTop: brassTop,
                    brassBottom: brassBottom,
                    brassBand: brassBand,
                    mouth: mouth
                )
                return ShieldPalette(
                    isDynamic: false,
                    blurStyle: .systemMaterialLight,
                    background: uiColor(0xF6EFE6, alpha: 0.95),
                    ink: uiColor(0x241B16),
                    secondaryInk: uiColor(0x5E4E45),
                    primaryButtonBackground: uiColor(0x241B16),
                    primaryButtonForeground: uiColor(0xFCF8F3),
                    emblemLight: emblem,
                    emblemDark: emblem
                )

            case "charcoal":
                let emblem = EmblemColors(
                    surface: uiColor(0x2D2924),
                    border: uiColor(0xF5EDE0, alpha: 0.13),
                    ringTrack: uiColor(0xF5EDE0, alpha: 0.14),
                    accent: uiColor(0xE8B64C),
                    warning: uiColor(0xF29052),
                    shackle: uiColor(0xA6ABB3),
                    brassTop: brassTop,
                    brassBottom: brassBottom,
                    brassBand: brassBand,
                    mouth: mouth
                )
                return ShieldPalette(
                    isDynamic: false,
                    blurStyle: .systemMaterialDark,
                    background: uiColor(0x191715, alpha: 0.94),
                    ink: uiColor(0xF6F2EA),
                    secondaryInk: uiColor(0xB8B0A4),
                    primaryButtonBackground: uiColor(0xF5EFE4),
                    primaryButtonForeground: uiColor(0x191715),
                    emblemLight: emblem,
                    emblemDark: emblem
                )

            case "chalkboard":
                let emblem = EmblemColors(
                    surface: uiColor(0x214036),
                    border: uiColor(0xE8F0EB, alpha: 0.14),
                    ringTrack: uiColor(0xE8F0EB, alpha: 0.15),
                    accent: uiColor(0x6CC99E),
                    warning: uiColor(0xF0C65E),
                    shackle: uiColor(0x9FB0AC),
                    brassTop: brassTop,
                    brassBottom: brassBottom,
                    brassBand: brassBand,
                    mouth: mouth
                )
                return ShieldPalette(
                    isDynamic: false,
                    blurStyle: .systemMaterialDark,
                    background: uiColor(0x12261F, alpha: 0.94),
                    ink: uiColor(0xF4F5EE),
                    secondaryInk: uiColor(0xAEC7BC),
                    primaryButtonBackground: uiColor(0xF6F1E5),
                    primaryButtonForeground: uiColor(0x12261F),
                    emblemLight: emblem,
                    emblemDark: emblem
                )

            default: // "coolLight" & legacy "dawnNavy" (Warm Paper Light / Dawn Navy Dark)
                let lightEmblem = EmblemColors(
                    surface: uiColor(0xFFFFFF, alpha: 0.95),
                    border: uiColor(0x1B1A17, alpha: 0.10),
                    ringTrack: uiColor(0x1B1A17, alpha: 0.10),
                    accent: uiColor(0x264488),
                    warning: uiColor(0xA64B12),
                    shackle: uiColor(0x868B94),
                    brassTop: brassTop,
                    brassBottom: brassBottom,
                    brassBand: brassBand,
                    mouth: mouth
                )
                let darkEmblem = EmblemColors(
                    surface: uiColor(0x202D4B),
                    border: uiColor(0xC7D8FF, alpha: 0.14),
                    ringTrack: uiColor(0xC7D8FF, alpha: 0.14),
                    accent: uiColor(0x7AB0FF),
                    warning: uiColor(0xF5B951),
                    shackle: uiColor(0x9BA9C0),
                    brassTop: brassTop,
                    brassBottom: brassBottom,
                    brassBand: brassBand,
                    mouth: mouth
                )
                return ShieldPalette(
                    isDynamic: true,
                    blurStyle: .systemMaterial,
                    background: dynamicColor(light: 0xF3F0E8, lightAlpha: 0.94, dark: 0x0F172A, darkAlpha: 0.94),
                    ink: dynamicColor(light: 0x1B1A17, dark: 0xF3F6FC),
                    secondaryInk: dynamicColor(light: 0x524F48, dark: 0xA8B7D4),
                    primaryButtonBackground: dynamicColor(light: 0x1B1A17, dark: 0xF3F6FC),
                    primaryButtonForeground: dynamicColor(light: 0xFAF8F3, dark: 0x0F172A),
                    emblemLight: lightEmblem,
                    emblemDark: darkEmblem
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
        makeShieldConfiguration(blockedTargetName: application.localizedDisplayName)
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        makeShieldConfiguration(
            blockedTargetName: application.localizedDisplayName ?? category.localizedDisplayName
        )
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        makeShieldConfiguration(blockedTargetName: webDomain.domain)
    }

    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        makeShieldConfiguration(
            blockedTargetName: webDomain.domain ?? category.localizedDisplayName
        )
    }

    private func makeShieldConfiguration(blockedTargetName: String?) -> ShieldConfiguration {
        let model = loadPresentation(blockedTargetName: blockedTargetName)
        let palette = ShieldPalette.resolve(themeID: loadSelectedThemeID())
        let icon = renderEmblem(for: model, palette: palette)
            ?? UIImage(named: "ShieldPadlock", in: Bundle(for: Self.self), compatibleWith: nil)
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

    // MARK: - Pure CoreGraphics "Locked In Stationery" Padlock Medallion (~300KB peak)

    private func renderEmblem(for model: ShieldPresentationModel, palette: ShieldPalette) -> UIImage? {
        if palette.isDynamic {
            let asset = UIImageAsset()
            let lightImage = drawEmblem(kind: model.visualKind, progress: model.progress, colors: palette.emblemLight)
            let darkImage = drawEmblem(kind: model.visualKind, progress: model.progress, colors: palette.emblemDark)
            asset.register(lightImage, with: UITraitCollection(userInterfaceStyle: .light))
            asset.register(darkImage, with: UITraitCollection(userInterfaceStyle: .dark))
            return asset.image(with: UITraitCollection.current)
        }
        return drawEmblem(kind: model.visualKind, progress: model.progress, colors: palette.emblemDark)
    }

    private func drawEmblem(
        kind: ShieldVisualKind,
        progress: Double?,
        colors: EmblemColors
    ) -> UIImage {
        let canvasSize: CGFloat = 96
        let format = UIGraphicsImageRendererFormat()
        let displayScale = UITraitCollection.current.displayScale
        format.scale = displayScale > 0 ? min(displayScale, 3.0) : 3.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: CGSize(width: canvasSize, height: canvasSize), format: format).image { rendererCtx in
            let ctx = rendererCtx.cgContext
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let center = CGPoint(x: canvasSize * 0.5, y: canvasSize * 0.5)
            let plateRadius: CGFloat = 43.0
            let plateRect = CGRect(
                x: center.x - plateRadius,
                y: center.y - plateRadius,
                width: plateRadius * 2,
                height: plateRadius * 2
            )

            // 1. Flat tonal stationery medallion (zero drop shadow)
            ctx.setFillColor(colors.surface.cgColor)
            ctx.fillEllipse(in: plateRect)

            // 2. Crisp 1pt hairline border
            ctx.setStrokeColor(colors.border.cgColor)
            ctx.setLineWidth(1.0)
            ctx.strokeEllipse(in: plateRect.insetBy(dx: 0.5, dy: 0.5))

            // 3. Perimeter progress dial (when active timer, 3-min escape, plain block, or daily progress exists)
            let ringRadius: CGFloat = plateRadius - 3.0
            let clampedProgress = progress.map { min(1.0, max(0.0, $0)) }
            let showDial = (clampedProgress ?? 0) > 0.001 || kind == .timerRunning || kind == .escapeWaiting || kind == .plainTimeBlock

            if showDial {
                let ringWidth: CGFloat = 3.2
                ctx.saveGState()
                ctx.setStrokeColor(colors.ringTrack.cgColor)
                ctx.setLineWidth(ringWidth)
                ctx.addArc(center: center, radius: ringRadius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
                ctx.strokePath()

                let frac = clampedProgress ?? 0
                if frac > 0.005 {
                    let ringColor = (kind == .escapeWaiting) ? colors.warning : colors.accent
                    let startAngle = -CGFloat.pi * 0.5
                    let endAngle = startAngle + CGFloat.pi * 2 * CGFloat(frac)
                    ctx.setStrokeColor(ringColor.cgColor)
                    ctx.setLineWidth(ringWidth)
                    ctx.setLineCap(.round)
                    ctx.addArc(center: center, radius: ringRadius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
                    ctx.strokePath()
                }
                ctx.restoreGState()
            }

            // 4. ProveLock Eyeless Machined Brass Padlock (exact PadlockMascotView 1000x1000 proportions)
            let mascotSize: CGFloat = 62.0
            let s = mascotSize / 1000.0
            let ox = center.x - mascotSize * 0.5
            let oy = center.y - mascotSize * 0.5 + 0.5

            // 4a. Steel shackle
            ctx.saveGState()
            let shacklePath = CGMutablePath()
            shacklePath.move(to: CGPoint(x: ox + 335 * s, y: oy + 415 * s))
            shacklePath.addLine(to: CGPoint(x: ox + 335 * s, y: oy + 315 * s))
            shacklePath.addArc(
                center: CGPoint(x: ox + 500 * s, y: oy + 315 * s),
                radius: 165 * s,
                startAngle: .pi,
                endAngle: 0,
                clockwise: false
            )
            shacklePath.addLine(to: CGPoint(x: ox + 665 * s, y: oy + 415 * s))
            ctx.addPath(shacklePath)
            ctx.setStrokeColor(colors.shackle.cgColor)
            ctx.setLineWidth(80 * s)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.strokePath()
            ctx.restoreGState()

            // 4b. Brass padlock body (620x470 continuous rounded rect, offset +120 in 1000-unit space -> y = 385..855)
            let bodyRect = CGRect(
                x: ox + 190 * s,
                y: oy + 385 * s,
                width: 620 * s,
                height: 470 * s
            )
            let bodyCornerRadius = 88 * s
            let bodyPath = UIBezierPath(roundedRect: bodyRect, cornerRadius: bodyCornerRadius).cgPath

            ctx.saveGState()
            ctx.addPath(bodyPath)
            ctx.clip()

            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [colors.brassTop.cgColor, colors.brassBottom.cgColor] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: bodyRect.midX, y: bodyRect.minY),
                    end: CGPoint(x: bodyRect.midX, y: bodyRect.maxY),
                    options: []
                )
            } else {
                ctx.setFillColor(colors.brassBottom.cgColor)
                ctx.fill(bodyRect)
            }

            // Lower machined shadow band (78 units tall)
            let bandHeight = 78 * s
            let bandRect = CGRect(
                x: bodyRect.minX,
                y: bodyRect.maxY - bandHeight,
                width: bodyRect.width,
                height: bandHeight
            )
            ctx.setFillColor(colors.brassBand.cgColor)
            ctx.fill(bandRect)
            ctx.restoreGState()

            // Subtle machined top-edge sheen hairline
            ctx.saveGState()
            ctx.addPath(UIBezierPath(roundedRect: bodyRect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: max(0, bodyCornerRadius - 0.5)).cgPath)
            ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.24).cgColor)
            ctx.setLineWidth(1.0)
            ctx.strokePath()
            ctx.restoreGState()

            // 4c. State-expressive mouth matching PadlockMascotView
            ctx.saveGState()
            let mouthPath = CGMutablePath()
            let mouthWidth: CGFloat
            switch kind {
            case .escapeWaiting:
                // Grumpy frown (PadlockMascotView.escapeWaiting)
                mouthPath.move(to: CGPoint(x: ox + 414 * s, y: oy + 596 * s))
                mouthPath.addQuadCurve(
                    to: CGPoint(x: ox + 586 * s, y: oy + 606 * s),
                    control: CGPoint(x: ox + 500 * s, y: oy + 544 * s)
                )
                mouthWidth = 30 * s
            case .timerRunning:
                // Focused short straight line (PadlockMascotView.timerRunning)
                mouthPath.move(to: CGPoint(x: ox + 458 * s, y: oy + 580 * s))
                mouthPath.addLine(to: CGPoint(x: ox + 542 * s, y: oy + 580 * s))
                mouthWidth = 28 * s
            case .plainTimeBlock:
                // Calm steady line
                mouthPath.move(to: CGPoint(x: ox + 444 * s, y: oy + 580 * s))
                mouthPath.addLine(to: CGPoint(x: ox + 556 * s, y: oy + 580 * s))
                mouthWidth = 28 * s
            case .photoProof, .timerIdle, .genericLocked:
                // Confident locked smirk (PadlockMascotView.locked)
                mouthPath.move(to: CGPoint(x: ox + 428 * s, y: oy + 584 * s))
                mouthPath.addQuadCurve(
                    to: CGPoint(x: ox + 574 * s, y: oy + 568 * s),
                    control: CGPoint(x: ox + 524 * s, y: oy + 590 * s)
                )
                mouthWidth = 28 * s
            }
            ctx.addPath(mouthPath)
            ctx.setStrokeColor(colors.mouth.cgColor)
            ctx.setLineWidth(mouthWidth)
            ctx.setLineCap(.round)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    private func loadSelectedThemeID() -> String {
        let defaults = UserDefaults(suiteName: Self.appGroupID)
        return defaults?.string(forKey: "selectedThemeID")
            ?? defaults?.string(forKey: "onboarding.themeID")
            ?? "coolLight"
    }

    private func loadPresentation(blockedTargetName: String?) -> ShieldPresentationModel {
        let fallback = ShieldPresentationModel(
            title: "ProveLock でロック中",
            subtitle: "設定したTo-Doを証明するとロックが解除されます。",
            primaryButtonLabel: "ProveLock を開く",
            secondaryButtonLabel: "閉じる",
            primaryAction: .openHome,
            visualKind: .genericLocked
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

        guard let rawConfig = try? store.loadTodoConfig(),
              let record = (try? store.loadTodoDayRecord(for: day)) ?? .some(TodoDayRecord(day: day)) else {
            return fallback
        }
        let config = rawConfig.pruningExpiredOneOffs(before: day)
        let engine = TodoLockEngine(config: config, calendar: cal)
        return engine.shieldPresentation(
            record: record,
            now: now,
            blockedTargetName: blockedTargetName
        ) ?? fallback
    }
}
