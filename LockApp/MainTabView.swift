import LockCore
import SwiftUI

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("selectedThemeID") private var selectedThemeRaw: String = AppThemeID.coolLight.rawValue
    @State private var didPlayColdLaunch = false

    private var themeID: AppThemeID {
        AppThemeID(rawValue: selectedThemeRaw) ?? .coolLight
    }

    private var theme: AppTheme {
        themeID.theme
    }

    private var themeBinding: Binding<AppThemeID> {
        Binding(
            get: { AppThemeID(rawValue: selectedThemeRaw) ?? .coolLight },
            set: { newID in
                selectedThemeRaw = newID.rawValue
                syncThemeToAppGroup(newID, reloadExtensions: true)
            }
        )
    }

    private func syncThemeToAppGroup(_ id: AppThemeID, reloadExtensions: Bool = false) {
        if let defaults = UserDefaults(suiteName: Config.appGroupIdentifier) {
            defaults.set(id.rawValue, forKey: "selectedThemeID")
            defaults.set(id.rawValue, forKey: "onboarding.themeID")
        }
        if reloadExtensions {
            model.syncLiveActivityAndWidgets(themeID: id.rawValue, forceWidgetReload: true)
        }
    }

    var body: some View {
        @Bindable var model = model

        ZStack {
            TabView(selection: $model.selectedTab) {
                HomeView()
                    .tabItem {
                        Label("今日", systemImage: "checklist")
                    }
                    .tag(AppTab.today)

                RulesView()
                    .tabItem {
                        Label("予定・習慣", systemImage: "calendar.badge.clock")
                    }
                    .tag(AppTab.schedule)

                HistoryView()
                    .tabItem {
                        Label("記録", systemImage: "chart.bar.fill")
                    }
                    .tag(AppTab.history)

                SettingsView(selectedThemeID: themeBinding)
                    .tabItem {
                        Label("設定", systemImage: "gearshape")
                    }
                    .tag(AppTab.settings)
            }
            .tint(theme.accent)
            .allowsHitTesting(!model.isShowingOnboarding && model.activeLaunchAnimation == nil)

            if model.isShowingOnboarding {
                OnboardingView(
                    initialProfile: model.onboardingProfile,
                    isReplay: model.hasCompletedOnboarding,
                    onDismiss: {
                        model.dismissOnboardingReplay()
                    },
                    onComplete: { profile in
                        model.completeOnboarding(profile: profile)
                    }
                )
                .zIndex(80)
            }

            if let launchRequest = model.activeLaunchAnimation {
                LaunchAnimationView(
                    request: launchRequest,
                    onFinish: {
                        model.activeLaunchAnimation = nil
                        model.refreshIfNeeded(at: Date())
                    }
                )
                .id(launchRequest.id)
                .zIndex(85)
            }

            if let celebration = model.activeUnlockCelebration {
                UnlockCelebrationOverlayView(celebration: celebration) {
                    withAnimation(.easeOut(duration: 0.18)) {
                        model.activeUnlockCelebration = nil
                    }
                }
                .transition(.opacity)
                .zIndex(90)
            }

            if scenePhase != .active && model.activeLaunchAnimation == nil {
                PrivacyCoverView()
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        .environment(\.appTheme, theme)
        .preferredColorScheme(theme.usesDarkChrome ? .dark : nil)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: selectedThemeRaw)
        .onChange(of: selectedThemeRaw) { _, newRaw in
            syncThemeToAppGroup(AppThemeID(rawValue: newRaw) ?? .coolLight, reloadExtensions: true)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                if model.consumePendingExternalActionsIfNeeded() {
                    model.activeLaunchAnimation = nil
                }
                if model.activeLaunchAnimation == nil {
                    model.refresh()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            model.refresh()
        }
        .onAppear {
            syncThemeToAppGroup(themeID)
            if model.consumePendingExternalActionsIfNeeded() {
                didPlayColdLaunch = true
                model.activeLaunchAnimation = nil
                return
            }
            guard !didPlayColdLaunch else { return }
            didPlayColdLaunch = true
            guard model.hasCompletedOnboarding,
                  !model.isShowingOnboarding,
                  model.activeLaunchAnimation == nil else {
                return
            }
            model.activeLaunchAnimation = LaunchAnimationRequest(
                isLocked: model.isLockActive,
                isAllClear: model.dayOutcome.isAllCleanClear
            )
        }
        .onOpenURL { url in
            model.activeLaunchAnimation = nil
            model.handleIncomingURL(url)
        }
    }
}
