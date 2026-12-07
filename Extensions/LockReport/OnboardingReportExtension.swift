import DeviceActivity
import ExtensionKit
import LockCore
import SwiftUI
import UIKit

extension DeviceActivityReport.Context {
    static let onboardingGap = Self(OnboardingReportContextID.gap)
    static let onboardingHourly = Self(OnboardingReportContextID.hourly)
    static let onboardingLife = Self(OnboardingReportContextID.life)
    static let onboardingReplacement = Self(OnboardingReportContextID.replacement)
}

@main
struct LockReportExtension: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        OnboardingGapReportScene { snapshot in
            ReportGapView(snapshot: snapshot)
        }
        OnboardingHourlyReportScene { snapshot in
            ReportHourlyView(snapshot: snapshot)
        }
        OnboardingLifeReportScene { snapshot in
            ReportLifeView(snapshot: snapshot)
        }
        OnboardingReplacementReportScene { snapshot in
            ReportReplacementView(snapshot: snapshot)
        }
    }
}

// MARK: - Shared Context & Theme Palette (Matches LockApp's 4 Themes)

private struct ReportUserContext: Sendable {
    static let appGroupID = AppGroupConfig.identifier

    let name: String
    let age: Int
    let estimatedDailyHours: Double
    let themeID: String

    static func load() -> ReportUserContext {
        let defaults = UserDefaults(suiteName: appGroupID)
        let name = defaults?.string(forKey: "onboarding.name") ?? "キミ"
        let rawAge = defaults?.integer(forKey: "onboarding.age") ?? 0
        let age = rawAge > 0 ? rawAge : 18
        let rawEst = defaults?.double(forKey: "onboarding.estimatedDailyHours") ?? 0
        let est = rawEst > 0 ? rawEst : 3.5
        let themeID = defaults?.string(forKey: "onboarding.themeID") ?? "coolLight"
        return ReportUserContext(name: name, age: age, estimatedDailyHours: est, themeID: themeID)
    }

    var profile: OnboardingProfile {
        OnboardingProfile(
            name: name,
            age: age,
            estimatedDailyHours: estimatedDailyHours,
            completedAt: Date()
        )
    }
}

private struct ReportPalette {
    let surface: Color
    let surfaceBorder: Color
    let ink: Color
    let secondaryText: Color
    let mutedText: Color
    let ringTrack: Color
    let accent: Color
    let accentText: Color
    let success: Color
    let successSoft: Color
    let warning: Color
    let warningSoft: Color
    let accentSoft: Color
    let mascotGold: Color

