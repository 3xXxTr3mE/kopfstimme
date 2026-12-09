import SwiftUI
import SwiftData
import KopfstimmeKit

/// Erster Start: Einwilligung → Claude-Key → WordPress → Stil lernen. Die Einwilligung ist Pflicht,
/// der Rest jederzeit überspringbar. Mit `consentOnly` nur die Einwilligung (für Bestandsnutzer).
struct OnboardingView: View {
    enum Step: Int, CaseIterable {
        case consent, claude, wordpress, style
    }

    /// Nur den Einwilligungs-Schritt zeigen und danach schließen.
    var consentOnly = false

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("aiConsentGiven") private var aiConsentGiven = false
    @State private var step: Step = .consent
    @State private var styleError: String?
    @State private var dossierPreview: String?
    /// Live: kommt das Dossier per iCloud von einem anderen Gerät an, erscheint es hier sofort.
    @Query private var profiles: [StyleProfile]
    @AccessibilityFocusState private var titleFocused: Bool

    static let privacyURL = URL(string: "https://patrickrathjen.com/kopfstimme-datenschutz.html")!

    var body: some View {
        NavigationStack {
            Form {
                header
                switch step {
                case .consent:
                    consentSection
                case .claude:
                    Section {
                        ClaudeKeyFields { advance() }
                    } footer: {
                        Text("Der Key bleibt in deinem Schlüsselbund und wird nur an Anthropic geschickt.")
                    }
                case .wordpress:
                    Section {
                        WordPressConnectFields { advance() }
                    } footer: {
                        Text("WordPress fragt dich im Browser, ob Kopfstimme ein Anwendungspasswort bekommen darf. Tipp: ein eigener Benutzer mit Rolle Autor reicht.")
                    }
                case .style:
                    styleSection
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Willkommen")
            .toolbar {
                // Ohne Einwilligung geht's nicht weiter – dort zählt nur „Verstanden“.
                if step != .consent {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Überspringen") { finish() }
                        .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(step == .style ? "Fertig" : "Weiter") { advance() }
                        .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                    }
                }
            }
            .animation(reduceMotion ? nil : .snappy, value: step)
            .onAppear {
                if aiConsentGiven || DemoData.isActive, !consentOnly, step == .consent {
                    step = nextStep(after: .consent) ?? .style
                }
            }
            .onChange(of: step) {
                // VoiceOver: nach „Weiter“ auf den Titel des neuen Schritts springen.
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    titleFocused = true
                }
            }
        }
        #if os(macOS)
        // Formular-Sheet in Systemgröße; die Mindestmaße verhindern nur, dass das Form zusammenfällt.
        .frame(minWidth: 480, idealWidth: 540, minHeight: 520, idealHeight: 600)
        .presentationSizing(.form)
        #endif
    }

