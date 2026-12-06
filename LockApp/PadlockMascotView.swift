import SwiftUI

/// Eyeless brass padlock mascot rendered purely in SwiftUI vector shapes.
/// Conveys state through physical shackle mechanics, squash-and-stretch recoil,
/// metallic brass sheen, crisp geometric shockwave sparks, and mouth shape—never eyes.
struct PadlockMascotView: View {
    enum Expression: Equatable {
        case welcome
        case notScheduled
        case notYetLocked
        case locked
        case timerRunning
        case judging
        case rejected
        case escapeWaiting
        case unlockedProof
        case unlockedEscape

        var targetOpenAmount: CGFloat {
            switch self {
            case .unlockedProof:
                return 1.0
            case .notScheduled:
                return 0.90
            case .unlockedEscape:
                return 0.80
            case .welcome:
                // Partially open welcoming posture, visually distinct from holiday `.notScheduled`
                return 0.52
            case .notYetLocked, .locked, .timerRunning, .judging, .rejected, .escapeWaiting:
                return 0.0
            }
        }

        var isClosedPosture: Bool {
            targetOpenAmount <= 0.05
        }

        var bodyTiltDegrees: Double {
            switch self {
            case .rejected: return -5.0
            default: return 0.0
            }
        }

        var accessibilityLabel: String {
            switch self {
            case .welcome: return "少し開いた南京錠のマスコット"
            case .notScheduled: return "リラックスして開いている南京錠"
            case .notYetLocked: return "待機している南京錠"
            case .locked: return "しっかり閉じている南京錠"
            case .timerRunning: return "集中して見守る南京錠"
            case .judging: return "確認中の南京錠"
            case .rejected: return "首をかしげる南京錠"
            case .escapeWaiting: return "むすっと閉じている南京錠"
            case .unlockedProof: return "勢いよく解錠された真鍮の南京錠"
            case .unlockedEscape: return "静かに開いた南京錠"
            }
        }
    }

    let expression: Expression
    var size: CGFloat = 120
    var animate: Bool = true
    var isDecorative: Bool = true
    enum CelebrationIntensity: Equatable {
        case standard
        case allClear
    }

    /// Enables tactile tap response: rattle resistance when locked, spring hop + sheen when unlocked.
    var interactive: Bool = false
    /// Scales the unlock burst & anticipation energy (`.allClear` adds charge ring, double shockwave, 12-tier sparks, and double sheen).
    var celebrationIntensity: CelebrationIntensity = .standard
    enum SpeechMouthFrame: Equatable, Sendable {
        case resting
        case closed
        case smallOpen
        case mediumOpen
    }

    /// Increment to replay the focal unlock/state choreography deterministically.
    var replayTrigger: Int = 0
    /// Stop-motion lip-sync frame driven by typewriter speech; `.resting` displays the normal expression mouth.
    var speechFrame: SpeechMouthFrame = .resting

    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Mechanical state
    @State private var openAmount: CGFloat = 0
    @State private var scaleX: CGFloat = 1.0
    @State private var scaleY: CGFloat = 1.0
    @State private var impulseOffsetX: CGFloat = 0
    @State private var impulseOffsetY: CGFloat = 0
    @State private var impulseRotation: Double = 0
    @State private var mouthScale: CGFloat = 1.0
    @State private var isAnticipatingUnlock: Bool = false

    // Material & energy effects (timestamp-driven TimelineView + Canvas for tear-free 120Hz motion)
    @State private var sheenStartDate: Date?
    @State private var sheenDuration: TimeInterval = 0.48
    @State private var sheenPeakOpacity: Double = 0.85
    @State private var burstStartDate: Date?
    @State private var chargeRingScale: CGFloat = 1.45
    @State private var chargeRingOpacity: Double = 0

    // Continuous idle states (only active on focused states, stopped on disappear)
    @State private var breathPhase: Bool = false
    @State private var judgingPhase: Bool = false
    @State private var timerPulse: Bool = false
    @State private var scanPosition: CGFloat = -0.6

    // Track previous posture & active choreography task
    @State private var previousExpression: Expression?
    @State private var sequenceTask: Task<Void, Never>?

    private var shouldAnimate: Bool {
        animate && !reduceMotion
    }

