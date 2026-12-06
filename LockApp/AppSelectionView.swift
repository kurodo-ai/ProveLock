import LockCore
import SwiftUI
import UIKit
import UserNotifications

#if canImport(FamilyControls) && !targetEnvironment(simulator)
import FamilyControls
#endif

/// Screen Time authorization and target-app selection screen.
/// Enforces the same lock immutability guard (`model.isConfigEditBlocked`) as `RulesView`
/// so blocked apps cannot be unchecked to bypass an active lock.
struct AppSelectionView: View {
    var showsCloseButton: Bool = false
    var pendingLockMinutes: Int? = nil
    var onConfirmPendingLock: (() -> Void)? = nil

    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var authState: ScreenTimeAuthorizationState = .notDetermined
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var statusMessage: String?
    @State private var isRequestingAuth = false
    @State private var showingPicker = false
    @State private var isLoadingSelection = false
    @State private var currentSummary: ScreenTimeSelectionSummary = .empty

    #if canImport(FamilyControls) && !targetEnvironment(simulator)
    @State private var selection = FamilyActivitySelection()
    #endif

    private var selectionStore: FileRecordStore {
        FileRecordStore(directory: AppModel.resolvedStorageDirectory())
    }

    /// Blocks modifying/clearing an active shield selection while locked,
    /// while still permitting initial 0 -> N selection so an empty-shield lock can never dead-end.
    private var isSelectionEditLocked: Bool {
        model.isConfigEditBlocked && !currentSummary.isEmpty
    }

    private var isReadyForPendingLock: Bool {
        authState == .approved && !currentSummary.isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let pendingLockMinutes {
                    InsetSection(
                        fill: theme.accentSoft,
                        borderColor: theme.accent.opacity(0.32)
                    ) {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "bolt.shield.fill")
                                .foregroundStyle(theme.accentText)
                                .padding(.top, 2)
                                .accessibilityHidden(true)
                            Text(
                                isReadyForPendingLock
                                    ? "準備ができました。下のボタンから \(pendingLockMinutes) 分間の集中ロックを開始できます。"
                                    : "スクリーンタイムを許可してブロック対象アプリを選ぶと、\(pendingLockMinutes) 分間の集中ロックを開始できます。"
                            )
                            .font(.footnote)
                            .foregroundStyle(theme.lockInk)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(16)
                    }
                }

