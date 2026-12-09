import SwiftUI
import CoreText

/// Hausschrift: die Alegreya-Familie von Juan Pablo del Peral (Huerta Tipográfica), SIL Open Font License 1.1.
///
/// - **Alegreya** (Serife) für alles, was du schreibst: Editor, Diktat, Vorschläge für deinen Text.
/// - **Alegreya Sans** für Claude und die Bedienung: Listen, Knöpfe, Karten, Randnotizen.
///
/// So sieht man auf einen Blick, was von dir stammt und was von Claude. Beide Schnitte haben dieselbe
/// kalligrafische Herkunft und passen deshalb zum Papier-Look. Die Dateien liegen in `App/Resources/Fonts`
/// (Lizenztexte `OFL-*.txt` daneben) und werden beim Start für den Prozess registriert.
enum Hausschrift {
    /// Einmal beim Start aufrufen (idempotent).
    @MainActor static func register() {
        guard !registered else { return }
        registered = true
        let urls = (Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [])
            + (Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [])
        let fonts = urls.filter { $0.lastPathComponent.hasPrefix("Alegreya") }
        guard !fonts.isEmpty else { return }
        CTFontManagerRegisterFontURLs(fonts as CFArray, .process, true, nil)
    }

    @MainActor private static var registered = false

    /// PostScript-Name des Sans-Schnitts (Thin bis Black, je mit Kursiv; keine Semibold – die wird zu Medium).
    static func sansName(for weight: Font.Weight, italic: Bool = false) -> String {
        let cut: String
        switch weight {
        case .ultraLight, .thin: cut = "Thin"
        case .light: cut = "Light"
        case .medium, .semibold: cut = "Medium"
        case .bold: cut = "Bold"
        case .heavy: cut = "ExtraBold"
        case .black: cut = "Black"
        default: cut = "Regular"
        }
        return "AlegreyaSans-" + italicName(cut, italic)
    }

    /// PostScript-Name des Serifen-Schnitts (Regular bis Black, je mit Kursiv; leichte Gewichte werden Regular).
    static func serifName(for weight: Font.Weight, italic: Bool = false) -> String {
        let cut: String
        switch weight {
        case .medium: cut = "Medium"
        case .semibold, .bold: cut = "Bold"
        case .heavy: cut = "ExtraBold"
        case .black: cut = "Black"
        default: cut = "Regular"
        }
        return "Alegreya-" + italicName(cut, italic)
    }

    private static func italicName(_ cut: String, _ italic: Bool) -> String {
        guard italic else { return cut }
        return cut == "Regular" ? "Italic" : cut + "Italic"
    }