    private static func hex(_ value: UInt32, alpha: Double = 1.0) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0,
            opacity: alpha
        )
    }

    private static func dynamic(light: UInt32, lightAlpha: CGFloat = 1, dark: UInt32, darkAlpha: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { traits in
            let v = traits.userInterfaceStyle == .dark ? dark : light
            let a = traits.userInterfaceStyle == .dark ? darkAlpha : lightAlpha
            return UIColor(
                red: CGFloat((v >> 16) & 0xFF) / 255.0,
                green: CGFloat((v >> 8) & 0xFF) / 255.0,
                blue: CGFloat(v & 0xFF) / 255.0,
                alpha: a
            )
        })
    }

    static func resolve(_ id: String) -> ReportPalette {
        switch id {
        case "sagePaper":
            return ReportPalette(
                surface: hex(0xFFFFFF, alpha: 0.98),
                surfaceBorder: hex(0x0F1A14, alpha: 0.07),
                ink: hex(0x0F1A14),
                secondaryText: hex(0x46584D),
                mutedText: hex(0x5E7065),
                ringTrack: hex(0x0F1A14, alpha: 0.08),
                accent: hex(0x144532),
                accentText: hex(0x144532),
                success: hex(0x144532),
                successSoft: hex(0x144532, alpha: 0.08),
                warning: hex(0xA8500E),
                warningSoft: hex(0xFEF4E7, alpha: 0.96),
                accentSoft: hex(0x144532, alpha: 0.08),
                mascotGold: hex(0xEAB543)
            )
        case "warmLinen":
            return ReportPalette(
                surface: hex(0xFFFDFB, alpha: 0.98),
                surfaceBorder: hex(0x1D1612, alpha: 0.07),
                ink: hex(0x1D1612),
                secondaryText: hex(0x5B4D45),
                mutedText: hex(0x73635A),
                ringTrack: hex(0x1D1612, alpha: 0.08),
                accent: hex(0xA83A1C),
                accentText: hex(0x913016),
                success: hex(0xA83A1C),
                successSoft: hex(0xA83A1C, alpha: 0.09),
                warning: hex(0xA44F0C),
                warningSoft: hex(0xFEF3E4, alpha: 0.96),
                accentSoft: hex(0xA83A1C, alpha: 0.09),
                mascotGold: hex(0xEAB543)
            )
        case "charcoal":
            return ReportPalette(
                surface: hex(0x1C1C20, alpha: 0.98),
                surfaceBorder: hex(0xFFFFFF, alpha: 0.09),
                ink: hex(0xF5F5F7),
                secondaryText: hex(0xA4A4AE),
                mutedText: hex(0x888892),
                ringTrack: hex(0xFFFFFF, alpha: 0.11),
                accent: hex(0xE6B347),
                accentText: hex(0xF5D27F),
                success: hex(0xE6B347),
                successSoft: hex(0xE6B347, alpha: 0.14),
                warning: hex(0xF2994A),
                warningSoft: hex(0xF2994A, alpha: 0.16),
                accentSoft: hex(0xE6B347, alpha: 0.14),
                mascotGold: hex(0xEAB543)
            )
        case "chalkboard":
            return ReportPalette(
                surface: hex(0x172923, alpha: 0.98),
                surfaceBorder: hex(0xE8F5EE, alpha: 0.10),
                ink: hex(0xF2F6F3),
                secondaryText: hex(0x9FB9AE),
                mutedText: hex(0x839F93),
                ringTrack: hex(0xE8F5EE, alpha: 0.12),
                accent: hex(0x5ED19B),
                accentText: hex(0x9CE6C2),
                success: hex(0x5ED19B),
                successSoft: hex(0x5ED19B, alpha: 0.14),
                warning: hex(0xF0C056),
                warningSoft: hex(0xF0C056, alpha: 0.16),
                accentSoft: hex(0x5ED19B, alpha: 0.14),
                mascotGold: hex(0xEAB543)
            )
        default: // coolLight & legacy dawnNavy (Crisp Alabaster Light / Midnight Ink Dark)
            return ReportPalette(
                surface: dynamic(light: 0xFFFFFF, lightAlpha: 0.98, dark: 0x181F2E, darkAlpha: 0.98),
                surfaceBorder: dynamic(light: 0x101217, lightAlpha: 0.07, dark: 0xDCE6FF, darkAlpha: 0.10),
                ink: dynamic(light: 0x101217, dark: 0xF5F7FA),
                secondaryText: dynamic(light: 0x525660, dark: 0x9CA6BA),
                mutedText: dynamic(light: 0x6A6F7A, dark: 0x7F8A9E),
                ringTrack: dynamic(light: 0x101217, lightAlpha: 0.08, dark: 0xDCE6FF, darkAlpha: 0.12),
                accent: dynamic(light: 0x13294B, dark: 0x74AEFF),
                accentText: dynamic(light: 0x153363, dark: 0xA8CEFF),
                success: dynamic(light: 0x13294B, dark: 0x74AEFF),
                successSoft: dynamic(light: 0x13294B, lightAlpha: 0.08, dark: 0x74AEFF, darkAlpha: 0.14),
                warning: dynamic(light: 0xB0520B, dark: 0xF5B041),
                warningSoft: dynamic(light: 0xFEF4E8, lightAlpha: 0.96, dark: 0xF5B041, darkAlpha: 0.16),
                accentSoft: dynamic(light: 0x13294B, lightAlpha: 0.08, dark: 0x74AEFF, darkAlpha: 0.14),
                mascotGold: hex(0xEAB543)
            )
        }
    }
}

