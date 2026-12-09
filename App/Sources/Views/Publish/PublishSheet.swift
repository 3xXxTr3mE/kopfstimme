import SwiftUI
import SwiftData
import KopfstimmeKit

/// „Veröffentlichen“ als Blatt – präsentiert von der Wurzel (`RootSelection.publishDraftID`), damit es das Auf- und
/// Zuklappen des Duo übersteht.
struct PublishSheet: View {
    let draftID: UUID
    @Environment(AppModel.self) private var app
    @Environment(RootSelection.self) private var rootSelection
    @Query private var drafts: [Draft]

    var body: some View {
        NavigationStack {
            if let draft = drafts.first(where: { $0.id == draftID }) {
                PublishForm(draft: draft, pipeline: app.pipeline(for: draft)) {
                    rootSelection.publishDraftID = nil
                }
            } else {
                ContentUnavailableView("Text nicht gefunden", systemImage: "doc.questionmark")
            }
        }
        .presentationBackground(Paper.ground)
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 540, minHeight: 600, idealHeight: 720)
        #else
        // iPad: Das Standard-Formblatt ließ zwischen Prüf-Chips und den drei Aktionsknöpfen kaum Platz für
        // die Angaben – als Seite hat das Formular die volle Höhe. (iPhone: unverändert großes Blatt.)
        .presentationSizing(.page)
        #endif
    }
}

