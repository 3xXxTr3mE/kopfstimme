import SwiftUI
import SwiftData
import KopfstimmeKit

/// Das Stil-Dossier: lesen, anpassen, Lernnotizen pflegen, Lieblingsbeispiele markieren, neu lernen.
struct StyleView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query private var profiles: [StyleProfile]

    @State private var editedMarkdown = ""
    @State private var loadedVersion: Int?
    @State private var errorMessage: String?
    /// Stand des Dossiers, auf dem `editedMarkdown` beruht – für ungespeicherte Änderungen.
    @State private var loadedMarkdown = ""
    /// Während du editierst, kam eine neuere Fassung (Stern, Lernnotiz, iCloud).
    @State private var hasNewerVersion = false

    private var profile: StyleProfile? {
        profiles.max { ($0.dossier?.version ?? 0) < ($1.dossier?.version ?? 0) }
    }

    private var dossier: StyleDossier? { profile?.dossier }

    var body: some View {
        Form {
            Group {
                learnSection
                if let dossier {
                    dossierSection(dossier)
                    learningsSection(dossier)
                }
                examplesSection
            }
            #if os(iOS)
            .paperRow()
            #endif
        }
        .formStyle(.grouped)
        #if os(iOS)
        // Wie die Einstellungen davor auf Papier – sonst wechselt der Grund beim Öffnen auf Systemgrau.
        .paperFormBackground()
        #endif
        .readableFormWidth(780)
        .navigationTitle("Deine Stimme")
        .onAppear {
            app.markStyleForRelearnIfNeeded(in: context)
            syncEditor()
        }
        .onChange(of: dossier?.version) { syncEditor() }
        .alert("Hoppla", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Abschnitte

    private var learnSection: some View {
        Section {
            if let status = app.styleLearningStatus {
                StyleLearningProgressRow(status: status, progress: app.styleLearningProgress)
            } else if let dossier {
                if profile?.needsRelearn == true {
                    Label {
                        Text("Neuer Blog – lass Kopfstimme deinen Stil neu lernen")
                            .foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.orange)
                    }
                    .font(.sans(.callout))
                    .accessibilityHint("Tipp unten auf „Stil neu lernen“")
                }
                LabeledContent("Version", value: dossier.version, format: .number)
                LabeledContent("Stand") {
                    Text(dossier.updatedAt, format: .relative(presentation: .named, unitsStyle: .wide))
                }
                LabeledContent("Gelernt aus", value: "\(profile?.postCount ?? 0) Posts")
            } else {
                Text("Noch kein Stil-Dossier. Ich lese deine letzten Posts auf \(app.blogNameDative) und beschreibe, wie du schreibst.")
                    .foregroundStyle(.secondary)
            }
            // Fehlt Claude-Key oder WordPress, nicht nur ausgrauen, sondern den Weg dorthin anbieten.
            ViewThatFits(in: .horizontal) {
                HStack {
                    learnButton
                    Spacer()
                    missingSetupButton
                }
                VStack(alignment: .leading, spacing: 10) {
                    learnButton
                    missingSetupButton
                }
            }
        } header: {
            Text("Dein Stil")
        } footer: {
            if app.claude == nil || app.wordpress == nil {
                Text("Dafür brauche ich den Claude-Key und die WordPress-Verbindung.")
            } else {
                Text("Deine Lernnotizen und Lieblingsbeispiele bleiben beim Neu-Lernen erhalten.")
            }
        }
    }

    private var learnButton: some View {
        Button {
            Task { await learn() }
        } label: {
            Label(dossier == nil ? "Stil lernen" : "Stil neu lernen", systemImage: "wand.and.sparkles")
                .foregroundStyle(Color("OnAccent"))
        }
        .labelStyle(.prominent)
        .buttonStyle(.hausschriftProminent)
        // Global statt lokal: Läuft das Lernen schon (z. B. aus dem Onboarding), bleibt der Knopf aus.
        .disabled(app.isLearningStyle || app.claude == nil || app.wordpress == nil)
    }

    @ViewBuilder
    private var missingSetupButton: some View {
        if app.claude == nil {
            SettingsJumpButton(title: "Claude-Key eintragen…")
        } else if app.wordpress == nil {
            SettingsJumpButton(title: "WordPress verbinden…")
        }
    }

    private func dossierSection(_ dossier: StyleDossier) -> some View {
        Section {
            TextEditor(text: $editedMarkdown)
                .font(.sans(.callout))
                .frame(minHeight: 280)
                .accessibilityLabel("Stil-Dossier")
            if hasNewerVersion {
                Label {
                    Text("Inzwischen gibt es eine neuere Fassung des Leitfadens.")
                        .foregroundStyle(.primary)
                } icon: {
                    Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.orange)
                }
                .font(.sans(.footnote))
                Button("Neue Fassung laden") { loadDossier() }
            }
            if editedMarkdown != loadedMarkdown {
                HStack {
                    Button("Verwerfen") { loadDossier() }
                    Spacer()
                    Button("Speichern") { saveDossier() }
                        .buttonStyle(.hausschriftProminent)
                }
            }
        } header: {
            Text("Leitfaden")
        } footer: {
            Text("Das liest Claude vor jedem Post. Ändere ruhig, was nicht passt.")
        }
    }

    private func learningsSection(_ dossier: StyleDossier) -> some View {
        Section {
            if dossier.learnings.isEmpty {
                Text("Noch nichts gelernt. Überarbeite einen Text und tipp auf „Aus meinen Korrekturen lernen“.")
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(dossier.learnings.enumerated()), id: \.offset) { _, note in
                Label(note, systemImage: "lightbulb")
            }
            .onDelete(perform: deleteLearnings)
        } header: {
            Text("Gelernt aus deinen Korrekturen")
        }
    }

    private var examplesSection: some View {
        Section {
            if app.corpus.isEmpty {
                Text("Noch keine Posts geladen.").foregroundStyle(.secondary)
            }
            ForEach(app.corpus.prefix(25)) { post in
                let isFavorite = dossier?.examplePostIDs.contains(post.id) == true
                Button {
                    toggleFavorite(post.id)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(post.title).foregroundStyle(.primary).lineLimit(2)
                            if let date = post.date {
                                Text(date, format: .dateTime.day().month().year())
                                    .font(.sans(.caption)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .foregroundStyle(isFavorite ? Color.yellow : Color.secondary)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(.plain)
                .disabled(dossier == nil)
                // Ein Umschalter: „Titel, Lieblingsbeispiel, an/aus“.
                .accessibilityLabel(post.title)
                .accessibilityAddTraits(.isToggle)
                .accessibilityValue(Text(isFavorite ? "Lieblingsbeispiel" : "Kein Lieblingsbeispiel"))
                .accessibilityHint(isFavorite ? "Nimmt den Post aus den Lieblingsbeispielen"
                                              : "Markiert den Post als Lieblingsbeispiel, das Claude immer mitliest")
            }
            if app.wordpress != nil {
                Button("Posts neu laden", systemImage: "arrow.clockwise") {
                    Task {
                        do { try await app.refreshCorpus() } catch { errorMessage = userMessage(for: error) }
                    }
                }
            }
        } header: {
            Text("Beispiel-Posts")
        } footer: {
            if let date = app.corpusUpdatedAt {
                Text("\(app.corpus.count) Posts, Stand \(date.formatted(date: .abbreviated, time: .shortened)). Sterne markieren Lieblingsbeispiele, die Claude immer mitliest.")
            } else {
                Text("Sterne markieren Lieblingsbeispiele, die Claude immer mitliest.")
            }
        }
    }

    // MARK: Aktionen

    private func syncEditor() {
        guard let dossier, loadedVersion != dossier.version || editedMarkdown.isEmpty else { return }
        // Ungespeicherte Änderungen nie überschreiben – dann nur Hinweis mit „Neue Fassung laden“.
        if loadedVersion != nil, editedMarkdown != loadedMarkdown {
            if dossier.markdown != loadedMarkdown { hasNewerVersion = true }
            loadedVersion = dossier.version
            return
        }
        loadDossier()
    }

    private func loadDossier() {
        guard let dossier else { return }
        editedMarkdown = dossier.markdown
        loadedMarkdown = dossier.markdown
        loadedVersion = dossier.version
        hasNewerVersion = false
    }

    private func learn() async {
        do {
            try await app.learnStyle(into: profile ?? StyleProfile.current(in: context))
        } catch {
            if !isCancellation(error) { errorMessage = userMessage(for: error) }
        }
    }

    private func update(_ change: (inout StyleDossier) -> Void) {
        guard let profile, var dossier = profile.dossier else { return }
        change(&dossier)
        dossier.version += 1
        dossier.updatedAt = .now
        profile.dossier = dossier
    }

    private func saveDossier() {
        let text = editedMarkdown
        update { $0.markdown = text }
        loadedMarkdown = text
        loadedVersion = dossier?.version
        hasNewerVersion = false
    }

    private func deleteLearnings(at offsets: IndexSet) {
        update { $0.learnings.remove(atOffsets: offsets) }
    }

    private func toggleFavorite(_ id: Int) {
        update { dossier in
            if let index = dossier.examplePostIDs.firstIndex(of: id) {
                dossier.examplePostIDs.remove(at: index)
            } else {
                dossier.examplePostIDs.append(id)
            }
        }
    }
}