// MARK: - Aggregation Helpers

private struct DailyReportSnapshot: Sendable {
    let diagnosis: OnboardingDiagnosis?
    let sampleDays: Int
    let themeID: String

    var isEmpty: Bool { diagnosis == nil }
}

private struct HourlyReportSnapshot: Sendable {
    let hourlyBuckets: [HourlyScreenTimeBucket]
    let sampleDays: Int
    let isEmpty: Bool
    let themeID: String

    var peakHour: Int {
        hourlyBuckets.max(by: { $0.minutes < $1.minutes })?.hour ?? 22
    }

    var peakMinutes: Int {
        Int((hourlyBuckets.max(by: { $0.minutes < $1.minutes })?.minutes ?? 30).rounded())
    }
}

private enum ReportAggregator {
    static func aggregateDaily(
        from data: DeviceActivityResults<DeviceActivityData>
    ) async -> DailyReportSnapshot {
        let ctx = ReportUserContext.load()
        let cal = Calendar.autoupdatingCurrent
        var perDaySeconds: [Date: TimeInterval] = [:]

        for await item in data {
            for await segment in item.activitySegments {
                let dayStart = cal.startOfDay(for: segment.dateInterval.start)
                perDaySeconds[dayStart, default: 0] += segment.totalActivityDuration
            }
        }

        let activeDays = perDaySeconds.values.filter { $0 >= 60 }
        if !activeDays.isEmpty {
            let avgHours = (activeDays.reduce(0, +) / Double(activeDays.count)) / 3600.0
            let clamped = min(20.0, max(0.1, (avgHours * 10.0).rounded() / 10.0))
            let diag = OnboardingDiagnosis(
                profile: ctx.profile,
                actualDailyHours: clamped,
                hourlyBuckets: [],
                isPreviewData: false
            )
            return DailyReportSnapshot(diagnosis: diag, sampleDays: activeDays.count, themeID: ctx.themeID)
        }

        // Never flash fabricated preview numbers during iOS's initial empty/warming report pass.
        return DailyReportSnapshot(diagnosis: nil, sampleDays: 0, themeID: ctx.themeID)
    }

    static func aggregateHourly(
        from data: DeviceActivityResults<DeviceActivityData>
    ) async -> HourlyReportSnapshot {
        let ctx = ReportUserContext.load()
        let cal = Calendar.autoupdatingCurrent
        var hourSeconds = Array(repeating: TimeInterval(0), count: 24)
        var activeDays = Set<Date>()

        for await item in data {
            for await segment in item.activitySegments {
                let dur = segment.totalActivityDuration
                guard dur > 0 else { continue }
                let hour = cal.component(.hour, from: segment.dateInterval.start)
                if (0..<24).contains(hour) {
                    hourSeconds[hour] += dur
                }
                activeDays.insert(cal.startOfDay(for: segment.dateInterval.start))
            }
        }

        if !activeDays.isEmpty {
            let divisor = Double(activeDays.count)
            let buckets = (0..<24).map { hour in
                let avgMin = min(60.0, (hourSeconds[hour] / divisor) / 60.0)
                return HourlyScreenTimeBucket(hour: hour, minutes: avgMin)
            }
            return HourlyReportSnapshot(
                hourlyBuckets: buckets,
                sampleDays: activeDays.count,
                isEmpty: false,
                themeID: ctx.themeID
            )
        }

        return HourlyReportSnapshot(
            hourlyBuckets: [],
            sampleDays: 0,
            isEmpty: true,
            themeID: ctx.themeID
        )
    }
}

