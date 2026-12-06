import LockCore
import SwiftUI
import UIKit

#if canImport(DeviceActivity) && canImport(FamilyControls) && !targetEnvironment(simulator)
import DeviceActivity
import FamilyControls
#endif

/// Tactile, high-energy 10-step onboarding led by the eyeless brass padlock mascot.
/// Features character-by-character typewriter speech, unified typography across Japanese & numerals,
/// rich visual diagrams with animated reveals, haptic feedback on every button,
/// and a direct slide-down shackle slam that zooms through the arch into Home.
struct OnboardingView: View {
    enum Step: Int, CaseIterable {
        case greeting = 0
        case profile
        case estimate
        case permission
        case appSelection
        case calculating
        case gapReveal
        case hourlyTrend
        case lifeProjection
        case replacement
        case concept
        case slideToLock

        var showsBackButton: Bool {
            switch self {
            case .greeting, .calculating:
                return false
            default:
                return true
            }
        }

        var showsProgressBar: Bool {
            switch self {
            case .greeting, .calculating, .slideToLock:
                return false
            default:
                return true
            }
        }

        var progressValue: Double {
            let index = max(0, rawValue - 1)
            let total = max(1, Self.allCases.count - 2)
            return min(1.0, max(0.10, Double(index + 1) / Double(total)))
        }
    }

    let initialProfile: OnboardingProfile?
    let isReplay: Bool
    let onStartZoomReveal: (TimeInterval) -> Void
    let onDismiss: () -> Void
    let onComplete: (OnboardingProfile) -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Dynamic Type scaling — unified default sans design (no rounded-vs-Japanese font clash)
    @ScaledMetric(relativeTo: .largeTitle) private var estimateFigureSize: CGFloat = 60
    @ScaledMetric(relativeTo: .largeTitle) private var peakFigureSize: CGFloat = 38
    @ScaledMetric(relativeTo: .largeTitle) private var lifePercentFigureSize: CGFloat = 64
    @ScaledMetric(relativeTo: .title) private var lifeMetricSize: CGFloat = 28
    @ScaledMetric(relativeTo: .title2) private var multipleBadgeSize: CGFloat = 26

    @State private var step: Step = .greeting
    @State private var isMovingForward: Bool = true
    @State private var nameInput: String = ""
    @State private var ageInput: Int = 17
    @State private var estimatedHours: Double = 4.0

    @State private var calcProgress: Double = 0
    @State private var calcMessageIndex: Int = 0
    @State private var calcTask: Task<Void, Never>?

    // Per-step animation triggers
    @State private var stepEnteredAt: Date = Date()
    @State private var gapBarsRevealed: Bool = false
    @State private var hourlyBarsRevealed: Bool = false
    @State private var lifeMatrixRevealed: Bool = false
    @State private var replacementRevealed: Bool = false
    @State private var greetingAppeared: Bool = false

    @State private var selectedMethod: OnboardingBlockMethod = .photoAI
    @State private var mascotSpeechFrame: PadlockMascotView.SpeechMouthFrame = .resting

    // Final slide-to-lock + 120Hz shackle portal zoom-in state
    @State private var lockDragProgress: CGFloat = 0 // 0 = open, 1 = slammed shut
    @State private var isLockedShut: Bool = false
    @State private var bodyRecoilY: CGFloat = 0
    @State private var bodyScaleX: CGFloat = 1.0
    @State private var bodyScaleY: CGFloat = 1.0
    @State private var zoomStartDate: Date?
    @State private var didPassMidHaptic: Bool = false
    @State private var didFinishTransition: Bool = false
    @State private var guideArrowBob: Bool = false
    @State private var pulsePermitRing: Bool = false

    @State private var screenTimeAuth: ScreenTimeAuthorizationState = ScreenTimeBlocker.currentAuthorizationState()
    @State private var didDenyScreenTimePermission: Bool = false
    @State private var includedAppSelectionStep: Bool = false
    @State private var reportInterval: DateInterval = OnboardingView.makeStableReportInterval()
    @State private var blockedSelectionSummary: ScreenTimeSelectionSummary = .empty
    @State private var showingAppPicker: Bool = false
    @State private var isLoadingAppSelection: Bool = false
    #if canImport(FamilyControls) && !targetEnvironment(simulator)
    @State private var onboardingAppSelection = FamilyActivitySelection()
    #endif
    @FocusState private var isNameFocused: Bool

