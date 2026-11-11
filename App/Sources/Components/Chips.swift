import SwiftUI
import CoreGraphics
import KopfstimmeKit

/// Stimmungsauswahl als Chips mit SF Symbols.
struct MoodChips: View {
    @Binding var selection: Mood

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Mood.allCases) { mood in
                let isSelected = mood == selection
                Button {
                    withAnimation(.snappy) { selection = mood }
                } label: {
                    Label(mood.label, systemImage: mood.symbol)
                        .font(.subheadline.weight(isSelected ? .semibold : .regular))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(isSelected ? Color.accentColor : Color.secondary)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// Dezenter Hinweis, dass Claude gerade arbeitet – mit Stopp-Knopf.
struct StreamingIndicator: View {
    let text: String
    var onStop: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .symbolEffect(.pulse)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(text.isEmpty ? "Schreibt gerade…" : text)
                .font(.footnote.weight(.medium))
                .lineLimit(1)
            if let onStop {
                Button(action: onStop) {
                    Image(systemName: "stop.fill")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stopp")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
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
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .task(id: attachment.id) {
            guard attachment.kind == .image, let data = attachment.data else { return }
            image = ImageProcessor.thumbnail(data, maxPixel: Int(size * 3))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(attachment.kind == .pdf ? "PDF \(attachment.filename)" : (attachment.caption.nonEmpty ?? "Foto"))
    }
}
