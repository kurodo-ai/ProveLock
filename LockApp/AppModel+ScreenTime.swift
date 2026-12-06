import Combine
import Foundation
import LockCore
#if canImport(FamilyControls) && !targetEnvironment(simulator)
import FamilyControls
#endif

extension AppModel {
    // MARK: - Screen Time Authorization & Quick Focus

    var isScreenTimeSetupIncomplete: Bool {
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

    func startObservingScreenTimeAuthorization() {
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
        guard let plan = QuickFocusBuilder.make(minutes: minutes, now: now, calendar: cal) else {
            guardNotice = "23:55以降は今日分のクイックロックを作成できません。"
            return false
        }

        if config.mode == .allDaily {
            if (try? coordinator.todayRecord())?.dayEscapedAt != nil {
                guardNotice = "今日は一括クリアを非常解除済みのため即ロックできません。明日または時間帯別モードで利用できます。"
                return false
            }
        }

        let ok = addTodo(plan.item)
        if ok {
            if plan.actualMinutes < minutes {
                guardNotice = "日付をまたがないため 23:59 まで（\(plan.actualMinutes)分）ロックを開始しました。"
            }
            if let endDate = cal.date(bySettingHour: plan.endTime.hour, minute: plan.endTime.minute, second: 0, of: now),
               endDate > now {
                Notifications.scheduleLocal(
                    id: "quick-block-\(plan.item.id.uuidString)",
                    title: "「\(plan.item.title)」が終わりました",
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
        let shieldActive = isLockActive && !blockedSelectionSummary.isEmpty
        SharedShieldApplier.syncStrictProtection(isShieldActive: shieldActive)
    }

}
