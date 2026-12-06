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
    let coordinator: TodoCoordinator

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
    var screenTimeAuthState: ScreenTimeAuthorizationState = .notDetermined
    var blockedSelectionSummary: ScreenTimeSelectionSummary = .empty

    // Cached derived values recomputed only in `refresh()` when underlying data changes.
    private(set) var proofStreak: Int = 0
    private(set) var todoTitleMap: [UUID: String] = [:]
    private(set) var recurringItems: [TodoItem] = []
    private(set) var oneOffItems: [TodoItem] = []
    @ObservationIgnored private var nextBoundaryDate: Date?
    @ObservationIgnored private var lastRefreshedDay: DayKey?
    @ObservationIgnored var authStatusCancellable: AnyCancellable?
    @ObservationIgnored var authHydrationTask: Task<Void, Never>?
    @ObservationIgnored var hasVerifiedAuthStatus: Bool = false
    static let lastKnownScreenTimeApprovedKey = "lockapp.lastKnownScreenTimeApproved.v1"

    var lastError: String?
    var guardNotice: String?

    var selectedTab: AppTab = .today
    var expandLockModeOnRulesAppear: Bool = false
    var pendingRoute: AppRoute?
    var activeUnlockCelebration: UnlockCelebration?
    var pendingUnlockCelebration: UnlockCelebration?
    var activeLaunchAnimation: LaunchAnimationRequest?

    var hasPhotoConsent: Bool {
        didSet { UserDefaults.standard.set(hasPhotoConsent, forKey: Self.photoConsentKey) }
    }
    private static let photoConsentKey = "lockapp.hasPhotoConsent.v1"

    var hasCompletedOnboarding: Bool {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: Self.onboardingCompletedKey) }
    }
    private static let onboardingCompletedKey = "lockapp.hasCompletedOnboarding.v1"
    static let onboardingProfileKey = "lockapp.onboardingProfile.v1"
    private static let peakSuggestionDismissedKey = "lockapp.dismissedPeakSuggestion.v1"

    var isShowingOnboarding: Bool = false
    var onboardingProfile: OnboardingProfile?
    var isPeakSuggestionDismissed: Bool {
        didSet {
            UserDefaults.standard.set(isPeakSuggestionDismissed, forKey: Self.peakSuggestionDismissedKey)
        }
    }

    var soundEffectsEnabled: Bool {
        didSet { LockSoundEngine.shared.isEnabled = soundEffectsEnabled }
    }

    // MARK: - Strict Protection (Uninstall & Clock Tamper Guard)

    var strictProtectionMode: StrictProtectionMode = .off
    var strictWeakenRequestedAt: Date?
    var strictWeakenTargetMode: StrictProtectionMode?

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

    var photoJudgeQuota: PhotoJudgeQuota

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
    var developerUnlockPro: Bool {
        didSet {
            UserDefaults.standard.set(developerUnlockPro, forKey: Self.devUnlockProKey)
        }
    }
    private static let devUnlockProKey = "lockapp.debug.unlockPro.v1"
    /// Single entitlement boundary for Pro themes & alternate icons (ready to wire to StoreKit 2).
    var isProUnlocked: Bool { developerUnlockPro }
    #else
    var developerEditWhileLocked: Bool { false }
    var developerInstantEscape: Bool { false }
    /// Single entitlement boundary for Pro themes & alternate icons (ready to wire to StoreKit 2).
    var isProUnlocked: Bool { false }
    #endif

    init(coordinator: TodoCoordinator) {
        self.coordinator = coordinator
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
        self.developerUnlockPro = UserDefaults.standard.bool(forKey: Self.devUnlockProKey)
        coordinator.setAllowConfigEditWhileLocked(allowEdit)
        coordinator.setEscapeWaitOverride(instantEscape ? 0 : nil)
        #endif
        refresh()
        startObservingScreenTimeAuthorization()
    }

    private static let cachedStorageDirectory: URL = {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let localDir = support.appendingPathComponent("LockApp", isDirectory: true)

        if let groupRoot = fm.containerURL(forSecurityApplicationGroupIdentifier: AppGroupConfig.identifier) {
            let groupDir = groupRoot.appendingPathComponent("LockApp", isDirectory: true)
            _ = try? SharedStorageMigrator.migrateIfNeeded(from: localDir, to: groupDir)
            return groupDir
        }
        return localDir
    }()

    /// Resolves and caches the shared App Group directory (migrating legacy sandbox files once).
    static func resolvedStorageDirectory() -> URL {
        cachedStorageDirectory
    }

    static func live() -> AppModel {
        let dir = resolvedStorageDirectory()
        let store = FileRecordStore(directory: dir)
        let blocker: Blocker = ScreenTimeBlocker(store: store)
        let coordinator = TodoCoordinator(store: store, blocker: blocker)
        let model = AppModel(coordinator: coordinator)
        Notifications.installRouteHandler { [weak model] userInfo in
            model?.handleNotificationUserInfo(userInfo)
        }
        return model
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
                return "達成 \(achievedCount)件 · リタイア \(escapedItemCount)件"
            } else if escapedItemCount > 0 {
                return "達成 \(achievedCount)件 · リタイア \(escapedItemCount)件 · 残り \(unresolvedCount)件"
            } else {
                return "今日 \(achievedCount) / \(totalCount) 達成"
            }
        }

        var compactCounterText: String {
            if escapedItemCount > 0 {
                return "\(achievedCount) / \(totalCount) 達成 · リタイア \(escapedItemCount)"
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
            let newStreak = try coordinator.currentProofStreak()

            let configChanged = config != newConfig
            let previousSnapshot = snapshot

            if configChanged {
                config = newConfig
            }
            if snapshot != newSnapshot {
                snapshot = newSnapshot
            }
            if previousSnapshot.day == newSnapshot.day,
               activeUnlockCelebration == nil,
               pendingUnlockCelebration == nil {
                let prevRunningIds = Set(previousSnapshot.items.compactMap { item -> UUID? in
                    if case .timerRunning = item.state { return item.id }
                    return nil
                })
                if let finished = newSnapshot.items.first(where: { item in
                    guard prevRunningIds.contains(item.id) else { return false }
                    if case .completed(_, .timer) = item.state { return true }
                    return false
                }) {
                    let achieved = newSnapshot.achievedCount
                    let escaped = newSnapshot.items.filter {
                        if case .completed(_, .escape) = $0.state { return true }
                        return false
                    }.count
                    let allClear = newSnapshot.totalCount > 0 && achieved >= newSnapshot.totalCount && escaped == 0
                    let celebration = UnlockCelebration(
                        todoTitle: finished.item.title,
                        completedCount: achieved,
                        totalCount: newSnapshot.totalCount,
                        streak: newStreak,
                        allClear: allClear,
                        isPreview: false
                    )
                    if selectedTab == .today {
                        Haptics.proofUnlocked(allClear: allClear)
                        activeUnlockCelebration = celebration
                    } else {
                        pendingUnlockCelebration = celebration
                    }
                }
            }
            if proofStreak != newStreak {
                proofStreak = newStreak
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

            lastRefreshedDay = currentDay
            nextBoundaryDate = Self.computeNextBoundaryDate(for: newSnapshot, now: now)
            refreshScreenTimeStatus()
            syncLiveActivityAndWidgets()
            syncPreLockReminders()
            syncStrictProtection()
        } catch {
            lastError = "データの読み込みに失敗しました。"
            refreshScreenTimeStatus()
        }
    }

    /// Loads full day-by-day history on demand (only called by `HistoryView`).
    func reloadHistory() {
        do {
            let newRecords = try coordinator.history()
            if records != newRecords {
                records = newRecords
            }
        } catch {
            lastError = "履歴の読み込みに失敗しました。"
        }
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
        expectedTitle: String,
        isPreprocessed: Bool = false
    ) async throws -> JudgeVerdict {
        guard let provider = Config.activeAIJudgeProvider else {
            throw JudgeError.badResponse
        }
        let verdict = try await coordinator.submitPhoto(
            todoId: todoId,
            jpeg: jpeg,
            judge: provider.makeJudge(),
            capturedDay: capturedDay,
            expectedTitle: expectedTitle,
            isPreprocessed: isPreprocessed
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
}
