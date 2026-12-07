import LockCore
import SwiftUI

struct RuleEditorView: View {
    enum Mode: Identifiable {
        case createRecurring
        case createOneOff(day: DayKey)
        case createPlainBlock
        case edit(TodoItem)

        var id: String {
            switch self {
            case .createRecurring: return "createRecurring"
            case let .createOneOff(day): return "createOneOff-\(day.value)"
            case .createPlainBlock: return "createPlainBlock"
            case let .edit(item): return "edit-\(item.id.uuidString)"
            }
        }
    }

    let mode: Mode

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var title: String
    @State private var photoHint: String
    @State private var showPhotoHintField: Bool
    @State private var isRecurring: Bool
    @State private var weekdays: Set<Weekday>
    @State private var oneOffDay: DayKey
    @State private var startDate: Date
    @State private var proofSelection: ProofSelection
    @State private var timerMinutes: Int
    @State private var plainEndDate: Date
    @State private var isEnabled: Bool
    @State private var validationError: String?
    @State private var showingDeleteConfirm = false

    private enum FocusField: Hashable {
        case title
        case photoHint
    }
    @FocusState private var focusedField: FocusField?

    private enum ProofSelection: String, CaseIterable, Identifiable {
        case photo = "写真"
        case timer = "タイマー"
        case plain = "時間ロック"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .photo: return "写真AI"
            case .timer: return "タイマー"
            case .plain: return "時間ロック"
            }
        }

        var subtitle: String {
            switch self {
            case .photo: return "撮って解除"
            case .timer: return "集中で解除"
            case .plain: return "自動で解除"
            }
        }

        var systemImage: String {
            switch self {
            case .photo: return "camera.fill"
            case .timer: return "timer"
            case .plain: return "clock.fill"
            }
        }
    }

    private static let mondayFirstWeekdays: [Weekday] = [
        .monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday
    ]
    private static let allWeekdays: Set<Weekday> = Set(Weekday.allCases)
    private static let weekdayOnly: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    private static let weekendOnly: Set<Weekday> = [.saturday, .sunday]

    init(mode: Mode) {
        self.mode = mode
        let cal = Calendar.autoupdatingCurrent
        let now = Date()
        let today = DayKey(now, calendar: cal)

        func makeDate(hour: Int, minute: Int) -> Date {
            var comps = cal.dateComponents([.year, .month, .day], from: now)
            comps.hour = min(23, max(0, hour))
            comps.minute = min(59, max(0, minute))
            return cal.date(from: comps) ?? now
        }

        switch mode {
        case .createRecurring:
            _title = State(initialValue: "")
            _photoHint = State(initialValue: "")
            _showPhotoHintField = State(initialValue: false)
            _isRecurring = State(initialValue: true)
            _weekdays = State(initialValue: Self.allWeekdays)
            _oneOffDay = State(initialValue: today)
            _startDate = State(initialValue: makeDate(hour: 8, minute: 0))
            _proofSelection = State(initialValue: .photo)
            _timerMinutes = State(initialValue: 15)
            _plainEndDate = State(initialValue: makeDate(hour: 9, minute: 0))
            _isEnabled = State(initialValue: true)

        case let .createOneOff(day):
            let nextHour = min(22, cal.component(.hour, from: now) + 1)
            _title = State(initialValue: "")
            _photoHint = State(initialValue: "")
            _showPhotoHintField = State(initialValue: false)
            _isRecurring = State(initialValue: false)
            _weekdays = State(initialValue: Self.allWeekdays)
            _oneOffDay = State(initialValue: day)
            _startDate = State(initialValue: makeDate(hour: nextHour, minute: 0))
            _proofSelection = State(initialValue: .photo)
            _timerMinutes = State(initialValue: 15)
            _plainEndDate = State(initialValue: makeDate(hour: min(23, nextHour + 1), minute: 0))
            _isEnabled = State(initialValue: true)

        case .createPlainBlock:
            let curHour = cal.component(.hour, from: now)
            let curMin = cal.component(.minute, from: now)
            let startTotal = curHour * 60 + curMin
            let defaultStart: Date
            let defaultEnd: Date
            if startTotal <= 22 * 60 + 50 {
                let endTotal = min(23 * 60 + 59, startTotal + 60)
                defaultStart = makeDate(hour: curHour, minute: curMin)
                defaultEnd = makeDate(hour: endTotal / 60, minute: endTotal % 60)
            } else {
                defaultStart = makeDate(hour: 22, minute: 0)
                defaultEnd = makeDate(hour: 23, minute: 30)
            }
            _title = State(initialValue: "")
            _photoHint = State(initialValue: "")
            _showPhotoHintField = State(initialValue: false)
            _isRecurring = State(initialValue: true)
            _weekdays = State(initialValue: Self.allWeekdays)
            _oneOffDay = State(initialValue: today)
            _startDate = State(initialValue: defaultStart)
            _proofSelection = State(initialValue: .plain)
            _timerMinutes = State(initialValue: 15)
            _plainEndDate = State(initialValue: defaultEnd)
            _isEnabled = State(initialValue: true)

        case let .edit(item):
            let existingHint = item.trimmedPhotoHint ?? ""
            _title = State(initialValue: item.title)
            _photoHint = State(initialValue: existingHint)
            _showPhotoHintField = State(initialValue: !existingHint.isEmpty)
            switch item.schedule {
            case let .recurring(days):
                _isRecurring = State(initialValue: true)
                _weekdays = State(initialValue: days)
                _oneOffDay = State(initialValue: today)
            case let .oneOff(day):
                _isRecurring = State(initialValue: false)
                _weekdays = State(initialValue: Self.allWeekdays)
                _oneOffDay = State(initialValue: day)
            }
            _startDate = State(initialValue: makeDate(hour: item.startTime.hour, minute: item.startTime.minute))
            switch item.proof {
            case .photo:
                _proofSelection = State(initialValue: .photo)
                _timerMinutes = State(initialValue: 15)
                _plainEndDate = State(initialValue: makeDate(hour: min(23, item.startTime.hour + 1), minute: 0))
            case let .timer(minutes):
                _proofSelection = State(initialValue: .timer)
                _timerMinutes = State(initialValue: minutes)
                _plainEndDate = State(initialValue: makeDate(hour: min(23, item.startTime.hour + 1), minute: 0))
            case let .plain(until):
                _proofSelection = State(initialValue: .plain)
                _timerMinutes = State(initialValue: 15)
                _plainEndDate = State(initialValue: makeDate(hour: until.hour, minute: until.minute))
            }
            _isEnabled = State(initialValue: item.isEnabled)
        }
    }

    private var navigationTitleText: String {
        if isEditing { return "予定を編集" }
        if proofSelection == .plain { return "時間ロックを追加" }
        return isRecurring ? "習慣を追加" : "今日だけの予定を追加"
    }

    private var isVaguePhotoTitle: Bool {
        proofSelection == .photo && PhotoTitleClarity.needsPhotoHint(title: title, photoHint: photoHint)
    }

    private var isPhotoHintExpanded: Bool {
        showPhotoHintField || isVaguePhotoTitle
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    typeSelectorCard
                    contentCard
                    scheduleCard

                    if case let .edit(existing) = mode {
                        editControlsCard(existing: existing)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(LockAtmosphereBackground())
            .navigationTitle(navigationTitleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") {
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完了") {
                        focusedField = nil
                    }
                    .fontWeight(.semibold)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomActionBar
            }
        }
    }

    // MARK: - Step 1: Proof Type Selector

    private var typeSelectorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeading("解除のしかた")

            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) {
                    ForEach(ProofSelection.allCases) { option in
                        typeOptionButton(option)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ForEach(ProofSelection.allCases) { option in
                        typeOptionButton(option)
                    }
                }
            }
        }
    }

    private func typeOptionButton(_ option: ProofSelection) -> some View {
        let isSelected = proofSelection == option
        let shape = RoundedRectangle(cornerRadius: theme.innerCardRadius, style: .continuous)

        return Button {
            Haptics.selection()
            validationError = nil
            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
                proofSelection = option
                if option == .plain {
                    ensurePlainEndAfterStart()
                }
            }
        } label: {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    HStack(spacing: 12) {
                        Image(systemName: option.systemImage)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(isSelected ? theme.accentText : theme.lockSecondaryText)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(theme.lockInk)
                            Text(option.subtitle)
                                .font(.caption)
                                .foregroundStyle(theme.lockSecondaryText)
                        }
                        Spacer(minLength: 4)
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(theme.accentText)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: option.systemImage)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(isSelected ? theme.accentText : theme.lockSecondaryText)
                        Text(option.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(theme.lockInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text(option.subtitle)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(isSelected ? theme.accentText : theme.lockMutedText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 8)
                }
            }
            .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
            .background(
                isSelected ? theme.accentSoft : theme.surfaceFill(reduceTransparency: reduceTransparency),
                in: shape
            )
            .overlay(
                shape.strokeBorder(
                    isSelected ? theme.accent : theme.lockSurfaceBorder,
                    lineWidth: isSelected ? 2 : theme.cardBorderWidth
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(AppTactileButtonStyle(scale: 0.97))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel("\(option.title)、\(option.subtitle)")
    }

    // MARK: - Step 2: Content Card

    private var contentCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeading(proofSelection == .plain ? "ロックする時間帯" : "やること")

            SurfaceCard {
                VStack(alignment: .leading, spacing: 14) {
                    switch proofSelection {
                    case .photo:
                        titleInputBlock(
                            placeholder: "例：勉強・読書・部屋の片づけ",
                            chips: ["勉強", "読書", "筋トレ", "部屋の片づけ"]
                        )
                        Divider().overlay(theme.lockSurfaceBorder)
                        photoHintBlock
                        if !model.isAPIKeyConfigured {
                            apiKeyMissingBanner
                        }

                    case .timer:
                        titleInputBlock(
                            placeholder: "例：英単語・勉強・筋トレ",
                            chips: ["英単語", "勉強", "筋トレ", "読書"]
                        )
                        Divider().overlay(theme.lockSurfaceBorder)
                        timerDurationBlock

                    case .plain:
                        plainTimeRangeBlock
                        Divider().overlay(theme.lockSurfaceBorder)
                        plainLabelBlock
                    }
                }
            }
        }
    }

    private func titleInputBlock(placeholder: String, chips: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(placeholder, text: $title)
                .font(.body.weight(.medium))
                .foregroundStyle(theme.lockInk)
                .focused($focusedField, equals: .title)
                .submitLabel(.done)
                .onSubmit { focusedField = nil }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    theme.lockBackgroundTop.opacity(0.65),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            focusedField == .title ? theme.accent : theme.lockSurfaceBorder,
                            lineWidth: focusedField == .title ? 1.5 : 1
                        )
                )
                .onChange(of: title) { _, newValue in
                    validationError = nil
                    let sanitized = Self.sanitizeTitleInput(newValue)
                    if sanitized != newValue {
                        title = sanitized
                    }
                }

            if title.count >= 45 {
                Text("\(title.count) / \(Self.maxTitleLength)文字")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(title.count >= Self.maxTitleLength ? theme.warning : theme.lockMutedText)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            if !isEditing {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(chips, id: \.self) { preset in
                            selectablePill(
                                preset,
                                isSelected: title == preset
                            ) {
                                title = preset
                                validationError = nil
                                focusedField = nil
                            }
                        }
                    }
                }
            }
        }
    }

    private var photoHintBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !isPhotoHintExpanded {
                Button {
                    Haptics.selection()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
                        showPhotoHintField = true
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "camera.viewfinder")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.accentText)
                        Text(photoHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                             ? "写真に写すものを指定する（任意）"
                             : "写すもの：\(photoHint)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(theme.lockSecondaryText)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.lockMutedText)
                    }
                    .frame(minHeight: theme.minTouchTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                HStack {
                    Label("写真に写すもの（AI判定用）", systemImage: "camera.viewfinder")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.lockSecondaryText)
                    Spacer()
                    if !isVaguePhotoTitle {
                        Button {
                            Haptics.selection()
                            focusedField = nil
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
                                showPhotoHintField = false
                            }
                        } label: {
                            Text("閉じる")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(theme.lockMutedText)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if isVaguePhotoTitle {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(theme.warning)
                            .padding(.top, 2)
                        Text("このタイトルだけだとAIが迷うため、写すものを入れておくと確実に判定できます。")
                            .font(.caption)
                            .foregroundStyle(theme.lockSecondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(theme.warningSoft)
                    )
                }

                TextField("例：開いたノートとペン・参考書と机", text: $photoHint)
                    .font(.subheadline)
                    .foregroundStyle(theme.lockInk)
                    .focused($focusedField, equals: .photoHint)
                    .submitLabel(.done)
                    .onSubmit { focusedField = nil }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        theme.lockBackgroundTop.opacity(0.65),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                focusedField == .photoHint ? theme.accent : theme.lockSurfaceBorder,
                                lineWidth: focusedField == .photoHint ? 1.5 : 1
                            )
                    )
                    .onChange(of: photoHint) { _, newValue in
                        let sanitized = Self.sanitizeTitleInput(newValue)
                        if sanitized != newValue {
                            photoHint = sanitized
                        }
                    }

                if photoHint.count >= 45 {
                    Text("\(photoHint.count) / \(Self.maxTitleLength)文字")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(photoHint.count >= Self.maxTitleLength ? theme.warning : theme.lockMutedText)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach([
                            "開いたノートとペン",
                            "開いた本・参考書",
                            "パソコンの作業画面",
                            "片付いた机・部屋",
                            "トレーニング器具・マット"
                        ], id: \.self) { preset in
                            selectablePill(preset, isSelected: photoHint == preset) {
                                photoHint = (photoHint == preset) ? "" : preset
                                focusedField = nil
                            }
                        }
                    }
                }
            }
        }
    }

    private var apiKeyMissingBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("現在、写真AI判定は一時停止中です（タイマー解除は利用できます）。", systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(theme.warning)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Haptics.selection()
                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
                    proofSelection = .timer
                }
            } label: {
                Text("タイマー解除に切り替える")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.accentText)
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.warningSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var timerDurationBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("集中する時間")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.lockInk)
                Spacer()
                HStack(spacing: 8) {
                    stepperButton(systemImage: "minus", disabled: timerMinutes <= 1) {
                        timerMinutes = max(1, timerMinutes <= 5 ? timerMinutes - 1 : ((timerMinutes - 1) / 5) * 5)
                    }
                    Text("\(timerMinutes)分")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(theme.lockInk)
                        .frame(minWidth: 48)
                    stepperButton(systemImage: "plus", disabled: timerMinutes >= 180) {
                        timerMinutes = min(180, timerMinutes < 5 ? 5 : ((timerMinutes / 5) + 1) * 5)
                    }
                }
            }

            HStack(spacing: 8) {
                ForEach([10, 15, 25, 45], id: \.self) { mins in
                    selectablePill("\(mins)分", isSelected: timerMinutes == mins, expands: true) {
                        timerMinutes = mins
                    }
                }
            }
        }
    }

    private func stepperButton(systemImage: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(disabled ? theme.lockMutedText : theme.lockInk)
                .frame(width: 34, height: 34)
                .background(theme.lockBackgroundTop.opacity(0.8), in: Circle())
                .overlay(Circle().strokeBorder(theme.lockSurfaceBorder, lineWidth: 1))
                .frame(minWidth: theme.minTouchTarget, minHeight: theme.minTouchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(AppTactileButtonStyle(scale: 0.94))
        .disabled(disabled)
        .accessibilityLabel(systemImage == "minus" ? "時間を減らす" : "時間を増やす")
    }

    private var plainTimeRangeBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) {
                    timePickerRow(label: "開始", selection: $startDate)
                    timePickerRow(label: "自動解除", selection: $plainEndDate)
                }
            } else {
                HStack(spacing: 10) {
                    timePickerTile(label: "開始", selection: $startDate)
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(theme.lockMutedText)
                        .accessibilityHidden(true)
                    timePickerTile(label: "自動解除", selection: $plainEndDate)
                }
            }

            HStack(spacing: 8) {
                plainDurationChip(label: "+30分", minutes: 30)
                plainDurationChip(label: "+1時間", minutes: 60)
                plainDurationChip(label: "+2時間", minutes: 120)
            }
        }
        .onChange(of: startDate) { _, _ in
            validationError = nil
            ensurePlainEndAfterStart()
        }
        .onChange(of: plainEndDate) { _, _ in
            validationError = nil
        }
    }

    private func timePickerTile(label: String, selection: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.lockSecondaryText)
            DatePicker(label, selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .tint(theme.accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            theme.lockBackgroundTop.opacity(0.65),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }

    private func timePickerRow(label: String, selection: Binding<Date>) -> some View {
        HStack {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.lockInk)
            Spacer()
            DatePicker(label, selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .tint(theme.accent)
        }
    }

    private var plainLabelBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("ラベル（空欄でもOK：例 夜スマホ制限）", text: $title)
                .font(.subheadline)
                .foregroundStyle(theme.lockInk)
                .focused($focusedField, equals: .title)
                .submitLabel(.done)
                .onSubmit { focusedField = nil }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    theme.lockBackgroundTop.opacity(0.65),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .onChange(of: title) { _, newValue in
                    let sanitized = Self.sanitizeTitleInput(newValue)
                    if sanitized != newValue {
                        title = sanitized
                    }
                }

            if !isEditing {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        plainPresetChip("夜スマホ制限", startHour: 22, startMin: 0, endHour: 23, endMin: 30)
                        plainPresetChip("今から1時間", startHour: nil, startMin: nil, durationMins: 60)
                        plainPresetChip("朝ブロック", startHour: 7, startMin: 0, endHour: 8, endMin: 0)
                    }
                }
            }
        }
    }

    // MARK: - Step 3: Schedule Card

    private var scheduleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeading("スケジュール")

            SurfaceCard {
                VStack(alignment: .leading, spacing: 14) {
                    let columnCount = dynamicTypeSize.isAccessibilitySize ? 4 : 7
                    let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: columnCount)

                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(Self.mondayFirstWeekdays, id: \.self) { day in
                            let selected = isRecurring && weekdays.contains(day)
                            Button {
                                Haptics.selection()
                                validationError = nil
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                                    if !isRecurring {
                                        isRecurring = true
                                        weekdays = [day]
                                    } else if selected {
                                        weekdays.remove(day)
                                    } else {
                                        weekdays.insert(day)
                                    }
                                }
                            } label: {
                                Text(Fmt.symbol(day))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(selected ? theme.primaryButtonForeground : theme.lockSecondaryText)
                                    .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
                                    .background(
                                        selected ? theme.primaryButtonBackground : theme.lockBackgroundTop.opacity(0.72),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(
                                                selected ? .clear : theme.lockSurfaceBorder,
                                                lineWidth: theme.cardBorderWidth
                                            )
                                    )
                            }
                            .buttonStyle(AppTactileButtonStyle(scale: 0.95))
                            .accessibilityLabel("\(Fmt.symbol(day))曜日")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }

                    let presetColumns = Array(
                        repeating: GridItem(.flexible(), spacing: 6),
                        count: dynamicTypeSize.isAccessibilitySize ? 2 : 4
                    )
                    LazyVGrid(columns: presetColumns, spacing: 6) {
                        scheduleShortcutButton("毎日", isSelected: isRecurring && weekdays == Self.allWeekdays) {
                            validationError = nil
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                                isRecurring = true
                                weekdays = Self.allWeekdays
                            }
                        }
                        scheduleShortcutButton("平日", isSelected: isRecurring && weekdays == Self.weekdayOnly) {
                            validationError = nil
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                                isRecurring = true
                                weekdays = Self.weekdayOnly
                            }
                        }
                        scheduleShortcutButton("週末", isSelected: isRecurring && weekdays == Self.weekendOnly) {
                            validationError = nil
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                                isRecurring = true
                                weekdays = Self.weekendOnly
                            }
                        }
                        scheduleShortcutButton("今日だけ", isSelected: !isRecurring) {
                            validationError = nil
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                                isRecurring = false
                            }
                        }
                    }

                    if proofSelection != .plain {
                        Divider().overlay(theme.lockSurfaceBorder)

                        if model.config.mode == .allDaily {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "clock.badge.checkmark")
                                    .foregroundStyle(theme.accentText)
                                    .padding(.top, 2)
                                Text("全部クリア方式のため、\(Fmt.paddedTime(model.config.dailyStartTime)) からロックされます（解除は好きな順番でOK）。")
                                    .font(.footnote)
                                    .foregroundStyle(theme.lockSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                timePickerRow(label: "ロック開始時刻", selection: $startDate)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        quickStartTimeChip("朝 7:00", hour: 7, minute: 0)
                                        quickStartTimeChip("夕方 18:00", hour: 18, minute: 0)
                                        quickStartTimeChip("夜 21:00", hour: 21, minute: 0)
                                        quickNowStartChip()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Edit-only controls

    private func editControlsCard(existing: TodoItem) -> some View {
        VStack(spacing: 12) {
            SurfaceCard {
                Toggle("この予定を有効にする", isOn: $isEnabled)
                    .tint(theme.accent)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.lockInk)
            }

            Button(role: .destructive) {
                Haptics.selection()
                showingDeleteConfirm = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "trash")
                    Text("この予定を削除")
                        .fontWeight(.semibold)
                }
                .font(.subheadline)
                .foregroundStyle(theme.danger)
                .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .confirmationDialog(
                "「\(existing.title)」を削除しますか？",
                isPresented: $showingDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("削除する", role: .destructive) {
                    Haptics.selection()
                    if model.deleteTodo(id: existing.id) {
                        dismiss()
                    } else {
                        validationError = model.guardNotice ?? model.lastError ?? "削除できませんでした。"
                    }
                }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("この操作は取り消せません。")
            }
        }
    }

    // MARK: - Bottom Sticky Preview + Save Bar

    private var inlineBlockingHint: String? {
        if isRecurring && weekdays.isEmpty {
            return "実行する曜日を1つ以上選んでください"
        }
        if proofSelection == .plain {
            let cal = Calendar.autoupdatingCurrent
            let sComps = cal.dateComponents([.hour, .minute], from: startDate)
            let eComps = cal.dateComponents([.hour, .minute], from: plainEndDate)
            let sTime = TimeOfDay(hour: sComps.hour ?? 8, minute: sComps.minute ?? 0)
            let eTime = TimeOfDay(hour: eComps.hour ?? 9, minute: eComps.minute ?? 0)
            if eTime <= sTime {
                return "自動解除時刻は開始時刻より後にしてください"
            }
        } else {
            let trimmed = Self.sanitizeTitleInput(title).trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "やることを入力すると追加できます"
            }
        }
        return nil
    }

    private var canSubmit: Bool {
        inlineBlockingHint == nil
    }

    private var bottomActionBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let validationError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.caption)
                        .accessibilityHidden(true)
                    Text(validationError)
                        .font(.caption.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(theme.danger)
            }

            HStack(spacing: 8) {
                Image(systemName: inlineBlockingHint == nil ? proofSelection.systemImage : "info.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(inlineBlockingHint == nil ? theme.accentText : theme.warning)
                    .accessibilityHidden(true)
                Text(inlineBlockingHint ?? liveSummaryText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(inlineBlockingHint == nil ? theme.lockSecondaryText : theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Haptics.selection()
                focusedField = nil
                save()
            } label: {
                WideLabel(
                    title: isEditing ? "変更を保存する" : "この内容で追加する",
                    systemImage: isEditing ? "checkmark" : "plus"
                )
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .disabled(!canSubmit)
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

    private var liveSummaryText: String {
        let dayLabel: String
        if !isRecurring {
            dayLabel = "今日だけ"
        } else if weekdays.isEmpty {
            dayLabel = "曜日未選択"
        } else if weekdays == Self.allWeekdays {
            dayLabel = "毎日"
        } else if weekdays == Self.weekdayOnly {
            dayLabel = "平日"
        } else if weekdays == Self.weekendOnly {
            dayLabel = "週末"
        } else {
            let ordered = Self.mondayFirstWeekdays.filter { weekdays.contains($0) }.map(Fmt.symbol).joined(separator: "・")
            dayLabel = "毎週(\(ordered))"
        }

        let cal = Calendar.autoupdatingCurrent
        let sComps = cal.dateComponents([.hour, .minute], from: startDate)
        let sTime = TimeOfDay(hour: sComps.hour ?? 8, minute: sComps.minute ?? 0)

        let now = Date()
        let curTotal = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        let startTotal = sTime.hour * 60 + sTime.minute
        let pastSuffix = (!isRecurring && oneOffDay == model.todayDayKey && model.config.mode != .allDaily && startTotal <= curTotal)
            ? "（開始時刻を過ぎているため、追加するとすぐロックされます）"
            : ""

        switch proofSelection {
        case .plain:
            let eComps = cal.dateComponents([.hour, .minute], from: plainEndDate)
            let eTime = TimeOfDay(hour: eComps.hour ?? 9, minute: eComps.minute ?? 0)
            return "\(dayLabel) \(Fmt.paddedTime(sTime))〜\(Fmt.paddedTime(eTime)) 自動ロック（時間になると解除）"

        case .timer:
            let startText = model.config.mode == .allDaily
                ? "\(Fmt.paddedTime(model.config.dailyStartTime))からロック"
                : "\(Fmt.paddedTime(sTime))から自動ロック"
            return "\(dayLabel) \(startText) → \(timerMinutes)分タイマーで解除\(pastSuffix)"

        case .photo:
            let startText = model.config.mode == .allDaily
                ? "\(Fmt.paddedTime(model.config.dailyStartTime))からロック"
                : "\(Fmt.paddedTime(sTime))から自動ロック"
            let hintTrimmed = photoHint.trimmingCharacters(in: .whitespacesAndNewlines)
            if !hintTrimmed.isEmpty {
                return "\(dayLabel) \(startText) → 「\(hintTrimmed)」を撮影で解除\(pastSuffix)"
            }
            return "\(dayLabel) \(startText) → 写真AIで確認して解除\(pastSuffix)"
        }
    }

    // MARK: - Helpers & Chips

    private func sectionHeading(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(theme.lockSecondaryText)
            .padding(.horizontal, 4)
    }

    private func scheduleShortcutButton(
        _ label: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button {
            Haptics.selection()
            action()
        } label: {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isSelected ? theme.accentText : theme.lockSecondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(
                    isSelected ? theme.accentSoft : theme.lockBackgroundTop.opacity(0.55),
                    in: shape
                )
                .overlay(
                    shape.strokeBorder(
                        isSelected ? theme.accent : theme.lockSurfaceBorder,
                        lineWidth: isSelected ? 1.5 : theme.cardBorderWidth
                    )
                )
                .frame(minHeight: theme.minTouchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(AppTactileButtonStyle(scale: 0.96))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func selectablePill(
        _ label: String,
        isSelected: Bool,
        expands: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Text(label)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(isSelected ? theme.primaryButtonForeground : theme.accentText)
                .padding(.horizontal, expands ? 8 : 12)
                .padding(.vertical, 8)
                .frame(maxWidth: expands ? .infinity : nil)
                .background(
                    isSelected ? theme.primaryButtonBackground : theme.accentSoft,
                    in: Capsule()
                )
                .frame(minHeight: theme.minTouchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(AppTactileButtonStyle(scale: 0.96))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func quickStartTimeChip(_ label: String, hour: Int, minute: Int) -> some View {
        let cal = Calendar.autoupdatingCurrent
        let comps = cal.dateComponents([.hour, .minute], from: startDate)
        let isMatch = comps.hour == hour && comps.minute == minute

        return selectablePill(label, isSelected: isMatch) {
            var next = cal.dateComponents([.year, .month, .day], from: Date())
            next.hour = hour
            next.minute = minute
            if let d = cal.date(from: next) {
                startDate = d
            }
        }
    }

    private func quickNowStartChip() -> some View {
        selectablePill("今すぐ", isSelected: false) {
            startDate = Date()
        }
    }

    private func plainPresetChip(
        _ presetTitle: String,
        startHour: Int?,
        startMin: Int?,
        endHour: Int? = nil,
        endMin: Int? = nil,
        durationMins: Int? = nil
    ) -> some View {
        let isMatch = title == presetTitle
        return selectablePill(presetTitle, isSelected: isMatch) {
            let cal = Calendar.autoupdatingCurrent
            let now = Date()
            title = presetTitle
            proofSelection = .plain
            focusedField = nil
            if let sh = startHour, let sm = startMin, let eh = endHour, let em = endMin {
                var sComps = cal.dateComponents([.year, .month, .day], from: now)
                sComps.hour = sh
                sComps.minute = sm
                var eComps = sComps
                eComps.hour = eh
                eComps.minute = em
                if let s = cal.date(from: sComps), let e = cal.date(from: eComps) {
                    startDate = s
                    plainEndDate = e
                }
            } else if let dur = durationMins {
                let sComps = cal.dateComponents([.hour, .minute], from: now)
                let sTotal = (sComps.hour ?? 8) * 60 + (sComps.minute ?? 0)
                let eTotal = min(23 * 60 + 59, sTotal + dur)
                var base = cal.dateComponents([.year, .month, .day], from: now)
                base.hour = sTotal / 60
                base.minute = sTotal % 60
                if let s = cal.date(from: base) {
                    startDate = s
                }
                base.hour = eTotal / 60
                base.minute = eTotal % 60
                if let e = cal.date(from: base) {
                    plainEndDate = e
                }
            }
        }
    }

    private func plainDurationChip(label: String, minutes: Int) -> some View {
        let cal = Calendar.autoupdatingCurrent
        let sComps = cal.dateComponents([.hour, .minute], from: startDate)
        let eComps = cal.dateComponents([.hour, .minute], from: plainEndDate)
        let sTotal = (sComps.hour ?? 8) * 60 + (sComps.minute ?? 0)
        let currentEndTotal = (eComps.hour ?? 9) * 60 + (eComps.minute ?? 0)
        let targetEndTotal = min(23 * 60 + 59, sTotal + minutes)
        let isMatch = currentEndTotal == targetEndTotal && targetEndTotal > sTotal

        return selectablePill(label, isSelected: isMatch, expands: true) {
            let fullComps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: startDate)
            var nextComps = fullComps
            nextComps.hour = targetEndTotal / 60
            nextComps.minute = targetEndTotal % 60
            if let nextEnd = cal.date(from: nextComps) {
                plainEndDate = nextEnd
            }
        }
    }

    private func ensurePlainEndAfterStart() {
        let cal = Calendar.autoupdatingCurrent
        let sComps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: startDate)
        let eComps = cal.dateComponents([.hour, .minute], from: plainEndDate)
        let sTotal = (sComps.hour ?? 8) * 60 + (sComps.minute ?? 0)
        let eTotal = (eComps.hour ?? 9) * 60 + (eComps.minute ?? 0)
        if eTotal <= sTotal {
            let nextTotal = min(23 * 60 + 59, sTotal + 60)
            var updated = sComps
            updated.hour = nextTotal / 60
            updated.minute = nextTotal % 60
            if let d = cal.date(from: updated) {
                plainEndDate = d
            }
        }
    }

    private static let maxTitleLength = 60

    private static func sanitizeTitleInput(_ raw: String) -> String {
        let singleLine = raw.replacingOccurrences(of: "[\r\n]+", with: " ", options: .regularExpression)
        if singleLine.count > maxTitleLength {
            return String(singleLine.prefix(maxTitleLength))
        }
        return singleLine
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private func save() {
        if isRecurring && weekdays.isEmpty {
            validationError = "実行する曜日を1つ以上選んでください。"
            return
        }

        let cal = Calendar.autoupdatingCurrent
        let startComps = cal.dateComponents([.hour, .minute], from: startDate)
        let startTime = TimeOfDay(hour: startComps.hour ?? 8, minute: startComps.minute ?? 0)

        let proof: ProofKind
        switch proofSelection {
        case .photo:
            proof = .photo
        case .timer:
            proof = .timer(minutes: timerMinutes)
        case .plain:
            let endComps = cal.dateComponents([.hour, .minute], from: plainEndDate)
            let endTime = TimeOfDay(hour: endComps.hour ?? 9, minute: endComps.minute ?? 0)
            guard endTime > startTime else {
                validationError = "自動解除時刻は開始時刻より後にしてください。"
                return
            }
            proof = .plain(until: endTime)
        }

        var trimmed = Self.sanitizeTitleInput(title).trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if case let .plain(until) = proof {
                trimmed = "時間ロック（\(Fmt.paddedTime(until))まで）"
            } else {
                validationError = "やることを入力してください。"
                focusedField = .title
                return
            }
        }

        let sanitizedHint = Self.sanitizeTitleInput(photoHint).trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedPhotoHint: String? = (proof == .photo && !sanitizedHint.isEmpty) ? sanitizedHint : nil

        let schedule: TodoSchedule = isRecurring ? .recurring(weekdays: weekdays) : .oneOff(day: oneOffDay)

        let ok: Bool
        switch mode {
        case .createRecurring, .createOneOff, .createPlainBlock:
            let item = TodoItem(
                title: trimmed,
                schedule: schedule,
                startTime: startTime,
                proof: proof,
                photoHint: resolvedPhotoHint,
                unlock: .untilEndOfDay,
                isEnabled: true
            )
            ok = model.addTodo(item)

        case let .edit(existing):
            var updated = existing
            updated.title = trimmed
            updated.schedule = schedule
            updated.startTime = startTime
            updated.proof = proof
            updated.photoHint = resolvedPhotoHint
            updated.isEnabled = isEnabled
            ok = model.updateTodo(updated)
        }

        if ok {
            dismiss()
        } else {
            validationError = model.guardNotice ?? model.lastError ?? "保存できませんでした。"
        }
    }
}
