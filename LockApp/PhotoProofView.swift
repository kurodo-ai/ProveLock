import LockCore
import SwiftUI

struct PhotoProofView: View {
    let todo: TodoItem

    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showingCamera = false
    @State private var capturedImage: UIImage?
    @State private var capturedDay: DayKey?
    @State private var isSubmitting = false
    @State private var verdict: JudgeVerdict?
    @State private var errorMessage: String?
    @State private var celebration: UnlockCelebration?
    @State private var showingEscape = false
    @AppStorage("provelock_has_completed_photo_proof") private var hasCompletedPhotoProof = false
    @State private var showShootingTips = false

    private var itemSnapshot: TodoItemSnapshot? {
        model.snapshot.items.first { $0.item.id == todo.id }
    }

    private var isCompleted: Bool {
        if let verdict, verdict.matches { return true }
        if case .completed = itemSnapshot?.state { return true }
        return false
    }

    private var canOfferPostFailureEscape: Bool {
        guard !isCompleted && !isSubmitting else { return false }
        let failedOrRejected = (verdict != nil && verdict?.matches == false) || errorMessage != nil
        guard failedOrRejected else { return false }
        if model.config.mode == .allDaily {
            return model.isLockActive
        }
        if let state = itemSnapshot?.state {
            switch state {
            case .locked, .timerRunning, .plainActive:
                return true
            default:
                return false
            }
        }
        return false
    }

    private var photoMascotExpression: PadlockMascotView.Expression {
        if isSubmitting { return .judging }
        if let verdict { return verdict.matches ? .unlockedProof : .rejected }
        if isCompleted { return .unlockedProof }
        return .locked
    }

    var body: some View {
        NavigationStack {
            Group {
                if !model.hasPhotoConsent {
                    consentView
                } else {
                    captureAndJudgeView
                }
            }
            .background(LockAtmosphereBackground())
            .navigationTitle("写真で解除")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $showingCamera) {
                CameraPicker(
                    onCapture: { image in
                        capturedImage = image
                        capturedDay = model.todayDayKey
                        verdict = nil
                        errorMessage = nil
                        showingCamera = false
                    },
                    onCancel: { showingCamera = false }
                )
                .ignoresSafeArea()
                .overlay {
                    if scenePhase != .active {
                        PrivacyCoverView()
                            .ignoresSafeArea()
                    }
                }
            }
        }
        .sheet(isPresented: $showingEscape, onDismiss: {
            model.refresh()
            if !model.isLockActive || isCompleted {
                dismiss()
            }
        }) {
            let targetId = model.config.mode == .allDaily ? nil : todo.id
            let targetTitle = model.config.mode == .allDaily ? "今日の予定" : todo.title
            EscapeView(todoId: targetId, targetTitle: targetTitle)
        }
        .unlockCelebrationOverlay($celebration)
        .overlay {
            if scenePhase != .active {
                PrivacyCoverView()
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        }
    }

    // MARK: - First-time Mandatory Privacy Consent

