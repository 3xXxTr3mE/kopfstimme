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
    @State private var isLearning = false
    @State private var styleError: String?
    @State private var dossierPreview: String?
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
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(step == .style ? "Fertig" : "Weiter") { advance() }
                    }
                }
            }
            .animation(reduceMotion ? nil : .snappy, value: step)
            .onAppear {
                if aiConsentGiven || DemoData.isActive, !consentOnly, step == .consent { step = .claude }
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
        .frame(minWidth: 520, minHeight: 560)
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
                    .font(.title2.bold())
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

    private var styleSection: some View {
        Section {
            if let status = app.styleLearningStatus {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(status)
                }
            } else if let preview = dossierPreview {
                Text(preview)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Button {
                Task { await learn() }
            } label: {
                Label(dossierPreview == nil ? "Stil lernen" : "Noch mal lernen", systemImage: "wand.and.sparkles")
            }
            .labelStyle(.prominent)
            .buttonStyle(.borderedProminent)
            .disabled(isLearning || app.claude == nil || app.wordpress == nil)
            if let styleError {
                StatusLabel(styleError)
            }
        } footer: {
            if app.claude == nil || app.wordpress == nil {
                Text("Dafür brauche ich Claude und WordPress – du kannst das später im Tab „Stil“ nachholen.")
            } else {
                Text("Ich lese bis zu 60 Posts und beschreibe, wie du schreibst. Dauert ein, zwei Minuten.")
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
                .font(.callout)
                Text("Anthropic verarbeitet das nach den eigenen API-Bedingungen. Alles andere bleibt auf deinen Geräten, in deiner iCloud und in deinem WordPress.")
                    .font(.footnote)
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
            .buttonStyle(.borderedProminent)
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
        if let next = Step(rawValue: step.rawValue + 1) {
            step = next
        } else {
            finish()
        }
    }

    private func finish() {
        app.finishOnboarding()
        dismiss()
    }

    private func learn() async {
        isLearning = true
        styleError = nil
        defer { isLearning = false }
        do {
            let profile = StyleProfile.current(in: context)
            try await app.learnStyle(into: profile)
            if let markdown = profile.dossier?.markdown {
                dossierPreview = String(markdown.prefix(600)) + (markdown.count > 600 ? "…" : "")
            }
        } catch {
            if !isCancellation(error) { styleError = userMessage(for: error) }
        }
    }
}
