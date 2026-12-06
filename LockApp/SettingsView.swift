import Combine
import LockCore
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Binding var selectedThemeID: AppThemeID
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var currentAlternateIconName: String? = UIApplication.shared.alternateIconName
    @State private var showingWidgetGuide = false
    @State private var proPreviewTheme: AppThemeID?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SettingsProtectionSection(showingWidgetGuide: $showingWidgetGuide)
                    SettingsNotificationSection(
                        notificationStatus: notificationStatus,
                        onRefreshStatus: { await refreshNotificationStatus() }
                    )
                    SettingsAppearanceSection(
                        selectedThemeID: $selectedThemeID,
                        currentAlternateIconName: $currentAlternateIconName,
                        proPreviewTheme: $proPreviewTheme
                    )
                    SettingsSoundSection()
                    SettingsPrivacySection()
                    #if DEBUG
                    SettingsDeveloperSection()
                    #endif
                    SettingsAboutSection()
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .background(LockAtmosphereBackground())
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .large)
            .task {
                model.refreshScreenTimeStatus()
                await refreshNotificationStatus()
            }
            .onAppear {
                model.refreshScreenTimeStatus()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    currentAlternateIconName = UIApplication.shared.alternateIconName
                    model.refreshScreenTimeStatus()
                    Task { await refreshNotificationStatus() }
                }
            }
            .sheet(isPresented: $showingWidgetGuide) {
                WidgetGuideSheet()
            }
            .sheet(item: $proPreviewTheme) { previewTheme in
                ProThemePreviewSheet(previewTheme: previewTheme) {
                    #if DEBUG
                    model.developerUnlockPro = true
                    selectedThemeID = previewTheme
                    #endif
                }
            }
        }
    }

    private func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationStatus = settings.authorizationStatus
    }
}

// MARK: - Nominal Section Structs (Keep SwiftUI Type Graph Shallow)

private struct SettingsActionRow: View {
    let title: String
    let systemImage: String
    var tone: SettingsRowIconTone = .accent
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                SettingsRowLabel(title: title, systemImage: systemImage, tone: tone)
                Spacer(minLength: 8)
                InsetDisclosureChevron()
            }
            .insetSectionRow()
        }
        .buttonStyle(.plain)
    }
}

private struct SettingsProtectionSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Binding var showingWidgetGuide: Bool

    var body: some View {
        InsetSection(
            title: "アプリロック設定",
            footer: "ロック中に遮断するアプリやカテゴリを選択できます。ウィジェットを置くとロック状況や残り時間を1タップで確認できます。"
        ) {
            NavigationLink {
                AppSelectionView()
            } label: {
                HStack(spacing: 8) {
                    SettingsRowLabel(
                        title: "ブロックするアプリと権限",
                        systemImage: "apps.iphone",
                        tone: model.isScreenTimeSetupIncomplete ? .warning : .solid
                    )
                    Spacer(minLength: 8)
                    Text(model.screenTimeSettingsStatusLabel)
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(
                            model.isScreenTimeSetupIncomplete ? theme.warning : theme.accentText
                        )
                        .lineLimit(1)
                    InsetDisclosureChevron()
                }
                .insetSectionRow()
            }
            .buttonStyle(.plain)

            InsetRowDivider()

            NavigationLink {
                StrictProtectionSettingsView()
            } label: {
                HStack(spacing: 8) {
                    SettingsRowLabel(
                        title: "アプリ削除・時刻変更を防止",
                        systemImage: "shield.lefthalf.filled",
                        tone: model.strictProtectionMode == .off ? .muted : .solid
                    )
                    Spacer(minLength: 8)
                    Text(model.strictProtectionMode.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(
                            model.strictProtectionMode == .off
                                ? theme.lockSecondaryText
                                : theme.accentText
                        )
                        .lineLimit(1)
                    InsetDisclosureChevron()
                }
                .insetSectionRow()
            }
            .buttonStyle(.plain)

            InsetRowDivider()

            Button {
                Haptics.selection()
                showingWidgetGuide = true
            } label: {
                HStack(spacing: 8) {
                    SettingsRowLabel(
                        title: "ウィジェットをホーム・ロック画面に追加",
                        systemImage: "rectangle.grid.2x2.fill",
                        tone: .solid
                    )
                    Spacer(minLength: 8)
                    Text("手順を見る")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(theme.lockSecondaryText)
                    InsetDisclosureChevron()
                }
                .insetSectionRow()
            }
            .buttonStyle(.plain)
        }
    }
}

