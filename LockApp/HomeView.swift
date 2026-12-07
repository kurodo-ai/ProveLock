import Combine
import LockCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var photoTarget: TodoItem?
    @State private var timerTarget: TodoItem?
    @State private var escapeTarget: EscapeTarget?
    @State private var editorMode: RuleEditorView.Mode?
    @State private var showingAppSelection = false
    @State private var showingStarterConfirmation = false
    @State private var pendingQuickLockMinutes: Int?
    @State private var shouldStartPendingQuickLock = false
    @State private var selectedHeroTodoId: UUID?
    @State private var now = Date()

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    struct EscapeTarget: Identifiable {
        let id = UUID()
        let todoId: UUID?
        let title: String
    }

    private var ink: Color { theme.lockInk }
    private var secondaryInk: Color { theme.lockSecondaryText }
    private var mutedInk: Color { theme.lockMutedText }
    private var border: Color { theme.lockSurfaceBorder }

    private var compactModeLabel: String {
        switch model.config.mode {
        case .allDaily:
            return "全部クリア \(Fmt.paddedTime(model.config.dailyStartTime))〜"
        case .perTodo:
            return "時間帯別"
        }
    }

    private var selectableLockedItems: [TodoItemSnapshot] {
        model.snapshot.items.filter { item in
            switch item.state {
            case .locked, .timerRunning, .escapeWaiting, .plainActive:
                return true
            default:
                return false
            }
        }
    }

    private var resolvedActiveTodoSnapshot: TodoItemSnapshot? {
        if let selectedID = selectedHeroTodoId,
           let match = selectableLockedItems.first(where: { $0.id == selectedID }) {
            return match
        }
        return model.activeTodoSnapshot ?? selectableLockedItems.first
    }

    private func consumePendingRouteIfNeeded() {
        guard let route = model.pendingRoute else { return }
        model.pendingRoute = nil
        model.refresh()

        switch route {
        case .openHome:
            break
        case let .openProof(todoId):
            let target: TodoItemSnapshot?
            if let todoId {
                target = model.snapshot.items.first(where: { $0.id == todoId && $0.progress.completedAt == nil })
                    ?? model.activeTodoSnapshot
            } else {
                target = model.activeTodoSnapshot
            }
            guard let target, target.progress.completedAt == nil else { return }
            switch target.item.proof {
            case .photo:
                photoTarget = target.item
            case .timer:
                timerTarget = target.item
            case .plain:
                break
            }
        case let .openEscape(todoId):
            if model.config.mode == .allDaily, case .escapeWaiting = model.snapshot.overallState {
                escapeTarget = EscapeTarget(todoId: nil, title: "今日のすべてのTo-Do")
            } else if let todoId,
                      let item = model.snapshot.items.first(where: {
                          if $0.id == todoId, case .escapeWaiting = $0.state { return true }
                          return false
                      }) {
                escapeTarget = EscapeTarget(todoId: item.id, title: item.item.title)
            } else if let escItem = model.snapshot.items.first(where: {
                if case .escapeWaiting = $0.state { return true }
                return false
            }) {
                escapeTarget = EscapeTarget(todoId: escItem.id, title: escItem.item.title)
            } else if case .escapeWaiting = model.snapshot.overallState {
                escapeTarget = EscapeTarget(todoId: nil, title: "今日のすべてのTo-Do")
            }
        case let .startQuickLock(minutes):
            guard !model.isLockActive else { return }
            requestQuickLock(minutes: minutes)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Show at most one top advisory banner at a time (highest severity first)
                    // so the hero stage and Today's To-Do list stay above the fold on compact iPhones.
                    if let error = model.lastError {
                        noticeCard(error, icon: "exclamationmark.triangle.fill", tint: theme.danger) {
                            model.lastError = nil
                        }
                    } else if let notice = model.guardNotice {
                        noticeCard(notice, icon: "lock.fill", tint: theme.warning) {
                            model.guardNotice = nil
                        }
                    } else if model.isScreenTimeSetupIncomplete {
                        screenTimeSetupBanner
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    statusHeroCard

                    if !model.isLockActive && !model.config.items.isEmpty && !model.availableQuickLockPresets(now: now).isEmpty {
                        quickLockCard
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    if model.shouldShowPeakSuggestionCard
                        && model.lastError == nil
                        && model.guardNotice == nil
                        && !model.isScreenTimeSetupIncomplete {
                        peakHourSuggestionCard
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    if !model.snapshot.items.isEmpty {
                        todayTodoListCard
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(
                LockAtmosphereBackground(mode: homeAtmosphereMode)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: homeAtmosphereMode)
            )
            .navigationTitle("今日")
            .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .large)
            .toolbar {
                if model.proofStreak > 0 {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            Haptics.selection()
                            model.selectedTab = .history
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "flame.fill")
                                    .accessibilityHidden(true)
                                Text("\(model.proofStreak)日連続")
                                    .monospacedDigit()
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(theme.accentText)
                        }
                        .accessibilityLabel("\(model.proofStreak)日連続達成。記録タブを開く")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.selection()
                        editorMode = .createRecurring
                    } label: {
                        Label("予定を追加", systemImage: "plus")
                    }
                }
            }
            .onReceive(ticker) { tick in
                guard model.activeLaunchAnimation == nil,
                      model.selectedTab == .today,
                      photoTarget == nil,
                      timerTarget == nil,
                      escapeTarget == nil,
                      editorMode == nil,
                      !showingAppSelection else { return }
                model.refreshIfNeeded(at: tick)
                if model.needsPerSecondCountdown(at: tick)
                    || Int(tick.timeIntervalSinceReferenceDate / 60) != Int(now.timeIntervalSinceReferenceDate / 60) {
                    now = tick
                }
            }
            .onChange(of: model.isLockActive) { wasLocked, isNowLocked in
                if !wasLocked && isNowLocked {
                    Haptics.lockSlammed()
                }
            }
            .onAppear {
                now = Date()
                model.refreshIfNeeded(at: now)
                model.refreshScreenTimeStatus()
                consumePendingRouteIfNeeded()
            }
            .onChange(of: model.pendingRoute) { _, _ in
                consumePendingRouteIfNeeded()
            }
            .sheet(item: $photoTarget, onDismiss: { model.refresh() }) { item in
                PhotoProofView(todo: item)
            }
            .sheet(item: $timerTarget, onDismiss: { model.refresh() }) { item in
                TimerProofView(todo: item)
            }
            .sheet(item: $escapeTarget, onDismiss: { model.refresh() }) { target in
                EscapeView(todoId: target.todoId, targetTitle: target.title)
            }
            .sheet(item: $editorMode, onDismiss: { model.refresh() }) { mode in
                RuleEditorView(mode: mode)
            }
            .alert("定番3件を登録しますか？", isPresented: $showingStarterConfirmation) {
                Button("登録して始める") {
                    Haptics.selection()
                    model.seedStarterTodos()
                }
                Button("キャンセル", role: .cancel) {}
            } message: {
                let cal = Calendar.autoupdatingCurrent
                let curMinutes = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
                let willLockImmediately = curMinutes >= 7 * 60
                Text(
                    willLockImmediately
                        ? "「07:00 勉強（写真AI）」「18:00 筋トレ 10分（タイマー）」「22:00 読書（写真AI）」を追加します。\n開始時刻を過ぎている予定があるため、登録するとすぐロックがかかります。"
                        : "「07:00 勉強（写真AI）」「18:00 筋トレ 10分（タイマー）」「22:00 読書（写真AI）」を追加します。開始時刻になると自動でロックがかかります。"
                )
            }
            .sheet(isPresented: $showingAppSelection, onDismiss: {
                model.refresh()
                let confirmed = shouldStartPendingQuickLock
                shouldStartPendingQuickLock = false
                if let minutes = pendingQuickLockMinutes {
                    pendingQuickLockMinutes = nil
                    if confirmed && !model.isScreenTimeSetupIncomplete && !model.isLockActive {
                        LockSoundEngine.shared.play(.pinClick)
                        withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.84)) {
                            _ = model.startQuickBlock(minutes: minutes)
                        }
                    }
                }
            }) {
                NavigationStack {
                    AppSelectionView(
                        showsCloseButton: true,
                        pendingLockMinutes: pendingQuickLockMinutes,
                        onConfirmPendingLock: {
                            shouldStartPendingQuickLock = true
                        }
                    )
                }
            }
        }
    }

    private var homeAtmosphereMode: AtmosphereMode {
        switch model.snapshot.overallState {
        case .locked, .timerRunning:
            return .locked
        case .escapeWaiting:
            return .escapeWaiting
        case .unlocked:
            return model.dayOutcome.isAllCleanClear ? .allClear : .standard
        case .notYetLocked, .notScheduled:
            return .standard
        }
    }

    // MARK: - Status Hero Card

    @ViewBuilder
    private var statusHeroCard: some View {
        // Open borderless hero stage directly on the atmospheric backdrop so the padlock
        // and primary action breathe without being trapped inside another card box.
        Group {
            switch model.snapshot.overallState {
            case .locked:
                activeLockContent(isTimer: false, isEscape: false, until: nil)
            case let .timerRunning(endsAt):
                activeLockContent(isTimer: true, isEscape: false, until: endsAt)
            case let .escapeWaiting(until):
                activeLockContent(isTimer: false, isEscape: true, until: until)
            case let .unlocked(until):
                unlockedContent(until: until)
            case let .notYetLocked(startsAt):
                notYetLockedContent(startsAt: startsAt)
            case .notScheduled:
                emptyOrRestContent
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func heroStageHeader(
        pillTitle: String,
        tint: Color,
        metaText: String?
    ) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                HeroStatusBadge(title: pillTitle, tint: tint)
                if let metaText {
                    Text(metaText)
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(secondaryInk)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .center, spacing: 8) {
                HeroStatusBadge(title: pillTitle, tint: tint)
                Spacer(minLength: 8)
                if let metaText {
                    Text(metaText)
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(secondaryInk)
                }
            }
        }
    }

    private func activeLockContent(isTimer: Bool, isEscape: Bool, until: Date?) -> some View {
        let lockedItems = selectableLockedItems
        let active = resolvedActiveTodoSnapshot
        let activeTimerEndsAt: Date? = {
            if let active, case let .timerRunning(endsAt) = active.state { return endsAt }
            return nil
        }()
        let activeIsTimer = activeTimerEndsAt != nil
        let activeEscapeUntil: Date? = {
            if let active, case let .escapeWaiting(escUntil) = active.state { return escUntil }
            return isEscape ? until : nil
        }()
        let activeIsEscape = activeEscapeUntil != nil
        let activeUntil = activeEscapeUntil ?? activeTimerEndsAt

        let pillTitle = activeIsEscape ? "3分待ち中" : (activeIsTimer ? "タイマー計測中" : "ロック中")
        let badgeTint = activeIsEscape ? theme.warning : (activeIsTimer ? theme.accentText : theme.danger)
        let startMeta: String? = active.map { snap in
            if case let .plain(until) = snap.item.proof {
                return "\(Fmt.paddedTime(snap.item.startTime))〜\(Fmt.paddedTime(until))"
            }
            let start = model.config.mode == .allDaily ? model.config.dailyStartTime : snap.item.startTime
            return "\(Fmt.paddedTime(start))からロック中"
        }

        let isA11y = dynamicTypeSize.isAccessibilitySize

        let liveDial: (label: String, valueText: String, progress: Double, tint: Color)? = {
            if activeIsTimer, let endsAt = activeTimerEndsAt, let active, case let .timer(minutes) = active.item.proof {
                let total = max(1.0, Double(minutes) * 60.0)
                let rem = min(total, max(0, endsAt.timeIntervalSince(now)))
                return (
                    label: "残り時間",
                    valueText: Fmt.countdown(rem),
                    progress: min(1, max(0, 1.0 - rem / total)),
                    tint: theme.accent
                )
            }
            if activeIsEscape, let endsAt = activeEscapeUntil {
                let rem = max(0, endsAt.timeIntervalSince(now))
                let totalWait = max(1.0, model.effectiveEscapeWait)
                return (
                    label: "解除可能まで",
                    valueText: rem <= 0 ? "解除できます" : Fmt.countdown(rem),
                    progress: rem <= 0 ? 1.0 : min(1, max(0, 1.0 - rem / totalWait)),
                    tint: theme.warning
                )
            }
            if let active, case let .plainActive(finishDate) = active.state, case let .plain(endTime) = active.item.proof {
                let cal = Calendar.autoupdatingCurrent
                let startDate = cal.date(
                    bySettingHour: active.item.startTime.hour,
                    minute: active.item.startTime.minute,
                    second: 0,
                    of: finishDate
                ) ?? finishDate.addingTimeInterval(-1800)
                let total = max(1.0, finishDate.timeIntervalSince(startDate))
                let rem = min(total, max(0, finishDate.timeIntervalSince(now)))
                return (
                    label: "\(Fmt.paddedTime(endTime)) に自動解除",
                    valueText: Fmt.countdown(rem),
                    progress: min(1, max(0, 1.0 - rem / total)),
                    tint: theme.accent
                )
            }
            return nil
        }()

        return VStack(spacing: isA11y ? 10 : 16) {
            if isA11y {
                HStack(alignment: .center, spacing: 10) {
                    PadlockMascotView(
                        expression: model.mascotExpression,
                        size: 40,
                        isDecorative: false,
                        interactive: true
                    )
                    .frame(width: 40, height: 40)

                    HeroStatusBadge(title: pillTitle, tint: badgeTint)
                    Spacer(minLength: 4)
                }
            } else {
                heroStageHeader(
                    pillTitle: pillTitle,
                    tint: badgeTint,
                    metaText: startMeta
                )

                // Centerpiece brass padlock — crisp precision ring during countdown, uncluttered stage while locked
                if let dial = liveDial {
                    VStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .stroke(theme.lockRingTrack, lineWidth: 5)
                            Circle()
                                .trim(from: 0, to: dial.progress)
                                .stroke(dial.tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: dial.progress)

                            PadlockMascotView(
                                expression: model.mascotExpression,
                                size: 106,
                                isDecorative: false,
                                interactive: true
                            )
                            .frame(width: 106, height: 106)
                        }
                        .frame(width: 160, height: 160)

                        VStack(spacing: 2) {
                            Text(dial.valueText)
                                .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(ink)
                                .contentTransition(.numericText(countsDown: true))
                            Text(dial.label)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(secondaryInk)
                        }
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        theme.mascotGold.opacity(0.12),
                                        .clear
                                    ],
                                    center: .center,
                                    startRadius: 8,
                                    endRadius: 76
                                )
                            )
                            .frame(width: 156, height: 156)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)

                        PadlockMascotView(
                            expression: model.mascotExpression,
                            size: 124,
                            isDecorative: false,
                            interactive: true
                        )
                        .frame(width: 124, height: 124)
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            if let active {
                VStack(spacing: 5) {
                    Text(active.item.title)
                        .font(isA11y ? .title3.weight(.bold) : .system(size: 28, weight: .bold))
                        .tracking(isA11y ? 0 : -0.3)
                        .foregroundStyle(ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(isA11y ? 2 : nil)
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: !isA11y)
                        .accessibilityLabel(active.item.title)

                    let sub: String = {
                        if model.config.mode == .allDaily {
                            return lockedItems.count > 1
                                ? "\(Fmt.proof(active.item.proof)) · 好きな順で解除"
                                : Fmt.proof(active.item.proof)
                        }
                        return "\(Fmt.schedule(active.item.schedule, today: model.todayDayKey)) · \(Fmt.proof(active.item.proof))"
                    }()
                    Text(sub)
                        .font(.footnote)
                        .foregroundStyle(secondaryInk)
                        .multilineTextAlignment(.center)
                        .lineLimit(isA11y ? 1 : nil)
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: !isA11y)

                    if lockedItems.count > 1 && !activeIsEscape {
                        heroTaskSwitcher(items: lockedItems, selectedId: active.id)
                            .padding(.top, 8)
                    }
                }
                .frame(maxWidth: .infinity)
            }

            if isA11y, let active {
                primaryHeroActionButton(for: active, isTimer: activeIsTimer, isEscape: activeIsEscape, until: activeUntil)
            }

            let isStandalonePlainBlock: Bool = {
                guard let active, case .plain = active.item.proof else { return false }
                return model.dayOutcome.totalCount <= 1
            }()
            if model.dayOutcome.totalCount > 0 && !isStandalonePlainBlock {
                DailyLockGauge(
                    completedCount: model.dayOutcome.achievedCount,
                    totalCount: model.dayOutcome.totalCount,
                    escapedCount: model.dayOutcome.escapedItemCount,
                    usedDayEscape: model.dayOutcome.usedDayEscape
                )
            }

            // Accessibility-size compact linear readout when the 152pt dial collapses
            if isA11y, let dial = liveDial {
                progressBlock(
                    label: dial.label,
                    valueText: dial.valueText,
                    progress: dial.progress,
                    tint: dial.tint
                )
            }

            if let active {
                let hasRunningTimer = model.config.mode == .allDaily ? isTimer : activeIsTimer
                VStack(spacing: 6) {
                    if !isA11y {
                        primaryHeroActionButton(for: active, isTimer: activeIsTimer, isEscape: activeIsEscape, until: activeUntil)
                    }

                    // Always keep honest 3-minute escape hatch reachable — even while a timer is running
                    if !activeIsEscape {
                        Button {
                            Haptics.escapeStarted()
                            let targetId = model.config.mode == .allDaily ? nil : active.id
                            let title = model.config.mode == .allDaily ? "今日のすべてのTo-Do" : active.item.title
                            escapeTarget = EscapeTarget(todoId: targetId, title: title)
                        } label: {
                            Text(hasRunningTimer ? "タイマーを中断してリタイア（3分待ち）" : "リタイアする（3分待ち）")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(mutedInk)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func heroTaskSwitcher(items: [TodoItemSnapshot], selectedId: UUID) -> some View {
        let row = HStack(spacing: 8) {
            ForEach(items) { itemSnap in
                heroTaskChip(for: itemSnap, isSelected: itemSnap.id == selectedId)
            }
        }
        .padding(.vertical, 2)

        ViewThatFits(in: .horizontal) {
            row
            ScrollView(.horizontal, showsIndicators: false) {
                row
                    .padding(.horizontal, 2)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("解除する予定を選択")
    }

    private func heroTaskChip(for itemSnap: TodoItemSnapshot, isSelected: Bool) -> some View {
        let isRunningTimer: Bool = {
            if case .timerRunning = itemSnap.state { return true }
            return false
        }()
        let iconName: String = {
            switch itemSnap.item.proof {
            case .photo: return "camera.fill"
            case .timer: return "timer"
            case .plain: return "clock"
            }
        }()

        return Button {
            guard selectedHeroTodoId != itemSnap.id else { return }
            Haptics.selection()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                selectedHeroTodoId = itemSnap.id
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: iconName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isSelected || isRunningTimer ? theme.accentText : secondaryInk)
                    .accessibilityHidden(true)
                Text(itemSnap.item.title)
                    .font(.caption.weight(isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? theme.accentText : secondaryInk)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 36)
            .background(
                isSelected ? theme.accentSoft : theme.lockSurfaceOpaque,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isSelected ? theme.accent : border,
                        lineWidth: isSelected ? 1.5 : theme.cardBorderWidth
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(AppTactileButtonStyle(scale: 0.96))
        .accessibilityLabel("\(itemSnap.item.title)、\(Fmt.proof(itemSnap.item.proof))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func progressBlock(label: String, valueText: String, progress: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(secondaryInk)
                    Text(valueText)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(ink)
                }
            } else {
                HStack {
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(secondaryInk)
                    Spacer()
                    Text(valueText)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(ink)
                }
            }
            ProgressView(value: progress)
                .tint(tint)
        }
    }

    @ViewBuilder
    private func primaryHeroActionButton(
        for active: TodoItemSnapshot,
        isTimer: Bool,
        isEscape: Bool,
        until: Date?
    ) -> some View {
        if isEscape, let endsAt = until {
            let ready = endsAt <= now
            Button {
                Haptics.selection()
                let targetId = model.config.mode == .allDaily ? nil : active.id
                let title = model.config.mode == .allDaily ? "今日のすべてのTo-Do" : active.item.title
                escapeTarget = EscapeTarget(todoId: targetId, title: title)
            } label: {
                WideLabel(
                    title: ready ? "解除を確定する" : "3分待ち画面を開く",
                    systemImage: "clock.badge.checkmark"
                )
            }
            .buttonStyle(AppPrimaryButtonStyle())
        } else {
            primaryProofButton(for: active, isTimerRunning: isTimer)
        }
    }

    @ViewBuilder
    private func primaryProofButton(for snap: TodoItemSnapshot, isTimerRunning: Bool) -> some View {
        switch snap.item.proof {
        case .photo:
            Button {
                Haptics.selection()
                photoTarget = snap.item
            } label: {
                WideLabel(title: "写真で証明する", systemImage: "camera.fill")
            }
            .buttonStyle(AppPrimaryButtonStyle())

        case .timer:
            Button {
                Haptics.selection()
                timerTarget = snap.item
            } label: {
                WideLabel(title: isTimerRunning ? "タイマー画面を開く" : "タイマーで証明する", systemImage: "timer")
            }
            .buttonStyle(AppPrimaryButtonStyle())

        case let .plain(until):
            HStack(spacing: 6) {
                Image(systemName: "clock")
                Text("\(Fmt.time(until)) になると自動で解除されます")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.footnote)
            .foregroundStyle(secondaryInk)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 2)
        }
    }

    private var hasUpcomingProvableItem: Bool {
        model.snapshot.items.contains { snap in
            guard snap.progress.completedAt == nil else { return false }
            switch snap.item.proof {
            case .photo, .timer: return true
            case .plain: return false
            }
        }
    }

    private var runningEarlyTimerSnapshot: TodoItemSnapshot? {
        model.snapshot.items.first { snap in
            if case .timerRunning = snap.state { return true }
            return false
        }
    }

    @ViewBuilder
    private func earlyTimerBanner(_ timerSnap: TodoItemSnapshot) -> some View {
        if case let .timerRunning(endsAt) = timerSnap.state {
            let maxDuration: TimeInterval = {
                if case let .timer(minutes) = timerSnap.item.proof {
                    return Double(minutes) * 60.0
                }
                return 3600
            }()
            let rem = min(maxDuration, max(0, endsAt.timeIntervalSince(now)))
            Button {
                Haptics.selection()
                timerTarget = timerSnap.item
            } label: {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: "timer")
                                    .foregroundStyle(theme.accentText)
                                Text("計測に戻る")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(ink)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(mutedInk)
                            }
                            Text(timerSnap.item.title)
                                .font(.footnote)
                                .foregroundStyle(secondaryInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Text("残り \(Fmt.countdown(rem))")
                                .font(.headline.weight(.bold).monospacedDigit())
                                .foregroundStyle(theme.accentText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: "timer")
                                .foregroundStyle(theme.accentText)
                            Text("前倒し計測中 · \(timerSnap.item.title)")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(ink)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(Fmt.countdown(rem))
                                .font(.footnote.weight(.bold).monospacedDigit())
                                .foregroundStyle(theme.accentText)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(mutedInk)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(theme.accentSoft.opacity(0.65))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(theme.accent.opacity(0.28), lineWidth: 1)
                        )
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func unlockedContent(until: Date) -> some View {
        let outcome = model.dayOutcome
        let usedDayEscape = outcome.usedDayEscape
        let escapedCount = outcome.escapedItemCount
        let achievedCount = outcome.achievedCount
        let allFinished = outcome.allResolved
        let isAllCleanClear = outcome.isAllCleanClear

        let pillTitle: String
        let badgeTint: Color
        let headline: String
        let subline: String

        if isAllCleanClear {
            pillTitle = "ALL CLEAR"
            badgeTint = theme.accentText
            headline = model.onboardingUserName.map { "\($0)さん、今日は全クリア" } ?? "今日の予定を全クリア"
            subline = "ロック解除済み。自由にアプリを使えます。"
        } else if usedDayEscape {
            pillTitle = "リタイアで解除"
            badgeTint = theme.warning
            headline = "リタイアで解除中"
            subline = "\(Fmt.time(until)) まで解除中です。次の予定からまた再開できます。"
        } else if allFinished && escapedCount > 0 {
            pillTitle = "リタイアで解除"
            badgeTint = theme.warning
            headline = achievedCount == 0
                ? "リタイアで解除中"
                : "達成 \(achievedCount)件 · リタイア \(escapedCount)件"
            subline = achievedCount == 0
                ? "ロックを解除しました。下の「今すぐ集中ロック」や新しい予定からいつでも再開できます。"
                : "ロックを解除しました。必要なら下の「今すぐ集中ロック」から再開できます。"
        } else {
            pillTitle = "解除中"
            badgeTint = theme.accentText
            headline = "次は \(Fmt.time(until)) にロック"
            subline = hasUpcomingProvableItem
                ? "\(Fmt.roughRemaining(until.timeIntervalSince(now))) · 開始前でも先にクリアOK"
                : "\(Fmt.roughRemaining(until.timeIntervalSince(now))) · 時間になると自動でロック"
        }

        return VStack(spacing: 14) {
            heroStageHeader(
                pillTitle: pillTitle,
                tint: badgeTint,
                metaText: Fmt.day(now)
            )

            ZStack {
                if isAllCleanClear && !dynamicTypeSize.isAccessibilitySize {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    theme.accent.opacity(0.14),
                                    theme.accent.opacity(0.03),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 12,
                                endRadius: 80
                            )
                        )
                        .frame(width: 160, height: 160)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                PadlockMascotView(
                    expression: model.mascotExpression,
                    size: 122,
                    isDecorative: false,
                    interactive: true
                )
                .frame(width: dynamicTypeSize.isAccessibilitySize ? 88 : 122, height: dynamicTypeSize.isAccessibilitySize ? 88 : 122)
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: 4) {
                Text(headline)
                    .font((dynamicTypeSize.isAccessibilitySize ? Font.title3 : Font.title2).weight(.bold))
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subline)
                    .font(.footnote)
                    .foregroundStyle(secondaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)

            if !allFinished && !usedDayEscape, let earlyTimer = runningEarlyTimerSnapshot {
                earlyTimerBanner(earlyTimer)
            }

            if outcome.totalCount > 0 {
                DailyLockGauge(
                    completedCount: outcome.achievedCount,
                    totalCount: outcome.totalCount,
                    escapedCount: outcome.escapedItemCount,
                    usedDayEscape: outcome.usedDayEscape
                )
            }
        }
    }

    private func notYetLockedContent(startsAt: Date) -> some View {
        let rem = max(0, startsAt.timeIntervalSince(now))
        let waitSubline = hasUpcomingProvableItem
            ? "\(Fmt.roughRemaining(rem)) · 開始前でも先にクリアOK"
            : "\(Fmt.roughRemaining(rem)) · 時間になると自動でロック"
        return VStack(spacing: 14) {
            heroStageHeader(
                pillTitle: "待機中",
                tint: theme.accentText,
                metaText: Fmt.day(now)
            )

            PadlockMascotView(
                expression: model.mascotExpression,
                size: 108,
                isDecorative: false,
                interactive: true
            )
            .frame(width: dynamicTypeSize.isAccessibilitySize ? 84 : 108, height: dynamicTypeSize.isAccessibilitySize ? 84 : 108)

            VStack(spacing: 4) {
                Text("\(Fmt.time(startsAt)) からロック")
                    .font((dynamicTypeSize.isAccessibilitySize ? Font.title3 : Font.title2).weight(.bold).monospacedDigit())
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(waitSubline)
                    .font(.footnote)
                    .foregroundStyle(secondaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)

            if let earlyTimer = runningEarlyTimerSnapshot {
                earlyTimerBanner(earlyTimer)
            }

            if model.dayOutcome.totalCount > 0 {
                DailyLockGauge(
                    completedCount: model.dayOutcome.achievedCount,
                    totalCount: model.dayOutcome.totalCount,
                    escapedCount: model.dayOutcome.escapedItemCount,
                    usedDayEscape: model.dayOutcome.usedDayEscape
                )
            }
        }
    }

    private var quickLockCard: some View {
        let presets = model.availableQuickLockPresets(now: now)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label("今すぐ集中ロック", systemImage: "bolt.shield.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ink)
                Spacer(minLength: 6)
                Text("証明なし · 時間で自動解除")
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
            }
            .padding(.horizontal, 4)

            HStack(spacing: 8) {
                ForEach(presets, id: \.minutes) { preset in
                    Button {
                        Haptics.selection()
                        requestQuickLock(minutes: preset.minutes)
                    } label: {
                        Text(preset.label)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(theme.accentText)
                            .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
                            .background(
                                RoundedRectangle(cornerRadius: theme.innerCardRadius, style: .continuous)
                                    .fill(theme.surfaceFill(reduceTransparency: reduceTransparency))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: theme.innerCardRadius, style: .continuous)
                                            .strokeBorder(theme.lockSurfaceBorder, lineWidth: 1)
                                    )
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(AppTactileButtonStyle(scale: 0.96))
                    .accessibilityLabel("今から\(preset.label)ロックを開始")
                }
            }
        }
    }

    private func requestQuickLock(minutes: Int) {
        model.refreshScreenTimeStatus()
        if model.isScreenTimeSetupIncomplete {
            shouldStartPendingQuickLock = false
            pendingQuickLockMinutes = minutes
            showingAppSelection = true
        } else {
            withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.84)) {
                _ = model.startQuickBlock(minutes: minutes)
            }
        }
    }

    private var screenTimeSetupBanner: some View {
        let isAuthMissing = model.screenTimeAuthState != .approved
        let title = isAuthMissing
            ? (model.screenTimeAuthState == .denied ? "スクリーンタイムが拒否されています" : "スクリーンタイムが未許可です")
            : "ブロックするアプリが未選択です"
        let message = isAuthMissing
            ? "他アプリを止めるには、スクリーンタイムの許可が必要です。"
            : "このままロックを始めても他のアプリは止まりません。SNSや動画アプリを選びましょう。"
        let buttonTitle = isAuthMissing ? "スクリーンタイムを設定する" : "ブロック対象アプリを選ぶ"
        let icon = isAuthMissing ? "exclamationmark.shield.fill" : "apps.iphone.badge.plus"

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(theme.warning)
                    .padding(.top, 1)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button {
                Haptics.selection()
                showingAppSelection = true
            } label: {
                WideLabel(title: buttonTitle, systemImage: "slider.horizontal.3")
            }
            .buttonStyle(AppSecondaryButtonStyle())
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(theme.warningSoft)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(theme.warning.opacity(0.30), lineWidth: 1)
                )
        )
    }

    private func peakHourMenu(currentPeak: Int) -> some View {
        Menu {
            ForEach(0..<24, id: \.self) { hour in
                Button {
                    Haptics.selection()
                    model.updateOnboardingPeakHour(hour)
                } label: {
                    if hour == currentPeak {
                        Label("\(hour)時台（選択中）", systemImage: "checkmark")
                    } else {
                        Text("\(hour)時台")
                    }
                }
            }
        } label: {
            Label("時間帯を変更", systemImage: "clock.arrow.2.circlepath")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.accentText)
                .frame(minHeight: theme.minTouchTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("ロック提案の時間帯を変更。現在は\(currentPeak)時台")
    }

    private var peakHourSuggestionCard: some View {
        let peak = model.onboardingPeakHour
        let range = model.onboardingPeakRangeLabel
        let headline: String = {
            if let name = model.onboardingUserName {
                return "\(name)の触りやすい時間帯（\(peak)時台）を守る"
            }
            return "よく触る \(peak)時台を守る"
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                StatusPill(
                    title: "おすすめ · \(peak)時台",
                        foreground: theme.accentText,
                        background: theme.accentSoft
                    )
                    peakHourMenu(currentPeak: peak)
                    Spacer(minLength: 4)
                    Button {
                        Haptics.selection()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) {
                            model.dismissPeakSuggestion()
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(mutedInk)
                            .frame(minWidth: theme.minTouchTarget, minHeight: theme.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("時間帯ブロックの提案を閉じる")
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(headline)
                        .font(.headline)
                        .foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("よく触る時間帯を1タップで毎日 \(range) ロックできます。時間帯はいつでも変更できます。")
                        .font(.footnote)
                        .foregroundStyle(secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

            Button {
                Haptics.selection()
                LockSoundEngine.shared.play(.pinClick)
                withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.84)) {
                    _ = model.addPeakHourBlock()
                }
            } label: {
                WideLabel(title: "\(range) を毎日ロックする", systemImage: "lock.fill")
            }
            .buttonStyle(AppSecondaryButtonStyle())
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(theme.accentSoft.opacity(0.55))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(theme.accent.opacity(0.24), lineWidth: 1)
                )
        )
    }

    private var emptyOrRestContent: some View {
        let isFirstTime = model.config.items.isEmpty
        let greetingTitle: String = {
            if let name = model.onboardingUserName {
                return "\(name)さん、まずは1回試しましょう"
            }
            return "まずは1回集中しましょう"
        }()

        let firstQuickPreset = model.availableQuickLockPresets(now: now).first
        let quickFocusTitle: String = {
            guard let preset = firstQuickPreset else { return "今すぐ30分集中する" }
            return preset.label == "23:59まで" ? "23:59まで今すぐ集中する" : "今すぐ\(preset.label)集中する"
        }()
        let isA11y = dynamicTypeSize.isAccessibilitySize

        let primaryActionsView = VStack(spacing: 10) {
            if let firstQuickPreset {
                Button {
                    Haptics.selection()
                    LockSoundEngine.shared.play(.pinClick)
                    requestQuickLock(minutes: firstQuickPreset.minutes)
                } label: {
                    WideLabel(title: quickFocusTitle, systemImage: "bolt.shield.fill")
                }
                .buttonStyle(AppPrimaryButtonStyle())

                Button {
                    Haptics.selection()
                    showingStarterConfirmation = true
                } label: {
                    WideLabel(title: "定番セットで始める（3件）", systemImage: "checkmark.shield.fill")
                }
                .buttonStyle(AppSecondaryButtonStyle())
            } else {
                Button {
                    Haptics.selection()
                    showingStarterConfirmation = true
                } label: {
                    WideLabel(title: "定番セットで始める（3件）", systemImage: "checkmark.shield.fill")
                }
                .buttonStyle(AppPrimaryButtonStyle())

                Button {
                    Haptics.selection()
                    editorMode = .createPlainBlock
                } label: {
                    WideLabel(title: "時間ロックだけ設定", systemImage: "clock.fill")
                }
                .buttonStyle(AppSecondaryButtonStyle())
            }

            Button {
                Haptics.selection()
                editorMode = .createOneOff(day: model.todayDayKey)
            } label: {
                Text("自分で1件目から作る")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.accentText)
                    .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }

        let detailsView = VStack(alignment: .leading, spacing: 8) {
            Divider().overlay(border)

            VStack(alignment: .leading, spacing: 8) {
                Text("定番セットの内容（あとから変更OK）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(secondaryInk)

                starterPreviewRow(time: "07:00", title: "勉強", detail: "毎日 · 写真AI")
                starterPreviewRow(time: "18:00", title: "筋トレ 10分", detail: "平日 · タイマー10分")
                starterPreviewRow(time: "22:00", title: "読書", detail: "今日だけ · 写真AI")
            }

            Text("開始したロックはリタイア（3分待ち）でいつでもやめられます。")
                .font(.caption2)
                .foregroundStyle(mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }

        return VStack(alignment: .leading, spacing: isA11y ? 14 : 18) {
            if isFirstTime {
                HStack(alignment: .center, spacing: 12) {
                    PadlockMascotView(
                        expression: model.mascotExpression,
                        size: isA11y ? 44 : 68,
                        isDecorative: false,
                        interactive: true
                    )
                    .frame(width: isA11y ? 44 : 60, height: isA11y ? 44 : 60)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(greetingTitle)
                            .font(.headline)
                            .foregroundStyle(ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if !isA11y {
                            Text("1タップですぐ集中ロックを試すか、毎日の予定をセットできます。")
                                .font(.footnote)
                                .foregroundStyle(secondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                primaryActionsView
                detailsView
            } else {
                VStack(spacing: 14) {
                    heroStageHeader(
                        pillTitle: "オフの日",
                        tint: theme.lockSecondaryText,
                        metaText: Fmt.day(now)
                    )

                    PadlockMascotView(
                        expression: model.mascotExpression,
                        size: 112,
                        isDecorative: false,
                        interactive: true
                    )
                    .frame(width: dynamicTypeSize.isAccessibilitySize ? 84 : 112, height: dynamicTypeSize.isAccessibilitySize ? 84 : 112)

                    VStack(spacing: 4) {
                        Text("今日の予定はありません")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(ink)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        let restBody: String = {
                            if let name = model.onboardingUserName {
                                return "\(name)のロック予定は今日はありません。右上の＋から今日だけ追加できます。"
                            }
                            return "今日はロック予定のない日です。右上の＋から今日だけ追加できます。"
                        }()
                        Text(restBody)
                            .font(.footnote)
                            .foregroundStyle(secondaryInk)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func starterPreviewRow(time: String, title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(time)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(theme.accentText)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ink)
            Spacer(minLength: 4)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(secondaryInk)
                .lineLimit(1)
        }
    }

    // MARK: - Today's To-Do List Card

    private var todayTodoListCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text("今日の予定")
                    .font(.headline)
                    .foregroundStyle(ink)

                if model.isConfigEditBlocked {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                        Text("方式：\(compactModeLabel)")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(secondaryInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(theme.lockSurface, in: Capsule())
                    .overlay(Capsule().strokeBorder(border, lineWidth: theme.cardBorderWidth))
                    .accessibilityLabel("ロック方式は\(compactModeLabel)。ロック中は変更できません")
                } else {
                    Button {
                        Haptics.selection()
                        model.expandLockModeOnRulesAppear = true
                        model.selectedTab = .schedule
                    } label: {
                        HStack(spacing: 4) {
                            Text("方式：\(compactModeLabel)")
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.accentText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(theme.accentSoft, in: Capsule())
                        .frame(minHeight: theme.minTouchTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("ロック方式は\(compactModeLabel)。予定・習慣タブで変更")
                }

                Spacer()
            }
            .padding(.horizontal, 4)

            SurfaceCard {
                VStack(spacing: 0) {
                    ForEach(Array(model.snapshot.items.enumerated()), id: \.element.id) { index, itemSnap in
                        todoRow(itemSnap)
                        if index < model.snapshot.items.count - 1 {
                            Rectangle()
                                .fill(border)
                                .frame(height: 0.75)
                                .padding(.vertical, 10)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func todoRow(_ itemSnap: TodoItemSnapshot) -> some View {
        let isDone = itemSnap.progress.completedAt != nil || itemSnap.state == .plainFinished
        let canProveNow: Bool = {
            guard !isDone else { return false }
            switch itemSnap.item.proof {
            case .photo, .timer: return true
            case .plain: return false
            }
        }()

        let effectiveStartTime: TimeOfDay = {
            if case .plain = itemSnap.item.proof {
                return itemSnap.item.startTime
            }
            return model.config.mode == .allDaily ? model.config.dailyStartTime : itemSnap.item.startTime
        }()

        let subtitleText: String = {
            var parts = [
                Fmt.schedule(itemSnap.item.schedule, today: model.todayDayKey),
                Fmt.proof(itemSnap.item.proof)
            ]
            if let hint = itemSnap.item.trimmedPhotoHint {
                parts.append("写すもの：\(hint)")
            }
            return parts.joined(separator: " · ")
        }()

        let rowBody = Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 10) {
                        TodoStatusGlyph(state: itemSnap.state)
                        Text(itemSnap.item.title)
                            .font(.body.weight(.medium))
                            .strikethrough(isDone)
                            .foregroundStyle(isDone ? secondaryInk : ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(subtitleText)
                        .font(.caption)
                        .foregroundStyle(secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Text(Fmt.paddedTime(effectiveStartTime))
                            .font(.subheadline.monospacedDigit().weight(.medium))
                            .foregroundStyle(rowTimeColor(itemSnap.state))
                        if let tag = compactStateLabel(itemSnap.state) {
                            Text(tag)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(stateTagColor(itemSnap.state))
                        }
                        if canProveNow {
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(mutedInk)
                                .accessibilityHidden(true)
                        } else if !model.isConfigEditBlocked {
                            Image(systemName: "pencil")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(mutedInk)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget, alignment: .leading)
            } else {
                HStack(alignment: .center, spacing: 12) {
                    TodoStatusGlyph(state: itemSnap.state)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(itemSnap.item.title)
                            .font(.body.weight(.medium))
                            .strikethrough(isDone)
                            .foregroundStyle(isDone ? secondaryInk : ink)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(subtitleText)
                            .font(.caption)
                            .foregroundStyle(secondaryInk)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 2) {
                        Text(Fmt.paddedTime(effectiveStartTime))
                            .font(.subheadline.monospacedDigit().weight(.medium))
                            .foregroundStyle(rowTimeColor(itemSnap.state))

                        if let tag = compactStateLabel(itemSnap.state) {
                            Text(tag)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(stateTagColor(itemSnap.state))
                        }
                    }

                    if canProveNow {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(mutedInk)
                            .accessibilityHidden(true)
                    } else if !model.isConfigEditBlocked {
                        Image(systemName: "pencil")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(mutedInk)
                            .accessibilityHidden(true)
                    }
                }
                .frame(minHeight: theme.minTouchTarget)
            }
        }

        Group {
            if canProveNow {
                Button {
                    Haptics.selection()
                    selectedHeroTodoId = itemSnap.item.id
                    switch itemSnap.item.proof {
                    case .photo:
                        photoTarget = itemSnap.item
                    case .timer:
                        // Open TimerProofView without silently starting the timer on tap
                        timerTarget = itemSnap.item
                    case .plain:
                        break
                    }
                } label: {
                    rowBody
                        .contentShape(Rectangle())
                }
                .buttonStyle(AppTactileButtonStyle(scale: 0.985))
                .accessibilityHint("ダブルタップして証明画面を開く")
            } else if !model.isConfigEditBlocked {
                Button {
                    Haptics.selection()
                    editorMode = .edit(itemSnap.item)
                } label: {
                    rowBody
                        .contentShape(Rectangle())
                }
                .buttonStyle(AppTactileButtonStyle(scale: 0.985))
                .accessibilityHint("ダブルタップして予定を編集")
            } else {
                rowBody
            }
        }
        .contextMenu {
            if !model.isConfigEditBlocked {
                Button {
                    Haptics.selection()
                    editorMode = .edit(itemSnap.item)
                } label: {
                    Label("予定を編集", systemImage: "pencil")
                }
            }
        }
    }

    private func rowTimeColor(_ state: TodoItemState) -> Color {
        switch state {
        case .locked, .plainActive: return theme.danger
        case .timerRunning: return theme.accentText
        case .escapeWaiting: return theme.warning
        case .completed, .plainFinished, .upcoming: return secondaryInk
        }
    }

    private func stateTagColor(_ state: TodoItemState) -> Color {
        switch state {
        case .locked, .plainActive: return theme.danger
        case .timerRunning: return theme.accentText
        case .escapeWaiting: return theme.warning
        case let .completed(_, method): return method == .escape ? theme.warning : theme.accentText
        case .plainFinished: return theme.accentText
        case .upcoming: return secondaryInk
        }
    }

    private func compactStateLabel(_ state: TodoItemState) -> String? {
        switch state {
        case .locked, .plainActive: return "ロック中"
        case .timerRunning: return "計測中"
        case .escapeWaiting: return "3分待ち"
        case let .completed(_, method): return method == .escape ? "リタイア" : "証明済"
        case .plainFinished: return "完了"
        case .upcoming: return nil
        }
    }

    private func noticeCard(_ message: String, icon: String, tint: Color, dismiss: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(message)
                .font(.footnote)
                .foregroundStyle(ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(action: dismiss) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(secondaryInk)
                    .frame(minWidth: theme.minTouchTarget, minHeight: theme.minTouchTarget)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("閉じる")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: theme.innerCardRadius, style: .continuous)
                .fill(tint.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.innerCardRadius, style: .continuous)
                        .strokeBorder(tint.opacity(0.25), lineWidth: 1)
                )
        )
    }
}
