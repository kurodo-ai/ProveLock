import SwiftUI

/// Payload for the high-impact proof unlock peak cut-in.
struct UnlockCelebration: Identifiable, Equatable {
    let id = UUID()
    let todoTitle: String
    let completedCount: Int
    let totalCount: Int
    var escapedCount: Int = 0
    let streak: Int
    let allClear: Bool
    let isPreview: Bool
}

/// Tactile segmented physical gauge representing today's real To-Do achievement and escapes.
struct DailyLockGauge: View {
    let completedCount: Int
    let totalCount: Int
    var escapedCount: Int = 0
    var usedDayEscape: Bool = false
    var onDarkBackdrop: Bool = false

    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var clampedTotal: Int { max(1, totalCount) }
    private var clampedCompleted: Int { min(clampedTotal, max(0, completedCount)) }
    private var clampedEscaped: Int { min(max(0, clampedTotal - clampedCompleted), max(0, escapedCount)) }
    private var remaining: Int { max(0, clampedTotal - clampedCompleted - clampedEscaped) }
    private var isAllClean: Bool { remaining == 0 && clampedEscaped == 0 && !usedDayEscape }

    private var statusText: String {
        if usedDayEscape {
            return "リタイアで解除済み"
        } else if isAllClean {
            return "全ロック解除済み"
        } else if remaining == 0 {
            return "今日の予定終了"
        } else if remaining == 1 && clampedEscaped == 0 {
            return "あと1件で全開"
        } else {
            return "残り \(remaining)件"
        }
    }

    private var counterText: String {
        if clampedEscaped > 0 {
            return "\(clampedCompleted) / \(clampedTotal) 達成 · リタイア \(clampedEscaped)"
        }
        return "\(clampedCompleted) / \(clampedTotal) 達成"
    }

    private var statusColor: Color {
        if onDarkBackdrop {
            if isAllClean { return theme.mascotGold }
            if usedDayEscape || (remaining == 0 && clampedEscaped > 0) { return theme.warning }
            return Color.white.opacity(0.86)
        } else {
            if isAllClean { return theme.accentText }
            if usedDayEscape || (remaining == 0 && clampedEscaped > 0) { return theme.warning }
            return theme.lockSecondaryText
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusText)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(statusColor)
                    Text(counterText)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(onDarkBackdrop ? Color.white : theme.lockInk)
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(statusText)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(statusColor)
                    Spacer(minLength: 8)
                    Text(counterText)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(onDarkBackdrop ? Color.white : theme.lockInk)
                }
            }

            // Physical machined segments: achieved = accent/gold, escaped = muted warning, unresolved = track
            if clampedTotal <= 12 {
                HStack(spacing: 6) {
                    ForEach(0..<clampedTotal, id: \.self) { index in
                        let fillColor: Color = {
                            if index < clampedCompleted {
                                return isAllClean ? theme.mascotGold : theme.accent
                            } else if index < clampedCompleted + clampedEscaped {
                                return theme.warning.opacity(onDarkBackdrop ? 0.72 : 0.55)
                            } else {
                                return onDarkBackdrop ? Color.white.opacity(0.18) : theme.lockSurfaceBorder.opacity(0.85)
                            }
                        }()
                        Capsule()
                            .fill(fillColor)
                            .frame(height: 8)
                            .animation(
                                reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.72),
                                value: clampedCompleted
                            )
                    }
                }
            } else {
                GeometryReader { geo in
                    let ratio = CGFloat(clampedCompleted) / CGFloat(clampedTotal)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(onDarkBackdrop ? Color.white.opacity(0.18) : theme.lockSurfaceBorder.opacity(0.85))
                        Capsule()
                            .fill(isAllClean ? theme.mascotGold : theme.accent)
                            .frame(width: max(clampedCompleted > 0 ? 8 : 0, geo.size.width * ratio))
                            .animation(
                                reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.72),
                                value: clampedCompleted
                            )
                    }
                }
                .frame(height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            clampedEscaped > 0
                ? "今日の達成状況、\(clampedTotal)件中\(clampedCompleted)件達成、\(clampedEscaped)件リタイア、\(statusText)"
                : "今日の達成状況、\(clampedTotal)件中\(clampedCompleted)件達成、\(statusText)"
        )
    }
}

/// Crisp machined brass sparks, diamond glints, and warm release flash driven directly by display vsync.
/// Using TimelineView + Canvas eliminates SwiftUI same-tick state coalescing and guarantees butter-smooth 120Hz motion.
private struct AllClearImpactCanvasView: View {
    let impactStartDate: Date?
    let brassColor: Color
    let accentColor: Color