    /// Gently compact the mascot when the user enables Accessibility text sizes
    /// so headings and primary actions keep ample room on screen.
    private var effectiveSize: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? min(size, 88) : size
    }

    var body: some View {
        let renderSize = effectiveSize
        let scale = renderSize / 1000.0
        let speechBob: CGFloat = {
            guard shouldAnimate else { return 0 }
            switch speechFrame {
            case .mediumOpen: return -3.6
            case .smallOpen: return -1.6
            case .closed, .resting: return 0
            }
        }()
        let breathOffset: CGFloat = ((expression == .locked && shouldAnimate && breathPhase) ? -2.8 : 0) + speechBob
        let timerBreath: CGFloat = (expression == .timerRunning && shouldAnimate && timerPulse) ? -2.0 : 0
        let swayDegrees: Double = (expression == .judging && shouldAnimate) ? (judgingPhase ? 3.5 : -3.5) : 0
        let totalTilt = expression.bodyTiltDegrees + swayDegrees + impulseRotation

        ZStack {
            // 1. Matte steel shackle (drawn behind the brass body; pinned strictly to renderSize so effects never scale it)
            PadlockShackleShape()
                .stroke(
                    theme.mascotShackle,
                    style: StrokeStyle(
                        lineWidth: 78 * scale,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
                .frame(width: renderSize, height: renderSize)
                .rotationEffect(
                    .radians(0.32 * openAmount),
                    anchor: UnitPoint(x: 0.665, y: 0.425)
                )
                .offset(
                    x: 10 * scale * openAmount,
                    y: -60 * scale * openAmount
                )

            // 2. Machined brass gold body + deeper bottom band + diagonal metallic sheen + judging scan beam
            PadlockBodyView(
                scale: scale,
                sheenStartDate: sheenStartDate,
                sheenDuration: sheenDuration,
                sheenPeakOpacity: sheenPeakOpacity,
                showScanBeam: expression == .judging && shouldAnimate,
                scanPosition: scanPosition
            )

            // 3. Expressive mouth (no eyes; pinned strictly to renderSize)
            PadlockMouthView(
                expression: (expression == .unlockedProof && isAnticipatingUnlock) ? .locked : expression,
                scale: scale,
                pulseExpanded: expression == .judging && shouldAnimate && judgingPhase,
                speechFrame: shouldAnimate ? speechFrame : .resting
            )
            .frame(width: renderSize, height: renderSize)
            .scaleEffect(mouthScale)
        }
        .frame(width: renderSize, height: renderSize)
        // Oversized rings and shockwave bursts live in `.background` so they NEVER inflate the padlock's ZStack bounds.
        .background {
            ZStack {
                // 0A. Focused "Locked In" breathing ring during timer proof
                if expression == .timerRunning && shouldAnimate {
                    Circle()
                        .strokeBorder(theme.accent.opacity(timerPulse ? 0.34 : 0.12), lineWidth: max(1.5, 22 * scale))
                        .frame(width: renderSize * 1.12, height: renderSize * 1.12)
                        .scaleEffect(timerPulse ? 1.04 : 0.94)
                        .allowsHitTesting(false)
                }

                // 0A2. Converging kinetic charge ring during ALL CLEAR 0.5s anticipation
                if celebrationIntensity == .allClear && shouldAnimate {
                    Circle()
                        .strokeBorder(theme.mascotGold, lineWidth: max(2.0, 18 * scale))
                        .frame(width: renderSize * 1.24, height: renderSize * 1.24)
                        .scaleEffect(chargeRingScale)
                        .opacity(chargeRingOpacity)
                        .allowsHitTesting(false)
                }

                // 0B. Hard-edged mechanical shockwave ring + metallic spark needles driven at native display refresh rate
                if shouldAnimate {
                    PadlockUnlockBurstView(
                        startDate: burstStartDate,
                        isAllClear: celebrationIntensity == .allClear,
                        color: theme.mascotGold,
                        accentColor: theme.accent
                    )
                    .frame(
                        width: renderSize * (celebrationIntensity == .allClear ? 1.72 : 1.38),
                        height: renderSize * (celebrationIntensity == .allClear ? 1.72 : 1.38)
                    )
                    .allowsHitTesting(false)
                }
            }
        }
        .scaleEffect(x: scaleX, y: scaleY, anchor: .bottom)
        .rotationEffect(.degrees(totalTilt), anchor: .center)
        .offset(x: impulseOffsetX * scale, y: breathOffset + timerBreath + impulseOffsetY * scale)
        .contentShape(Rectangle())
        .modifier(PadlockInteractiveTapModifier(
            interactive: interactive,
            reduceMotion: reduceMotion,
            onTap: handleInteractiveTap
        ))
        .onAppear {
            syncAnimationState(initial: true)
            previousExpression = expression
            if interactive {
                Haptics.prepareInteractive()
                LockSoundEngine.shared.warmUp()
            }
        }
        .onDisappear {
            sequenceTask?.cancel()
            sequenceTask = nil
        }
        .onChange(of: expression) { oldValue, _ in
            previousExpression = oldValue
            syncAnimationState(initial: false)
        }
        .onChange(of: replayTrigger) { _, _ in
            syncAnimationState(initial: true)
        }
        .onChange(of: reduceMotion) { _, _ in
            syncAnimationState(initial: true)
        }
        .accessibilityHidden(isDecorative)
        .accessibilityLabel(isDecorative ? "" : expression.accessibilityLabel)
        .accessibilityAddTraits(interactive && !isDecorative ? .isButton : [])
    }

    // MARK: - Interactive Tap Feedback

    private func handleInteractiveTap() {
        if expression.isClosedPosture {
            Haptics.lockedRattle()
            guard shouldAnimate else { return }
            playRattleSequence(intensity: 1.0)
        } else {
            Haptics.unlockedBounce()
            guard shouldAnimate else { return }
            playHappyHopSequence()
        }
    }

    // MARK: - Choreographed State Transitions

    private func syncAnimationState(initial: Bool) {
        sequenceTask?.cancel()
        sequenceTask = nil

        let target = expression.targetOpenAmount

        if !shouldAnimate {
            openAmount = target
            scaleX = 1.0
            scaleY = 1.0
            impulseOffsetX = 0
            impulseOffsetY = 0
            impulseRotation = 0
            mouthScale = 1.0
            isAnticipatingUnlock = false
            sheenStartDate = nil
            burstStartDate = nil
            chargeRingOpacity = 0
            breathPhase = false
            judgingPhase = false
            timerPulse = false
            return
        }

        // Reset transient offsets cleanly before starting a new state sequence
        impulseOffsetX = 0
        impulseOffsetY = 0
        impulseRotation = 0
        scaleX = 1.0
        scaleY = 1.0
        mouthScale = 1.0
        isAnticipatingUnlock = false

        switch expression {
        case .unlockedProof:
            playProofUnlockSequence()

        case .unlockedEscape:
            // Deliberately heavy, non-bouncy, no-sheen slide open to contrast with proof unlock
            burstStartDate = nil
            sheenStartDate = nil
            if initial {
                openAmount = 0
                withAnimation(.easeOut(duration: 0.55).delay(0.06)) {
                    openAmount = target
                }
            } else {
                withAnimation(.easeOut(duration: 0.55)) {
                    openAmount = target
                }
            }

        case .locked:
            let wasOpen = (previousExpression.map { !$0.isClosedPosture } ?? false)
            if wasOpen && !initial {
                playLockSlamSequence()
            } else {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.72)) {
                    openAmount = target
                }
            }

        case .rejected:
            openAmount = target
            playRejectedSequence()

        case .welcome, .notScheduled, .notYetLocked, .timerRunning, .judging, .escapeWaiting:
            withAnimation(.spring(response: 0.36, dampingFraction: 0.74)) {
                openAmount = target
            }
        }

        syncIdleLoops()
    }

    private func syncIdleLoops() {
        // Locked: subtle grounded idle breathing
        if expression == .locked && shouldAnimate {
            breathPhase = false
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                breathPhase = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                breathPhase = false
            }
        }

        // Timer Running: focused "Locked In" pulse ring + calm breathing
        if expression == .timerRunning && shouldAnimate {
            timerPulse = false
            withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: true)) {
                timerPulse = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                timerPulse = false
            }
        }

        // Judging: rhythmic sway + vertical metallic scan bar
        if expression == .judging && shouldAnimate {
            judgingPhase = false
            scanPosition = -0.55
            withAnimation(.easeInOut(duration: 0.72).repeatForever(autoreverses: true)) {
                judgingPhase = true
            }
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                scanPosition = 0.55
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                judgingPhase = false
                scanPosition = -0.55
            }
        }
    }

    /// Focal mechanical choreography synced to haptics & sound:
    /// 0–500ms: 0.5s coiled anticipation squash + 3 accelerating tumbler tremors (mouth stays locked)
    /// 500ms: Explosive shackle spring pop + upward body stretch + mouth snap + shockwave & spark needles + brass sheen
    /// 680ms: Weighted landing settle back to proud open stance
    private func playProofUnlockSequence() {
        let isMaster = celebrationIntensity == .allClear
        openAmount = 0
        burstStartDate = nil
        sheenStartDate = nil
        chargeRingScale = 1.48
        chargeRingOpacity = 0
        isAnticipatingUnlock = true

        sequenceTask = Task { @MainActor in
            // On ALL CLEAR, converge a taut brass kinetic ring inward across the 0.5s buildup
            if isMaster {
                withAnimation(.easeIn(duration: 0.48)) {
                    chargeRingScale = 0.62
                    chargeRingOpacity = 0.68
                }
            }

            // 0–80ms: Initial coil down
            withAnimation(.easeInOut(duration: 0.08)) {
                scaleX = 1.04
                scaleY = 0.95
                impulseOffsetY = 14
                mouthScale = 0.94
            }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }

            // 80–240ms: Pin 1 click — deeper squash & first tremor
            withAnimation(.easeInOut(duration: 0.075)) {
                scaleX = isMaster ? 1.08 : 1.07
                scaleY = isMaster ? 0.91 : 0.92
                impulseOffsetY = 24
                impulseRotation = isMaster ? -3.4 : -2.8
                impulseOffsetX = isMaster ? -13 : -10
                mouthScale = 0.88
            }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }

            withAnimation(.easeInOut(duration: 0.075)) {
                impulseRotation = isMaster ? 3.4 : 2.8
                impulseOffsetX = isMaster ? 13 : 10
            }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }

            // 240–390ms: Pin 2 click — deeper coil & tighter rattle
            withAnimation(.easeInOut(duration: 0.07)) {
                scaleX = isMaster ? 1.12 : 1.10
                scaleY = isMaster ? 0.86 : 0.88
                impulseOffsetY = isMaster ? 38 : 34
                impulseRotation = isMaster ? -4.8 : -4.0
                impulseOffsetX = isMaster ? -19 : -16
                mouthScale = 0.84
            }
            try? await Task.sleep(for: .milliseconds(75))
            guard !Task.isCancelled else { return }

            withAnimation(.easeInOut(duration: 0.07)) {
                impulseRotation = isMaster ? 5.0 : 4.2
                impulseOffsetX = isMaster ? 19 : 16
            }
            try? await Task.sleep(for: .milliseconds(75))
            guard !Task.isCancelled else { return }

            // 390–500ms: Pin 3 peak tension — max squash right before release
            withAnimation(.easeOut(duration: 0.055)) {
                scaleX = isMaster ? 1.16 : 1.13
                scaleY = isMaster ? 0.82 : 0.85
                impulseOffsetY = isMaster ? 48 : 42
                impulseRotation = isMaster ? -5.4 : -4.6
                impulseOffsetX = isMaster ? -22 : -18
                mouthScale = 0.78
            }
            try? await Task.sleep(for: .milliseconds(55))
            guard !Task.isCancelled else { return }

            withAnimation(.easeOut(duration: 0.055)) {
                impulseRotation = isMaster ? 4.4 : 3.6
                impulseOffsetX = isMaster ? 15 : 12
            }
            try? await Task.sleep(for: .milliseconds(55))
            guard !Task.isCancelled else { return }

            // 500ms: POP! Seamless release from coiled charge ring into continuous 120Hz shockwave, shackle pop, and launch
            withAnimation(.easeOut(duration: 0.11)) {
                isAnticipatingUnlock = false
                chargeRingOpacity = 0
                chargeRingScale = 0.86
            }

            withAnimation(.spring(response: isMaster ? 0.36 : 0.36, dampingFraction: isMaster ? 0.46 : 0.48)) {
                openAmount = 1.0
            }
            withAnimation(.spring(response: isMaster ? 0.30 : 0.28, dampingFraction: isMaster ? 0.54 : 0.54)) {
                scaleX = isMaster ? 0.91 : 0.92
                scaleY = isMaster ? 1.13 : 1.11
                impulseOffsetX = 0
                impulseOffsetY = isMaster ? -68 : -58
                impulseRotation = 0
                mouthScale = isMaster ? 1.16 : 1.14
            }

            // Launch continuous timestamp-driven burst & diagonal brass sheen (zero same-tick coalescing)
            let popNow = Date()
            burstStartDate = popNow
            sheenDuration = 0.50
            sheenPeakOpacity = isMaster ? 0.95 : 0.85
            sheenStartDate = popNow.addingTimeInterval(0.03)

            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }

            // Weighted landing settle
            withAnimation(.spring(response: 0.38, dampingFraction: 0.58)) {
                scaleX = 1.0
                scaleY = 1.0
                impulseOffsetY = 0
                mouthScale = 1.0
            }

            if isMaster {
                // Secondary brass sheen glint as it settles proudly
                try? await Task.sleep(for: .milliseconds(360))
                guard !Task.isCancelled else { return }
                sheenDuration = 0.54
                sheenPeakOpacity = 0.72
                sheenStartDate = Date()

                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                burstStartDate = nil
                sheenStartDate = nil
            } else {
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                burstStartDate = nil
                sheenStartDate = nil
            }
        }
    }

    /// Heavy steel shackle slam + downward body recoil when locking.
    private func playLockSlamSequence() {
        sequenceTask = Task { @MainActor in
            withAnimation(.spring(response: 0.20, dampingFraction: 0.72)) {
                openAmount = 0
            }
            try? await Task.sleep(for: .milliseconds(70))
            guard !Task.isCancelled else { return }

            withAnimation(.easeOut(duration: 0.07)) {
                scaleX = 1.07
                scaleY = 0.92
                impulseOffsetY = 30
            }
            try? await Task.sleep(for: .milliseconds(75))
            guard !Task.isCancelled else { return }

            withAnimation(.spring(response: 0.32, dampingFraction: 0.60)) {
                scaleX = 1.0
                scaleY = 1.0
                impulseOffsetY = 0
            }
        }
    }

    /// Crisp 2-beat resistance rattle when tapping a locked padlock.
    /// Beat 1 fires synchronously on the tap frame for zero-latency feel.
    private func playRattleSequence(intensity: Double) {
        sequenceTask?.cancel()
        let rot = 6.0 * intensity
        let dx = 28.0 * intensity

        withAnimation(.easeOut(duration: 0.042)) {
            impulseRotation = -rot
            impulseOffsetX = -dx
            scaleX = 1.04
            scaleY = 0.96
        }

        sequenceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(44))
            guard !Task.isCancelled else { return }

            withAnimation(.easeOut(duration: 0.055)) {
                impulseRotation = rot
                impulseOffsetX = dx
            }
            try? await Task.sleep(for: .milliseconds(55))
            guard !Task.isCancelled else { return }

            withAnimation(.easeOut(duration: 0.05)) {
                impulseRotation = -rot * 0.45
                impulseOffsetX = -dx * 0.45
            }
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled else { return }

            withAnimation(.spring(response: 0.28, dampingFraction: 0.62)) {
                impulseRotation = 0
                impulseOffsetX = 0
                scaleX = 1.0
                scaleY = 1.0
            }
        }
    }

    /// Sharp rejection shake for AI photo proof rejection.
    private func playRejectedSequence() {
        playRattleSequence(intensity: 1.25)
    }

    /// Playful spring hop + metallic glint when tapping an unlocked padlock.
    /// Launch fires synchronously on the tap frame for zero-latency feel.
    private func playHappyHopSequence() {
        sequenceTask?.cancel()
        sheenDuration = 0.44
        sheenPeakOpacity = 0.72
        sheenStartDate = Date()

        withAnimation(.spring(response: 0.20, dampingFraction: 0.50)) {
            scaleX = 0.95
            scaleY = 1.07
            impulseOffsetY = -36
        }

        sequenceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(115))
            guard !Task.isCancelled else { return }

            withAnimation(.spring(response: 0.34, dampingFraction: 0.56)) {
                scaleX = 1.0
                scaleY = 1.0
                impulseOffsetY = 0
            }
            try? await Task.sleep(for: .milliseconds(360))
            guard !Task.isCancelled else { return }
            sheenStartDate = nil
        }
    }
}

