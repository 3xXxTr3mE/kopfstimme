import SwiftUI
import SwiftData
import KopfstimmeKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// „Prüfen“: Zusammenfassung als Chips, Hinweise vor dem Senden, Lesbarkeit, interne Links, Stil- und Faktencheck,
/// „Passt dazu“, Lernen aus Korrekturen und Kosten. Eingebettet im Rand („Claude am Rand“, iPad/Mac/Duo), als Blatt
/// (`ReviewSheet`, iPhone) und als Unterseite von „Veröffentlichen“.
struct ReviewPanel: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    /// Ähnliche eigene Posts für interne Links (lokal per TF-IDF berechnet).
    @State private var relatedPosts: [WPPost] = []
    @State private var copiedPostID: Int?
    #if os(iOS)
    /// iPhone/iPad: Einstellungen als Blatt, um den Claude-Key direkt von hier aus einzutragen.
    @State private var showSettings = false
    #endif

    var body: some View {
        Form {
            Section {
                ReviewChips(draft: draft)
                    .padding(.vertical, 2)
            }
            .paperRow()
            checkSection
            ReadabilitySection(markdown: draft.markdown)
                .paperRow()
            InternalLinksSection(draft: draft, pipeline: pipeline)
                .paperRow()
            critiqueSection
            relatedSection
            learnSection
            Section("Kosten") {
                LabeledContent("Claude bisher", value: draft.costUSD, format: .currency(code: "USD"))
                wordCountRow
            }
            .paperRow()
        }
        .formStyle(.grouped)
        .paperFormBackground()
        .tint(Paper.accent)
        .task(id: relatedQuery) { await loadRelatedPosts(for: relatedQuery) }
        #if os(iOS)
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fertig") { showSettings = false }
                            .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                        }
                    }
            }
        }
        #endif
    }

    // MARK: Abschnitte

    /// Prüfung vor dem Senden – zeigt nur, blockiert nichts.
    private var checkSection: some View {
        Section {
            let issues = draft.publishIssues
            if issues.isEmpty {
                Label("Alles bereit", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .labelStyle(.titleAndIcon)
            } else {
                ForEach(issues) { issue in
                    PublishIssueRow(issue: issue)
                }
            }
        } header: {
            Text("Vor dem Senden")
        } footer: {
            if !draft.publishIssues.isEmpty {
                Text("Nur Hinweise – senden kannst du trotzdem jederzeit.")
            }
        }
        .paperRow()
    }

    /// Stil- und Faktencheck von Claude (Opus): Bewertung, Befunde und eine überarbeitete Fassung.
    private var critiqueSection: some View {
        Section {
            if let critique = draft.critique {
                ScoreChips(scores: critique.scores)
                ForEach(critique.issues, id: \.self) { issue in
                    Label(issue, systemImage: "exclamationmark.bubble")
                        .font(.sans(.footnote))
                }
            }
            if pipeline.step == .critiquing {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(pipeline.progressText).font(.sans(.footnote)).foregroundStyle(.secondary)
                }
            } else if app.claude == nil {
                settingsButton("Claude-Key eintragen…", systemImage: "key",
                               help: "Einstellungen öffnen und den Claude-Key eintragen")
            } else {
                Button(draft.critique == nil ? "Stil- und Faktencheck" : "Stil- und Faktencheck erneut",
                       systemImage: "checkmark.seal") { pipeline.critique() }
                    .disabled(pipeline.isRunning || draft.markdown.nonEmpty == nil)
            }
        } header: {
            Text("Stil- und Faktencheck")
        } footer: {
            Text("Claude bewertet Stimme, Emotion, Aufbau, Fakten und Lesefluss und markiert unbelegte Angaben mit „[TODO: prüfen]“.")
        }
        .paperRow()
    }

    /// „Passt dazu“: ähnliche eigene Posts zum Verlinken.
    @ViewBuilder
    private var relatedSection: some View {
        if !relatedPosts.isEmpty {
            Section {
                ForEach(relatedPosts) { post in
                    RelatedPostRow(post: post, isCopied: copiedPostID == post.id,
                                   onCopy: { copyLink(to: post) },
                                   onOpen: { if let link = post.link { openURL(link) } })
                }
            } header: {
                Text("Passt dazu")
            } footer: {
                Text("Eigene Posts zum gleichen Thema – kopiere den Link als Markdown und füg ihn im Text ein.")
            }
            .paperRow()
        }
    }

    @ViewBuilder
    private var learnSection: some View {
        if app.claude != nil {
            Section {
                Button("Aus meinen Korrekturen lernen", systemImage: "graduationcap") { pipeline.learnFromEdits() }
                    .disabled(pipeline.isRunning || draft.markdown.nonEmpty == nil || !draft.hasUserEdits)
                ForEach(pipeline.lastLearnings, id: \.self) { note in
                    Label(note, systemImage: "lightbulb").font(.sans(.footnote))
                }
            } header: {
                Text("Deine Stimme")
            } footer: {
                Text("Wenn du Claudes Fassung überarbeitet hast, merke ich mir, was du anders machst.")
            }
            .paperRow()
        }
    }

    private var wordCountRow: some View {
        let words = MarkdownTools.wordCount(draft.markdown)
        let minutes = PublishCheck.readingMinutes(words: words)
        return LabeledContent("Wörter") {
            if minutes > 0 {
                Text("\(words.formatted()) · ca. \(minutes) Min. Lesezeit")
            } else {
                Text(words.formatted())
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Weg in die Einstellungen – auf dem Mac das Einstellungsfenster, auf iPhone/iPad als Blatt.
    @ViewBuilder
    private func settingsButton(_ title: String, systemImage: String, help: String) -> some View {
        #if os(macOS)
        SettingsLink {
            Label(title, systemImage: systemImage)
        }
        .help(help)
        #else
        Button(title, systemImage: systemImage) { showSettings = true }
        #endif
    }

    // MARK: Passt dazu

    /// Anfrage für „Passt dazu“: Notizen, ersatzweise Titel und Text.
    private var relatedQuery: RelatedQuery {
        let notes = draft.notes.nonEmpty ?? String(draft.markdown.prefix(6000))
        return RelatedQuery(topic: draft.topic.nonEmpty ?? draft.title, notes: notes,
                            personalMoment: draft.personalMoment, category: draft.category,
                            excludedPostID: draft.wpPostID, corpusCount: app.corpus.count)
    }

    private func loadRelatedPosts(for query: RelatedQuery) async {
        // Entprellen: erst rechnen, wenn eine Weile nicht getippt wurde.
        try? await Task.sleep(for: .milliseconds(800))
        guard !Task.isCancelled else { return }
        let corpus = app.corpus
        guard !corpus.isEmpty, query.hasContent else {
            relatedPosts = []
            return
        }
        // Die Ähnlichkeitssuche läuft lokal ohne API – ohne Claude-Key reicht ein Platzhalter-Client.
        let engine = app.styleEngine
            ?? StyleEngine(client: ClaudeClient(apiKey: ""), author: app.authorProfile)
        let categoryID = query.category.flatMap { name in app.categories.first { $0.name == name }?.id }
        let briefing = Briefing(topic: query.topic, notes: query.notes, personalMoment: query.personalMoment,
                                category: query.category)
        let found = await engine.similarPostsInBackground(to: briefing, in: corpus, count: 6,
                                                          preferredCategoryID: categoryID)
        guard !Task.isCancelled else { return }
        relatedPosts = Array(found.filter { $0.id != query.excludedPostID && $0.link != nil }.prefix(4))
    }

    private func copyLink(to post: WPPost) {
        guard let link = post.link else { return }
        // Eckige Klammern im Titel würden den Markdown-Link zerbrechen.
        let title = post.title
            .replacingOccurrences(of: "[", with: "(")
            .replacingOccurrences(of: "]", with: ")")
        let markdown = "[\(title)](\(link.absoluteString))"
        #if canImport(UIKit)
        UIPasteboard.general.string = markdown
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        #endif
        copiedPostID = post.id
        Task {
            try? await Task.sleep(for: .seconds(2))
            if copiedPostID == post.id { copiedPostID = nil }
        }
    }
}

/// „Prüfen“ als Blatt (iPhone) – präsentiert von der Wurzel, damit es das Auf- und Zuklappen des Duo übersteht.
struct ReviewSheet: View {
    let draftID: UUID
    @Environment(AppModel.self) private var app
    @Environment(RootSelection.self) private var rootSelection
    @Query private var drafts: [Draft]

    var body: some View {
        NavigationStack {
            if let draft = drafts.first(where: { $0.id == draftID }) {
                ReviewPanel(draft: draft, pipeline: app.pipeline(for: draft))
                    .navigationTitle("Prüfen")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fertig") { rootSelection.showsInspector = false }
                            .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                        }
                    }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Paper.ground)
    }
}

/// Eingaben der Ähnlichkeitssuche – als `task(id:)`, damit nur echte Änderungen neu rechnen.
private struct RelatedQuery: Equatable {
    var topic: String
    var notes: String
    var personalMoment: String
    var category: String?
    var excludedPostID: Int?
    var corpusCount: Int

    var hasContent: Bool {
        !(topic + notes + personalMoment).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Ein ähnlicher Post mit „Link kopieren“ und „Im Browser öffnen“.
private struct RelatedPostRow: View {
    let post: WPPost
    let isCopied: Bool
    let onCopy: () -> Void
    let onOpen: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(post.title).font(.sans(.subheadline)).lineLimit(2)
                if let date = post.date {
                    Text(date, format: .dateTime.day().month().year())
                        .font(.sans(.caption))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button(isCopied ? "Kopiert" : "Link kopieren",
                   systemImage: isCopied ? "checkmark" : "link", action: onCopy)
                .help("Markdown-Link kopieren")
            Button("Im Browser öffnen", systemImage: "safari", action: onOpen)
                .help("Im Browser öffnen")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .contextMenu {
            Button("Link kopieren", systemImage: "link", action: onCopy)
            Button("Im Browser öffnen", systemImage: "safari", action: onOpen)
        }
    }
}
