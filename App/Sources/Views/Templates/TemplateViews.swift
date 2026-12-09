import SwiftUI
import KopfstimmeKit

// MARK: - Auswahl beim Anlegen

/// „Neuer Post aus Vorlage“: zeigt mitgelieferte und eigene Vorlagen, Tipp wählt aus.
struct TemplatePickerSheet: View {
    let onPick: (BriefingTemplate) -> Void
    @Environment(\.dismiss) private var dismiss
    private let store = TemplateStore.shared

    var body: some View {
        NavigationStack {
            List {
                if !store.customTemplates.isEmpty {
                    Section("Deine Vorlagen") {
                        ForEach(store.customTemplates) { row($0) }
                    }
                }
                Section {
                    ForEach(BriefingTemplate.builtIns) { row($0) }
                } header: {
                    Text("Mitgeliefert")
                } footer: {
                    Text("Eine Vorlage füllt Stichpunkte, Stimmung und Länge vor. Eigene Vorlagen legst du in den Einstellungen an – oder über „Als Vorlage speichern“ in einem Entwurf.")
                }
            }
            .navigationTitle("Aus Vorlage")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 460)
        #endif
    }

    private func row(_ template: BriefingTemplate) -> some View {
        Button {
            onPick(template)
            dismiss()
        } label: {
            TemplateRow(template: template)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Legt einen neuen Post mit dieser Vorlage an")
    }
}

/// Eine Vorlage als Zeile: Symbol, Name, Platzhalter und Eckdaten.
struct TemplateRow: View {
    let template: BriefingTemplate

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: template.symbol)
                .font(.sans(.title3))
                .foregroundStyle(.tint)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(template.name)
                    .font(.sans(.body, weight: .medium))
                Text(template.topicPlaceholder)
                    .font(.sans(.subheadline))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("\(template.mood.label) · \(template.length.label)"
                     + (template.category.map { " · \($0)" } ?? ""))
                    .font(.sans(.caption))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Verwaltung

/// Einstellungen → Vorlagen: eigene bearbeiten, löschen, umsortieren; mitgelieferte als Kopie anpassen.
struct TemplateManagerView: View {
    private let store = TemplateStore.shared
    @State private var editing: BriefingTemplate?
    @State private var pendingDelete: BriefingTemplate?

    var body: some View {
        List {
            Section {
                if store.customTemplates.isEmpty {
                    Text("Noch keine eigenen Vorlagen. Tipp auf „+“ oder speichere einen Entwurf als Vorlage.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.customTemplates) { template in
                    Button { editing = template } label: { TemplateRow(template: template) }
                        .buttonStyle(.plain)
                        .contextMenu { customMenu(template) }
                        .swipeActions {
                            Button("Löschen", systemImage: "trash", role: .destructive) { pendingDelete = template }
                        }
                }
                .onMove { store.move(from: $0, to: $1) }
            } header: {
                Text("Deine Vorlagen")
            } footer: {
                if let error = store.lastError {
                    Text(error).foregroundStyle(.red)
                } else {
                    Text("Eigene Vorlagen liegen nur auf diesem Gerät.")
                }
            }
            Section("Mitgeliefert") {
                ForEach(BriefingTemplate.builtIns) { template in
                    TemplateRow(template: template)
                        .contextMenu {
                            Button("Als eigene Vorlage kopieren", systemImage: "plus.square.on.square") {
                                editing = store.makeCopy(of: template)
                            }
                        }
                        .swipeActions {
                            Button("Kopieren", systemImage: "plus.square.on.square") {
                                editing = store.makeCopy(of: template)
                            }
                            .tint(Paper.accent)
                        }
                }
            }
        }
        .navigationTitle("Vorlagen")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = BriefingTemplate(id: "custom." + UUID().uuidString.lowercased(), name: "",
                                               symbol: BriefingTemplate.defaultSymbol, topicPlaceholder: "",
                                               notesScaffold: "", mood: .begeistert, length: .mittel)
                } label: {
                    Label("Neue Vorlage", systemImage: "plus")
                }
                .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
            }
            #if os(iOS)
            if !store.customTemplates.isEmpty {
                ToolbarItem(placement: .secondaryAction) { EditButton() }
            }
            #endif
        }
        .sheet(item: $editing) { template in
            TemplateEditorView(template: template) { store.save($0) }
        }
        .confirmationDialog("Vorlage löschen?", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible, presenting: pendingDelete) { template in
            Button("„\(template.name)“ löschen", role: .destructive) { store.delete(ids: [template.id]) }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
            Text("Entwürfe, die mit dieser Vorlage entstanden sind, bleiben erhalten.")
        }
    }

    @ViewBuilder
    private func customMenu(_ template: BriefingTemplate) -> some View {
        Button("Bearbeiten", systemImage: "pencil") { editing = template }
        Button("Duplizieren", systemImage: "plus.square.on.square") { store.duplicate(template) }
        Button("Löschen", systemImage: "trash", role: .destructive) { pendingDelete = template }
    }
}

