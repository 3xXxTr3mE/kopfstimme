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