// MARK: - 4 Report Scenes

private struct OnboardingGapReportScene: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .onboardingGap
    let content: (DailyReportSnapshot) -> ReportGapView

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> DailyReportSnapshot {
        await ReportAggregator.aggregateDaily(from: data)
    }
}

private struct OnboardingHourlyReportScene: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .onboardingHourly
    let content: (HourlyReportSnapshot) -> ReportHourlyView

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> HourlyReportSnapshot {
        await ReportAggregator.aggregateHourly(from: data)
    }
}

private struct OnboardingLifeReportScene: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .onboardingLife
    let content: (DailyReportSnapshot) -> ReportLifeView

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> DailyReportSnapshot {
        await ReportAggregator.aggregateDaily(from: data)
    }
}

private struct OnboardingReplacementReportScene: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .onboardingReplacement
    let content: (DailyReportSnapshot) -> ReportReplacementView

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> DailyReportSnapshot {
        await ReportAggregator.aggregateDaily(from: data)
    }
}

// MARK: - Shared Card, Pill & Pending Components

private struct ReportCard<Content: View>: View {
    let palette: ReportPalette
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, 18)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(palette.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(palette.surfaceBorder, lineWidth: 1)
                    )
            )
    }
}

private struct ReportPill: View {
    let title: String
    let foreground: Color
    let background: Color

    var body: some View {
        Text(title)
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(background))
    }
}

/// Shown while iOS's DeviceActivityReport stream is warming up or has 0 recorded days.
/// Guarantees fabricated preview numbers never flash on screen before real Screen Time data arrives.
private struct ReportPendingCard: View {
    let palette: ReportPalette
    @State private var timedOut = false

    var body: some View {
        ReportCard(palette: palette) {
            VStack(spacing: 12) {
                if timedOut {
                    Image(systemName: "hourglass")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)
                    Text("直近のスクリーンタイム集計データがまだありません")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(palette.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("このまま次へ進んでも、ProveLock のロック機能は通常どおり使えます。")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ProgressView()
                        .tint(palette.accent)
                    Text("スクリーンタイムを集計中…")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task {
            try? await Task.sleep(for: .seconds(4.0))
            guard !Task.isCancelled else { return }
            timedOut = true
        }
    }
}

// MARK: - Scene 1 View: Step 6 Gap Reveal

private struct ReportGapView: View {
    let snapshot: DailyReportSnapshot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    var body: some View {
        let palette = ReportPalette.resolve(snapshot.themeID)

        if let diag = snapshot.diagnosis {
            let maxBarHours = max(diag.actualDailyHours, diag.profile.estimatedDailyHours, 1.0)
            let isLonger = diag.gapHours > 0.05
            let gapSign = diag.gapHours >= 0 ? "+" : ""
            let gapTone = diag.gapHours >= 0.5 ? palette.warning : palette.success
            let gapSoft = diag.gapHours >= 0.5 ? palette.warningSoft : palette.successSoft

            VStack(spacing: 16) {
                Text(OnboardingScript.gapHeadline(for: diag.gapCategory))
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(palette.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)

                ReportCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 16) {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .center, spacing: 8) {
                                Text("キミの予想 vs 実際（1日あたり）")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                                Spacer(minLength: 6)
                                ReportPill(
                                    title: "差 \(gapSign)\(OnboardingScript.formatOneDecimal(diag.gapHours))時間",
                                    foreground: gapTone,
                                    background: gapSoft
                                )
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("キミの予想 vs 実際（1日あたり）")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(palette.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                                ReportPill(
                                    title: "差 \(gapSign)\(OnboardingScript.formatOneDecimal(diag.gapHours))時間",
                                    foreground: gapTone,
                                    background: gapSoft
                                )
                            }
                        }

                        // Estimate bar
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("キミの予想")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.secondaryText)
                                Spacer(minLength: 6)
                                Text("\(OnboardingScript.formatOneDecimal(diag.profile.estimatedDailyHours))時間")
                                    .font(.headline.weight(.bold))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(palette.secondaryText)
                            }

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(palette.ringTrack)
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(palette.secondaryText.opacity(0.42))
                                        .frame(
                                            width: (revealed || reduceMotion)
                                                ? min(geo.size.width, max(16, geo.size.width * CGFloat(diag.profile.estimatedDailyHours / maxBarHours)))
                                                : 0
                                        )
                                        .animation(reduceMotion ? nil : .spring(response: 0.62, dampingFraction: 0.78).delay(0.05), value: revealed)
                                }
                            }
                            .frame(height: 16)
                            .accessibilityHidden(true)
                        }
                        .accessibilityElement(children: .combine)

