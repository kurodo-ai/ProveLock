import Foundation
import LockCore

// MARK: - User Profile Collected During Onboarding

struct OnboardingProfile: Codable, Equatable, Sendable {
    var name: String
    var age: Int
    var estimatedDailyHours: Double
    var peakHour: Int? = nil
    var completedAt: Date

    var trimmedName: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var displayName: String {
        trimmedName ?? "キミ"
    }

    var resolvedPeakHour: Int {
        min(23, max(0, peakHour ?? 22))
    }

    var peakBlockEndHour: Int {
        resolvedPeakHour < 23 ? resolvedPeakHour + 1 : 23
    }

    var peakBlockEndMinute: Int {
        resolvedPeakHour < 23 ? 0 : 55
    }

    var peakBlockRangeLabel: String {
        String(format: "%02d:00〜%02d:%02d", resolvedPeakHour, peakBlockEndHour, peakBlockEndMinute)
    }

    /// Writes lightweight interview context to the App Group container once Part 2 entitlements
    /// are enabled so `DeviceActivityReportExtension` can compare self-estimate vs real Screen Time.
    func syncToAppGroupIfAvailable(themeID: String? = nil) {
        let groupID = AppGroupConfig.identifier
        guard let defaults = UserDefaults(suiteName: groupID) else {
            return
        }
        defaults.set(displayName, forKey: "onboarding.name")
        defaults.set(age, forKey: "onboarding.age")
        defaults.set(estimatedDailyHours, forKey: "onboarding.estimatedDailyHours")
        defaults.set(resolvedPeakHour, forKey: "onboarding.peakHour")
        if let themeID {
            defaults.set(themeID, forKey: "onboarding.themeID")
        }
    }
}

// MARK: - Screen Time Diagnosis Data (Preview Now -> DeviceActivityReportExtension in Part 2)

struct HourlyScreenTimeBucket: Identifiable, Equatable, Sendable {
    let hour: Int // 0...23
    let minutes: Double

    var id: Int { hour }
}

enum GapCategory: Equatable, Sendable {
    case muchLonger   // actual - estimate >= +1.5h
    case longer       // +0.5h ..< +1.5h
    case aboutSame    // -0.49h ..< +0.5h
    case shorter      // -1.49h ..< -0.5h
    case muchShorter  // <= -1.5h
}

struct ReplacementBenchmark: Identifiable, Equatable, Sendable {
    let id: String
    let icon: String
    let title: String
    let subtitle: String
    let requiredHours: Double

    func multiples(of totalHours: Double) -> Double {
        guard requiredHours > 0 else { return 0 }
        return totalHours / requiredHours
    }
}

struct OnboardingDiagnosis: Equatable, Sendable {
    /// Average life expectancy baseline used for lifetime projection (Japan average).
    static let lifeExpectancyAge: Int = 84

    let profile: OnboardingProfile
    let actualDailyHours: Double
    let hourlyBuckets: [HourlyScreenTimeBucket]
    let isPreviewData: Bool

    var gapHours: Double {
        actualDailyHours - profile.estimatedDailyHours
    }

    var gapCategory: GapCategory {
        if gapHours >= 1.5 { return .muchLonger }
        if gapHours >= 0.5 { return .longer }
        if gapHours > -0.5 { return .aboutSame }
        if gapHours > -1.5 { return .shorter }
        return .muchShorter
    }

    var peakHour: Int {
        hourlyBuckets.max(by: { $0.minutes < $1.minutes })?.hour ?? 22
    }

    var peakMinutes: Int {
        Int((hourlyBuckets.max(by: { $0.minutes < $1.minutes })?.minutes ?? 30).rounded())
    }

    var targetAgePlusTen: Int {
        profile.age + 10
    }

    var remainingLifeYears: Int {
        max(10, Self.lifeExpectancyAge - profile.age)
    }

    // 10-year projection
    var tenYearHours: Double {
        actualDailyHours * 365.0 * 10.0
    }

    var tenYearDays: Double {
        tenYearHours / 24.0
    }

    // Lifetime projection (remaining years from current age to average life expectancy)
    var lifetimeHours: Double {
        actualDailyHours * 365.0 * Double(remainingLifeYears)
    }

    var lifetimeDays: Double {
        lifetimeHours / 24.0
    }

    var lifetimeYears: Double {
        lifetimeDays / 365.0
    }

    /// Share of total remaining life (24h/day basis) spent on the phone.
    var lifetimePercent: Double {
        min(99.0, max(1.0, (actualDailyHours / 24.0) * 100.0))
    }

    /// Share of waking life (~16h/day) spent on the phone, shown as supporting context.
    var wakingLifePercent: Double {
        min(99.0, max(1.0, (actualDailyHours / 16.0) * 100.0))
    }

