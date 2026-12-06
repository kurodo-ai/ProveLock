import SwiftUI

struct LaunchAnimationRequest: Identifiable, Equatable {
    let id = UUID()
    let isLocked: Bool
    let isAllClear: Bool
}

/// Non-observable playback flags so triggering haptics/zoom/finish inside a 120Hz TimelineView
/// never causes redundant SwiftUI body invalidations mid-animation.
private final class LaunchPlaybackState {
    var didFireLand = false
    var didFireSlam = false
    var didStartZoom = false
    var didFinish = false

    func reset() {
        didFireLand = false
        didFireSlam = false
        didStartZoom = false
        didFinish = false
    }
}

/// Dynamic character-driven 120Hz cold-launch choreography for ProveLock.
/// Engineered for locked 120fps on ProMotion displays:
/// - Zero offscreen `.compositingGroup()` / `.destinationOut` textures (pure even-odd vector hole)
/// - Zero per-frame parent `@Binding` mutations (single GPU-driven Core Animation zoom callback)
/// - Zero mid-flight `@State` writes or structural `if` view diffs
/// - Zero dynamic Gaussian shadows on moving elements.
struct LaunchAnimationView: View {
    let request: LaunchAnimationRequest
    let onStartZoomReveal: (Double) -> Void
    let onFinish: () -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var wordmarkSize: CGFloat = 27
    @ScaledMetric(relativeTo: .caption2) private var taglineSize: CGFloat = 11

    @State private var startDate: Date? = nil
    @State private var isPaused = false
    @State private var playback = LaunchPlaybackState()

    // Expressive 3-act character timing (1.24s total)
    private let landTime: Double = 0.34
    private let slamStartTime: Double = 0.39
    private let slamImpactTime: Double = 0.49
    private let zoomStartTime: Double = 0.68
    private var totalDuration: Double { reduceMotion ? 0.28 : 1.24 }