                        // Actual bar (split into estimate base + excess gap)
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("実際の時間")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(palette.ink)
                                Spacer(minLength: 6)
                                Text("\(OnboardingScript.formatOneDecimal(diag.actualDailyHours))時間")
                                    .font(.title3.weight(.heavy))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(palette.ink)
                            }

                            GeometryReader { geo in
                                let baseRatio = min(diag.actualDailyHours, diag.profile.estimatedDailyHours) / maxBarHours
                                let excessRatio = max(0, diag.actualDailyHours - diag.profile.estimatedDailyHours) / maxBarHours
                                let baseWidth = min(geo.size.width, max(16, geo.size.width * CGFloat(baseRatio)))
                                let rawExcess = geo.size.width * CGFloat(excessRatio)
                                let excessWidth = min(max(0, geo.size.width - baseWidth - 2), max(10, rawExcess - 2))

                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(palette.ringTrack)

                                    HStack(spacing: 2) {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(isLonger ? palette.accent : palette.success)
                                            .frame(width: (revealed || reduceMotion) ? baseWidth : 0)
                                            .animation(reduceMotion ? nil : .spring(response: 0.62, dampingFraction: 0.78).delay(0.16), value: revealed)

                                        if isLonger && rawExcess > 4 && excessWidth > 2 {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(palette.warning)
                                                .frame(width: (revealed || reduceMotion) ? excessWidth : 0)
                                                .animation(reduceMotion ? nil : .spring(response: 0.68, dampingFraction: 0.68).delay(0.36), value: revealed)
                                        }
                                    }
                                }
                            }
                            .frame(height: 22)
                            .accessibilityHidden(true)

                            if isLonger {
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 12) {
                                        legendDot(color: palette.accent, label: "自覚している時間", palette: palette)
                                        legendDot(color: palette.warning, label: "無自覚のズレ（+\(OnboardingScript.formatOneDecimal(diag.gapHours))時間）", palette: palette)
                                    }

                                    VStack(alignment: .leading, spacing: 5) {
                                        legendDot(color: palette.accent, label: "自覚している時間", palette: palette)
                                        legendDot(color: palette.warning, label: "無自覚のズレ（+\(OnboardingScript.formatOneDecimal(diag.gapHours))時間）", palette: palette)
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }

                        Divider().overlay(palette.surfaceBorder)

                        HStack(spacing: 0) {
                            statColumn(title: "1週間あたり", value: "\(OnboardingScript.formatOneDecimal(diag.actualDailyHours * 7))時間", palette: palette)
                            Rectangle().fill(palette.surfaceBorder).frame(width: 1, height: 34)
                            statColumn(title: "1ヶ月あたり", value: "\(OnboardingScript.formatWhole(diag.actualDailyHours * 30))時間", palette: palette)
                        }
                    }
                }

                Text("直近\(snapshot.sampleDays)日間のスクリーンタイム実測値から算出")
                    .font(.caption2)
                    .foregroundStyle(palette.mutedText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.clear)
            .onAppear { revealed = true }
        } else {
            ReportPendingCard(palette: palette)
        }
    }

    private func legendDot(color: Color, label: String, palette: ReportPalette) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func statColumn(title: String, value: String, palette: ReportPalette) -> some View {
        VStack(alignment: .center, spacing: 3) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(palette.ink)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Scene 2 View: Step 7 24h Hourly Peak Chart

private struct ReportHourlyView: View {
    let snapshot: HourlyReportSnapshot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var peakFigureSize: CGFloat = 38
    @State private var revealed = false

    var body: some View {
        let palette = ReportPalette.resolve(snapshot.themeID)

        if !snapshot.isEmpty {
            let peak = snapshot.peakHour
            let peakMins = snapshot.peakMinutes
            let yMax: Double = max(30, ceil(Double(peakMins) / 15.0) * 15.0)
            let yMid = Int((yMax / 2.0).rounded())
            let yTop = Int(yMax.rounded())

            VStack(spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(OnboardingScript.peakPrefix)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(palette.secondaryText)
                    Text(OnboardingScript.peakHighlight(hour: peak))
                        .font(.system(size: peakFigureSize, weight: .heavy))
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                        .monospacedDigit()
                        .foregroundStyle(palette.ink)
                }

                ReportCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 14) {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .center, spacing: 8) {
                                Text("時間帯ごとのスクリーンタイム")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                                Spacer(minLength: 6)
                                ReportPill(
                                    title: "ピーク \(peak)時台 · 約\(peakMins)分",
                                    foreground: palette.accentText,
                                    background: palette.accentSoft
                                )
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("時間帯ごとのスクリーンタイム")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(palette.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                                ReportPill(
                                    title: "ピーク \(peak)時台 · 約\(peakMins)分",
                                    foreground: palette.accentText,
                                    background: palette.accentSoft
                                )
                            }
                        }

                        ZStack(alignment: .bottom) {
                            VStack {
                                referenceLine(label: "\(yTop)分", palette: palette)
                                Spacer()
                                referenceLine(label: "\(yMid)分", palette: palette)
                                Spacer()
                            }
                            .frame(height: 158)

                            HStack(alignment: .bottom, spacing: 2) {
                                ForEach(snapshot.hourlyBuckets) { bucket in
                                    let isPeak = bucket.hour == peak
                                    let isHot = bucket.minutes >= Double(max(1, peakMins)) * 0.72
                                    let ratio = max(0.05, bucket.minutes / yMax)
                                    let barHeight = max(6, 142 * CGFloat(ratio))

                                    VStack(spacing: 3) {
                                        Color.clear
                                            .frame(height: 11)
                                            .overlay {
                                                if isPeak {
                                                    Image(systemName: "arrowtriangle.down.fill")
                                                        .font(.system(size: 8))
                                                        .foregroundStyle(palette.accent)
                                                }
                                            }

                                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                            .fill(
                                                isPeak
                                                    ? palette.accent
                                                    : (isHot ? palette.mascotGold : palette.ringTrack)
                                            )
                                            .frame(height: (revealed || reduceMotion) ? barHeight : 4)
                                            .animation(
                                                reduceMotion
                                                    ? nil
                                                    : .spring(response: 0.50, dampingFraction: 0.68)
                                                        .delay(Double(bucket.hour) * 0.016),
                                                value: revealed
                                            )
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            .frame(height: 158, alignment: .bottom)
                            .padding(.leading, 40)
                        }

                        HStack {
                            Text("0時")
                            Spacer()
                            Text("6時")
                            Spacer()
                            Text("12時")
                            Spacer()
                            Text("18時")
                            Spacer()
                            Text("23時")
                        }
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(palette.mutedText)
                        .padding(.leading, 40)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("24時間のスマホ利用グラフ。ピークは\(peak)時台で約\(peakMins)分")
                }

                Text("いちばん吸われやすい \(peak)時台 を中心にロックすると、手応えが一気に変わります。")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 6)

                Text("直近\(snapshot.sampleDays)日間の時間帯別実測データ")
                    .font(.caption2)
                    .foregroundStyle(palette.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.clear)
            .onAppear { revealed = true }
        } else {
            ReportPendingCard(palette: palette)
        }
    }

    private func referenceLine(label: String, palette: ReportPalette) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption2)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(palette.mutedText)
                .frame(width: 34, alignment: .trailing)
            Rectangle()
                .fill(palette.surfaceBorder)
                .frame(height: 1)
        }
    }
}