    /// Deterministic preview snapshot used until Apple Developer Program approval enables
    /// `DeviceActivityReportExtension` live Screen Time aggregation.
    static func makePreview(for profile: OnboardingProfile) -> OnboardingDiagnosis {
        let est = profile.estimatedDailyHours
        let simulatedActual: Double
        if est <= 2.0 {
            simulatedActual = min(14.0, est + 1.6)
        } else if est <= 5.0 {
            simulatedActual = min(14.0, est + 1.4)
        } else if est <= 7.5 {
            simulatedActual = min(14.0, est + 0.9)
        } else {
            simulatedActual = min(14.0, max(est - 0.3, 7.5))
        }
        let roundedActual = (simulatedActual * 10).rounded() / 10

        let rawWeights: [(Int, Double)] = [
            (0, 0.38), (1, 0.14), (2, 0.04), (3, 0.01), (4, 0.01), (5, 0.03),
            (6, 0.16), (7, 0.48), (8, 0.62), (9, 0.28), (10, 0.22), (11, 0.26),
            (12, 0.72), (13, 0.42), (14, 0.25), (15, 0.34), (16, 0.46), (17, 0.58),
            (18, 0.68), (19, 0.76), (20, 0.84), (21, 0.92), (22, 1.00), (23, 0.86)
        ]
        let totalWeight = rawWeights.reduce(0.0) { $0 + $1.1 }
        let totalMinutes = roundedActual * 60.0
        let buckets = rawWeights.map { hour, weight in
            HourlyScreenTimeBucket(
                hour: hour,
                minutes: min(59.0, (weight / totalWeight) * totalMinutes)
            )
        }

        return OnboardingDiagnosis(
            profile: profile,
            actualDailyHours: roundedActual,
            hourlyBuckets: buckets,
            isPreviewData: true
        )
    }
}

// MARK: - Block Method Tabs (Step 10: "3つのブロック形式")

struct MethodFlowNode: Identifiable, Equatable, Sendable {
    let id: String
    let icon: String
    let label: String
}

enum OnboardingBlockMethod: String, CaseIterable, Identifiable, Sendable {
    case photoAI
    case timer
    case plainBlock

    var id: String { rawValue }

    var tabTitle: String {
        switch self {
        case .photoAI: return "写真AI証明"
        case .timer: return "タイマー証明"
        case .plainBlock: return "時間ロック"
        }
    }

    var icon: String {
        switch self {
        case .photoAI: return "camera.viewfinder"
        case .timer: return "timer"
        case .plainBlock: return "clock.badge.checkmark"
        }
    }

    var headline: String {
        switch self {
        case .photoAI: return "やり切った証拠を撮って解錠"
        case .timer: return "決めた時間、集中し切って解錠"
        case .plainBlock: return "目標なしでも、時間帯で自動ロック"
        }
    }

    var detail: String {
        switch self {
        case .photoAI:
            return "ノート・片付いた机・課題の画面などをその場で撮影。AIが目標の達成を確認するとロックが解除されます。過去の写真は使えません。"
        case .timer:
            return "「30分読書」「20分筋トレ」など写真に撮りにくい目標に。アプリ内でタイマーを最後まで走り切ると解錠されます。"
        case .plainBlock:
            return "目標を決めない日や夜のスマホ断ちに。開始と終了の時刻だけ決めれば、その時間帯だけ対象アプリを自動でブロックします。"
        }
    }

    var badge: String {
        switch self {
        case .photoAI: return "勉強・片付け・制作に"
        case .timer: return "読書・運動・瞑想に"
        case .plainBlock: return "夜のスマホ断ち・朝習慣に"
        }
    }

    var flowNodes: [MethodFlowNode] {
        switch self {
        case .photoAI:
            return [
                MethodFlowNode(id: "lock", icon: "clock.badge.checkmark", label: "時刻でロック"),
                MethodFlowNode(id: "cam", icon: "camera.fill", label: "その場で撮影"),
                MethodFlowNode(id: "unlock", icon: "checkmark.seal.fill", label: "AI判定で解錠")
            ]
        case .timer:
            return [
                MethodFlowNode(id: "lock", icon: "clock.badge.checkmark", label: "時刻でロック"),
                MethodFlowNode(id: "timer", icon: "timer", label: "集中タイマー"),
                MethodFlowNode(id: "unlock", icon: "lock.open.fill", label: "完走で解錠")
            ]
        case .plainBlock:
            return [
                MethodFlowNode(id: "start", icon: "clock.fill", label: "開始時刻"),
                MethodFlowNode(id: "block", icon: "hand.raised.fill", label: "自動ロック"),
                MethodFlowNode(id: "end", icon: "lock.open.fill", label: "終了で解錠")
            ]
        }
    }
}

// MARK: - Centralized Script (Edit Copy Freely Here)

enum OnboardingScript {

    // Step 1: Greeting
    static let greetingLine = "やあ。\nキミの時間を守る南京錠です"
    static let greetingButton = "つづける"

    // Step 2: Name & Age
    static let profileQuestion = "まず、名前と年齢を教えて。"

    // Step 3: Self-Estimated Daily Phone Time
    static func estimateQuestion(name: String) -> String {
        "\(name)、自分で一日どのくらいスマホ見てると思ってる？"
    }
    static let estimateHeaderLabel = "キミの予想"

