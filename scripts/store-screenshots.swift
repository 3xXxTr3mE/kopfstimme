#!/usr/bin/env swift
// Rendert ein App-Store-Marketing-Bild: Überschrift (+ optionale Unterzeile) über einer App-Aufnahme
// auf ruhigem Verlauf in der Akzentfarbe (#6E4BF2). Ausgabe: PNG ohne Alphakanal in exakt der Zielgröße.
//
// Aufruf:
//   swift scripts/store-screenshots.swift --size 1320x2868 --in roh.png --out fertig.png \
//       --title "Kopf ausleeren. Fertig." [--subtitle "…"] [--theme light|dark] [--fix-window-corner]
//
// --size               Zielgröße in Pixeln (iPhone 6,9″ 1320x2868, iPad 13″ 2064x2752, Mac 2880x1800)
// --theme dark         dunklerer Verlauf (für ein Dunkelmodus-Motiv)
// --crop-bottom N     schneidet N Pixel unten von der Aufnahme ab (z. B. angeschnittene Zeilen samt Ziehgriff)
// --fix-window-corner  übermalt den Fenster-Ziehgriff unten rechts in iPad-Aufnahmen (iPadOS-Fenstermodus)
//
// Rohaufnahmen: Simulator per `xcrun simctl io <udid> screenshot`, Mac per `screencapture -o -l <fenster>`;
// Demo-Startargumente siehe README („Demo-Modus“).

import AppKit
import CoreGraphics
import Foundation

// MARK: Argumente

var options: [String: String] = [:]
var flags: Set<String> = []
var argIterator = CommandLine.arguments.dropFirst().makeIterator()
while let arg = argIterator.next() {
    guard arg.hasPrefix("--") else { continue }
    let key = String(arg.dropFirst(2))
    if ["fix-window-corner"].contains(key) {
        flags.insert(key)
    } else if let value = argIterator.next() {
        options[key] = value
    }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

guard let sizeText = options["size"], let input = options["in"], let output = options["out"],
      let title = options["title"] else {
    fail("Aufruf: --size WxH --in roh.png --out fertig.png --title \"…\" [--subtitle \"…\"] [--theme light|dark] [--crop-bottom N] [--fix-window-corner]")
}
let sizeParts = sizeText.split(separator: "x").compactMap { Int($0) }
guard sizeParts.count == 2 else { fail("--size muss WxH sein") }
let width = sizeParts[0], height = sizeParts[1]
let subtitle = options["subtitle"]
let isDark = options["theme"] == "dark"

guard let source = NSImage(contentsOfFile: input),
      let rawImage = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fail("Kann \(input) nicht lesen")
}

// MARK: Rohbild vorbereiten

/// iPadOS zeigt im Fenstermodus unten rechts einen Ziehgriff – mit der Farbe links daneben übermalen.
func removingWindowCorner(_ image: CGImage) -> CGImage {
    let w = image.width, h = image.height
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let patch = max(60, w / 22)
    // Farbe vom rechten Rand knapp über dem Griff – dort liegt immer der Fensterhintergrund, kein Inhalt.
    guard let data = ctx.data else { return image }
    let bytesPerRow = ctx.bytesPerRow
    let sx = w - 4, sy = h - patch - 10 // im Speicher von oben gezählt
    let pixels = data.bindMemory(to: UInt8.self, capacity: bytesPerRow * h)
    let offset = sy * bytesPerRow + sx * 4
    let color = CGColor(srgbRed: CGFloat(pixels[offset]) / 255, green: CGFloat(pixels[offset + 1]) / 255,
                        blue: CGFloat(pixels[offset + 2]) / 255, alpha: 1)
    ctx.setFillColor(color)
    ctx.fill(CGRect(x: w - patch, y: 0, width: patch, height: patch))
    return ctx.makeImage() ?? image
}

let cropBottom = Int(options["crop-bottom"] ?? "") ?? 0
let croppedImage = cropBottom > 0
    ? (rawImage.cropping(to: CGRect(x: 0, y: 0, width: rawImage.width, height: rawImage.height - cropBottom)) ?? rawImage)
    : rawImage
let shot = flags.contains("fix-window-corner") ? removingWindowCorner(croppedImage) : croppedImage

// MARK: Leinwand

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                          space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
    fail("Kein Grafikkontext")
}
let W = CGFloat(width), H = CGFloat(height)

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

// Verlauf: oben etwas heller, unten etwas tiefer – ruhig, ohne harte Kanten.
let stops: [CGColor] = isDark
    ? [rgb(0x2B1C6E), rgb(0x1A1046), rgb(0x0F0A2C)]
    : [rgb(0x8466F6), rgb(0x6E4BF2), rgb(0x5634D8)]
let gradient = CGGradient(colorsSpace: colorSpace, colors: stops as CFArray, locations: [0, 0.5, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: W * 0.2, y: H), end: CGPoint(x: W * 0.8, y: 0),
                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
// Weicher Lichtschein oben.
let glow = CGGradient(colorsSpace: colorSpace,
                      colors: [rgb(0xFFFFFF, isDark ? 0.10 : 0.18), rgb(0xFFFFFF, 0)] as CFArray,
                      locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: W * 0.5, y: H * 1.02), startRadius: 0,
                       endCenter: CGPoint(x: W * 0.5, y: H * 1.02), endRadius: max(W, H) * 0.55, options: [])

