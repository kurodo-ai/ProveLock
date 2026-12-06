import LockCore
import SwiftUI
import UIKit
#if canImport(DeviceActivity) && canImport(FamilyControls) && !targetEnvironment(simulator)
import DeviceActivity
import FamilyControls
#endif

// MARK: - Character-by-Character Typewriter Mascot Speech (Zero Layout Shift)

struct TypewriterMascotText: View {
    let text: String
    var prominent: Bool = false
    @Binding var speechFrame: PadlockMascotView.SpeechMouthFrame

    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var revealedCount: Int = 0

    private var characters: [Character] {
        Array(text)
    }

    /// Renders the full centered string from frame 0 while revealing characters in place
    /// via `.clear` foreground styling on unrevealed glyphs—zero horizontal re-centering jitter.
    private var attributedText: AttributedString {
        var attributed = AttributedString(text)
        let total = attributed.characters.count
        if reduceMotion || revealedCount >= total {
            attributed.foregroundColor = theme.lockInk
            return attributed
        }
        let clamped = max(0, min(revealedCount, total))
        let split = attributed.characters.index(attributed.startIndex, offsetBy: clamped)
        if attributed.startIndex < split {
            attributed[attributed.startIndex..<split].foregroundColor = theme.lockInk
        }
        if split < attributed.endIndex {
            attributed[split..<attributed.endIndex].foregroundColor = .clear
        }
        return attributed
    }

    var body: some View {
        Text(attributedText)
            .font(prominent ? .title2.weight(.bold) : .title3.weight(.bold))
            .multilineTextAlignment(.center)
            .lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 320)
        .contentShape(Rectangle())
        .onTapGesture {
            if revealedCount < characters.count {
                revealedCount = characters.count
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                    speechFrame = .resting
                }
            }
        }
        .onDisappear {
            speechFrame = .resting
        }
        .accessibilityLabel(text)
        .task(id: text) {
            let chars = Array(text)
            if reduceMotion {
                revealedCount = chars.count
                speechFrame = .resting
                return
            }
            revealedCount = 0
            speechFrame = .closed
            let softTick = UIImpactFeedbackGenerator(style: .light)
            softTick.prepare()

            // Authentic 8-10fps cel-style stop-motion cadence: clear open -> close -> small -> close beats
            let talkCycle: [PadlockMascotView.SpeechMouthFrame] = [
                .mediumOpen, .closed, .smallOpen, .closed
            ]
            var syllableIndex = 0

            for i in 1...chars.count {
                guard !Task.isCancelled else {
                    speechFrame = .resting
                    return
                }
                let ch = chars[i - 1]
                let isPauseChar = (ch == "\n" || ch == "。" || ch == "、" || ch == "？" || ch == "！" || ch == "…" || ch == " ")
                let delayMs: UInt64
                if ch == "\n" {
                    delayMs = 200
                } else if ch == "。" || ch == "、" || ch == "？" || ch == "！" {
                    delayMs = 140
                } else {
                    delayMs = 42
                }

                if isPauseChar {
                    speechFrame = .closed
                } else {
                    // Hold each pose for 2 characters (~84ms) so every open/close beat reads cleanly
                    if syllableIndex % 2 == 0 {
                        speechFrame = talkCycle[(syllableIndex / 2) % talkCycle.count]
                    }
                    syllableIndex += 1
                }

                try? await Task.sleep(for: .milliseconds(delayMs))
                guard !Task.isCancelled else {
                    speechFrame = .resting
                    return
                }
                revealedCount = i

                if i % 3 == 1 && ch != "\n" && ch != " " {
                    softTick.impactOccurred(intensity: 0.34)
                }
            }

            // Smoothly settle back into the mascot's natural resting expression once finished speaking
            withAnimation(.easeOut(duration: 0.14)) {
                speechFrame = .resting
            }
        }
    }
}

// MARK: - 120Hz Animated Count-Up Number Text

struct CountUpValueText: View {
    let target: Double
    let startDate: Date
    var duration: TimeInterval = 0.85
    let formatter: (Double) -> String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFinished: Bool = false

    var body: some View {
        if reduceMotion || isFinished {
            Text(formatter(target))
                .monospacedDigit()
        } else {
            TimelineView(.animation(paused: isFinished)) { context in
                let elapsed = max(0, context.date.timeIntervalSince(startDate))
                let rawT = min(1.0, elapsed / max(0.1, duration))
                let eased = 1.0 - pow(1.0 - rawT, 3.0)
                Text(formatter(target * eased))
                    .monospacedDigit()
            }
            .task(id: startDate) {
                isFinished = false
                let ms = UInt64((duration + 0.08) * 1000)
                try? await Task.sleep(for: .milliseconds(ms))
                guard !Task.isCancelled else { return }
                isFinished = true
            }
        }
    }
}

// MARK: - Interactive Slide-to-Lock Brass Padlock & Portal Cutout Geometry

struct OnboardingSlidePadlockView: View {
    let size: CGFloat
    let openAmount: CGFloat
    let isLockedShut: Bool
    var speechFrame: PadlockMascotView.SpeechMouthFrame = .resting
    let bodyScaleX: CGFloat
    let bodyScaleY: CGFloat
    let bodyRecoilY: CGFloat

    @Environment(\.appTheme) private var theme

