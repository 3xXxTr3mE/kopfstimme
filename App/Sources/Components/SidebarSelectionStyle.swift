import SwiftUI

#if os(macOS)
/// Mac: Schaltet die Systemauswahl der umgebenden Liste (`NSTableView`) ab, damit die App sie selbst in der
/// Theme-Akzentfarbe zeichnen kann. Die Systemauswahl nimmt sonst immer die AccentColor aus dem Asset-Katalog –
/// `.tint`/`.accentColor` greifen in der Seitenleiste nicht.
///
/// Als Teil des Zeilenhintergrunds einsetzen: Die Sonde sucht von dort aus die Tabelle in ihren Elternansichten.
struct SidebarSelectionHighlightOff: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ nsView: Probe, context: Context) {}

    final class Probe: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }

        private func apply() {
            var view = superview
            while let current = view {
                if let table = current as? NSTableView {
                    if table.selectionHighlightStyle != .none { table.selectionHighlightStyle = .none }
                    return
                }
                view = current.superview
            }
        }
    }
}
#endif
