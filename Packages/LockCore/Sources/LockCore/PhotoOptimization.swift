import Foundation

/// On-device 0-cost photo quality check run before spending an AI vision API request.
public enum PhotoQualityRejectReason: Equatable, Sendable {
    case tooDark
    case tooBright
    case tooFlat

    public var userMessage: String {
        switch self {
        case .tooDark:
            return "写真が暗すぎるようです。明るい場所で撮り直してください。"
        case .tooBright:
            return "画面が白飛びしています。対象がはっきり写るように撮り直してください。"
        case .tooFlat:
            return "対象が判別できません。ノートや作業場所が写るように少し離して撮ってください。"
        }
    }
}

public enum PhotoQualityGate: Sendable {
    /// Evaluates grayscale luminance samples (0...255), e.g. from a 32x32 downsampled frame.
    /// Returns `nil` when the image has sufficient brightness and visual detail to send to AI.
    public static func evaluate(lumaSamples: [UInt8]) -> PhotoQualityRejectReason? {
        guard !lumaSamples.isEmpty else { return nil }

        let count = Double(lumaSamples.count)
        var sum = 0.0
        for sample in lumaSamples {
            sum += Double(sample)
        }
        let mean = sum / count

        var varianceSum = 0.0
        for sample in lumaSamples {
            let diff = Double(sample) - mean
            varianceSum += diff * diff
        }
        let stdDev = (varianceSum / count).squareRoot()

        if mean < 14.0 {
            return .tooDark
        }
        if mean > 246.0 && stdDev < 10.0 {
            return .tooBright
        }
        if stdDev < 7.5 {
            return .tooFlat
        }
        return nil
    }
}

/// Client-side anti-spam cooldown and daily request budget guard for AI photo verification.
/// Prevents rapid-fire tapping and bounds worst-case daily API cost per user.
public struct PhotoJudgeQuota: Codable, Equatable, Sendable {
    public static let defaultDailyLimit = 20
    public static let defaultCooldownSeconds: TimeInterval = 4
    public static let appGroupDefaultsKey = "provelock.photoJudgeQuota"

    public var day: DayKey
    public var usedCount: Int
    public var lastAttemptAt: Date?

    public enum CheckResult: Equatable, Sendable {
        case allowed(remainingAfterThis: Int)
        case cooldown(remainingSeconds: Int)
        case dailyLimitReached(limit: Int)
    }

    public init(day: DayKey, usedCount: Int = 0, lastAttemptAt: Date? = nil) {
        self.day = day
        self.usedCount = max(0, usedCount)
        self.lastAttemptAt = lastAttemptAt
    }

    public func effectiveUsedCount(for currentDay: DayKey) -> Int {
        day == currentDay ? usedCount : 0
    }

    public func remainingCount(for currentDay: DayKey, dailyLimit: Int = defaultDailyLimit) -> Int {
        max(0, dailyLimit - effectiveUsedCount(for: currentDay))
    }

    public func check(
        for currentDay: DayKey,
        now: Date,
        dailyLimit: Int = defaultDailyLimit,
        cooldownSeconds: TimeInterval = defaultCooldownSeconds
    ) -> CheckResult {
        let used = effectiveUsedCount(for: currentDay)
        if used >= dailyLimit {
            return .dailyLimitReached(limit: dailyLimit)
        }
        if let last = lastAttemptAt, day == currentDay {
            let elapsed = now.timeIntervalSince(last)
            if elapsed >= 0 && elapsed < cooldownSeconds {
                let remaining = max(1, Int(ceil(cooldownSeconds - elapsed)))
                return .cooldown(remainingSeconds: remaining)
            }
        }
        return .allowed(remainingAfterThis: max(0, dailyLimit - used - 1))
    }

    public mutating func recordAttempt(for currentDay: DayKey, now: Date) {
        if day != currentDay {
            day = currentDay
            usedCount = 0
        }
        usedCount += 1
        lastAttemptAt = now
    }
}
