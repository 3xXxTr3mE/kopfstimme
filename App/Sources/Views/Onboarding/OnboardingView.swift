import SwiftUI
import SwiftData
import KopfstimmeKit

/// Erster Start in drei Schritten: Claude-Key → WordPress → Stil lernen. Jederzeit überspringbar.
struct OnboardingView: View {
    enum Step: Int, CaseIterable {
        case claude, wordpress, style
    }

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var step: Step = .claude
    @State private var isLearning = false
    @State private var styleError: String?
    @State private var dossierPreview: String?

    var body: some View {
        NavigationStack {
            Form {
                header
                switch step {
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
                ToolbarItem(placement: .cancellationAction) {
                    Button("Überspringen") { finish() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(step == .style ? "Fertig" : "Weiter") { advance() }
                }
            }
            .animation(.snappy, value: step)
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
                Text(title).font(.title2.bold())
                Text(subtitle).foregroundStyle(.secondary)
                ProgressView(value: Double(step.rawValue + 1), total: Double(Step.allCases.count))
                    .accessibilityLabel("Schritt \(step.rawValue + 1) von \(Step.allCases.count)")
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
            .buttonStyle(.borderedProminent)
            .disabled(isLearning || app.claude == nil || app.wordpress == nil)
            if let styleError {
                Label(styleError, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } footer: {
            if app.claude == nil || app.wordpress == nil {
                Text("Dafür brauche ich Claude und WordPress – du kannst das später im Tab „Stil“ nachholen.")
            } else {
                Text("Ich lese bis zu 60 Posts und beschreibe, wie du schreibst. Dauert ein, zwei Minuten.")
            }
        }
    }

    private var symbol: String {
        switch step {
        case .claude: "key.horizontal"
        case .wordpress: "globe"
        case .style: "wand.and.sparkles"
        }
    }

    private var title: String {
        switch step {
        case .claude: "Hallo! Erst mal Claude."
        case .wordpress: "Jetzt dein Blog."
        case .style: "Und jetzt: deine Stimme."
        }
    }

    private var subtitle: String {
        switch step {
        case .claude: "Mit deinem API-Key schreibt Claude für dich – in deinem Ton."
        case .wordpress: "Fertige Texte landen als Entwurf in WordPress. Veröffentlicht wird nur, wenn du es sagst."
        case .style: "Ich lerne aus deinen bisherigen Posts, wie du klingst."
        }
    }

    private func advance() {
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
