import SwiftUI
import KopfstimmeKit

/// Formatierte Darstellung für den Editor. Ändert ausschließlich Attribute, nie Zeichen:
/// Der Text bleibt exakt der Markdown-String, die Bereiche kommen aus `MarkdownSpans` (KopfstimmeKit).
/// Markdown-Zeichen bleiben sichtbar, nur gedämpft und im leichten Schnitt – so springen Cursor, Auswahl und Zeilenhöhe nie.
@MainActor
enum MarkdownHighlighter {
    /// Setzt alle Attribute zurück und vergibt sie aus dem Klartext neu.
    /// Ändert den Text an Ort und Stelle (wichtig für `transform(updating:)`, das so Cursor und Auswahl hält).
    static func apply(to text: inout AttributedString) {
        let whole = text.startIndex..<text.endIndex
        guard !whole.isEmpty else { return }
        // Alles Fremde weg (eingefügte Schriften/Farben, ⌘B …) – die Quelle ist reiner Text.
        text[whole].setAttributes(AttributeContainer())

        let plain = String(text.characters)
        let spans = MarkdownSpans.scan(plain)
        guard !spans.isEmpty else { return }
        let utf16 = plain.utf16

        func range(_ location: Int, _ length: Int) -> Range<AttributedString.Index>? {
            guard let lower = utf16.index(utf16.startIndex, offsetBy: location, limitedBy: utf16.endIndex),
                  let upper = utf16.index(lower, offsetBy: length, limitedBy: utf16.endIndex) else { return nil }
            return Range(lower..<upper, in: text)
        }
        func style(_ span: MarkdownSpan, _ body: (inout AttributedSubstring) -> Void) {
            guard let r = range(span.location, span.length) else { return }
            body(&text[r])
        }

        var bold = Coverage(), italic = Coverage(), headings = Coverage(), code = Coverage()
        for span in spans {
            switch span.kind {
            case .bold: bold.add(span)
            case .italic, .quote: italic.add(span)
            case .heading: headings.add(span)
            case .code: code.add(span)
            default: break
            }
        }

        // 1. Zitate: Farbe zuerst, damit Links darin ihre Farbe behalten.
        for span in spans where span.kind == .quote {
            style(span) { $0.foregroundColor = Paper.accentDeep }
        }
        // 2. Fett/kursiv kombiniert: Grenzen aller Betonungen sammeln, je Abschnitt den passenden Alegreya-Schnitt.
        var cuts = Set<Int>()
        for span in spans where span.kind == .bold || span.kind == .italic || span.kind == .quote {
            cuts.insert(span.location)
            cuts.insert(span.upperBound)
        }
        let points = cuts.sorted()
        for (a, b) in zip(points, points.dropFirst()) where b > a {
            let isBold = bold.covers(a, b), isItalic = italic.covers(a, b)
            guard isBold || isItalic, let r = range(a, b - a) else { continue }
            text[r].font = .serif(.body, weight: isBold ? .bold : .regular, italic: isItalic)
        }
        // 3. Links und Code.
        for span in spans {
            switch span.kind {
            case .linkText: style(span) { $0.foregroundColor = Paper.accent; $0.underlineStyle = .single }
            case .code:
                style(span) {
                    $0.font = .system(.callout, design: .monospaced)
                    $0.backgroundColor = Paper.margin
                }
            default: break
            }
        }
        // 4. Zeilenformate: Überschriften behalten ihre Schrift auch über **fett**.
        for span in spans {
            switch span.kind {
            case .heading(let level):
                let font: Font = switch level {
                case 1: .serif(.title2, weight: .bold)
                case 2: .serif(.title3, weight: .bold)
                default: .serif(.headline, weight: .bold)
                }
                style(span) { $0.font = font }
            case .listMarker: style(span) { $0.foregroundColor = Paper.accent; $0.font = .serif(.body, weight: .bold) }
            case .photo: style(span) { $0.foregroundColor = Paper.inkSecondary }
            default: break
            }
        }
        // 5. Markdown-Zeichen nur gedämpft und im leichten Schnitt – gleiche Größe, damit die Zeilenhöhe
        //    nach der Tipppause nicht springt (Alegreya hat keinen leichten Serifenschnitt, die Farbe dämpft). In Überschriften und Code bleibt deren Schrift.
        for span in spans where span.kind == .syntax {
            let keepsFont = headings.covers(span.location, span.upperBound) || code.covers(span.location, span.upperBound)
            style(span) {
                $0.foregroundColor = Paper.inkSecondary
                if !keepsFont { $0.font = .serif(.body) }
            }
        }
    }

    /// Formatierte Kopie von `source` (gleiche Zeichen, neue Attribute). Der Editor vergleicht damit, ob sich
    /// überhaupt etwas ändert – unnötige Zuweisungen würden den Undo-Verlauf des Textfelds stören.
    static func styled(_ source: AttributedString) -> AttributedString {
        var text = source
        apply(to: &text)
        return text
    }

    /// Reine Leseansichten (Bleistift, Karten im Text): genau die Darstellung des Editors – Markdown-Zeichen bleiben
    /// gedämpft stehen, fett/kursiv in echten Serifen-Schnitten, Überschriften, Links, Code. Grundschrift und -farbe
    /// setzt die Ansicht (`Paper.body()`, `Paper.ink`), wie beim `TextEditor`.
    static func display(_ plain: String) -> AttributedString {
        var text = AttributedString(plain)
        apply(to: &text)
        return text
    }

    /// Bereich in `text` zu einem UTF-16-Bereich von `plain` (die Zeichen von `text`).
    static func range(in text: AttributedString, plain: String, location: Int, length: Int)
        -> Range<AttributedString.Index>? {
        let utf16 = plain.utf16
        guard let lower = utf16.index(utf16.startIndex, offsetBy: location, limitedBy: utf16.endIndex),
              let upper = utf16.index(lower, offsetBy: length, limitedBy: utf16.endIndex) else { return nil }
        return Range(lower..<upper, in: text)
    }

    /// Bereiche einer Art; `covers` prüft per Binärsuche, ob ein Abschnitt ganz in einem davon liegt.
    /// Bereiche einer Art dürfen sich überlappen (verschachtelte Betonung) – deshalb Vereinigung.
    private struct Coverage {
        private var ranges: [(Int, Int)] = []
        private var merged: [(Int, Int)]?

        mutating func add(_ span: MarkdownSpan) {
            ranges.append((span.location, span.upperBound))
            merged = nil
        }

        mutating func covers(_ lower: Int, _ upper: Int) -> Bool {
            let list = union()
            var low = 0, high = list.count
            while low < high {
                let mid = (low + high) / 2
                if list[mid].1 <= lower { low = mid + 1 } else { high = mid }
            }
            return low < list.count && list[low].0 <= lower && upper <= list[low].1
        }

        private mutating func union() -> [(Int, Int)] {
            if let merged { return merged }
            var result: [(Int, Int)] = []
            for r in ranges.sorted(by: { $0.0 < $1.0 }) {
                if let last = result.last, r.0 <= last.1 {
                    result[result.count - 1].1 = max(last.1, r.1)
                } else {
                    result.append(r)
                }
            }
            merged = result
            return result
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
