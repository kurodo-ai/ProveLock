import Foundation
import LockCore

extension AppModel {
    // MARK: - Notifications, Deep Links & Onboarding Profile

    func handleNotificationUserInfo(_ userInfo: [String: String]) {
        guard let route = userInfo[Notifications.UserInfoKey.route] else { return }
        selectedTab = .today
        refresh()
        switch route {
        case Notifications.RouteValue.proof:
            let todoId = userInfo[Notifications.UserInfoKey.todoId].flatMap(UUID.init(uuidString:))
            pendingRoute = .openProof(todoId: todoId)
        case Notifications.RouteValue.escape:
            let todoId = userInfo[Notifications.UserInfoKey.todoId].flatMap(UUID.init(uuidString:))
            pendingRoute = .openEscape(todoId: todoId)
        case Notifications.RouteValue.home:
            pendingRoute = .openHome
        default:
            break
        }
    }

    /// Handles `lockapp://proof?todoId=<UUID>`, `lockapp://escape?todoId=<UUID>`, and `lockapp://home` URLs.
    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "lockapp" else { return }
        selectedTab = .today
        refresh()
        switch url.host?.lowercased() {
        case "proof":
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let rawID = comps?.queryItems?.first(where: { $0.name == "todoId" })?.value
            pendingRoute = .openProof(todoId: rawID.flatMap(UUID.init(uuidString:)))
        case "escape":
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let rawID = comps?.queryItems?.first(where: { $0.name == "todoId" })?.value
            pendingRoute = .openEscape(todoId: rawID.flatMap(UUID.init(uuidString:)))
        case "quicklock":
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let minutes = comps?.queryItems?.first(where: { $0.name == "minutes" })?.value.flatMap(Int.init) ?? 30
            pendingRoute = .startQuickLock(minutes: max(5, min(240, minutes)))
        case "home", nil:
            pendingRoute = .openHome
        default:
            break
        }
    }

    func completeOnboarding(profile: OnboardingProfile) {
        self.onboardingProfile = profile
        if let encoded = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(encoded, forKey: Self.onboardingProfileKey)
        }
        profile.syncToAppGroupIfAvailable()
        self.isPeakSuggestionDismissed = false
        self.hasCompletedOnboarding = true
        self.selectedTab = .today
        self.isShowingOnboarding = false
    }

    var onboardingUserName: String? {
        onboardingProfile?.trimmedName
    }

    var onboardingPeakHour: Int {
        onboardingProfile?.resolvedPeakHour ?? 22
    }

    var onboardingPeakRangeLabel: String {
        onboardingProfile?.peakBlockRangeLabel ?? "22:00〜23:00"
    }

    /// True if any enabled rule already covers the diagnosed peak hour.
    var hasPeakHourRule: Bool {
        let peak = onboardingPeakHour
        return config.items.contains { item in
            guard item.isEnabled else { return false }
            if item.startTime.hour == peak { return true }
            if case let .plain(until) = item.proof {
                let startMins = item.startTime.hour * 60 + item.startTime.minute
                let endMins = until.hour * 60 + until.minute
                let peakMins = peak * 60
                return startMins <= peakMins && peakMins < endMins
            }
            return false
        }
    }

    /// Surfaces a one-tap peak-hour block suggestion for users who completed onboarding
    /// and already have To-Dos (empty-state users see it directly inside the hero setup card).
    var shouldShowPeakSuggestionCard: Bool {
        onboardingProfile != nil
            && !isPeakSuggestionDismissed
            && !config.items.isEmpty
            && !hasPeakHourRule
    }

    func dismissPeakSuggestion() {
        isPeakSuggestionDismissed = true
    }

    func updateOnboardingPeakHour(_ hour: Int) {
        let clamped = max(0, min(23, hour))
        var profile = onboardingProfile ?? OnboardingProfile(
            name: "",
            age: 17,
            estimatedDailyHours: 4.0,
            peakHour: clamped,
            completedAt: Date()
        )
        profile.peakHour = clamped
        onboardingProfile = profile
        if let encoded = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(encoded, forKey: Self.onboardingProfileKey)
        }
        profile.syncToAppGroupIfAvailable()
    }


    // MARK: - Pre-Lock 5-Minute Reminders

    func syncPreLockReminders(now: Date = Date()) {
        guard preLockReminderEnabled else {
            Notifications.syncPreLockReminders([], enabled: false)
            return
        }
        let completedTodayIds = Set(
            snapshot.items
                .filter { $0.progress.completedAt != nil }
                .map(\.id)
        )
        let reminders = PreLockReminderPlanner.plan(
            config: config,
            now: now,
            completedTodayIds: completedTodayIds
        )
        Notifications.syncPreLockReminders(reminders, enabled: true)
    }

    // MARK: - AI Photo Judge Quota

    var remainingPhotoJudgeCount: Int {
        photoJudgeQuota.remainingCount(for: todayDayKey)
    }

    func checkPhotoJudgeQuota(now: Date = Date()) -> PhotoJudgeQuota.CheckResult {
        #if DEBUG
        if developerInstantEscape {
            return .allowed(remainingAfterThis: PhotoJudgeQuota.defaultDailyLimit)
        }
        #endif
        return photoJudgeQuota.check(for: todayDayKey, now: now)
    }

    func recordPhotoJudgeAttempt(now: Date = Date()) {
        photoJudgeQuota.recordAttempt(for: todayDayKey, now: now)
        if let encoded = try? JSONEncoder().encode(photoJudgeQuota) {
            Self.appGroupDefaults?.set(encoded, forKey: PhotoJudgeQuota.appGroupDefaultsKey)
        }
    }

    // MARK: - Control Center / App Intent Pending Actions

    /// Consumes a quick-focus request queued by the Control Center widget (`LockWidget` extension).
    /// Returns `true` if a fresh external request was found (so cold-launch animation can be skipped).
    @discardableResult
    func consumePendingExternalActionsIfNeeded(now: Date = Date()) -> Bool {
        guard let defaults = Self.appGroupDefaults else { return false }
        let minutes = defaults.integer(forKey: Self.pendingQuickLockMinutesKey)
        let ts = defaults.double(forKey: Self.pendingQuickLockTimestampKey)
        guard minutes > 0, ts > 0 else { return false }

        defaults.removeObject(forKey: Self.pendingQuickLockMinutesKey)
        defaults.removeObject(forKey: Self.pendingQuickLockTimestampKey)

        // Ignore stale requests older than 60 seconds.
        guard abs(now.timeIntervalSince1970 - ts) <= 60 else { return false }
        selectedTab = .today
        pendingRoute = .startQuickLock(minutes: max(5, min(240, minutes)))
        return true
    }

}
