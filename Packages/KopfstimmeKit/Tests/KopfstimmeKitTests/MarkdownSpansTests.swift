import Testing
import Foundation
@testable import KopfstimmeKit

@Suite("Editor – Markdown-Bereiche")
struct MarkdownSpansTests {
    /// Text eines Bereichs (UTF-16-Bereich auf den String gelegt).
    private func text(_ span: MarkdownSpan, in source: String) -> String {
        (source as NSString).substring(with: NSRange(location: span.location, length: span.length))
    }

    private func texts(_ kind: MarkdownSpan.Kind, in source: String) -> [String] {
        MarkdownSpans.scan(source).filter { $0.kind == kind }.map { text($0, in: source) }
    }

    @Test func leererTextHatKeineBereiche() {
        #expect(MarkdownSpans.scan("").isEmpty)
    }

    @Test func ueberschriftMitEbeneUndGedaempftenRauten() {
        let md = "## Zwischentitel\nText"
        let spans = MarkdownSpans.scan(md)
        let heading = try! #require(spans.first { if case .heading = $0.kind { true } else { false } })
        #expect(heading.kind == .heading(level: 2))
        #expect(text(heading, in: md) == "## Zwischentitel")
        #expect(texts(.syntax, in: md) == ["##"])
    }

    @Test func rauteOhneLeerzeichenIstKeineUeberschrift() {
        #expect(MarkdownSpans.scan("#hashtag").isEmpty)
    }

    @Test func fettUndKursivNurInhalt() {
        let md = "Das ist **wichtig** und *leise* und _auch_."
        #expect(texts(.bold, in: md) == ["wichtig"])
        #expect(texts(.italic, in: md) == ["leise", "auch"])
        #expect(texts(.syntax, in: md).sorted() == ["*", "*", "**", "**", "_", "_"])
    }

    @Test func linkTextGetrenntVonAdresse() {
        let md = "Siehe [meinen Post](https://example.com/a) dazu."
        #expect(texts(.linkText, in: md) == ["meinen Post"])
        #expect(texts(.syntax, in: md) == ["[", "](https://example.com/a)"])
    }

    @Test func listenmarkerUndNummern() {
        let md = "- eins\n* zwei\n3. drei\n4) vier"
        #expect(texts(.listMarker, in: md) == ["-", "*", "3.", "4)"])
        // Ein Listen-Stern ist kein Kursiv-Anfang.
        #expect(texts(.italic, in: md).isEmpty)
    }

    @Test func zitatzeileMitMarker() {
        let md = "Davor\n> Ein Zitat\nDanach"
        #expect(texts(.quote, in: md) == ["> Ein Zitat"])
        #expect(texts(.syntax, in: md) == ["> "])
    }

    @Test func codeblockOhneInnereFormate() {
        let md = "Text\n```\nlet **x** = 1\n```\nNach *dem* Block"
        #expect(texts(.code, in: md) == ["```", "let **x** = 1", "```"])
        #expect(texts(.bold, in: md).isEmpty)
        #expect(texts(.italic, in: md) == ["dem"])
    }

    @Test func offenerZaunReichtBisZumEnde() {
        let md = "```\n# kein Titel"
        #expect(texts(.code, in: md) == ["```", "# kein Titel"])
        #expect(!MarkdownSpans.scan(md).contains { if case .heading = $0.kind { true } else { false } })
    }

    @Test func inlineCodeSchuetztInhalt() {
        let md = "Nutze `**nicht fett**` hier"
        #expect(texts(.code, in: md) == ["`**nicht fett**`"])
        #expect(texts(.bold, in: md).isEmpty)
    }

    @Test func fotozeileOhneLinkText() {
        let md = "Absatz\n![Mein Schreibtisch](kopfstimme-image://abc)\nWeiter"
        #expect(texts(.photo, in: md) == ["![Mein Schreibtisch](kopfstimme-image://abc)"])
        #expect(texts(.linkText, in: md).isEmpty)
        #expect(texts(.syntax, in: md) == ["![", "](kopfstimme-image://abc)"])
    }

    @Test func bildMittenImSatzIstKeinFoto() {
        let md = "Vorher ![x](a.png) nachher"
        #expect(texts(.photo, in: md).isEmpty)
        #expect(texts(.linkText, in: md) == ["x"])
    }

    @Test func utf16BereicheMitEmoji() {
        let md = "🙂 **Herz** 🫶"
        let bold = try! #require(MarkdownSpans.scan(md).first { $0.kind == .bold })
        #expect(text(bold, in: md) == "Herz")
        #expect(bold.location == 5) // 🙂 = 2 UTF-16-Einheiten, Leerzeichen, zwei Sterne
    }

    @Test func ueberInlineGrenzeNurZeilenformate() {
        let md = "# Titel\n" + String(repeating: "**a** ", count: 10)
        let spans = MarkdownSpans.scan(md, inlineLimit: 20)
        #expect(spans.contains { $0.kind == .heading(level: 1) })
        #expect(!spans.contains { $0.kind == .bold })
    }

    @Test func bereicheSortiertUndNieLeer() {
        let md = "# A\n> **b** [c](d)\n- *e*\n```\nf\n```"
        let spans = MarkdownSpans.scan(md)
        #expect(spans.allSatisfy { $0.length > 0 && $0.upperBound <= (md as NSString).length })
        #expect(spans.map(\.location) == spans.map(\.location).sorted())
    }
}