/// Einstellungen (iPhone/iPad): Abschnitt mit Link zur Verwaltung.
struct TemplatesSettingsSection: View {
    private let store = TemplateStore.shared

    var body: some View {
        Section {
            NavigationLink {
                TemplateManagerView()
            } label: {
                LabeledContent {
                    Text("\(store.customTemplates.count) eigene")
                } label: {
                    Label("Vorlagen", systemImage: "doc.on.doc")
                }
            }
        } footer: {
            Text("Vorlagen für wiederkehrende Formate wie Rezension, Reisebericht oder Rückblick.")
        }
    }
}

// MARK: - Bearbeiten

/// Formular für eine eigene Vorlage (neu, bearbeiten, „Als Vorlage speichern“).
struct TemplateEditorView: View {
    @State private var template: BriefingTemplate
    @State private var hintsText: String
    let onSave: (BriefingTemplate) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app

    static let symbols = ["doc.badge.plus", "star.leadinghalf.filled", "airplane.departure", "calendar.badge.clock",
                          "list.number", "brain.head.profile", "list.bullet.rectangle", "person.3.sequence",
                          "camera", "cup.and.saucer", "book", "film", "gamecontroller", "music.note",
                          "fork.knife", "laptopcomputer", "iphone", "figure.walk", "leaf", "heart"]

    init(template: BriefingTemplate, onSave: @escaping (BriefingTemplate) -> Void) {
        _template = State(initialValue: template)
        _hintsText = State(initialValue: template.outlineHints.joined(separator: "\n"))
        self.onSave = onSave
    }

    private var canSave: Bool { !template.name.trimmed.isEmpty }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section("Name") {
                    TextField("z. B. Kaffee-Rezension", text: $template.name)
                    Picker("Symbol", selection: $template.symbol) {
                        ForEach(Self.symbols + (Self.symbols.contains(template.symbol) ? [] : [template.symbol]),
                                id: \.self) { symbol in
                            Label(symbol, systemImage: symbol).labelStyle(.iconOnly).tag(symbol)
                        }
                    }
                }
                Section {
                    TextField("Frage fürs Thema", text: $template.topicPlaceholder)
                } header: {
                    Text("Thema")
                } footer: {
                    Text("Steht in der Vorlagen-Auswahl unter dem Namen – als Erinnerung, worum es in so einem Post geht.")
                }
                Section {
                    TextEditor(text: $template.notesScaffold)
                        .frame(minHeight: 120)
                        .font(.sans(.body))
                } header: {
                    Text("Stichpunkt-Gerüst")
                } footer: {
                    Text("Landet in den Notizen eines neuen Posts – am besten als Liste mit „- “.")
                }
                Section {
                    TextEditor(text: $hintsText)
                        .frame(minHeight: 80)
                } header: {
                    Text("Aufbau-Hinweise")
                } footer: {
                    Text("Eine Zeile je Hinweis, z. B. „Mit dem Fazit beginnen“. Claude berücksichtigt sie beim Gliedern und Schreiben.")
                }
                Section("Rahmen") {
                    Picker("Stimmung", selection: $template.mood) {
                        ForEach(Mood.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                    }
                    Picker("Länge", selection: $template.length) {
                        ForEach(TargetLength.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Kategorie", selection: $template.category) {
                        Text("Keine").tag(String?.none)
                        ForEach(categoryNames, id: \.self) { Text($0).tag(Optional($0)) }
                    }
                }
            }.paperRow() }
            .formStyle(.grouped)
            .paperFormBackground()
            .navigationTitle(template.name.trimmed.isEmpty ? "Neue Vorlage" : template.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        var result = template
                        result.name = template.name.trimmed
                        result.outlineHints = hintsText.split(whereSeparator: \.isNewline)
                            .map { String($0).trimmed }
                            .map { $0.hasPrefix("- ") ? String($0.dropFirst(2)) : $0 }
                            .filter { !$0.isEmpty }
                        result.isBuiltIn = false
                        onSave(result)
                        Announcer.announce("Vorlage „\(result.name)“ gesichert")
                        dismiss()
                    }
                    .disabled(!canSave)
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                }
            }
        }
        .presentationBackground(Paper.ground)
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }

    /// Kategorien aus WordPress plus die aktuell gewählte (falls es sie dort nicht gibt).
    private var categoryNames: [String] {
        var names = app.categories.map(\.name)
        if let current = template.category, !current.isEmpty, !names.contains(current) { names.insert(current, at: 0) }
        return names
    }
}

extension BriefingTemplate {
    /// Vorlage aus einem Entwurf (für „Als Vorlage speichern“): Hinweise aus den Notizen zurückgelesen.
    @MainActor
    static func custom(from draft: Draft) -> BriefingTemplate {
        let briefing = draft.briefing
        return .custom(name: draft.listTitle == "Neuer Post" ? "" : draft.listTitle, symbol: "",
                       from: briefing, outlineHints: outlineHints(in: briefing.notes))
    }
}
