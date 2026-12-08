import SwiftUI
import KopfstimmeKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Rechte Spalte (iPad/Mac) bzw. Sheet (iPhone): Titel, Metadaten, SEO, Stil-Check, Kosten und WordPress.
struct InspectorView: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    /// Newsletter/Mastodon für diesen Post (je Gerät, siehe `PublishOptionsStore`).
    @State private var publishOptions = PublishOptions()

    @State private var showSchedule = false
    @State private var confirmPublishNow = false
    @State private var confirmUpdateLive = false
    /// „Als neuen Post anlegen…“ (Post gehört zu einem anderen Blog bzw. Zuordnung unklar).
    @State private var confirmDetach = false
    /// Ähnliche eigene Posts für interne Links (lokal per TF-IDF berechnet).
    @State private var relatedPosts: [WPPost] = []
    @State private var copiedPostID: Int?
    #if os(iOS)
    /// iPhone/iPad: Einstellungen als Blatt, um WordPress direkt von hier aus zu verbinden.
    @State private var showSettings = false
    #endif

    var body: some View {
        Form {
            checkSection
            wordpressSection
            titleSection
            Section("Auszug") {
                // Der Abschnittstitel ist das Label – sonst setzt macOS den Text als Zeilenlabel links daneben.
                TextField("Auszug", text: $draft.excerpt,
                          prompt: Text("Ein, zwei Sätze für die Übersicht"), axis: .vertical)
                    .lineLimit(2...6)
                    .labelsHidden()
            }
            Section("Schlagwörter & Kategorie") {
                TextField("Schlagwörter", text: $draft.tagsText,
                          prompt: Text("Schlagwörter, mit Komma getrennt"), axis: .vertical)
                    .autocorrectionDisabled()
                    .labelsHidden()
                Picker("Kategorie", selection: $draft.category) {
                    Text("Keine").tag(String?.none)
                    ForEach(app.categories) { Text($0.name).tag(String?.some($0.name)) }
                    if let current = draft.category, !app.categories.contains(where: { $0.name == current }) {
                        Text(current).tag(String?.some(current))
                    }
                }
            }
            seoSection
            distributionSection
            critiqueSection
            ReadabilitySection(markdown: draft.markdown)
            relatedSection
            InternalLinksSection(draft: draft, pipeline: pipeline)
            Section("Kosten") {
                LabeledContent("Claude bisher", value: draft.costUSD, format: .currency(code: "USD"))
                wordCountRow
            }
            aiSection
        }
        .formStyle(.grouped)
        .task(id: relatedQuery) { await loadRelatedPosts(for: relatedQuery) }
        .onAppear { publishOptions = PublishOptionsStore.options(for: draft.id) }
        .onChange(of: draft.id) { publishOptions = PublishOptionsStore.options(for: draft.id) }
        .onChange(of: publishOptions) { PublishOptionsStore.set(publishOptions, for: draft.id) }
        #if os(iOS)
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fertig") { showSettings = false }
                        }
                    }
            }
        }
        #endif
        .sheet(isPresented: $showSchedule) {
            ScheduleSheet(blogName: app.blogNameDative, issues: publishIssues, distribution: distributionSummary) { date in
                pipeline.publish(at: date)
            }
            .measuresDisplayFold()
        }
        .confirmationDialog("Wirklich jetzt auf \(app.blogNameDative) veröffentlichen?",
                            isPresented: $confirmPublishNow, titleVisibility: .visible) {
            Button("Jetzt veröffentlichen", role: .destructive) { pipeline.publish(at: nil) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(publishNowMessage)
        }
        .confirmationDialog("Als neuen Post in \(app.blogName) anlegen?",
                            isPresented: $confirmDetach, titleVisibility: .visible) {
            Button("Als neuen Entwurf anlegen") { pipeline.detachFromOtherBlogAndPush() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(detachMessage)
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

    /// Prüfung vor dem Senden – zeigt nur, blockiert nichts.
    private var checkSection: some View {
        Section {
            let issues = publishIssues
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
            if !publishIssues.isEmpty {
                Text("Nur Hinweise – senden kannst du trotzdem jederzeit.")
            }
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
        }
    }

    private var wordpressSection: some View {
        Section {
            if app.wordpress == nil {
                // Ohne Verbindung: ein klarer Weg statt dreier ausgegrauter Knöpfe.
                if draft.wpPostID != nil || draft.phase.isLiveOrScheduled {
                    LabeledContent("Status", value: statusText)
                }
                connectWordPressButton
            } else {
                connectedWordPressRows
            }
        } header: {
            Text("WordPress")
        } footer: {
            if app.wordpress == nil {
                Text("Danach kannst du den Post als Entwurf senden, planen oder veröffentlichen.")
            }
        }
    }

    private var connectWordPressButton: some View {
        settingsButton("WordPress verbinden…", systemImage: "link",
                       help: "Einstellungen öffnen und WordPress verbinden")
    }

    @ViewBuilder
    private var connectedWordPressRows: some View {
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

        if pipeline.offersDetach {
            Button("Als neuen Post anlegen…", systemImage: "doc.badge.plus") { confirmDetach = true }
                .disabled(!canTalkToWordPress)
        }

        // Die ID gehört zu einem anderen Blog – im verbundenen würde sie einen fremden Post öffnen.
        if let id = draft.wpPostID, let wordpress = app.wordpress, pipeline.otherBlogHost == nil {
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
    }

    private var detachMessage: String {
        let origin = pipeline.otherBlogHost.map { "Der bisherige Post auf \($0)" } ?? "Der bisher verknüpfte Post"
        return "\(origin) bleibt, wie er ist – ich lösche dort nichts. Hier entsteht ein neuer Entwurf, "
            + "Fotos werden neu hochgeladen."
    }

    private var titleSection: some View {
        Section("Titel") {
            TextField("Titel", text: $draft.title, prompt: Text("Titel des Posts"), axis: .vertical)
                .font(.headline)
                .labelsHidden()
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
            VStack(alignment: .leading, spacing: 4) {
                fieldCaption("Slug")
                TextField("Slug", text: $draft.slug, prompt: Text("Leer = automatisch aus dem Titel"))
                    .autocorrectionDisabled()
                    .labelsHidden()
                    .disabled(draft.wpPostID != nil)
            }
            counted("SEO-Titel", prompt: "Leer = wie der Titel", text: $draft.seoTitle, limit: 60)
            counted("Meta-Beschreibung", prompt: "Ein Satz, der in der Suche neugierig macht",
                    text: $draft.metaDescription, limit: 155)
        } header: {
            Text("SEO")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if draft.wpPostID != nil {
                    Text("Der Slug ist fest, sobald der Post in WordPress liegt – Links sollen nicht kaputtgehen.")
                }
                Text(seoFooter)
            }
        }
    }

    private func counted(_ title: String, prompt: String, text: Binding<String>, limit: Int) -> some View {
        let isOver = text.wrappedValue.count > limit
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                fieldCaption(title)
                Spacer(minLength: 8)
                counter(for: text.wrappedValue, limit: limit, isOver: isOver)
            }
            TextField(title, text: text, prompt: Text(prompt), axis: .vertical)
                .lineLimit(1...4)
                .labelsHidden()
        }
    }

    /// Kleine Beschriftung über einem Feld – Feld und Wert stehen darunter linksbündig.
    private func fieldCaption(_ title: String) -> some View {
        Text(title)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    private func counter(for value: String, limit: Int, isOver: Bool) -> some View {
        HStack(spacing: 4) {
            if isOver {
                // Farbe allein reicht nicht: Symbol + kräftiger Text in Primärfarbe.
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
            Text("\(value.count)/\(limit)")
                .fontWeight(isOver ? .semibold : .regular)
                .foregroundStyle(isOver ? Color.primary : Color.secondary)
        }
        .font(.caption2.monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isOver ? "\(value.count) von \(limit) Zeichen – zu lang"
                                   : "\(value.count) von \(limit) Zeichen")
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
            if app.claude == nil {
                // Ohne Key: ein klarer Weg statt dreier ausgegrauter Knöpfe.
                settingsButton("Claude-Key eintragen…", systemImage: "key",
                               help: "Einstellungen öffnen und den Claude-Key eintragen")
            } else {
                Group {
                    Button("Titel, Tags & SEO neu erzeugen", systemImage: "tag") { pipeline.generateMetadata() }
                    Button("Stil-Check erneut", systemImage: "checkmark.seal") { pipeline.critique() }
                    Button("Aus meinen Korrekturen lernen", systemImage: "graduationcap") { pipeline.learnFromEdits() }
                        .disabled(!draft.hasUserEdits)
                }
                .disabled(pipeline.isRunning || draft.markdown.nonEmpty == nil)
                if !pipeline.lastLearnings.isEmpty {
                    ForEach(pipeline.lastLearnings, id: \.self) { note in
                        Label(note, systemImage: "lightbulb").font(.footnote)
                    }
                }
            }
        } header: {
            Text("Claude")
        } footer: {
            if app.claude == nil {
                Text("Mit deinem Key erzeugt Claude Titel, Tags und SEO, prüft den Stil und lernt aus deinen Korrekturen.")
            } else {
                Text("Wenn du den Text überarbeitet hast, merke ich mir, was du anders machst.")
            }
        }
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

    // MARK: Hilfen

    private var publishIssues: [PublishIssue] {
        let images = draft.sortedAttachments.filter { $0.kind == .image }
        return PublishCheck.issues(
            title: draft.title,
            metaDescription: draft.metaDescription,
            excerpt: draft.excerpt,
            slug: draft.slug,
            slugIsLocked: draft.wpPostID != nil,
            categoryCount: draft.category?.nonEmpty == nil ? 0 : 1,
            markdown: MarkdownTools.strippingLeadingTitle(draft.markdown),
            imageAttachmentIDs: images.map(\.id),
            attachmentIDsWithAltText: Set(images.filter { $0.altText.nonEmpty != nil }.map(\.id)),
            targetWords: draft.markdown.nonEmpty == nil ? nil : draft.length.approxWords
        )
    }

    private var seoFooter: String {
        guard let features = app.siteFeatures else {
            return "Ob dein Blog SEO-Titel und Beschreibung annimmt, prüft Kopfstimme beim Verbinden."
        }
        if features.seoTarget != .none {
            return "SEO-Titel und Beschreibung gehen an \(features.seoTarget.displayName)."
        }
        if let plugin = features.unwritableSEOPlugin {
            return "\(plugin) nimmt per REST nichts an – ohne Mini-Plugin bleiben SEO-Titel und Beschreibung hier (siehe Einstellungen)."
        }
        return "Dein Blog nimmt keinen SEO-Titel und keine Meta-Beschreibung an (dafür braucht es Jetpack SEO, Yoast oder Rank Math)."
    }

    /// Newsletter/Mastodon – nur solange der Post noch nicht erschienen ist und der Blog es kann.
    @ViewBuilder
    private var distributionSection: some View {
        if let features = app.siteFeatures, features.supportsNewsletter || features.supportsMastodon,
           draft.phase != .published {
            Section {
                if features.supportsNewsletter {
                    Toggle("An Newsletter-Abonnenten mailen", isOn: $publishOptions.emailSubscribers)
                }
                if features.supportsMastodon {
                    Toggle("Auf Mastodon teilen", isOn: $publishOptions.shareOnMastodon)
                }
            } header: {
                Text("Beim Erscheinen")
            } footer: {
                Text("Passiert einmal, wenn der Post live geht – danach lässt es sich nicht mehr zurückholen.")
            }
        }
    }

    /// Ein Satz für die Bestätigung: was beim Erscheinen zusätzlich passiert.
    private var distributionSummary: String? {
        guard let features = app.siteFeatures else { return nil }
        var parts: [String] = []
        if features.supportsNewsletter {
            parts.append(publishOptions.emailSubscribers ? "geht per Mail an deine Abonnenten"
                                                         : "geht nicht per Mail an Abonnenten")
        }
        if features.supportsMastodon {
            parts.append(publishOptions.shareOnMastodon ? "wird auf Mastodon geteilt" : "wird nicht auf Mastodon geteilt")
        }
        guard !parts.isEmpty else { return nil }
        return "Der Post " + parts.joined(separator: " und ") + "."
    }

    private var publishNowMessage: String {
        var base = "Der Post ist danach sofort öffentlich sichtbar."
        if let distributionSummary { base += " " + distributionSummary }
        let issues = publishIssues
        guard !issues.isEmpty else { return base }
        let list = issues.map { "• \($0.message)" }.joined(separator: "\n")
        return base + "\n\nVorher vielleicht noch ansehen:\n" + list
    }

    /// Anfrage für „Passt dazu“: Briefing, ersatzweise Titel und Text. Ändert sich bei jedem Tastendruck –
    /// `loadRelatedPosts` wartet deshalb kurz, bevor es rechnet.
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

/// Ein Befund der Prüfung: Symbol (nicht nur Farbe) und Text.
private struct PublishIssueRow: View {
    let issue: PublishIssue

    var body: some View {
        Label {
            Text(issue.message).font(.footnote)
        } icon: {
            Image(systemName: issue.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle")
                .foregroundStyle(issue.severity == .warning ? Color.orange : Color.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((issue.severity == .warning ? "Warnung: " : "Hinweis: ") + issue.message)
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
                Text(post.title).font(.subheadline).lineLimit(2)
                if let date = post.date {
                    Text(date, format: .dateTime.day().month().year())
                        .font(.caption)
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

/// Datum wählen und Planung bestätigen.
struct ScheduleSheet: View {
    let blogName: String
    var issues: [PublishIssue] = []
    /// Was beim Erscheinen zusätzlich passiert (Newsletter, Mastodon).
    var distribution: String?
    let onConfirm: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now.addingTimeInterval(24 * 60 * 60)
    @State private var confirm = false

    /// WordPress bzw. die Pipeline lehnen Termine unter zwei Minuten ab – mit etwas Puffer.
    private static var earliest: Date { Date.now.addingTimeInterval(180) }
    private var isTooEarly: Bool { date < Date.now.addingTimeInterval(120) }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Veröffentlichen am", selection: $date, in: Self.earliest...,
                           displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.graphical)
                if !issues.isEmpty {
                    Section {
                        ForEach(issues) { PublishIssueRow(issue: $0) }
                    } header: {
                        Text("Vor dem Senden")
                    } footer: {
                        Text("Nur Hinweise – planen kannst du trotzdem.")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Post planen")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Planen") {
                        if isTooEarly { date = Self.earliest } else { confirm = true }
                    }
                    .disabled(isTooEarly)
                }
            }
            .confirmationDialog("Am \(date.formatted(date: .long, time: .shortened)) auf \(blogName) veröffentlichen?",
                                isPresented: $confirm, titleVisibility: .visible) {
                Button("Ja, planen") {
                    // Der Dialog kann eine Weile offen gestanden haben – Termin dann nachziehen statt scheitern.
                    if isTooEarly {
                        date = Self.earliest
                    } else {
                        onConfirm(date)
                        dismiss()
                    }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                if let distribution { Text(distribution) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 480)
        #endif
    }
}
