import SwiftUI

/// Knöpfe in der Hausschrift – auch auf dem Mac.
///
/// macOS zeichnet Standard-, `.bordered`- und `.borderedProminent`-Knöpfe mit AppKit und übernimmt dabei die
/// Schrift aus der Umgebung nicht: Ohne Schrift direkt am Beschriftungstext stehen sie in SF statt in
/// Alegreya Sans. Dieser Stil setzt die Umgebungsschrift (Standard: `.sans()`) an die Beschriftung und reicht
/// den Knopf an den eigentlichen Stil weiter – Aussehen, Rolle, Standardknopf (⏎) und Symbolleisten-Darstellung
/// bleiben die des Systems. Auf iOS greift die Umgebungsschrift ohnehin; dort ist der Stil wirkungsgleich.
///
/// Auf gefüllten Akzentflächen (`.hausschriftProminent`) steht die Beschriftung in `Paper.onAccent`: je Akzent und
/// Modus Weiß oder Fast-Schwarz – Weiß auf den hellen Akzenten des Dunkelmodus käme nur auf etwa 2,4:1.
struct HausschriftButtonStyle<Base: PrimitiveButtonStyle>: PrimitiveButtonStyle {
    let base: Base
    /// Beschriftung in `Paper.onAccent` (gefüllte Akzentfläche). Die Farbe liest erst die Ansicht – so folgt sie dem Theme.
    var onAccent = false

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        #if os(macOS)
        HausschriftButton(configuration: configuration, base: base, onAccent: onAccent)
        #else
        if onAccent {
            HausschriftButton(configuration: configuration, base: base, onAccent: onAccent)
        } else {
            base.makeBody(configuration: configuration)
        }
        #endif
    }
}

private struct HausschriftButton<Base: PrimitiveButtonStyle>: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let base: Base
    let onAccent: Bool
    @Environment(\.font) private var font

    var body: some View {
        Button(role: configuration.role, action: configuration.trigger) {
            if onAccent {
                configuration.label.font(font ?? .sans()).foregroundStyle(Paper.onAccent)
            } else {
                configuration.label.font(font ?? .sans())
            }
        }
        .buttonStyle(base)
    }
}

extension PrimitiveButtonStyle where Self == HausschriftButtonStyle<DefaultButtonStyle> {
    /// Systemstil je nach Ort (Formular, Symbolleiste, Blatt) – in der Hausschrift. Einmal an der Wurzel setzen.
    static var hausschrift: Self { .init(base: .automatic) }
}

extension PrimitiveButtonStyle where Self == HausschriftButtonStyle<BorderedButtonStyle> {
    /// `.bordered` in der Hausschrift.
    static var hausschriftBordered: Self { .init(base: .bordered) }
}

extension PrimitiveButtonStyle where Self == HausschriftButtonStyle<BorderedProminentButtonStyle> {
    /// `.borderedProminent` in der Hausschrift.
    static var hausschriftProminent: Self { .init(base: .borderedProminent, onAccent: true) }
}