    private var selectionStore: FileRecordStore {
        FileRecordStore(directory: AppModel.resolvedStorageDirectory())
    }

    private var usesLiveScreenTimeReport: Bool {
        Config.isPart2ScreenTimeEnabled && screenTimeAuth == .approved
    }

    /// Progress-bar steps actually traversed in this session so the bar never skips ahead.
    private var activeProgressSteps: [Step] {
        let shouldIncludeAppSelection: Bool = {
            if includedAppSelectionStep || step == .appSelection { return true }
            if step.rawValue <= Step.permission.rawValue {
                return Config.isPart2ScreenTimeEnabled && blockedSelectionSummary.isEmpty && !didDenyScreenTimePermission
            }
            return false
        }()
        return Step.allCases.filter { candidate in
            guard candidate.showsProgressBar else { return false }
            if candidate == .appSelection { return shouldIncludeAppSelection }
            return true
        }
    }

    private var currentProgressValue: Double {
        let steps = activeProgressSteps
        guard !steps.isEmpty, let index = steps.firstIndex(of: step) else {
            return step.progressValue
        }
        return min(1.0, max(0.10, Double(index + 1) / Double(steps.count)))
    }

    private static func makeStableReportInterval(reference: Date = Date()) -> DateInterval {
        let cal = Calendar.autoupdatingCurrent
        let todayStart = cal.startOfDay(for: reference)
        let start = cal.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart
        let end = cal.date(byAdding: .day, value: 1, to: todayStart) ?? reference.addingTimeInterval(60)
        return DateInterval(start: start, end: end)
    }

    #if canImport(DeviceActivity) && canImport(FamilyControls) && !targetEnvironment(simulator)
    private var last7DaysDailyFilter: DeviceActivityFilter {
        DeviceActivityFilter(
            segment: .daily(during: reportInterval),
            users: .all,
            devices: .init([.iPhone])
        )
    }

    private var last7DaysHourlyFilter: DeviceActivityFilter {
        DeviceActivityFilter(
            segment: .hourly(during: reportInterval),
            users: .all,
            devices: .init([.iPhone])
        )
    }
    #endif

    private static let maxNameLength = 24

    private static func sanitizeNameInput(_ raw: String) -> String {
        let singleLine = raw.replacingOccurrences(of: "[\r\n]+", with: " ", options: .regularExpression)
        if singleLine.count > maxNameLength {
            return String(singleLine.prefix(maxNameLength))
        }
        return singleLine
    }

    private var currentProfile: OnboardingProfile {
        OnboardingProfile(
            name: Self.sanitizeNameInput(nameInput).trimmingCharacters(in: .whitespacesAndNewlines),
            age: ageInput,
            estimatedDailyHours: estimatedHours,
            completedAt: Date()
        )
    }

    private var diagnosis: OnboardingDiagnosis {
        OnboardingDiagnosis.makePreview(for: currentProfile)
    }

    var body: some View {
        TimelineView(.animation(paused: zoomStartDate == nil)) { context in
            let activeZoom = computeZoomProgress(at: context.date)
            onboardingLayer(activeZoom: activeZoom)
                .onChange(of: activeZoom >= 1.0) { _, finished in
                    if finished && !didFinishTransition {
                        didFinishTransition = true
                        finishOnboarding()
                    }
                }
        }
        .onAppear {
            screenTimeAuth = ScreenTimeBlocker.currentAuthorizationState()
            loadOnboardingAppSelection()
            if let existing = initialProfile {
                nameInput = existing.name
                ageInput = existing.age
                estimatedHours = existing.estimatedDailyHours
            }
        }
        #if canImport(FamilyControls) && !targetEnvironment(simulator)
        .onReceive(AuthorizationCenter.shared.$authorizationStatus) { status in
            switch status {
            case .approved:
                screenTimeAuth = .approved
                didDenyScreenTimePermission = false
            case .denied:
                screenTimeAuth = .denied
            case .notDetermined:
                screenTimeAuth = .notDetermined
            default:
                screenTimeAuth = .notDetermined
            }
        }
        #endif
        .onDisappear {
            calcTask?.cancel()
        }
    }

    // MARK: - Root Layer

