import SwiftUI

/// Fortschritt beim Stil-Lernen: Balken mit Prozent und aktuellem Schritt. Der Wert ist eine Schätzung
/// (Posts laden → Claude denkt → Dossier entsteht) und läuft nie rückwärts.
struct StyleLearningProgressRow: View {
    let status: String
    let progress: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(status)
                    .font(.gotham(.callout))
                Spacer(minLength: 8)
                if let progress {
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                        .font(.gotham(.callout, weight: .medium).monospacedDigit())
                        .contentTransition(.numericText())
                }
            }
            if let progress {
                ProgressView(value: progress)
            } else {
                ProgressView().controlSize(.small)
            }
            Text("Lass die App offen – der Bildschirm bleibt so lange an.")
                .font(.gotham(.footnote))
                .foregroundStyle(.secondary)
        }
        .animation(.easeOut(duration: 0.3), value: progress)
        .accessibilityElement(children: .combine)
        .accessibilityValue(progress.map { "\(Int(($0 * 100).rounded())) Prozent" } ?? "")
    }
}
