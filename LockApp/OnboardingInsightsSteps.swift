import LockCore
import SwiftUI
import UIKit

extension OnboardingView {
    // MARK: - Step 6: Gap Reveal (Visual Split-Bar Diagram + Count-Up)

    var gapMascotExpression: PadlockMascotView.Expression {
        switch diagnosis.gapCategory {
        case .muchLonger, .longer: return .rejected
        case .aboutSame: return .notYetLocked
        case .shorter, .muchShorter: return .unlockedProof
        }
    }

    var gapRevealStep: some View {
        let diag = diagnosis
        let maxBarHours = max(diag.actualDailyHours, diag.profile.estimatedDailyHours, 1.0)
        let isLonger = diag.gapHours > 0.05
        let gapSign = diag.gapHours >= 0 ? "+" : ""
        let gapTone = diag.gapHours >= 0.5 ? theme.warning : theme.success
        let gapSoft = diag.gapHours >= 0.5 ? theme.warningSoft : theme.successSoft

        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    // On live Screen Time reports, sandbox isolation prevents the host app from reading the real gap;
                    // use a neutral attentive expression so the mascot never contradicts the live verdict card below.
                    PadlockMascotView(
                        expression: usesLiveScreenTimeReport ? .notYetLocked : gapMascotExpression,
                        size: 106,
                        speechFrame: mascotSpeechFrame
                    )
                        .padding(.top, 8)

                    #if canImport(DeviceActivity) && canImport(FamilyControls) && !targetEnvironment(simulator)
                    if usesLiveScreenTimeReport {
                        OnboardingLiveReportContainer(
                            contextID: OnboardingReportContextID.gap,
                            filter: last7DaysDailyFilter,
                            minHeight: 500
                        )
                    } else {
                    TypewriterMascotText(
                        text: OnboardingScript.gapHeadline(for: diag.gapCategory),
                        prominent: true,
                        speechFrame: $mascotSpeechFrame
                    )

                    // Visual Split-Segment Gap Diagram
                    SurfaceCard {
                        VStack(alignment: .leading, spacing: 20) {
                            HStack(alignment: .center) {
                                Text("キミの予想 vs 実際（1日あたり）")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(theme.lockSecondaryText)
                                Spacer()
                                StatusPill(
                                    title: "差 \(gapSign)\(OnboardingScript.formatOneDecimal(diag.gapHours))時間",
                                    foreground: gapTone,
                                    background: gapSoft
                                )
                                .scaleEffect(gapBarsRevealed || reduceMotion ? 1.0 : 0.72)
                                .opacity(gapBarsRevealed || reduceMotion ? 1.0 : 0.0)
                                .animation(
                                    reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.62).delay(0.45),
                                    value: gapBarsRevealed
                                )
                            }

                            // Row 1: Self-estimate bar
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("キミの予想")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(theme.lockSecondaryText)
                                    Spacer()
                                    Text("\(OnboardingScript.formatOneDecimal(diag.profile.estimatedDailyHours))時間")
                                        .font(.headline.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(theme.lockSecondaryText)
                                }

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(theme.lockRingTrack)
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(theme.lockSecondaryText.opacity(0.42))
                                            .frame(
                                                width: gapBarsRevealed
                                                    ? max(16, geo.size.width * CGFloat(diag.profile.estimatedDailyHours / maxBarHours))
                                                    : 0
                                            )
                                            .animation(
                                                reduceMotion ? nil : .spring(response: 0.62, dampingFraction: 0.78).delay(0.06),
                                                value: gapBarsRevealed
                                            )
                                    }
                                }
                                .frame(height: 16)
                            }