/// Inhalt von „Veröffentlichen“: Prüf-Chips, Angaben zum Beitrag, „Beim Erscheinen“, unten Veröffentlichen, Planen
/// und als Entwurf senden – jeweils mit Bestätigung. Veröffentlicht nie ohne ausdrücklichen Tipp.
struct PublishForm: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline
    let onClose: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Newsletter/Mastodon für diesen Post (je Gerät, siehe `PublishOptionsStore`).
    @State private var publishOptions = PublishOptions()
    @State private var showSchedule = false
    @State private var confirmPublishNow = false
    @State private var confirmUpdateLive = false
    /// „Als neuen Post anlegen…“ (Post gehört zu einem anderen Blog bzw. Zuordnung unklar).
    @State private var confirmDetach = false
    @State private var showsSocialTeasers = false
    /// Phase beim Öffnen – zeigt „Teilen“ hervorgehoben, sobald der Post hier erschienen bzw. geplant wurde.
    @State private var phaseOnOpen: Phase?
    #if os(iOS)
    @State private var showSettings = false
    #endif

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    ReviewPanel(draft: draft, pipeline: pipeline)
                        .navigationTitle("Prüfen")
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Prüfen").font(.sans(.headline))
                            Spacer()
                            Text("Alles ansehen").font(.sans(.subheadline)).foregroundStyle(Paper.accentDeep)
                        }
                        ReviewChips(draft: draft)
                    }
                    .padding(.vertical, 4)
                }
            }
            .paperRow()

            statusSection
            postSection
            distributionSection
            shareSection
        }
        .formStyle(.grouped)
        .paperFormBackground()
        .tint(Paper.accent)
        .navigationTitle("Veröffentlichen")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Schließen", action: onClose)
                .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
        .onAppear {
            publishOptions = PublishOptionsStore.options(for: draft.id)
            if phaseOnOpen == nil { phaseOnOpen = draft.phase }
        }
        .onChange(of: publishOptions) { PublishOptionsStore.set(publishOptions, for: draft.id) }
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
        .sheet(isPresented: $showSchedule) {
            ScheduleSheet(blogName: app.blogNameDative, issues: draft.publishIssues, distribution: distributionSummary) { date in
                pipeline.publish(at: date)
            }
            .measuresDisplayFold()
        }
        .sheet(isPresented: $showsSocialTeasers) {
            SocialTeaserSheet(draft: draft)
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

    /// Status in WordPress, Fortschritt und Fehler – nur, wenn es etwas zu sagen gibt.
    @ViewBuilder
    private var statusSection: some View {
        let isBusy = pipeline.step == .uploading || pipeline.step == .publishing
        if app.wordpress == nil || draft.wpPostID != nil || draft.phase.isLiveOrScheduled || isBusy
            || pipeline.errorMessage != nil || pipeline.offersDetach {
            Section {
                if draft.wpPostID != nil || draft.phase.isLiveOrScheduled {
                    LabeledContent("Status", value: draft.wordpressStatusText)
                }
                if isBusy {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(pipeline.progressText).font(.sans(.footnote)).foregroundStyle(.secondary)
                    }
                }
                if let message = pipeline.errorMessage {
                    StatusLabel(message)
                }
                if app.wordpress == nil {
                    settingsButton("WordPress verbinden…", systemImage: "link",
                                   help: "Einstellungen öffnen und WordPress verbinden")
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
            } header: {
                Text("WordPress")
            } footer: {
                if app.wordpress == nil {
                    Text("Danach kannst du den Post als Entwurf senden, planen oder veröffentlichen.")
                }
            }
            .paperRow()
        }
    }

    private var postSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                fieldCaption(draft.titleOptions.isEmpty ? "Titel"
                             : "Titel · \(draft.titleOptions.count) Vorschläge")
                HStack(alignment: .firstTextBaseline) {
                    TextField("Titel", text: $draft.title, prompt: Text("Titel des Posts"), axis: .vertical)
                        .font(.sans(.title3, weight: .medium))
                        .labelsHidden()
                    if !draft.titleOptions.isEmpty {
                        Menu {
                            ForEach(draft.titleOptions, id: \.self) { option in
                                Button(option) { draft.title = option }
                            }
                        } label: {
                            Label("Andere Vorschläge", systemImage: "text.badge.star")
                                .labelStyle(.iconOnly)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Andere Titelvorschläge")
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                fieldCaption("Auszug")
                TextField("Auszug", text: $draft.excerpt,
                          prompt: Text("Ein, zwei Sätze für die Übersicht"), axis: .vertical)
                    .lineLimit(2...6)
                    .labelsHidden()
            }
            Picker("Kategorie", selection: $draft.category) {
                Text("Keine").tag(String?.none)
                ForEach(app.categories) { Text($0.name).tag(String?.some($0.name)) }
                if let current = draft.category, !app.categories.contains(where: { $0.name == current }) {
                    Text(current).tag(String?.some(current))
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                fieldCaption("Schlagwörter")
                TextField("Schlagwörter", text: $draft.tagsText,
                          prompt: Text("Mit Komma getrennt"), axis: .vertical)
                    .autocorrectionDisabled()
                    .labelsHidden()
            }
            NavigationLink {
                SEODetailView(draft: draft)
            } label: {
                LabeledContent("SEO & Beitragsbild", value: seoSummary)
            }
            if app.claude != nil {
                Button("Titel, Tags & SEO vorschlagen", systemImage: "sparkles") { pipeline.generateMetadata() }
                    .disabled(pipeline.isRunning || draft.markdown.nonEmpty == nil)
                if pipeline.step == .metadata {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(pipeline.progressText).font(.sans(.footnote)).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Beitrag")
        } footer: {
            if app.claude != nil {
                Text("Claude füllt nur leere Felder – was du selbst geschrieben hast, bleibt.")
            }
        }
        .paperRow()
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
            .paperRow()
        }
    }

    /// Nach dem Erscheinen bzw. Planen: Social-Teaser.
    @ViewBuilder
    private var shareSection: some View {
        if draft.phase.isLiveOrScheduled {
            Section {
                Button("Social-Teaser schreiben…", systemImage: "megaphone") { showsSocialTeasers = true }
                    .disabled(draft.markdown.nonEmpty == nil)
            } header: {
                Text("Teilen")
            } footer: {
                if phaseOnOpen.map({ !$0.isLiveOrScheduled }) == true {
                    Text(draft.phase == .published ? "Der Post ist online – kündig ihn an."
                                                   : "Der Post ist geplant – die Ankündigung kannst du schon vorbereiten.")
                }
            }
            .paperRow()
        }
    }

    /// Unten: Veröffentlichen groß, daneben Planen und Entwurf senden – bzw. „Änderungen übernehmen“ bei Live/Geplant.
    private var actionBar: some View {
        VStack(spacing: 8) {
            if draft.phase.isLiveOrScheduled {
                Button {
                    confirmUpdateLive = true
                } label: {
                    Text("Änderungen übernehmen …").frame(maxWidth: .infinity)
                        .foregroundStyle(Color("OnAccent"))
                }
                .buttonStyle(.hausschriftProminent)
                .controlSize(.large)
                .disabled(!canTalkToWordPress)
                if draft.phase == .scheduled {
                    HStack(spacing: 8) {
                        Button {
                            showSchedule = true
                        } label: {
                            Text("Neu planen …").frame(maxWidth: .infinity)
                        }
                        Button {
                            confirmPublishNow = true
                        } label: {
                            Text("Jetzt veröffentlichen …").frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.hausschriftBordered)
                    .controlSize(.large)
                    .disabled(!canTalkToWordPress)
                }
            } else {
                Button {
                    confirmPublishNow = true
                } label: {
                    // „OnAccent“: Weiß auf dem hellen Dunkelmodus-Akzent hätte nur ~2,4:1.
                    Text("Veröffentlichen …").frame(maxWidth: .infinity)
                        .foregroundStyle(Color("OnAccent"))
                }
                .buttonStyle(.hausschriftProminent)
                .controlSize(.large)
                .disabled(!canTalkToWordPress)
                HStack(spacing: 8) {
                    Button {
                        showSchedule = true
                    } label: {
                        Text("Planen …").frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    Button {
                        pipeline.pushDraft()
                    } label: {
                        // Einzeilig (erst bei Bedienungshilfe-Größen zweizeilig), beide Knöpfe gleich hoch.
                        Text(draft.wpPostID == nil ? "Als Entwurf senden" : "Entwurf aktualisieren")
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                // Nebenknöpfe eine Stufe kleiner als „Veröffentlichen“: „Als Entwurf senden“ passt in Alegreya Sans
                // sonst nicht in die halbe iPhone-Breite, und beide Beschriftungen bleiben gleich groß.
                .font(.sans(.callout))
                .fixedSize(horizontal: false, vertical: true)
                .buttonStyle(.hausschriftBordered)
                .controlSize(.large)
                .disabled(!canTalkToWordPress)
            }
        }
        .tint(Paper.accent)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .background(Paper.ground)
    }

    // MARK: Hilfen

    private func fieldCaption(_ title: String) -> some View {
        Text(title)
            .font(.sans(.subheadline))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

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

    private var seoSummary: String {
        let missing = draft.metaDescription.nonEmpty == nil
        if draft.firstImage == nil { return missing ? "offen · ohne Bild" : "ohne Bild" }
        return missing ? "Beschreibung fehlt" : "fertig"
    }

    private var canTalkToWordPress: Bool {
        app.wordpress != nil && !pipeline.isRunning && draft.markdown.nonEmpty != nil
    }

    private var detachMessage: String {
        let origin = pipeline.otherBlogHost.map { "Der bisherige Post auf \($0)" } ?? "Der bisher verknüpfte Post"
        return "\(origin) bleibt, wie er ist – ich lösche dort nichts. Hier entsteht ein neuer Entwurf, "
            + "Fotos werden neu hochgeladen."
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
        let issues = draft.publishIssues
        guard !issues.isEmpty else { return base }
        let list = issues.map { "• \($0.message)" }.joined(separator: "\n")
        return base + "\n\nVorher vielleicht noch ansehen:\n" + list
    }
}

/// Unterseite „SEO & Beitragsbild“: Slug, SEO-Titel, Meta-Beschreibung mit Zählern und das Beitragsbild.
private struct SEODetailView: View {
    @Bindable var draft: Draft
    @Environment(AppModel.self) private var app

    var body: some View {
        Form {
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
            .paperRow()
            Section {
                if let image = draft.firstImage {
                    HStack(spacing: 12) {
                        AttachmentThumb(attachment: image, size: 72)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(image.caption.nonEmpty ?? image.filename).font(.sans(.subheadline)).lineLimit(2)
                            Text(image.altText.nonEmpty.map { "Alt-Text: \($0)" } ?? "Noch ohne Alt-Text")
                                .font(.sans(.caption))
                                .foregroundStyle(image.altText.nonEmpty == nil ? Color.orange : Color.secondary)
                                .lineLimit(3)
                        }
                    }
                } else {
                    Text("Kein Foto – der Post erscheint ohne Beitragsbild.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Beitragsbild")
            } footer: {
                Text("Das erste Foto wird Beitragsbild. Reihenfolge und Alt-Texte änderst du in den Notizen zum Text unter „Fotos“.")
            }
            .paperRow()
        }
        .formStyle(.grouped)
        .paperFormBackground()
        .navigationTitle("SEO & Beitragsbild")
    }

    private func fieldCaption(_ title: String) -> some View {
        Text(title)
            .font(.sans(.subheadline))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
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

    private func counter(for value: String, limit: Int, isOver: Bool) -> some View {
        HStack(spacing: 4) {
            if isOver {
                // Farbe allein reicht nicht: Symbol + kräftiger Text in Primärfarbe.
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
            Text("\(value.count)/\(limit)")
                .font(.sans(.caption2, weight: isOver ? .medium : .regular).monospacedDigit())
                .foregroundStyle(isOver ? Color.primary : Color.secondary)
        }
        .font(.sans(.caption2).monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isOver ? "\(value.count) von \(limit) Zeichen – zu lang"
                                   : "\(value.count) von \(limit) Zeichen")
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
}
