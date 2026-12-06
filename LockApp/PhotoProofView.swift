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

    private var isFirstTimePhotoGuide: Bool {
        !hasCompletedPhotoProof && !model.records.contains { $0.completedCount > 0 }
    }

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
            .navigationTitle("写真で証明")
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
            let targetTitle = model.config.mode == .allDaily ? "今日のすべてのTo-Do" : todo.title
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
                        Text("写真判定のルール")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(theme.lockInk)
                    }
                    Text("初回のみ確認しています。撮影された写真は保存されません。")
                        .font(.footnote)
                        .foregroundStyle(theme.lockSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                SurfaceCard {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 12) {
                            consentBullet("その場のカメラ撮影のみ（写真フォルダ不可）", icon: "camera")
                            consentBullet("AI判定のため外部サービス（\(Config.activeAIProviderDisplayName)）へ一時送信", icon: "sparkles")
                            consentBullet("端末に保存せず、判定後すぐ破棄", icon: "trash")
                        }

                        Divider().overlay(theme.lockSurfaceBorder)

                        Text("顔や個人情報が映らないように撮影してください。")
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
                        Text("現在AI判定用のAPIキーが未設定のため、写真証明を実行できません。タイマー証明または3分待ちをご利用ください。")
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
                    WideLabel(title: model.isAPIKeyConfigured ? "同意して進む" : "写真AI判定は一時停止中")
                }
                .buttonStyle(AppPrimaryButtonStyle())
                .disabled(!model.isAPIKeyConfigured)

                Button {
                    dismiss()
                } label: {
                    WideLabel(title: "あとで")
                }
                .buttonStyle(AppSecondaryButtonStyle())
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
            return "\(scheduleText) · 証明済み"
        }
        if model.config.mode == .perTodo {
            return "\(scheduleText) · 承認されるとこのロックを解除"
        }
        if outcome.unresolvedCount <= 1 {
            return "\(scheduleText) · これを通すと全解除"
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
                                Text("写すもの：\(hint)")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(theme.lockInk)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("この対象が画面内にハッキリ収まるように撮影してください。")
                                    .font(.caption)
                                    .foregroundStyle(theme.lockSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else if PhotoTitleClarity.needsPhotoHint(title: todo.title, photoHint: nil) {
                                Text("抽象的なタイトルのためAIが迷いやすい状態です")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(theme.lockInk)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(
                                    model.isConfigEditBlocked
                                        ? "取り組んだモノをわかりやすく撮ってください（解除後に予定の編集で「写真に写すもの」を設定すると次回から確実です）。"
                                        : "取り組んだモノをわかりやすく撮るか、予定の編集で「写真に写すもの」を設定すると確実です。"
                                )
                                    .font(.caption)
                                    .foregroundStyle(theme.lockSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                Text("「\(todo.title)」に取り組んでいる場所やモノを撮影")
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

                    if isFirstTimePhotoGuide {
                        Divider().overlay(theme.lockSurfaceBorder)

                        // 2. First-time AI judge criteria & privacy (Apple HIG generative-ai.md)
                        shootingTipsList

                        Divider().overlay(theme.lockSurfaceBorder)

                        // 3. Flow expectations (first-time only)
                        photoFlowStrip
                    } else {
                        Divider().overlay(theme.lockSurfaceBorder)

                        Button {
                            Haptics.selection()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
                                showShootingTips.toggle()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "info.circle")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(theme.accentText)
                                    .accessibilityHidden(true)
                                Text("撮影のコツとプライバシー")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(theme.lockSecondaryText)
                                Spacer(minLength: 6)
                                Image(systemName: "chevron.down")
                                    .font(.caption.weight(.semibold))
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
                detail: "ピントが合っていると数秒で正確に判定されます"
            )
            briefingRow(
                icon: "xmark.circle.fill",
                tint: theme.danger,
                title: "真っ暗・ブレ・無関係な写真はNG",
                detail: "その場のカメラ撮影のみ対応（写真フォルダ不可）"
            )
            briefingRow(
                icon: "lock.shield.fill",
                tint: theme.accentText,
                title: "端末に保存せず判定後すぐ破棄",
                detail: "\(Config.activeAIProviderDisplayName) で一時確認します（顔・個人情報は避ける）"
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

    @ViewBuilder
    private var photoFlowStrip: some View {
        let steps: [(String, String)] = [
            ("camera.fill", "1. 撮影"),
            ("sparkles", "2. AI確認"),
            ("lock.open.fill", "3. 解除")
        ]

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                    HStack(spacing: 8) {
                        Image(systemName: step.0)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.accentText)
                            .frame(width: 20)
                            .accessibilityHidden(true)
                        Text(step.1)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.lockSecondaryText)
                    }
                }
            }
        } else {
            HStack(spacing: 6) {
                ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                    HStack(spacing: 6) {
                        Image(systemName: step.0)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.accentText)
                            .accessibilityHidden(true)
                        Text(step.1)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.lockSecondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity)

                    if idx < steps.count - 1 {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(theme.lockMutedText)
                            .accessibilityHidden(true)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("手順：1、撮影。2、AI確認。3、解除")
        }
    }

    private var apiKeyUnavailableCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "key.slash")
                .foregroundStyle(theme.warning)
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text("AI判定用のAPIキーが未設定のため判定を実行できません。")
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
                        Label("写すもの：\(hint)", systemImage: "camera.viewfinder")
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
                            .accessibilityLabel("撮影した証拠写真")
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
                                        Text("AIが証拠を確認中…")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(.white)
                                        Text("このまま少し待ってください")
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
                                    Text(verdict.matches ? "証明クリア" : "別の写真でやり直してください")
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
                            Text("判定中…")
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        WideLabel(title: "同じ写真でもう一度判定する", systemImage: "arrow.clockwise")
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
                            Text("判定中…")
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        WideLabel(title: "この写真で判定する", systemImage: "paperplane.fill")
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
                        title: model.isAPIKeyConfigured ? "カメラを起動して撮影する" : "写真AI判定は一時停止中",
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
                Text("今日のAI写真判定：残り \(model.remainingPhotoJudgeCount)回")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(model.remainingPhotoJudgeCount == 0 ? theme.warning : theme.lockMutedText)
                    .frame(maxWidth: .infinity)
            }

            if canOfferPostFailureEscape {
                Button {
                    Haptics.selection()
                    showingEscape = true
                } label: {
                    Text("AI判定がうまくいかない場合（リタイア・3分待ち）")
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
            errorMessage = "連続判定を防ぐため、あと\(remainingSeconds)秒待ってからもう一度送ってください。"
            return
        case let .dailyLimitReached(limit):
            Haptics.warning()
            errorMessage = "今日のAI写真判定の上限（\(limit)回）に達しました。リタイア（3分待ち）で解除するか、明日またお試しください。"
            return
        }

        let day = capturedDay ?? model.todayDayKey
        isSubmitting = true
        errorMessage = nil
        AccessibilityNotification.Announcement("AIが証拠写真を判定しています").post()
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
                    announcement = "証明クリア。ロックを解除しました"
                default:
                    if remainingProofs > 0 {
                        announcement = "証明クリア。残り\(remainingProofs)件の証明が残っています"
                    } else if hasActivePlain {
                        announcement = "証明クリア。時間ロック終了までロック中です"
                    } else {
                        announcement = "証明クリア"
                    }
                }
                AccessibilityNotification.Announcement(announcement).post()
                Haptics.proofUnlocked(allClear: payload.allClear)
                celebration = payload
            } else {
                AccessibilityNotification.Announcement("別の写真でやり直してください。\(result.reason)").post()
                Haptics.rejected()
            }
        } catch JudgeError.network {
            errorMessage = "通信できませんでした。電波を確認して再度お試しください（本日の判定回数にはカウントされません）。"
        } catch JudgeError.timeout {
            errorMessage = "判定がタイムアウトしました。少し待ってから再度お試しください。"
        } catch LockError.notAllowed {
            errorMessage = "日付が変わったか、To-Doの内容が変更されたため送信を中止しました。"
        } catch {
            errorMessage = "AI判定の応答を処理できませんでした。撮り直すかリタイア（3分待ち）をご利用ください。"
        }
    }
}
