import SwiftUI
import KopfstimmeKit

/// Inspector-Abschnitt „Lesbarkeit“: Amstad-Index mit Ampel, Satzlänge und aufklappbare Befunde
/// (lange Sätze, Füllwörter, Wiederholungen, Passiv). Rechnet entprellt abseits des Main-Threads.
struct ReadabilitySection: View {
    let markdown: String
    @State private var analysis: TextAnalysis?

    var body: some View {
        Group {
            if let analysis, !analysis.isEmpty {
                Section {
                    scoreRow(analysis)
                    LabeledContent("Sätze") {
                        Text("\(analysis.sentenceCount.formatted()) · Ø \(analysis.averageSentenceLength.formatted(.number.precision(.fractionLength(0...1)))) Wörter")
                    }
                    LabeledContent("Absätze", value: analysis.paragraphCount.formatted())
                    findings(analysis)
                } header: {
                    Text("Lesbarkeit")
                } footer: {
                    Text("Amstad-Index: 60–70 ist Zeitungsniveau, höher liest sich leichter. Nur Orientierung – deine Stimme geht vor.")
                }
            }
        }
        .task(id: markdown) {
            // Erst nach einer kurzen Tipp-Pause rechnen – und nicht auf dem Main-Thread.
            if analysis != nil {
                guard (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            }
            let text = markdown
            // Strukturiert statt `Task.detached`: Ein Abbruch (neuer Text) erreicht die Analyse und stoppt sie.
            let result = await Self.analyze(text)
            guard !Task.isCancelled else { return }
            analysis = result
        }
    }

    @concurrent nonisolated private static func analyze(_ text: String) async -> TextAnalysis {
        TextAnalysis.analyze(markdown: text)
    }

    // MARK: Zeilen

    private func scoreRow(_ analysis: TextAnalysis) -> some View {
        LabeledContent {
            if let score = analysis.fleschScore {
                Text(score.formatted(.number.precision(.fractionLength(0))))
                    .monospacedDigit()
            }
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lesbarkeit")
                    if let level = analysis.level {
                        Text(level.label.prefix(1).uppercased() + level.label.dropFirst())
                            .font(.gotham(.caption))
                            .foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: "circle.fill")
                    .foregroundStyle(color(for: analysis.level))
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Lesbarkeit \(analysis.level?.label ?? ""), Index \(Int(analysis.fleschScore ?? 0))")
    }

    @ViewBuilder
    private func findings(_ analysis: TextAnalysis) -> some View {
        if !analysis.longSentences.isEmpty {
            DisclosureGroup {
                ForEach(analysis.longSentences) { sentence in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sentence.text)
                            .lineLimit(4)
                            .textSelection(.enabled)
                        Text("\(sentence.wordCount) Wörter")
                            .font(.gotham(.caption))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            } label: {
                findingLabel("Lange Sätze", count: analysis.longSentences.count, symbol: "text.line.last.and.arrowtriangle.forward")
            }
        }
        if !analysis.fillerWords.isEmpty {
            DisclosureGroup {
                frequencyList(analysis.fillerWords)
            } label: {
                findingLabel("Füllwörter", count: analysis.fillerCount, symbol: "bubble.left.and.text.bubble.right")
            }
        }
        if !analysis.repetitions.isEmpty {
            DisclosureGroup {
                frequencyList(analysis.repetitions)
            } label: {
                findingLabel("Wiederholungen", count: analysis.repetitions.count, symbol: "repeat")
            }
        }
        if !analysis.passiveSentences.isEmpty {
            DisclosureGroup {
                ForEach(Array(analysis.passiveSentences.enumerated()), id: \.offset) { _, sentence in
                    Text(sentence)
                        .lineLimit(3)
                        .textSelection(.enabled)
                        .padding(.vertical, 2)
                }
            } label: {
                findingLabel("Passiv", count: analysis.passiveSentences.count, symbol: "arrow.uturn.backward")
            }
        }
        if analysis.longSentences.isEmpty && analysis.fillerWords.isEmpty
            && analysis.repetitions.isEmpty && analysis.passiveSentences.isEmpty {
            Label("Keine Auffälligkeiten", systemImage: "checkmark.circle")
                .foregroundStyle(.secondary)
        }
    }

    private func findingLabel(_ title: String, count: Int, symbol: String) -> some View {
        LabeledContent {
            Text(count.formatted())
                .monospacedDigit()
        } label: {
            Label(title, systemImage: symbol)
        }
        .accessibilityElement(children: .combine)
    }

    private func frequencyList(_ items: [TextAnalysis.WordFrequency]) -> some View {
        ForEach(items) { item in
            LabeledContent(item.word) {
                Text("\(item.count)×")
                    .monospacedDigit()
            }
        }
    }

    private func color(for level: TextAnalysis.Level?) -> Color {
        guard let level else { return .secondary }
        switch level {
        case .veryEasy, .easy, .fairlyEasy, .standard: return .green
        case .fairlyHard, .hard: return .orange
        case .veryHard: return .red
        }
    }
}
