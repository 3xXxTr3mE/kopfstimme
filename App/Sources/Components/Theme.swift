import SwiftUI
import Observation

// MARK: Auswahl

/// Grund der Schreibfläche (Flächen und Tinte). Rohwert = gespeicherter Wert und Demo-Startargument.
enum ThemeGround: String, CaseIterable, Identifiable, Sendable {
    case papier, weiss, stein

    var id: String { rawValue }

    var name: String {
        switch self {
        case .papier: "Papier"
        case .weiss: "Weiß"
        case .stein: "Stein"
        }
    }

    var detail: String {
        switch self {
        case .papier: "Warm wie ein Notizbuch"
        case .weiss: "Klar und hell"
        case .stein: "Kühl und ruhig"
        }
    }
}

/// Akzentfarbe (Knöpfe, Links, Labels, Schreibmarke, Bleistift-Hinterlegung).
enum ThemeAccent: String, CaseIterable, Identifiable, Sendable {
    case braun, blau, gruen, bordeaux, pflaume, graphit

    var id: String { rawValue }

    var name: String {
        switch self {
        case .braun: "Tintenbraun"
        case .blau: "Königsblau"
        case .gruen: "Tannengrün"
        case .bordeaux: "Bordeaux"
        case .pflaume: "Pflaume"
        case .graphit: "Graphit"
        }
    }
}

// MARK: Farbwerte

/// Farbwerte eines Themes, je hell und dunkel. Die Werte selbst stehen in `ThemePalettes.swift`
/// (erzeugt von `Design/Themes/gen.py`, dort auch die Kontrastprüfung).
struct ThemePalette: Sendable, Equatable {
    struct Pair: Sendable, Equatable {
        let light: UInt32
        let dark: UInt32
        init(_ light: UInt32, _ dark: UInt32) {
            self.light = light
            self.dark = dark
        }
    }

    let ground, card, margin, line, ink, inkSecondary, accent, accentDeep, onAccent, inserted, removed: Pair
}

/// Die fertigen SwiftUI-Farben eines Themes (Hell/Dunkel löst das System auf).
struct ThemeColors {
    let ground, card, margin, line, ink, inkSecondary, accent, accentDeep, onAccent, inserted, removed: Color

    init(_ p: ThemePalette) {
        ground = .paperDynamic(p.ground)
        card = .paperDynamic(p.card)
        margin = .paperDynamic(p.margin)
        line = .paperDynamic(p.line)
        ink = .paperDynamic(p.ink)
        inkSecondary = .paperDynamic(p.inkSecondary)
        accent = .paperDynamic(p.accent)
        accentDeep = .paperDynamic(p.accentDeep)
        onAccent = .paperDynamic(p.onAccent)
        inserted = .paperDynamic(p.inserted)
        removed = .paperDynamic(p.removed)
    }
}

// MARK: Zustand

/// Das aktive Theme – ein Zustand für die ganze App (alle Fenster, Blätter und das Mac-Einstellungsfenster).
///
/// Warum so: Die `Paper.*`-Tokens lesen `ThemeStore.shared.colors`. Weil der Store `@Observable` ist, merkt sich
/// SwiftUI beim Auswerten jedes `body`, dass er das Theme gelesen hat, und zeichnet genau diese Ansichten neu, wenn
/// sich Grund oder Akzent ändern – ohne die Wurzel per `.id` neu aufzubauen (das würde offene Blätter, Navigation und
/// die Schreibmarke verwerfen). Jedes Theme liefert eigene `Color`-Werte (statt einer Farbe, die das Theme erst beim
/// Zeichnen nachschlägt): So erkennt SwiftUI die Änderung zuverlässig beim Vergleichen. Was Farben außerhalb von
/// `body` festhält (formatierter Editor-Text), hört auf `revision` und setzt die Attribute neu.
/// Gespeichert wird lokal in UserDefaults (kein SwiftData/CloudKit; iCloud-Schlüsselwerte bräuchten eine zusätzliche
/// Berechtigung im Profil).
@MainActor
@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    var ground: ThemeGround {
        didSet { guard ground != oldValue else { return }; persist(); rebuild() }
    }
    var accent: ThemeAccent {
        didSet { guard accent != oldValue else { return }; persist(); rebuild() }
    }
    /// Farben des aktiven Themes.
    private(set) var colors: ThemeColors
    /// Zählt jede Änderung hoch – für `onChange` an Stellen, die Farben zwischenspeichern.
    private(set) var revision = 0

    /// Während Demo-Startargumente gelten, wird nichts gespeichert (Screenshots verstellen nicht die echte Wahl).
    private let persists: Bool

    private init() {
        let defaults = UserDefaults.standard
        var ground = defaults.string(forKey: SettingsKey.themeGround).flatMap(ThemeGround.init) ?? .papier
        var accent = defaults.string(forKey: SettingsKey.themeAccent).flatMap(ThemeAccent.init) ?? .braun
        var persists = true
        if let demo = DemoData.themeGround { ground = demo; persists = false }
        if let demo = DemoData.themeAccent { accent = demo; persists = false }
        self.ground = ground
        self.accent = accent
        self.persists = persists
        colors = ThemeColors(.values(ground: ground, accent: accent))
    }

    /// Farben einer beliebigen Kombination – für die Vorschaukarten in „Darstellung“.
    static func colors(ground: ThemeGround, accent: ThemeAccent) -> ThemeColors {
        ThemeColors(.values(ground: ground, accent: accent))
    }

    private func rebuild() {
        colors = ThemeColors(.values(ground: ground, accent: accent))
        revision += 1
    }

    private func persist() {
        guard persists else { return }
        UserDefaults.standard.set(ground.rawValue, forKey: SettingsKey.themeGround)
        UserDefaults.standard.set(accent.rawValue, forKey: SettingsKey.themeAccent)
    }
}

// MARK: Hell/Dunkel

extension Color {
    /// Farbe, die je nach Hell/Dunkel zwischen zwei festen Werten wechselt.
    static func paperDynamic(_ pair: ThemePalette.Pair) -> Color {
        let light = pair.light, dark = pair.dark
        #if os(macOS)
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .init(hex: dark) : .init(hex: light)
        })
        #else
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .init(hex: dark) : .init(hex: light) })
        #endif
    }

    /// Feste Farbe (ohne Hell/Dunkel), z. B. für Vorschaukarten eines bestimmten Modus.
    static func paperFixed(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255)
    }
}

#if os(macOS)
extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#else
extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#endif

// MARK: Wurzel

extension View {
    /// An der Wurzel jeder Szene (Hauptfenster, Mac-Einstellungen): Akzent als Tint. Liest das Theme im eigenen
    /// `body` und zieht deshalb bei jedem Wechsel nach.
    func paperThemed() -> some View { modifier(PaperThemeModifier()) }
}

private struct PaperThemeModifier: ViewModifier {
    func body(content: Content) -> some View {
        // Die AccentColor aus dem Asset-Katalog kommt unter iOS 27 nicht an (Schreibmarke, Links, Knöpfe und
        // „Heute“ im Kalender standen in Systemblau) – und sie kennt das gewählte Theme nicht. Darum ausdrücklich.
        #if os(macOS)
        // Listenauswahl und Listensymbole nehmen auf dem Mac die Akzentfarbe (nicht die Tint) – sonst stünden sie
        // weiter in der Asset-AccentColor (Braun).
        content.tint(Paper.accent).accentColor(Paper.accent)
        #else
        content.tint(Paper.accent)
        #endif
    }
}
