import SwiftUI

/// Für `.borderedProminent`-Knöpfe in Listen und Formularen: Dort färbt SwiftUI das Symbol eines
/// Labels in der Akzentfarbe – lila auf lila ist unsichtbar. Das Symbol folgt hier der Schrift:
/// in `Paper.onAccent`, solange der Knopf aktiv ist, sonst gedimmt wie der Text.
struct ProminentLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        ProminentLabel(configuration: configuration)
    }

    private struct ProminentLabel: View {
        let configuration: LabelStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            HStack(spacing: 8) {
                configuration.icon
                    .foregroundStyle(isEnabled ? AnyShapeStyle(Paper.onAccent) : AnyShapeStyle(.secondary))
                configuration.title
            }
        }
    }
}

extension LabelStyle where Self == ProminentLabelStyle {
    /// Symbol in `Paper.onAccent` auf hervorgehobenen Knöpfen (siehe `ProminentLabelStyle`).
    static var prominent: ProminentLabelStyle { ProminentLabelStyle() }
}