// MARK: - Hard-Edged Mechanical Unlock Shockwave & Spark Needles

private struct PadlockUnlockBurstView: View {
    let startDate: Date?
    let isAllClear: Bool
    let color: Color
    let accentColor: Color

    var body: some View {
        TimelineView(.animation(paused: startDate == nil)) { context in
            Canvas { ctx, size in
                guard let startDate else { return }
                let elapsed = context.date.timeIntervalSince(startDate)
                guard elapsed >= 0 else { return }

                let dim = min(size.width, size.height)
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)

                // 1. Primary shockwave ring + sharp metallic spark needles
                let primaryDur: TimeInterval = isAllClear ? 0.62 : 0.52
                if elapsed < primaryDur {
                    let u = min(max(elapsed / primaryDur, 0), 1)
                    let eased = 1.0 - pow(1.0 - u, 2.5)
                    let attack = min(1.0, elapsed / 0.035)
                    let fade = pow(1.0 - u, 1.35)
                    let alpha = attack * fade

                    // Expanding primary ring starting tightly around the lock body (smooth handoff from charge ring)
                    let ringDiameter = dim * (0.40 + 0.58 * CGFloat(eased))
                    let ringRect = CGRect(
                        x: center.x - ringDiameter * 0.5,
                        y: center.y - ringDiameter * 0.5,
                        width: ringDiameter,
                        height: ringDiameter
                    )
                    let lineWidth = max(1.4, (isAllClear ? 4.8 : 3.4) * (1.0 - CGFloat(u) * 0.65))
                    ctx.stroke(
                        Path(ellipseIn: ringRect),
                        with: .color(color.opacity(alpha * (isAllClear ? 0.90 : 0.78))),
                        lineWidth: lineWidth
                    )

                    // Sharp geometric spark needles radiating smoothly outward
                    let count = isAllClear ? 12 : 6
                    let step = 360.0 / Double(count)
                    let baseRadius = dim * (0.21 + 0.27 * CGFloat(eased))
                    let tickLen = max(5.0, dim * (isAllClear ? 0.13 : 0.11) * (1.0 - CGFloat(u) * 0.55))

                    for idx in 0..<count {
                        let isMajor = idx.isMultiple(of: 2)
                        let angleRad = (Double(idx) * step - 90.0) * .pi / 180.0
                        let len = isMajor ? tickLen : tickLen * 0.64
                        let width = max(2.2, dim * (isMajor ? 0.022 : 0.015))
                        let rad = isMajor ? baseRadius : baseRadius * 0.86
                        let needleColor = isMajor ? color : (isAllClear ? Color.white.opacity(0.92) : accentColor)

                        var needleCtx = ctx
                        needleCtx.translateBy(x: center.x, y: center.y)
                        needleCtx.rotate(by: .radians(angleRad + .pi / 2.0))
                        let capsuleRect = CGRect(x: -width * 0.5, y: -rad - len * 0.5, width: width, height: len)
                        needleCtx.fill(
                            Path(roundedRect: capsuleRect, cornerRadius: width * 0.5),
                            with: .color(needleColor.opacity(alpha))
                        )
                    }
                }

                // 2. Secondary reverberating shockwave ring + outer diamond glints on ALL CLEAR
                let echoDelay: TimeInterval = 0.095
                let echoDur: TimeInterval = 0.68
                if isAllClear, elapsed >= echoDelay, elapsed < echoDelay + echoDur {
                    let eElapsed = elapsed - echoDelay
                    let u2 = min(max(eElapsed / echoDur, 0), 1)
                    let eased2 = 1.0 - pow(1.0 - u2, 2.3)
                    let attack2 = min(1.0, eElapsed / 0.045)
                    let fade2 = pow(1.0 - u2, 1.4)
                    let alpha2 = attack2 * fade2 * 0.88

                    let echoDiameter = dim * (0.38 + 0.60 * CGFloat(eased2))
                    let echoRect = CGRect(
                        x: center.x - echoDiameter * 0.5,
                        y: center.y - echoDiameter * 0.5,
                        width: echoDiameter,
                        height: echoDiameter
                    )
                    ctx.stroke(
                        Path(ellipseIn: echoRect),
                        with: .color(Color.white.opacity(alpha2 * 0.68)),
                        lineWidth: max(1.0, 2.8 * (1.0 - CGFloat(u2) * 0.70))
                    )

                    let echoRadius = dim * (0.24 + 0.26 * CGFloat(eased2))
                    let shardSize = max(4.0, dim * 0.034 * (1.0 - CGFloat(u2) * 0.45))
                    for idx in 0..<6 {
                        let angleRad = (Double(idx) * 60.0 - 60.0) * .pi / 180.0
                        let px = center.x + CGFloat(cos(angleRad)) * echoRadius
                        let py = center.y + CGFloat(sin(angleRad)) * echoRadius
                        let shardColor = idx.isMultiple(of: 2) ? color : accentColor

                        var shardCtx = ctx
                        shardCtx.translateBy(x: px, y: py)
                        shardCtx.rotate(by: .degrees(45.0 + u2 * 65.0))
                        let rect = CGRect(x: -shardSize * 0.5, y: -shardSize * 0.5, width: shardSize, height: shardSize)
                        shardCtx.fill(Path(rect), with: .color(shardColor.opacity(alpha2)))
                    }
                }
            }
        }
    }
}