    var body: some View {
        TimelineView(.animation(paused: isPaused || startDate == nil)) { context in
            let elapsed = startDate.map { max(0, context.date.timeIntervalSince($0)) } ?? 0
            let _ = handleTimelineMilestones(elapsed: elapsed)
            content(elapsed: elapsed)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture {
            finishNow()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ProveLock 起動中")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("ダブルタップしてスキップ")
        .accessibilityAction(named: Text("スキップ")) {
            finishNow()
        }
        .onAppear {
            playback.reset()
            isPaused = false
            LockSoundEngine.shared.warmUp()
            Haptics.prepareInteractive()
            if scenePhase == .active {
                startDate = Date()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && startDate == nil && !playback.didFinish {
                startDate = Date()
            } else if phase == .background && !playback.didFinish {
                finishNow()
            }
        }
    }

    // MARK: - Zero-Invalidation Milestone Dispatch

    private func handleTimelineMilestones(elapsed: Double) {
        guard startDate != nil, !playback.didFinish else { return }

        if reduceMotion {
            if !playback.didStartZoom && elapsed >= 0.01 {
                playback.didStartZoom = true
                let dur = totalDuration
                DispatchQueue.main.async {
                    onStartZoomReveal(dur)
                }
            }
        } else {
            if !playback.didFireLand && elapsed >= landTime {
                playback.didFireLand = true
                Haptics.launchLanded()
            }
            if !playback.didFireSlam && elapsed >= slamImpactTime {
                playback.didFireSlam = true
                Haptics.lockSlammed()
            }
            if !playback.didStartZoom && elapsed >= zoomStartTime {
                playback.didStartZoom = true
                let zoomDuration = max(0.1, totalDuration - zoomStartTime)
                DispatchQueue.main.async {
                    onStartZoomReveal(zoomDuration)
                }
            }
        }

        if elapsed >= totalDuration {
            playback.didFinish = true
            DispatchQueue.main.async {
                isPaused = true
                onFinish()
            }
        }
    }

    private func finishNow() {
        guard !playback.didFinish else { return }
        playback.didFinish = true
        isPaused = true
        onFinish()
    }

    // MARK: - View Composition

    @ViewBuilder
    private func content(elapsed: Double) -> some View {
        if reduceMotion {
            reduceMotionView(elapsed: elapsed)
        } else {
            dynamicCharacterPortalView(elapsed: elapsed)
        }
    }

    private func reduceMotionView(elapsed: Double) -> some View {
        let p = min(1.0, elapsed / totalDuration)
        return ZStack {
            obsidianGradient
            VStack(spacing: 18) {
                LaunchHeroPadlock(
                    size: 168,
                    openAmount: 0,
                    isLockedShut: true,
                    mouthMode: .locked,
                    sheenProgress: 1.0
                )
                wordmarkBlock(ruleScale: 1.0, wordProgress: 1.0)
            }
        }
        .opacity(1.0 - p)
    }

    private var obsidianGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.055, green: 0.059, blue: 0.068),
                Color(red: 0.088, green: 0.090, blue: 0.106),
                Color(red: 0.048, green: 0.052, blue: 0.060)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: - 3-Act Dynamic Character Choreography

    private func dynamicCharacterPortalView(elapsed: Double) -> some View {
        GeometryReader { geo in
            let padlockSize: CGFloat = min(216, geo.size.width * 0.54)
            let centerX = geo.size.width * 0.5
            let padlockCenterY = geo.size.height * 0.46
            let shackleHoleCenterY = padlockCenterY - padlockSize * (0.5 - 0.315)
            let zoomAnchor = UnitPoint(
                x: 0.5,
                y: shackleHoleCenterY / max(1, geo.size.height)
            )

            let leapT = min(1.0, elapsed / landTime)
            let postLand = max(0.0, elapsed - landTime)
            let postSlam = max(0.0, elapsed - slamImpactTime)
            let isLockedShut = elapsed >= slamImpactTime

            // --- 1. Continuous 2D Position (Parabolic Arc -> Single-Wave Rebound -> Rock-Solid Center) ---
            let charOffsetX: CGFloat = {
                if elapsed < landTime {
                    let easeX = 1.0 - pow(1.0 - leapT, 2.6)
                    return CGFloat(-118.0 * (1.0 - easeX))
                } else if postLand < 0.24 {
                    let u = postLand / 0.24
                    return CGFloat(7.0 * sin(u * .pi) * pow(1.0 - u, 2.0))
                }
                return 0
            }()

            let charOffsetY: CGFloat = {
                if elapsed < landTime {
                    let oneMinus = 1.0 - leapT
                    let y = oneMinus * oneMinus * 190.0 + 2.0 * oneMinus * leapT * (-235.0)
                    return CGFloat(y)
                } else if postLand < 0.28 {
                    let u = postLand / 0.28
                    return CGFloat(13.0 * sin(u * 2.0 * .pi) * pow(1.0 - u, 2.2))
                }
                return 0
            }()

            // --- 2. Continuous 2D Tilt (Matches -14.0° cleanly across landTime) ---
            let bodyTiltDeg: Double = {
                if elapsed < landTime {
                    let smooth = leapT * leapT * (3.0 - 2.0 * leapT)
                    return 22.0 - 36.0 * smooth
                } else if postLand < 0.30 {
                    let u = postLand / 0.30
                    return -14.0 * cos(u * 1.5 * .pi) * pow(1.0 - u, 1.8)
                }
                return 0
            }()

            // --- 3. Continuous 3D Y-Axis Turn (Matches +14.0° cleanly across landTime -> 0°) ---
            let bodyTurnYDeg: Double = {
                if elapsed < landTime {
                    let ease = 1.0 - pow(1.0 - leapT, 2.4)
                    return -44.0 + 58.0 * ease
                } else if postLand < 0.26 {
                    let u = postLand / 0.26
                    return 14.0 * pow(1.0 - u, 2.8)
                }
                return 0
            }()

            // --- 4. Multiplicative Continuous Squash & Stretch (Zero Snap) ---
            let scalePair: (CGFloat, CGFloat) = {
                let baseScale = elapsed < landTime
                    ? (0.62 + 0.38 * (1.0 - pow(1.0 - leapT, 2.5)))
                    : 1.0
                let flightStretch = elapsed < landTime
                    ? sin(leapT * .pi) * 0.08
                    : 0.0
                let landPulse: Double = (postLand > 0.0 && postLand < 0.28)
                    ? sin((postLand / 0.28) * 2.0 * .pi) * pow(1.0 - postLand / 0.28, 2.0) * 0.13
                    : 0.0
                let slamPulse: Double = (postSlam > 0.0 && postSlam < 0.16)
                    ? sin((postSlam / 0.16) * .pi) * pow(1.0 - postSlam / 0.16, 1.4) * 0.065
                    : 0.0
                let sx = baseScale * (1.0 - flightStretch * 0.7) * (1.0 + landPulse) * (1.0 + slamPulse)
                let sy = baseScale * (1.0 + flightStretch) * (1.0 - landPulse) * (1.0 - slamPulse)
                return (CGFloat(sx), CGFloat(sy))
            }()

            // --- 5. Overlapping-Action Shackle Mechanics ---
            let shackleOpenAmount: CGFloat = {
                if elapsed < slamStartTime {
                    if elapsed < landTime {
                        return CGFloat(0.84 + 0.16 * sin(leapT * .pi * 0.65))
                    } else {
                        let lag = (elapsed - landTime) / max(0.01, slamStartTime - landTime)
                        return CGFloat(1.0 + 0.08 * sin(lag * .pi))
                    }
                } else if elapsed < slamImpactTime {
                    let sT = (elapsed - slamStartTime) / max(0.01, slamImpactTime - slamStartTime)
                    return CGFloat(1.0 * (1.0 - pow(sT, 3.0)))
                }
                return 0
            }()

            let mouthMode: LaunchMouthMode = {
                if isLockedShut {
                    return .locked
                } else if elapsed < landTime {
                    return .leaping
                } else {
                    return .poised
                }
            }()

            let sheenT = max(0.0, min(1.0, postSlam / 0.20))
            let sheenProgress = CGFloat(1.0 - pow(1.0 - sheenT, 2.2))
            let impactFlash = isLockedShut && postSlam < 0.22
                ? pow(1.0 - postSlam / 0.22, 1.8)
                : 0.0

            let wordT = max(0.0, min(1.0, (elapsed - (slamImpactTime - 0.03)) / 0.18))
            let wordEase = CGFloat(1.0 - pow(1.0 - wordT, 3.4))
            let ruleScale: CGFloat = isLockedShut
                ? CGFloat(1.0 - pow(1.0 - min(1.0, postSlam / 0.16), 3.2))
                : 0.0

            let heightAboveFloor = max(0.0, Double(-charOffsetY))
            let shadowPresence = elapsed < landTime ? Double(min(1.0, leapT * 1.4)) : 1.0
            let shadowScale = CGFloat(max(0.35, 1.0 - heightAboveFloor / 260.0))
            let shadowOpacity = 0.52 * shadowPresence * max(0.20, 1.0 - heightAboveFloor / 240.0)

            // --- ACT 3 (0.68 - 1.24s): Pure GPU Exponential Dolly Through Even-Odd Vector Hole ---
            let zoomDur = max(0.1, totalDuration - zoomStartTime)
            let z = max(0.0, min(1.0, (elapsed - zoomStartTime) / zoomDur))
            let zSmooth = z < 0.5
                ? 8.0 * pow(z, 4.0)
                : 1.0 - pow(-2.0 * z + 2.0, 4.0) / 2.0
            let portalCameraScale = CGFloat(pow(19.0, zSmooth))
            let diveRollDeg = -6.0 * sin(z * .pi)
            let portalOpenAlpha = min(1.0, z / 0.10)
            let uiFadeOut = CGFloat(max(0.0, 1.0 - pow(min(1.0, z / 0.22), 1.6)))
            let wholeOverlayFade = CGFloat(z > 0.76 ? max(0.0, 1.0 - (z - 0.76) / 0.24) : 1.0)
            let archGlintAlpha = z > 0.02 && z < 0.52
                ? sin(min(1.0, (z - 0.02) / 0.50) * .pi) * 0.85
                : 0.0

            let spotlightStrength = min(1.0, 0.35 + 0.65 * (1.0 - pow(1.0 - leapT, 2.0)))
            let stageHole = LaunchStageWithArchHoleShape(
                padlockSize: padlockSize,
                padlockCenterY: padlockCenterY
            )

            ZStack {
                // Seamless backdrop behind the vector hole (100% pixel-identical gradient before dive,
                // fades to 0 during z = 0..0.10 to open the live Home screen cleanly with zero offscreen buffer)
                ZStack {
                    obsidianGradient
                    RadialGradient(
                        colors: [
                            theme.mascotGold.opacity(0.22),
                            theme.mascotGoldShadow.opacity(0.07),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.45),
                        startRadius: 12,
                        endRadius: 280
                    )
                    .opacity(spotlightStrength)
                    RadialGradient(
                        colors: [
                            theme.mascotGold.opacity(0.26),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.45),
                        startRadius: 14,
                        endRadius: 290
                    )
                    .opacity(impactFlash)
                }
                .opacity(1.0 - portalOpenAlpha)

                // Single-pass vector dark stage with transparent shackle arch window (ZERO offscreen compositingGroup!)
                stageHole
                    .fill(obsidianGradient, style: FillStyle(eoFill: true))

                // Warm machined brass spotlight masked cleanly to the same even-odd stage
                stageHole
                    .fill(
                        RadialGradient(
                            colors: [
                                theme.mascotGold.opacity(0.22),
                                theme.mascotGoldShadow.opacity(0.07),
                                Color.clear
                            ],
                            center: UnitPoint(x: 0.5, y: 0.45),
                            startRadius: 12,
                            endRadius: 280
                        ),
                        style: FillStyle(eoFill: true)
                    )
                    .opacity(spotlightStrength)

                // Impact warm glow flash (even-odd vector, zero offscreen texture)
                stageHole
                    .fill(
                        RadialGradient(
                            colors: [
                                theme.mascotGold.opacity(0.26),
                                Color.clear
                            ],
                            center: UnitPoint(x: 0.5, y: 0.45),
                            startRadius: 14,
                            endRadius: 290
                        ),
                        style: FillStyle(eoFill: true)
                    )
                    .opacity(impactFlash)

                // Curved speed-arc sweep trailing the character's leap
                LaunchLeapArcTrail(
                    progress: min(1.0, elapsed / (landTime + 0.14)),
                    center: CGPoint(x: centerX, y: padlockCenterY),
                    brassColor: theme.mascotGold,
                    steelColor: theme.mascotShackle
                )
                .opacity(elapsed < landTime + 0.14 ? Double(uiFadeOut) : 0.0)

                // Ground shadow tracking flight & landing
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [Color.black.opacity(0.75), Color.clear],
                            center: .center,
                            startRadius: 4,
                            endRadius: padlockSize * 0.42
                        )
                    )
                    .frame(width: padlockSize * 0.72, height: padlockSize * 0.16)
                    .scaleEffect(x: shadowScale, y: shadowScale)
                    .position(
                        x: centerX + charOffsetX * 0.92,
                        y: padlockCenterY + padlockSize * 0.43
                    )
                    .opacity(shadowOpacity * Double(uiFadeOut))

                // Crisp machined brass shock ring expanding right at shackle lock-in
                LaunchPrecisionRing(
                    progress: isLockedShut ? min(1.0, postSlam / 0.38) : 0.0,
                    center: CGPoint(x: centerX, y: padlockCenterY - padlockSize * 0.02),
                    padlockSize: padlockSize,
                    brassColor: theme.mascotGold
                )
                .opacity((isLockedShut && postSlam < 0.38) ? Double(uiFadeOut) : 0.0)

                // Glowing brass rim along the arch doorway during portal dive
                LaunchShackleCutoutShape()
                    .stroke(theme.mascotGold, lineWidth: 2.2)
                    .frame(width: padlockSize, height: padlockSize)
                    .position(x: centerX, y: padlockCenterY)
                    .opacity(archGlintAlpha)

                // Living, expressive ProveLock Mascot Character
                LaunchHeroPadlock(
                    size: padlockSize,
                    openAmount: shackleOpenAmount,
                    isLockedShut: isLockedShut,
                    mouthMode: mouthMode,
                    sheenProgress: sheenProgress
                )
                .scaleEffect(x: scalePair.0, y: scalePair.1, anchor: .bottom)
                .rotationEffect(.degrees(bodyTiltDeg), anchor: .center)
                .rotation3DEffect(
                    .degrees(bodyTurnYDeg),
                    axis: (x: 0, y: 1, z: 0),
                    perspective: 0.45
                )
                .position(
                    x: centerX + charOffsetX,
                    y: padlockCenterY + charOffsetY
                )

                // Bold PROVELOCK wordmark punching in cleanly on lock-in
                wordmarkBlock(
                    ruleScale: ruleScale,
                    wordProgress: wordEase
                )
                .position(x: centerX, y: padlockCenterY + padlockSize * 0.62)
                .opacity(uiFadeOut)
            }
            .rotationEffect(.degrees(diveRollDeg), anchor: zoomAnchor)
            .scaleEffect(portalCameraScale, anchor: zoomAnchor)
            .opacity(wholeOverlayFade)
        }
    }