// MARK: - Scene 3 View: Step 8 Life Projection (100-Cell Matrix)

private struct ReportLifeView: View {
    let snapshot: DailyReportSnapshot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var lifePercentSize: CGFloat = 46
    @ScaledMetric(relativeTo: .title) private var lifeMetricSize: CGFloat = 28
    @State private var revealed = false

    var body: some View {
        let palette = ReportPalette.resolve(snapshot.themeID)

        if let diag = snapshot.diagnosis {
            let filledCells = max(1, min(100, Int(diag.lifetimePercent.rounded())))

            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("人生の")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(palette.secondaryText)
                            .fixedSize(horizontal: true, vertical: false)
                        Text("\(OnboardingScript.formatOneDecimal(diag.lifetimePercent))%")
                            .font(.system(size: lifePercentSize, weight: .heavy))
                            .minimumScaleFactor(0.70)
                            .lineLimit(1)
                            .monospacedDigit()
                            .foregroundStyle(palette.warning)
                    }

                    Text("をスマホに使うことになる。")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(palette.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    ReportCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 12) {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 8) {
                                    Text("残りの人生を 100マス にすると")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(palette.secondaryText)
                                        .lineLimit(1)
                                    Spacer(minLength: 6)
                                    Text("\(filledCells) / 100マスがスマホ")
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .foregroundStyle(palette.warning)
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("残りの人生を 100マス にすると")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(palette.secondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text("\(filledCells) / 100マスがスマホ")
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.warning)
                                }
                            }