    private struct EmberSpec {
        let angleDeg: Double
        let distanceFactor: CGFloat
        let length: CGFloat
        let width: CGFloat
        let isDiamond: Bool
        let useAccent: Bool
        let gravity: CGFloat
    }

    private static let specs: [EmberSpec] = [
        .init(angleDeg: -82, distanceFactor: 0.92, length: 14, width: 3.0, isDiamond: false, useAccent: false, gravity: 18),
        .init(angleDeg: -56, distanceFactor: 1.05, length: 8,  width: 8.0, isDiamond: true,  useAccent: false, gravity: 24),
        .init(angleDeg: -34, distanceFactor: 0.84, length: 16, width: 2.8, isDiamond: false, useAccent: true,  gravity: 22),
        .init(angleDeg: -12, distanceFactor: 1.00, length: 7,  width: 7.0, isDiamond: true,  useAccent: false, gravity: 26),
        .init(angleDeg:  14, distanceFactor: 0.88, length: 13, width: 2.6, isDiamond: false, useAccent: false, gravity: 30),
        .init(angleDeg:  38, distanceFactor: 0.98, length: 7,  width: 7.0, isDiamond: true,  useAccent: true,  gravity: 28),
        .init(angleDeg:  68, distanceFactor: 0.78, length: 12, width: 2.6, isDiamond: false, useAccent: false, gravity: 32),
        .init(angleDeg: 112, distanceFactor: 0.80, length: 12, width: 2.6, isDiamond: false, useAccent: false, gravity: 32),
        .init(angleDeg: 142, distanceFactor: 0.98, length: 7,  width: 7.0, isDiamond: true,  useAccent: true,  gravity: 28),
        .init(angleDeg: 166, distanceFactor: 0.88, length: 13, width: 2.6, isDiamond: false, useAccent: false, gravity: 30),
        .init(angleDeg: 192, distanceFactor: 1.00, length: 7,  width: 7.0, isDiamond: true,  useAccent: false, gravity: 26),
        .init(angleDeg: 214, distanceFactor: 0.84, length: 16, width: 2.8, isDiamond: false, useAccent: true,  gravity: 22),
        .init(angleDeg: 236, distanceFactor: 1.05, length: 8,  width: 8.0, isDiamond: true,  useAccent: false, gravity: 24),
        .init(angleDeg: 262, distanceFactor: 0.92, length: 14, width: 3.0, isDiamond: false, useAccent: false, gravity: 18),
        .init(angleDeg: -115, distanceFactor: 0.72, length: 6, width: 6.0, isDiamond: true,  useAccent: false, gravity: 16),
        .init(angleDeg: -65,  distanceFactor: 0.72, length: 6, width: 6.0, isDiamond: true,  useAccent: false, gravity: 16),
        .init(angleDeg:  25,  distanceFactor: 0.68, length: 10, width: 2.2, isDiamond: false, useAccent: true, gravity: 24),
        .init(angleDeg: 155,  distanceFactor: 0.68, length: 10, width: 2.2, isDiamond: false, useAccent: true, gravity: 24),
    ]

