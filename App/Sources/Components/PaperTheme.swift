import SwiftUI

/// Farben und Schriften der Schreibfläche („Papier“, siehe docs/KONZEPT-SCHREIBFLAECHE.md → Design).
/// Inhalte sind Papier, Liquid Glass bleibt der Steuerungsebene vorbehalten.
enum Paper {
    // MARK: Flächen
    /// Grund der Schreibfläche und Liste.
    static let ground = dynamic(light: 0xF7F3EA, dark: 0x1C1916)
    /// Karten, Zeilen, Blätter.
    static let card = dynamic(light: 0xFFFAF0, dark: 0x26221E)
    /// Seitenleiste/Rand auf iPad und Mac.
    static let margin = dynamic(light: 0xEFE7D8, dark: 0x211D19)
    /// Trennlinien und Kartenränder.
    static let line = dynamic(light: 0xE6DCCB, dark: 0x3A332C)

    // MARK: Text
    static let ink = dynamic(light: 0x2A2520, dark: 0xEDE6DA)
    static let inkSecondary = dynamic(light: 0x6F6252, dark: 0xB3A794)
    /// Akzent (Braun) – identisch mit der AccentColor im Asset-Katalog.
    static let accent = dynamic(light: 0x8A5A2B, dark: 0xD09B66)
    static let accentDeep = dynamic(light: 0x5E3C1B, dark: 0xE8BE90)

    // MARK: Vorschläge (Bleistift)
    /// Hinterlegung für eingefügten Text.
    static let inserted = dynamic(light: 0xEAD9B8, dark: 0x5A4426)
    /// Farbe für entfernten (durchgestrichenen) Text.
    static let removed = dynamic(light: 0xB5523B, dark: 0xE08A72)

    // MARK: Schrift
    /// Hausschrift Alegreya (siehe `Hausschrift.swift`). Dein Text steht in der Serife,
    /// Claude und die Bedienung sprechen in Alegreya Sans.
    static func body(_ style: Font.TextStyle = .body, italic: Bool = false) -> Font { .serif(style, italic: italic) }
    /// Claudes Stimme: Fragen, Randnotizen, Hinweise.
    static func claude(_ style: Font.TextStyle = .body, italic: Bool = false) -> Font { .sans(style, italic: italic) }
    /// Titel eines Blatts – Serife wie die Überschrift auf Papier.
    static let title = Font.serif(.title, weight: .bold)
    static let largeTitle = Font.serif(.largeTitle, weight: .bold)
    /// Kleine Überschrift über Gruppen und Karten.
    static let label = Font.sans(.caption, weight: .medium)

    /// Radius von Karten und Zeilen.
    static let cornerRadius: CGFloat = 14

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .init(hex: dark) : .init(hex: light)
        })
        #else
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .init(hex: dark) : .init(hex: light) })
        #endif
    }
}

#if os(macOS)
private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#else
private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#endif

extension View {
    /// Karten-Look der Schreibfläche: Papierkarte mit feinem Rand.
    func paperCard(padding: CGFloat = 14) -> some View {
        self.padding(padding)
            .background(Paper.card, in: .rect(cornerRadius: Paper.cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: Paper.cornerRadius).strokeBorder(Paper.line))
    }

    /// Kleine Gruppenüberschrift in Großbuchstaben (Akzentfarbe).
    func paperLabelStyle() -> some View {
        self.font(Paper.label).textCase(.uppercase).tracking(0.6).foregroundStyle(Paper.accent)
    }
}