private struct SettingsNotificationSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    let notificationStatus: UNAuthorizationStatus
    let onRefreshStatus: () async -> Void

    private var notificationStatusLabel: String {
        switch notificationStatus {
        case .authorized, .provisional, .ephemeral: return "許可済み"
        case .denied: return "オフ"
        case .notDetermined: return "未設定"
        @unknown default: return "確認中"
        }
    }

    var body: some View {
        @Bindable var model = model
        InsetSection(
            title: "通知",
            footer: "タイマーの終了・3分待ちの完了・ブロック画面の「証明を進める」から1タップで戻るために使います。"
        ) {
            Toggle(isOn: $model.preLockReminderEnabled) {
                SettingsRowLabel(title: "ロック開始5分前に予告通知", systemImage: "clock.badge.exclamationmark.fill")
            }
            .tint(theme.accent)
            .insetSectionRow(verticalPadding: 8)

            InsetRowDivider()

            HStack {
                SettingsRowLabel(
                    title: "通知の状態",
                    systemImage: notificationStatus == .denied ? "bell.slash.fill" : "bell.fill",
                    tone: notificationStatus == .denied ? .warning : .accent
                )
                Spacer()
                Text(notificationStatusLabel)
                    .font(.subheadline.weight(notificationStatus == .denied ? .semibold : .regular))
                    .foregroundStyle(notificationStatus == .denied ? theme.warning : theme.lockSecondaryText)
            }
            .insetSectionRow()

            InsetRowDivider()

            if notificationStatus == .notDetermined {
                SettingsActionRow(title: "通知をオンにする", systemImage: "bell.badge.fill") {
                    Haptics.selection()
                    Task {
                        _ = try? await UNUserNotificationCenter.current()
                            .requestAuthorization(options: [.alert, .sound])
                        await onRefreshStatus()
                    }
                }
            } else {
                SettingsActionRow(title: "iPhone の設定で通知を変更", systemImage: "arrow.up.forward.app") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
    }
}

private struct SettingsAppearanceSection: View {
    @Environment(\.appTheme) private var theme
    @Binding var selectedThemeID: AppThemeID
    @Binding var currentAlternateIconName: String?
    @Binding var proPreviewTheme: AppThemeID?

    private var selectedIconChoice: AppIconChoice {
        AppIconChoice.matching(alternateIconName: currentAlternateIconName)
    }

    var body: some View {
        InsetSection(title: "外観とアイコン") {
            NavigationLink {
                ThemePickerView(
                    selectedThemeID: $selectedThemeID,
                    proPreviewTheme: $proPreviewTheme
                )
            } label: {
                HStack(spacing: 12) {
                    miniThemeSwatchBadge(for: selectedThemeID)

                    Text("テーマカラー")
                        .foregroundStyle(theme.lockInk)

                    Spacer(minLength: 8)

                    Text(selectedThemeID.displayName)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(theme.lockSecondaryText)
                        .lineLimit(1)
                    InsetDisclosureChevron()
                }
                .insetSectionRow()
            }
            .buttonStyle(.plain)

            InsetRowDivider()

            NavigationLink {
                AppIconPickerView(
                    selectedThemeID: selectedThemeID,
                    currentAlternateIconName: $currentAlternateIconName,
                    proPreviewTheme: $proPreviewTheme
                )
            } label: {
                HStack(spacing: 12) {
                    Image(selectedIconChoice.previewAssetName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: theme.badgeRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.badgeRadius, style: .continuous)
                                .strokeBorder(theme.lockSurfaceBorder, lineWidth: 1)
                        )
                        .accessibilityHidden(true)

                    Text("アプリアイコン")
                        .foregroundStyle(theme.lockInk)

                    Spacer(minLength: 8)

                    Text(selectedIconChoice.shortLabel)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(theme.lockSecondaryText)
                        .lineLimit(1)
                    InsetDisclosureChevron()
                }
                .insetSectionRow()
            }
            .buttonStyle(.plain)
        }
    }

    private func miniThemeSwatchBadge(for id: AppThemeID) -> some View {
        let preview = id.theme
        let shape = RoundedRectangle(cornerRadius: theme.badgeRadius, style: .continuous)
        return ZStack {
            if id == .coolLight {
                HStack(spacing: 0) {
                    preview.swatchTop
                    preview.swatchDarkTop
                }
            } else {
                LinearGradient(
                    colors: [preview.swatchTop, preview.swatchBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            Circle()
                .fill(preview.accent)
                .frame(width: 10, height: 10)
        }
        .frame(width: 28, height: 28)
        .clipShape(shape)
        .overlay(shape.strokeBorder(theme.lockSurfaceBorder, lineWidth: 1))
        .accessibilityHidden(true)
    }
}

private struct SettingsSoundSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme

    var body: some View {
        @Bindable var model = model
        InsetSection(
            title: "サウンド",
            footer: "鍵の開閉やタップ時の短い機械音を鳴らします。iPhoneの消音モード時は鳴りません。"
        ) {
            Toggle(isOn: $model.soundEffectsEnabled) {
                SettingsRowLabel(title: "ロック・解錠の効果音", systemImage: "speaker.wave.2.fill")
            }
            .tint(theme.accent)
            .insetSectionRow(verticalPadding: 8)
            .onChange(of: model.soundEffectsEnabled) { _, enabled in
                if enabled {
                    Haptics.unlockedBounce()
                }
            }
        }
    }
}

private struct SettingsPrivacySection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme

    var body: some View {
        InsetSection(
            title: "写真証明とプライバシー",
            footer: "撮った写真は AI（\(Config.activeAIProviderDisplayName)）での確認にのみ使い、この iPhone には保存せずすぐ破棄されます。カメラロールからの選択はできません。"
        ) {
            HStack {
                SettingsRowLabel(
                    title: "写真AI判定",
                    systemImage: "camera.viewfinder",
                    tone: model.isAPIKeyConfigured ? .accent : .warning
                )
                Spacer()
                Text(model.isAPIKeyConfigured ? "利用可能" : "一時停止中")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(model.isAPIKeyConfigured ? theme.accentText : theme.warning)
            }
            .insetSectionRow()

            InsetRowDivider()

            HStack {
                SettingsRowLabel(
                    title: "撮影前のプライバシー同意",
                    systemImage: "hand.raised.fill",
                    tone: .muted
                )
                Spacer()
                Text(model.hasPhotoConsent ? "同意済み" : "未同意")
                    .font(.subheadline)
                    .foregroundStyle(theme.lockSecondaryText)
            }
            .insetSectionRow()

            if model.hasPhotoConsent {
                InsetRowDivider()
                SettingsActionRow(title: "次回の撮影前に同意画面を再表示", systemImage: "arrow.counterclockwise") {
                    Haptics.selection()
                    model.hasPhotoConsent = false
                }
            }
        }
    }
}

#if DEBUG
private struct SettingsDeveloperSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme

    var body: some View {
        @Bindable var model = model
        InsetSection(
            title: "開発者モード（DEBUG）",
            footer: "テスト用の一時設定です。編集ロック解除・3分待ちスキップ・解錠＆起動モーション確認ができます（本番ビルドには含まれません）。"
        ) {
            Group {
                Toggle(isOn: $model.developerEditWhileLocked) {
                    SettingsRowLabel(title: "ロック中でもTo-Doを編集・削除", systemImage: "hammer.fill", tone: .muted)
                }
                .tint(theme.accent)
                .insetSectionRow(verticalPadding: 8)

                InsetRowDivider()

                Toggle(isOn: $model.developerInstantEscape) {
                    SettingsRowLabel(title: "リタイアの3分待ちをスキップ", systemImage: "bolt.fill", tone: .muted)
                }
                .tint(theme.accent)
                .insetSectionRow(verticalPadding: 8)

                InsetRowDivider()

                Toggle(isOn: $model.developerUnlockPro) {
                    SettingsRowLabel(title: "Pro テーマ・アイコンを解放", systemImage: "crown.fill", tone: .accent)
                }
                .tint(theme.accent)
                .insetSectionRow(verticalPadding: 8)
            }

            InsetRowDivider()

            Group {
                SettingsActionRow(title: "解錠アニメを再生（1件クリア）", systemImage: "lock.open.fill") {
                    model.previewUnlockCelebration(allClear: false)
                }

                InsetRowDivider()

                SettingsActionRow(title: "解錠アニメを再生（ALL CLEAR）", systemImage: "sparkles") {
                    model.previewUnlockCelebration(allClear: true)
                }

                InsetRowDivider()

                SettingsActionRow(title: "初回インタビューを再生", systemImage: "person.wave.2.fill") {
                    model.presentOnboardingReplay()
                }

                InsetRowDivider()

                SettingsActionRow(title: "起動アニメーションを再生", systemImage: "play.circle.fill") {
                    model.previewLaunchAnimation()
                }
            }
        }
    }
}
#endif