    private var header: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .symbolRenderingMode(.hierarchical)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.sans(.title2, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                Text(subtitle).foregroundStyle(.secondary)
                if !consentOnly {
                    ProgressView(value: Double(step.rawValue + 1), total: Double(Step.allCases.count))
                        .accessibilityLabel("Schritt \(step.rawValue + 1) von \(Step.allCases.count)")
                }
            }
            .padding(.vertical, 6)
        }
    }

    /// Ein schon vorhandenes Dossier – hier gelernt oder per iCloud vom anderen Gerät gekommen.
    private var existingDossier: StyleDossier? {
        profiles.compactMap(\.dossier).max { $0.version < $1.version }
    }

    private static func preview(_ markdown: String) -> String {
        String(markdown.prefix(600)) + (markdown.count > 600 ? "…" : "")
    }

    private var styleSection: some View {
        Section {
            if let status = app.styleLearningStatus {
                StyleLearningProgressRow(status: status, progress: app.styleLearningProgress)
            } else if let preview = dossierPreview {
                Text(preview)
                    .font(.sans(.callout))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } else if let synced = existingDossier {
                Label {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Dein Stil ist schon da – per iCloud von deinem anderen Gerät.")
                            .font(.sans(.callout, weight: .semibold))
                        Text("Gelernt am \(synced.updatedAt.formatted(date: .abbreviated, time: .shortened)). Du musst nichts weiter tun.")
                            .font(.sans(.footnote))
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "checkmark.icloud")
                        .foregroundStyle(Color.accentColor)
                }
                Text(Self.preview(synced.markdown))
                    .font(.sans(.callout))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if existingDossier != nil, dossierPreview == nil, app.styleLearningStatus == nil {
                // Vorhandenes Dossier: Fertig ist der Hauptweg, neu lernen nur auf Wunsch.
                Button {
                    Task { await learn() }
                } label: {
                    Label("Trotzdem neu lernen", systemImage: "wand.and.sparkles")
                }
                .buttonStyle(.hausschriftBordered)
                .disabled(app.isLearningStyle || app.claude == nil || app.wordpress == nil)
            } else {
                Button {
                    Task { await learn() }
                } label: {
                    Label(dossierPreview == nil ? "Stil lernen" : "Noch mal lernen", systemImage: "wand.and.sparkles")
                }
                .labelStyle(.prominent)
                .buttonStyle(.hausschriftProminent)
                .disabled(app.isLearningStyle || app.claude == nil || app.wordpress == nil)
            }
            if let styleError {
                StatusLabel(styleError)
            }
        } footer: {
            if app.claude == nil || app.wordpress == nil {
                Text("Dafür brauche ich Claude und WordPress – du kannst das später in den Einstellungen unter „Deine Stimme“ nachholen.")
            } else if existingDossier == nil {
                Text("Ich lese bis zu 60 Posts und beschreibe, wie du schreibst. Dauert ein, zwei Minuten.\n\nKopfstimme schon auf einem anderen Gerät eingerichtet? Dann kommt dein Stil per iCloud – das kann ein paar Minuten dauern und erscheint hier von selbst.")
            }
        }
    }

    private var consentSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("Damit Claude für dich schreiben kann, schickt Kopfstimme deine Inhalte an Anthropic – über deinen eigenen API-Key:")
                VStack(alignment: .leading, spacing: 6) {
                    Label("Briefing, Stichpunkte und Gliederung", systemImage: "text.alignleft")
                    Label("Mitschriften deiner Sprachaufnahmen", systemImage: "mic")
                    Label("Fotos und PDFs, die du als Material anhängst", systemImage: "photo.on.rectangle")
                    Label("Inhalte der Links, die du angibst", systemImage: "link")
                    Label("Deine bisherigen Blogposts – zum Lernen deines Stils", systemImage: "doc.text")
                }
                .font(.sans(.callout))
                Text("Anthropic verarbeitet das nach den eigenen API-Bedingungen. Alles andere bleibt auf deinen Geräten, in deiner iCloud und in deinem WordPress.")
                    .font(.sans(.footnote))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            Link(destination: Self.privacyURL) {
                Label("Datenschutzhinweise lesen", systemImage: "hand.raised")
            }
            Button {
                aiConsentGiven = true
                if consentOnly { dismiss() } else { advance() }
            } label: {
                Label("Verstanden – weiter", systemImage: "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .labelStyle(.prominent)
            .buttonStyle(.hausschriftProminent)
            .accessibilityHint("Bestätigt, dass Inhalte zum Schreiben an Anthropic gehen")
        } footer: {
            Text("Ohne diese Zustimmung kann Kopfstimme nicht mit Claude schreiben.")
        }
    }

    private var symbol: String {
        switch step {
        case .consent: "hand.raised"
        case .claude: "key.horizontal"
        case .wordpress: "globe"
        case .style: "wand.and.sparkles"
        }
    }

    private var title: String {
        switch step {
        case .consent: consentOnly ? "Kurz zum Datenschutz" : "Hallo! Kurz zum Datenschutz."
        case .claude: "Erst mal Claude."
        case .wordpress: "Jetzt dein Blog."
        case .style: "Und jetzt: deine Stimme."
        }
    }

    private var subtitle: String {
        switch step {
        case .consent: "Bevor's losgeht: Was geht wohin?"
        case .claude: "Mit deinem API-Key schreibt Claude für dich – in deinem Ton."
        case .wordpress: "Fertige Texte landen als Entwurf in WordPress. Veröffentlicht wird nur, wenn du es sagst."
        case .style: "Ich lerne aus deinen bisherigen Posts, wie du klingst."
        }
    }

    private func advance() {
        guard step != .consent || aiConsentGiven else { return }
        if let next = nextStep(after: step) {
            step = next
        } else {
            finish()
        }
    }

    /// Schritte, die schon erledigt sind (Key und WordPress kommen per iCloud-Schlüsselbund vom anderen
    /// Gerät), werden übersprungen.
    private func nextStep(after current: Step) -> Step? {
        var candidate = Step(rawValue: current.rawValue + 1)
        while let step = candidate {
            switch step {
            case .claude where app.claude != nil, .wordpress where app.wordpress != nil:
                candidate = Step(rawValue: step.rawValue + 1)
            default:
                return step
            }
        }
        return nil
    }

    private func finish() {
        app.finishOnboarding()
        dismiss()
    }

    private func learn() async {
        styleError = nil
        do {
            let profile = StyleProfile.current(in: context)
            try await app.learnStyle(into: profile)
            if let markdown = profile.dossier?.markdown {
                dossierPreview = Self.preview(markdown)
            }
        } catch {
            if !isCancellation(error) { styleError = userMessage(for: error) }
        }
    }
}
