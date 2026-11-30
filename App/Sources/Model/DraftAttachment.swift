import Foundation
import SwiftData
import KopfstimmeKit

/// Material zu einem Entwurf: Foto (bereits verkleinert, ohne EXIF) oder PDF.
@Model
final class DraftAttachment {
    /// Stabil – wird im Markdown als `kopfstimme-image://<id>` referenziert.
    var id: String = UUID().uuidString
    var kindRaw: String = AttachmentKind.image.rawValue
    var mediaType: String = "image/jpeg"
    /// Nur über `init` oder `replaceData(_:)` setzen, damit `byteCount` stimmt.
    @Attribute(.externalStorage) var data: Data?
    /// Größe von `data` in Bytes – damit Ansichten nicht alle Blobs laden müssen, um Größen zu summieren.
    var byteCount: Int = 0
    var filename: String = ""
    var caption: String = ""
    var altText: String = ""
    var order: Int = 0

    // WordPress-Cache, damit Fotos nur einmal hochgeladen werden.
    var wpMediaID: Int?
    var wpSourceURL: String?
    /// Das komplette `WPMedia` als JSON (Round-Trip über dessen eigene Codable-Implementierung).
    var wpMediaJSON: Data?

    var draft: Draft?

    init(kind: AttachmentKind, mediaType: String, data: Data, filename: String = "", order: Int = 0) {
        self.id = UUID().uuidString
        self.kindRaw = kind.rawValue
        self.mediaType = mediaType
        self.data = data
        self.byteCount = data.count
        self.filename = filename
        self.order = order
    }
}

extension DraftAttachment {
    var kind: AttachmentKind { AttachmentKind(rawValue: kindRaw) ?? .image }

    /// Für die Stil-Engine; `nil`, wenn die Daten fehlen (z. B. noch nicht aus iCloud geladen).
    var briefingAttachment: BriefingAttachment? {
        guard let data else { return nil }
        switch kind {
        case .image:
            return BriefingAttachment(id: id, kind: .image(mediaType: mediaType), data: data, caption: caption)
        case .pdf:
            return BriefingAttachment(id: id, kind: .pdf, data: data, caption: caption.nonEmpty ?? filename)
        }
    }

    /// Daten ersetzen und `byteCount` mitführen.
    func replaceData(_ newData: Data?) {
        data = newData
        byteCount = newData?.count ?? 0
    }

    /// Größe ohne Blob-Zugriff; nur alte Einträge ohne `byteCount` laden die Daten (bis `backfillByteCount` lief).
    var sizeInBytes: Int {
        byteCount > 0 ? byteCount : (data?.count ?? 0)
    }

    /// Trägt `byteCount` für alte Einträge nach (einmalig beim Start, nicht im View-Body).
    func backfillByteCount() {
        if byteCount == 0, let size = data?.count, size > 0 { byteCount = size }
    }

    /// Bereits hochgeladenes Medium, falls vorhanden.
    var cachedMedia: WPMedia? {
        JSONCoding.decode(WPMedia.self, from: wpMediaJSON)
    }

    func store(_ media: WPMedia) {
        wpMediaID = media.id
        wpSourceURL = media.sourceURL.absoluteString
        wpMediaJSON = JSONCoding.encode(media)
    }

    /// Medien-Cache verwerfen (z. B. nach einem Blog-Wechsel – die IDs gehören zum alten Blog).
    func clearMediaCache() {
        wpMediaID = nil
        wpSourceURL = nil
        wpMediaJSON = nil
    }

    /// Alt-Text aus dem Markdown des Entwurfs: `![Alt](kopfstimme-image://<id> "Bildunterschrift")`.
    /// `nil`, wenn das Bild dort nicht vorkommt oder der Alt-Text leer ist.
    func markdownAltText(in markdown: String) -> String? {
        let marker = "](" + Gutenberg.imageScheme + id
        for line in markdown.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let hit = line.range(of: marker) else { continue }
            // Direkt nach der ID muss die Referenz enden (Leerzeichen vor dem Titel oder schließende Klammer).
            let rest = line[hit.upperBound...]
            guard rest.first == ")" || rest.first == " " else { continue }
            let head = line[..<hit.lowerBound]
            guard let open = head.range(of: "![", options: .backwards) else { continue }
            return String(head[open.upperBound...]).nonEmpty?.trimmed
        }
        return nil
    }

    /// Alt-Text für WordPress: der im Material gepflegte, sonst der aus dem Markdown – damit beide nicht auseinanderlaufen.
    func effectiveAltText(markdown: String) -> String? {
        altText.nonEmpty?.trimmed ?? markdownAltText(in: markdown)
    }

    /// Dateiname für den Upload, z. B. „mein-post-2.jpg“.
    func uploadFilename(base: String, index: Int) -> String {
        let ext = mediaType == "image/png" ? "png" : "jpg"
        let stem = base.nonEmpty ?? "kopfstimme"
        return "\(stem)-\(index + 1).\(ext)"
    }
}
