import AppIntents
import Foundation
import SwiftData

/// „Gedanke speichern“: legt einen neuen Text an, ohne die App zu öffnen.
/// Für Siri, Kurzbefehle und das Teilen-Menü anderer Apps (Text plus optional ein Link).
/// Der Typname bleibt `SaveIdeaIntent`, damit vorhandene Kurzbefehle weiter funktionieren.
struct SaveIdeaIntent: AppIntent {
    static let title: LocalizedStringResource = "Gedanke speichern"
    static let description = IntentDescription("Legt einen neuen Text in Kopfstimme an – ohne die App zu öffnen.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Gedanke", requestValueDialog: "Was geht dir durch den Kopf?")
    var text: String

    @Parameter(title: "Link")
    var url: URL?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$text) in Kopfstimme speichern") {
            \.$url
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let transcript = text.trimmed
        guard !transcript.isEmpty else {
            throw $text.needsValueError("Was geht dir durch den Kopf?")
        }
        // Derselbe Container wie die Oberfläche – nie ein zweiter CloudKit-Container im Prozess.
        let context = ModelContainerFactory.shared.mainContext
        let draft = Draft.text(fromTranscript: transcript)
        if let url {
            // Web-Links gehören in die Notizen (Claude liest sie dort mit) – nicht zusätzlich in den Text, sonst
            // stünden sie doppelt im Auftrag. Andere Adressen (z. B. Notizen-Links) bleiben im Text.
            if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                draft.linksText = url.absoluteString
            } else {
                draft.markdown += "\n\n\(url.absoluteString)"
            }
        }
        context.insert(draft)
        try context.save()
        return .result(dialog: "Gespeichert: „\(draft.listTitle)“ steht jetzt bei deinen Notizen in Kopfstimme.")
    }
}
