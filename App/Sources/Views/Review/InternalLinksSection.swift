import SwiftUI
import KopfstimmeKit

/// „Intern verlinken“: passende eigene Posts mit einer Stelle im Text, die zum Link werden kann.
/// Rechnet lokal (ohne Claude) und entprellt, damit das Tippen flüssig bleibt.
struct InternalLinksSection: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var suggestions: [InternalLinkSuggestion] = []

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
        Group {
            if !suggestions.isEmpty {
                Section {
                    ForEach(suggestions) { suggestion in
                        InternalLinkRow(suggestion: suggestion,
                                        context: Self.context(of: suggestion.anchor, in: draft.markdown),
                                        isDisabled: pipeline.isRunning,
                                        onLink: { link(suggestion) },
                                        onOpen: { openURL(suggestion.url) })
                    }
                } header: {
                    Text("Intern verlinken")
                } footer: {
                    Text("Eigene Posts, die zu einer Stelle in deinem Text passen. „Verlinken“ setzt den Link direkt – „Rückgängig“ nimmt ihn wieder raus.")
                }
            }
        }
        .task(id: query) { await refresh(query) }
    }

    private func refresh(_ query: Query) async {
        try? await Task.sleep(for: .milliseconds(900))
        guard !Task.isCancelled else { return }
        let corpus = app.corpus
        guard !corpus.isEmpty, query.markdown.trimmingCharacters(in: .whitespacesAndNewlines).count > 80 else {
            suggestions = []
            return
        }
        let found = await Task.detached(priority: .utility) {
            InternalLinkSuggester.suggestions(for: query.markdown, title: query.title, corpus: corpus,
                                              excludingPostID: query.excludedPostID, limit: 4)
        }.value
        guard !Task.isCancelled else { return }
        suggestions = found
    }

    private func link(_ suggestion: InternalLinkSuggestion) {
        guard let updated = InternalLinkSuggester.insert(suggestion, into: draft.markdown) else {
            suggestions.removeAll { $0.id == suggestion.id }
            return
        }
        pipeline.applyEdit(updated)
        suggestions.removeAll { $0.id == suggestion.id }
        Announcer.announce("Link auf „\(suggestion.postTitle)“ gesetzt")
    }

    /// Satzausschnitt um die Ankerstelle, der Anker fett.
    static func context(of anchor: String, in markdown: String, radius: Int = 48) -> AttributedString {
        guard let hit = markdown.range(of: anchor) else { return AttributedString(anchor) }
        let lineStart = markdown[..<hit.lowerBound].lastIndex(of: "\n").map { markdown.index(after: $0) }
            ?? markdown.startIndex
        let lineEnd = markdown[hit.upperBound...].firstIndex(of: "\n") ?? markdown.endIndex
        let before = String(markdown[lineStart..<hit.lowerBound])
        let after = String(markdown[hit.upperBound..<lineEnd])
        var head = before
        if before.count > radius {
            let cut = String(before.suffix(radius))
            head = "…" + (cut.firstIndex(of: " ").map { String(cut[cut.index(after: $0)...]) } ?? cut)
        }
        var tail = after
        if after.count > radius {
            let cut = String(after.prefix(radius))
            tail = (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? cut) + "…"
        }
        var result = AttributedString(head)
        var bold = AttributedString(anchor)
        bold.inlinePresentationIntent = .stronglyEmphasized
        bold.foregroundColor = .accentColor
        result += bold
        result += AttributedString(String(tail))
        return result
    }
}

private struct InternalLinkRow: View {
    let suggestion: InternalLinkSuggestion
    let context: AttributedString
    let isDisabled: Bool
    let onLink: () -> Void
    let onOpen: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(suggestion.postTitle)
                    .font(.gotham(.subheadline))
                    .lineLimit(2)
                Text(context)
                    .font(.gotham(.caption))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint("Stelle im Text: \(suggestion.anchor)")
            Spacer(minLength: 0)
            Button("Verlinken", systemImage: "link.badge.plus", action: onLink)
                .disabled(isDisabled)
                .help("„\(suggestion.anchor)“ auf diesen Post verlinken")
            Button("Im Browser öffnen", systemImage: "safari", action: onOpen)
                .help("Im Browser öffnen")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .contextMenu {
            Button("Verlinken", systemImage: "link.badge.plus", action: onLink).disabled(isDisabled)
            Button("Im Browser öffnen", systemImage: "safari", action: onOpen)
        }
    }
}