    private func wordmarkBlock(
        ruleScale: CGFloat,
        wordProgress: CGFloat
    ) -> some View {
        VStack(spacing: 10) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [.clear, theme.mascotGold.opacity(0.95), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 156, height: 1.5)
                .scaleEffect(x: max(0.001, ruleScale), y: 1.0)
                .opacity(ruleScale > 0.01 ? 1.0 : 0.0)

            Text("PROVELOCK")
                .font(.system(size: min(wordmarkSize, 40), weight: .black, design: .default))
                .fontWidth(.condensed)
                .tracking(7.6 - 2.8 * wordProgress)
                .foregroundStyle(Color.white.opacity(0.96))
                .offset(y: (1.0 - wordProgress) * 14.0)
                .opacity(wordProgress)

            Text(request.isLocked ? "LOCKED IN" : (request.isAllClear ? "ALL CLEAR" : "PROVE TO UNLOCK"))
                .font(.system(size: min(taglineSize, 18), weight: .bold, design: .default))
                .tracking(2.8)
                .foregroundStyle(
                    request.isLocked
                        ? theme.mascotGold.opacity(0.92)
                        : Color.white.opacity(0.58)
                )
                .offset(y: (1.0 - wordProgress) * 8.0)
                .opacity(wordProgress)
        }
    }
}

