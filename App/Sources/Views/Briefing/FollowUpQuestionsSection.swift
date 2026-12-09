import SwiftUI
import KopfstimmeKit

/// „Kurze Rückfragen“ nach dem Sortieren: je Frage ein Feld (tippen oder einsprechen), Antworten oder Verwerfen.
struct FollowUpQuestionsSection: View {
    @Bindable var draft: Draft

    var body: some View {
        Section {
            ForEach(draft.openQuestions) { question in
                FollowUpQuestionRow(question: question) { answer in
                    draft.answer(question, with: answer)
                    draft.updatedAt = .now
                } onDismiss: {
                    draft.dismissQuestion(question)
                    draft.updatedAt = .now
                }
            }
        } header: {
            Text("Kurze Rückfragen")
        } footer: {
            Text("Deine Antworten landen in den Gedanken und im Briefing. Keine Lust? Einfach verwerfen.")
        }
    }
}

private struct FollowUpQuestionRow: View {
    let question: FollowUpQuestion
    let onAnswer: (String) -> Void
    let onDismiss: () -> Void
    @State private var answer = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question.text)
                .font(.sans(.body, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .center, spacing: 8) {
                TextField("Antwort", text: $answer, prompt: Text("Deine Antwort"), axis: .vertical)
                    .labelsHidden()
                    .lineLimit(1...4)
                    #if os(macOS)
                    .textFieldStyle(.roundedBorder)
                    #endif
                    .onSubmit(submit)
                    .accessibilityLabel("Antwort auf: \(question.text)")
                VoiceCaptureButton(title: "Antwort einsprechen") { text in
                    answer = answer.appendingVoiceText(text)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Antwort einsprechen")
            }
            HStack(spacing: 12) {
                Button("Antworten", action: submit)
                    .buttonStyle(.hausschriftBordered)
                    .disabled(answer.trimmed.isEmpty)
                Button("Verwerfen", role: .destructive, action: onDismiss)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Frage ohne Antwort ausblenden")
            }
            .controlSize(.small)
        }
        .padding(.vertical, 4)
    }

    private func submit() {
        guard answer.trimmed.nonEmpty != nil else { return }
        onAnswer(answer)
        answer = ""
    }
}