    static func estimateReaction(hours: Double) -> String {
        if hours <= 2.0 {
            return "素晴らしい。"
        } else if hours <= 4.5 {
            return "普通。"
        } else if hours <= 7.5 {
            return "多い。"
        } else {
            return "…。"
        }
    }

    // Step 4: Screen Time Permission & Mock System Dialog Guide
    static func permissionLead(estimatedHours: Double) -> String {
        "本当に\(formatHours(estimatedHours))時間だけかな？"
    }
    static let permissionCallout = "答え合わせをしよう。"
    static let permissionNote = "使用時間の診断と、対象アプリのブロックにのみ使用します。データが外部へ送信されることはありません。"
    static let permissionPreviewFootnote = "※端末のスクリーンタイム集計データから直接診断します。"
    static let permissionActionTitle = "スクリーンタイムを許可して進む"
    static let permissionDeniedTitle = "スクリーンタイムが未許可です"
    static let permissionDeniedBody = "未許可のままでも推定値でプレビューは見られますが、アプリロック機能は使えません。あとから設定画面でも許可できます。"
    static let permissionRetryTitle = "もう一度許可する"
    static let permissionPreviewTitle = "推定値でプレビューを見る"

    // Step 5: Calculating Progress Messages
    static let calculatingMessages: [String] = [
        "スクリーンタイムを読み込み中…",
        "ピーク時間帯を解析中…",
        "人生へのインパクトを計算中…"
    ]
    static let previewCalculatingMessages: [String] = [
        "入力内容を集計中…",
        "ピーク時間帯を推定中…",
        "人生へのインパクトを計算中…"
    ]

    // Step 6: Gap Reveal (5 levels)
    static func gapHeadline(for category: GapCategory) -> String {
        switch category {
        case .muchLonger:  return "予想よりかなり長いね。"
        case .longer:      return "予想より長いね。"
        case .aboutSame:   return "予想と大体同じだね。"
        case .shorter:     return "予想より短いね。"
        case .muchShorter: return "予想よりかなり短いね。"
        }
    }

    // Step 7: Hourly Trend Chart
    static let peakPrefix = "ピークは"
    static func peakHighlight(hour: Int) -> String { "\(hour)時台" }

    // Step 8: Lifetime Projection
    static let projectionHeading = "このまま行くと…"

    // Step 9: Replacement Simulation
    static let replacementLine = "でも、スマホを他のことに置き換えたらどうなるだろう。"

    static let benchmarks: [ReplacementBenchmark] = [
        ReplacementBenchmark(
            id: "todai",
            icon: "graduationcap.fill",
            title: "東大合格に必要な勉強時間",
            subtitle: "目安 4,000時間",
            requiredHours: 4_000
        ),
        ReplacementBenchmark(
            id: "english",
            icon: "globe.asia.australia.fill",
            title: "英語を話せるようになるまで",
            subtitle: "目安 1,000時間",
            requiredHours: 1_000
        ),
        ReplacementBenchmark(
            id: "books100",
            icon: "books.vertical.fill",
            title: "本を100冊読み切る時間",
            subtitle: "目安 500時間",
            requiredHours: 500
        ),
        ReplacementBenchmark(
            id: "marathon",
            icon: "figure.run",
            title: "フルマラソン完走の練習",
            subtitle: "目安 300時間",
            requiredHours: 300
        )
    ]

    static func benchmarkMultiplierText(targetAge: Int, multiples: Double) -> String {
        let formatted = String(format: "%.1f", multiples)
        return "\(targetAge)歳までのスマホ時間 \(formatted)回分"
    }

    // Step 10: Core Concept ("Goal as Key" + 3 Block Methods)
    static func conceptLine(name: String) -> String {
        "我慢するだけじゃ続かない。\n目標をやり切った証明が、\nスマホを開ける『鍵』になる。"
    }
    static let blockMethodsSectionTitle = "3つの解除方法"
    static let blockMethodsSectionSubtitle = "あとからシーンに合わせていつでも使い分けられます"

    // Step 11 (Now Step 10 of 10): Direct Slide Down to Lock -> Shackle Zoom In -> Home
    static let readyLine = "じゃあ、早速始めよう"
    static let slideToLockGuide = "下にスライドして始める"

    // MARK: - Number Formatting Helpers

    static func formatHours(_ hours: Double) -> String {
        if abs(hours.rounded() - hours) < 0.05 {
            return String(format: "%.0f", hours)
        }
        return String(format: "%.1f", hours)
    }

    static func formatWhole(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return rounded.formatted(.number.grouping(.automatic))
    }

    static func formatOneDecimal(_ value: Double) -> String {
        String(format: "%.1f", value)
    }
}


// MARK: - Shared DeviceActivityReport Context IDs (LockApp <-> LockReport)

enum OnboardingReportContextID {
    static let gap = "com.pork.lockapp.report.gap"
    static let hourly = "com.pork.lockapp.report.hourly"
    static let life = "com.pork.lockapp.report.life"
    static let replacement = "com.pork.lockapp.report.replacement"
}