                            // Row 2: Actual bar visually split into [Estimate Base] + [Hidden Gap Excess]
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("実際の時間")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(theme.lockInk)
                                    Spacer()
                                    CountUpValueText(
                                        target: diag.actualDailyHours,
                                        startDate: stepEnteredAt,
                                        duration: 0.85,
                                        formatter: { "\(OnboardingScript.formatOneDecimal($0))時間" }
                                    )
                                    .font(.title3.weight(.heavy))
                                    .foregroundStyle(theme.lockInk)
                                }

                                GeometryReader { geo in
                                    let baseRatio = min(diag.actualDailyHours, diag.profile.estimatedDailyHours) / maxBarHours
                                    let excessRatio = max(0, diag.actualDailyHours - diag.profile.estimatedDailyHours) / maxBarHours
                                    let baseWidth = geo.size.width * CGFloat(baseRatio)
                                    let excessWidth = geo.size.width * CGFloat(excessRatio)

                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(theme.lockRingTrack)

                                        HStack(spacing: 2) {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(isLonger ? theme.accent : theme.success)
                                                .frame(width: gapBarsRevealed ? max(16, baseWidth) : 0)
                                                .animation(
                                                    reduceMotion ? nil : .spring(response: 0.62, dampingFraction: 0.78).delay(0.18),
                                                    value: gapBarsRevealed
                                                )

                                            if isLonger && excessWidth > 4 {
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(theme.warning)
                                                    .frame(width: gapBarsRevealed ? max(10, excessWidth - 2) : 0)
                                                    .animation(
                                                        reduceMotion ? nil : .spring(response: 0.68, dampingFraction: 0.66).delay(0.42),
                                                        value: gapBarsRevealed
                                                    )
                                            }
                                        }
                                    }
                                }
                                .frame(height: 22)

                                // Visual legend explaining the highlighted gap slice
                                if isLonger {
                                    ViewThatFits(in: .horizontal) {
                                        HStack(spacing: 12) {
                                            legendDot(color: theme.accent, label: "自覚している時間")
                                            legendDot(color: theme.warning, label: "無自覚のズレ（+\(OnboardingScript.formatOneDecimal(diag.gapHours))時間）")
                                        }
                                        VStack(alignment: .leading, spacing: 5) {
                                            legendDot(color: theme.accent, label: "自覚している時間")
                                            legendDot(color: theme.warning, label: "無自覚のズレ（+\(OnboardingScript.formatOneDecimal(diag.gapHours))時間）")
                                        }
                                    }
                                    .padding(.top, 2)
                                }
                            }

                            Divider().overlay(theme.lockSurfaceBorder)

                            HStack(spacing: 0) {
                                openStatColumn(
                                    title: "1週間あたり",
                                    value: "\(OnboardingScript.formatOneDecimal(diag.actualDailyHours * 7))時間"
                                )
                                Rectangle()
                                    .fill(theme.lockSurfaceBorder)
                                    .frame(width: 1, height: 36)
                                openStatColumn(
                                    title: "1ヶ月あたり",
                                    value: "\(OnboardingScript.formatWhole(diag.actualDailyHours * 30))時間"
                                )
                            }
                        }
                    }

                    if diag.isPreviewData {
                        Text("※プレビュー診断（スクリーンタイム許可後に実測値へ自動切替）")
                            .font(.caption2)
                            .foregroundStyle(theme.lockMutedText)
                            .multilineTextAlignment(.center)
                    }
                    }
                    #else
                    TypewriterMascotText(
                        text: OnboardingScript.gapHeadline(for: diag.gapCategory),
                        prominent: true,
                        speechFrame: $mascotSpeechFrame
                    )

                    // Visual Split-Segment Gap Diagram
                    SurfaceCard {
                        VStack(alignment: .leading, spacing: 20) {
                            HStack(alignment: .center) {
                                Text("キミの予想 vs 実際（1日あたり）")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(theme.lockSecondaryText)
                                Spacer()
                                StatusPill(
                                    title: "差 \(gapSign)\(OnboardingScript.formatOneDecimal(diag.gapHours))時間",
                                    foreground: gapTone,
                                    background: gapSoft
                                )
                                .scaleEffect(gapBarsRevealed || reduceMotion ? 1.0 : 0.72)
                                .opacity(gapBarsRevealed || reduceMotion ? 1.0 : 0.0)
                                .animation(
                                    reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.62).delay(0.45),
                                    value: gapBarsRevealed
                                )
                            }

                            // Row 1: Self-estimate bar
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("キミの予想")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(theme.lockSecondaryText)
                                    Spacer()
                                    Text("\(OnboardingScript.formatOneDecimal(diag.profile.estimatedDailyHours))時間")
                                        .font(.headline.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(theme.lockSecondaryText)
                                }

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(theme.lockRingTrack)
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(theme.lockSecondaryText.opacity(0.42))
                                            .frame(
                                                width: gapBarsRevealed
                                                    ? max(16, geo.size.width * CGFloat(diag.profile.estimatedDailyHours / maxBarHours))
                                                    : 0
                                            )
                                            .animation(
                                                reduceMotion ? nil : .spring(response: 0.62, dampingFraction: 0.78).delay(0.06),
                                                value: gapBarsRevealed
                                            )
                                    }
                                }
                                .frame(height: 16)
                            }

                            // Row 2: Actual bar visually split into [Estimate Base] + [Hidden Gap Excess]
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("実際の時間")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(theme.lockInk)
                                    Spacer()
                                    CountUpValueText(
                                        target: diag.actualDailyHours,
                                        startDate: stepEnteredAt,
                                        duration: 0.85,
                                        formatter: { "\(OnboardingScript.formatOneDecimal($0))時間" }
                                    )
                                    .font(.title3.weight(.heavy))
                                    .foregroundStyle(theme.lockInk)
                                }

                                GeometryReader { geo in
                                    let baseRatio = min(diag.actualDailyHours, diag.profile.estimatedDailyHours) / maxBarHours
                                    let excessRatio = max(0, diag.actualDailyHours - diag.profile.estimatedDailyHours) / maxBarHours
                                    let baseWidth = geo.size.width * CGFloat(baseRatio)
                                    let excessWidth = geo.size.width * CGFloat(excessRatio)

                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(theme.lockRingTrack)

                                        HStack(spacing: 2) {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(isLonger ? theme.accent : theme.success)
                                                .frame(width: gapBarsRevealed ? max(16, baseWidth) : 0)
                                                .animation(
                                                    reduceMotion ? nil : .spring(response: 0.62, dampingFraction: 0.78).delay(0.18),
                                                    value: gapBarsRevealed
                                                )

                                            if isLonger && excessWidth > 4 {
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(theme.warning)
                                                    .frame(width: gapBarsRevealed ? max(10, excessWidth - 2) : 0)
                                                    .animation(
                                                        reduceMotion ? nil : .spring(response: 0.68, dampingFraction: 0.66).delay(0.42),
                                                        value: gapBarsRevealed
                                                    )
                                            }
                                        }
                                    }
                                }
                                .frame(height: 22)

                                // Visual legend explaining the highlighted gap slice
                                if isLonger {
                                    ViewThatFits(in: .horizontal) {
                                        HStack(spacing: 12) {
                                            legendDot(color: theme.accent, label: "自覚している時間")
                                            legendDot(color: theme.warning, label: "無自覚のズレ（+\(OnboardingScript.formatOneDecimal(diag.gapHours))時間）")
                                        }
                                        VStack(alignment: .leading, spacing: 5) {
                                            legendDot(color: theme.accent, label: "自覚している時間")
                                            legendDot(color: theme.warning, label: "無自覚のズレ（+\(OnboardingScript.formatOneDecimal(diag.gapHours))時間）")
                                        }
                                    }
                                    .padding(.top, 2)
                                }
                            }

                            Divider().overlay(theme.lockSurfaceBorder)

                            HStack(spacing: 0) {
                                openStatColumn(
                                    title: "1週間あたり",
                                    value: "\(OnboardingScript.formatOneDecimal(diag.actualDailyHours * 7))時間"
                                )
                                Rectangle()
                                    .fill(theme.lockSurfaceBorder)
                                    .frame(width: 1, height: 36)
                                openStatColumn(
                                    title: "1ヶ月あたり",
                                    value: "\(OnboardingScript.formatWhole(diag.actualDailyHours * 30))時間"
                                )
                            }
                        }
                    }

                    if diag.isPreviewData {
                        Text("※プレビュー診断（スクリーンタイム許可後に実測値へ自動切替）")
                            .font(.caption2)
                            .foregroundStyle(theme.lockMutedText)
                            .multilineTextAlignment(.center)
                    }
                    #endif
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }

            Button {
                primaryTapFeedback()
                advance(to: .hourlyTrend)
            } label: {
                WideLabel(title: "時間帯の傾向を見る")
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .padding(.top, 8)
        }
        .onAppear {
            stepEnteredAt = Date()
            gapBarsRevealed = false
            if reduceMotion {
                gapBarsRevealed = true
            } else {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(90))
                    gapBarsRevealed = true
                }
            }
        }
    }

    func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(color)
                .frame(width: 10, height: 10)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.lockSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    func openStatColumn(title: String, value: String) -> some View {
        VStack(alignment: .center, spacing: 3) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.lockSecondaryText)
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(theme.lockInk)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Step 7: Hourly Trend Graph (Staggered Wave + Floating Peak Callout)

    var hourlyTrendStep: some View {
        let diag = diagnosis
        let peak = diag.peakHour
        let peakMins = diag.peakMinutes
        let yMax: Double = max(30, ceil(Double(peakMins) / 15.0) * 15.0)
        let yMid = Int((yMax / 2.0).rounded())
        let yTop = Int(yMax.rounded())

        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    PadlockMascotView(expression: .timerRunning, size: 92)
                        .padding(.top, 8)

                    #if canImport(DeviceActivity) && canImport(FamilyControls) && !targetEnvironment(simulator)
                    if usesLiveScreenTimeReport {
                        OnboardingLiveReportContainer(
                            contextID: OnboardingReportContextID.hourly,
                            filter: last7DaysHourlyFilter,
                            minHeight: 480
                        )
                    } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(OnboardingScript.peakPrefix)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(theme.lockSecondaryText)
                        Text(OnboardingScript.peakHighlight(hour: peak))
                            .font(.system(size: peakFigureSize, weight: .heavy))
                            .monospacedDigit()
                            .foregroundStyle(theme.lockInk)
                            .scaleEffect(hourlyBarsRevealed || reduceMotion ? 1.0 : 0.8)
                            .animation(
                                reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.62).delay(0.35),
                                value: hourlyBarsRevealed
                            )
                    }

                    SurfaceCard {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .center) {
                                Text("時間帯ごとのスクリーンタイム")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(theme.lockSecondaryText)
                                Spacer()
                                StatusPill(
                                    title: "ピーク \(peak)時台 · 約\(peakMins)分",
                                    foreground: theme.accentText,
                                    background: theme.accentSoft
                                )
                                .scaleEffect(hourlyBarsRevealed || reduceMotion ? 1.0 : 0.78)
                                .opacity(hourlyBarsRevealed || reduceMotion ? 1.0 : 0)
                                .animation(
                                    reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.65).delay(0.42),
                                    value: hourlyBarsRevealed
                                )
                            }

                            ZStack(alignment: .bottom) {
                                VStack {
                                    referenceLine(label: "\(yTop)分")
                                    Spacer()
                                    referenceLine(label: "\(yMid)分")
                                    Spacer()
                                }
                                .frame(height: 168)

                                HStack(alignment: .bottom, spacing: 2) {
                                    ForEach(diag.hourlyBuckets) { bucket in
                                        let isPeak = bucket.hour == peak
                                        let isHot = bucket.minutes >= Double(peakMins) * 0.72
                                        let ratio = max(0.05, bucket.minutes / yMax)
                                        let barHeight = max(6, 150 * CGFloat(ratio))

                                        VStack(spacing: 3) {
                                            Color.clear
                                                .frame(height: 11)
                                                .overlay {
                                                    if isPeak {
                                                        Image(systemName: "arrowtriangle.down.fill")
                                                            .font(.system(size: 8))
                                                            .foregroundStyle(theme.accent)
                                                            .scaleEffect(hourlyBarsRevealed || reduceMotion ? 1.0 : 0.2)
                                                            .opacity(hourlyBarsRevealed || reduceMotion ? 1.0 : 0)
                                                            .animation(
                                                                reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.55).delay(0.55),
                                                                value: hourlyBarsRevealed
                                                            )
                                                    }
                                                }

                                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                                .fill(
                                                    isPeak
                                                        ? theme.accent
                                                        : (isHot ? theme.mascotGold : theme.lockRingTrack)
                                                )
                                                .frame(height: hourlyBarsRevealed ? barHeight : 4)
                                                .animation(
                                                    reduceMotion
                                                        ? nil
                                                        : .spring(response: 0.52, dampingFraction: 0.68)
                                                            .delay(Double(bucket.hour) * 0.018),
                                                    value: hourlyBarsRevealed
                                                )
                                        }
                                        .frame(maxWidth: .infinity)
                                    }
                                }
                                .frame(height: 168, alignment: .bottom)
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
                            .foregroundStyle(theme.lockMutedText)
                            .padding(.leading, 40)

                            HStack(spacing: 12) {
                                HStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(theme.accent)
                                        .frame(width: 8, height: 8)
                                    Text("ピーク")
                                }
                                HStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(theme.mascotGold)
                                        .frame(width: 8, height: 8)
                                    Text("使いすぎゾーン")
                                }
                            }
                            .font(.caption2)
                            .foregroundStyle(theme.lockMutedText)
                            .padding(.leading, 40)
                        }
                    }

                    Text("いちばん吸われやすい \(peak)時台 を中心にロックすると、手応えが一気に変わります。")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(theme.lockSecondaryText)
                        .padding(.horizontal, 10)
                    }
                    #else
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(OnboardingScript.peakPrefix)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(theme.lockSecondaryText)
                        Text(OnboardingScript.peakHighlight(hour: peak))
                            .font(.system(size: peakFigureSize, weight: .heavy))
                            .monospacedDigit()
                            .foregroundStyle(theme.lockInk)
                            .scaleEffect(hourlyBarsRevealed || reduceMotion ? 1.0 : 0.8)
                            .animation(
                                reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.62).delay(0.35),
                                value: hourlyBarsRevealed
                            )
                    }

                    SurfaceCard {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .center) {
                                Text("時間帯ごとのスクリーンタイム")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(theme.lockSecondaryText)
                                Spacer()
                                StatusPill(
                                    title: "ピーク \(peak)時台 · 約\(peakMins)分",
                                    foreground: theme.accentText,
                                    background: theme.accentSoft
                                )
                                .scaleEffect(hourlyBarsRevealed || reduceMotion ? 1.0 : 0.78)
                                .opacity(hourlyBarsRevealed || reduceMotion ? 1.0 : 0)
                                .animation(
                                    reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.65).delay(0.42),
                                    value: hourlyBarsRevealed
                                )
                            }

                            ZStack(alignment: .bottom) {
                                VStack {
                                    referenceLine(label: "\(yTop)分")
                                    Spacer()
                                    referenceLine(label: "\(yMid)分")
                                    Spacer()
                                }
                                .frame(height: 168)

                                HStack(alignment: .bottom, spacing: 2) {
                                    ForEach(diag.hourlyBuckets) { bucket in
                                        let isPeak = bucket.hour == peak
                                        let isHot = bucket.minutes >= Double(peakMins) * 0.72
                                        let ratio = max(0.05, bucket.minutes / yMax)
                                        let barHeight = max(6, 150 * CGFloat(ratio))

                                        VStack(spacing: 3) {
                                            Color.clear
                                                .frame(height: 11)
                                                .overlay {
                                                    if isPeak {
                                                        Image(systemName: "arrowtriangle.down.fill")
                                                            .font(.system(size: 8))
                                                            .foregroundStyle(theme.accent)
                                                            .scaleEffect(hourlyBarsRevealed || reduceMotion ? 1.0 : 0.2)
                                                            .opacity(hourlyBarsRevealed || reduceMotion ? 1.0 : 0)
                                                            .animation(
                                                                reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.55).delay(0.55),
                                                                value: hourlyBarsRevealed
                                                            )
                                                    }
                                                }

                                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                                .fill(
                                                    isPeak
                                                        ? theme.accent
                                                        : (isHot ? theme.mascotGold : theme.lockRingTrack)
                                                )
                                                .frame(height: hourlyBarsRevealed ? barHeight : 4)
                                                .animation(
                                                    reduceMotion
                                                        ? nil
                                                        : .spring(response: 0.52, dampingFraction: 0.68)
                                                            .delay(Double(bucket.hour) * 0.018),
                                                    value: hourlyBarsRevealed
                                                )
                                        }
                                        .frame(maxWidth: .infinity)
                                    }
                                }
                                .frame(height: 168, alignment: .bottom)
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
                            .foregroundStyle(theme.lockMutedText)
                            .padding(.leading, 40)

                            HStack(spacing: 12) {
                                HStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(theme.accent)
                                        .frame(width: 8, height: 8)
                                    Text("ピーク")
                                }
                                HStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(theme.mascotGold)
                                        .frame(width: 8, height: 8)
                                    Text("使いすぎゾーン")
                                }
                            }
                            .font(.caption2)
                            .foregroundStyle(theme.lockMutedText)
                            .padding(.leading, 40)
                        }
                    }

                    Text("いちばん吸われやすい \(peak)時台 を中心にロックすると、手応えが一気に変わります。")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(theme.lockSecondaryText)
                        .padding(.horizontal, 10)
                    #endif
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }

            Button {
                primaryTapFeedback()
                advance(to: .lifeProjection)
            } label: {
                WideLabel(title: "このままだと人生では？")
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .padding(.top, 8)
        }
        .onAppear {
            hourlyBarsRevealed = false
            if reduceMotion {
                hourlyBarsRevealed = true
            } else {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(80))
                    hourlyBarsRevealed = true
                }
            }
        }
    }

    func referenceLine(label: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption2)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(theme.lockMutedText)
                .frame(width: 34, alignment: .trailing)
            Rectangle()
                .fill(theme.lockSurfaceBorder)
                .frame(height: 1)
        }
    }

    // MARK: - Step 8: Life Projection (Animated 100-Block Life Matrix + Count-Up Hero)

    var lifeProjectionStep: some View {
        let diag = diagnosis
        let filledCells = max(1, min(100, Int(diag.lifetimePercent.rounded())))

        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        PadlockMascotView(expression: .escapeWaiting, size: 84, speechFrame: mascotSpeechFrame)
                            .padding(.top, 4)

                        TypewriterMascotText(text: OnboardingScript.projectionHeading, speechFrame: $mascotSpeechFrame)
                    }

                    #if canImport(DeviceActivity) && canImport(FamilyControls) && !targetEnvironment(simulator)
                    if usesLiveScreenTimeReport {
                        OnboardingLiveReportContainer(
                            contextID: OnboardingReportContextID.life,
                            filter: last7DaysDailyFilter,
                            minHeight: 650
                        )
                    } else {
                    // Hero percentage + 10x10 = 100-cell Life Matrix Diagram
                    VStack(spacing: 14) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("人生の")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(theme.lockSecondaryText)
                            CountUpValueText(
                                target: diag.lifetimePercent,
                                startDate: stepEnteredAt,
                                duration: 0.95,
                                formatter: { "\(OnboardingScript.formatOneDecimal($0))%" }
                            )
                            .font(.system(size: lifePercentFigureSize, weight: .heavy))
                            .foregroundStyle(theme.warning)
                        }

                        Text("をスマホに使うことになる。")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(theme.lockInk)

                        // 100-cell visual life grid (each cell = 1% of remaining life)
                        SurfaceCard {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("残りの人生を 100マス にすると")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(theme.lockSecondaryText)
                                    Spacer()
                                    Text("\(filledCells) / 100マスがスマホ")
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(theme.warning)
                                }

                                let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 10)
                                LazyVGrid(columns: columns, spacing: 3.5) {
                                    ForEach(0..<100, id: \.self) { idx in
                                        let isPhoneCell = idx < filledCells
                                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                            .fill(
                                                isPhoneCell && (lifeMatrixRevealed || reduceMotion)
                                                    ? theme.warning
                                                    : theme.lockRingTrack
                                            )
                                            .aspectRatio(1.85, contentMode: .fit)
                                            .scaleEffect(isPhoneCell && (lifeMatrixRevealed || reduceMotion) ? 1.0 : 0.78)
                                            .animation(
                                                reduceMotion || !isPhoneCell
                                                    ? nil
                                                    : .spring(response: 0.34, dampingFraction: 0.62)
                                                        .delay(Double(idx) * 0.022),
                                                value: lifeMatrixRevealed
                                            )
                                    }
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("残りの人生100マスのうち\(filledCells)マスがスマホ時間")

                                Text("起きている時間（1日16時間）換算だと約 \(OnboardingScript.formatOneDecimal(diag.wakingLifePercent))%")
                                    .font(.caption2)
                                    .foregroundStyle(theme.lockMutedText)
                            }
                        }
                    }

                    // Open 2-column count-up projections
                    HStack(alignment: .top, spacing: 18) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("10年間（\(diag.targetAgePlusTen)歳まで）")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(theme.accentText)

                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                CountUpValueText(
                                    target: diag.tenYearHours,
                                    startDate: stepEnteredAt,
                                    duration: 1.0,
                                    formatter: { OnboardingScript.formatWhole($0) }
                                )
                                .font(.system(size: lifeMetricSize, weight: .heavy))
                                .foregroundStyle(theme.lockInk)
                                .minimumScaleFactor(0.75)
                                .lineLimit(1)
                                Text("時間")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(theme.lockSecondaryText)
                            }

                            Text("約 \(OnboardingScript.formatWhole(diag.tenYearDays))日分")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(theme.lockSecondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Rectangle()
                            .fill(theme.lockSurfaceBorder)
                            .frame(width: 1, height: 82)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("人生で（あと\(diag.remainingLifeYears)年）")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(theme.warning)

                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                CountUpValueText(
                                    target: diag.lifetimeHours,
                                    startDate: stepEnteredAt,
                                    duration: 1.05,
                                    formatter: { OnboardingScript.formatWhole($0) }
                                )
                                .font(.system(size: lifeMetricSize, weight: .heavy))
                                .foregroundStyle(theme.lockInk)
                                .minimumScaleFactor(0.7)
                                .lineLimit(1)
                                Text("時間")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(theme.lockSecondaryText)
                            }

                            Text("\(OnboardingScript.formatWhole(diag.lifetimeDays))日 ・ 約\(OnboardingScript.formatOneDecimal(diag.lifetimeYears))年")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(theme.lockSecondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Text("※平均寿命 \(OnboardingDiagnosis.lifeExpectancyAge)歳を基準に、現在の年齢（\(diag.profile.age)歳）から算出")
                        .font(.caption2)
                        .foregroundStyle(theme.lockMutedText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    #else
                    // Hero percentage + 10x10 = 100-cell Life Matrix Diagram
                    VStack(spacing: 14) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("人生の")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(theme.lockSecondaryText)
                            CountUpValueText(
                                target: diag.lifetimePercent,
                                startDate: stepEnteredAt,
                                duration: 0.95,
                                formatter: { "\(OnboardingScript.formatOneDecimal($0))%" }
                            )
                            .font(.system(size: lifePercentFigureSize, weight: .heavy))
                            .foregroundStyle(theme.warning)
                        }

                        Text("をスマホに使うことになる。")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(theme.lockInk)

                        // 100-cell visual life grid (each cell = 1% of remaining life)
                        SurfaceCard {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("残りの人生を 100マス にすると")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(theme.lockSecondaryText)
                                    Spacer()
                                    Text("\(filledCells) / 100マスがスマホ")
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(theme.warning)
                                }

                                let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 10)
                                LazyVGrid(columns: columns, spacing: 3.5) {
                                    ForEach(0..<100, id: \.self) { idx in
                                        let isPhoneCell = idx < filledCells
                                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                            .fill(
                                                isPhoneCell && (lifeMatrixRevealed || reduceMotion)
                                                    ? theme.warning
                                                    : theme.lockRingTrack
                                            )
                                            .aspectRatio(1.85, contentMode: .fit)
                                            .scaleEffect(isPhoneCell && (lifeMatrixRevealed || reduceMotion) ? 1.0 : 0.78)
                                            .animation(
                                                reduceMotion || !isPhoneCell
                                                    ? nil
                                                    : .spring(response: 0.34, dampingFraction: 0.62)
                                                        .delay(Double(idx) * 0.022),
                                                value: lifeMatrixRevealed
                                            )
                                    }
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("残りの人生100マスのうち\(filledCells)マスがスマホ時間")

                                Text("起きている時間（1日16時間）換算だと約 \(OnboardingScript.formatOneDecimal(diag.wakingLifePercent))%")
                                    .font(.caption2)
                                    .foregroundStyle(theme.lockMutedText)
                            }
                        }
                    }

                    // Open 2-column count-up projections
                    HStack(alignment: .top, spacing: 18) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("10年間（\(diag.targetAgePlusTen)歳まで）")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(theme.accentText)

                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                CountUpValueText(
                                    target: diag.tenYearHours,
                                    startDate: stepEnteredAt,
                                    duration: 1.0,
                                    formatter: { OnboardingScript.formatWhole($0) }
                                )
                                .font(.system(size: lifeMetricSize, weight: .heavy))
                                .foregroundStyle(theme.lockInk)
                                .minimumScaleFactor(0.75)
                                .lineLimit(1)
                                Text("時間")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(theme.lockSecondaryText)
                            }

                            Text("約 \(OnboardingScript.formatWhole(diag.tenYearDays))日分")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(theme.lockSecondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Rectangle()
                            .fill(theme.lockSurfaceBorder)
                            .frame(width: 1, height: 82)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("人生で（あと\(diag.remainingLifeYears)年）")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(theme.warning)

                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                CountUpValueText(
                                    target: diag.lifetimeHours,
                                    startDate: stepEnteredAt,
                                    duration: 1.05,
                                    formatter: { OnboardingScript.formatWhole($0) }
                                )
                                .font(.system(size: lifeMetricSize, weight: .heavy))
                                .foregroundStyle(theme.lockInk)
                                .minimumScaleFactor(0.7)
                                .lineLimit(1)
                                Text("時間")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(theme.lockSecondaryText)
                            }

                            Text("\(OnboardingScript.formatWhole(diag.lifetimeDays))日 ・ 約\(OnboardingScript.formatOneDecimal(diag.lifetimeYears))年")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(theme.lockSecondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Text("※平均寿命 \(OnboardingDiagnosis.lifeExpectancyAge)歳を基準に、現在の年齢（\(diag.profile.age)歳）から算出")
                        .font(.caption2)
                        .foregroundStyle(theme.lockMutedText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    #endif
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }

            Button {
                primaryTapFeedback()
                advance(to: .replacement)
            } label: {
                WideLabel(title: "別のことに使ったら？")
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .padding(.top, 8)
        }
        .onAppear {
            stepEnteredAt = Date()
            lifeMatrixRevealed = false
            if reduceMotion {
                lifeMatrixRevealed = true
            } else {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(120))
                    lifeMatrixRevealed = true
                }
            }
        }
    }

    // MARK: - Step 9: Replacement Simulation (Visual Multiples Unit-Block Diagrams)

    var replacementStep: some View {
        let diag = diagnosis

        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 20) {
                    PadlockMascotView(expression: .welcome, size: 88, speechFrame: mascotSpeechFrame)
                        .padding(.top, 6)

                    TypewriterMascotText(text: OnboardingScript.replacementLine, speechFrame: $mascotSpeechFrame)

                    #if canImport(DeviceActivity) && canImport(FamilyControls) && !targetEnvironment(simulator)
                    if usesLiveScreenTimeReport {
                        OnboardingLiveReportContainer(
                            contextID: OnboardingReportContextID.replacement,
                            filter: last7DaysDailyFilter,
                            minHeight: 640
                        )
                    } else {
                    // Visual unit-diagram list inside a single hairline surface
                    SurfaceCard {
                        VStack(spacing: 0) {
                            ForEach(Array(OnboardingScript.benchmarks.enumerated()), id: \.element.id) { index, item in
                                let multiples = item.multiples(of: diag.tenYearHours)
                                replacementVisualRow(
                                    item: item,
                                    multiples: multiples,
                                    targetAge: diag.targetAgePlusTen,
                                    rowIndex: index
                                )

                                if index < OnboardingScript.benchmarks.count - 1 {
                                    Divider().overlay(theme.lockSurfaceBorder)
                                }
                            }
                        }
                    }
                    }
                    #else
                    // Visual unit-diagram list inside a single hairline surface
                    SurfaceCard {
                        VStack(spacing: 0) {
                            ForEach(Array(OnboardingScript.benchmarks.enumerated()), id: \.element.id) { index, item in
                                let multiples = item.multiples(of: diag.tenYearHours)
                                replacementVisualRow(
                                    item: item,
                                    multiples: multiples,
                                    targetAge: diag.targetAgePlusTen,
                                    rowIndex: index
                                )

                                if index < OnboardingScript.benchmarks.count - 1 {
                                    Divider().overlay(theme.lockSurfaceBorder)
                                }
                            }
                        }
                    }
                    #endif
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }

            Button {
                primaryTapFeedback()
                advance(to: .concept)
            } label: {
                WideLabel(title: "どうやって変える？")
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .padding(.top, 8)
        }
        .onAppear {
            stepEnteredAt = Date()
            replacementRevealed = false
            if reduceMotion {
                replacementRevealed = true
            } else {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(90))
                    replacementRevealed = true
                }
            }
        }
    }

    func replacementVisualRow(
        item: ReplacementBenchmark,
        multiples: Double,
        targetAge: Int,
        rowIndex: Int
    ) -> some View {
        let wholeUnits = Int(floor(multiples))
        let fraction = multiples - Double(wholeUnits)
        let maxDisplayIcons = 7
        let displayedWhole = min(wholeUnits, maxDisplayIcons)
        let overflowCount = max(0, wholeUnits - maxDisplayIcons)
        let showPartial = overflowCount == 0 && fraction >= 0.15 && displayedWhole < maxDisplayIcons

        return VStack(alignment: .leading, spacing: 10) {
            // Top line: benchmark title + huge unified multiplier
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(theme.lockInk)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(item.subtitle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.lockMutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("×")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(theme.accentText)
                    CountUpValueText(
                        target: multiples,
                        startDate: stepEnteredAt,
                        duration: 0.85,
                        formatter: { OnboardingScript.formatOneDecimal($0) }
                    )
                    .font(.system(size: multipleBadgeSize, weight: .heavy))
                    .foregroundStyle(theme.accentText)
                }
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            }

            // Visual diagram: repeating unit blocks illustrating how many full completions fit
            HStack(spacing: 6) {
                ForEach(0..<max(1, displayedWhole), id: \.self) { unitIdx in
                    let isFull = unitIdx < displayedWhole
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isFull ? theme.accentSoft : theme.lockRingTrack)
                        Image(systemName: item.icon)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(isFull ? theme.accentText : theme.lockMutedText)
                    }
                    .frame(width: 28, height: 28)
                    .scaleEffect(replacementRevealed || reduceMotion ? 1.0 : 0.25)
                    .opacity(replacementRevealed || reduceMotion ? 1.0 : 0)
                    .animation(
                        reduceMotion
                            ? nil
                            : .spring(response: 0.40, dampingFraction: 0.62)
                                .delay(Double(rowIndex) * 0.10 + Double(unitIdx) * 0.045),
                        value: replacementRevealed
                    )
                }

                if showPartial {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(theme.lockRingTrack)
                        Image(systemName: item.icon)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(theme.accentText.opacity(0.65))
                    }
                    .frame(width: 28, height: 28)
                    .mask(alignment: .leading) {
                        Rectangle()
                            .frame(width: max(8, 28 * CGFloat(fraction)))
                    }
                    .scaleEffect(replacementRevealed || reduceMotion ? 1.0 : 0.25)
                    .opacity(replacementRevealed || reduceMotion ? 1.0 : 0)
                    .animation(
                        reduceMotion
                            ? nil
                            : .spring(response: 0.40, dampingFraction: 0.62)
                                .delay(Double(rowIndex) * 0.10 + Double(displayedWhole) * 0.045),
                        value: replacementRevealed
                    )
                }

                if overflowCount > 0 {
                    Text("+\(overflowCount)")
                        .font(.caption.weight(.heavy))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(theme.accentText)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(theme.accentSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .scaleEffect(replacementRevealed || reduceMotion ? 1.0 : 0.5)
                        .opacity(replacementRevealed || reduceMotion ? 1.0 : 0)
                        .animation(
                            reduceMotion
                                ? nil
                                : .spring(response: 0.42, dampingFraction: 0.64)
                                    .delay(Double(rowIndex) * 0.10 + 0.36),
                            value: replacementRevealed
                        )
                }

                Spacer(minLength: 0)
            }

            Text(
                OnboardingScript.benchmarkMultiplierText(
                    targetAge: targetAge,
                    multiples: multiples
                )
            )
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(theme.lockSecondaryText)
        }
        .padding(.vertical, 14)
    }

    // MARK: - Step 10: Core Concept ("3つのブロック形式" + Mini Visual Flow Diagrams)

    var conceptMascotExpression: PadlockMascotView.Expression {
        switch selectedMethod {
        case .photoAI: return .judging
        case .timer: return .timerRunning
        case .plainBlock: return .locked
        }
    }

    var conceptStep: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 20) {
                    PadlockMascotView(expression: conceptMascotExpression, size: 96, speechFrame: mascotSpeechFrame)
                        .padding(.top, 6)

                    TypewriterMascotText(text: OnboardingScript.conceptLine(name: currentProfile.displayName), speechFrame: $mascotSpeechFrame)

                    // Explicit section header so first-time users know these are the 3 available modes, not a forced choice
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(OnboardingScript.blockMethodsSectionTitle)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(theme.lockInk)
                            Text(OnboardingScript.blockMethodsSectionSubtitle)
                                .font(.caption)
                                .foregroundStyle(theme.lockSecondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 2)

                        Picker(OnboardingScript.blockMethodsSectionTitle, selection: $selectedMethod) {
                            ForEach(OnboardingBlockMethod.allCases) { method in
                                Text(method.tabTitle).tag(method)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: selectedMethod) { _, _ in
                            lightTapHaptic()
                            LockSoundEngine.shared.play(.pinClick)
                        }

                        // Visual 3-step flow diagram + concise explanation
                        SurfaceCard {
                            VStack(alignment: .leading, spacing: 16) {
                                // Mini horizontal flow diagram
                                HStack(spacing: 6) {
                                    ForEach(Array(selectedMethod.flowNodes.enumerated()), id: \.element.id) { idx, node in
                                        VStack(spacing: 6) {
                                            Image(systemName: node.icon)
                                                .font(.subheadline.weight(.bold))
                                                .foregroundStyle(idx == 2 ? theme.success : theme.accentText)
                                                .frame(width: 38, height: 38)
                                                .background(
                                                    idx == 2 ? theme.successSoft : theme.accentSoft,
                                                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                )
                                            Text(node.label)
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(theme.lockInk)
                                                .multilineTextAlignment(.center)
                                                .lineLimit(2)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        .frame(maxWidth: .infinity)

                                        if idx < selectedMethod.flowNodes.count - 1 {
                                            Image(systemName: "arrow.right")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(theme.lockMutedText)
                                                .padding(.bottom, 16)
                                        }
                                    }
                                }
                                .padding(.vertical, 6)
                                .padding(.horizontal, 4)
                                .background(
                                    theme.lockBackgroundBottom.opacity(0.55),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )

                                Text(selectedMethod.headline)
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(theme.lockInk)
                                    .fixedSize(horizontal: false, vertical: true)

                                Text(selectedMethod.detail)
                                    .font(.subheadline)
                                    .lineSpacing(4)
                                    .foregroundStyle(theme.lockSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)

                                Text("向いている場面：\(selectedMethod.badge)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.accentText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .id(selectedMethod)
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.97)),
                                removal: .opacity
                            ))
                            .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80), value: selectedMethod)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }

            Button {
                primaryTapFeedback()
                enterSlideToLockStep()
            } label: {
                WideLabel(title: "つぎへ")
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .padding(.top, 8)
        }
    }

    func enterSlideToLockStep() {
        lockDragProgress = 0
        isLockedShut = false
        bodyRecoilY = 0
        bodyScaleX = 1
        bodyScaleY = 1
        zoomStartDate = nil
        didPassMidHaptic = false
        didFinishTransition = false
        advance(to: .slideToLock)
    }

    // MARK: - Final Step: Slide Down to Click Shackle Shut -> 120Hz Zoom Through Shackle -> Home
    // (No commitment question phase, no bottom progress rail)

    func slideToLockStage(activeZoom: CGFloat) -> some View {
        let easedZoom = reduceMotion ? activeZoom : pow(activeZoom, 2.25)
        let cameraScale: CGFloat = reduceMotion ? 1.0 : (1.0 + easedZoom * 17.5)
        let portalOpenAlpha = min(1.0, activeZoom * 4.5)
        let uiFadeOut = max(0.0, 1.0 - activeZoom * 5.0)
        let wholeOverlayFade = activeZoom > 0.78 ? max(0.0, 1.0 - (activeZoom - 0.78) / 0.22) : 1.0

        return GeometryReader { geo in
            let padlockSize: CGFloat = min(236, geo.size.width * 0.60)
            let padlockCenterY = geo.size.height * 0.50
            let shackleHoleCenterY = padlockCenterY - padlockSize * (0.5 - 0.315)
            let zoomAnchor = UnitPoint(
                x: 0.5,
                y: shackleHoleCenterY / max(1, geo.size.height)
            )

            ZStack {
                // Background with single-pass even-odd vector arch cutout revealing real HomeView behind it
                LockAtmosphereBackground()
                    .opacity(reduceMotion ? 1.0 : (1.0 - portalOpenAlpha))

                if !reduceMotion {
                    OnboardingStageWithArchHoleShape(
                        padlockSize: padlockSize,
                        padlockCenterY: padlockCenterY
                    )
                    .fill(
                        LinearGradient(
                            colors: [theme.lockBackgroundTop, theme.lockBackgroundBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        style: FillStyle(eoFill: true)
                    )
                    .opacity(portalOpenAlpha)
                }

                // Top nav + typewriter finale line
                VStack(spacing: 0) {
                    topNavigationBar(showProgress: false)
                        .padding(.horizontal, 20)
                        .padding(.top, 6)

                    Spacer().frame(height: 20)

                    TypewriterMascotText(text: OnboardingScript.readyLine, prominent: true, speechFrame: $mascotSpeechFrame)
                        .padding(.horizontal, 28)

                    Spacer()
                }
                .opacity(uiFadeOut)
                .allowsHitTesting(!isLockedShut)

                // Interactive Brass Padlock aligned strictly to the shackle portal cutout
                OnboardingSlidePadlockView(
                    size: padlockSize,
                    openAmount: max(0, 0.88 * (1.0 - lockDragProgress)),
                    isLockedShut: isLockedShut,
                    speechFrame: isLockedShut ? .resting : mascotSpeechFrame,
                    bodyScaleX: bodyScaleX,
                    bodyScaleY: bodyScaleY,
                    bodyRecoilY: bodyRecoilY
                )
                .position(x: geo.size.width * 0.5, y: padlockCenterY)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(OnboardingScript.readyLine) \(OnboardingScript.slideToLockGuide)")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: Text("ロックしてはじめる")) {
                    if !isLockedShut {
                        triggerLockSlamAndZoom()
                    }
                }

                // Clean downward prompt — zero rail/bar clutter
                VStack(spacing: 8) {
                    Spacer()

                    VStack(spacing: 6) {
                        Image(systemName: "chevron.compact.down")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(theme.accentText)
                            .offset(y: guideArrowBob ? 6 : 0)
                            .accessibilityHidden(true)

                        Text(OnboardingScript.slideToLockGuide)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(theme.lockSecondaryText)

                        Button {
                            if !isLockedShut {
                                triggerLockSlamAndZoom()
                            }
                        } label: {
                            Text("タップして始める")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(theme.accentText)
                                .padding(.horizontal, 16)
                                .frame(minHeight: theme.minTouchTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 32)
                }
                .opacity(isLockedShut ? 0 : uiFadeOut)
                .allowsHitTesting(!isLockedShut)
            }
            .scaleEffect(cameraScale, anchor: zoomAnchor)
            .opacity(reduceMotion ? (1.0 - activeZoom) : wholeOverlayFade)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        guard !isLockedShut else { return }
                        let dy = max(0, value.translation.height)
                        let progress = min(1.0, dy / 115.0)
                        lockDragProgress = progress

                        if progress >= 0.42 && !didPassMidHaptic {
                            didPassMidHaptic = true
                            lightTapHaptic()
                            LockSoundEngine.shared.play(.pinClick)
                        }

                        if progress >= 0.88 {
                            triggerLockSlamAndZoom()
                        }
                    }
                    .onEnded { _ in
                        guard !isLockedShut else { return }
                        if lockDragProgress >= 0.65 {
                            triggerLockSlamAndZoom()
                        } else {
                            didPassMidHaptic = false
                            withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.68)) {
                                lockDragProgress = 0
                            }
                        }
                    }
            )

        }
        .onAppear {
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                    guideArrowBob = true
                }
            }
        }
        .onDisappear {
            guideArrowBob = false
        }
    }

    func triggerLockSlamAndZoom() {
        guard !isLockedShut else { return }
        isLockedShut = true

        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        LockSoundEngine.shared.play(.lockSlam)

        withAnimation(reduceMotion ? nil : .spring(response: 0.16, dampingFraction: 0.60)) {
            lockDragProgress = 1.0
        }

        Task { @MainActor in
            if !reduceMotion {
                withAnimation(.easeOut(duration: 0.065)) {
                    bodyScaleX = 1.09
                    bodyScaleY = 0.90
                    bodyRecoilY = 16
                }
                try? await Task.sleep(for: .milliseconds(70))
                withAnimation(.spring(response: 0.24, dampingFraction: 0.60)) {
                    bodyScaleX = 1.0
                    bodyScaleY = 1.0
                    bodyRecoilY = 0
                }
                try? await Task.sleep(for: .milliseconds(180))
            } else {
                try? await Task.sleep(for: .milliseconds(150))
            }

            zoomStartDate = Date()
        }
    }

    func computeZoomProgress(at date: Date) -> CGFloat {
        guard let start = zoomStartDate else { return 0 }
        let duration: TimeInterval = reduceMotion ? 0.32 : 0.72
        let elapsed = max(0, date.timeIntervalSince(start))
        return CGFloat(min(1.0, elapsed / duration))
    }

    func finishOnboarding() {
        var profile = currentProfile
        profile.peakHour = diagnosis.peakHour
        profile.syncToAppGroupIfAvailable(themeID: theme.id.rawValue)
        zoomStartDate = nil
        onComplete(profile)
    }

}