    /// Grundgröße je Textstil. Alegreya hat eine kleine x-Höhe (0,46 em statt 0,51 bei SF) und läuft schmal –
    /// deshalb rund 10 % größer als die Systemschrift, damit Lesegröße und Zeilenlänge passen.
    static func size(for style: Font.TextStyle) -> CGFloat {
        #if os(macOS)
        switch style {
        case .largeTitle: 29
        case .title: 24
        case .title2: 19
        case .title3: 16.5
        case .callout: 13.5
        case .subheadline: 12.5
        case .footnote, .caption: 11.5
        case .caption2: 11
        default: 14.5
        }
        #else
        switch style {
        case .largeTitle: 37
        case .title: 31
        case .title2: 24.5
        case .title3: 22
        case .callout: 17.5
        case .subheadline: 16.5
        case .footnote: 14.5
        case .caption: 13.5
        case .caption2: 12.5
        default: 19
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
    /// Alegreya Sans (Bedienung, Claude) im Textstil `style`, skaliert mit Dynamic Type.
    static func sans(_ style: Font.TextStyle = .body, weight: Font.Weight? = nil, italic: Bool = false) -> Font {
        let name = Hausschrift.sansName(for: weight ?? Hausschrift.defaultWeight(for: style), italic: italic)
        return .custom(name, size: Hausschrift.size(for: style), relativeTo: style)
    }

    /// Alegreya Sans in fester Größe (für Zahlen, Symbole, Kacheln), skaliert relativ zu `relativeTo`.
    static func sans(size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(Hausschrift.sansName(for: weight), size: size, relativeTo: style)
    }

    /// Alegreya (Serife) für deinen eigenen Text, skaliert mit Dynamic Type.
    static func serif(_ style: Font.TextStyle = .body, weight: Font.Weight? = nil, italic: Bool = false) -> Font {
        let name = Hausschrift.serifName(for: weight ?? Hausschrift.defaultWeight(for: style), italic: italic)
        return .custom(name, size: Hausschrift.size(for: style), relativeTo: style)
    }
}

#if canImport(UIKit)
import UIKit

extension Hausschrift {
    /// Navigationstitel und Segmentknöpfe von UIKit ebenfalls in der Hausschrift.
    @MainActor static func applyUIKitAppearance() {
        func font(_ name: String, _ style: UIFont.TextStyle, _ size: CGFloat, maximum: CGFloat? = nil) -> UIFont {
            let base = UIFont(name: name, size: size) ?? .preferredFont(forTextStyle: style)
            guard let maximum else { return UIFontMetrics(forTextStyle: style).scaledFont(for: base) }
            return UIFontMetrics(forTextStyle: style).scaledFont(for: base, maximumPointSize: maximum)
        }
        let nav = UINavigationBar.appearance()
        nav.titleTextAttributes = [.font: font("AlegreyaSans-Bold", .headline, 19)]
        nav.largeTitleTextAttributes = [.font: font("Alegreya-Bold", .largeTitle, 37)]
        // Segmente stehen oft in der Navigationsleiste (Kommentar-Filter): ungedeckelt liefen sie bei
        // Bedienungshilfe-Größen seitlich aus dem Bild.
        UISegmentedControl.appearance().setTitleTextAttributes(
            [.font: font("AlegreyaSans-Medium", .footnote, 15, maximum: 18)], for: .normal)
    }
}
#endif

// MARK: Satzmaße

extension Hausschrift {
    /// Zeilenabstand deines Texts im Editor – Bleistift- und Kartenansicht setzen denselben, damit beim Wechsel
    /// nichts springt.
    static let bodyLineSpacing: CGFloat = 8

    /// Abstand von der Titelzeile bis zur ersten Textzeile in Leseansichten (Bleistift, Karten) – gemessen so, dass
    /// die erste Zeile dort steht, wo sie im Editor steht (Inhaltsrand plus Innenabstand des Text-Views).
    static var editorTextTop: CGFloat {
        #if os(macOS)
        17
        #else
        20
        #endif
    }

    /// Seitlicher Einzug der Textzeilen im Editor (`lineFragmentPadding` bzw. auf dem Mac zusätzlich der Innenabstand
    /// des `NSTextView`) – Leseansichten rücken ihren Text genauso ein.
    static var editorTextInset: CGFloat {
        #if os(macOS)
        12
        #else
        5
        #endif
    }

    /// Tatsächliche Zeilenhöhe der Serife (Alegreya, `lineHeight` samt Zeilenzwischenraum der Schrift) im Stil `style`,
    /// skaliert wie `Font.serif(style)` – also mit Dynamic Type (`UIFontMetrics`). Mac: ohne Dynamic Type.
    @MainActor
    static func serifLineHeight(_ style: Font.TextStyle = .body, weight: Font.Weight? = nil,
                                dynamicTypeSize: DynamicTypeSize = .large) -> CGFloat {
        let name = serifName(for: weight ?? defaultWeight(for: style))
        let size = size(for: style)
        #if canImport(UIKit)
        let base = UIFont(name: name, size: size) ?? .systemFont(ofSize: size)
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let font = UIFontMetrics(forTextStyle: uiTextStyle(style)).scaledFont(for: base, compatibleWith: traits)
        return font.lineHeight
        #elseif canImport(AppKit)
        let font = NSFont(name: name, size: size) ?? .systemFont(ofSize: size)
        return NSLayoutManager().defaultLineHeight(for: font)
        #else
        return size * 1.2
        #endif
    }

    /// Abstand zwischen zwei Absätzen, wie ihn der Editor setzt: Absätze trennt dort eine Leerzeile, und nach jeder
    /// Zeile (auch der leeren) steht der Zeilenabstand. Zwischen zwei `Text`-Absätzen fehlt also eine ganze Zeile
    /// plus zweimal der Zeilenabstand.
    @MainActor
    static func paragraphGap(dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        (serifLineHeight(.body, dynamicTypeSize: dynamicTypeSize) + 2 * bodyLineSpacing).rounded()
    }

    #if canImport(UIKit)
    private static func uiTextStyle(_ style: Font.TextStyle) -> UIFont.TextStyle {
        switch style {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
    #endif
}
