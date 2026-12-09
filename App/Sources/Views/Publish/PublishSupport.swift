import SwiftUI
import KopfstimmeKit

// Gemeinsame Bausteine von „Prüfen“ (`ReviewPanel`) und „Veröffentlichen“ (`PublishSheet`).

extension Draft {
    /// Prüfung vor dem Senden – nur Hinweise, blockiert nichts.
    var publishIssues: [PublishIssue] {
        let images = sortedAttachments.filter { $0.kind == .image }
        return PublishCheck.issues(
            title: title,
            metaDescription: metaDescription,
            excerpt: excerpt,
            slug: slug,
            slugIsLocked: wpPostID != nil,
            categoryCount: category?.nonEmpty == nil ? 0 : 1,
            markdown: MarkdownTools.strippingLeadingTitle(markdown),
            imageAttachmentIDs: images.map(\.id),
            attachmentIDsWithAltText: Set(images.filter { $0.altText.nonEmpty != nil }.map(\.id)),
            targetWords: markdown.nonEmpty == nil ? nil : length.approxWords
        )
    }

    /// Status in WordPress in einem Satz.
    var wordpressStatusText: String {
        switch phase {
        case .published:
            return "Live"
        case .scheduled:
            guard let date = scheduledAt else { return "Geplant" }
            return "Geplant für \(date.formatted(date: .abbreviated, time: .shortened))"
        default:
            guard let id = wpPostID else { return "Noch nicht gesendet" }
            return "Entwurf #\(id)"
        }
    }
}

/// Ein Befund der Prüfung: Symbol (nicht nur Farbe) und Text.
struct PublishIssueRow: View {
    let issue: PublishIssue

    var body: some View {
        Label {
            Text(issue.message).font(.sans(.footnote))
        } icon: {
            Image(systemName: issue.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle")
                .foregroundStyle(issue.severity == .warning ? Color.orange : Color.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((issue.severity == .warning ? "Warnung: " : "Hinweis: ") + issue.message)
    }
}

/// Zusammenfassung der Prüfung als Chips: Lesbarkeit, Hinweise, passende interne Links, Stil-Check.
/// Rechnet lokal (ohne Claude) und entprellt.
struct ReviewChips: View {
    let draft: Draft
    @Environment(AppModel.self) private var app
    @State private var analysis: TextAnalysis?
    @State private var linkCount = 0

    private struct Query: Equatable {
        var markdown: String
        var title: String
        var excludedPostID: Int?
        var corpusCount: Int
    }

    private var query: Query {
        Query(markdown: draft.markdown, title: draft.displayTitle, excludedPostID: draft.wpPostID,
              corpusCount: app.corpus.count)
    }

    var body: some View {
        let issues = draft.publishIssues
        FlowLayout(spacing: 6) {
            if let analysis, let score = analysis.fleschScore, let level = analysis.level {
                chip("Lesbarkeit \(level.label) · \(Int(score.rounded()))", tone: level >= .standard ? .good : .warn)
            }
            if issues.isEmpty {
                if draft.markdown.nonEmpty != nil { chip("Alles bereit", tone: .good) }
            } else {
                let warnings = issues.filter { $0.severity == .warning }.count
                chip(issues.count == 1 ? "1 Hinweis" : "\(issues.count) Hinweise", tone: warnings > 0 ? .warn : .neutral)
            }
            if linkCount > 0 {
                chip(linkCount == 1 ? "1 interner Link passt" : "\(linkCount) interne Links passen", tone: .neutral)
            }
            if let critique = draft.critique, !critique.scores.isEmpty {
                let average = Double(critique.scores.values.reduce(0, +)) / Double(critique.scores.count)
                chip("Stil-Check \(average.formatted(.number.precision(.fractionLength(1))))/5",
                     tone: average >= 3.5 ? .good : .warn)
            }
        }
        .task(id: query) { await refresh(query) }
    }

    private enum Tone { case good, warn, neutral }

    private func chip(_ text: String, tone: Tone) -> some View {
        let (fill, ink): (Color, Color) = switch tone {
        case .good: (Color.green.opacity(0.16), Paper.ink)
        case .warn: (Color.orange.opacity(0.18), Paper.ink)
        case .neutral: (Paper.inserted.opacity(0.7), Paper.ink)
        }
        return HStack(spacing: 4) {
            Image(systemName: tone == .good ? "checkmark" : tone == .warn ? "exclamationmark" : "link")
                .font(.sans(.caption2, weight: .bold))
                .accessibilityHidden(true)
            Text(text)
        }
        .font(.sans(.caption))
        .foregroundStyle(ink)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(fill, in: .rect(cornerRadius: 8))
    }

    private func refresh(_ query: Query) async {
        if analysis != nil {
            guard (try? await Task.sleep(for: .milliseconds(700))) != nil else { return }
        }
        let text = query.markdown
        let result = await Self.analyze(text)
        guard !Task.isCancelled else { return }
        analysis = result.isEmpty ? nil : result
        let corpus = app.corpus
        guard !corpus.isEmpty, text.trimmingCharacters(in: .whitespacesAndNewlines).count > 80 else {
            linkCount = 0
            return
        }
        let found = await Self.links(text, title: query.title, corpus: corpus, excluding: query.excludedPostID)
        guard !Task.isCancelled else { return }
        linkCount = found
    }

    @concurrent nonisolated private static func analyze(_ text: String) async -> TextAnalysis {
        TextAnalysis.analyze(markdown: text)
    }

    @concurrent nonisolated private static func links(_ text: String, title: String, corpus: [WPPost],
                                                      excluding id: Int?) async -> Int {
        InternalLinkSuggester.suggestions(for: text, title: title, corpus: corpus, excludingPostID: id, limit: 4).count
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
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Planen") {
                        if isTooEarly { date = Self.earliest } else { confirm = true }
                    }
                    .disabled(isTooEarly)
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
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

extension View {
    /// Papiergrund für Formulare und Listen (Prüfen, Veröffentlichen, Liste).
    func paperFormBackground() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Paper.ground)
    }

    /// Papierkarte als Zeilenhintergrund in gruppierten Formularen/Listen.
    func paperRow() -> some View {
        self.listRowBackground(Paper.card)
    }
}
