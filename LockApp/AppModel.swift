import Combine
#if canImport(FamilyControls) && !targetEnvironment(simulator)
import FamilyControls
#endif
import Foundation
import LockCore
import Observation
import SwiftUI

enum AppTab: Hashable {
    case today
    case schedule
    case history
    case settings
}

/// Deep-link / notification-tap destination (used by timer alerts and Part 2 ShieldAction handoff).
enum AppRoute: Equatable {
    case openHome
    case openProof(todoId: UUID?)
    case openEscape(todoId: UUID?)
    case startQuickLock(minutes: Int)
}

/// Shared observable state for LockApp backed by LockCore's `TodoCoordinator`.
@MainActor
@Observable
final class AppModel {
    private let coordinator: TodoCoordinator
    private let makeJudge: (String) -> AIJudge

    private(set) var config: TodoConfig = TodoConfig()
    private(set) var snapshot: TodoDaySnapshot = TodoDaySnapshot(
        day: DayKey(Date(), calendar: .autoupdatingCurrent),
        mode: .perTodo,
        overallState: .notScheduled,
        items: [],
        primaryActiveTodoId: nil,
        completedCount: 0,
        totalCount: 0
    )
    private(set) var records: [TodoDayRecord] = []
    private(set) var screenTimeAuthState: ScreenTimeAuthorizationState = .notDetermined
    private(set) var blockedSelectionSummary: ScreenTimeSelectionSummary = .empty

    // Cached derived values recomputed only in `refresh()` when underlying data changes.
    private(set) var proofStreak: Int = 0
    private(set) var todoTitleMap: [UUID: String] = [:]
    private(set) var recurringItems: [TodoItem] = []
    private(set) var oneOffItems: [TodoItem] = []
    @ObservationIgnored private var nextBoundaryDate: Date?
    @ObservationIgnored private var lastRefreshedDay: DayKey?
    @ObservationIgnored private var authStatusCancellable: AnyCancellable?
    @ObservationIgnored private var authHydrationTask: Task<Void, Never>?
    @ObservationIgnored private var hasVerifiedAuthStatus: Bool = false
    private static let lastKnownScreenTimeApprovedKey = "lockapp.lastKnownScreenTimeApproved.v1"

    var lastError: String?
    var guardNotice: String?

    var selectedTab: AppTab = .today
    var expandLockModeOnRulesAppear: Bool = false
    var pendingRoute: AppRoute?
    var activeUnlockCelebration: UnlockCelebration?
    var activeLaunchAnimation: LaunchAnimationRequest?

    var hasPhotoConsent: Bool {
        didSet { UserDefaults.standard.set(hasPhotoConsent, forKey: Self.photoConsentKey) }
    }
    private static let photoConsentKey = "lockapp.hasPhotoConsent.v1"