// MARK: Layout

let isLandscape = W > H
let isPhone = H / W > 2
let titleSize: CGFloat = isLandscape ? H * 0.068 : (isPhone ? W * 0.082 : W * 0.062)
let subtitleSize = titleSize * (isPhone ? 0.44 : 0.46)
let topMargin: CGFloat = isLandscape ? H * 0.055 : (isPhone ? H * 0.052 : H * 0.045)
let bottomMargin: CGFloat = isLandscape ? H * 0.05 : H * 0.035
let textGap = titleSize * 0.28
let imageGap = titleSize * (isLandscape ? 0.62 : 0.72)

let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
paragraph.lineBreakMode = .byWordWrapping
let titleFont = NSFont.systemFont(ofSize: titleSize, weight: .bold)
let titleAttributes: [NSAttributedString.Key: Any] = [
    .font: titleFont, .foregroundColor: NSColor.white, .paragraphStyle: paragraph, .kern: -titleSize * 0.012,
]
let subtitleAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: subtitleSize, weight: .medium),
    .foregroundColor: NSColor.white.withAlphaComponent(0.82), .paragraphStyle: paragraph,
]
let textWidth = W * (isLandscape ? 0.7 : 0.9)
let titleString = NSAttributedString(string: title, attributes: titleAttributes)
let titleBox = titleString.boundingRect(with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
                                        options: [.usesLineFragmentOrigin, .usesFontLeading])
let subtitleString = subtitle.map { NSAttributedString(string: $0, attributes: subtitleAttributes) }
let subtitleBox = subtitleString?.boundingRect(with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
                                               options: [.usesLineFragmentOrigin, .usesFontLeading]) ?? .zero

let textBlockHeight = ceil(titleBox.height) + (subtitleString != nil ? textGap + ceil(subtitleBox.height) : 0)

// App-Bild so groß wie möglich unter dem Text.
let imageTop = topMargin + textBlockHeight + imageGap
let availableHeight = H - imageTop - bottomMargin
let availableWidth = W * (isLandscape ? 0.86 : 0.88)
let shotAspect = CGFloat(shot.width) / CGFloat(shot.height)
var imageHeight = availableHeight
var imageWidth = imageHeight * shotAspect
if imageWidth > availableWidth {
    imageWidth = availableWidth
    imageHeight = imageWidth / shotAspect
}
let imageRect = CGRect(x: (W - imageWidth) / 2, y: bottomMargin + (availableHeight - imageHeight),
                       width: imageWidth, height: imageHeight)
// Ecken wie das Gerät: iPhone stark gerundet, iPad mittel, Mac-Fenster dezent.
let cornerRadius = imageWidth * (isLandscape ? 0.014 : (isPhone ? 0.12 : 0.035))

// MARK: Zeichnen

NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

// Text (AppKit: Ursprung unten links).
let titleOrigin = CGPoint(x: (W - textWidth) / 2, y: H - topMargin - ceil(titleBox.height))
titleString.draw(with: CGRect(origin: titleOrigin, size: CGSize(width: textWidth, height: ceil(titleBox.height))),
                 options: [.usesLineFragmentOrigin, .usesFontLeading])
if let subtitleString {
    let y = titleOrigin.y - textGap - ceil(subtitleBox.height)
    subtitleString.draw(with: CGRect(x: (W - textWidth) / 2, y: y, width: textWidth, height: ceil(subtitleBox.height)),
                        options: [.usesLineFragmentOrigin, .usesFontLeading])
}

// Weicher Schatten.
let path = CGPath(roundedRect: imageRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -W * 0.012), blur: W * 0.05, color: rgb(0x14093F, isDark ? 0.6 : 0.42))
ctx.addPath(path)
ctx.setFillColor(rgb(0xFFFFFF))
ctx.fillPath()
ctx.restoreGState()

// Aufnahme, auf die Rundung beschnitten.
ctx.saveGState()
ctx.addPath(path)
ctx.clip()
ctx.interpolationQuality = .high
ctx.draw(shot, in: imageRect)
ctx.restoreGState()

// Feine Kante, damit helle Aufnahmen sich vom Verlauf lösen.
ctx.addPath(path)
ctx.setStrokeColor(rgb(0xFFFFFF, 0.22))
ctx.setLineWidth(max(2, W * 0.0015))
ctx.strokePath()

NSGraphicsContext.current = nil

// MARK: Speichern (PNG ohne Alpha)

guard let result = ctx.makeImage() else { fail("Kein Bild") }
let rep = NSBitmapImageRep(cgImage: result)
guard let png = rep.representation(using: .png, properties: [:]) else { fail("PNG fehlgeschlagen") }
do {
    try FileManager.default.createDirectory(at: URL(fileURLWithPath: output).deletingLastPathComponent(),
                                            withIntermediateDirectories: true)
    try png.write(to: URL(fileURLWithPath: output))
} catch {
    fail("Schreiben fehlgeschlagen: \(error)")
}
print("\(output) \(width)x\(height)")
