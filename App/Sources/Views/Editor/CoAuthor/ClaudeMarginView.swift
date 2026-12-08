import SwiftUI
import KopfstimmeKit

/// „Claude am Rand“ (iPad/Mac, Werkbank): laufende Aktion, offener Vorschlag, Weiter-Karte und Fragen in der
/// rechten Spalte – der Text in der Mitte bleibt frei. Darunter der Einstieg ins Prüfen.
struct ClaudeMarginView: View {
    let draft: Draft
    let pipeline: DraftPipeline
    let onTell: (TextQuestion) -> Void
    let onType: (TextQuestion) -> Void
    /// Prüfen öffnen (A4 ersetzt das durch das Prüf-Panel).
    let onReview: () -> Void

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
                            .font(.subheadline)
                            .foregroundStyle(Paper.inkSecondary)
                        Spacer(minLength: 0)
                        Button("Stopp") { Announcer.stop(pipeline) }
                            .buttonStyle(.plain)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Paper.accent)
                    }
                    .paperCard(padding: 12)
                }

                if let suggestion = pipeline.pendingSuggestion {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Vorschlag · \(suggestion.kind.label)").paperLabelStyle()
                        let count = suggestion.review.hunks.count
                        Text(count == 1 ? "1 Änderung im Text markiert." : "\(count) Änderungen im Text markiert.")
                            .font(.subheadline)
                            .foregroundStyle(Paper.ink)
                        Text("Tipp eine Änderung an, um sie einzeln zu übernehmen oder zu verwerfen.")
                            .font(.footnote)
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

                if !pipeline.isRunning, pipeline.pendingSuggestion == nil, pipeline.continuation == nil,
                   pipeline.textQuestions.isEmpty {
                    Text("Hier erscheinen Claudes Fragen und Vorschläge, wenn du in der Leiste unter dem Text „Weiter“ oder „Fragen“ tippst.")
                        .font(.footnote)
                        .foregroundStyle(Paper.inkSecondary)
                }

                Divider().padding(.vertical, 4)

                // A4: ReviewPanel – Prüfen (Stil, Fakten, Links, SEO) kommt hierher.
                Button(action: onReview) {
                    Label("Prüfen…", systemImage: "checklist")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Paper.accent)
            }
            .padding(16)
        }
        .background(Paper.margin)
    }
}