private struct SettingsAboutSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme

    private var appVersionText: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        InsetSection(title: "アプリ情報") {
            SettingsActionRow(title: "初回インタビューをもう一度見る", systemImage: "bubble.left.and.text.bubble.right") {
                model.presentOnboardingReplay()
            }

            InsetRowDivider()

            HStack {
                SettingsRowLabel(title: "バージョン", systemImage: "info.circle.fill", tone: .muted)
                Spacer()
                Text(appVersionText)
                    .font(.subheadline)
                    .foregroundStyle(theme.lockSecondaryText)
                    .monospacedDigit()
            }
            .insetSectionRow()
        }
    }
}

// MARK: - Widget & Live Activity Setup Guide Sheet

private struct WidgetGuideSheet: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Sleek lead banner — Live Activity requires zero setup
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "timer")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(theme.accentText)
                            .padding(.top, 1)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("ライブアクティビティは自動で表示")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(theme.lockInk)
                            Text("タイマー証明・集中ロック・3分待ち中は、設定不要でロック画面や Dynamic Island に残り時間が自動で表示されます。")
                                .font(.footnote)
                                .foregroundStyle(theme.lockSecondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(theme.accentSoft.opacity(0.65))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(theme.accent.opacity(0.24), lineWidth: 1)
                            )
                    )

                    // Single unified grouped guide sheet
                    SurfaceCard {
                        VStack(alignment: .leading, spacing: 18) {
                            VStack(alignment: .leading, spacing: 12) {
                                SettingsRowLabel(title: "ホーム画面ウィジェット（小・中）", systemImage: "apps.iphone")
                                    .font(.headline)

                                guideStep(number: 1, text: "iPhone のホーム画面の何もない場所を長押しします。")
                                guideStep(number: 2, text: "左上の「編集」→「ウィジェットを追加」をタップします。")
                                guideStep(number: 3, text: "「ProveLock」を検索して、小または中サイズを追加します。")
                            }

                            Divider().overlay(theme.lockSurfaceBorder)

                            VStack(alignment: .leading, spacing: 12) {
                                SettingsRowLabel(title: "ロック画面ウィジェット（円形・長方形）", systemImage: "lock.rectangle.on.rectangle")
                                    .font(.headline)

                                guideStep(number: 1, text: "ロック画面を長押しして「カスタマイズ」→「ロック画面」を選びます。")
                                guideStep(number: 2, text: "時計の下のウィジェット枠をタップし、「ProveLock」を追加します。")
                            }

                            Divider().overlay(theme.lockSurfaceBorder)

                            VStack(alignment: .leading, spacing: 12) {
                                SettingsRowLabel(title: "コントロールセンター・ショートカット", systemImage: "switch.2")
                                    .font(.headline)

                                guideStep(number: 1, text: "コントロールセンター左上の「＋」→「コントロールを追加」から「ProveLock」を選ぶと、1タップで30分集中ロックを起動できます。")
                                guideStep(number: 2, text: "Appleの「ショートカット」アプリでは「集中ロックを開始」「ロック状態を確認」をオートメーションへ組み込めます。")
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(LockAtmosphereBackground())
            .navigationTitle("ウィジェットの追加方法")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }

    private func guideStep(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(theme.accentText)
                .frame(width: 22, height: 22)
                .background(Circle().fill(theme.accentSoft))
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(theme.lockSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Dedicated Theme Picker View

private struct ThemePickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Binding var selectedThemeID: AppThemeID
    @Binding var proPreviewTheme: AppThemeID?

    var body: some View {
        let columns: [GridItem] = dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                InsetSection(
                    title: "テーマカラー",
                    footer: "ProveLock 標準は iPhone のライト / ダークに自動連動します。限定テーマ4種は ProveLock Pro で解放されます。"
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        ThemePresetCard(
                            preset: .coolLight,
                            isSelected: selectedThemeID == .coolLight,
                            isLocked: false,
                            isFeatured: true
                        ) {
                            Haptics.selection()
                            selectedThemeID = .coolLight
                        }

                        HStack(spacing: 6) {
                            Text("限定テーマ")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(theme.lockSecondaryText)
                            StatusPill(
                                title: model.isProUnlocked ? "PRO 解放済" : "PRO",
                                foreground: theme.accentText,
                                background: theme.accentSoft
                            )
                            Spacer()
                        }
                        .padding(.horizontal, 2)
                        .padding(.top, 2)

                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(AppThemeID.proThemes) { preset in
                                let locked = preset.isPro && !model.isProUnlocked
                                ThemePresetCard(
                                    preset: preset,
                                    isSelected: selectedThemeID == preset,
                                    isLocked: locked,
                                    isFeatured: false
                                ) {
                                    Haptics.selection()
                                    if locked {
                                        proPreviewTheme = preset
                                    } else {
                                        selectedThemeID = preset
                                    }
                                }
                            }
                        }
                    }
                    .padding(10)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .background(LockAtmosphereBackground())
        .navigationTitle("テーマカラー")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Dedicated App Icon Picker View

private struct AppIconPickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let selectedThemeID: AppThemeID
    @Binding var currentAlternateIconName: String?
    @Binding var proPreviewTheme: AppThemeID?

    @State private var iconSwitchError: String?

    private var selectedIconChoice: AppIconChoice {
        AppIconChoice.matching(alternateIconName: currentAlternateIconName)
    }

    var body: some View {
        let proColumns: [GridItem] = dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
            : Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)
        let isStandardSelected = selectedIconChoice == .standard
        let themeMatchingChoice = AppIconChoice.forTheme(selectedThemeID)

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                InsetSection(
                    title: "アプリアイコン",
                    footer: "標準アイコンは iPhone のライト / ダークに自動連動します。限定アイコン4種は ProveLock Pro で解放されます。"
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        Button {
                            applyAppIcon(.standard)
                        } label: {
                            HStack(spacing: 12) {
                                Image(AppIconChoice.standard.previewAssetName)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 52, height: 52)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(
                                                isStandardSelected ? theme.accent : theme.lockSurfaceBorder,
                                                lineWidth: isStandardSelected ? 2 : 1
                                            )
                                    )

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(AppIconChoice.standard.displayName)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(theme.lockInk)
                                        StatusPill(
                                            title: "無料",
                                            foreground: theme.accentText,
                                            background: theme.accentSoft
                                        )
                                    }
                                    Text("ライトは上質紙・ダークは夜明けネイビー")
                                        .font(.caption2)
                                        .foregroundStyle(theme.lockSecondaryText)
                                        .lineLimit(2)
                                }

                                Spacer(minLength: 4)

                                if isStandardSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(theme.accentText)
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                isStandardSelected ? theme.accentSoft : theme.lockSurfaceOpaque,
                                in: RoundedRectangle(cornerRadius: theme.innerCardRadius, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: theme.innerCardRadius, style: .continuous)
                                    .strokeBorder(
                                        isStandardSelected ? theme.accent : theme.lockSurfaceBorder,
                                        lineWidth: isStandardSelected ? 2 : 1
                                    )
                            )
                        }
                        .buttonStyle(AppTactileButtonStyle(scale: 0.98))
                        .accessibilityLabel("ProveLock 標準アイコン（無料、ライトは上質紙、ダークは夜明けネイビー）")
                        .accessibilityAddTraits(isStandardSelected ? .isSelected : [])

                        HStack(spacing: 6) {
                            Text("限定アイコン")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(theme.lockSecondaryText)
                            StatusPill(
                                title: model.isProUnlocked ? "PRO 解放済" : "PRO",
                                foreground: theme.accentText,
                                background: theme.accentSoft
                            )
                            Spacer()
                        }
                        .padding(.horizontal, 2)
                        .padding(.top, 2)

                        LazyVGrid(columns: proColumns, spacing: 12) {
                            ForEach(AppIconChoice.proIcons) { choice in
                                let isSelected = selectedIconChoice == choice
                                let isLocked = choice.isPro && !model.isProUnlocked
                                Button {
                                    if isLocked {
                                        Haptics.selection()
                                        proPreviewTheme = choice.previewThemeID
                                    } else {
                                        applyAppIcon(choice)
                                    }
                                } label: {
                                    VStack(spacing: 6) {
                                        ZStack(alignment: .topTrailing) {
                                            Image(choice.previewAssetName)
                                                .resizable()
                                                .scaledToFit()
                                                .frame(width: 56, height: 56)
                                                .clipShape(RoundedRectangle(cornerRadius: 12.5, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                                                        .strokeBorder(
                                                            isSelected ? theme.accent : theme.lockSurfaceBorder,
                                                            lineWidth: isSelected ? 2.5 : 1
                                                        )
                                                )
                                                .opacity(isLocked ? 0.80 : 1.0)

                                            if isLocked {
                                                Image(systemName: "lock.fill")
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(theme.primaryButtonForeground)
                                                    .padding(4)
                                                    .background(theme.primaryButtonBackground, in: Circle())
                                                    .offset(x: 4, y: -4)
                                                    .accessibilityHidden(true)
                                            } else if isSelected {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.subheadline.weight(.bold))
                                                    .foregroundStyle(theme.accentText)
                                                    .background(theme.lockSurfaceOpaque, in: Circle())
                                                    .offset(x: 4, y: -4)
                                                    .accessibilityHidden(true)
                                            }
                                        }

                                        Text(choice.shortLabel)
                                            .font(.caption2.weight(isSelected ? .bold : .medium))
                                            .foregroundStyle(isSelected ? theme.accentText : theme.lockSecondaryText)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(AppTactileButtonStyle(scale: 0.95))
                                .accessibilityLabel("\(choice.displayName)アイコン\(isLocked ? "（Pro限定）" : "")")
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }
                    }
                    .padding(10)

                    if selectedIconChoice != themeMatchingChoice && (!themeMatchingChoice.isPro || model.isProUnlocked) {
                        InsetRowDivider()
                        Button {
                            applyAppIcon(themeMatchingChoice)
                        } label: {
                            HStack(spacing: 8) {
                                SettingsRowLabel(
                                    title: "今のテーマ（\(selectedThemeID.displayName)）に合わせる",
                                    systemImage: "wand.and.stars",
                                    tone: .accent
                                )
                                Spacer(minLength: 8)
                                InsetDisclosureChevron()
                            }
                            .insetSectionRow()
                        }
                        .buttonStyle(.plain)
                    }

                    if let iconSwitchError {
                        InsetRowDivider()
                        Text(iconSwitchError)
                            .font(.caption)
                            .foregroundStyle(theme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                            .insetSectionRow()
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .background(LockAtmosphereBackground())
        .navigationTitle("アプリアイコン")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func applyAppIcon(_ choice: AppIconChoice) {
        guard UIApplication.shared.supportsAlternateIcons else {
            iconSwitchError = "この端末ではアプリアイコンの変更に対応していません。"
            return
        }
        guard choice.alternateIconName != UIApplication.shared.alternateIconName else {
            currentAlternateIconName = choice.alternateIconName
            return
        }
        Haptics.selection()
        LockSoundEngine.shared.play(.pinClick)
        iconSwitchError = nil
        UIApplication.shared.setAlternateIconName(choice.alternateIconName) { error in
            Task { @MainActor in
                if error != nil {
                    iconSwitchError = "アイコンを変更できませんでした。しばらく待ってからもう一度お試しください。"
                } else {
                    currentAlternateIconName = UIApplication.shared.alternateIconName
                }
            }
        }
    }
}

// MARK: - Theme Swatch Card

private struct ThemePresetCard: View {
    @Environment(\.appTheme) private var activeTheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let preset: AppThemeID
    let isSelected: Bool
    let isLocked: Bool
    let isFeatured: Bool
    let onSelect: () -> Void

    var body: some View {
        let preview = preset.theme
        let shape = RoundedRectangle(cornerRadius: activeTheme.innerCardRadius, style: .continuous)

        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    if preset == .coolLight {
                        HStack(spacing: 0) {
                            LinearGradient(
                                colors: [preview.swatchTop, preview.swatchBottom],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            LinearGradient(
                                colors: [preview.swatchDarkTop, preview.swatchDarkBottom],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                    } else {
                        LinearGradient(
                            colors: [preview.swatchTop, preview.swatchBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }

                    VStack(spacing: 6) {
                        PadlockMascotView(expression: .locked, size: isFeatured ? 32 : 28, animate: false)
                            .environment(\.appTheme, preview)
                        HStack(spacing: 4) {
                            Capsule()
                                .fill(preview.swatchButton)
                                .frame(width: isFeatured ? 42 : 34, height: 6)
                            Circle()
                                .fill(preview.accent)
                                .frame(width: 6, height: 6)
                            Circle()
                                .fill(preview.escapeStampFill)
                                .frame(width: 6, height: 6)
                        }
                    }
                }
                .frame(height: isFeatured ? 70 : 60)
                .clipShape(RoundedRectangle(cornerRadius: activeTheme.badgeRadius, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if isLocked {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.fill")
                            Text("PRO")
                        }
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(preview.primaryButtonForeground)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(preview.primaryButtonBackground.opacity(0.92), in: Capsule())
                        .padding(6)
                        .accessibilityHidden(true)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: activeTheme.badgeRadius, style: .continuous)
                        .strokeBorder(activeTheme.lockSurfaceBorder, lineWidth: 1)
                )

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(preset.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(activeTheme.lockInk)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                            .minimumScaleFactor(0.85)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(preset.subtitle)
                            .font(.caption2)
                            .foregroundStyle(activeTheme.lockSecondaryText)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(activeTheme.accentText)
                            .accessibilityHidden(true)
                    } else if isLocked {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(activeTheme.lockMutedText)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: isFeatured ? 118 : 110, alignment: .leading)
            .background(activeTheme.lockBackgroundTop.opacity(0.55), in: shape)
            .overlay(
                shape.strokeBorder(
                    isSelected ? activeTheme.accentText : activeTheme.lockSurfaceBorder,
                    lineWidth: isSelected ? 2 : 1
                )
            )
        }
        .buttonStyle(AppTactileButtonStyle(scale: 0.97))
        .accessibilityLabel("\(preset.displayName)、\(preset.subtitle)\(isLocked ? "（Pro限定）" : "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Pro Theme Preview Sheet (StoreKit 2 Ready)

private struct ProThemePreviewSheet: View {
    @Environment(\.appTheme) private var activeTheme
    @Environment(\.dismiss) private var dismiss
    let previewTheme: AppThemeID
    let onDebugUnlock: () -> Void

    var body: some View {
        let sample = previewTheme.theme

        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Live miniature preview rendered in the actual target theme
                    VStack(spacing: 14) {
                        HStack(spacing: 10) {
                            Image(AppIconChoice.forTheme(previewTheme).previewAssetName)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 34, height: 34)
                                .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                        .strokeBorder(sample.lockSurfaceBorder, lineWidth: 1)
                                )
                            StatusPill(
                                title: "ロック中",
                                foreground: sample.danger,
                                background: sample.danger.opacity(0.14)
                            )
                            Spacer()
                            Text("07:00〜")
                                .font(.caption.monospacedDigit().weight(.medium))
                                .foregroundStyle(sample.lockSecondaryText)
                        }

                        PadlockMascotView(expression: .locked, size: 78, animate: false)
                            .environment(\.appTheme, sample)

                        VStack(spacing: 4) {
                            Text(previewTheme.displayName)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(sample.lockInk)
                            Text(previewTheme.subtitle)
                                .font(.caption)
                                .foregroundStyle(sample.lockSecondaryText)
                        }

                        Text("証明してロックを解除")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(sample.primaryButtonForeground)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(sample.primaryButtonBackground, in: Capsule())
                    }
                    .padding(20)
                    .background(
                        LinearGradient(
                            colors: [sample.lockBackgroundTop, sample.lockBackgroundBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(sample.lockSurfaceBorder, lineWidth: 1)
                    )

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            StatusPill(
                                title: "ProveLock Pro",
                                foreground: activeTheme.accentText,
                                background: activeTheme.accentSoft
                            )
                            Text("近日リリース予定")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(activeTheme.lockSecondaryText)
                        }

                        Text("限定テーマと着せ替えアイコン")
                            .font(.headline)
                            .foregroundStyle(activeTheme.lockInk)

                        Text("ロックや証明などの基本機能はずっと無料です。ProveLock Pro では、セージペーパー・ウォームリネン・チャコール・黒板グリーンの限定4テーマと着せ替えアイコンが解放されます。")
                            .font(.footnote)
                            .foregroundStyle(activeTheme.lockSecondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(spacing: 10) {
                        #if DEBUG
                        Button {
                            Haptics.unlockedBounce()
                            onDebugUnlock()
                            dismiss()
                        } label: {
                            WideLabel(title: "開発用：Proを仮解放して試す", systemImage: "crown.fill")
                        }
                        .buttonStyle(AppPrimaryButtonStyle())
                        #endif

                        Button {
                            dismiss()
                        } label: {
                            WideLabel(title: "閉じる")
                        }
                        .buttonStyle(AppSecondaryButtonStyle())
                    }
                }
                .padding(20)
            }
            .background(LockAtmosphereBackground())
            .navigationTitle("テーマプレビュー")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}


// MARK: - Theme-Harmonized Settings Row Icon Label

enum SettingsRowIconTone {
    case solid
    case accent
    case warning
    case muted
}

struct SettingsRowLabel: View {
    let title: String
    let systemImage: String
    var tone: SettingsRowIconTone = .accent

    @Environment(\.appTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var badgeSide: CGFloat = 28

    private var iconForeground: Color {
        switch tone {
        case .solid: return theme.primaryButtonForeground
        case .accent: return theme.accentText
        case .warning: return theme.warningForeground
        case .muted: return theme.lockSecondaryText
        }
    }

    private var iconBackground: Color {
        switch tone {
        case .solid: return theme.primaryButtonBackground
        case .accent: return theme.accentSoft
        case .warning: return theme.warning
        case .muted: return theme.lockRingTrack
        }
    }

    var body: some View {
        let side = min(badgeSide, 36)
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(iconForeground)
                .frame(width: side, height: side)
                .background(
                    iconBackground,
                    in: RoundedRectangle(cornerRadius: theme.badgeRadius, style: .continuous)
                )
                .accessibilityHidden(true)

            Text(title)
                .foregroundStyle(theme.lockInk)
        }
    }
}


// MARK: - Alternate App Icon Choices (5 Themes 1-to-1)

private enum AppIconChoice: String, CaseIterable, Identifiable {
    case standard
    case sagePaper
    case warmLinen
    case charcoal
    case chalkboard

    var id: String { rawValue }

    static let proIcons: [AppIconChoice] = [.sagePaper, .warmLinen, .charcoal, .chalkboard]

    var isPro: Bool {
        self != .standard
    }

    var previewThemeID: AppThemeID {
        switch self {
        case .standard: return .coolLight
        case .sagePaper: return .sagePaper
        case .warmLinen: return .warmLinen
        case .charcoal: return .charcoal
        case .chalkboard: return .chalkboard
        }
    }

    /// Nil represents the primary brand icon (Warm Paper in Light, Dawn Navy in Dark).
    var alternateIconName: String? {
        switch self {
        case .standard: return nil
        case .sagePaper: return "AppIconSagePaper"
        case .warmLinen: return "AppIconWarmLinen"
        case .charcoal: return "AppIconCharcoal"
        case .chalkboard: return "AppIconChalkboard"
        }
    }

    var previewAssetName: String {
        switch self {
        case .standard: return "IconPreviewStandard"
        case .sagePaper: return "IconPreviewSagePaper"
        case .warmLinen: return "IconPreviewWarmLinen"
        case .charcoal: return "IconPreviewCharcoal"
        case .chalkboard: return "IconPreviewChalkboard"
        }
    }

    var displayName: String {
        switch self {
        case .standard: return "ProveLock 標準"
        case .sagePaper: return "セージペーパー"
        case .warmLinen: return "ウォームリネン"
        case .charcoal: return "チャコール"
        case .chalkboard: return "黒板グリーン"
        }
    }

    var shortLabel: String {
        switch self {
        case .standard: return "標準"
        case .sagePaper: return "セージ"
        case .warmLinen: return "リネン"
        case .charcoal: return "チャコール"
        case .chalkboard: return "黒板"
        }
    }

    static func forTheme(_ themeID: AppThemeID) -> AppIconChoice {
        switch themeID {
        case .coolLight: return .standard
        case .sagePaper: return .sagePaper
        case .warmLinen: return .warmLinen
        case .charcoal: return .charcoal
        case .chalkboard: return .chalkboard
        }
    }

    static func matching(alternateIconName: String?) -> AppIconChoice {
        switch alternateIconName {
        case "AppIconSagePaper": return .sagePaper
        case "AppIconWarmLinen": return .warmLinen
        case "AppIconCharcoal": return .charcoal
        case "AppIconChalkboard": return .chalkboard
        default: return .standard
        }
    }
}


// MARK: - Strict Protection Settings (Uninstall & Clock Tamper Guard)

private struct StrictProtectionSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var feedbackMessage: String?
    @State private var now = Date()

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Open editorial header directly on the atmospheric canvas
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(theme.accentText)
                            .accessibilityHidden(true)
                        Text("ロックの抜け道を防ぐ設定")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(theme.lockInk)
                    }
                    Text("オンの間、iOS のスクリーンタイム機能で「アプリ削除」と「日付と時刻の手動変更」を制限します。")
                        .font(.subheadline)
                        .foregroundStyle(theme.lockSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .font(.caption)
                            .foregroundStyle(theme.warning)
                            .padding(.top, 2)
                            .accessibilityHidden(true)
                        Text("iOS の仕様上、制限が有効な間は ProveLock だけでなく他のアプリも一時的に削除できなくなります。ロック解除または設定オフで元に戻ります。")
                            .font(.caption)
                            .foregroundStyle(theme.lockSecondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(theme.warningSoft)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(theme.warning.opacity(0.24), lineWidth: 1)
                            )
                    )
                }

                if model.screenTimeAuthState != .approved {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(theme.warning)
                                .padding(.top, 1)
                                .accessibilityHidden(true)
                            Text("この機能を有効にするには、先に「ブロックするアプリと権限」でスクリーンタイムを許可してください。")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(theme.lockInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        NavigationLink {
                            AppSelectionView()
                        } label: {
                            WideLabel(title: "ブロックするアプリと権限を開く", systemImage: "apps.iphone")
                        }
                        .buttonStyle(AppSecondaryButtonStyle())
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

                if let feedbackMessage {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(theme.accentText)
                            .accessibilityHidden(true)
                        Text(feedbackMessage)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(theme.lockInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(theme.accentSoft.opacity(0.65))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(theme.accent.opacity(0.26), lineWidth: 1)
                            )
                    )
                }

                if let readyAt = model.strictWeakenReadyAt, let target = model.strictWeakenTargetMode {
                    weakenCountdownCard(readyAt: readyAt, target: target)
                }

                // Single unified radio sheet with hairline dividers
                VStack(alignment: .leading, spacing: 8) {
                    Text("保護レベル")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(theme.lockSecondaryText)
                        .padding(.horizontal, 4)

                    SurfaceCard {
                        VStack(spacing: 0) {
                            let modes = StrictProtectionMode.allCases
                            ForEach(Array(modes.enumerated()), id: \.element.id) { index, mode in
                                modeOptionRow(mode)
                                if index < modes.count - 1 {
                                    Divider()
                                        .overlay(theme.lockSurfaceBorder)
                                        .padding(.leading, 34)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(LockAtmosphereBackground())
        .navigationTitle("アプリ削除・時刻変更を防止")
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(ticker) { tick in
            if model.strictWeakenReadyAt != nil {
                now = tick
            }
        }
    }

    private func modeOptionRow(_ mode: StrictProtectionMode) -> some View {
        let isSelected = model.strictProtectionMode == mode
        let isWeakeningLocked = model.isLockActive
            && !model.developerEditWhileLocked
            && StrictProtectionPolicy.isWeakening(from: model.strictProtectionMode, to: mode)

        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.85)) {
                selectMode(mode)
            }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : (isWeakeningLocked ? "lock.fill" : "circle"))
                    .font(.title3)
                    .foregroundStyle(isSelected ? theme.accent : (isWeakeningLocked ? theme.warning : theme.lockMutedText))
                    .padding(.top, 2)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(mode.title)
                            .font(.body.weight(isSelected ? .bold : .semibold))
                            .foregroundStyle(isSelected ? theme.accentText : theme.lockInk)
                        if mode == .whileLocked {
                            Text("おすすめ")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(theme.accentText)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(theme.accentSoft, in: Capsule())
                        }
                        if isWeakeningLocked {
                            Text("ロック中変更不可")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.warning)
                        }
                    }
                    Text(mode.shortDescription)
                        .font(.footnote)
                        .foregroundStyle(theme.lockSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.screenTimeAuthState != .approved && mode != .off)
        .opacity(model.screenTimeAuthState != .approved && mode != .off ? 0.55 : 1)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func weakenCountdownCard(readyAt: Date, target: StrictProtectionMode) -> some View {
        let remaining = max(0, Int(ceil(readyAt.timeIntervalSince(now))))
        let isReady = remaining == 0

        return SurfaceCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: isReady ? "checkmark.seal.fill" : "hourglass")
                        .foregroundStyle(isReady ? theme.accentText : theme.warning)
                        .accessibilityHidden(true)
                    Text("「\(target.title)」への変更待機中")
                        .font(.headline)
                        .foregroundStyle(theme.lockInk)
                }

                if isReady {
                    Text("3分間の待機が終わりました。下のボタンで変更を確定できます。")
                        .font(.subheadline)
                        .foregroundStyle(theme.lockSecondaryText)
                } else {
                    Text("衝動的な解除を防ぐため3分間の待機が必要です。残り \(Fmt.countdown(TimeInterval(remaining)))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(theme.lockSecondaryText)
                        .contentTransition(.numericText(countsDown: true))
                }

                HStack(spacing: 10) {
                    if isReady {
                        Button {
                            if model.confirmStrictProtectionWeaken(now: Date()) {
                                Haptics.unlockedBounce()
                                feedbackMessage = "「\(target.title)」へ変更しました。"
                            } else {
                                Haptics.warning()
                                feedbackMessage = "ロック中は設定を弱くできません。"
                            }
                        } label: {
                            WideLabel(title: "「\(target.title)」に変更を確定", systemImage: "checkmark")
                        }
                        .buttonStyle(AppPrimaryButtonStyle())
                    }
                    Button {
                        Haptics.selection()
                        model.cancelStrictProtectionWeaken()
                        feedbackMessage = nil
                    } label: {
                        Text("キャンセル")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.lockSecondaryText)
                            .frame(maxWidth: isReady ? nil : .infinity, minHeight: theme.minTouchTarget)
                            .padding(.horizontal, 14)
                            .background(theme.lockSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(AppTactileButtonStyle())
                }
            }
        }
    }

    private func selectMode(_ mode: StrictProtectionMode) {
        now = Date()
        let outcome = model.requestStrictProtectionChange(to: mode, now: now)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            switch outcome {
            case .applied:
                Haptics.selection()
                LockSoundEngine.shared.play(.pinClick)
                feedbackMessage = nil
            case .blockedWhileLocked:
                Haptics.warning()
                feedbackMessage = "ロック中は保護レベルを下げられません。ロック解除後に変更してください。"
            case .waitStarted:
                Haptics.selection()
                feedbackMessage = nil
            }
        }
    }
}
