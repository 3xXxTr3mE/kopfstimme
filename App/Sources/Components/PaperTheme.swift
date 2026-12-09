import SwiftUI

/// Farben und Schriften der Schreibfläche („Papier“, siehe docs/KONZEPT-SCHREIBFLAECHE.md → Design).
/// Inhalte sind Papier, Liquid Glass bleibt der Steuerungsebene vorbehalten.
enum Paper {
    // Farben kommen aus dem aktiven Theme (`ThemeStore`, Grund × Akzent, siehe Theme.swift und Design/Themes).
    // Wer sie in `body` liest, wird bei einem Theme-Wechsel automatisch neu gezeichnet.

    // MARK: Flächen
    /// Grund der Schreibfläche und Liste.
    @MainActor static var ground: Color { ThemeStore.shared.colors.ground }
    /// Karten, Zeilen, Blätter.
    @MainActor static var card: Color { ThemeStore.shared.colors.card }
    /// Seitenleiste/Rand auf iPad und Mac.
    @MainActor static var margin: Color { ThemeStore.shared.colors.margin }
    /// Trennlinien und Kartenränder.
    @MainActor static var line: Color { ThemeStore.shared.colors.line }

    // MARK: Text
    @MainActor static var ink: Color { ThemeStore.shared.colors.ink }
    @MainActor static var inkSecondary: Color { ThemeStore.shared.colors.inkSecondary }
    /// Akzentfarbe des Themes (Standard Tintenbraun).
    @MainActor static var accent: Color { ThemeStore.shared.colors.accent }
    @MainActor static var accentDeep: Color { ThemeStore.shared.colors.accentDeep }
    /// Schrift und Symbole auf gefüllten Akzentflächen – je Akzent und Modus Weiß oder Fast-Schwarz,
    /// was mehr Kontrast bringt (mindestens 4,5:1, geprüft in Design/Themes/gen.py).
    @MainActor static var onAccent: Color { ThemeStore.shared.colors.onAccent }

    // MARK: Vorschläge (Bleistift)
    /// Hinterlegung für eingefügten Text.
    @MainActor static var inserted: Color { ThemeStore.shared.colors.inserted }
    /// Farbe für entfernten (durchgestrichenen) Text.
    @MainActor static var removed: Color { ThemeStore.shared.colors.removed }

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
}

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
