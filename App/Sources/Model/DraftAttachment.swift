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
    @Attribute(.externalStorage) var data: Data?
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

    /// Bereits hochgeladenes Medium, falls vorhanden.
    var cachedMedia: WPMedia? {
        JSONCoding.decode(WPMedia.self, from: wpMediaJSON)
    }

    func store(_ media: WPMedia) {
        wpMediaID = media.id
        wpSourceURL = media.sourceURL.absoluteString
        wpMediaJSON = JSONCoding.encode(media)
    }

    /// Dateiname für den Upload, z. B. „mein-post-2.jpg“.
    func uploadFilename(base: String, index: Int) -> String {
        let ext = mediaType == "image/png" ? "png" : "jpg"
        let stem = base.nonEmpty ?? "kopfstimme"
        return "\(stem)-\(index + 1).\(ext)"
    }
}
