import SwiftUI
import CoreGraphics
import KopfstimmeKit

/// Stimmungsauswahl als Chips mit SF Symbols.
struct MoodChips: View {
    @Binding var selection: Mood
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Mood.allCases) { mood in
                chip(mood, isSelected: mood == selection)
            }
        }
        .padding(.vertical, 4)
    }

    /// Gewählt: gefüllt in Akzentfarbe (deutlich), sonst dezent umrandet.
    @ViewBuilder
    private func chip(_ mood: Mood, isSelected: Bool) -> some View {
        let button = Button {
            withAnimation(reduceMotion ? nil : .snappy) { selection = mood }
        } label: {
            // HStack statt Label, einzeilig mit fester Größe: In der Form-Zeile bekam das Label sonst
            // keine Breite für den Text – die Chips zerliefen zu hohen, leeren Säulen.
            HStack(spacing: 5) {
                Image(systemName: mood.symbol)
                Text(mood.label)
            }
            .font(.sans(chipStyle, weight: isSelected ? .medium : .regular))
            .lineLimit(1)
            .fixedSize()
        }
        .buttonBorderShape(.capsule)
        #if os(macOS)
        .controlSize(.regular)
        #endif
        .accessibilityAddTraits(isSelected ? .isSelected : [])

        if isSelected {
            button
                .buttonStyle(.hausschriftProminent)
                .tint(.accentColor)
        } else {
            button
                .buttonStyle(.hausschriftBordered)
                // Nicht gewählte Chips in Primärfarbe – `.secondary` als Tint wäre zu kontrastarm.
                .tint(.primary)
        }
    }

    private var chipStyle: Font.TextStyle {
        #if os(macOS)
        .callout
        #else
        .subheadline
        #endif
    }
}

/// Dezenter Hinweis, dass Claude gerade arbeitet – mit Stopp-Knopf.
/// Ansagen übernimmt `announcesProgress(of:)` am Entwurf – hier nur Anzeige und Stopp.
struct StreamingIndicator: View {
    let text: String
    var onStop: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .symbolEffect(.pulse, isActive: !reduceMotion)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(text.isEmpty ? "Schreibt gerade…" : text)
                .font(.sans(.footnote, weight: .medium))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
            if let onStop {
                Button(action: onStop) {
                    Image(systemName: "stop.fill")
                        .font(.sans(.footnote))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Schreiben stoppen")
                .help("Schreiben stoppen (⌘.)")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, onStop == nil ? 14 : 2)
        .padding(.vertical, onStop == nil ? 8 : 0)
        .glassEffect(.regular, in: .capsule)
    }
}

/// Vorschaubild eines Anhangs (Foto oder PDF-Symbol).
struct AttachmentThumb: View {
    let attachment: DraftAttachment
    var size: CGFloat = 56
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.12))
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: attachment.kind == .pdf ? "doc.richtext" : "photo")
                    .font(.sans(.title3))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .task(id: attachment.id) {
            guard attachment.kind == .image, let data = attachment.data else { return }
            let maxPixel = Int(size * 3)
            // Dekodieren abseits des Main Actors – sonst ruckelt jede Liste mit Fotos.
            image = await ImageProcessor.thumbnailInBackground(data, maxPixel: maxPixel)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(attachment.kind == .pdf ? "PDF \(attachment.filename)" : (attachment.caption.nonEmpty ?? "Foto"))
    }
}
