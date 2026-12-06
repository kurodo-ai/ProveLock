import Foundation
import LockCore

enum AIJudgeProvider: Equatable, Sendable {
    case gemini(apiKey: String)
    case anthropic(apiKey: String)

    var displayName: String {
        switch self {
        case .gemini: return "Google Gemini"
        case .anthropic: return "Anthropic"
        }
    }

    func makeJudge() -> AIJudge {
        switch self {
        case let .gemini(apiKey):
            return GeminiJudge(apiKey: apiKey)
        case let .anthropic(apiKey):
            return AnthropicJudge(apiKey: apiKey)
        }
    }
}

/// Values injected at build time through `Info.plist` and Part 2 rollout flags.
enum Config {
    /// Flip to `true` once Apple Developer Program approval arrives and
    /// `Family Controls` + `App Groups` entitlements are enabled in `project.yml`.
    static let isPart2ScreenTimeEnabled = true

    /// Canonical App Group identifier derived from the app bundle ID
    /// (falls back to `group.com.pork.lockapp` for extensions).
    static var appGroupIdentifier: String {
        if let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty {
            return "group.\(bundleID)"
        }
        return "group.com.pork.lockapp"
    }

    static var geminiAPIKey: String? {
        resolvedInfoPlistKey("GeminiAPIKey")
    }

    /// The Anthropic API key from `Info.plist` (`AnthropicAPIKey`, filled from
    /// `Secrets.xcconfig`). `nil` when it is empty or the build setting was
    /// never expanded (e.g. a literal `$(ANTHROPIC_API_KEY)`).
    static var anthropicAPIKey: String? {
        resolvedInfoPlistKey("AnthropicAPIKey")
    }

    /// Prefers Gemini when `GEMINI_API_KEY` is configured, falling back to Anthropic.
    static var activeAIJudgeProvider: AIJudgeProvider? {
        if let key = geminiAPIKey {
            return .gemini(apiKey: key)
        }
        if let key = anthropicAPIKey {
            return .anthropic(apiKey: key)
        }
        return nil
    }

    static var activeAIProviderDisplayName: String {
        activeAIJudgeProvider?.displayName ?? "Google Gemini"
    }

    private static func resolvedInfoPlistKey(_ infoKey: String) -> String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: infoKey) as? String else {
            return nil
        }
        let key = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.contains("$(") else { return nil }
        return key
    }
}
