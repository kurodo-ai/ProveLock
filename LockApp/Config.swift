import Foundation
import LockCore

enum AIJudgeProvider: Equatable, Sendable {
    case proxy(endpoint: URL, token: String?)
    case gemini(apiKey: String)

    var displayName: String {
        switch self {
        case .proxy: return "ProveLock AI"
        case .gemini: return "Google Gemini"
        }
    }

    func makeJudge() -> AIJudge {
        switch self {
        case let .proxy(endpoint, token):
            return ProxyPhotoJudge(endpoint: endpoint, clientToken: token)
        case let .gemini(apiKey):
            return GeminiJudge(apiKey: apiKey)
        }
    }
}

/// Values injected at build time through `Info.plist`.
enum Config {
    /// Canonical App Group identifier shared with all extensions.
    static let appGroupIdentifier = AppGroupConfig.identifier

    /// Optional backend proxy URL (preferred for distributed builds so no API key ships in the binary).
    static var photoJudgeProxyURL: URL? {
        guard let raw = resolvedInfoPlistKey("PhotoJudgeProxyURL"),
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            return nil
        }
        return url
    }

    static var photoJudgeProxyToken: String? {
        resolvedInfoPlistKey("PhotoJudgeProxyToken")
    }

    static var geminiAPIKey: String? {
        resolvedInfoPlistKey("GeminiAPIKey")
    }

    /// Prefers backend proxy (`PHOTO_JUDGE_PROXY_URL`) when configured; falls back to direct Gemini
    /// for local personal sideload builds (`GEMINI_API_KEY`).
    static var activeAIJudgeProvider: AIJudgeProvider? {
        if let proxyURL = photoJudgeProxyURL {
            return .proxy(endpoint: proxyURL, token: photoJudgeProxyToken)
        }
        if let key = geminiAPIKey {
            return .gemini(apiKey: key)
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
