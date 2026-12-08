import SwiftUI
import WebKit
import os
import KopfstimmeKit

/// Blog-ähnliche Vorschau: Markdown → Gutenberg-HTML (wie in WordPress) mit lokalen Fotos als data:-URLs.
struct PreviewView: View {
    let html: String
    @State private var gate: PreviewLoadGate
    @State private var page: WebPage

    init(html: String) {
        self.html = html
        let gate = PreviewLoadGate()
        _gate = State(initialValue: gate)
        _page = State(initialValue: Self.makePage(gate: gate))
    }

    /// Abgeschottete Seite: kein JavaScript, keine Navigation außer dem eigenen Inhalt. Links öffnen sich nach
    /// einem Tipp extern im Browser bzw. Mail – die Vorschau selbst bleibt immer auf dem Text.
    static func makePage(gate: PreviewLoadGate) -> WebPage {
        var configuration = WebPage.Configuration()
        configuration.defaultNavigationPreferences.allowsContentJavaScript = false
        return WebPage(configuration: configuration, navigationDecider: PreviewNavigationDecider(gate: gate))
    }

    var body: some View {
        WebView(page)
            .task(id: html) {
            // Nur während dieses Ladens darf der Hauptrahmen navigieren – danach ist die Seite zu.
            gate.isLoading = true
            defer { gate.isLoading = false }
            do {
                for try await _ in page.load(html: html, baseURL: URL(string: "about:blank")!) {}
            } catch {
                // Vorschau ist nicht kritisch – Fehler beim Laden ignorieren.
            }
        }
        .accessibilityLabel("Vorschau des Blogposts")
    }
}

/// Offen nur, solange `PreviewView` ihr eigenes HTML lädt (Klasse, damit Ansicht und Entscheider sie teilen).
@MainActor
final class PreviewLoadGate {
    var isLoading = false
}

/// Lässt nur das Laden des eigenen HTML zu: Hauptrahmen, kein Link/Formular/Reload, about:blank (bzw. ohne URL)
/// und nur, während die Vorschau selbst lädt. Angetippte Links (http/https/mailto) gehen an das System;
/// alles andere (Weiterleitungen, Frames, Meta-Refresh, data:-Dokumente) wird verworfen.
private struct PreviewNavigationDecider: WebPage.NavigationDeciding {
    let gate: PreviewLoadGate

    func decidePolicy(for action: WebPage.NavigationAction,
                      preferences: inout WebPage.NavigationPreferences) async -> WKNavigationActionPolicy {
        preferences.allowsContentJavaScript = false
        let url = action.request.url
        let scheme = url?.scheme?.lowercased()
        let isMainFrame = action.target?.isMainFrame ?? false
        if gate.isLoading, isMainFrame, action.navigationType == .other, scheme == nil || scheme == "about" {
            return .allow
        }
        if action.navigationType == .linkActivated, let url, let scheme, ["http", "https", "mailto"].contains(scheme) {
            #if os(iOS)
            await UIApplication.shared.open(url)
            #elseif os(macOS)
            NSWorkspace.shared.open(url)
            #endif
            return .cancel
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "logPreview") {
            Logger.preview.debug("verworfen: \(String(url?.absoluteString.prefix(60) ?? "-"), privacy: .public) typ \(action.navigationType.rawValue)")
        }
        #endif
        return .cancel
    }
}

#if DEBUG
private extension Logger {
    static let preview = Logger(subsystem: "de.patrickrathjen.kopfstimme", category: "Vorschau")
}
#endif

/// Baut das Vorschau-HTML.
enum PreviewHTML {
    struct LocalImage {
        let mediaType: String
        let data: Data
        let caption: String
    }

    @MainActor
    static func make(for draft: Draft) -> String {
        var images: [String: LocalImage] = [:]
        for attachment in draft.sortedAttachments where attachment.kind == .image {
            if let data = attachment.data {
                images[attachment.id] = LocalImage(mediaType: attachment.mediaType, data: data, caption: attachment.caption)
            }
        }
        return document(title: draft.displayTitle, markdown: MarkdownTools.strippingLeadingTitle(draft.markdown), images: images)
    }