// MARK: - Vector Parts (1000 x 1000 logical canvas)

private struct PadlockShackleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 1000.0
        var path = Path()
        // Left leg starts cleanly inside body top (y = 415); right leg runs deeper
        // (y = 505) so it remains solidly anchored inside the body even when sprung wide open.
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

private struct PadlockBodyView: View {
    let scale: CGFloat
    let sheenStartDate: Date?
    let sheenDuration: TimeInterval
    let sheenPeakOpacity: Double
    let showScanBeam: Bool
    let scanPosition: CGFloat
    @Environment(\.appTheme) private var theme

    var body: some View {
        let bodyWidth = 620 * scale
        let bodyHeight = 470 * scale
        let cornerRadius = 88 * scale
        let bandHeight = 78 * scale
        let bodyShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack(alignment: .bottom) {
            bodyShape
                .fill(theme.mascotGold)

            Rectangle()
                .fill(theme.mascotGoldShadow)
                .frame(height: bandHeight)
        }
        .frame(width: bodyWidth, height: bodyHeight)
        // Overlays never expand the base body's layout bounds, keeping the bottom shadow band pinned on every frame.
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [Color.white.opacity(0.28), Color.white.opacity(0.0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 54 * scale)
            .allowsHitTesting(false)
        }
        .overlay {
            if showScanBeam {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(0.45), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: 92 * scale)
                    .offset(y: scanPosition * bodyHeight * 0.72)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            TimelineView(.animation(paused: sheenStartDate == nil)) { context in
                let sheenState: (progress: CGFloat, opacity: Double) = {
                    guard let sheenStartDate, sheenDuration > 0 else { return (-1.2, 0) }
                    let elapsed = context.date.timeIntervalSince(sheenStartDate)
                    guard elapsed >= 0, elapsed <= sheenDuration else { return (-1.2, 0) }
                    let u = elapsed / sheenDuration
                    // Smooth S-curve sweep across the brass face with bell-curve glint opacity
                    let smooth = u * u * (3.0 - 2.0 * u)
                    let progress = CGFloat(-1.15 + 2.50 * smooth)
                    let opacity = sin(.pi * u) * sheenPeakOpacity
                    return (progress, opacity)
                }()

                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(0.75), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: bodyWidth * 0.36, height: bodyHeight * 1.8)
                    .rotationEffect(.degrees(24))
                    .offset(x: sheenState.progress * bodyWidth * 0.95)
                    .opacity(sheenState.opacity)
                    .allowsHitTesting(false)
            }
        }
        .clipShape(bodyShape)
        // Body top-left is (190, 385) -> center is (500, 620), offset +120 from (500, 500)
        .offset(y: 120 * scale)
    }
}

