import SwiftUI
import KopfstimmeKit

/// „Das hab ich verstanden“: kompakte Rückmeldung nach dem Sortieren – Thema, Stimmung, Länge, der persönliche
/// Moment und wie viel Material da ist. Die Werte kommen aus dem Entwurf (also inklusive deiner Änderungen).
struct ExtractionSummary: View {
    @Bindable var draft: Draft
    let extraction: BriefingExtraction
    @Binding var detailsExpanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(draft.topic.nonEmpty ?? "Noch kein Thema")
                    .font(.headline)
                    .foregroundStyle(draft.topic.nonEmpty == nil ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("\(Image(systemName: draft.mood.symbol)) \(facts)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if let moment = draft.personalMoment.nonEmpty {
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color.accentColor.opacity(0.6))
                            .frame(width: 3)
                            .accessibilityHidden(true)
                        Text("„\(moment.trimmed)“")
                            .font(.callout.italic())
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Persönlicher Moment: \(moment)")
                }

                Text(counts)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)

            Button {
                withAnimation(reduceMotion ? nil : .snappy) { detailsExpanded = true }
            } label: {
                Label("Im Detail ansehen und ändern", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.borderless)
            .disabled(detailsExpanded)
        } header: {
            Text("Das hab ich verstanden")
        }
    }

    /// Stimmung · Länge (ca. Wörter) · Kategorie
    private var facts: String {
        var parts: [String] = [draft.mood.label, "\(draft.length.label) (ca. \(draft.length.approxWords) Wörter)"]
        if let category = draft.category { parts.append(category) }
        return parts.joined(separator: " · ")
    }

    private var counts: String {
        let points = draft.notes.split(whereSeparator: \.isNewline)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        let links = draft.links.count
        let photos = draft.sortedAttachments.filter { $0.kind == .image }.count
        var parts = [points == 1 ? "1 Stichpunkt" : "\(points) Stichpunkte",
                     links == 1 ? "1 Link" : "\(links) Links"]
        if photos > 0 { parts.append(photos == 1 ? "1 Foto" : "\(photos) Fotos") }
        return parts.joined(separator: " · ")
    }
}