    static func document(title: String, markdown: String, images: [String: LocalImage]) -> String {
        // Bild-Referenzen durch Platzhalter ersetzen, nach der Block-Umwandlung durch <img> mit data:-URL.
        var text = markdown
        var replacements: [String: String] = [:]
        // ![Alt](kopfstimme-image://<id> "Bildunterschrift") – die Unterschrift ist optional.
        let pattern = #"!\[([^\]]*)\]\(kopfstimme-image://([^)\s]+)(?:\s+"([^"]*)")?\)"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            for (number, match) in matches.enumerated().reversed() {
                guard let whole = Range(match.range, in: text),
                      let altRange = Range(match.range(at: 1), in: text),
                      let idRange = Range(match.range(at: 2), in: text) else { continue }
                let token = "KSIMGTOKEN\(number)ENDTOKEN"
                let alt = String(text[altRange])
                let id = String(text[idRange])
                let inlineCaption = Range(match.range(at: 3), in: text).map { String(text[$0]) }
                if let image = images[id] {
                    let src = "data:\(image.mediaType);base64,\(image.data.base64EncodedString())"
                    var figure = "<figure><img src=\"\(src)\" alt=\"\(escape(alt))\">"
                    if let caption = inlineCaption?.nonEmpty ?? image.caption.nonEmpty {
                        figure += "<figcaption>\(escape(caption))</figcaption>"
                    }
                    figure += "</figure>"
                    replacements[token] = figure
                } else {
                    replacements[token] = ""
                }
                text.replaceSubrange(whole, with: token)
            }
        }

        var body = Gutenberg.blocks(fromMarkdown: text)
        for (token, html) in replacements {
            body = body.replacingOccurrences(of: token, with: html)
        }

        return """
        <!DOCTYPE html>
        <html lang="de"><head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; script-src 'none'; object-src 'none'; base-uri 'none'; media-src 'none'; frame-src 'none'; form-action 'none'">
        <style>\(css)</style>
        </head><body><article>
        <h1>\(escape(title))</h1>
        \(body)
        </article></body></html>
        """
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let css = """
    :root { color-scheme: light dark; --accent: #6e4bf2; --text: #1d1d1f; --bg: #ffffff; }
    @media (prefers-color-scheme: dark) { :root { --accent: #a08bff; --text: #f5f5f7; --bg: #1c1c1e; } }
    /* Systemschrift in der eingestellten Textgröße (Dynamic Type); 17 px nur als Rückfall, wo es -apple-system-body nicht gibt. */
    body { font-size: 17px; font: -apple-system-body; font-family: -apple-system, system-ui, sans-serif; line-height: 1.65;
           color: var(--text); background: var(--bg);
           margin: 0; padding: 28px 20px 96px; }
    article { max-width: 680px; margin: 0 auto; }
    h1 { font-size: 2em; line-height: 1.2; letter-spacing: -0.01em; margin: 0 0 0.8em; }
    h2 { font-size: 1.4em; margin-top: 1.8em; } h3 { font-size: 1.15em; margin-top: 1.5em; }
    img { max-width: 100%; height: auto; border-radius: 14px; display: block; }
    figure { margin: 1.6em 0; }
    /* Einbettungen (YouTube, Spotify …) zeigt erst WordPress – hier eine Karte mit dem Link. */
    .wp-block-embed { border: 1px solid color-mix(in srgb, var(--text) 18%, transparent); border-radius: 14px;
                      padding: 12px 16px; }
    .wp-block-embed::before { content: "Wird in WordPress eingebettet"; display: block; font-size: 0.8em;
                              font-weight: 600; color: var(--accent); margin-bottom: 4px; }
    .wp-block-embed__wrapper { overflow-wrap: anywhere; font-size: 0.9em; }
    /* Gedämpft per color-mix statt opacity – bleibt über 4.5:1 und dämpft keine Links/Bilder mit. */
    figcaption { font-size: 0.85em; color: color-mix(in srgb, var(--text) 78%, var(--bg)); text-align: center; margin-top: 0.5em; }
    a { color: var(--accent); }
    blockquote { border-left: 3px solid var(--accent); margin: 1.4em 0; padding: 0.1em 0 0.1em 1em;
                 color: color-mix(in srgb, var(--text) 88%, var(--bg)); }
    pre { overflow-x: auto; background: color-mix(in srgb, var(--text) 8%, var(--bg)); padding: 12px; border-radius: 10px; font-size: 0.9em; }
    hr { border: none; border-top: 1px solid color-mix(in srgb, var(--text) 30%, var(--bg)); margin: 2em 0; }
    """
}