                            let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 10)
                            LazyVGrid(columns: columns, spacing: 5) {
                                ForEach(0..<100, id: \.self) { idx in
                                    let isPhoneCell = idx < filledCells
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(isPhoneCell && (revealed || reduceMotion) ? palette.warning : palette.ringTrack)
                                        .aspectRatio(1.45, contentMode: .fit)
                                        .scaleEffect(isPhoneCell && (revealed || reduceMotion) ? 1.0 : (reduceMotion ? 1.0 : 0.80))
                                        .animation(
                                            (isPhoneCell && !reduceMotion)
                                                ? .spring(response: 0.34, dampingFraction: 0.64).delay(Double(idx) * 0.018)
                                                : nil,
                                            value: revealed
                                        )
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("残りの人生100マスのうち\(filledCells)マスがスマホ時間")

                            Text("起きている時間（1日16時間）換算だと約 \(OnboardingScript.formatOneDecimal(diag.wakingLifePercent))%")
                                .font(.caption2)
                                .foregroundStyle(palette.mutedText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("10年間（\(diag.targetAgePlusTen)歳まで）")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(palette.accentText)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(OnboardingScript.formatWhole(diag.tenYearHours))
                                .font(.system(size: lifeMetricSize, weight: .heavy))
                                .monospacedDigit()
                                .foregroundStyle(palette.ink)
                                .minimumScaleFactor(0.60)
                                .lineLimit(1)
                            Text("時間")
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(palette.secondaryText)
                        }

                        Text("約 \(OnboardingScript.formatWhole(diag.tenYearDays))日分")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Rectangle()
                        .fill(palette.surfaceBorder)
                        .frame(width: 1, height: 78)

                    VStack(alignment: .leading, spacing: 5) {
                        Text("人生で（あと\(diag.remainingLifeYears)年）")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(palette.warning)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(OnboardingScript.formatWhole(diag.lifetimeHours))
                                .font(.system(size: lifeMetricSize, weight: .heavy))
                                .monospacedDigit()
                                .foregroundStyle(palette.ink)
                                .minimumScaleFactor(0.60)
                                .lineLimit(1)
                            Text("時間")
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(palette.secondaryText)
                        }

                        Text("\(OnboardingScript.formatWhole(diag.lifetimeDays))日 ・ 約\(OnboardingScript.formatOneDecimal(diag.lifetimeYears))年")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Text("※平均寿命 \(OnboardingDiagnosis.lifeExpectancyAge)歳を基準に、現在の年齢（\(diag.profile.age)歳）と1日\(OnboardingScript.formatOneDecimal(diag.actualDailyHours))時間から算出")
                    .font(.caption2)
                    .foregroundStyle(palette.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.clear)
            .onAppear { revealed = true }
        } else {
            ReportPendingCard(palette: palette)
        }
    }
}

