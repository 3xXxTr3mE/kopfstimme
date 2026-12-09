import SwiftUI
import KopfstimmeKit

/// „Notizen zum Text“: einklappbarer Bereich über der Schreibfläche mit allem, was früher das Briefing war –
/// Gedanken (tippen, einsprechen), offene Rückfragen, Angaben (Thema, Moment, Stimmung, Länge, Links, Kategorie),
/// Fotos und PDFs und ggf. eine alte Gliederung. Claude liest das bei jeder Aktion mit.
/// Ist der Text noch leer und gibt es Notizen, bietet ein Banner „Aus Notizen anfangen“ an.
struct NotesPanel: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline
    /// Höchsthöhe des aufgeklappten Bereichs – der Text darunter soll sichtbar bleiben.
    var maxExpandedHeight: CGFloat
    /// „Ganz schreiben“ – der Aufrufer fragt nach, falls schon Text da ist.
    var onWrite: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var thoughtsFocused: Bool
    /// Je Gerät gemerkt: Wer die Angaben lieber selbst ausfüllt, hat sie gleich offen.
    @AppStorage("briefingDetailsExpanded") private var detailsExpanded = false
    /// Auf-/Zugeklappt je Text (lokal, kein CloudKit-Feld) – siehe `NotesPanelState`.
    @AppStorage(NotesPanelState.storageKey) private var storedState = ""

    private var isExpanded: Bool {
        NotesPanelState.isExpanded(draft: draft, stored: storedState)
    }

    private func setExpanded(_ expanded: Bool) {
        storedState = NotesPanelState.setting(expanded, for: draft.id, in: storedState)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if isExpanded {
                Divider()
                // Auf Lesebreite wie das Manuskript darunter (Kartenkanten fluchten mit dem Titel) und auf
                // Papierkarten statt weißer Systemzeilen.
                Form { sections.paperRow() }
                    .formStyle(.grouped)
                    .scrollContentBackground(.hidden)
                    .frame(maxWidth: 638) // 620 + Formular-Einzug (iPad ~9 pt je Seite)
                    .frame(maxWidth: .infinity)
                    .frame(maxHeight: maxExpandedHeight)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if showsStartBanner {
                startBanner
            }
        }
        .background(isExpanded ? Paper.margin : Paper.ground)
        .animation(reduceMotion ? nil : .snappy, value: isExpanded)
    }

    // MARK: Kopfzeile

    /// Kleine graue Zeile „▸ Notizen · nachdenklich · 2 Fotos“ – rechts Stand und Wortzahl.
    private var header: some View {
        Button {
            setExpanded(!isExpanded)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.sans(.caption2, weight: .bold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .accessibilityHidden(true)
                Text(isExpanded || summary == nil ? "Notizen" : "Notizen · \(summary ?? "")")
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                Spacer(minLength: 8)
                if !dynamicTypeSize.isAccessibilitySize, let status = statusText {
                    Text(status)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            .font(.sans(.footnote))
            .foregroundStyle(Paper.inkSecondary)
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Notizen zum Text")
        .accessibilityValue(isExpanded ? "aufgeklappt" : (summary ?? "leer"))
        .accessibilityHint("Gedanken, Thema, Stimmung, Links und Fotos, die Claude mitliest")
    }

    /// „In Arbeit · 214 W.“
    private var statusText: String? {
        let words = MarkdownTools.wordCount(draft.markdown)
        guard words > 0 else { return nil }
        return "\(draft.phase.label) · \(words) W."
    }

    /// „Thema · Stimmung · 2 Links · 3 Fotos“ – nur, was es gibt.
    private var summary: String? {
        var parts: [String] = []
        if let topic = draft.topic.nonEmpty { parts.append(topic) }
        if draft.thoughts.nonEmpty != nil { parts.append("Gedanken") }
        if !draft.openQuestions.isEmpty {
            parts.append(draft.openQuestions.count == 1 ? "1 Rückfrage" : "\(draft.openQuestions.count) Rückfragen")
        }
        // Die Standard-Stimmung zählt erst, wenn du (oder das Sortieren) sie bewusst gesetzt hast.
        if draft.moodRaw != Mood.begeistert.rawValue || draft.userSetBriefingFields.contains(.mood) {
            parts.append(draft.mood.label)
        }
        let links = draft.linksText.split(whereSeparator: \.isNewline).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        if links > 0 { parts.append(links == 1 ? "1 Link" : "\(links) Links") }
        let attachments = draft.sortedAttachments
        let photos = attachments.filter { $0.kind == .image }.count
        let pdfs = attachments.count - photos
        if photos > 0 { parts.append(photos == 1 ? "1 Foto" : "\(photos) Fotos") }
        if pdfs > 0 { parts.append(pdfs == 1 ? "1 PDF" : "\(pdfs) PDFs") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Inhalt

    @ViewBuilder
    private var sections: some View {
        ThoughtDumpSection(draft: draft, pipeline: pipeline, canUseClaude: hasClaude, isFocused: $thoughtsFocused)

        if let extraction = draft.extraction {
            ExtractionSummary(draft: draft, extraction: extraction)
        }

        if !draft.openQuestions.isEmpty {
            FollowUpQuestionsSection(draft: draft)
        }

        MaterialSection(draft: draft)

        BriefingDetailsSections(draft: draft, isExpanded: $detailsExpanded)

        if let outline = draft.outline {
            Section {
                Text(Self.outlineText(outline))
                    .font(.sans(.callout))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } header: {
                Text("Frühere Gliederung")
            } footer: {
                Text("Nur zum Nachlesen – Claude nutzt sie beim „Ganz schreiben“.")
            }
        }
    }

    static func outlineText(_ outline: Outline) -> String {
        var lines: [String] = []
        if let title = outline.title.nonEmpty { lines.append(title) }
        for section in outline.sections {
            lines.append("• \(section.heading)")
            lines.append(contentsOf: section.points.map { "   – \($0)" })
        }
        return lines.joined(separator: "\n")
    }

    // MARK: „Aus Notizen anfangen“

    /// Claude-Key vorhanden? Im Demo-Modus mit `-demoClaude YES` so tun, als ob – nur für Screenshots.
    private var hasClaude: Bool {
        if app.claude != nil { return true }
        #if DEBUG
        return DemoData.isActive && UserDefaults.standard.bool(forKey: "demoClaude")
        #else
        return false
        #endif
    }

    private var showsStartBanner: Bool {
        draft.markdown.nonEmpty == nil && draft.hasNotesMaterial && pipeline.isInBriefingStage && !pipeline.isRunning
    }

    private var startBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Aus Notizen anfangen", systemImage: "sparkles")
                .font(.sans(.subheadline, weight: .semibold))
            Text(hasClaude
                 ? "Lass Claude deine Gedanken sortieren und nachfragen – oder gleich einen ersten Text schreiben. Du kannst auch einfach selbst loslegen."
                 : "Mit einem Claude-Key sortiert Claude deine Notizen oder schreibt einen ersten Text daraus.")
                .font(.sans(.callout))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if hasClaude {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { startButtons }
                    VStack(alignment: .leading, spacing: 8) { startButtons }
                }
            } else {
                SettingsJumpButton(title: "Claude-Key eintragen…")
                    .buttonStyle(.hausschriftBordered)
            }
        }
        .frame(maxWidth: 620, alignment: .leading)
        .padding(16)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var startButtons: some View {
        if draft.hasUnsortedThoughts {
            Button {
                pipeline.sortThoughts()
            } label: {
                Label("Gedanken sortieren", systemImage: "arrow.up.arrow.down")
                    .lineLimit(1)
            }
            .buttonStyle(.hausschriftBordered)
            .help("Macht aus deinen Gedanken Angaben und stellt kurze Rückfragen (⇧⌘K)")
        }
        Button(action: onWrite) {
            Label("Ganz schreiben", systemImage: "wand.and.sparkles")
                .lineLimit(1)
                .foregroundStyle(Color("OnAccent"))
        }
        .buttonStyle(.hausschriftProminent)
        .help("Claude schreibt aus deinen Notizen einen ersten Text (⌘↩)")
    }
}

/// Auf-/Zugeklappt je Text, als kleines JSON in den UserDefaults (lokal je Gerät).
/// Ohne Eintrag gilt: aufgeklappt, solange der Text leer ist und es Notizen gibt – alte Ideen und Briefings
/// zeigen so gleich, was in ihnen steckt. `-demoNotes YES` klappt alle auf.
enum NotesPanelState {
    static let storageKey = "notesPanel.expanded"
    private static let limit = 200

    @MainActor
    static func isExpanded(draft: Draft, stored: String) -> Bool {
        if DemoData.showsNotes { return true }
        if let value = decode(stored)[draft.id.uuidString] { return value }
        return draft.markdown.nonEmpty == nil && draft.hasNotesMaterial
    }

    /// Ein Eintrag mit Zeitpunkt – damit beim Kürzen die *ältesten* gehen, nicht zufällige (Dictionary-Reihenfolge).
    struct Entry: Codable {
        var expanded: Bool
        var at: Double
    }

    static func setting(_ expanded: Bool, for id: UUID, in stored: String, now: Date = .now) -> String {
        var map = entries(stored)
        map[id.uuidString] = Entry(expanded: expanded, at: now.timeIntervalSinceReferenceDate)
        // Nicht unbegrenzt wachsen lassen: die zuletzt geänderten behalten (der gerade gesetzte ist immer dabei).
        if map.count > limit {
            let kept = map.sorted { $0.value.at > $1.value.at }.prefix(limit)
            map = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        guard let data = try? JSONEncoder().encode(map) else { return stored }
        return String(decoding: data, as: UTF8.self)
    }

    static func decode(_ stored: String) -> [String: Bool] {
        entries(stored).mapValues(\.expanded)
    }

    /// Liest das aktuelle Format und das frühere (`[String: Bool]` ohne Zeitpunkt – gilt dann als alt).
    static func entries(_ stored: String) -> [String: Entry] {
        guard let data = stored.data(using: .utf8) else { return [:] }
        if let map = try? JSONDecoder().decode([String: Entry].self, from: data) { return map }
        if let old = try? JSONDecoder().decode([String: Bool].self, from: data) {
            return old.mapValues { Entry(expanded: $0, at: 0) }
        }
        return [:]
    }
}
