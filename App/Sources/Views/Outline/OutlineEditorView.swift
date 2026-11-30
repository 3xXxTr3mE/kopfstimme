import SwiftUI
import KopfstimmeKit

/// Schritt 2: Die vorgeschlagene Gliederung prüfen, umstellen, ergänzen – dann „Los, schreib!“.
struct OutlineEditorView: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline
    @Environment(AppModel.self) private var app
    @State private var confirmOverwrite = false
    @State private var confirmRegenerate = false
    /// Gliederung vor „Neu vorschlagen“ – lokal gemerkt, damit deine Bearbeitung nicht verloren ist.
    @State private var previousOutline: Outline?
    /// Zählt Wiederherstellungen hoch, damit das Formular den getauschten Stand neu lädt.
    @State private var restoreGeneration = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let outline = draft.outline {
                OutlineForm(initial: outline) { updated in
                    draft.outline = updated
                    draft.updatedAt = .now
                }
                .id("\(pipeline.outlineGeneration)-\(restoreGeneration)")
            } else {
                ContentUnavailableView {
                    Label("Noch keine Gliederung", systemImage: "list.bullet.indent")
                } description: {
                    if app.claude == nil {
                        Text("Ich schlage dir aus deinem Briefing eine Struktur vor – dafür erst den Claude-Key in den Einstellungen eintragen.")
                    } else {
                        Text("Ich schlage dir aus deinem Briefing eine Struktur vor.")
                    }
                } actions: {
                    Button("Gliederung vorschlagen") { pipeline.makeOutline() }
                        .buttonStyle(.borderedProminent)
                        .disabled(pipeline.isRunning || app.claude == nil)
                }
                .centeredClearOfFold()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if pipeline.isRunning {
                StreamingIndicator(text: pipeline.progressText) { Announcer.stop(pipeline) }
                    .padding(.top, 6)
            } else if canRestorePrevious {
                restoreBar
                    .padding(.top, 6)
            }
        }
        .onChange(of: draft.id) { previousOutline = nil }
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        // Als Leiste statt Einschub – so blendet der Scroll-Rand den Inhalt unter dem Knopf aus.
        .safeAreaBar(edge: .bottom) {
            if draft.outline != nil {
                bottomBar
            }
        }
    }

    private var bottomBar: some View {
        // Passt beides mit Beschriftung nicht nebeneinander (iPhone, große Schrift), zeigt
        // „Neu vorschlagen“ nur sein Symbol – die Hauptaktion behält ihren Text.
        Group {
            if app.claude == nil {
                // Ohne Key kein toter grauer „Los, schreib!“, sondern der Weg zum Key.
                SettingsJumpButton(title: "Claude-Key eintragen…")
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .help("Einstellungen öffnen – ohne Claude-Key kann ich nicht schreiben")
            } else {
                ViewThatFits(in: .horizontal) {
                    bottomButtons(compact: false)
                    bottomButtons(compact: true)
                }
                .disabled(pipeline.isRunning)
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 12)
        .confirmationDialog("Neue Gliederung vorschlagen?", isPresented: $confirmRegenerate,
                            titleVisibility: .visible) {
            Button("Neu vorschlagen", role: .destructive) {
                previousOutline = draft.outline
                pipeline.makeOutline()
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Claude ersetzt deine aktuelle Gliederung. Deine Fassung kannst du danach zurückholen.")
        }
        .confirmationDialog("Vorhandenen Text überschreiben?", isPresented: $confirmOverwrite,
                            titleVisibility: .visible) {
            Button("Neu schreiben", role: .destructive) { pipeline.writeDraft() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Claude schreibt den Post neu. Deine bisherige Fassung kannst du danach mit „Rückgängig“ zurückholen.")
        }
    }

    private func bottomButtons(compact: Bool) -> some View {
        HStack(spacing: 12) {
            Button {
                confirmRegenerate = true
            } label: {
                Label("Neu vorschlagen", systemImage: "arrow.clockwise")
                    .labelStyle(NeuVorschlagenLabelStyle(compact: compact))
                    .lineLimit(1)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .fixedSize()
            .accessibilityLabel("Neu vorschlagen")
            .help("Claude schlägt eine neue Gliederung vor")

            Button {
                // Es gibt schon Text (z. B. zurück zur Gliederung gesprungen)? Erst fragen.
                if draft.markdown.nonEmpty != nil {
                    confirmOverwrite = true
                } else {
                    pipeline.writeDraft()
                }
            } label: {
                Label("Los, schreib!", systemImage: "pencil.and.scribble")
                    .lineLimit(1)
                    .fixedSize()
                    .frame(maxWidth: 240)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .help("Claude schreibt den Post nach dieser Gliederung")
        }
    }

    /// Nur anbieten, wenn sich die neue Gliederung wirklich von der gemerkten unterscheidet.
    private var canRestorePrevious: Bool {
        guard let previousOutline, let current = draft.outline else { return false }
        return previousOutline != current
    }

    private var restoreBar: some View {
        HStack(spacing: 8) {
            Label("Neue Gliederung", systemImage: "list.bullet.indent")
                .font(.footnote)
            Button {
                withAnimation(reduceMotion ? nil : .default) { restorePrevious() }
            } label: {
                Text("Vorige Gliederung wiederherstellen")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            .accessibilityHint("Tauscht die neue gegen deine vorige Gliederung")
            .help("Deine vorige Gliederung zurückholen")
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .glassEffect(.regular, in: .capsule)
    }

    /// Tauscht: Die vorige Gliederung kommt zurück, die neue bleibt gemerkt (erneut tippen holt sie wieder).
    private func restorePrevious() {
        guard let previous = previousOutline, !pipeline.isRunning else { return }
        previousOutline = draft.outline
        draft.outline = previous
        draft.updatedAt = .now
        restoreGeneration += 1
    }
}

/// Bearbeitet eine lokale Kopie der Gliederung und meldet jede Änderung zurück.
private struct OutlineForm: View {
    @State private var outline: Outline
    let onChange: (Outline) -> Void

    init(initial: Outline, onChange: @escaping (Outline) -> Void) {
        _outline = State(initialValue: initial)
        self.onChange = onChange
    }

    var body: some View {
        Form {
            Section("Arbeitstitel") {
                TextField("Arbeitstitel", text: $outline.title, prompt: Text("Worum geht's?"), axis: .vertical)
                    .font(.headline)
                    .labelsHidden()
            }
            Section("Einstieg") {
                TextField("Einstieg", text: $outline.hook,
                          prompt: Text("Womit holst du die Leser ab?"), axis: .vertical)
                    .labelsHidden()
            }

            // Über IDs statt Index-Bindings: Löschen/Verschieben mit Fokus im Feld darf nicht abstürzen.
            ForEach(outline.sections.map(\.id), id: \.self) { id in
                Section {
                    TextField("Überschrift", text: headingBinding(id), prompt: Text("Überschrift"), axis: .vertical)
                        .font(.headline)
                        .labelsHidden()
                    // TextEditor (Return = neue Zeile, auch auf dem Mac), aber ohne eigene Fläche und Rahmen –
                    // sonst steht eine weiße Box in der grauen Formularzeile.
                    TextEditor(text: pointsBinding(id))
                        .textEditorStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .font(.body)
                        .frame(minHeight: 70)
                        // Text-View rückt den Text um 5 pt ein – an den Feldern darüber ausrichten.
                        .padding(.horizontal, -5)
                        .accessibilityLabel("Punkte für \(section(id)?.heading ?? "Abschnitt")")
                        .accessibilityHint("Ein Punkt pro Zeile")
                } header: {
                    sectionHeader(for: id)
                }
            }

            Section {
                Button {
                    withAnimation {
                        outline.sections.append(Outline.Section(heading: "Neuer Abschnitt", points: []))
                    }
                } label: {
                    Label("Abschnitt hinzufügen", systemImage: "plus")
                }
            }

            Section("Fazit") {
                TextField("Fazit", text: $outline.closing,
                          prompt: Text("Mit welchem Gedanken entlässt du die Leser?"), axis: .vertical)
                    .labelsHidden()
            }
        }
        .formStyle(.grouped)
        .onChange(of: outline) {
            onChange(outline)
        }
    }

    private func section(_ id: UUID) -> Outline.Section? {
        outline.sections.first { $0.id == id }
    }

    /// Schreibt nur, wenn es den Abschnitt (noch) gibt.
    private func updateSection(_ id: UUID, _ change: (inout Outline.Section) -> Void) {
        guard let index = outline.sections.firstIndex(where: { $0.id == id }) else { return }
        change(&outline.sections[index])
    }

    private func headingBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { section(id)?.heading ?? "" },
            set: { value in updateSection(id) { $0.heading = value } }
        )
    }

    /// Punkte als Zeilen in einem Textfeld – robuster als Einzelzeilen mit Index-Bindings.
    private func pointsBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { section(id)?.points.joined(separator: "\n") ?? "" },
            set: { value in updateSection(id) { $0.points = value.components(separatedBy: "\n") } }
        )
    }

    private func sectionHeader(for id: UUID) -> some View {
        let number = (outline.sections.firstIndex { $0.id == id } ?? 0) + 1
        let total = outline.sections.count
        let heading = section(id)?.heading.nonEmpty ?? "Abschnitt \(number)"
        return HStack {
            Text("Abschnitt \(number) von \(total)")
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Menu {
                Button("Nach oben", systemImage: "arrow.up") { move(id, by: -1) }
                    .disabled(outline.sections.first?.id == id)
                Button("Nach unten", systemImage: "arrow.down") { move(id, by: 1) }
                    .disabled(outline.sections.last?.id == id)
                Divider()
                Button("Löschen", systemImage: "trash", role: .destructive) {
                    withAnimation { outline.sections.removeAll { $0.id == id } }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .fixedSize()
            .accessibilityLabel("„\(heading)“ bearbeiten")
            .accessibilityHint("Verschieben oder löschen")
        }
    }

    private func move(_ id: UUID, by offset: Int) {
        guard let index = outline.sections.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard outline.sections.indices.contains(target) else { return }
        withAnimation { outline.sections.swapAt(index, target) }
    }
}

/// Volles Label oder nur Symbol – für die enge Leiste auf dem iPhone.
private struct NeuVorschlagenLabelStyle: LabelStyle {
    let compact: Bool
    func makeBody(configuration: Configuration) -> some View {
        if compact {
            configuration.icon
        } else {
            Label(configuration)
        }
    }
}