    var body: some View {
        let scale = size / 1000.0
        let bodyWidth = 620 * scale
        let bodyHeight = 470 * scale
        let cornerRadius = 88 * scale
        let bandHeight = 78 * scale
        let bodyShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            OnboardingShackleShape()
                .stroke(
                    theme.mascotShackle,
                    style: StrokeStyle(
                        lineWidth: 78 * scale,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
                .frame(width: size, height: size)
                .rotationEffect(
                    .radians(0.32 * openAmount),
                    anchor: UnitPoint(x: 0.665, y: 0.425)
                )
                .offset(
                    x: 10 * scale * openAmount,
                    y: -60 * scale * openAmount
                )

            ZStack(alignment: .bottom) {
                bodyShape
                    .fill(theme.mascotGold)

                Rectangle()
                    .fill(theme.mascotGoldShadow)
                    .frame(height: bandHeight)
            }
            .frame(width: bodyWidth, height: bodyHeight)
            .clipShape(bodyShape)
            .offset(y: 120 * scale)

            OnboardingSlideMouthView(
                isLockedShut: isLockedShut,
                speechFrame: speechFrame,
                scale: scale
            )
            .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .scaleEffect(x: bodyScaleX, y: bodyScaleY, anchor: .bottom)
        .offset(y: bodyRecoilY)
    }
}

struct OnboardingShackleShape: Shape {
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

struct OnboardingStageWithArchHoleShape: Shape {
    let padlockSize: CGFloat
    let padlockCenterY: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Extend beyond top/bottom safe areas while preserving GeometryReader coordinates for pixel-exact arch alignment
        path.addRect(rect.insetBy(dx: -80, dy: -160))

        let s = padlockSize / 1000.0
        let originX = rect.midX - padlockSize * 0.5
        let originY = padlockCenterY - padlockSize * 0.5

        path.move(to: CGPoint(x: originX + 374 * s, y: originY + 392 * s))
        path.addLine(to: CGPoint(x: originX + 374 * s, y: originY + 315 * s))
        path.addArc(
            center: CGPoint(x: originX + 500 * s, y: originY + 315 * s),
            radius: 126 * s,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: originX + 626 * s, y: originY + 392 * s))
        path.closeSubpath()
        return path
    }
}

struct OnboardingSlideMouthView: View {
    let isLockedShut: Bool
    let speechFrame: PadlockMascotView.SpeechMouthFrame
    let scale: CGFloat
    @Environment(\.appTheme) private var theme

    var body: some View {
        Group {
            switch speechFrame {
            case .closed:
                Path { p in
                    p.move(to: CGPoint(x: 454 * scale, y: 580 * scale))
                    p.addLine(to: CGPoint(x: 546 * scale, y: 580 * scale))
                }
                .stroke(theme.mascotMouth, style: StrokeStyle(lineWidth: 26 * scale, lineCap: .round))

            case .smallOpen:
                Ellipse()
                    .fill(theme.mascotMouth)
                    .frame(width: 72 * scale, height: 52 * scale)
                    .offset(y: 84 * scale)

            case .mediumOpen:
                Path { p in
                    let left = CGPoint(x: 428 * scale, y: 552 * scale)
                    let right = CGPoint(x: 572 * scale, y: 552 * scale)
                    p.move(to: left)
                    p.addQuadCurve(to: right, control: CGPoint(x: 500 * scale, y: 558 * scale))
                    p.addCurve(
                        to: left,
                        control1: CGPoint(x: 568 * scale, y: 642 * scale),
                        control2: CGPoint(x: 432 * scale, y: 642 * scale)
                    )
                    p.closeSubpath()
                }
                .fill(theme.mascotMouth)

            case .resting:
                OnboardingMouthShape(isLockedShut: isLockedShut)
                    .stroke(
                        theme.mascotMouth,
                        style: StrokeStyle(lineWidth: 27 * scale, lineCap: .round)
                    )
            }
        }
        .transaction { tx in
            if speechFrame != .resting {
                tx.animation = nil
            }
        }
    }
}

struct OnboardingMouthShape: Shape {
    let isLockedShut: Bool

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 1000.0
        var p = Path()
        if isLockedShut {
            p.move(to: CGPoint(x: 428 * s, y: 584 * s))
            p.addQuadCurve(
                to: CGPoint(x: 574 * s, y: 568 * s),
                control: CGPoint(x: 524 * s, y: 590 * s)
            )
        } else {
            p.move(to: CGPoint(x: 444 * s, y: 576 * s))
            p.addQuadCurve(
                to: CGPoint(x: 556 * s, y: 576 * s),
                control: CGPoint(x: 500 * s, y: 608 * s)
            )
        }
        return p
    }
}


#if canImport(DeviceActivity) && canImport(FamilyControls) && !targetEnvironment(simulator)
/// Hosts the sandboxed `DeviceActivityReport` inside a stable-height container.
/// Loading feedback is owned solely by `ReportPendingCard` inside `LockReport`
/// so the host never flickers a duplicate spinner over the extension's own pending state.
struct OnboardingLiveReportContainer: View {
    let contextID: String
    let filter: DeviceActivityFilter
    let minHeight: CGFloat

    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showMountPlaceholder = true

    var body: some View {
        ZStack(alignment: .top) {
            if showMountPlaceholder {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(theme.lockSurface.opacity(0.45))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(theme.lockSurfaceBorder.opacity(0.6), lineWidth: 1)
                    )
                    .frame(height: 112)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }

            DeviceActivityReport(
                DeviceActivityReport.Context(contextID),
                filter: filter
            )
            .frame(maxWidth: .infinity, minHeight: minHeight)
        }
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .top)
        .task(id: contextID) {
            showMountPlaceholder = true
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 250 : 400))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                showMountPlaceholder = false
            }
        }
    }
}
#endif