                if notificationStatus == .denied {
                    InsetSection(
                        fill: theme.warningSoft,
                        borderColor: theme.warning.opacity(0.35)
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "bell.slash.fill")
                                    .foregroundStyle(theme.warning)
                                    .padding(.top, 2)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("通知がオフになっています")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(theme.lockInk)
                                    Text("ブロック画面のボタンから1タップで証明画面へ戻るには、iPhone の設定で通知をオンにしてください。")
                                        .font(.footnote)
                                        .foregroundStyle(theme.lockSecondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Button {
                                Haptics.selection()
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Label("iPhone の設定で通知をオンにする", systemImage: "arrow.up.forward.app")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(theme.accentText)
                                    .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                        .padding(.bottom, 8)
                    }
                }

                if isSelectionEditLocked {
                    InsetSection(
                        fill: theme.warningSoft,
                        borderColor: theme.warning.opacity(0.35)
                    ) {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "lock.fill")
                                .foregroundStyle(theme.warning)
                                .padding(.top, 2)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("ロック中はブロック対象を変更できません")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(theme.lockInk)
                                Text("すべての証明を完了するか、3分待ちの非常解除が終わるまで変更できません。")
                                    .font(.footnote)
                                    .foregroundStyle(theme.lockSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(16)
                    }
                }

                InsetSection(
                    title: "スクリーンタイム認可",
                    footer: authState == .denied
                        ? "iPhone の「設定」→「スクリーンタイム」から ProveLock へのアクセスを許可してください。"
                        : nil
                ) {
                    HStack {
                        SettingsRowLabel(
                            title: "認可ステータス",
                            systemImage: authState == .approved ? "checkmark.shield.fill" : "hourglass.circle.fill",
                            tone: authState == .approved ? .solid : .warning
                        )
                        Spacer()
                        Text(authState.badgeText)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(
                                authState == .approved
                                    ? theme.accentText
                                    : (authState == .denied ? theme.danger : theme.lockSecondaryText)
                            )
                    }
                    .insetSectionRow()

                    if authState == .denied {
                        InsetRowDivider()
                        Button {
                            Haptics.selection()
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label("iPhone の設定を開く", systemImage: "arrow.up.forward.app")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.accentText)
                                .insetSectionRow()
                        }
                        .buttonStyle(.plain)
                    }

                    if authState != .approved {
                        InsetRowDivider()
                        Button {
                            Task { await requestAuthorization() }
                        } label: {
                            HStack {
                                Label(
                                    authState == .denied ? "もう一度スクリーンタイム許可を確認" : "スクリーンタイムを許可する",
                                    systemImage: "checkmark.shield"
                                )
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.accentText)
                                if isRequestingAuth {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                            .insetSectionRow()
                        }
                        .buttonStyle(.plain)
                        .disabled(isRequestingAuth)
                    }
                }

                InsetSection(
                    title: "ブロック対象",
                    footer: isSelectionEditLocked
                        ? "ロック解除後にブロック対象アプリを変更できます。"
                        : "選んだ SNS・動画アプリやカテゴリは、ProveLock のロック中に自動でシールドされます。ブロック画面から1タップで証明へ戻るには通知もオンにしてください。"
                ) {
                    let summary = currentSummary
                    HStack {
                        SettingsRowLabel(
                            title: "選択中の対象",
                            systemImage: "apps.iphone",
                            tone: summary.isEmpty ? .warning : .solid
                        )
                        Spacer()
                        Text(summary.shortLabel)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(summary.isEmpty ? theme.warning : theme.lockSecondaryText)
                    }
                    .insetSectionRow()

                    InsetRowDivider()

                    Button {
                        guard !isSelectionEditLocked else {
                            statusMessage = "ロック中はブロック対象を変更できません。"
                            return
                        }
                        Haptics.selection()
                        showingPicker = true
                    } label: {
                        Label("ブロック対象アプリを選ぶ", systemImage: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(
                                isSelectionEditLocked || authState != .approved
                                    ? theme.lockMutedText
                                    : theme.accentText
                            )
                            .insetSectionRow()
                    }
                    .buttonStyle(.plain)
                    .disabled(isSelectionEditLocked || authState != .approved)
                }

                #if DEBUG
                InsetSection(
                    title: "動作確認（DEBUG）",
                    footer: "対象アプリを選んだあと、ホーム画面へ戻ってブロック表示と解除をすぐ確認できます。"
                ) {
                    Button {
                        Haptics.lockSlammed()
                        let blocker = ScreenTimeBlocker(store: selectionStore)
                        do {
                            try blocker.applyShield()
                            statusMessage = "テストシールドを ON にしました。選んだアプリを開いてブロック画面を確認してください。"
                        } catch {
                            statusMessage = friendlyScreenTimeErrorMessage(error, action: "テストシールドの適用")
                        }
                    } label: {
                        Label("テストシールドを今すぐ ON", systemImage: "lock.shield.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(authState == .approved ? theme.danger : theme.lockMutedText)
                            .insetSectionRow()
                    }
                    .buttonStyle(.plain)
                    .disabled(authState != .approved)

                    InsetRowDivider()

                    Button {
                        Haptics.selection()
                        let blocker = ScreenTimeBlocker(store: selectionStore)
                        blocker.clearShield()
                        statusMessage = "テストシールドを OFF にしました。"
                    } label: {
                        Label("テストシールドを今すぐ OFF", systemImage: "lock.open.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(authState == .approved ? theme.accentText : theme.lockMutedText)
                            .insetSectionRow()
                    }
                    .buttonStyle(.plain)
                    .disabled(authState != .approved)
                }
                #endif

                if let statusMessage {
                    InsetSection {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(theme.lockSecondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(16)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(LockAtmosphereBackground())
        .navigationTitle("ブロック対象アプリ")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCloseButton {
                ToolbarItem(placement: .cancellationAction) {
                    Button(pendingLockMinutes != nil ? "キャンセル" : "閉じる") {
                        dismiss()
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let pendingLockMinutes {
                pendingQuickLockBottomBar(minutes: pendingLockMinutes)
            }
        }
        .onAppear {
            authState = ScreenTimeBlocker.currentAuthorizationState()
            loadSavedSelection()
            model.refreshScreenTimeStatus()
            Task { await refreshNotificationStatus() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                authState = ScreenTimeBlocker.currentAuthorizationState()
                model.refreshScreenTimeStatus()
                Task { await refreshNotificationStatus() }
            }
        }
        .onChange(of: isSelectionEditLocked) { _, isBlocked in
            if isBlocked && showingPicker {
                showingPicker = false
                loadSavedSelection()
                statusMessage = "ロックが開始されたため、ブロック対象の編集を終了しました。"
            }
        }
        #if canImport(FamilyControls) && !targetEnvironment(simulator)
        .onReceive(AuthorizationCenter.shared.$authorizationStatus) { status in
            switch status {
            case .approved: authState = .approved
            case .denied: authState = .denied
            case .notDetermined: authState = .notDetermined
            default: authState = .notDetermined
            }
            model.refreshScreenTimeStatus()
        }
        .familyActivityPicker(isPresented: $showingPicker, selection: $selection)
        .onChange(of: selection) { _, newValue in
            guard !isLoadingSelection else { return }
            persistSelection(newValue)
        }
        #endif
    }

    private func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationStatus = settings.authorizationStatus
    }

    private func pendingQuickLockBottomBar(minutes: Int) -> some View {
        let hintText: String = {
            if authState != .approved {
                return "まずスクリーンタイムを許可してください"
            }
            if currentSummary.isEmpty {
                return "ブロック対象アプリを1つ以上選んでください"
            }
            return "\(currentSummary.shortLabel)を\(minutes)分間ブロックします"
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: isReadyForPendingLock ? "bolt.shield.fill" : "info.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isReadyForPendingLock ? theme.accentText : theme.warning)
                    .accessibilityHidden(true)
                Text(hintText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isReadyForPendingLock ? theme.lockSecondaryText : theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Haptics.selection()
                onConfirmPendingLock?()
                dismiss()
            } label: {
                WideLabel(title: "\(minutes)分の集中ロックを開始する", systemImage: "bolt.shield.fill")
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .disabled(!isReadyForPendingLock)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .background(
            theme.surfaceFill(reduceTransparency: reduceTransparency)
                .ignoresSafeArea(edges: .bottom)
        )
        .overlay(alignment: .top) {
            Rectangle()
                .fill(theme.lockSurfaceBorder)
                .frame(height: 1)
        }
    }

    private func requestAuthorization() async {
        isRequestingAuth = true
        statusMessage = nil
        defer { isRequestingAuth = false }
        do {
            authState = try await ScreenTimeBlocker.requestIndividualAuthorization()
            if authState == .approved {
                Notifications.requestAuthorizationIfNeeded()
                try? ScreenTimeBlocker(store: selectionStore).scheduleTodos(config: model.config)
                model.refresh()
                statusMessage = "スクリーンタイムの認可が完了しました。続けてブロック対象アプリを選んでください。"
            } else if authState == .denied {
                model.refreshScreenTimeStatus()
                statusMessage = "スクリーンタイムが許可されませんでした。iPhone の「設定」から許可できます。"
            }
        } catch {
            authState = ScreenTimeBlocker.currentAuthorizationState()
            model.refreshScreenTimeStatus()
            statusMessage = friendlyScreenTimeErrorMessage(error, action: "スクリーンタイムの許可")
        }
    }

    private func loadSavedSelection() {
        #if canImport(FamilyControls) && !targetEnvironment(simulator)
        isLoadingSelection = true
        defer { isLoadingSelection = false }
        if let data = try? selectionStore.loadSelectionData(),
           let decoded = try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: data) {
            selection = decoded
            currentSummary = ScreenTimeSelectionSummary(
                applicationCount: decoded.applicationTokens.count,
                categoryCount: decoded.categoryTokens.count,
                webDomainCount: decoded.webDomainTokens.count
            )
        } else {
            selection = FamilyActivitySelection()
            currentSummary = .empty
        }
        #else
        currentSummary = ScreenTimeBlocker.selectionSummary(from: selectionStore)
        #endif
    }

    #if canImport(FamilyControls) && !targetEnvironment(simulator)
    private func persistSelection(_ newSelection: FamilyActivitySelection) {
        let newHasItems = !newSelection.applicationTokens.isEmpty
            || !newSelection.categoryTokens.isEmpty
            || !newSelection.webDomainTokens.isEmpty
        if model.isConfigEditBlocked {
            // Only allow 0 -> N initial selection while locked; never allow weakening/editing an existing selection.
            guard currentSummary.isEmpty && newHasItems else {
                loadSavedSelection()
                statusMessage = "ロック中はブロック対象を変更できません。"
                return
            }
        }
        do {
            let encoded = try PropertyListEncoder().encode(newSelection)
            try selectionStore.saveSelectionData(encoded)
            currentSummary = ScreenTimeSelectionSummary(
                applicationCount: newSelection.applicationTokens.count,
                categoryCount: newSelection.categoryTokens.count,
                webDomainCount: newSelection.webDomainTokens.count
            )
            Notifications.requestAuthorizationIfNeeded()
            let blocker = ScreenTimeBlocker(store: selectionStore)
            try? blocker.scheduleTodos(config: model.config)
            if model.isLockActive && newHasItems {
                try? blocker.applyShield()
            }
            statusMessage = "ブロック対象を保存しました。"
            model.refresh()
        } catch {
            statusMessage = friendlyScreenTimeErrorMessage(error, action: "ブロック対象の保存")
        }
    }
    #endif

    private func friendlyScreenTimeErrorMessage(_ error: Error, action: String) -> String {
        #if canImport(FamilyControls) && !targetEnvironment(simulator)
        if let fcError = error as? FamilyControlsError {
            switch fcError {
            case .authorizationCanceled:
                return "スクリーンタイムの許可がキャンセルされました。必要なときにいつでも再試行できます。"
            case .authorizationConflict:
                return "別のスクリーンタイム設定と競合しています。iPhone の「設定」→「スクリーンタイム」を確認してください。"
            case .restricted:
                return "この端末ではスクリーンタイム機能の利用が制限されています。"
            case .unavailable:
                return "現在スクリーンタイム機能を利用できません。しばらく待ってからもう一度お試しください。"
            case .networkError:
                return "通信エラーが発生しました。接続を確認してからもう一度お試しください。"
            default:
                break
            }
        }
        #endif
        return "\(action)に失敗しました。iPhone の「設定」→「スクリーンタイム」を確認し、もう一度お試しください。"
    }
}
