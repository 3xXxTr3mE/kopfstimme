import SwiftUI
import KopfstimmeKit

/// Rechte Spalte (iPad/Mac) bzw. Sheet (iPhone): Titel, Metadaten, SEO, Stil-Check, Kosten und WordPress.
struct InspectorView: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @AppStorage(SettingsKey.sendSEO) private var sendSEO = false

    @State private var showSchedule = false
    @State private var confirmPublishNow = false
    @State private var confirmUpdateLive = false

    var body: some View {
        Form {
            wordpressSection
            titleSection
            Section("Auszug") {
                TextField("Ein, zwei Sätze für die Übersicht", text: $draft.excerpt, axis: .vertical)
                    .lineLimit(2...6)
            }
            Section("Schlagwörter & Kategorie") {
                TextField("Tags, mit Komma getrennt", text: $draft.tagsText, axis: .vertical)
                    .autocorrectionDisabled()
                Picker("Kategorie", selection: $draft.category) {
                    Text("Keine").tag(String?.none)
                    ForEach(app.categories) { Text($0.name).tag(String?.some($0.name)) }
                    if let current = draft.category, !app.categories.contains(where: { $0.name == current }) {
                        Text(current).tag(String?.some(current))
                    }
                }
            }
            seoSection
            critiqueSection
            Section("Kosten") {
                LabeledContent("Claude bisher", value: draft.costUSD, format: .currency(code: "USD"))
                LabeledContent("Wörter", value: MarkdownTools.wordCount(draft.markdown), format: .number)
            }
            aiSection
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showSchedule) {
            ScheduleSheet(blogName: app.blogName) { date in
                pipeline.publish(at: date)
            }
            .measuresDisplayFold()
        }
        .confirmationDialog("Wirklich jetzt auf \(app.blogName) veröffentlichen?",
                            isPresented: $confirmPublishNow, titleVisibility: .visible) {
            Button("Jetzt veröffentlichen", role: .destructive) { pipeline.publish(at: nil) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Der Post ist danach sofort öffentlich sichtbar.")
        }
        .confirmationDialog("Änderungen in den Live-Post übernehmen?",
                            isPresented: $confirmUpdateLive, titleVisibility: .visible) {
            Button("Übernehmen", role: .destructive) { pipeline.updateLive() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Leser sehen die neue Fassung sofort.")
        }
    }

    // MARK: Abschnitte

    private var wordpressSection: some View {
        Section {
            LabeledContent("Status", value: statusText)
            if pipeline.step == .uploading || pipeline.step == .publishing {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(pipeline.progressText).font(.footnote).foregroundStyle(.secondary)
                }
            }
            // Auf dem iPhone liegt der Inspector als Sheet über der Ansicht – Fehler deshalb auch hier zeigen.
            if let message = pipeline.errorMessage {
                StatusLabel(message)
            }

            if draft.phase.isLiveOrScheduled {
                Button("Änderungen übernehmen…", systemImage: "arrow.triangle.2.circlepath") {
                    confirmUpdateLive = true
                }
                .disabled(!canTalkToWordPress)
            } else {
                Button {
                    pipeline.pushDraft()
                } label: {
                    Label(draft.wpPostID == nil ? "Als Entwurf an WordPress" : "Entwurf aktualisieren",
                          systemImage: "paperplane.fill")
                        .frame(maxWidth: .infinity)
                }
                .labelStyle(.prominent)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canTalkToWordPress)
            }

            if let id = draft.wpPostID, let wordpress = app.wordpress {
                Button("In WordPress öffnen", systemImage: "safari") {
                    openURL(wordpress.editorURL(postID: id))
                }
            }

            if draft.phase != .published {
                Button("Planen…", systemImage: "calendar.badge.clock") { showSchedule = true }
                    .disabled(!canTalkToWordPress)
                Button("Jetzt veröffentlichen…", systemImage: "globe", role: .destructive) {
                    confirmPublishNow = true
                }
                .disabled(!canTalkToWordPress)
            }
        } header: {
            Text("WordPress")
        } footer: {
            if app.wordpress == nil {
                Text("Verbinde WordPress in den Einstellungen.")
            }
        }
    }

    private var titleSection: some View {
        Section("Titel") {
            TextField("Titel", text: $draft.title, axis: .vertical)
                .font(.headline)
            let options = draft.titleOptions
            if !options.isEmpty {
                Menu {
                    ForEach(options, id: \.self) { option in
                        Button(option) { draft.title = option }
                    }
                } label: {
                    Label("Andere Vorschläge", systemImage: "text.badge.star")
                }
            }
        }
    }

    private var seoSection: some View {
        Section {
            TextField("Slug", text: $draft.slug)
                .autocorrectionDisabled()
                .disabled(draft.wpPostID != nil)
            counted("SEO-Titel", text: $draft.seoTitle, limit: 60)
            counted("Meta-Beschreibung", text: $draft.metaDescription, limit: 155)
        } header: {
            Text("SEO")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if draft.wpPostID != nil {
                    Text("Der Slug ist fest, sobald der Post in WordPress liegt – Links sollen nicht kaputtgehen.")
                }
                Text(sendSEO ? "SEO-Titel und Beschreibung gehen an Yoast bzw. Rank Math."
                             : "SEO-Titel und Beschreibung werden nur gesendet, wenn du es in den Einstellungen einschaltest (Mini-Plugin nötig).")
            }
        }
    }

    private func counted(_ title: String, text: Binding<String>, limit: Int) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            TextField(title, text: text, axis: .vertical)
                .lineLimit(1...4)
            let isOver = text.wrappedValue.count > limit
            HStack(spacing: 4) {
                if isOver {
                    // Farbe allein reicht nicht: Symbol + kräftiger Text in Primärfarbe.
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
                Text("\(text.wrappedValue.count)/\(limit)")
                    .fontWeight(isOver ? .semibold : .regular)
                    .foregroundStyle(isOver ? Color.primary : Color.secondary)
            }
            .font(.caption2.monospacedDigit())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isOver ? "\(text.wrappedValue.count) von \(limit) Zeichen – zu lang"
                                       : "\(text.wrappedValue.count) von \(limit) Zeichen")
        }
    }

    @ViewBuilder
    private var critiqueSection: some View {
        if let critique = draft.critique {
            Section("Stil-Check") {
                ScoreChips(scores: critique.scores)
                ForEach(critique.issues, id: \.self) { issue in
                    Label(issue, systemImage: "exclamationmark.bubble")
                        .font(.footnote)
                }
            }
        }
    }

    private var aiSection: some View {
        Section {
            Button("Titel, Tags & SEO neu erzeugen", systemImage: "tag") { pipeline.generateMetadata() }
            Button("Stil-Check erneut", systemImage: "checkmark.seal") { pipeline.critique() }
            Button("Aus meinen Korrekturen lernen", systemImage: "graduationcap") { pipeline.learnFromEdits() }
                .disabled(!draft.hasUserEdits)
            if !pipeline.lastLearnings.isEmpty {
                ForEach(pipeline.lastLearnings, id: \.self) { note in
                    Label(note, systemImage: "lightbulb").font(.footnote)
                }
            }
        } header: {
            Text("Claude")
        } footer: {
            Text("Wenn du den Text überarbeitet hast, merke ich mir, was du anders machst.")
        }
        .disabled(pipeline.isRunning || app.claude == nil || draft.markdown.nonEmpty == nil)
    }

    // MARK: Hilfen

    private var canTalkToWordPress: Bool {
        app.wordpress != nil && !pipeline.isRunning && draft.markdown.nonEmpty != nil
    }

    private var statusText: String {
        switch draft.phase {
        case .published:
            return "Live"
        case .scheduled:
            guard let date = draft.scheduledAt else { return "Geplant" }
            return "Geplant für \(date.formatted(date: .abbreviated, time: .shortened))"
        default:
            guard let id = draft.wpPostID else { return "Noch nicht gesendet" }
            return "Entwurf #\(id)"
        }
    }
}

/// Datum wählen und Planung bestätigen.
struct ScheduleSheet: View {
    let blogName: String
    let onConfirm: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now.addingTimeInterval(24 * 60 * 60)
    @State private var confirm = false

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Veröffentlichen am", selection: $date, in: Date.now...,
                           displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.graphical)
            }
            .formStyle(.grouped)
            .navigationTitle("Post planen")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Planen") { confirm = true }
                }
            }
            .confirmationDialog("Am \(date.formatted(date: .long, time: .shortened)) auf \(blogName) veröffentlichen?",
                                isPresented: $confirm, titleVisibility: .visible) {
                Button("Ja, planen") {
                    onConfirm(date)
                    dismiss()
                }
                Button("Abbrechen", role: .cancel) {}
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 480)
        #endif
    }
}
