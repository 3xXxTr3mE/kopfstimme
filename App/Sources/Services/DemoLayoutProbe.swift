#if DEBUG && os(iOS)
import UIKit

/// Layout-Prüfung im Simulator ohne Klicks (nur Debug-Builds, nur iPhone/iPad):
/// `-demoFocus YES` setzt die Schreibmarke in die Schreibfläche – z. B. um im leeren Editor zu sehen, ob
/// Schreibmarke und Platzhalter „Fang einfach an – oder sprich.“ auf derselben Zeile und Flucht stehen.
/// (Drehen per `requestGeometryUpdate` ignoriert iPadOS 26+ im Vollbild – Querformat nur über Device Hub.)
@MainActor
enum DemoLayoutProbe {
    static func apply() async {
        guard DemoData.isActive, UserDefaults.standard.bool(forKey: "demoFocus") else { return }
        try? await Task.sleep(for: .milliseconds(1500))
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first,
              let textView = largestEditable(in: window) else { return }
        textView.becomeFirstResponder()
    }

    /// Die Schreibfläche („Text des Blogposts“), sonst der größte bearbeitbare `UITextView` – bei aufgeklappten
    /// Notizen kann das Gedanken-Feld größer sein als die Schreibfläche.
    private static func largestEditable(in view: UIView) -> UITextView? {
        var found: [UITextView] = []
        func walk(_ view: UIView) {
            if let textView = view as? UITextView, textView.isEditable, !textView.isHidden { found.append(textView) }
            view.subviews.forEach(walk)
        }
        walk(view)
        // Notizfelder stehen in Formularzeilen (Zellen) – die Schreibfläche nicht.
        func isInListCell(_ view: UIView) -> Bool {
            var parent = view.superview
            while let current = parent {
                if current is UICollectionViewCell || current is UITableViewCell { return true }
                parent = current.superview
            }
            return false
        }
        if let editor = found.filter({ !isInListCell($0) })
            .max(by: { $0.bounds.height * $0.bounds.width < $1.bounds.height * $1.bounds.width }) { return editor }
        return found.max { $0.bounds.height * $0.bounds.width < $1.bounds.height * $1.bounds.width }
    }
}
#endif
