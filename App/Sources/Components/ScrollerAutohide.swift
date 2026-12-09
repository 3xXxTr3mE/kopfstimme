import SwiftUI

extension View {
    /// Mac: Rollbalken des `TextEditor` nur zeigen, wenn es wirklich etwas zu rollen gibt.
    ///
    /// SwiftUI setzt `autohidesScrollers` beim `NSScrollView` des TextEditors nicht. Mit klassischen Rollbalken
    /// (Maus angeschlossen, Systemeinstellung „Automatisch“ oder „Immer“) steht dann neben jedem Textfeld dauerhaft
    /// eine leere graue Leiste – auch wenn der Text längst hineinpasst. Auf iOS ohne Wirkung.
    func autohidingTextEditorScrollers() -> some View {
        #if os(macOS)
        background(ScrollerAutohide())
        #else
        self
        #endif
    }
}

#if os(macOS)
/// Unsichtbare Sonde hinter dem TextEditor: sucht dessen `NSScrollView` (das kleinste mit Text-View, das die
/// Sonde enthält) und schaltet dort das automatische Ausblenden der Rollbalken ein.
private struct ScrollerAutohide: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }

    // Kein Aufruf aus updateNSView: das liefe bei jedem Tastendruck durch den ganzen Ansichtsbaum.
    func updateNSView(_ nsView: Probe, context: Context) {}

    final class Probe: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            scheduleApply()
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            scheduleApply()
        }

        /// Zuletzt eingestelltes Feld – solange es noch im selben Fenster hängt, ist nichts mehr zu tun.
        private weak var applied: NSScrollView?
        private var isScheduled = false

        func scheduleApply() {
            guard !isScheduled else { return }
            if let applied, applied.window != nil, applied.window === window, applied.autohidesScrollers { return }
            isScheduled = true
            DispatchQueue.main.async { [weak self] in
                self?.isScheduled = false
                self?.apply()
            }
        }

        private func apply() {
            guard let root = window?.contentView else { return }
            let center = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
            var hits: [(scroll: NSScrollView, area: CGFloat)] = []
            func visit(_ view: NSView) {
                if let scroll = view as? NSScrollView, scroll.documentView is NSTextView {
                    let frame = scroll.convert(scroll.bounds, to: nil)
                    if frame.contains(center) { hits.append((scroll, frame.width * frame.height)) }
                }
                view.subviews.forEach(visit)
            }
            visit(root)
            // Das kleinste Feld um die Sonde (bei deckungsgleichen Feldern, etwa einem Platzhalter dahinter, alle).
            guard let smallest = hits.map(\.area).min() else { return }
            for hit in hits where hit.area <= smallest + 1 {
                if !hit.scroll.autohidesScrollers { hit.scroll.autohidesScrollers = true }
                applied = hit.scroll
            }
        }
    }
}
#endif
