import SwiftUI
import KopfstimmeKit

/// „Claude am Rand“ (iPad/Mac, Werkbank): laufende Aktion, offener Vorschlag, Weiter-Karte und Fragen in der
/// rechten Spalte – der Text in der Mitte bleibt frei. Darunter steht „Prüfen“ (`ReviewPanel`).
struct ClaudeMarginView: View {
    let draft: Draft
    let pipeline: DraftPipeline
    let onTell: (TextQuestion) -> Void
    let onType: (TextQuestion) -> Void
    /// Höchsthöhe in der Spalte (der Rest gehört „Prüfen“).
    var maxHeight: CGFloat = .infinity
    @State private var contentHeight: CGFloat?

    /// Gibt es oben etwas zu zeigen? Sonst nur die schmale Kopfzeile (`EmptyHeader`).
    static func hasContent(_ pipeline: DraftPipeline) -> Bool {
        pipeline.isRunning || pipeline.pendingSuggestion != nil || pipeline.continuation != nil
            || !pipeline.textQuestions.isEmpty
    }

    /// Kopfzeile ohne Inhalt: kurzer Hinweis, wo Claudes Fragen und Vorschläge erscheinen.
    struct EmptyHeader: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text("Claude am Rand")
                    .font(Paper.body(.headline))
                    .foregroundStyle(Paper.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Fragen und Vorschläge erscheinen hier, wenn du in der Leiste unter dem Text „Weiter“ oder „Fragen“ tippst.")
                    .font(.gotham(.footnote))
                    .foregroundStyle(Paper.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Claude am Rand")
                    .font(Paper.body(.headline))
                    .foregroundStyle(Paper.ink)
                    .accessibilityAddTraits(.isHeader)

                if pipeline.isRunning {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(pipeline.progressText.nonEmpty ?? "Claude arbeitet…")
                            .font(.gotham(.subheadline))
                            .foregroundStyle(Paper.inkSecondary)
                        Spacer(minLength: 0)
                        Button("Stopp") { Announcer.stop(pipeline) }
                            .buttonStyle(.plain)
                            .font(.gotham(.subheadline, weight: .semibold))
                            .foregroundStyle(Paper.accent)
                    }
                    .paperCard(padding: 12)
                }

                if let suggestion = pipeline.pendingSuggestion {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Vorschlag · \(suggestion.kind.label)").paperLabelStyle()
                        let count = suggestion.review.hunks.count
                        Text(count == 1 ? "1 Änderung im Text markiert." : "\(count) Änderungen im Text markiert.")
                            .font(.gotham(.subheadline))
                            .foregroundStyle(Paper.ink)
                        Text("Tipp eine Änderung an, um sie einzeln zu übernehmen oder zu verwerfen.")
                            .font(.gotham(.footnote))
                            .foregroundStyle(Paper.inkSecondary)
                    }
                    .paperCard(padding: 12)
                }

                if let proposal = pipeline.continuation {
                    ContinuationCard(proposal: proposal, pipeline: pipeline)
                }

                ForEach(pipeline.visibleQuestions) { question in
                    QuestionCard(question: question, pipeline: pipeline, onTell: onTell, onType: onType)
                }

                let deferred = pipeline.textQuestions.filter { pipeline.deferredQuestionIDs.contains($0.id) }
                if !deferred.isEmpty {
                    Text("Später").paperLabelStyle().padding(.top, 4)
                    ForEach(deferred) { question in
                        QuestionCard(question: question, pipeline: pipeline, onTell: onTell, onType: onType,
                                     isDeferred: true)
                    }
                }
            }
            .padding(16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        // So hoch wie der Inhalt, höchstens `maxHeight` – darunter bleibt Platz für „Prüfen“.
        .frame(height: contentHeight.map { min($0, maxHeight) })
        .scrollBounceBehavior(.basedOnSize)
        .background(Paper.margin)
    }
}
