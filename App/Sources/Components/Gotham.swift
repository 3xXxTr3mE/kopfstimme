import SwiftUI
import CoreText

/// Hausschrift Gotham (Hoefler&Co.). Die 20 Schnitte liegen in `App/Resources/Fonts` und werden beim Start
/// für den Prozess registriert – ohne Info.plist-Einträge, auf iOS und macOS gleich.
///
/// Schnitte: Thin, ExtraLight, Light, Book, Medium, Bold, Black, Ultra (je mit Kursiv) sowie
/// Gotham Condensed Light, Book, Medium, Bold.
enum Gotham {
    /// Einmal beim Start aufrufen (idempotent).
    @MainActor static func register() {
        guard !registered else { return }
        registered = true
        let urls = (Bundle.main.urls(forResourcesWithExtension: "otf", subdirectory: nil) ?? [])
            + (Bundle.main.urls(forResourcesWithExtension: "otf", subdirectory: "Fonts") ?? [])
        let gotham = urls.filter { $0.lastPathComponent.hasPrefix("Gotham") }
        guard !gotham.isEmpty else { return }
        CTFontManagerRegisterFontURLs(gotham as CFArray, .process, true, nil)
    }

    @MainActor private static var registered = false

    /// PostScript-Name zum Gewicht (Gotham hat keine Semibold – die wird zu Medium).
    static func postScriptName(for weight: Font.Weight, italic: Bool = false, condensed: Bool = false) -> String {
        if condensed {
            switch weight {
            case .ultraLight, .thin, .light: return "GothamCondensed-Light"
            case .medium, .semibold: return "GothamCondensed-Medium"
            case .bold, .heavy, .black: return "GothamCondensed-Bold"
            default: return "GothamCondensed-Book"
            }
        }
        let base: String
        switch weight {
        case .ultraLight: base = "Gotham-Thin"
        case .thin: base = "Gotham-ExtraLight"
        case .light: base = "Gotham-Light"
        case .medium, .semibold: base = "Gotham-Medium"
        case .bold: base = "Gotham-Bold"
        case .heavy: base = "Gotham-Black"
        case .black: base = "Gotham-Ultra"
        default: base = "Gotham-Book"
        }
        return italic ? base + "Italic" : base
    }

    /// Grundgröße je Textstil – Gotham läuft breit, deshalb etwas kleiner als SF.
    static func size(for style: Font.TextStyle) -> CGFloat {
        #if os(macOS)
        switch style {
        case .largeTitle: 25
        case .title: 21
        case .title2: 16.5
        case .title3: 14.5
        case .callout: 11.5
        case .subheadline: 10.5
        case .footnote, .caption: 9.5
        case .caption2: 9
        default: 12.5
        }
        #else
        switch style {
        case .largeTitle: 32
        case .title: 26
        case .title2: 21
        case .title3: 19
        case .callout: 15
        case .subheadline: 14
        case .footnote: 12.5
        case .caption: 11.5
        case .caption2: 10.5
        default: 16
        }
        #endif
    }

    /// Standardgewicht je Stil, angelehnt an die Systemschrift.
    static func defaultWeight(for style: Font.TextStyle) -> Font.Weight {
        switch style {
        case .largeTitle, .title, .title2: .bold
        case .headline, .title3: .medium
        default: .regular
        }
    }
}

extension Font {
    /// Gotham im Textstil `style`, skaliert mit Dynamic Type.
    static func gotham(_ style: Font.TextStyle = .body, weight: Font.Weight? = nil, italic: Bool = false) -> Font {
        let name = Gotham.postScriptName(for: weight ?? Gotham.defaultWeight(for: style), italic: italic)
        return .custom(name, size: Gotham.size(for: style), relativeTo: style)
    }

    /// Gotham in fester Größe (für Zahlen, Symbole, Kacheln), skaliert relativ zu `relativeTo`.
    static func gotham(size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(Gotham.postScriptName(for: weight), size: size, relativeTo: style)
    }

    /// Gotham Condensed – für knappe Beschriftungen.
    static func gothamCondensed(_ style: Font.TextStyle = .caption, weight: Font.Weight = .medium) -> Font {
        .custom(Gotham.postScriptName(for: weight, condensed: true), size: Gotham.size(for: style) * 1.1, relativeTo: style)
    }
}

#if canImport(UIKit)
import UIKit

extension Gotham {
    /// Navigationstitel und Leistenknöpfe von UIKit ebenfalls in Gotham.
    @MainActor static func applyUIKitAppearance() {
        func font(_ name: String, _ style: UIFont.TextStyle, _ size: CGFloat) -> UIFont {
            let base = UIFont(name: name, size: size) ?? .preferredFont(forTextStyle: style)
            return UIFontMetrics(forTextStyle: style).scaledFont(for: base)
        }
        let nav = UINavigationBar.appearance()
        nav.titleTextAttributes = [.font: font("Gotham-Medium", .headline, 16)]
        nav.largeTitleTextAttributes = [.font: font("Gotham-Bold", .largeTitle, 32)]
        UISegmentedControl.appearance().setTitleTextAttributes([.font: font("Gotham-Medium", .footnote, 12.5)], for: .normal)
    }
}
#endif
