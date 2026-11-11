import Foundation

public enum ClaudeModel: String, Sendable, CaseIterable, Codable {
    case opus = "claude-opus-5-5"      // Analyse & Kritik
    case sonnet = "claude-sonnet-5-5"  // Schreiben
    case haiku = "claude-haiku-5-5"    // Metadaten, Kleinkram

    public var displayName: String {
        switch self {
        case .opus: return "Claude Opus 5.5"
        case .sonnet: return "Claude Sonnet 5.5"
        case .haiku: return "Claude Haiku 5.5"
        }
    }

    /// USD je 1 Mio. Input-Tokens.
    public var inputPricePerMillion: Double {
        switch self {
        case .opus: return 4
        case .sonnet: return 2
        case .haiku: return 0.10
        }
    }

    /// USD je 1 Mio. Output-Tokens.
    public var outputPricePerMillion: Double {
        switch self {
        case .opus: return 20
        case .sonnet: return 10
        case .haiku: return 0.50
        }
    }
}