private struct PadlockMouthView: View {
    let expression: PadlockMascotView.Expression
    let scale: CGFloat
    let pulseExpanded: Bool
    var speechFrame: PadlockMascotView.SpeechMouthFrame = .resting
    @Environment(\.appTheme) private var theme

    var body: some View {
        Group {
            switch speechFrame {
            case .closed:
                MouthStrokeShape { s in
                    var p = Path()
                    p.move(to: CGPoint(x: 454 * s, y: 580 * s))
                    p.addLine(to: CGPoint(x: 546 * s, y: 580 * s))
                    return p
                }
                .stroke(theme.mascotMouth, style: StrokeStyle(lineWidth: 26 * scale, lineCap: .round))

            case .smallOpen:
                Ellipse()
                    .fill(theme.mascotMouth)
                    .frame(width: 72 * scale, height: 52 * scale)
                    .offset(y: 84 * scale)

            case .mediumOpen:
                MouthStrokeShape { s in
                    var p = Path()
                    let left = CGPoint(x: 428 * s, y: 552 * s)
                    let right = CGPoint(x: 572 * s, y: 552 * s)
                    p.move(to: left)
                    p.addQuadCurve(to: right, control: CGPoint(x: 500 * s, y: 558 * s))
                    p.addCurve(
                        to: left,
                        control1: CGPoint(x: 568 * s, y: 642 * s),
                        control2: CGPoint(x: 432 * s, y: 642 * s)
                    )
                    p.closeSubpath()
                    return p
                }
                .fill(theme.mascotMouth)

            case .resting:
                restingMouth
            }
        }
        .transaction { tx in
            // Crisp stop-motion frame snapping while speaking; allow smooth settle when resting
            if speechFrame != .resting {
                tx.animation = nil
            }
        }
    }

