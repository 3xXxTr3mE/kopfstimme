import SwiftUI

/// Dezentes Markdown-Styling für den Editor. Ändert ausschließlich Attribute, nie Zeichen:
/// Der Text bleibt exakt der Markdown-String, die Darstellung wird bei jeder Änderung neu berechnet.
enum MarkdownHighlighter {
    /// Ab dieser Länge kein Inline-Styling mehr (Fett/Kursiv/Links) – Überschriften und Listen bleiben.
    /// Blogposts liegen weit darunter; schützt das Tippen bei eingefügten Riesentexten.
    private static let inlineLimit = 30_000

    /// Setzt alle Attribute zurück und vergibt sie aus dem Klartext neu.
    static func apply(to text: inout AttributedString) {
        let whole = text.startIndex..<text.endIndex
        guard !whole.isEmpty else { return }
        // Alles Fremde weg (eingefügte Schriften/Farben, ⌘B …) – die Quelle ist reiner Text.
        text[whole].setAttributes(AttributeContainer())

        let plain = String(text.characters)
        let ns = plain as NSString
        let full = NSRange(location: 0, length: ns.length)

        func style(_ range: NSRange, _ body: (inout AttributedSubstring) -> Void) {
            guard range.location != NSNotFound, range.length > 0,
                  let stringRange = Range(range, in: plain),
                  let attributedRange = Range(stringRange, in: text) else { return }
            body(&text[attributedRange])
        }

        let dim = Color.secondary

        // Überschriften: ganze Zeile hervorgehoben, Rauten gedimmt.
        for match in heading.matches(in: plain, range: full) {
            let level = match.range(at: 1).length
            let font: Font = switch level {
            case 1: Paper.body(.title2).weight(.semibold)
            case 2: Paper.body(.title3).weight(.semibold)
            default: Paper.body(.headline)
            }
            style(match.range) { $0.font = font }
            style(match.range(at: 1)) { $0.foregroundColor = dim }
        }

        // Listen- und Zitatmarker.
        for match in listMarker.matches(in: plain, range: full) {
            style(match.range(at: 1)) { $0.foregroundColor = dim }
        }

        guard ns.length <= inlineLimit else { return }

        // **fett** (Sterne gedimmt).
        for match in bold.matches(in: plain, range: full) {
            style(match.range(at: 2)) { $0.font = Paper.body().bold() }
            style(match.range(at: 1)) { $0.foregroundColor = dim }
            style(match.range(at: 3)) { $0.foregroundColor = dim }
        }
        // *kursiv* bzw. _kursiv_.
        for match in italic.matches(in: plain, range: full) {
            style(match.range(at: 2)) { $0.font = Paper.body().italic() }
            style(match.range(at: 1)) { $0.foregroundColor = dim }
            style(match.range(at: 3)) { $0.foregroundColor = dim }
        }
        // [Text](URL) und ![Alt](URL): Text getönt, Klammern und Adresse gedimmt.
        for match in link.matches(in: plain, range: full) {
            style(match.range) { $0.foregroundColor = dim }
            style(match.range(at: 1)) { $0.foregroundColor = Color.accentColor }
        }
    }

    // NSRegularExpression ist unveränderlich und Sendable.
    private static let heading = try! NSRegularExpression(
        pattern: "^(#{1,6})[ \\t]+.*$", options: [.anchorsMatchLines])
    private static let listMarker = try! NSRegularExpression(
        pattern: "^[ \\t]*([-*+]|\\d{1,3}[.)]|>)[ \\t]", options: [.anchorsMatchLines])
    private static let bold = try! NSRegularExpression(
        pattern: "(\\*\\*|__)(?=\\S)(.+?)(?<=\\S)(\\1)")
    private static let italic = try! NSRegularExpression(
        pattern: "(?<![*\\w])([*_])(?![*_\\s])(.+?)(?<![*_\\s])(\\1)(?![*\\w])")
    private static let link = try! NSRegularExpression(
        pattern: "!?\\[([^\\]\\n]+)\\]\\([^)\\n]*\\)")
}

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Läuft gerade eine markierte Eingabe (IME-Komposition, Diktat) im fokussierten Textfeld?
/// Dann wird nicht neu gestylt – Attribute mitten in der Komposition können sie abbrechen.
@MainActor
enum MarkedTextProbe {
    static var isComposing: Bool {
        #if canImport(UIKit)
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .filter(\.isKeyWindow)
        return windows.contains { firstResponderTextInput(in: $0)?.markedTextRange != nil }
        #elseif canImport(AppKit)
        return (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
        #else
        return false
        #endif
    }

    #if canImport(UIKit)
    /// Sucht den fokussierten Text-View (UIKit hat keine öffentliche „firstResponder“-Abfrage).
    private static func firstResponderTextInput(in view: UIView) -> (any UITextInput)? {
        if view.isFirstResponder, let input = view as? (any UITextInput) { return input }
        for subview in view.subviews {
            if let found = firstResponderTextInput(in: subview) { return found }
        }
        return nil
    }
    #endif
}
