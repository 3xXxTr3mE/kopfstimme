import SwiftUI
import SwiftData
import KopfstimmeKit

/// Einstellungen: Zugänge, Modelle, Schalter, Kosten, Über.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Query private var drafts: [Draft]
    @AppStorage(SettingsKey.styleCheck) private var styleCheck = true
    @AppStorage(SettingsKey.sendSEO) private var sendSEO = false

    var body: some View {
        Form {
            Section {
                ClaudeKeyFields()
                if app.claude != nil {
                    Button("Key entfernen", role: .destructive) { app.removeClaudeKey() }
                }
            } header: {
                Text("Claude")
            } footer: {
                Text("Der Key liegt nur in deinem Schlüsselbund. Tipp: Setz dir in der Claude Console ein Ausgabenlimit.")
            }

            Section {
                LabeledContent("Schreibt", value: ClaudeModel.sonnet.displayName)
                LabeledContent("Prüft & lernt", value: ClaudeModel.opus.displayName)
                LabeledContent("Titel, Tags & SEO", value: ClaudeModel.haiku.displayName)
            } header: {
                Text("Modelle")
            } footer: {
                Text("Fest eingestellt – jedes Modell macht, was es am besten kann.")
            }

            Section {
                Toggle("Stil-Check nach dem Schreiben", isOn: $styleCheck)
                Toggle("SEO-Felder senden (Mini-Plugin installiert)", isOn: $sendSEO)
            } header: {
                Text("Schreiben")
            } footer: {
                Text("Der Stil-Check lässt Opus den Text gegen deinen Stil prüfen und überarbeiten. SEO-Felder brauchen das Plugin „kopfstimme-seo-fields.php“ in wp-content/mu-plugins.")
            }

            Section {
                WordPressConnectFields()
            } header: {
                Text("WordPress")
            } footer: {
                Text("Kopfstimme nutzt ein Anwendungspasswort, das du in WordPress unter Benutzer → Profil jederzeit widerrufen kannst.")
            }

            Section {
                LabeledContent("Posts, diesen Monat bearbeitet", value: monthlyCost, format: .currency(code: "USD"))
                LabeledContent("Insgesamt", value: totalCost, format: .currency(code: "USD"))
            } header: {
                Text("Kosten")
            } footer: {
                Text("Schätzung aus den Token-Angaben beim Schreiben. Die erste Zeile zählt die gesamten Kosten aller Posts, die du diesen Monat angefasst hast – die genaue Abrechnung steht in der Claude Console.")
            }

            Section("Über") {
                LabeledContent("Version", value: appVersion)
                Link(destination: URL(string: "https://github.com/3xXxTr3mE/kopfstimme")!) {
                    Label("Quellcode auf GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                Text("Kopfstimme schreibt mit dir – veröffentlicht wird nur, wenn du es sagst.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Einstellungen")
    }

    private var monthlyCost: Double {
        drafts
            .filter { Calendar.current.isDate($0.updatedAt, equalTo: .now, toGranularity: .month) }
            .reduce(0) { $0 + $1.costUSD }
    }

    private var totalCost: Double {
        drafts.reduce(0) { $0 + $1.costUSD }
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(version) (\(build))"
    }
}