    @ViewBuilder
    private var restingMouth: some View {
        switch expression {
        case .welcome:
            // Gentle, shallow welcoming smile
            MouthStrokeShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 444 * s, y: 576 * s))
                p.addQuadCurve(
                    to: CGPoint(x: 556 * s, y: 576 * s),
                    control: CGPoint(x: 500 * s, y: 608 * s)
                )
                return p
            }
            .stroke(theme.mascotMouth, style: StrokeStyle(lineWidth: 26 * scale, lineCap: .round))

        case .notScheduled:
            // Wider, relaxed off-day smile
            MouthStrokeShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 426 * s, y: 568 * s))
                p.addQuadCurve(
                    to: CGPoint(x: 574 * s, y: 568 * s),
                    control: CGPoint(x: 500 * s, y: 626 * s)
                )
                return p
            }
            .stroke(theme.mascotMouth, style: StrokeStyle(lineWidth: 26 * scale, lineCap: .round))

        case .notYetLocked:
            MouthStrokeShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 446 * s, y: 580 * s))
                p.addLine(to: CGPoint(x: 554 * s, y: 580 * s))
                return p
            }
            .stroke(theme.mascotMouth, style: StrokeStyle(lineWidth: 26 * scale, lineCap: .round))

        case .locked:
            // Confident smirk: right corner subtly raised
            MouthStrokeShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 428 * s, y: 584 * s))
                p.addQuadCurve(
                    to: CGPoint(x: 574 * s, y: 568 * s),
                    control: CGPoint(x: 524 * s, y: 590 * s)
                )
                return p
            }
            .stroke(theme.mascotMouth, style: StrokeStyle(lineWidth: 28 * scale, lineCap: .round))

        case .timerRunning:
            // Focused short straight line
            MouthStrokeShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 460 * s, y: 580 * s))
                p.addLine(to: CGPoint(x: 540 * s, y: 580 * s))
                return p
            }
            .stroke(theme.mascotMouth, style: StrokeStyle(lineWidth: 26 * scale, lineCap: .round))

        case .judging:
            // Small pulsing dot/oval
            let w: CGFloat = (pulseExpanded ? 46 : 32) * scale
            let h: CGFloat = (pulseExpanded ? 52 : 36) * scale
            Ellipse()
                .fill(theme.mascotMouth)
                .frame(width: w, height: h)
                .offset(y: 80 * scale)

        case .rejected:
            // Keyhole-like small vertical "o"
            Ellipse()
                .fill(theme.mascotMouth)
                .frame(width: 56 * scale, height: 68 * scale)
                .offset(y: 80 * scale)

        case .escapeWaiting:
            // Grumpy frown
            MouthStrokeShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 414 * s, y: 596 * s))
                p.addQuadCurve(
                    to: CGPoint(x: 586 * s, y: 606 * s),
                    control: CGPoint(x: 500 * s, y: 544 * s)
                )
                return p
            }
            .stroke(theme.mascotMouth, style: StrokeStyle(lineWidth: 30 * scale, lineCap: .round))

        case .unlockedProof:
            // Big joyful filled D-smile (width 148, height 72 centered around y=580)
            MouthStrokeShape { s in
                var p = Path()
                let left = CGPoint(x: 426 * s, y: 556 * s)
                let right = CGPoint(x: 574 * s, y: 556 * s)
                p.move(to: left)
                p.addQuadCurve(to: right, control: CGPoint(x: 500 * s, y: 564 * s))
                p.addCurve(
                    to: left,
                    control1: CGPoint(x: 570 * s, y: 642 * s),
                    control2: CGPoint(x: 430 * s, y: 642 * s)
                )
                p.closeSubpath()
                return p
            }
            .fill(theme.mascotMouth)

        case .unlockedEscape:
            // Quiet flat-to-slight frown: doesn't scold, clearly distinct from proof smile
            MouthStrokeShape { s in
                var p = Path()
                p.move(to: CGPoint(x: 446 * s, y: 586 * s))
                p.addQuadCurve(
                    to: CGPoint(x: 554 * s, y: 586 * s),
                    control: CGPoint(x: 500 * s, y: 574 * s)
                )
                return p
            }
            .stroke(theme.mascotMouth, style: StrokeStyle(lineWidth: 26 * scale, lineCap: .round))
        }
    }
}

private struct MouthStrokeShape: Shape {
    let builder: @Sendable (CGFloat) -> Path

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 1000.0
        return builder(s)
    }
}


// MARK: - Zero-Latency Interactive Tap Wrapper

private struct PadlockInteractiveTapModifier: ViewModifier {
    let interactive: Bool
    let reduceMotion: Bool
    let onTap: () -> Void

    func body(content: Content) -> some View {
        if interactive {
            Button(action: onTap) {
                content
            }
            .buttonStyle(PadlockInteractiveButtonStyle(reduceMotion: reduceMotion))
        } else {
            content
        }
    }
}

private struct PadlockInteractiveButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(
                x: (configuration.isPressed && !reduceMotion) ? 1.04 : 1.0,
                y: (configuration.isPressed && !reduceMotion) ? 0.94 : 1.0,
                anchor: .bottom
            )
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.055),
                value: configuration.isPressed
            )
    }
}