    var body: some View {
        TimelineView(.animation(paused: impactStartDate == nil)) { context in
            Canvas { ctx, size in
                guard let impactStartDate else { return }
                let elapsed = context.date.timeIntervalSince(impactStartDate)
                guard elapsed >= 0 else { return }

                // 1. Soft warm brass flash with smooth 40ms ramp-in and cubic decay (no single-frame strobe)
                let flashDur: TimeInterval = 0.42
                if elapsed < flashDur {
                    let attack = min(1.0, elapsed / 0.040)
                    let decayU = max(0.0, (elapsed - 0.040) / (flashDur - 0.040))
                    let decay = pow(1.0 - min(decayU, 1.0), 2.4)
                    let flashAlpha = 0.20 * attack * decay
                    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(brassColor.opacity(flashAlpha)))
                }

                // 2. 18 metallic sparks & diamonds erupting smoothly from the lock center
                let emberDur: TimeInterval = 1.12
                guard elapsed < emberDur else { return }
                let u = min(max(elapsed / emberDur, 0), 1)
                let eased = 1.0 - pow(1.0 - u, 2.7)
                let p = CGFloat(eased)

                // Smooth 40ms fade-in as sparks emerge from the lock, then soft fade-out in the second half
                let fadeIn = min(1.0, elapsed / 0.040)
                let fadeOut = u < 0.45 ? 1.0 : pow(1.0 - (u - 0.45) / 0.55, 1.5)
                let alpha = fadeIn * fadeOut

                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5 - 48)
                let maxR = min(size.width, size.height) * 0.46

                for (idx, spec) in Self.specs.enumerated() {
                    let rad = spec.angleDeg * .pi / 180.0
                    let r = maxR * spec.distanceFactor * (0.14 + 0.86 * p)
                    let px = center.x + CGFloat(cos(rad)) * r
                    let py = center.y + CGFloat(sin(rad)) * r + spec.gravity * CGFloat(u * u)
                    let scale = 1.0 - 0.36 * CGFloat(u)
                    let fill = spec.useAccent ? accentColor : (idx.isMultiple(of: 3) ? Color.white : brassColor)

                    var itemCtx = ctx
                    itemCtx.translateBy(x: px, y: py)
                    itemCtx.scaleBy(x: scale, y: scale)

                    if spec.isDiamond {
                        itemCtx.rotate(by: .degrees(45.0 + u * 95.0))
                        let rect = CGRect(x: -spec.width * 0.5, y: -spec.width * 0.5, width: spec.width, height: spec.width)
                        itemCtx.fill(Path(rect), with: .color(fill.opacity(alpha)))
                    } else {
                        itemCtx.rotate(by: .degrees(spec.angleDeg))
                        let w = spec.length * (1.0 - 0.35 * CGFloat(u))
                        let h = spec.width
                        let rect = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
                        itemCtx.fill(Path(roundedRect: rect, cornerRadius: h * 0.5), with: .color(fill.opacity(alpha)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Full-screen peak unlock cut-in ("UNLOCKED" / "ALL CLEAR").
/// Auto-dismisses cleanly and can be tapped away instantly so repeat use never feels blocked.
struct UnlockCelebrationOverlayView: View {
    let celebration: UnlockCelebration
    let onDismiss: () -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 44

    @State private var revealed = false
    @State private var popped = false
    @State private var badgePopped = false
    @State private var impactStartDate: Date?
    @State private var auraScale: CGFloat = 0.58
    @State private var auraOpacity: Double = 0
    @State private var ruleScaleX: CGFloat = 0.01
    @State private var gaugeShownCount = 0
    @State private var replayCount = 0

    var body: some View {
        ZStack {
            // Deep locked-in metallic scrim so the brass padlock and typography punch cleanly
            Color.black.opacity(revealed ? (celebration.allClear ? 0.84 : 0.78) : 0.0)
                .ignoresSafeArea()
                .background(.ultraThinMaterial.opacity(revealed ? 0.85 : 0.0))

            // Warm machined brass spotlight aura behind the padlock on ALL CLEAR (always mounted for GPU opacity/scale interpolation)
            if celebration.allClear {
                RadialGradient(
                    colors: [
                        theme.mascotGold.opacity(0.38),
                        theme.mascotGoldShadow.opacity(0.15),
                        Color.clear
                    ],
                    center: .center,
                    startRadius: 16,
                    endRadius: 240
                )
                .scaleEffect(auraScale)
                .opacity(auraOpacity)
                .offset(y: -48)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }

            // Continuous 120Hz brass flash + 18 metallic embers erupting smoothly at 500ms on ALL CLEAR
            if celebration.allClear && !reduceMotion {
                AllClearImpactCanvasView(
                    impactStartDate: impactStartDate,
                    brassColor: theme.mascotGold,
                    accentColor: theme.accent
                )
                .ignoresSafeArea()
            }

            VStack(spacing: 24) {
                Spacer(minLength: 24)

                PadlockMascotView(
                    expression: .unlockedProof,
                    size: celebration.allClear ? 190 : 174,
                    animate: true,
                    isDecorative: false,
                    interactive: true,
                    celebrationIntensity: celebration.allClear ? .allClear : .standard,
                    replayTrigger: replayCount
                )
                .frame(width: celebration.allClear ? 190 : 174, height: celebration.allClear ? 190 : 174)

                VStack(spacing: 10) {
                    Text(celebration.allClear ? "ALL CLEAR" : "UNLOCKED")
                        .font(.system(size: min(headlineSize, 54), weight: .heavy, design: .default))
                        .fontWidth(.condensed)
                        .tracking(celebration.allClear ? 3.8 : 3.0)
                        .foregroundStyle(celebration.allClear ? theme.mascotGold : Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    // Crisp expanding brass precision divider rule on ALL CLEAR
                    if celebration.allClear {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [.clear, theme.mascotGold.opacity(0.9), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 180, height: 2)
                            .scaleEffect(x: reduceMotion ? 1.0 : ruleScaleX, y: 1.0)
                    }

                    Text(celebration.allClear ? "今日のロック全解除" : "「\(celebration.todoTitle)」証明クリア")
                        .font(.headline)
                        .foregroundStyle(Color.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    if celebration.streak > 0 {
                        HStack(spacing: 6) {
                            Image(systemName: "flame.fill")
                            Text("\(celebration.streak)日連続達成")
                                .monospacedDigit()
                        }
                        .font(.footnote.weight(.bold))
                        .tracking(0.6)
                        .foregroundStyle(theme.mascotGold)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(theme.mascotGold.opacity(0.14))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(theme.mascotGold.opacity(0.55), lineWidth: 1)
                        )
                        .padding(.top, 4)
                        .opacity(badgePopped ? 1 : 0)
                        .scaleEffect(badgePopped || reduceMotion ? 1.0 : 0.86)
                    }
                }
                .opacity(popped ? 1 : 0)
                .scaleEffect(popped || reduceMotion ? 1.0 : 0.90)
                .offset(y: popped || reduceMotion ? 0 : 12)

                if celebration.totalCount > 0 {
                    DailyLockGauge(
                        completedCount: gaugeShownCount,
                        totalCount: celebration.totalCount,
                        escapedCount: celebration.escapedCount,
                        onDarkBackdrop: true
                    )
                    .padding(.horizontal, 28)
                    .padding(.top, 6)
                    .opacity(revealed ? 1 : 0)
                }

                Spacer(minLength: 24)

                Text(celebration.isPreview ? "タップして閉じる（DEBUGプレビュー）" : "タップして閉じる")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .padding(.bottom, 16)
                    .opacity(revealed ? 1 : 0)
            }
            .padding(.horizontal, 24)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onDismiss()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("ダブルタップして閉じます")
        .accessibilityAction(named: Text("閉じる")) {
            onDismiss()
        }
        .task(id: celebration.id) {
            gaugeShownCount = max(0, celebration.completedCount - 1)
            withAnimation(.easeOut(duration: 0.18)) {
                revealed = true
            }

            if reduceMotion {
                popped = true
                badgePopped = true
                auraOpacity = celebration.allClear ? 0.8 : 0
                auraScale = 1.0
                gaugeShownCount = celebration.completedCount
                try? await Task.sleep(for: .milliseconds(1600))
            } else {
                // During 0.5s anticipation on ALL CLEAR, build a quiet low brass glow behind the coiling lock
                if celebration.allClear {
                    withAnimation(.easeIn(duration: 0.46)) {
                        auraOpacity = 0.42
                        auraScale = 0.78
                    }
                }

                // Wait for exact 500ms shackle spring release!
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }

                withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) {
                    popped = true
                }

                if celebration.allClear {
                    // Trigger continuous 120Hz flash + embers + smooth spotlight bloom + expanding gold rule
                    impactStartDate = Date()

                    withAnimation(.spring(response: 0.54, dampingFraction: 0.76)) {
                        auraOpacity = 1.0
                        auraScale = 1.16
                    }

                    withAnimation(.easeOut(duration: 0.44)) {
                        ruleScaleX = 1.0
                    }
                }

                try? await Task.sleep(for: .milliseconds(110))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.36, dampingFraction: 0.58)) {
                    badgePopped = true
                }

                try? await Task.sleep(for: .milliseconds(70))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.42, dampingFraction: 0.70)) {
                    gaugeShownCount = celebration.completedCount
                }

                if celebration.allClear {
                    try? await Task.sleep(for: .milliseconds(1150))
                    guard !Task.isCancelled else { return }
                    impactStartDate = nil
                    try? await Task.sleep(for: .milliseconds(1350))
                } else {
                    try? await Task.sleep(for: .milliseconds(1900))
                }
            }
            guard !Task.isCancelled else { return }
            onDismiss()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isModal)
    }
}

extension View {
    func unlockCelebrationOverlay(
        _ celebration: Binding<UnlockCelebration?>
    ) -> some View {
        overlay {
            if let current = celebration.wrappedValue {
                UnlockCelebrationOverlayView(celebration: current) {
                    withAnimation(.easeOut(duration: 0.18)) {
                        celebration.wrappedValue = nil
                    }
                }
                .transition(.opacity)
                .zIndex(99)
            }
        }
    }
}
