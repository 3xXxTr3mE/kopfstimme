import SwiftUI
import KopfstimmeKit

/// Schritt 2: Die vorgeschlagene Gliederung prüfen, umstellen, ergänzen – dann „Los, schreib!“.
struct OutlineEditorView: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline
    @Environment(AppModel.self) private var app
    @State private var confirmOverwrite = false

    var body: some View {
        Group {
            if let outline = draft.outline {
                OutlineForm(initial: outline) { updated in
                    draft.outline = updated
                    draft.updatedAt = .now
                }
                .id(pipeline.outlineGeneration)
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
            }
        }
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        // Als Leiste statt Einschub – so blendet der Scroll-Rand den Inhalt unter dem Knopf aus.
        .safeAreaBar(edge: .bottom) {
            if draft.outline != nil {
                bottomBar
            }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button {
                pipeline.makeOutline()
            } label: {
                Label("Neu vorschlagen", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.glass)
            .controlSize(.large)

            Button {
                // Es gibt schon Text (z. B. zurück zur Gliederung gesprungen)? Erst fragen.
                if draft.markdown.nonEmpty != nil {
                    confirmOverwrite = true
                } else {
                    pipeline.writeDraft()
                }
            } label: {
                Label("Los, schreib!", systemImage: "pencil.and.scribble")
                    .frame(maxWidth: 240)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .confirmationDialog("Vorhandenen Text überschreiben?", isPresented: $confirmOverwrite,
                                titleVisibility: .visible) {
                Button("Neu schreiben", role: .destructive) { pipeline.writeDraft() }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Claude schreibt den Post neu. Deine bisherige Fassung kannst du danach mit „Rückgängig“ zurückholen.")
            }
        }
        .disabled(pipeline.isRunning || app.claude == nil)
        .padding(.horizontal)
        .padding(.bottom, 12)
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
                TextField("Titel", text: $outline.title, axis: .vertical)
                    .font(.headline)
            }
            Section("Einstieg") {
                TextField("Womit holst du die Leser ab?", text: $outline.hook, axis: .vertical)
            }

            // Über IDs statt Index-Bindings: Löschen/Verschieben mit Fokus im Feld darf nicht abstürzen.
            ForEach(outline.sections.map(\.id), id: \.self) { id in
                Section {
                    TextField("Überschrift", text: headingBinding(id), axis: .vertical)
                        .font(.headline)
                    TextEditor(text: pointsBinding(id))
                        .frame(minHeight: 70)
                        .accessibilityLabel("Punkte für \(section(id)?.heading ?? "Abschnitt")")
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
                TextField("Mit welchem Gedanken entlässt du die Leser?", text: $outline.closing, axis: .vertical)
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
