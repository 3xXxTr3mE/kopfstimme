import Foundation
import KopfstimmeKit

/// Optionaler „Aufräumen“-Schritt: Haiku macht aus gesprochenem Text knappe Stichpunkte.
enum VoiceCleanup {
    static let instruction = """
        Mach aus diesem gesprochenen Text knappe Stichpunkte, erfinde nichts, behalte persönliche Gefühle wörtlich.
        Antworte nur mit den Stichpunkten, einer pro Zeile, jeweils mit „- “ am Anfang. Kein Vorwort, kein Fazit.
        """

    /// Liefert bei jedem Fehler den unveränderten Text zurück – das Gesagte geht nie verloren.
    static func bulletPoints(from transcript: String, using claude: ClaudeClient) async -> String {
        let request = MessagesRequest(
            model: .haiku,
            maxTokens: 2_000,
            system: [.text(instruction)],
            messages: [.user(transcript)],
            temperature: 0.2
        )
        do {
            let response = try await claude.send(request)
            let cleaned = response.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.isEmpty ? transcript : cleaned
        } catch {
            return transcript
        }
    }
}