// MARK: - Single-Pass Even-Odd Stage Shape (Zero Offscreen Texture Allocation)

private struct LaunchStageWithArchHoleShape: Shape {
    let padlockSize: CGFloat
    let padlockCenterY: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Oversize outer stage slightly so -6° camera roll never reveals an edge sliver
        path.addRect(rect.insetBy(dx: -80, dy: -80))

        let originX = rect.midX - padlockSize * 0.5
        let originY = padlockCenterY - padlockSize * 0.5
        let holeRect = CGRect(x: originX, y: originY, width: padlockSize, height: padlockSize)
        path.addPath(LaunchShackleCutoutShape().path(in: holeRect))
        return path
    }
}

// MARK: - Curved Parabolic Motion-Arc Trail

private struct LaunchLeapArcTrail: View {
    let progress: Double
    let center: CGPoint
    let brassColor: Color
    let steelColor: Color

    var body: some View {
        Canvas { ctx, _ in
            let head = min(1.0, progress * 1.45)
            let tail = max(0.0, progress * 1.35 - 0.42)
            let fade = sin(min(1.0, progress) * .pi)
            guard head > tail + 0.01, fade > 0.01 else { return }

            func arcPath(offsetX: CGFloat, offsetY: CGFloat) -> Path {
                var p = Path()
                let steps = 16
                for i in 0...steps {
                    let frac = tail + (head - tail) * Double(i) / Double(steps)
                    let t = min(1.0, frac)
                    let easeX = 1.0 - pow(1.0 - t, 2.6)
                    let x = center.x + CGFloat(-118.0 * (1.0 - easeX)) + offsetX
                    let om = 1.0 - t
                    let y = center.y + CGFloat(om * om * 190.0 + 2.0 * om * t * (-235.0)) + offsetY
                    if i == 0 {
                        p.move(to: CGPoint(x: x, y: y))
                    } else {
                        p.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                return p
            }

            ctx.stroke(
                arcPath(offsetX: -14, offsetY: 16),
                with: .color(brassColor.opacity(0.42 * fade)),
                style: StrokeStyle(lineWidth: 3.0, lineCap: .round, lineJoin: .round)
            )
            ctx.stroke(
                arcPath(offsetX: 12, offsetY: -22),
                with: .color(steelColor.opacity(0.28 * fade)),
                style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
            )
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Single Crisp Machined Brass Detent Ring

private struct LaunchPrecisionRing: View {
    let progress: Double
    let center: CGPoint
    let padlockSize: CGFloat
    let brassColor: Color

    var body: some View {
        Canvas { ctx, _ in
            guard progress > 0.001, progress < 0.999 else { return }
            let easeOut = 1.0 - pow(1.0 - progress, 4.0)
            let fade = pow(max(0.0, 1.0 - progress), 1.6)
            let radius = padlockSize * (0.38 + 0.66 * CGFloat(easeOut))
            let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

            ctx.stroke(
                Path(ellipseIn: rect),
                with: .color(brassColor.opacity(0.68 * fade)),
                lineWidth: max(0.8, 2.4 * CGFloat(fade))
            )
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Expressive ProveLock Hero Padlock Mascot

private enum LaunchMouthMode {
    case leaping
    case poised
    case locked
}

private struct LaunchHeroPadlock: View {
    let size: CGFloat
    let openAmount: CGFloat
    let isLockedShut: Bool
    let mouthMode: LaunchMouthMode
    let sheenProgress: CGFloat

    @Environment(\.appTheme) private var theme

    var body: some View {
        let scale = size / 1000.0
        let bodyWidth = 620 * scale
        let bodyHeight = 470 * scale
        let cornerRadius = 88 * scale
        let bandHeight = 78 * scale
        let bodyShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            LaunchShackleShape()
                .stroke(
                    theme.mascotShackle,
                    style: StrokeStyle(
                        lineWidth: 80 * scale,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
                .frame(width: size, height: size)
                .rotationEffect(
                    .degrees(24.0 * Double(openAmount)),
                    anchor: UnitPoint(x: 0.665, y: 0.425)
                )
                .offset(
                    x: 8 * scale * openAmount,
                    y: -64 * scale * openAmount
                )

            ZStack(alignment: .bottom) {
                bodyShape
                    .fill(
                        LinearGradient(
                            colors: [
                                theme.mascotGold.opacity(1.0),
                                theme.mascotGold,
                                theme.mascotGoldShadow.opacity(0.92)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Rectangle()
                    .fill(theme.mascotGoldShadow)
                    .frame(height: bandHeight)

                let sheenVisible = isLockedShut && sheenProgress > 0.01 && sheenProgress < 0.99
                let sweepX = (sheenProgress * 2.2 - 1.1) * bodyWidth
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(0.45), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: bodyWidth * 0.34, height: bodyHeight * 1.6)
                    .rotationEffect(.degrees(22))
                    .offset(x: sweepX, y: -bodyHeight * 0.2)
                    .opacity(sheenVisible ? 1.0 : 0.0)
            }
            .frame(width: bodyWidth, height: bodyHeight)
            .clipShape(bodyShape)
            .overlay(
                bodyShape
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 1.5 * scale * 6)
            )
            .offset(y: 120 * scale)

            LaunchMouthShape(mode: mouthMode)
                .stroke(
                    theme.mascotMouth,
                    style: StrokeStyle(lineWidth: 28 * scale, lineCap: .round)
                )
                .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
    }
}

private struct LaunchShackleShape: Shape {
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

private struct LaunchShackleCutoutShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 1000.0
        let ox = rect.minX
        let oy = rect.minY
        var path = Path()
        path.move(to: CGPoint(x: ox + 374 * s, y: oy + 392 * s))
        path.addLine(to: CGPoint(x: ox + 374 * s, y: oy + 315 * s))
        path.addArc(
            center: CGPoint(x: ox + 500 * s, y: oy + 315 * s),
            radius: 126 * s,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: ox + 626 * s, y: oy + 392 * s))
        path.closeSubpath()
        return path
    }
}

private struct LaunchMouthShape: Shape {
    let mode: LaunchMouthMode

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 1000.0
        var path = Path()
        switch mode {
        case .leaping:
            path.move(to: CGPoint(x: 444 * s, y: 572 * s))
            path.addQuadCurve(
                to: CGPoint(x: 556 * s, y: 572 * s),
                control: CGPoint(x: 500 * s, y: 626 * s)
            )
        case .poised:
            path.move(to: CGPoint(x: 452 * s, y: 580 * s))
            path.addQuadCurve(
                to: CGPoint(x: 548 * s, y: 580 * s),
                control: CGPoint(x: 500 * s, y: 604 * s)
            )
        case .locked:
            path.move(to: CGPoint(x: 440 * s, y: 586 * s))
            path.addLine(to: CGPoint(x: 560 * s, y: 586 * s))
        }
        return path
    }
}