// MARK: - Scene 4 View: Step 9 Replacement Benchmarks

private struct ReportReplacementView: View {
    let snapshot: DailyReportSnapshot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    var body: some View {
        let palette = ReportPalette.resolve(snapshot.themeID)

        if let diag = snapshot.diagnosis {
            VStack(spacing: 14) {
                ReportCard(palette: palette) {
                    VStack(spacing: 0) {
                        ForEach(Array(OnboardingScript.benchmarks.enumerated()), id: \.element.id) { index, item in
                            let multiples = item.multiples(of: diag.tenYearHours)
                            replacementRow(
                                item: item,
                                multiples: multiples,
                                targetAge: diag.targetAgePlusTen,
                                palette: palette
                            )
                            if index < OnboardingScript.benchmarks.count - 1 {
                                Divider().overlay(palette.surfaceBorder)
                            }
                        }
                    }
                }

                Text("実測1日\(OnboardingScript.formatOneDecimal(diag.actualDailyHours))時間（10年間で\(OnboardingScript.formatWhole(diag.tenYearHours))時間）で換算")
                    .font(.caption2)
                    .foregroundStyle(palette.mutedText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.clear)
            .onAppear { revealed = true }
        } else {
            ReportPendingCard(palette: palette)
        }
    }

    private func replacementRow(
        item: ReplacementBenchmark,
        multiples: Double,
        targetAge: Int,
        palette: ReportPalette
    ) -> some View {
        let wholeUnits = Int(floor(multiples))
        let fraction = multiples - Double(wholeUnits)
        let maxDisplayIcons = 8
        let displayedWhole = min(wholeUnits, maxDisplayIcons)
        let overflowCount = max(0, wholeUnits - maxDisplayIcons)
        let showPartial = overflowCount == 0 && fraction >= 0.15 && displayedWhole < maxDisplayIcons

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(palette.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(item.subtitle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(palette.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("×")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(palette.accentText)
                    Text(OnboardingScript.formatOneDecimal(multiples))
                        .font(.title2.weight(.heavy))
                        .monospacedDigit()
                        .foregroundStyle(palette.accentText)
                    Text("回分")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(palette.secondaryText)
                }
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            }

            HStack(spacing: 6) {
                ForEach(0..<displayedWhole, id: \.self) { i in
                    Image(systemName: item.icon)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(palette.accentText)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.accentSoft))
                        .scaleEffect((revealed || reduceMotion) ? 1.0 : 0.65)
                        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.66).delay(Double(i) * 0.03), value: revealed)
                }
                if showPartial {
                    Image(systemName: item.icon)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(palette.accentText.opacity(0.5))
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.ringTrack))
                }
                if overflowCount > 0 {
                    Text("+\(overflowCount)")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(palette.accentText)
                        .padding(.horizontal, 6)
                        .frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.accentSoft))
                }
                Spacer(minLength: 0)
            }
            .accessibilityHidden(true)

            Text("\(targetAge)歳までのスマホ時間で換算")
                .font(.caption2)
                .foregroundStyle(palette.mutedText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
