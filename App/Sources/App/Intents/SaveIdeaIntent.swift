import AppIntents
import Foundation
import SwiftData

/// „Idee speichern“: legt eine neue Idee in der Inbox an, ohne die App zu öffnen.
/// Für Siri, Kurzbefehle und das Teilen-Menü anderer Apps (Text plus optional ein Link).
struct SaveIdeaIntent: AppIntent {
    static let title: LocalizedStringResource = "Idee speichern"
    static let description = IntentDescription("Legt eine neue Blogidee in deiner Ideen-Inbox an – ohne Kopfstimme zu öffnen.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Idee", requestValueDialog: "Was ist deine Idee?")
    var text: String

    @Parameter(title: "Link")
    var url: URL?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$text) als Idee speichern") {
            \.$url
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let transcript = text.trimmed
        guard !transcript.isEmpty else {
            throw $text.needsValueError("Was ist deine Idee?")
        }
        // Derselbe Container wie die Oberfläche – nie ein zweiter CloudKit-Container im Prozess.
        let context = ModelContainerFactory.shared.mainContext
        let draft = Draft.idea(fromTranscript: transcript)
        if let url {
            // Auch in die Gedanken – „Gedanken sortieren“ sieht den Link dann im Zusammenhang.
            draft.appendThoughts(url.absoluteString)
            if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                draft.linksText = url.absoluteString
            } else {
                draft.notes += "\n\n\(url.absoluteString)"
            }
        }
        context.insert(draft)
        try context.save()
        return .result(dialog: "Gespeichert: „\(draft.topic)“ liegt jetzt in deiner Ideen-Inbox.")
    }
}
