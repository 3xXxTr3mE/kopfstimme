import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Bildaufbereitung nur mit ImageIO – läuft identisch auf iOS und macOS.
/// Neu-Kodieren eines `CGImage` ohne Eigenschaften entfernt EXIF- und GPS-Daten vollständig.
enum ImageProcessor {
    /// Verkleinert auf max. `maxPixel` (lange Kante), dreht korrekt, JPEG-Qualität 0,85, ohne Metadaten.
    static func prepareForUpload(_ data: Data, maxPixel: Int = 2000, quality: Double = 0.85) -> Data? {
        guard let image = downscaled(data, maxPixel: maxPixel) else { return nil }
        return jpegData(from: image, quality: quality)
    }

    /// Kleines Vorschaubild zum Anzeigen.
    static func thumbnail(_ data: Data, maxPixel: Int = 240) -> CGImage? {
        downscaled(data, maxPixel: maxPixel)
    }

    /// Wie `thumbnail`, läuft aber garantiert abseits des Main Actors (für Listen/Chips in der UI).
    @concurrent
    nonisolated static func thumbnailInBackground(_ data: Data, maxPixel: Int = 240) async -> CGImage? {
        downscaled(data, maxPixel: maxPixel)
    }

    /// Variante, die die Daten erst im Hintergrund lädt (z. B. `{ attachment.data }` aus einem eigenen Kontext).
    @concurrent
    nonisolated static func thumbnailInBackground(maxPixel: Int = 240,
                                                  loading load: @Sendable () -> Data?) async -> CGImage? {
        guard let data = load() else { return nil }
        return downscaled(data, maxPixel: maxPixel)
    }

    /// Nimmt ImageIO mit diesem Format?
    static func isImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 0
    }

    // MARK: Kameradaten

    /// Kameradaten aus EXIF/TIFF als eine Zeile Material, z. B.
    /// „Foto: Fujifilm X100VI, 23 mm, f/2, 1/250 s, ISO 400, 12. Nov. 2026“.
    /// Liest bewusst **nie** GPS-Daten. `nil`, wenn das Bild keine verwertbaren Angaben hat.
    /// Muss mit den Originaldaten laufen – nach `prepareForUpload` sind die Metadaten weg.
    static func photoFacts(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }
        // Nur diese beiden Wörterbücher – kCGImagePropertyGPSDictionary wird nicht angefasst.
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]

        var parts: [String] = []
        if let camera = cameraName(make: tiff[kCGImagePropertyTIFFMake] as? String,
                                   model: tiff[kCGImagePropertyTIFFModel] as? String) {
            parts.append(camera)
        }
        if let lens = (exif[kCGImagePropertyExifLensModel] as? String)?.trimmingCharacters(in: .whitespaces),
           !lens.isEmpty,
           // iPhone-Objektive heißen z. B. „iPhone 15 Pro back camera 6.86mm f/1.78“ – doppelt, also weglassen.
           !((tiff[kCGImagePropertyTIFFModel] as? String)?.nonEmpty.map { lens.localizedCaseInsensitiveContains($0) } ?? false) {
            parts.append(lens)
        }
        if let focal = number(exif[kCGImagePropertyExifFocalLength]), focal > 0 {
            parts.append("\(Int(focal.rounded())) mm")
        }
        if let aperture = number(exif[kCGImagePropertyExifFNumber]), aperture > 0 {
            parts.append("f/" + decimal(aperture, maxFractionDigits: 1))
        }
        if let exposure = number(exif[kCGImagePropertyExifExposureTime]), exposure > 0 {
            parts.append(exposureText(exposure))
        }
        if let isoValues = exif[kCGImagePropertyExifISOSpeedRatings] as? [Any],
           let iso = isoValues.first.flatMap(number), iso > 0 {
            parts.append("ISO \(Int(iso))")
        }
        if let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String
            ?? tiff[kCGImagePropertyTIFFDateTime] as? String,
           let date = exifDate(raw) {
            parts.append(date.formatted(.dateTime.day().month(.abbreviated).year()
                .locale(Locale(identifier: "de_DE"))))
        }
        guard !parts.isEmpty else { return nil }
        return "Foto: " + parts.joined(separator: ", ")
    }

    /// „FUJIFILM“ + „X100VI“ → „Fujifilm X100VI“; steckt der Hersteller schon im Modell, nur das Modell.
    private static func cameraName(make: String?, model: String?) -> String? {
        let model = model?.trimmingCharacters(in: .whitespaces).nonEmpty
        var make = make?.trimmingCharacters(in: .whitespaces).nonEmpty
        if let current = make {
            // Firmenzusätze weglassen („NIKON CORPORATION“ → „NIKON“).
            let suffixes = [" CORPORATION", " CORP.", " IMAGING CORP.", " COMPANY", " CO., LTD.", " INC."]
            var cleaned = current
            for suffix in suffixes where cleaned.uppercased().hasSuffix(suffix) {
                cleaned = String(cleaned.dropLast(suffix.count))
            }
            // Reine Großschreibung wirkt wie Schreien – „FUJIFILM“ → „Fujifilm“.
            if cleaned == cleaned.uppercased(), cleaned.count > 3 { cleaned = cleaned.capitalized }
            make = cleaned
        }
        switch (make, model) {
        case let (make?, model?):
            let firstWord = make.split(separator: " ").first.map(String.init) ?? make
            return model.localizedCaseInsensitiveContains(firstWord) ? model : "\(make) \(model)"
        case let (make?, nil): return make
        case let (nil, model?): return model
        default: return nil
        }
    }

    private static func number(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber: number.doubleValue
        case let double as Double: double
        case let int as Int: Double(int)
        default: nil
        }
    }

    /// Dezimalzahl ohne überflüssige Nullen, mit Punkt (fotografische Schreibweise: f/1.8).
    private static func decimal(_ value: Double, maxFractionDigits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0...maxFractionDigits))
            .locale(Locale(identifier: "en_US_POSIX")).grouping(.never))
    }

    /// 0,004 → „1/250 s“, 2,5 → „2.5 s“.
    private static func exposureText(_ seconds: Double) -> String {
        if seconds < 1 {
            return "1/\(Int((1 / seconds).rounded())) s"
        }
        return decimal(seconds, maxFractionDigits: 1) + " s"
    }

    /// EXIF-Datum „2026:11:12 14:03:21“.
    private static func exifDate(_ raw: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: raw.trimmingCharacters(in: .whitespaces))
    }

    private static func downscaled(_ data: Data, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func jpegData(from image: CGImage, quality: Double) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return nil }
        let properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
