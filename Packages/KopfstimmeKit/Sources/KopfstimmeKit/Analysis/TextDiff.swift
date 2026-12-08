import Foundation

/// Wortweiser Vergleich zweier Texte (Myers-Algorithmus, nur Foundation).
///
/// Verglichen werden Wörter ohne den folgenden Leerraum; ausgegeben wird der Originaltext inklusive Leerraum,
/// sodass `equal + inserted` den neuen und `equal + removed` (bis auf Leerraum) den alten Text ergibt.
public enum TextDiff {

    public struct Segment: Sendable, Hashable {
        public enum Kind: String, Sendable, Hashable { case equal, inserted, removed }
        public var kind: Kind
        public var text: String

        public init(kind: Kind, text: String) {
            self.kind = kind
            self.text = text
        }
    }

    public struct Summary: Sendable, Hashable {
        public var insertedWords: Int
        public var removedWords: Int
        public var isEmpty: Bool { insertedWords == 0 && removedWords == 0 }

        public init(insertedWords: Int, removedWords: Int) {
            self.insertedWords = insertedWords
            self.removedWords = removedWords
        }
    }

    /// Größte Zahl an Änderungen, bis zu der genau verglichen wird; darüber wird der geänderte Mittelteil
    /// als Ganzes ersetzt (begrenzt Speicher und Zeit bei völlig verschiedenen Texten).
    public static let maxEditDistance = 1500

    public static func diff(from old: String, to new: String) -> [Segment] {
        diff(tokens: tokens(old), tokens(new))
    }

    /// Vergleich vorgefertigter Einheiten (z. B. exakte Wort-/Leerraum-Einheiten für `SuggestionReview`).
    static func diff(tokens a: [Token], _ b: [Token]) -> [Segment] {
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix].key == b[prefix].key { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix,
              a[a.count - 1 - suffix].key == b[b.count - 1 - suffix].key { suffix += 1 }

        var raw: [Segment] = b[0..<prefix].map { Segment(kind: .equal, text: String($0.text)) }
        let midA = Array(a[prefix..<(a.count - suffix)])
        let midB = Array(b[prefix..<(b.count - suffix)])
        raw += middle(midA, midB)
        raw += b[(b.count - suffix)...].map { Segment(kind: .equal, text: String($0.text)) }
        return grouped(raw)
    }

    public static func summary(of segments: [Segment]) -> Summary {
        var inserted = 0
        var removed = 0
        for segment in segments {
            let words = segment.text.split(whereSeparator: \.isWhitespace)
                .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }.count
            switch segment.kind {
            case .inserted: inserted += words
            case .removed: removed += words
            case .equal: break
            }
        }
        return Summary(insertedWords: inserted, removedWords: removed)
    }

    // MARK: Intern

    struct Token: Sendable {
        var key: Substring
        var text: Substring
    }

    /// Einheiten „Wort + folgender Leerraum“; führender Leerraum ist eine eigene Einheit mit leerem Schlüssel.
    static func tokens(_ text: String) -> [Token] {
        var result: [Token] = []
        var index = text.startIndex
        if index < text.endIndex, text[index].isWhitespace {
            let end = text[index...].firstIndex(where: { !$0.isWhitespace }) ?? text.endIndex
            result.append(Token(key: "", text: text[index..<end]))
            index = end
        }
        while index < text.endIndex {
            let wordEnd = text[index...].firstIndex(where: \.isWhitespace) ?? text.endIndex
            let spaceEnd = text[wordEnd...].firstIndex(where: { !$0.isWhitespace }) ?? text.endIndex
            result.append(Token(key: text[index..<wordEnd], text: text[index..<spaceEnd]))
            index = spaceEnd
        }
        return result
    }

    private static func middle(_ a: [Token], _ b: [Token]) -> [Segment] {
        if a.isEmpty { return b.map { Segment(kind: .inserted, text: String($0.text)) } }
        if b.isEmpty { return a.map { Segment(kind: .removed, text: String($0.text)) } }
        guard let ops = myers(a.map(\.key), b.map(\.key)) else {
            return a.map { Segment(kind: .removed, text: String($0.text)) } + b.map { Segment(kind: .inserted, text: String($0.text)) }
        }
        var result: [Segment] = []
        var x = 0
        var y = 0
        for op in ops {
            switch op {
            case .equal: result.append(.init(kind: .equal, text: String(b[y].text))); x += 1; y += 1
            case .remove: result.append(.init(kind: .removed, text: String(a[x].text))); x += 1
            case .insert: result.append(.init(kind: .inserted, text: String(b[y].text))); y += 1
            }
        }
        return result
    }

    private enum Op { case equal, remove, insert }

    /// Kürzeste Bearbeitungsfolge (Myers, O((N+M)·D)); `nil`, wenn D > `maxEditDistance`.
    private static func myers(_ a: [Substring], _ b: [Substring]) -> [Op]? {
        let n = a.count
        let m = b.count
        let maxD = min(n + m, maxEditDistance)
        let offset = maxD + 1
        var v = [Int](repeating: 0, count: 2 * maxD + 3)
        var trace: [[Int]] = []
        var found: Int?

        search: for d in 0...maxD {
            for k in stride(from: -d, through: d, by: 2) {
                var x: Int
                if k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1]) {
                    x = v[offset + k + 1]
                } else {
                    x = v[offset + k - 1] + 1
                }
                var y = x - k
                while x < n, y < m, a[x] == b[y] { x += 1; y += 1 }
                v[offset + k] = x
                if x >= n && y >= m {
                    trace.append(Array(v[(offset - d)...(offset + d)]))
                    found = d
                    break search
                }
            }
            trace.append(Array(v[(offset - d)...(offset + d)]))
        }
        guard let total = found else { return nil }

        var ops: [Op] = []
        ops.reserveCapacity(n + m)
        var x = n
        var y = m
        var d = total
        while d > 0 {
            let previous = trace[d - 1]   // Indizes k + (d − 1)
            func prev(_ k: Int) -> Int { previous[k + d - 1] }
            let k = x - y
            let prevK = (k == -d || (k != d && prev(k - 1) < prev(k + 1))) ? k + 1 : k - 1
            let prevX = prev(prevK)
            let prevY = prevX - prevK
            while x > prevX && y > prevY { ops.append(.equal); x -= 1; y -= 1 }
            if x == prevX { ops.append(.insert); y -= 1 } else { ops.append(.remove); x -= 1 }
            d -= 1
        }
        while x > 0 && y > 0 { ops.append(.equal); x -= 1; y -= 1 }
        return ops.reversed()
    }

    /// Fasst Segmente zusammen: je Änderungsblock erst alles Entfernte, dann alles Eingefügte.
    private static func grouped(_ raw: [Segment]) -> [Segment] {
        var result: [Segment] = []
        var removed = ""
        var inserted = ""
        func flush() {
            if !removed.isEmpty { append(.removed, removed) }
            if !inserted.isEmpty { append(.inserted, inserted) }
            removed = ""
            inserted = ""
        }
        func append(_ kind: Segment.Kind, _ text: String) {
            if let last = result.last, last.kind == kind {
                result[result.count - 1].text += text
            } else {
                result.append(Segment(kind: kind, text: text))
            }
        }
        for segment in raw {
            switch segment.kind {
            case .equal: flush(); append(.equal, segment.text)
            case .removed: removed += segment.text
            case .inserted: inserted += segment.text
            }
        }
        flush()
        return result
    }
}
