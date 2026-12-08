import SwiftUI
import KopfstimmeKit

/// Formatierte Darstellung für den Editor. Ändert ausschließlich Attribute, nie Zeichen:
/// Der Text bleibt exakt der Markdown-String, die Bereiche kommen aus `MarkdownSpans` (KopfstimmeKit).
/// Markdown-Zeichen bleiben sichtbar, nur gedämpft und kleiner – so springen Cursor und Auswahl nie.
enum MarkdownHighlighter {
    /// Setzt alle Attribute zurück und vergibt sie aus dem Klartext neu.
    static func apply(to text: inout AttributedString) {
        let whole = text.startIndex..<text.endIndex
        guard !whole.isEmpty else { return }
        // Alles Fremde weg (eingefügte Schriften/Farben, ⌘B …) – die Quelle ist reiner Text.
        text[whole].setAttributes(AttributeContainer())

        let plain = String(text.characters)
        let spans = MarkdownSpans.scan(plain)
        guard !spans.isEmpty else { return }
        let utf16 = plain.utf16

        func style(_ span: MarkdownSpan, _ body: (inout AttributedSubstring) -> Void) {
            guard let lower = utf16.index(utf16.startIndex, offsetBy: span.location, limitedBy: utf16.endIndex),
                  let upper = utf16.index(lower, offsetBy: span.length, limitedBy: utf16.endIndex),
                  let range = Range(lower..<upper, in: text) else { return }
            body(&text[range])
        }
        let headings = spans.filter { if case .heading = $0.kind { true } else { false } }
        func inHeading(_ span: MarkdownSpan) -> Bool {
            headings.contains { $0.location <= span.location && span.upperBound <= $0.upperBound }
        }

        // Reihenfolge: Zeilenformate zuletzt, damit z. B. eine Überschrift ihre Schrift auch über **fett** behält;
        // gedämpfte Zeichen ganz am Ende.
        for span in spans {
            switch span.kind {
            case .bold: style(span) { $0.font = .gotham(.body, weight: .bold) }
            case .italic: style(span) { $0.font = .gotham(.body, italic: true) }
            case .linkText: style(span) { $0.foregroundColor = Paper.accent; $0.underlineStyle = .single }
            case .code:
                style(span) {
                    $0.font = .system(.callout, design: .monospaced)
                    $0.backgroundColor = Paper.margin
                }
            default: break
            }
        }
        for span in spans {
            switch span.kind {
            case .heading(let level):
                let font: Font = switch level {
                case 1: .gotham(.title2, weight: .bold)
                case 2: .gotham(.title3, weight: .bold)
                default: .gotham(.headline, weight: .medium)
                }
                style(span) { $0.font = font }
            case .quote: style(span) { $0.foregroundColor = Paper.accentDeep; $0.font = .gotham(.body, italic: true) }
            case .listMarker: style(span) { $0.foregroundColor = Paper.accent; $0.font = .gotham(.body, weight: .bold) }
            case .photo: style(span) { $0.foregroundColor = Paper.inkSecondary; $0.font = .gotham(.callout) }
            default: break
            }
        }
        for span in spans where span.kind == .syntax {
            let small = !inHeading(span)
            style(span) {
                $0.foregroundColor = Paper.inkSecondary.opacity(0.7)
                if small { $0.font = .gotham(.callout) }
            }
        }
    }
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