    private var consentView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Open editorial header
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "hand.raised.fill")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(theme.accentText)
                            .accessibilityHidden(true)
                        Text("写真を撮る前に")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(theme.lockInk)
                    }
                    Text("最初に一度だけ確認しています。写真は保存されません。")
                        .font(.footnote)
                        .foregroundStyle(theme.lockSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                SurfaceCard {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 12) {
                            consentBullet("その場でカメラ撮影（写真フォルダからは選べません）", icon: "camera")
                            consentBullet("確認のため外部AI（\(Config.activeAIProviderDisplayName)）へ一時送信", icon: "sparkles")
                            consentBullet("iPhoneには保存せず、確認後すぐ削除", icon: "trash")
                        }

                        Divider().overlay(theme.lockSurfaceBorder)

                        Text("顔や個人情報が写らないように撮ってください。")
                            .font(.caption)
                            .foregroundStyle(theme.lockSecondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !model.isAPIKeyConfigured {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "key.slash")
                            .foregroundStyle(theme.warning)
                            .padding(.top, 1)
                            .accessibilityHidden(true)
                        Text("現在、写真判定は一時停止中です。タイマーまたは途中解除（3分待ち）を使ってください。")
                            .font(.footnote)
                            .foregroundStyle(theme.lockInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(theme.warningSoft)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(theme.warning.opacity(0.30), lineWidth: 1)
                            )
                    )
                }

                Button {
                    Haptics.selection()
                    model.hasPhotoConsent = true
                } label: {
                    WideLabel(title: model.isAPIKeyConfigured ? "同意して進む" : "写真判定は一時停止中")
                }
                .buttonStyle(AppPrimaryButtonStyle())
                .disabled(!model.isAPIKeyConfigured)


            }
            .padding(20)
        }
    }

    private func consentBullet(_ text: String, icon: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(theme.accentText)
                .padding(.top, 2)
            Text(text)
                .font(.footnote)
                .foregroundStyle(theme.lockSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Capture & Judge

    private var preCaptureContextLine: String {
        let scheduleText = Fmt.schedule(todo.schedule, today: model.todayDayKey)
        let outcome = model.dayOutcome
        if isCompleted {
            return "\(scheduleText) · クリア済み"
        }
        if model.config.mode == .perTodo {
            return "\(scheduleText) · AIが確認すると解除されます"
        }
        if outcome.unresolvedCount <= 1 {
            return "\(scheduleText) · これをクリアすると全部解除"
        }
        return "\(scheduleText) · あと\(outcome.unresolvedCount)件で全解除（\(outcome.achievedCount)/\(outcome.totalCount)）"
    }

    @ViewBuilder
    private var captureAndJudgeView: some View {
        if let image = capturedImage {
            capturedPreviewView(image: image)
        } else {
            ViewThatFits(in: .vertical) {
                preCaptureBriefingContent(useSpacer: true)
                ScrollView {
                    preCaptureBriefingContent(useSpacer: false)
                }
            }
        }
    }

    private func preCaptureBriefingContent(useSpacer: Bool) -> some View {
        VStack(spacing: 20) {
            if useSpacer { Spacer(minLength: 8) }

            VStack(spacing: 12) {
                PadlockMascotView(
                    expression: photoMascotExpression,
                    size: dynamicTypeSize.isAccessibilitySize ? 68 : 88,
                    isDecorative: false,
                    interactive: true
                )
                .frame(
                    width: dynamicTypeSize.isAccessibilitySize ? 68 : 88,
                    height: dynamicTypeSize.isAccessibilitySize ? 68 : 88
                )

                VStack(spacing: 4) {
                    Text(todo.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(theme.lockInk)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(preCaptureContextLine)
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(theme.lockSecondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity)

            SurfaceCard {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. Target subject
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: todo.trimmedPhotoHint != nil || !PhotoTitleClarity.needsPhotoHint(title: todo.title, photoHint: nil)
                              ? "camera.viewfinder"
                              : "exclamationmark.triangle.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(
                                todo.trimmedPhotoHint == nil && PhotoTitleClarity.needsPhotoHint(title: todo.title, photoHint: nil)
                                    ? theme.warning
                                    : theme.accentText
                            )
                            .frame(width: 22)
                            .padding(.top, 1)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 4) {
                            if let hint = todo.trimmedPhotoHint {
                                Text("撮るもの：\(hint)")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(theme.lockInk)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("はっきり写るように撮ってください。")
                                    .font(.caption)
                                    .foregroundStyle(theme.lockSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else if PhotoTitleClarity.needsPhotoHint(title: todo.title, photoHint: nil) {
                                Text("この名前だけだとAIが判定しにくい場合があります")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(theme.lockInk)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(
                                    model.isConfigEditBlocked
                                        ? "取り組んだものが分かるように撮ってください（解除後、予定の編集で「撮るもの」を設定すると通りやすくなります）。"
                                        : "取り組んだものが分かるように撮るか、予定の編集で「撮るもの」を設定してください。"
                                )
                                    .font(.caption)
                                    .foregroundStyle(theme.lockSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                Text("「\(todo.title)」に取り組んだことが分かる写真を撮ってください")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(theme.lockInk)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(photoExampleGuidance)
                                    .font(.caption)
                                    .foregroundStyle(theme.lockSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    Rectangle()
                        .fill(theme.lockSurfaceBorder)
                        .frame(height: 0.75)

                    HStack(spacing: 6) {
                        Image(systemName: "lock.shield")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.lockMutedText)
                            .accessibilityHidden(true)
                        Text("写真は保存されず、確認後すぐ削除されます")
                            .font(.caption)
                            .foregroundStyle(theme.lockSecondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        Haptics.selection()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
                            showShootingTips.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text("撮影のコツとプライバシー")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(theme.accentText)
                            Spacer(minLength: 6)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.lockMutedText)
                                .rotationEffect(.degrees(showShootingTips ? 180 : 0))
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("撮影のコツとプライバシー")
                    .accessibilityValue(showShootingTips ? "展開中" : "折りたたみ中")

                    if showShootingTips {
                        shootingTipsList
                            .transition(.opacity)
                    }
                }
            }

            if !model.isAPIKeyConfigured {
                apiKeyUnavailableCard
            }

            if useSpacer { Spacer(minLength: 4) }

            actionButtons
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private var photoExampleGuidance: String {
        let lower = todo.title
        let cleaningWords = ["片づけ", "片付け", "掃除", "整理", "洗濯", "皿洗い", "キッチン", "部屋"]
        if cleaningWords.contains(where: { lower.contains($0) }) {
            return "片づいた机や床・部屋全体など、取り組んだ様子が伝わる写真を1枚撮ります。"
        }
        return "取り組んだ場所やモノ（机・ノート・器具など）がはっきり伝わる写真を1枚撮ります。"
    }

    private var shootingTipsList: some View {
        VStack(alignment: .leading, spacing: 10) {
            briefingRow(
                icon: "checkmark.circle.fill",
                tint: theme.success,
                title: "明るく・全体がわかる角度で",
                detail: "ピントを合わせると数秒で確認できます"
            )
            briefingRow(
                icon: "xmark.circle.fill",
                tint: theme.danger,
                title: "暗い・ブレた・関係ない写真は通りません",
                detail: "その場でのカメラ撮影のみ（写真フォルダ不可）"
            )
            briefingRow(
                icon: "lock.shield.fill",
                tint: theme.accentText,
                title: "保存せず確認後すぐ削除",
                detail: "\(Config.activeAIProviderDisplayName) で一時的に確認します（顔・個人情報は避けてください）"
            )
        }
    }

    private func briefingRow(icon: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 22)
                .padding(.top, 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.lockInk)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(theme.lockSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var apiKeyUnavailableCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "key.slash")
                .foregroundStyle(theme.warning)
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text("現在、写真判定を利用できません。")
                .font(.footnote)
                .foregroundStyle(theme.lockInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(theme.warningSoft)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(theme.warning.opacity(0.30), lineWidth: 1)
                )
        )
    }

    private func capturedPreviewView(image: UIImage) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Open editorial header directly above the hero photo frame
                VStack(alignment: .leading, spacing: 4) {
                    Text(todo.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(theme.lockInk)
                        .fixedSize(horizontal: false, vertical: true)
                    if let hint = todo.trimmedPhotoHint {
                        Label("撮るもの：\(hint)", systemImage: "camera.viewfinder")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.accentText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 2)

                if !model.isAPIKeyConfigured {
                    apiKeyUnavailableCard
                }

                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 280)
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .opacity(scenePhase == .active ? 1 : 0)
                            .accessibilityLabel("撮影した写真")
                    }
                    .overlay {
                        if isSubmitting {
                            ZStack {
                                Color.black.opacity(0.62)
                                VStack(spacing: 12) {
                                    PadlockMascotView(
                                        expression: .judging,
                                        size: 96,
                                        isDecorative: true,
                                        interactive: false
                                    )
                                    VStack(spacing: 4) {
                                        Text("写真を確認中…")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(.white)
                                        Text("数秒で終わります")
                                            .font(.caption)
                                            .foregroundStyle(.white.opacity(0.78))
                                    }
                                }
                                .padding(20)
                            }
                            .transition(.opacity)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(
                                isSubmitting ? theme.accent.opacity(0.55) : theme.lockSurfaceBorder,
                                lineWidth: isSubmitting ? 1.5 : 1
                            )
                    )
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: isSubmitting)

                if let verdict {
                    let outcome = model.dayOutcome
                    SurfaceCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 12) {
                                PadlockMascotView(
                                    expression: verdict.matches ? .unlockedProof : .rejected,
                                    size: 52,
                                    isDecorative: true,
                                    interactive: true
                                )
                                .frame(width: 52, height: 52)

                                HStack(spacing: 6) {
                                    Image(systemName: verdict.matches ? "checkmark.seal.fill" : "xmark.circle.fill")
                                        .accessibilityHidden(true)
                                    Text(verdict.matches ? "クリア" : "別の写真で撮り直してください")
                                }
                                .font(.headline)
                                .foregroundStyle(verdict.matches ? theme.accentText : theme.danger)
                            }

                            if verdict.matches {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(outcome.proofCompletionSummary)
                                        .font(.footnote.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(theme.lockInk)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if model.proofStreak > 0 {
                                        Label("\(model.proofStreak)日連続", systemImage: "flame.fill")
                                            .font(.caption.weight(.bold).monospacedDigit())
                                            .foregroundStyle(theme.accentText)
                                    }
                                }
                            }

                            if !verdict.reason.isEmpty {
                                Text(verdict.reason)
                                    .font(.footnote)
                                    .foregroundStyle(theme.lockSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                if let errorMessage {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(theme.danger)
                            .padding(.top, 1)
                            .accessibilityHidden(true)
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(theme.lockInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(theme.danger.opacity(0.10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(theme.danger.opacity(0.28), lineWidth: 1)
                            )
                    )
                }

                actionButtons
            }
            .padding(20)
        }
    }
    @ViewBuilder
    private var actionButtons: some View {
        VStack(spacing: 10) {
            if let verdict, verdict.matches {
                Button {
                    dismiss()
                } label: {
                    WideLabel(title: "今日に戻る")
                }
                .buttonStyle(AppPrimaryButtonStyle())
            } else if capturedImage != nil, let verdict, !verdict.matches {
                Button {
                    Haptics.selection()
                    if CameraPicker.isAvailable && !CameraPicker.isAccessDenied {
                        showingCamera = true
                    } else {
                        capturedImage = nil
                        self.verdict = nil
                        errorMessage = nil
                    }
                } label: {
                    WideLabel(title: "別の写真を撮り直す", systemImage: "camera.fill")
                }
                .buttonStyle(AppPrimaryButtonStyle())
                .disabled(isSubmitting)

                Button {
                    Haptics.selection()
                    startPhotoSubmission()
                } label: {
                    if isSubmitting {
                        HStack(spacing: 8) {
                            ProgressView()
                                .tint(theme.lockInk)
                            Text("確認中…")
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        WideLabel(title: "同じ写真でもう一度確認する", systemImage: "arrow.clockwise")
                    }
                }
                .buttonStyle(AppSecondaryButtonStyle())
                .disabled(isSubmitting || !model.isAPIKeyConfigured)
            } else if capturedImage != nil {
                Button {
                    Haptics.selection()
                    startPhotoSubmission()
                } label: {
                    if isSubmitting {
                        HStack(spacing: 8) {
                            ProgressView()
                                .tint(theme.primaryButtonForeground)
                            Text("確認中…")
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        WideLabel(title: "この写真で確認する", systemImage: "paperplane.fill")
                    }
                }
                .buttonStyle(AppPrimaryButtonStyle())
                .disabled(isSubmitting || !model.isAPIKeyConfigured)

                Button {
                    Haptics.selection()
                    if CameraPicker.isAvailable && !CameraPicker.isAccessDenied {
                        showingCamera = true
                    } else {
                        capturedImage = nil
                        verdict = nil
                        errorMessage = nil
                    }
                } label: {
                    WideLabel(title: "撮り直す")
                }
                .buttonStyle(AppSecondaryButtonStyle())
                .disabled(isSubmitting)
            } else if CameraPicker.isAccessDenied {
                VStack(spacing: 10) {
                    Text("カメラへのアクセスがオフです。iPhoneの「設定」から許可してください。")
                        .font(.footnote)
                        .foregroundStyle(theme.lockSecondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        Haptics.selection()
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        WideLabel(title: "iPhone の設定を開く", systemImage: "gearshape")
                    }
                    .buttonStyle(AppSecondaryButtonStyle())
                }
            } else if CameraPicker.isAvailable {
                Button {
                    Haptics.selection()
                    showingCamera = true
                } label: {
                    WideLabel(
                        title: model.isAPIKeyConfigured ? "カメラで撮る" : "写真判定は一時停止中",
                        systemImage: "camera.fill"
                    )
                }
                .buttonStyle(AppPrimaryButtonStyle())
                .disabled(!model.isAPIKeyConfigured)
            } else {
                Text("この端末ではカメラを利用できません。")
                    .font(.footnote)
                    .foregroundStyle(theme.lockSecondaryText)
                    .padding()
            }

            if model.remainingPhotoJudgeCount <= 5 && !isCompleted {
                Text("今日の写真確認：残り \(model.remainingPhotoJudgeCount)回")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(model.remainingPhotoJudgeCount == 0 ? theme.warning : theme.lockMutedText)
                    .frame(maxWidth: .infinity)
            }

            if canOfferPostFailureEscape {
                Button {
                    Haptics.selection()
                    showingEscape = true
                } label: {
                    Text("うまく確認されないときは（3分待ちで解除）")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(theme.lockMutedText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func startPhotoSubmission() {
        guard !isSubmitting else { return }
        guard let image = capturedImage else {
            errorMessage = "写真データの読み込みに失敗しました。"
            return
        }
        let now = Date()
        switch model.checkPhotoJudgeQuota(now: now) {
        case .allowed:
            break
        case let .cooldown(remainingSeconds):
            Haptics.warning()
            errorMessage = "あと\(remainingSeconds)秒待ってからもう一度送ってください。"
            return
        case let .dailyLimitReached(limit):
            Haptics.warning()
            errorMessage = "今日の写真確認の上限（\(limit)回）に達しました。途中解除（3分待ち）を使うか、明日もう一度お試しください。"
            return
        }

        let day = capturedDay ?? model.todayDayKey
        isSubmitting = true
        errorMessage = nil
        AccessibilityNotification.Announcement("写真を確認しています").post()
        Task {
            await submitCapturedPhoto(image: image, day: day)
        }
    }

    private nonisolated static func prepareProofPayload(
        from image: UIImage
    ) -> (jpeg: Data?, qualityReject: PhotoQualityRejectReason?) {
        // 1. On-device 0-cost quality pre-check (32x32 grayscale luminance).
        if let cgImage = image.cgImage {
            let sampleEdge = 32
            var pixels = [UInt8](repeating: 0, count: sampleEdge * sampleEdge)
            let colorSpace = CGColorSpaceCreateDeviceGray()
            if let ctx = CGContext(
                data: &pixels,
                width: sampleEdge,
                height: sampleEdge,
                bitsPerComponent: 8,
                bytesPerRow: sampleEdge,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) {
                ctx.interpolationQuality = .low
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleEdge, height: sampleEdge))
                if let reject = PhotoQualityGate.evaluate(lumaSamples: pixels) {
                    return (nil, reject)
                }
            }
        }

        // 2. Single-pass resize & EXIF-stripping render aligned with TodoCoordinator (640px, 0.65 quality).
        // Rendering through UIGraphicsImageRenderer applies UIImage orientation and strips EXIF/GPS in one pass,
        // avoiding a second lossy JPEG decode/encode inside TodoCoordinator.submitPhoto.
        let maxEdge = CGFloat(TodoCoordinator.photoMaxEdge)
        let quality = TodoCoordinator.photoQuality
        let size = image.size
        let longest = max(size.width, size.height)
        let scale = (longest > maxEdge && longest > 0) ? (maxEdge / longest) : 1
        let targetSize = CGSize(
            width: max(1, (size.width * scale).rounded()),
            height: max(1, (size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return (rendered.jpegData(compressionQuality: quality), nil)
    }

    private func submitCapturedPhoto(image: UIImage, day: DayKey) async {
        defer { isSubmitting = false }
        let prepared = await Task.detached(priority: .userInitiated) {
            Self.prepareProofPayload(from: image)
        }.value

        if let reject = prepared.qualityReject {
            Haptics.warning()
            errorMessage = reject.userMessage
            return
        }
        guard let jpeg = prepared.jpeg else {
            errorMessage = "写真データの読み込みに失敗しました。"
            return
        }

        do {
            let result = try await model.submitPhoto(
                todoId: todo.id,
                jpeg: jpeg,
                capturedDay: day,
                expectedTitle: todo.title,
                isPreprocessed: true
            )
            // Only count quota/cooldown once the AI judge actually returned a verdict
            // so offline/timeout failures never burn the user's daily allowance.
            model.recordPhotoJudgeAttempt(now: Date())
            verdict = result
            if result.matches {
                hasCompletedPhotoProof = true
                let payload = model.makeUnlockCelebration(todoTitle: todo.title)
                let remainingProofs = model.snapshot.items.filter { snap in
                    guard snap.progress.completedAt == nil else { return false }
                    switch snap.item.proof {
                    case .photo, .timer: return true
                    case .plain: return false
                    }
                }.count
                let hasActivePlain = model.snapshot.items.contains {
                    if case .plainActive = $0.state { return true }
                    return false
                }
                let announcement: String
                switch model.snapshot.overallState {
                case .unlocked, .notYetLocked, .notScheduled:
                    announcement = "クリア。ロックを解除しました"
                default:
                    if remainingProofs > 0 {
                        announcement = "クリア。残り\(remainingProofs)件の予定が残っています"
                    } else if hasActivePlain {
                        announcement = "クリア。時間ロックが終わるまでロック中です"
                    } else {
                        announcement = "クリア"
                    }
                }
                AccessibilityNotification.Announcement(announcement).post()
                Haptics.proofUnlocked(allClear: payload.allClear)
                celebration = payload
            } else {
                AccessibilityNotification.Announcement("別の写真で撮り直してください。\(result.reason)").post()
                Haptics.rejected()
            }
        } catch JudgeError.network {
            errorMessage = "通信できませんでした。電波を確認してもう一度試してください（回数にはカウントされません）。"
        } catch JudgeError.timeout {
            errorMessage = "応答に時間がかかっています。少し待ってからもう一度試してください。"
        } catch LockError.notAllowed {
            errorMessage = "予定の内容が変わったため送信を中止しました。"
        } catch {
            errorMessage = "確認結果を受け取れませんでした。撮り直すか、途中解除（3分待ち）を使ってください。"
        }
    }
}
