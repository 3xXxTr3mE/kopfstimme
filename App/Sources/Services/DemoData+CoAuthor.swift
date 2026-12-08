import Foundation
import KopfstimmeKit

#if DEBUG
/// Offline-Beispiele für die Co-Autor-Ansichten (`-demoSuggestion`, `-demoQuestions`, `-demoDictation`).
extension DemoData {
    struct CoAuthorDemo {
        var suggestion: CoAuthorSuggestion?
        var continuation: ContinuationProposal?
        var questions: [TextQuestion]
    }

    @MainActor
    static func coAuthorDemo(for markdown: String) -> CoAuthorDemo? {
        var demo = CoAuthorDemo(questions: [])
        switch suggestionKind {
        case "polish":
            demo.suggestion = CoAuthorSuggestion(kind: .polish, original: markdown, proposed: polished(markdown))
        case "organize":
            demo.suggestion = CoAuthorSuggestion(kind: .organize, original: markdown, proposed: organized(markdown))
        default: break
        }
        if showsQuestions || showsDictation {
            demo.questions = [
                TextQuestion(question: "Was hast du an diesem ersten verregneten Sonntag fotografiert – weißt du das noch?",
                             anchor: "Es fing mit einem verregneten Sonntag an.",
                             hint: "Ein konkretes Bild macht den Einstieg greifbar."),
                TextQuestion(question: "Welches der Fotos, die geblieben sind, bedeutet dir am meisten – und warum?",
                             anchor: "Zwei, drei bleiben",
                             hint: nil),
                TextQuestion(question: "Wie reagieren andere, wenn du ohne Ziel mit der Kamera stehen bleibst?",
                             anchor: "Ich bleibe öfter stehen, auch ohne Kamera.",
                             hint: "Eine kleine Begegnung würde den Absatz lebendig machen."),
            ]
        }
        if showsContinuation, demo.suggestion == nil,
           let anchor = markdown.range(of: "Mehr braucht es nicht.") {
            let offset = markdown.utf16.distance(from: markdown.startIndex, to: anchor.upperBound)
            demo.continuation = ContinuationProposal(
                original: markdown, target: CoAuthorTarget(.cursor(offset)),
                text: "Nächsten Sonntag will ich es mit Schwarzweiß versuchen. Nicht, weil es besser aussieht, sondern weil ich wissen will, ob ich dann noch langsamer werde – wenn mich nicht einmal mehr die Farbe ablenkt.",
                isComplete: true)
        }
        guard demo.suggestion != nil || demo.continuation != nil || !demo.questions.isEmpty else { return nil }
        return demo
    }

    /// Kleine, glaubwürdige Glättungen im Beispieltext.
    private static func polished(_ markdown: String) -> String {
        markdown
            .replacingOccurrences(of: "Es fing mit einem verregneten Sonntag an.",
                                  with: "Angefangen hat es an einem verregneten Sonntag.")
            .replacingOccurrences(of: "Näher ran, einen Schritt zur Seite, in die Knie.",
                                  with: "Näher ran, einen Schritt zur Seite, runter in die Knie.")
            .replacingOccurrences(of: "Das klingt größer, als es ist – aber es fühlt sich gut an.",
                                  with: "Das klingt größer, als es ist. Aber es fühlt sich gut an.")
            .replacingOccurrences(of: "Heute ist mir das ziemlich egal.",
                                  with: "Heute ist mir das egal.")
    }

    /// „Ordnen“: lange Passage unter „Was bleibt“ bekommt eine eigene Zwischenüberschrift.
    private static func organized(_ markdown: String) -> String {
        markdown.replacingOccurrences(
            of: "\n\nInzwischen ist der Sonntagsspaziergang ein fester Termin.",
            with: "\n\n## Ein fester Termin\n\nInzwischen ist der Sonntagsspaziergang ein fester Termin.")
            .replacingOccurrences(
                of: "\n\nUnd noch etwas: Ich vergleiche weniger.",
                with: "\n\n## Weniger vergleichen\n\nUnd noch etwas: Ich vergleiche weniger.")
    }
}
#endif
