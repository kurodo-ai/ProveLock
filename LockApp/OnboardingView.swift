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
    let onDismiss: () -> Void
    let onComplete: (OnboardingProfile) -> Void

    @Environment(\.appTheme) var theme
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    // Dynamic Type scaling — unified default sans design (no rounded-vs-Japanese font clash)
    @ScaledMetric(relativeTo: .largeTitle) var estimateFigureSize: CGFloat = 60
    @ScaledMetric(relativeTo: .largeTitle) var peakFigureSize: CGFloat = 38
    @ScaledMetric(relativeTo: .largeTitle) var lifePercentFigureSize: CGFloat = 64
    @ScaledMetric(relativeTo: .title) var lifeMetricSize: CGFloat = 28
    @ScaledMetric(relativeTo: .title2) var multipleBadgeSize: CGFloat = 26

    @State var step: Step = .greeting
    @State var isMovingForward: Bool = true
    @State var nameInput: String = ""
    @State var ageInput: Int = 17
    @State var estimatedHours: Double = 4.0

    @State var calcProgress: Double = 0
    @State var calcMessageIndex: Int = 0
    @State var calcTask: Task<Void, Never>?

    // Per-step animation triggers
    @State var stepEnteredAt: Date = Date()
    @State var gapBarsRevealed: Bool = false
    @State var hourlyBarsRevealed: Bool = false
    @State var lifeMatrixRevealed: Bool = false
    @State var replacementRevealed: Bool = false
    @State var greetingAppeared: Bool = false

    @State var selectedMethod: OnboardingBlockMethod = .photoAI
    @State var mascotSpeechFrame: PadlockMascotView.SpeechMouthFrame = .resting

    // Final slide-to-lock + 120Hz shackle portal zoom-in state
    @State var lockDragProgress: CGFloat = 0 // 0 = open, 1 = slammed shut
    @State var isLockedShut: Bool = false
    @State var bodyRecoilY: CGFloat = 0
    @State var bodyScaleX: CGFloat = 1.0
    @State var bodyScaleY: CGFloat = 1.0
    @State var zoomStartDate: Date?
    @State var didPassMidHaptic: Bool = false
    @State var didFinishTransition: Bool = false
    @State var guideArrowBob: Bool = false
    @State var pulsePermitRing: Bool = false

    @State var screenTimeAuth: ScreenTimeAuthorizationState = ScreenTimeBlocker.currentAuthorizationState()
    @State var didDenyScreenTimePermission: Bool = false
    @State var includedAppSelectionStep: Bool = false
    @State var reportInterval: DateInterval = OnboardingView.makeStableReportInterval()
    @State var blockedSelectionSummary: ScreenTimeSelectionSummary = .empty
    @State var showingAppPicker: Bool = false
    @State var isLoadingAppSelection: Bool = false
    #if canImport(FamilyControls) && !targetEnvironment(simulator)
    @State var onboardingAppSelection = FamilyActivitySelection()
    #endif
    @FocusState var isNameFocused: Bool

    var selectionStore: FileRecordStore {
        FileRecordStore(directory: AppModel.resolvedStorageDirectory())
    }

    var usesLiveScreenTimeReport: Bool {
        screenTimeAuth == .approved
    }

    /// Progress-bar steps actually traversed in this session so the bar never skips ahead.
    var activeProgressSteps: [Step] {
        let shouldIncludeAppSelection: Bool = {
            if includedAppSelectionStep || step == .appSelection { return true }
            if step.rawValue <= Step.permission.rawValue {
                return blockedSelectionSummary.isEmpty && !didDenyScreenTimePermission
            }
            return false
        }()
        return Step.allCases.filter { candidate in
            guard candidate.showsProgressBar else { return false }
            if candidate == .appSelection { return shouldIncludeAppSelection }
            return true
        }
    }

    var currentProgressValue: Double {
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
    var last7DaysDailyFilter: DeviceActivityFilter {
        DeviceActivityFilter(
            segment: .daily(during: reportInterval),
            users: .all,
            devices: .init([.iPhone])
        )
    }

    var last7DaysHourlyFilter: DeviceActivityFilter {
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

    var currentProfile: OnboardingProfile {
        OnboardingProfile(
            name: Self.sanitizeNameInput(nameInput).trimmingCharacters(in: .whitespacesAndNewlines),
            age: ageInput,
            estimatedDailyHours: estimatedHours,
            completedAt: Date()
        )
    }

    var diagnosis: OnboardingDiagnosis {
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
    func onboardingLayer(activeZoom: CGFloat) -> some View {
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

    var stepTransition: AnyTransition {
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

    func topNavigationBar(showProgress: Bool) -> some View {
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

    var greetingStep: some View {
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

    var profileStep: some View {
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

                                Text("スマホに使う“残りの人生時間”を計算するために使います")
                                    .font(.caption2)
                                    .foregroundStyle(theme.lockMutedText)
                                    .frame(maxWidth: .infinity, alignment: .center)
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)

            if !isNameFocused {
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
            } else {
                Button {
                    isNameFocused = false
                } label: {
                    WideLabel(title: "入力を完了")
                }
                .buttonStyle(AppSecondaryButtonStyle())
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            }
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

    var estimateMascotExpression: PadlockMascotView.Expression {
        if estimatedHours <= 2.0 { return .unlockedProof }
        if estimatedHours <= 4.5 { return .notYetLocked }
        if estimatedHours <= 7.5 { return .rejected }
        return .escapeWaiting
    }

    var estimateStep: some View {
        let reaction = OnboardingScript.estimateReaction(hours: estimatedHours)

        return VStack(spacing: 0) {
            Spacer(minLength: 8)

            PadlockMascotView(expression: estimateMascotExpression, size: 124, speechFrame: mascotSpeechFrame)
                .padding(.bottom, 10)

            TypewriterMascotText(text: OnboardingScript.estimateQuestion(name: currentProfile.displayName), speechFrame: $mascotSpeechFrame)
                .padding(.horizontal, 28)
                .padding(.bottom, 10)

            // Live mascot reaction directly below the question and above the slider
            Text("「\(reaction)」")
                .font(.title3.weight(.bold))
                .foregroundStyle(theme.accentText)
                .id(reaction)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
                .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.68), value: reaction)

            Spacer(minLength: 14)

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

    var permissionStep: some View {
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
                    if screenTimeAuth != .approved {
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

    var mockPermissionDialogGuide: some View {
        VStack(spacing: 8) {
            StatusPill(
                title: "これから表示される画面の見本",
                foreground: theme.lockSecondaryText,
                background: theme.lockSurfaceOpaque
            )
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

    var calculatingStep: some View {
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

    func continueAfterPermission() {
        if screenTimeAuth == .approved {
            Notifications.requestAuthorizationIfNeeded()
        }
        blockedSelectionSummary = ScreenTimeBlocker.selectionSummary(from: selectionStore)
        if screenTimeAuth == .approved && blockedSelectionSummary.isEmpty {
            includedAppSelectionStep = true
            advance(to: .appSelection)
        } else {
            includedAppSelectionStep = false
            startCalculatingSequence()
        }
    }

    func loadOnboardingAppSelection() {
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
    func persistOnboardingAppSelection(_ newSelection: FamilyActivitySelection) {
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

    var appSelectionStep: some View {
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

                            Text("選んだアプリやカテゴリは、ProveLock のロック中に自動でブロックされます。あとから設定画面でも変更できます。")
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

    func startCalculatingSequence() {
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

    // MARK: - Navigation & Haptics

    func advance(to next: Step) {
        stepEnteredAt = Date()
        mascotSpeechFrame = .resting
        isMovingForward = true
        withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.84)) {
            step = next
        }
    }

    func goBack() {
        guard let currentIndex = Step.allCases.firstIndex(of: step), currentIndex > 0 else { return }
        var prevIndex = currentIndex - 1
        if Step.allCases[prevIndex] == .calculating && prevIndex > 0 {
            prevIndex -= 1
        }
        if Step.allCases[prevIndex] == .appSelection && !(screenTimeAuth == .approved) && prevIndex > 0 {
            prevIndex -= 1
        }
        stepEnteredAt = Date()
        mascotSpeechFrame = .resting
        isMovingForward = false
        withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.86)) {
            step = Step.allCases[prevIndex]
        }
    }

    func primaryTapFeedback() {
        mediumTapHaptic()
        LockSoundEngine.shared.play(.pinClick)
    }

    func mediumTapHaptic() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    func lightTapHaptic() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

