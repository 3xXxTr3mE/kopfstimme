import SwiftUI
import KopfstimmeKit

/// Schritt 1: Worum geht's, wie fühlt es sich an, welches Material gibt's?
struct BriefingView: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline
    @Environment(AppModel.self) private var app

    var body: some View {
        Form {
            if app.claude == nil {
                // Als Formularzeile statt über dem Knopf – schwebend überdeckte der Hinweis den Inhalt.
                Section {
                    Label("Für Vorschläge erst den Claude-Key in den Einstellungen eintragen.",
                          systemImage: "key")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                TextField("Worüber willst du schreiben?", text: $draft.topic, axis: .vertical)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1...3)
            } header: {
                Text("Thema")
            }

            Section {
                TextEditor(text: $draft.notes)
                    .frame(minHeight: 120)
                    .accessibilityLabel("Stichpunkte")
                VoiceCaptureButton(title: "Stichpunkte einsprechen") { text in
                    draft.notes = draft.notes.appendingVoiceText(text)
                    draft.updatedAt = .now
                }
                .offersCleanup()
            } header: {
                Text("Stichpunkte")
            } footer: {
                Text("Alles, was dir einfällt – gern unsortiert. Oder sprich es einfach ein.")
            }

            Section("Stimmung") {
                MoodChips(selection: $draft.mood)
            }

            Section("Länge") {
                Picker("Länge", selection: $draft.length) {
                    ForEach(TargetLength.allCases) { length in
                        Text(length.label).tag(length)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Section {
                TextEditor(text: $draft.personalMoment)
                    .frame(minHeight: 90)
                    .accessibilityLabel("Was hat das mit dir gemacht?")
                VoiceCaptureButton(title: "Moment einsprechen") { text in
                    draft.personalMoment = draft.personalMoment.appendingVoiceText(text)
                    draft.updatedAt = .now
                }
            } header: {
                Text("Was hat das mit dir gemacht?")
            } footer: {
                Text("Der persönliche Moment macht den Post zu deinem.")
            }

            Section {
                TextEditor(text: $draft.linksText)
                    .font(.callout.monospaced())
                    .frame(minHeight: 60)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Links")
            } header: {
                Text("Links")
            } footer: {
                Text("Ein Link pro Zeile – ich lese sie mit.")
            }

            Section("Kategorie") {
                Picker("Kategorie", selection: $draft.category) {
                    Text("Lass Claude entscheiden").tag(String?.none)
                    ForEach(app.categories) { term in
                        Text(term.name).tag(String?.some(term.name))
                    }
                    if let current = draft.category, !app.categories.contains(where: { $0.name == current }) {
                        Text(current).tag(String?.some(current))
                    }
                }
            }

            MaterialSection(draft: draft)
        }
        .formStyle(.grouped)
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        // Als Leiste statt Einschub – so blendet der Scroll-Rand den Inhalt unter dem Knopf aus.
        .safeAreaBar(edge: .bottom) {
            primaryButton
        }
    }

    private var canStart: Bool {
        draft.topic.nonEmpty != nil && app.claude != nil && !pipeline.isRunning
    }

    private var primaryButton: some View {
        VStack(spacing: 8) {
            Button {
                pipeline.makeOutline()
            } label: {
                Label(pipeline.step == .outlining ? "Denke nach…" : "Gliederung vorschlagen",
                      systemImage: "list.bullet.indent")
                    .frame(maxWidth: 360)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(!canStart)
        }
        .padding(.horizontal)
        .padding(.bottom, 12)
    }
}