    @ViewBuilder
    private func onboardingLayer(activeZoom: CGFloat) -> some View {
        if step == .slideToLock {
            slideToLockStage(activeZoom: activeZoom)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.94)),
                    removal: .opacity
                ))
        } else {
            ZStack {
                LockAtmosphereBackground()

                VStack(spacing: 0) {
                    topNavigationBar(showProgress: step.showsProgressBar)
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                        .padding(.bottom, 4)

                    Group {
                        switch step {
                        case .greeting:
                            greetingStep
                        case .profile:
                            profileStep
                        case .estimate:
                            estimateStep
                        case .permission:
                            permissionStep
                        case .appSelection:
                            appSelectionStep
                        case .calculating:
                            calculatingStep
                        case .gapReveal:
                            gapRevealStep
                        case .hourlyTrend:
                            hourlyTrendStep
                        case .lifeProjection:
                            lifeProjectionStep
                        case .replacement:
                            replacementStep
                        case .concept:
                            conceptStep
                        case .slideToLock:
                            EmptyView()
                        }
                    }
                    .id(step)
                    .transition(stepTransition)
                }
            }
            .contentShape(Rectangle())
            #if canImport(FamilyControls) && !targetEnvironment(simulator)
            .familyActivityPicker(isPresented: $showingAppPicker, selection: $onboardingAppSelection)
            .onChange(of: onboardingAppSelection) { _, newSelection in
                guard !isLoadingAppSelection else { return }
                persistOnboardingAppSelection(newSelection)
            }
            #endif
        }
    }

    private var stepTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        if isMovingForward {
            return .asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity).combined(with: .scale(scale: 0.96)),
                removal: .move(edge: .leading).combined(with: .opacity)
            )
        } else {
            return .asymmetric(
                insertion: .move(edge: .leading).combined(with: .opacity).combined(with: .scale(scale: 0.96)),
                removal: .move(edge: .trailing).combined(with: .opacity)
            )
        }
    }

    // MARK: - Top Navigation Bar (44x44pt Controls)

    private func topNavigationBar(showProgress: Bool) -> some View {
        HStack(spacing: 12) {
            if step.showsBackButton {
                Button {
                    lightTapHaptic()
                    goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(theme.lockSecondaryText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("前の画面に戻る")
            } else {
                Color.clear.frame(width: 44, height: 44)
            }

            if showProgress {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(theme.lockRingTrack)
                            .frame(height: 3.5)
                        Capsule()
                            .fill(theme.accent)
                            .frame(width: max(10, geo.size.width * currentProgressValue), height: 3.5)
                            .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.78), value: currentProgressValue)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 44)
            } else {
                Spacer()
                    .frame(height: 44)
            }

            if isReplay {
                Button {
                    lightTapHaptic()
                    calcTask?.cancel()
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.lockSecondaryText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("インタビューを閉じる")
            } else if step != .calculating {
                Button {
                    lightTapHaptic()
                    calcTask?.cancel()
                    finishOnboarding()
                } label: {
                    Text("スキップ")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(theme.lockSecondaryText)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("オンボーディングをスキップしてホームへ進む")
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
    }

    // MARK: - Step 1: Greeting

    private var greetingStep: some View {
        VStack(spacing: 0) {
            Spacer()

            PadlockMascotView(expression: .welcome, size: 168, interactive: true, speechFrame: mascotSpeechFrame)
                .scaleEffect(greetingAppeared || reduceMotion ? 1.0 : 0.72)
                .opacity(greetingAppeared || reduceMotion ? 1.0 : 0.0)
                .padding(.bottom, 34)

            TypewriterMascotText(
                text: OnboardingScript.greetingLine,
                prominent: true,
                speechFrame: $mascotSpeechFrame
            )
            .padding(.horizontal, 28)

            Spacer()

            Button {
                primaryTapFeedback()
                advance(to: .profile)
            } label: {
                WideLabel(title: OnboardingScript.greetingButton)
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
        .onAppear {
            greetingAppeared = false
            withAnimation(reduceMotion ? nil : .spring(response: 0.52, dampingFraction: 0.64)) {
                greetingAppeared = true
            }
        }
    }

    // MARK: - Step 2: Profile (Name & Age — Clean, Zero Fried Egg)

    private var profileStep: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 26) {
                    PadlockMascotView(expression: .notYetLocked, size: 100, speechFrame: mascotSpeechFrame)
                        .padding(.top, 10)

                    TypewriterMascotText(text: OnboardingScript.profileQuestion, speechFrame: $mascotSpeechFrame)

                    SurfaceCard {
                        VStack(alignment: .leading, spacing: 22) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("名前（ハンドルネームでOK）")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.lockSecondaryText)

                                TextField("例：ニックネーム", text: $nameInput)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(theme.lockInk)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .submitLabel(.done)
                                    .focused($isNameFocused)
                                    .onChange(of: nameInput) { _, newValue in
                                        let sanitized = Self.sanitizeNameInput(newValue)
                                        if sanitized != newValue {
                                            nameInput = sanitized
                                        }
                                    }
                                    .padding(.vertical, 8)
                                    .overlay(alignment: .bottom) {
                                        Rectangle()
                                            .fill(isNameFocused ? theme.accent : theme.lockSurfaceBorder)
                                            .frame(height: isNameFocused ? 2 : 1)
                                    }

                                if nameInput.count >= 18 {
                                    Text("\(nameInput.count) / \(Self.maxNameLength)文字")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(nameInput.count >= Self.maxNameLength ? theme.warning : theme.lockMutedText)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                }
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("年齢")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(theme.lockSecondaryText)
                                    Spacer()
                                    Text("\(ageInput)歳")
                                        .font(.headline.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(theme.accentText)
                                }

                                Picker("年齢", selection: $ageInput) {
                                    ForEach(10...80, id: \.self) { age in
                                        Text("\(age)歳").tag(age)
                                    }
                                }
                                .pickerStyle(.wheel)
                                .frame(height: 132)
                                .clipped()
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)

            Button {
                isNameFocused = false
                primaryTapFeedback()
                advance(to: .estimate)
            } label: {
                WideLabel(title: "つぎへ")
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            TapGesture().onEnded {
                if isNameFocused {
                    isNameFocused = false
                }
            }
        )
    }

    // MARK: - Step 3: Self-Estimated Daily Phone Time

    private var estimateMascotExpression: PadlockMascotView.Expression {
        if estimatedHours <= 2.0 { return .unlockedProof }
        if estimatedHours <= 4.5 { return .notYetLocked }
        if estimatedHours <= 7.5 { return .rejected }
        return .escapeWaiting
    }

    private var estimateStep: some View {
        let reaction = OnboardingScript.estimateReaction(hours: estimatedHours)

        return VStack(spacing: 0) {
            Spacer(minLength: 8)

            PadlockMascotView(expression: estimateMascotExpression, size: 124, speechFrame: mascotSpeechFrame)
                .padding(.bottom, 10)

            // Live mascot reaction positioned above slider so thumb never blocks it
            Text("「\(reaction)」")
                .font(.title3.weight(.bold))
                .foregroundStyle(theme.accentText)
                .id(reaction)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
                .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.68), value: reaction)
                .padding(.bottom, 12)

            TypewriterMascotText(text: OnboardingScript.estimateQuestion(name: currentProfile.displayName), speechFrame: $mascotSpeechFrame)
                .padding(.horizontal, 28)

            Spacer(minLength: 18)

            VStack(spacing: 14) {
                Text(OnboardingScript.estimateHeaderLabel)
                    .font(.caption.weight(.bold))
                    .tracking(2.0)
                    .foregroundStyle(theme.lockSecondaryText)

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(OnboardingScript.formatHours(estimatedHours))
                        .font(.system(size: estimateFigureSize, weight: .heavy))
                        .monospacedDigit()
                        .foregroundStyle(theme.lockInk)
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78), value: estimatedHours)
                    Text("時間 / 日")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(theme.lockSecondaryText)
                }

                Slider(value: $estimatedHours, in: 1.0...12.0, step: 0.5)
                    .tint(theme.accent)
                    .padding(.top, 6)
                    .onChange(of: estimatedHours) { _, _ in
                        lightTapHaptic()
                    }

                HStack {
                    Text("1時間")
                    Spacer()
                    Text("6時間")
                    Spacer()
                    Text("12時間+")
                }
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(theme.lockMutedText)
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 24)

            Button {
                primaryTapFeedback()
                currentProfile.syncToAppGroupIfAvailable(themeID: theme.id.rawValue)
                advance(to: .permission)
            } label: {
                WideLabel(title: "これで決定")
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
    }

    // MARK: - Step 4: Screen Time Permission & Mock System Popup Guide

    private var permissionStep: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    PadlockMascotView(expression: .locked, size: 102, speechFrame: mascotSpeechFrame)
                        .padding(.top, 6)

                    TypewriterMascotText(
                        text: "\(OnboardingScript.permissionLead(estimatedHours: estimatedHours))\n\(OnboardingScript.permissionCallout)",
                        prominent: true,
                        speechFrame: $mascotSpeechFrame
                    )

                    mockPermissionDialogGuide

                    if didDenyScreenTimePermission && screenTimeAuth != .approved {
                        SurfaceCard {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(theme.warning)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(OnboardingScript.permissionDeniedTitle)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(theme.lockInk)
                                    Text(OnboardingScript.permissionDeniedBody)
                                        .font(.caption)
                                        .foregroundStyle(theme.lockSecondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Label {
                            Text(OnboardingScript.permissionNote)
                                .font(.caption)
                                .foregroundStyle(theme.lockSecondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "lock.shield.fill")
                                .foregroundStyle(theme.accentText)
                        }

                        Text(OnboardingScript.permissionPreviewFootnote)
                            .font(.caption2)
                            .foregroundStyle(theme.lockMutedText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }

            VStack(spacing: 10) {
                Button {
                    primaryTapFeedback()
                    if Config.isPart2ScreenTimeEnabled && screenTimeAuth != .approved {
                        Task {
                            let updated = (try? await ScreenTimeBlocker.requestIndividualAuthorization())
                                ?? ScreenTimeBlocker.currentAuthorizationState()
                            screenTimeAuth = updated
                            if updated == .approved {
                                didDenyScreenTimePermission = false
                                continueAfterPermission()
                            } else {
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                                    didDenyScreenTimePermission = true
                                }
                            }
                        }
                    } else {
                        didDenyScreenTimePermission = false
                        continueAfterPermission()
                    }
                } label: {
                    WideLabel(
                        title: didDenyScreenTimePermission
                            ? OnboardingScript.permissionRetryTitle
                            : OnboardingScript.permissionActionTitle,
                        systemImage: "hourglass"
                    )
                }
                .buttonStyle(AppPrimaryButtonStyle())

                if didDenyScreenTimePermission && screenTimeAuth != .approved {
                    Button {
                        lightTapHaptic()
                        startCalculatingSequence()
                    } label: {
                        Text(OnboardingScript.permissionPreviewTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.lockSecondaryText)
                            .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .padding(.top, 8)
        }
        .onAppear {
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true)) {
                    pulsePermitRing = true
                }
            }
        }
        .onDisappear {
            pulsePermitRing = false
        }
    }

    private var mockPermissionDialogGuide: some View {
        VStack(spacing: 10) {
            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    Text("“\(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "ProveLock")”がスクリーンタイムへのアクセスを求めています")
                        .font(.subheadline.weight(.bold))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(theme.lockInk)
                    Text("アクティビティデータ、コンテンツの制限、およびAppやWebサイトの使用状況を確認できるようになります。")
                        .font(.caption2)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(theme.lockSecondaryText)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)

                Divider().overlay(theme.lockSurfaceBorder)

                HStack(spacing: 0) {
                    Text("許可しない")
                        .font(.subheadline)
                        .foregroundStyle(theme.lockMutedText)
                        .frame(maxWidth: .infinity, minHeight: 46)

                    Rectangle()
                        .fill(theme.lockSurfaceBorder)
                        .frame(width: 1, height: 46)

                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(theme.accentSoft)
                            .padding(5)
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(theme.accent, lineWidth: 2.2)
                            .padding(5)
                            .scaleEffect(pulsePermitRing ? 1.05 : 0.96)
                        Text("続ける")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(theme.accentText)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
            }
            .background(theme.lockSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(theme.lockSurfaceBorder, lineWidth: 1)
            )

            HStack {
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up")
                        .font(.caption.weight(.bold))
                        .offset(y: pulsePermitRing ? -3 : 2)
                    Text("次の画面でここをタップ")
                        .font(.caption.weight(.bold))
                }
                .foregroundStyle(theme.accentText)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 6)
        }
    }

    // MARK: - Step 5: Calculating Progress

    private var calculatingStep: some View {
        let messages = usesLiveScreenTimeReport
            ? OnboardingScript.calculatingMessages
            : OnboardingScript.previewCalculatingMessages
        let currentMsg = messages[min(calcMessageIndex, messages.count - 1)]

        return VStack(spacing: 0) {
            Spacer()

            PadlockMascotView(expression: .judging, size: 142)
                .padding(.bottom, 30)

            VStack(spacing: 16) {
                Text(currentMsg)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(theme.lockInk)
                    .multilineTextAlignment(.center)
                    .id(calcMessageIndex)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 6)),
                        removal: .opacity.combined(with: .offset(y: -6))
                    ))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: calcMessageIndex)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(theme.lockRingTrack)
                            .frame(height: 8)
                        Capsule()
                            .fill(theme.accent)
                            .frame(width: max(12, geo.size.width * calcProgress), height: 8)
                    }
                }
                .frame(height: 8)
                .padding(.horizontal, 40)

                Text("\(Int((calcProgress * 100).rounded()))%")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(theme.lockSecondaryText)
            }

            Spacer()
        }
        .padding(.horizontal, 24)
    }

    private func continueAfterPermission() {
        if screenTimeAuth == .approved {
            Notifications.requestAuthorizationIfNeeded()
        }
        blockedSelectionSummary = ScreenTimeBlocker.selectionSummary(from: selectionStore)
        if Config.isPart2ScreenTimeEnabled && screenTimeAuth == .approved && blockedSelectionSummary.isEmpty {
            includedAppSelectionStep = true
            advance(to: .appSelection)
        } else {
            includedAppSelectionStep = false
            startCalculatingSequence()
        }
    }

    private func loadOnboardingAppSelection() {
        #if canImport(FamilyControls) && !targetEnvironment(simulator)
        isLoadingAppSelection = true
        defer { isLoadingAppSelection = false }
        if let data = try? selectionStore.loadSelectionData(),
           let decoded = try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: data) {
            onboardingAppSelection = decoded
            blockedSelectionSummary = ScreenTimeSelectionSummary(
                applicationCount: decoded.applicationTokens.count,
                categoryCount: decoded.categoryTokens.count,
                webDomainCount: decoded.webDomainTokens.count
            )
        } else {
            onboardingAppSelection = FamilyActivitySelection()
            blockedSelectionSummary = .empty
        }
        #else
        blockedSelectionSummary = ScreenTimeBlocker.selectionSummary(from: selectionStore)
        #endif
    }

    #if canImport(FamilyControls) && !targetEnvironment(simulator)
    private func persistOnboardingAppSelection(_ newSelection: FamilyActivitySelection) {
        if let encoded = try? PropertyListEncoder().encode(newSelection) {
            try? selectionStore.saveSelectionData(encoded)
            Notifications.requestAuthorizationIfNeeded()
        }
        blockedSelectionSummary = ScreenTimeSelectionSummary(
            applicationCount: newSelection.applicationTokens.count,
            categoryCount: newSelection.categoryTokens.count,
            webDomainCount: newSelection.webDomainTokens.count
        )
    }
    #endif

    // MARK: - Step 4.5: Target App Selection (Optional, prevents empty-shield locks)

    private var appSelectionStep: some View {
        let hasSelection = !blockedSelectionSummary.isEmpty
        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    PadlockMascotView(expression: hasSelection ? .unlockedProof : .locked, size: 102, speechFrame: mascotSpeechFrame)
                        .padding(.top, 6)

                    TypewriterMascotText(
                        text: hasSelection
                            ? "準備バッチリ。\nこのアプリをロック対象にするよ。"
                            : "つぎに、ロック中に止める\nSNSや動画アプリを選ぼう。",
                        prominent: true,
                        speechFrame: $mascotSpeechFrame
                    )

                    SurfaceCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 10) {
                                Image(systemName: "apps.iphone")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(hasSelection ? theme.accentText : theme.warning)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("ブロックする対象")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(theme.lockInk)
                                    Text(blockedSelectionSummary.shortLabel)
                                        .font(.footnote.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(hasSelection ? theme.accentText : theme.lockSecondaryText)
                                }
                                Spacer()
                            }

                            Text("選んだアプリやカテゴリは、ProveLock のロック中に自動でシールドされます。あとから設定画面でも変更できます。")
                                .font(.caption)
                                .foregroundStyle(theme.lockSecondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }

            VStack(spacing: 10) {
                if hasSelection {
                    Button {
                        primaryTapFeedback()
                        startCalculatingSequence()
                    } label: {
                        WideLabel(title: "この対象で診断へ進む", systemImage: "arrow.right")
                    }
                    .buttonStyle(AppPrimaryButtonStyle())

                    Button {
                        lightTapHaptic()
                        showingAppPicker = true
                    } label: {
                        WideLabel(title: "対象を選び直す", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(AppSecondaryButtonStyle())
                } else {
                    Button {
                        primaryTapFeedback()
                        showingAppPicker = true
                    } label: {
                        WideLabel(title: "ブロック対象アプリを選ぶ", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(AppPrimaryButtonStyle())

                    Button {
                        lightTapHaptic()
                        startCalculatingSequence()
                    } label: {
                        Text("あとで設定する")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.lockSecondaryText)
                            .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .padding(.top, 8)
        }
    }

    private func startCalculatingSequence() {
        reportInterval = Self.makeStableReportInterval()
        currentProfile.syncToAppGroupIfAvailable(themeID: theme.id.rawValue)
        calcTask?.cancel()
        calcProgress = 0
        calcMessageIndex = 0
        advance(to: .calculating)

        calcTask = Task { @MainActor in
            let steps: [(Double, Int, UInt64)] = [
                (0.32, 0, 520),
                (0.68, 1, 560),
                (1.00, 2, 520)
            ]
            for (target, msgIdx, sleepMs) in steps {
                guard !Task.isCancelled else { return }
                calcMessageIndex = msgIdx
                lightTapHaptic()
                withAnimation(reduceMotion ? nil : .easeInOut(duration: Double(sleepMs) / 1000.0)) {
                    calcProgress = target
                }
                try? await Task.sleep(for: .milliseconds(sleepMs))
            }
            guard !Task.isCancelled else { return }
            mediumTapHaptic()
            LockSoundEngine.shared.play(.pinClick)
            advance(to: .gapReveal)
        }
    }

    // MARK: - Step 6: Gap Reveal (Visual Split-Bar Diagram + Count-Up)

    private var gapMascotExpression: PadlockMascotView.Expression {
        switch diagnosis.gapCategory {
        case .muchLonger, .longer: return .rejected
        case .aboutSame: return .notYetLocked
        case .shorter, .muchShorter: return .unlockedProof
        }
    }

    private var gapRevealStep: some View {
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
                                Text("推定 vs 実際（1日あたり）")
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
                                    Text("キミの推定")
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
                        Text("※プレビュー診断（Screen Time 承認後に実測値へ自動切替）")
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
                                Text("推定 vs 実際（1日あたり）")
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
                                    Text("キミの推定")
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
                        Text("※プレビュー診断（Screen Time 承認後に実測値へ自動切替）")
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

    private func legendDot(color: Color, label: String) -> some View {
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

    private func openStatColumn(title: String, value: String) -> some View {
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

    private var hourlyTrendStep: some View {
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

                                HStack(alignment: .bottom, spacing: 3.5) {
                                    ForEach(diag.hourlyBuckets) { bucket in
                                        let isPeak = bucket.hour == peak
                                        let isHot = bucket.minutes >= Double(peakMins) * 0.72
                                        let ratio = max(0.05, bucket.minutes / yMax)
                                        let barHeight = max(6, 152 * CGFloat(ratio))

                                        VStack(spacing: 4) {
                                            if isPeak {
                                                Image(systemName: "arrowtriangle.down.fill")
                                                    .font(.caption2)
                                                    .foregroundStyle(theme.accent)
                                                    .scaleEffect(hourlyBarsRevealed || reduceMotion ? 1.0 : 0.2)
                                                    .opacity(hourlyBarsRevealed || reduceMotion ? 1.0 : 0)
                                                    .animation(
                                                        reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.55).delay(0.55),
                                                        value: hourlyBarsRevealed
                                                    )
                                            } else {
                                                Color.clear.frame(width: 11, height: 11)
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

                                HStack(alignment: .bottom, spacing: 3.5) {
                                    ForEach(diag.hourlyBuckets) { bucket in
                                        let isPeak = bucket.hour == peak
                                        let isHot = bucket.minutes >= Double(peakMins) * 0.72
                                        let ratio = max(0.05, bucket.minutes / yMax)
                                        let barHeight = max(6, 152 * CGFloat(ratio))

                                        VStack(spacing: 4) {
                                            if isPeak {
                                                Image(systemName: "arrowtriangle.down.fill")
                                                    .font(.caption2)
                                                    .foregroundStyle(theme.accent)
                                                    .scaleEffect(hourlyBarsRevealed || reduceMotion ? 1.0 : 0.2)
                                                    .opacity(hourlyBarsRevealed || reduceMotion ? 1.0 : 0)
                                                    .animation(
                                                        reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.55).delay(0.55),
                                                        value: hourlyBarsRevealed
                                                    )
                                            } else {
                                                Color.clear.frame(width: 11, height: 11)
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
                WideLabel(title: "この先の時間を見る")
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

    private func referenceLine(label: String) -> some View {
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

    private var lifeProjectionStep: some View {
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

                                let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 10)
                                LazyVGrid(columns: columns, spacing: 5) {
                                    ForEach(0..<100, id: \.self) { idx in
                                        let isPhoneCell = idx < filledCells
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(
                                                isPhoneCell && (lifeMatrixRevealed || reduceMotion)
                                                    ? theme.warning
                                                    : theme.lockRingTrack
                                            )
                                            .aspectRatio(1.45, contentMode: .fit)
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
                            Text("\(diag.targetAgePlusTen)歳まで")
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

                                let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 10)
                                LazyVGrid(columns: columns, spacing: 5) {
                                    ForEach(0..<100, id: \.self) { idx in
                                        let isPhoneCell = idx < filledCells
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(
                                                isPhoneCell && (lifeMatrixRevealed || reduceMotion)
                                                    ? theme.warning
                                                    : theme.lockRingTrack
                                            )
                                            .aspectRatio(1.45, contentMode: .fit)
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
                            Text("\(diag.targetAgePlusTen)歳まで")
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

    private var replacementStep: some View {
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

    private func replacementVisualRow(
        item: ReplacementBenchmark,
        multiples: Double,
        targetAge: Int,
        rowIndex: Int
    ) -> some View {
        let wholeUnits = Int(floor(multiples))
        let fraction = multiples - Double(wholeUnits)
        let maxDisplayIcons = 8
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

    private var conceptMascotExpression: PadlockMascotView.Expression {
        switch selectedMethod {
        case .photoAI: return .judging
        case .timer: return .timerRunning
        case .plainBlock: return .locked
        }
    }

    private var conceptStep: some View {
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

    private func enterSlideToLockStep() {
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

    private func slideToLockStage(activeZoom: CGFloat) -> some View {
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

    private func triggerLockSlamAndZoom() {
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

            let duration: TimeInterval = reduceMotion ? 0.32 : 0.72
            zoomStartDate = Date()
            onStartZoomReveal(duration)
        }
    }

    private func computeZoomProgress(at date: Date) -> CGFloat {
        guard let start = zoomStartDate else { return 0 }
        let duration: TimeInterval = reduceMotion ? 0.32 : 0.72
        let elapsed = max(0, date.timeIntervalSince(start))
        return CGFloat(min(1.0, elapsed / duration))
    }

    private func finishOnboarding() {
        var profile = currentProfile
        profile.peakHour = diagnosis.peakHour
        profile.syncToAppGroupIfAvailable(themeID: theme.id.rawValue)
        zoomStartDate = nil
        onComplete(profile)
    }

    // MARK: - Navigation & Haptics

    private func advance(to next: Step) {
        stepEnteredAt = Date()
        mascotSpeechFrame = .resting
        isMovingForward = true
        withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.84)) {
            step = next
        }
    }

    private func goBack() {
        guard let currentIndex = Step.allCases.firstIndex(of: step), currentIndex > 0 else { return }
        var prevIndex = currentIndex - 1
        if Step.allCases[prevIndex] == .calculating && prevIndex > 0 {
            prevIndex -= 1
        }
        if Step.allCases[prevIndex] == .appSelection && !(Config.isPart2ScreenTimeEnabled && screenTimeAuth == .approved) && prevIndex > 0 {
            prevIndex -= 1
        }
        stepEnteredAt = Date()
        mascotSpeechFrame = .resting
        isMovingForward = false
        withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.86)) {
            step = Step.allCases[prevIndex]
        }
    }

    private func primaryTapFeedback() {
        mediumTapHaptic()
        LockSoundEngine.shared.play(.pinClick)
    }

    private func mediumTapHaptic() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func lightTapHaptic() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

// MARK: - Character-by-Character Typewriter Mascot Speech (Zero Layout Shift)

private struct TypewriterMascotText: View {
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

private struct CountUpValueText: View {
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

private struct OnboardingSlidePadlockView: View {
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

private struct OnboardingShackleShape: Shape {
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

private struct OnboardingStageWithArchHoleShape: Shape {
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

private struct OnboardingSlideMouthView: View {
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

private struct OnboardingMouthShape: Shape {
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
private struct OnboardingLiveReportContainer: View {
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