    var hasCompletedOnboarding: Bool {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: Self.onboardingCompletedKey) }
    }
    private static let onboardingCompletedKey = "lockapp.hasCompletedOnboarding.v1"
    private static let onboardingProfileKey = "lockapp.onboardingProfile.v1"
    private static let peakSuggestionDismissedKey = "lockapp.dismissedPeakSuggestion.v1"

    var isShowingOnboarding: Bool = false
    private(set) var onboardingProfile: OnboardingProfile?
    var isPeakSuggestionDismissed: Bool {
        didSet {
            UserDefaults.standard.set(isPeakSuggestionDismissed, forKey: Self.peakSuggestionDismissedKey)
        }
    }

    var soundEffectsEnabled: Bool {
        didSet { LockSoundEngine.shared.isEnabled = soundEffectsEnabled }
    }

    // MARK: - Strict Protection (Uninstall & Clock Tamper Guard)

    private(set) var strictProtectionMode: StrictProtectionMode = .off
    private(set) var strictWeakenRequestedAt: Date?
    private(set) var strictWeakenTargetMode: StrictProtectionMode?

    // MARK: - Pre-Lock 5-Minute Reminder

    var preLockReminderEnabled: Bool {
        didSet {
            Self.appGroupDefaults?.set(preLockReminderEnabled, forKey: Self.preLockReminderKey)
            UserDefaults.standard.set(preLockReminderEnabled, forKey: Self.preLockReminderKey)
            syncPreLockReminders()
        }
    }
    private static let preLockReminderKey = "provelock.preLockReminderEnabled.v1"

    // MARK: - AI Photo Judge Quota

    private(set) var photoJudgeQuota: PhotoJudgeQuota

    static var appGroupDefaults: UserDefaults? {
        UserDefaults(suiteName: Config.appGroupIdentifier)
    }

    static let pendingQuickLockMinutesKey = "provelock.pendingQuickLockMinutes"
    static let pendingQuickLockTimestampKey = "provelock.pendingQuickLockTimestamp"

    #if DEBUG
    var developerEditWhileLocked: Bool {
        didSet {
            UserDefaults.standard.set(developerEditWhileLocked, forKey: Self.devEditKey)
            coordinator.setAllowConfigEditWhileLocked(developerEditWhileLocked)
            if developerEditWhileLocked {
                guardNotice = nil
            }
        }
    }
    private static let devEditKey = "lockapp.debug.allowEditWhileLocked.v1"

    var developerInstantEscape: Bool {
        didSet {
            UserDefaults.standard.set(developerInstantEscape, forKey: Self.devInstantEscapeKey)
            coordinator.setEscapeWaitOverride(developerInstantEscape ? 0 : nil)
        }
    }
    private static let devInstantEscapeKey = "lockapp.debug.instantEscape.v1"
    #else
    var developerEditWhileLocked: Bool { false }
    var developerInstantEscape: Bool { false }
    #endif

    init(
        coordinator: TodoCoordinator,
        makeJudge: @escaping (String) -> AIJudge = { GeminiJudge(apiKey: $0) }
    ) {
        self.coordinator = coordinator
        self.makeJudge = makeJudge
        self.hasPhotoConsent = UserDefaults.standard.bool(forKey: Self.photoConsentKey)
        let completedOnboarding = UserDefaults.standard.bool(forKey: Self.onboardingCompletedKey)
        self.hasCompletedOnboarding = completedOnboarding
        if let rawProfile = UserDefaults.standard.data(forKey: Self.onboardingProfileKey),
           let decoded = try? JSONDecoder().decode(OnboardingProfile.self, from: rawProfile) {
            self.onboardingProfile = decoded
        }
        self.isPeakSuggestionDismissed = UserDefaults.standard.bool(forKey: Self.peakSuggestionDismissedKey)
        self.isShowingOnboarding = !completedOnboarding
        self.soundEffectsEnabled = LockSoundEngine.shared.isEnabled
        let sharedDefaults = Self.appGroupDefaults
        self.strictProtectionMode = StrictProtectionPolicy.loadMode(from: sharedDefaults)
        if let rawWeakenTime = sharedDefaults?.object(forKey: StrictProtectionPolicy.weakenRequestDefaultsKey) as? Double,
           let rawTarget = sharedDefaults?.string(forKey: StrictProtectionPolicy.weakenTargetDefaultsKey),
           let targetMode = StrictProtectionMode(rawValue: rawTarget) {
            self.strictWeakenRequestedAt = Date(timeIntervalSince1970: rawWeakenTime)
            self.strictWeakenTargetMode = targetMode
        } else {
            self.strictWeakenRequestedAt = nil
            self.strictWeakenTargetMode = nil
        }
        if let storedPreLock = sharedDefaults?.object(forKey: Self.preLockReminderKey) as? Bool {
            self.preLockReminderEnabled = storedPreLock
        } else if let stdPreLock = UserDefaults.standard.object(forKey: Self.preLockReminderKey) as? Bool {
            self.preLockReminderEnabled = stdPreLock
        } else {
            self.preLockReminderEnabled = true
        }
        let today = DayKey(Date(), calendar: .autoupdatingCurrent)
        if let rawQuota = sharedDefaults?.data(forKey: PhotoJudgeQuota.appGroupDefaultsKey),
           let decodedQuota = try? JSONDecoder().decode(PhotoJudgeQuota.self, from: rawQuota) {
            self.photoJudgeQuota = decodedQuota
        } else {
            self.photoJudgeQuota = PhotoJudgeQuota(day: today)
        }
        #if DEBUG
        let allowEdit = UserDefaults.standard.object(forKey: Self.devEditKey) == nil
            ? true
            : UserDefaults.standard.bool(forKey: Self.devEditKey)
        let instantEscape = UserDefaults.standard.object(forKey: Self.devInstantEscapeKey) == nil
            ? true
            : UserDefaults.standard.bool(forKey: Self.devInstantEscapeKey)
        self.developerEditWhileLocked = allowEdit
        self.developerInstantEscape = instantEscape
        coordinator.setAllowConfigEditWhileLocked(allowEdit)
        coordinator.setEscapeWaitOverride(instantEscape ? 0 : nil)
        #endif
        refresh()
        startObservingScreenTimeAuthorization()
    }

    /// Resolves the App Group shared directory once Part 2 entitlements are active,
    /// migrating Part 1 sandbox files non-destructively, and falling back to Application Support in Part 1.
    static func resolvedStorageDirectory() -> URL {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let localDir = support.appendingPathComponent("LockApp", isDirectory: true)

        if let bundleID = Bundle.main.bundleIdentifier,
           let groupRoot = fm.containerURL(forSecurityApplicationGroupIdentifier: "group.\(bundleID)") {
            let groupDir = groupRoot.appendingPathComponent("LockApp", isDirectory: true)
            _ = try? SharedStorageMigrator.migrateIfNeeded(from: localDir, to: groupDir)
            return groupDir
        }
        return localDir
    }

    static func live() -> AppModel {
        let dir = resolvedStorageDirectory()
        let store = FileRecordStore(directory: dir)
        let blocker: Blocker = Config.isPart2ScreenTimeEnabled
            ? ScreenTimeBlocker(store: store)
            : NoopBlocker()
        let coordinator = TodoCoordinator(store: store, blocker: blocker)
        let model = AppModel(coordinator: coordinator)
        Notifications.installRouteHandler { [weak model] userInfo in
            model?.handleNotificationUserInfo(userInfo)
        }
        return model
    }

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

    var isScreenTimeSetupIncomplete: Bool {
        guard Config.isPart2ScreenTimeEnabled else { return false }
        guard screenTimeAuthState != .unavailable else { return false }
        return screenTimeAuthState != .approved || blockedSelectionSummary.isEmpty
    }

    var screenTimeSettingsStatusLabel: String {
        switch screenTimeAuthState {
        case .unavailable:
            return "シミュレーター"
        case .denied:
            return "拒否中"
        case .notDetermined:
            return "未許可"
        case .approved:
            return blockedSelectionSummary.isEmpty ? "未設定" : blockedSelectionSummary.shortLabel
        }
    }

    func refreshScreenTimeStatus() {
        let store = FileRecordStore(directory: Self.resolvedStorageDirectory())
        let newSummary = ScreenTimeBlocker.selectionSummary(from: store)
        if blockedSelectionSummary != newSummary {
            blockedSelectionSummary = newSummary
        }

        let rawAuth = ScreenTimeBlocker.currentAuthorizationState()
        applyRawScreenTimeAuthorization(rawAuth, hasSavedSelection: !newSummary.isEmpty)
    }

    private func applyRawScreenTimeAuthorization(
        _ rawAuth: ScreenTimeAuthorizationState,
        hasSavedSelection: Bool
    ) {
        let resolvedAuth: ScreenTimeAuthorizationState
        switch rawAuth {
        case .approved:
            hasVerifiedAuthStatus = true
            UserDefaults.standard.set(true, forKey: Self.lastKnownScreenTimeApprovedKey)
            resolvedAuth = .approved
        case .denied:
            hasVerifiedAuthStatus = true
            UserDefaults.standard.set(false, forKey: Self.lastKnownScreenTimeApprovedKey)
            resolvedAuth = .denied
        case .unavailable:
            hasVerifiedAuthStatus = true
            resolvedAuth = .unavailable
        case .notDetermined:
            let hadPriorApproval =
                UserDefaults.standard.bool(forKey: Self.lastKnownScreenTimeApprovedKey) || hasSavedSelection
            if !hasVerifiedAuthStatus && hadPriorApproval {
                // Apple's FamilyControls daemon hydrates `authorizationStatus` asynchronously on cold start.
                // Hold `.approved` during the brief hydration window so the Screen Time warning banner
                // never flashes inside the launch animation shackle portal.
                resolvedAuth = .approved
            } else {
                UserDefaults.standard.set(false, forKey: Self.lastKnownScreenTimeApprovedKey)
                resolvedAuth = .notDetermined
            }
        }
        if screenTimeAuthState != resolvedAuth {
            screenTimeAuthState = resolvedAuth
        }
    }

    private func startObservingScreenTimeAuthorization() {
        #if canImport(FamilyControls) && !targetEnvironment(simulator)
        authStatusCancellable = AuthorizationCenter.shared.$authorizationStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                let mapped: ScreenTimeAuthorizationState
                switch status {
                case .approved: mapped = .approved
                case .denied: mapped = .denied
                case .notDetermined: mapped = .notDetermined
                default: mapped = .notDetermined
                }
                self.applyRawScreenTimeAuthorization(
                    mapped,
                    hasSavedSelection: !self.blockedSelectionSummary.isEmpty
                )
            }

        if !hasVerifiedAuthStatus {
            authHydrationTask?.cancel()
            authHydrationTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(1500))
                guard let self, !Task.isCancelled else { return }
                self.hasVerifiedAuthStatus = true
                self.refreshScreenTimeStatus()
            }
        }
        #endif
    }

    /// Immediately starts a one-off plain timed block from right now for `minutes` (clamped to 23:59).
    struct QuickLockPreset: Equatable, Identifiable {
        var id: Int { endTotalMinutes }
        let label: String
        let minutes: Int
        let endTotalMinutes: Int
    }

    func availableQuickLockPresets(now: Date = Date()) -> [QuickLockPreset] {
        if config.mode == .allDaily,
           records.first(where: { $0.day == snapshot.day })?.dayEscapedAt != nil {
            return []
        }
        let cal = Calendar.autoupdatingCurrent
        let comps = cal.dateComponents([.hour, .minute], from: now)
        let startTotal = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let maxEnd = 23 * 60 + 59
        guard maxEnd - startTotal >= 5 else { return [] }

        let candidates: [(label: String, minutes: Int)] = [
            ("30分", 30),
            ("1時間", 60),
            ("2時間", 120)
        ]
        var seenEnds = Set<Int>()
        var result: [QuickLockPreset] = []
        for candidate in candidates {
            let clampedEnd = min(maxEnd, startTotal + candidate.minutes)
            let actual = clampedEnd - startTotal
            guard actual >= 5, seenEnds.insert(clampedEnd).inserted else { continue }
            let label = actual < candidate.minutes ? "23:59まで" : candidate.label
            result.append(QuickLockPreset(label: label, minutes: candidate.minutes, endTotalMinutes: clampedEnd))
        }
        return result
    }

    @discardableResult
    func startQuickBlock(minutes: Int, now: Date = Date()) -> Bool {
        let cal = Calendar.autoupdatingCurrent
        let comps = cal.dateComponents([.hour, .minute], from: now)
        let curHour = comps.hour ?? 0
        let curMinute = comps.minute ?? 0
        let startTotal = curHour * 60 + curMinute
        let endTotal = min(23 * 60 + 59, startTotal + max(5, minutes))

        guard endTotal - startTotal >= 5 else {
            guardNotice = "23:55以降は今日分のクイックロックを作成できません。"
            return false
        }

        if config.mode == .allDaily {
            let todayRecord = records.first(where: { $0.day == snapshot.day })
            if todayRecord?.dayEscapedAt != nil {
                guardNotice = "今日は一括クリアを非常解除済みのため即ロックできません。明日または時間帯別モードで利用できます。"
                return false
            }
        }

        let actualMinutes = endTotal - startTotal
        let durationLabel: String
        if actualMinutes >= 60 && actualMinutes % 60 == 0 {
            durationLabel = "\(actualMinutes / 60)時間"
        } else {
            durationLabel = "\(actualMinutes)分"
        }

        let startTime = TimeOfDay(hour: curHour, minute: curMinute)
        let endTime = TimeOfDay(hour: endTotal / 60, minute: endTotal % 60)
        let item = TodoItem(
            title: "今すぐ集中 \(durationLabel)",
            schedule: .oneOff(day: todayDayKey),
            startTime: startTime,
            proof: .plain(until: endTime),
            unlock: .untilEndOfDay,
            isEnabled: true
        )

        let ok = addTodo(item)
        if ok {
            if actualMinutes < minutes {
                guardNotice = "日付をまたがないため 23:59 まで（\(actualMinutes)分）ロックを開始しました。"
            }
            if let endDate = cal.date(bySettingHour: endTime.hour, minute: endTime.minute, second: 0, of: now),
               endDate > now {
                Notifications.scheduleLocal(
                    id: "quick-block-\(item.id.uuidString)",
                    title: "「\(item.title)」が終わりました",
                    at: endDate,
                    userInfo: [Notifications.UserInfoKey.route: Notifications.RouteValue.home]
                )
            }
        }
        return ok
    }

    @discardableResult
    func addPeakHourBlock() -> Bool {
        let peak = onboardingPeakHour
        let endHour = onboardingProfile?.peakBlockEndHour ?? (peak < 23 ? peak + 1 : 23)
        let endMinute = onboardingProfile?.peakBlockEndMinute ?? (peak < 23 ? 0 : 55)
        let item = TodoItem(
            title: "\(peak)時台のスマホ断ち",
            schedule: .recurring(weekdays: Set(Weekday.allCases)),
            startTime: TimeOfDay(hour: peak, minute: 0),
            proof: .plain(until: TimeOfDay(hour: endHour, minute: endMinute)),
            unlock: .untilEndOfDay,
            isEnabled: true
        )
        let ok = addTodo(item)
        if ok {
            isPeakSuggestionDismissed = true
        }
        return ok
    }

    func presentOnboardingReplay() {
        self.isShowingOnboarding = true
    }

    func dismissOnboardingReplay() {
        guard hasCompletedOnboarding else { return }
        self.isShowingOnboarding = false
    }

    var isLockActive: Bool {
        switch snapshot.overallState {
        case .locked, .timerRunning, .escapeWaiting:
            return true
        case .notScheduled, .notYetLocked, .unlocked:
            return false
        }
    }

    /// True when config edits/deletes/mode changes should be blocked in UI.
    /// In DEBUG builds, respects the temporary Developer Mode toggle.
    var isConfigEditBlocked: Bool {
        isLockActive && !developerEditWhileLocked
    }

    struct DayOutcomeSummary: Equatable {
        let totalCount: Int
        let achievedCount: Int
        let escapedItemCount: Int
        let usedDayEscape: Bool
        let allResolved: Bool
        let isAllCleanClear: Bool

        var unresolvedCount: Int { max(0, totalCount - achievedCount - escapedItemCount) }

        var proofCompletionSummary: String {
            if isAllCleanClear {
                return "今日すべて達成（\(achievedCount) / \(totalCount)）"
            } else if allResolved && escapedItemCount > 0 {
                return "今日の予定終了（達成 \(achievedCount)件 · やめる \(escapedItemCount)件）"
            } else if escapedItemCount > 0 {
                return "達成 \(achievedCount)件 · やめる \(escapedItemCount)件 · 残り \(unresolvedCount)件"
            } else {
                return "今日 \(achievedCount) / \(totalCount) 達成"
            }
        }

        var compactCounterText: String {
            if escapedItemCount > 0 {
                return "\(achievedCount) / \(totalCount) 達成 · やめる \(escapedItemCount)"
            }
            return "\(achievedCount) / \(totalCount) 達成"
        }
    }

    var dayOutcome: DayOutcomeSummary {
        let todayRecord = records.first(where: { $0.day == snapshot.day })
        let usedDayEscape = todayRecord?.dayEscapedAt != nil
        let escapedItemCount = snapshot.items.filter {
            if case .completed(_, .escape) = $0.state { return true }
            return false
        }.count
        let achievedCount = max(0, snapshot.completedCount - escapedItemCount)
        let totalCount = snapshot.totalCount
        let allResolved = totalCount > 0 && snapshot.completedCount >= totalCount
        let isAllCleanClear = allResolved && escapedItemCount == 0 && !usedDayEscape
        return DayOutcomeSummary(
            totalCount: totalCount,
            achievedCount: achievedCount,
            escapedItemCount: escapedItemCount,
            usedDayEscape: usedDayEscape,
            allResolved: allResolved,
            isAllCleanClear: isAllCleanClear
        )
    }

    /// True only when the specific To-Do itself is currently inside its active lock window (not a pre-start early timer).
    func canRequestEscape(for todo: TodoItem, now: Date = Date()) -> Bool {
        guard isLockActive,
              let itemSnap = snapshot.items.first(where: { $0.id == todo.id }),
              itemSnap.progress.completedAt == nil else {
            return false
        }
        let cal = Calendar.autoupdatingCurrent
        var comps = cal.dateComponents([.year, .month, .day], from: now)
        let startTime = config.mode == .allDaily ? config.dailyStartTime : todo.startTime
        comps.hour = startTime.hour
        comps.minute = startTime.minute
        comps.second = 0
        let lockStart = cal.date(from: comps) ?? now

        switch itemSnap.state {
        case .locked, .plainActive, .escapeWaiting:
            return true
        case .timerRunning:
            return now >= lockStart
        default:
            return false
        }
    }

    var activeTodoSnapshot: TodoItemSnapshot? {
        if let id = snapshot.primaryActiveTodoId,
           let match = snapshot.items.first(where: { $0.id == id }) {
            return match
        }
        return snapshot.items.first { $0.progress.completedAt == nil }
    }

    var mascotExpression: PadlockMascotView.Expression {
        if config.items.isEmpty {
            return .welcome
        }
        switch snapshot.overallState {
        case .notScheduled:
            return .notScheduled
        case .notYetLocked:
            return .notYetLocked
        case .locked:
            return .locked
        case .timerRunning:
            return .timerRunning
        case .escapeWaiting:
            return .escapeWaiting
        case .unlocked:
            let todayRecord = records.first(where: { $0.day == snapshot.day })
            let usedDayEscape = (todayRecord?.dayEscapedAt != nil)
            let onlyEscapes = snapshot.items.allSatisfy { item in
                if case .completed(_, .escape) = item.state { return true }
                return false
            } && !snapshot.items.isEmpty
            return (usedDayEscape || onlyEscapes) ? .unlockedEscape : .unlockedProof
        }
    }

    var todayDayKey: DayKey {
        DayKey(Date(), calendar: .autoupdatingCurrent)
    }

    var isAPIKeyConfigured: Bool {
        Config.activeAIJudgeProvider != nil
    }

    // MARK: - Refresh

    func refresh() {
        let now = Date()
        let currentDay = DayKey(now, calendar: .autoupdatingCurrent)
        do {
            let newConfig = try coordinator.config()
            let newSnapshot = try coordinator.snapshot()
            let newRecords = try coordinator.history()

            let configChanged = config != newConfig
            let recordsChanged = records != newRecords || lastRefreshedDay != currentDay

            if configChanged {
                config = newConfig
            }
            if snapshot != newSnapshot {
                snapshot = newSnapshot
            }
            if records != newRecords {
                records = newRecords
            }
            if lastError != nil {
                lastError = nil
            }

            if configChanged || todoTitleMap.count != newConfig.items.count {
                let newTitleMap = Dictionary(
                    uniqueKeysWithValues: newConfig.items.map { ($0.id, $0.title) }
                )
                if todoTitleMap != newTitleMap {
                    todoTitleMap = newTitleMap
                }
                let newRecurring = newConfig.items.filter {
                    if case .recurring = $0.schedule { return true }
                    return false
                }
                if recurringItems != newRecurring {
                    recurringItems = newRecurring
                }
                let newOneOff = newConfig.items.filter {
                    if case .oneOff = $0.schedule { return true }
                    return false
                }
                if oneOffItems != newOneOff {
                    oneOffItems = newOneOff
                }
            }

            if recordsChanged {
                let newStreak = Self.computeProofStreak(records: newRecords, todayDayKey: currentDay)
                if proofStreak != newStreak {
                    proofStreak = newStreak
                }
            }

            lastRefreshedDay = currentDay
            nextBoundaryDate = Self.computeNextBoundaryDate(for: newSnapshot, now: now)
            syncLiveActivityAndWidgets()
            syncPreLockReminders()
            syncStrictProtection()
        } catch {
            lastError = "データの読み込みに失敗しました。"
        }
        refreshScreenTimeStatus()
    }

    /// Synchronizes ActivityKit Live Activity and WidgetKit timelines with current state & theme.
    func syncLiveActivityAndWidgets(themeID: String? = nil, forceWidgetReload: Bool = false) {
        let resolvedTheme = themeID
            ?? UserDefaults(suiteName: Config.appGroupIdentifier)?.string(forKey: "selectedThemeID")
            ?? UserDefaults.standard.string(forKey: "selectedThemeID")
            ?? AppThemeID.coolLight.rawValue

        LiveActivityManager.shared.syncLiveActivity(
            snapshot: snapshot,
            themeID: resolvedTheme,
            escapeWaitDuration: effectiveEscapeWait
        )

        let itemsSignature = snapshot.items
            .map { "\($0.id.uuidString):\($0.item.title):\($0.state)" }
            .joined(separator: ",")
        let widgetSignature = "\(snapshot.day.value)|\(snapshot.overallState)|\(snapshot.completedCount)/\(snapshot.totalCount)|\(proofStreak)|\(resolvedTheme)|\(itemsSignature)"
        LiveActivityManager.shared.reloadWidgetsIfNeeded(
            signature: widgetSignature,
            force: forceWidgetReload
        )
    }

    /// Refreshes from disk only when crossing a day boundary or a scheduled state transition
    /// (`startsAt`, `timerEndsAt`, `escapeAvailableAt`, `plainActive.until`, or midnight).
    func refreshIfNeeded(at now: Date = Date()) {
        let currentDay = DayKey(now, calendar: .autoupdatingCurrent)
        if lastRefreshedDay != currentDay {
            refresh()
            return
        }
        if let boundary = nextBoundaryDate, now >= boundary {
            refresh()
        }
    }

    /// True while a live second-by-second countdown is visible or a state transition is imminent.
    func needsPerSecondCountdown(at now: Date = Date()) -> Bool {
        switch snapshot.overallState {
        case .timerRunning, .escapeWaiting:
            return true
        default:
            break
        }
        for item in snapshot.items {
            switch item.state {
            case .timerRunning, .escapeWaiting, .plainActive:
                return true
            default:
                continue
            }
        }
        if let boundary = nextBoundaryDate, boundary.timeIntervalSince(now) <= 65 {
            return true
        }
        return false
    }

    private static func computeNextBoundaryDate(for snapshot: TodoDaySnapshot, now: Date) -> Date? {
        let calendar = Calendar.autoupdatingCurrent
        var earliest: Date?
        func consider(_ date: Date) {
            guard date > now else { return }
            if let current = earliest {
                if date < current { earliest = date }
            } else {
                earliest = date
            }
        }

        switch snapshot.overallState {
        case let .notYetLocked(startsAt):
            consider(startsAt)
        case let .timerRunning(endsAt):
            consider(endsAt)
        case let .escapeWaiting(until):
            consider(until)
        case let .unlocked(until):
            consider(until)
        case .notScheduled, .locked:
            break
        }

        for item in snapshot.items {
            switch item.state {
            case let .upcoming(startsAt):
                consider(startsAt)
            case let .timerRunning(endsAt):
                consider(endsAt)
            case let .escapeWaiting(until):
                consider(until)
            case let .plainActive(until):
                consider(until)
            case .locked, .completed, .plainFinished:
                break
            }
        }

        if let nextMidnight = calendar.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0, second: 0),
            matchingPolicy: .nextTime
        ) {
            consider(nextMidnight)
        }
        return earliest
    }

    // MARK: - Config Mutations

    @discardableResult
    func setLockMode(_ mode: LockMode) -> Bool {
        guard mode != config.mode else { return true }
        do {
            try coordinator.setLockMode(mode)
            guardNotice = nil
            refresh()
            return true
        } catch LockError.notAllowed {
            guardNotice = "ロック発動中はモードを切り替えられません。証明または3分待ち後に変更できます。"
            return false
        } catch {
            lastError = "モードの変更に失敗しました。"
            return false
        }
    }

    @discardableResult
    func updateDailySchedule(startTime: TimeOfDay, unlock: UnlockDuration) -> Bool {
        do {
            try coordinator.updateDailySchedule(startTime: startTime, unlock: unlock)
            guardNotice = nil
            refresh()
            return true
        } catch LockError.notAllowed {
            guardNotice = "ロック発動中は一括開始時刻を変更できません。"
            return false
        } catch {
            lastError = "開始時刻の保存に失敗しました。"
            return false
        }
    }

    @discardableResult
    func addTodo(_ item: TodoItem) -> Bool {
        do {
            try coordinator.addTodo(item)
            guardNotice = nil
            refresh()
            return true
        } catch {
            lastError = "To-Doの追加に失敗しました。"
            return false
        }
    }

    @discardableResult
    func updateTodo(_ item: TodoItem) -> Bool {
        do {
            try coordinator.updateTodo(item)
            guardNotice = nil
            refresh()
            return true
        } catch LockError.notAllowed {
            guardNotice = "ロック発動中は既存のTo-Doを編集できません。新しいTo-Doの追加はいつでも可能です。"
            return false
        } catch {
            lastError = "To-Doの更新に失敗しました。"
            return false
        }
    }

    @discardableResult
    func deleteTodo(id: UUID) -> Bool {
        do {
            try coordinator.deleteTodo(id: id)
            guardNotice = nil
            refresh()
            return true
        } catch LockError.notAllowed {
            guardNotice = "ロック発動中はTo-Doを削除できません。証明または3分待ち後に削除できます。"
            return false
        } catch {
            lastError = "To-Doの削除に失敗しました。"
            return false
        }
    }

    /// Adds three realistic starter To-Dos (morning, evening, night) for immediate onboarding clarity.
    func seedStarterTodos() {
        let allDays = Set(Weekday.allCases)
        let today = todayDayKey
        let starters: [TodoItem] = [
            TodoItem(
                title: "勉強 15分",
                schedule: .recurring(weekdays: allDays),
                startTime: TimeOfDay(hour: 7, minute: 0),
                proof: .photo
            ),
            TodoItem(
                title: "筋トレ 10分",
                schedule: .recurring(weekdays: [.monday, .tuesday, .wednesday, .thursday, .friday]),
                startTime: TimeOfDay(hour: 18, minute: 0),
                proof: .timer(minutes: 10)
            ),
            TodoItem(
                title: "読書 15分",
                schedule: .oneOff(day: today),
                startTime: TimeOfDay(hour: 22, minute: 0),
                proof: .photo
            ),
        ]
        for item in starters {
            _ = addTodo(item)
        }
    }

    /// Consecutive days where all scheduled To-Dos were completed cleanly by proof (zero escapes).
    private static func computeProofStreak(records: [TodoDayRecord], todayDayKey: DayKey) -> Int {
        let calendar = Calendar.autoupdatingCurrent
        let map = Dictionary(records.map { ($0.day.value, $0) }, uniquingKeysWith: { first, _ in first })
        func escapeCount(_ r: TodoDayRecord) -> Int {
            r.dayEscapeCount + r.items.values.reduce(0) { $0 + $1.escapeCount }
        }
        func isClean(_ r: TodoDayRecord?) -> Bool {
            guard let r, r.totalScheduledCount > 0 else { return false }
            return r.completedCount >= r.totalScheduledCount && r.dayEscapedAt == nil && escapeCount(r) == 0
        }

        let todayStart: Date = {
            let parts = todayDayKey.value.split(separator: "-").compactMap { Int($0) }
            if parts.count == 3 {
                var gregorian = Calendar(identifier: .gregorian)
                gregorian.timeZone = calendar.timeZone
                var comps = DateComponents()
                comps.year = parts[0]
                comps.month = parts[1]
                comps.day = parts[2]
                if let d = gregorian.date(from: comps) { return d }
            }
            return calendar.startOfDay(for: Date())
        }()

        let todayKey = DayKey(todayStart, calendar: calendar).value
        if let todayRecord = map[todayKey],
           todayRecord.dayEscapedAt != nil || escapeCount(todayRecord) > 0 {
            return 0
        }
        var offset = isClean(map[todayKey]) ? 0 : 1
        var count = 0
        while let day = calendar.date(byAdding: .day, value: -offset, to: todayStart) {
            let key = DayKey(day, calendar: calendar).value
            guard isClean(map[key]) else { break }
            count += 1
            offset += 1
        }
        return count
    }

    // MARK: - Proof & Escape

    @discardableResult
    func startTimer(todoId: UUID) -> Bool {
        do {
            try coordinator.startTimer(todoId: todoId)
            refresh()
            if let itemSnap = snapshot.items.first(where: { $0.id == todoId }),
               case let .timerRunning(endsAt) = itemSnap.state {
                Notifications.scheduleLocal(
                    id: "timer-\(todoId.uuidString)",
                    title: "「\(itemSnap.item.title)」のタイマーが完了しました",
                    at: endsAt,
                    userInfo: Notifications.proofUserInfo(todoId: todoId)
                )
            }
            return true
        } catch {
            lastError = "タイマーを開始できませんでした。"
            return false
        }
    }

    func submitPhoto(
        todoId: UUID,
        jpeg: Data,
        capturedDay: DayKey,
        expectedTitle: String
    ) async throws -> JudgeVerdict {
        guard let provider = Config.activeAIJudgeProvider else {
            throw JudgeError.badResponse
        }
        let judge: AIJudge
        switch provider {
        case .gemini:
            judge = provider.makeJudge()
        case let .anthropic(apiKey):
            judge = makeJudge(apiKey)
        }
        let verdict = try await coordinator.submitPhoto(
            todoId: todoId,
            jpeg: jpeg,
            judge: judge,
            capturedDay: capturedDay,
            expectedTitle: expectedTitle
        )
        refresh()
        return verdict
    }

    @discardableResult
    func requestEscape(todoId: UUID?) -> Bool {
        do {
            try coordinator.requestEscape(todoId: todoId)
            refresh()
            if case let .escapeWaiting(until) = snapshot.overallState {
                Notifications.scheduleLocal(
                    id: "escape-wait",
                    title: "3分待ちが終了しました。解除を確定できます",
                    at: until,
                    userInfo: [Notifications.UserInfoKey.route: Notifications.RouteValue.home]
                )
            }
            return true
        } catch {
            lastError = "3分待ちを開始できませんでした。"
            return false
        }
    }

    @discardableResult
    func confirmEscape(todoId: UUID?) -> Bool {
        do {
            try coordinator.confirmEscape(todoId: todoId)
            Notifications.cancel(id: "escape-wait")
            refresh()
            return true
        } catch LockError.tooEarly {
            lastError = "まだ3分経過していません。"
            return false
        } catch {
            lastError = "解除を確定できませんでした。"
            return false
        }
    }

    func cancelEscape(todoId: UUID?) {
        do {
            try coordinator.cancelEscape(todoId: todoId)
            Notifications.cancel(id: "escape-wait")
            refresh()
        } catch {
            lastError = "キャンセルに失敗しました。"
        }
    }

    var effectiveEscapeWait: TimeInterval {
        coordinator.effectiveEscapeWait
    }

    func makeUnlockCelebration(todoTitle: String, isPreview: Bool = false) -> UnlockCelebration {
        let outcome = dayOutcome
        let total = max(1, outcome.totalCount)
        let done = min(total, max(1, outcome.achievedCount))
        return UnlockCelebration(
            todoTitle: todoTitle,
            completedCount: done,
            totalCount: total,
            escapedCount: outcome.escapedItemCount,
            streak: proofStreak,
            allClear: outcome.isAllCleanClear,
            isPreview: isPreview
        )
    }

    #if DEBUG
    @discardableResult
    func developerInstantEscapeNow(todoId: UUID?) -> Bool {
        guard developerInstantEscape else { return false }
        do {
            try coordinator.skipEscapeWaitNow(todoId: todoId)
            try coordinator.confirmEscape(todoId: todoId)
            Notifications.cancel(id: "escape-wait")
            refresh()
            return true
        } catch {
            lastError = "即時解除に失敗しました。"
            return false
        }
    }

    func previewUnlockCelebration(allClear: Bool) {
        let total = max(3, snapshot.totalCount)
        let done = allClear ? total : max(1, min(total - 1, snapshot.completedCount + 1))
        let streak = max(proofStreak, allClear ? 5 : 3)
        let title = activeTodoSnapshot?.item.title ?? "勉強 15分"
        Haptics.proofUnlocked(allClear: allClear)
        activeUnlockCelebration = UnlockCelebration(
            todoTitle: title,
            completedCount: done,
            totalCount: total,
            streak: streak,
            allClear: allClear,
            isPreview: true
        )
    }

    func previewLaunchAnimation() {
        activeLaunchAnimation = LaunchAnimationRequest(
            isLocked: isLockActive,
            isAllClear: dayOutcome.isAllCleanClear
        )
    }
    #endif

    func resetPhotoConsent() {
        hasPhotoConsent = false
    }
    // MARK: - Strict Protection Controls

    enum StrictChangeOutcome: Equatable {
        case applied
        case blockedWhileLocked
        case waitStarted(until: Date)
    }

    var strictWeakenReadyAt: Date? {
        guard let requested = strictWeakenRequestedAt else { return nil }
        return requested.addingTimeInterval(StrictProtectionPolicy.alwaysOnWeakenWaitSeconds)
    }

    func requestStrictProtectionChange(to target: StrictProtectionMode, now: Date = Date()) -> StrictChangeOutcome {
        let decision = StrictProtectionPolicy.evaluateChange(
            from: strictProtectionMode,
            to: target,
            isLocked: isLockActive,
            allowInstantOverride: developerEditWhileLocked || developerInstantEscape
        )
        switch decision {
        case .allowedImmediately:
            applyStrictProtectionMode(target)
            return .applied
        case .blockedWhileLocked:
            return .blockedWhileLocked
        case let .requiresWait(seconds):
            strictWeakenRequestedAt = now
            strictWeakenTargetMode = target
            Self.appGroupDefaults?.set(now.timeIntervalSince1970, forKey: StrictProtectionPolicy.weakenRequestDefaultsKey)
            Self.appGroupDefaults?.set(target.rawValue, forKey: StrictProtectionPolicy.weakenTargetDefaultsKey)
            let until = now.addingTimeInterval(seconds)
            Notifications.scheduleLocal(
                id: "strict-weaken-ready",
                title: "常時アンスト防止の変更が確定できます",
                at: until,
                userInfo: [Notifications.UserInfoKey.route: Notifications.RouteValue.home]
            )
            return .waitStarted(until: until)
        }
    }

    @discardableResult
    func confirmStrictProtectionWeaken(now: Date = Date()) -> Bool {
        guard !isLockActive || developerEditWhileLocked else { return false }
        guard let target = strictWeakenTargetMode, let readyAt = strictWeakenReadyAt else { return false }
        guard now >= readyAt || developerInstantEscape else { return false }
        applyStrictProtectionMode(target)
        return true
    }

    func cancelStrictProtectionWeaken() {
        strictWeakenRequestedAt = nil
        strictWeakenTargetMode = nil
        Self.appGroupDefaults?.removeObject(forKey: StrictProtectionPolicy.weakenRequestDefaultsKey)
        Self.appGroupDefaults?.removeObject(forKey: StrictProtectionPolicy.weakenTargetDefaultsKey)
        Notifications.cancel(id: "strict-weaken-ready")
    }

    private func applyStrictProtectionMode(_ mode: StrictProtectionMode) {
        strictProtectionMode = mode
        Self.appGroupDefaults?.set(mode.rawValue, forKey: StrictProtectionPolicy.appGroupDefaultsKey)
        cancelStrictProtectionWeaken()
        syncStrictProtection()
    }

    func syncStrictProtection() {
        guard Config.isPart2ScreenTimeEnabled else { return }
        let shieldActive = isLockActive && !blockedSelectionSummary.isEmpty
        ScreenTimeBlocker.syncStrictProtection(isShieldActive: shieldActive)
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
