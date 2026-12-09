import SwiftUI

// iPhone Duo (faltbar, zwei Displays) – übernommen aus Balkonizer/Gridium/HomePanel. Grundlage: HIG „Designing for iPhone
// Duo“, „Preparing your app for iPhone Duo“ und die Referenz zu
// `ReservedRegion`. Layouts richten sich nach Size Classes und dem gemessenen
// Falz – nie nach Gerätemodell oder Ausrichtung. Die Falz-APIs
// (`reservedRegions`, `onHingeChange`) gibt es erst im iOS-27.1-SDK, das
// SwiftUI 8.0.85 meldet (nicht 8.1) – daher die `canImport`-Prüfung. Auf dem Mac
// gibt es keinen Falz: Dort liefert alles `nil` bzw. reicht den Inhalt durch.

/// Der Falz („division“-Region) des Innendisplays, einmal je Fenster
/// gemessen, in `.global`-Koordinaten – so kann jede Ansicht ihren eigenen
/// Rahmen dazu in Beziehung setzen.
struct DisplayFold: Equatable, Sendable {
    /// Senkrechter Falz (Gerät wie ein Buch gehalten) oder waagerechter
    /// (Gerät hochkant wie ein Laptop aufgestellt).
    var isVertical: Bool
    /// Rahmen des Falzes; 0 pt breit, solange das Gerät flach aufgeklappt ist.
    var frame: CGRect
    /// Abstand, den Inhalte zum Falz halten (mindestens seine Breite).
    var clearance: CGFloat
    /// Das Gerät ist teilweise zugeklappt.
    var isActive: Bool

    /// Das Band um die Falzmitte, das Inhalte meiden – x bei senkrechtem,
    /// y bei waagerechtem Falz.
    var avoidedRange: ClosedRange<CGFloat> {
        let mid = isVertical ? frame.midX : frame.midY
        let half = max(clearance, isVertical ? frame.width : frame.height) / 2
        return (mid - half)...(mid + half)
    }

    /// Das gemiedene Band relativ zu `rect` (beide in `.global`) entlang der
    /// Falzachse – `nil`, sofern der Falz `rect` nicht mit mindestens
    /// `minimum` Punkten auf beiden Seiten teilt (z. B. in Split View).
    func split(of rect: CGRect, minimum: CGFloat) -> (first: CGFloat, gap: CGFloat, second: CGFloat)? {
        let origin = isVertical ? rect.minX : rect.minY
        let length = isVertical ? rect.width : rect.height
        let range = avoidedRange
        let first = (range.lowerBound - origin).rounded(.down)
        let gap = range.upperBound - range.lowerBound
        let second = (length - first - gap).rounded(.down)
        guard length > 0, first >= minimum, second >= minimum else { return nil }
        return (first, gap, second)
    }

    /// Liest den Falz aus einem GeometryProxy (`nil` ohne Falz oder vor
    /// iOS 27.1). Inaktive Regionen zählen mit, damit sich das Layout beim
    /// Zuklappen nicht sprunghaft ändert (HIG: „Avoid extreme layout
    /// changes“). `partiallyOpen` kommt vom Scharnier, weil
    /// `ReservedRegion.isActive` unter iOS 27.1 nach dem Zuklappen nachhinkt.
    static func measure(in proxy: GeometryProxy, partiallyOpen: Bool?) -> DisplayFold? {
        #if os(iOS) && canImport(SwiftUI, _version: 8.0.85)
        guard #available(iOS 27.1, *) else { return nil }
        guard let region = proxy.reservedRegions(kind: .division, options: .includeInactive).first else { return nil }
        // Regionsrahmen liegen im lokalen Koordinatenraum des Proxys.
        let origin = proxy.frame(in: .global).origin
        let local = region.frame
        let vertical = local.height >= local.width
        let margins = vertical
            ? region.margins.leading + region.margins.trailing
            : region.margins.top + region.margins.bottom
        let frame = CGRect(x: (local.minX + origin.x).rounded(), y: (local.minY + origin.y).rounded(),
                           width: local.width.rounded(), height: local.height.rounded())
        return DisplayFold(isVertical: vertical,
                           frame: frame,
                           clearance: max(vertical ? frame.width : frame.height, margins, 16).rounded(),
                           isActive: partiallyOpen ?? region.isActive)
        #else
        return nil
        #endif
    }
}

extension EnvironmentValues {
    /// Der Falz des Displays, gemessen an der Fenster-Wurzel
    /// (`measuresDisplayFold()`); `nil` auf Displays ohne Falz.
    @Entry var displayFold: DisplayFold?
}

extension View {
    /// An der Wurzel jeder Präsentation (Fenster, Sheets) anwenden: misst den
    /// Falz und gibt ihn als `\.displayFold` weiter. Außerhalb von
    /// Scroll-Ansichten messen – nur dort ist der Wert verlässlich.
    func measuresDisplayFold() -> some View { modifier(DisplayFoldModifier()) }

    /// Meldet den Rahmen dieser Ansicht in `.global`, sobald sich Größe oder
    /// horizontale Lage ändern. Die vertikale Lage zählt nur mit
    /// `tracksVerticalPosition` (waagerechter Falz) – in einer Scroll-Ansicht
    /// ändert sie sich mit jedem gescrollten Punkt.
    /// Nur Ansichten messen, deren Größe nicht vom Messwert abhängt, sonst
    /// schaukeln sich beide gegenseitig auf.
    func onGlobalFrameChange(_ frame: Binding<CGRect>, tracksVerticalPosition: Bool = false) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { new in
            let old = frame.wrappedValue
            guard new.minX.rounded() != old.minX.rounded() || new.width.rounded() != old.width.rounded()
                    || new.height.rounded() != old.height.rounded()
                    || (tracksVerticalPosition && new.minY.rounded() != old.minY.rounded()) else { return }
            // Spalten rasten ohne Animation ein – sonst gleiten sie über den Falz.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { frame.wrappedValue = new }
        }
    }
}

/// Zuklappen ändert die Fenstergröße nicht, nur die reservierten Regionen –
/// deshalb wird der Falz bei jeder Größenänderung (und 0,6 s später, wenn
/// sich eine Drehung gesetzt hat) sowie bei jeder Scharnieränderung neu
/// gemessen.
private struct DisplayFoldModifier: ViewModifier {
    @State private var fold: DisplayFold?
    @State private var generation = 0
    @State private var partiallyOpen: Bool?

    private struct Trigger: Equatable {
        var size: CGSize
        var generation: Int
        var partiallyOpen: Bool?
    }

    func body(content: Content) -> some View {
        content
            .environment(\.displayFold, fold)
            #if DEBUG
            // Startargument `-duoDebug YES`: zeigt den gemessenen Falz an.
            .overlay(alignment: .bottom) {
                if UserDefaults.standard.bool(forKey: "duoDebug") {
                    Text(verbatim: fold.map { "fold \($0.isVertical ? "V" : "H") \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))×\(Int($0.frame.height)) clear \(Int($0.clearance)) active \($0.isActive)" } ?? "no fold")
                        .font(.caption.monospaced())
                        .padding(6)
                        .background(.red, in: .rect(cornerRadius: 6))
                        .allowsHitTesting(false)
                }
            }
            #endif
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onChange(of: Trigger(size: proxy.size, generation: generation, partiallyOpen: partiallyOpen),
                                  initial: true) {
                            update(DisplayFold.measure(in: proxy, partiallyOpen: partiallyOpen))
                        }
                        // Bei Drehungen kommt die neue Größe vor den verschobenen Regionen.
                        .task(id: proxy.size) {
                            guard (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
                            generation += 1
                        }
                }
            }
            .modifier(HingeObserver(generation: $generation, partiallyOpen: $partiallyOpen))
    }

    private func update(_ new: DisplayFold?) {
        guard new != fold else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { fold = new }
    }
}

/// Merkt sich, ob das Gerät teilweise zugeklappt ist, und erhöht
/// `generation` bei jeder Statusänderung des Scharniers (sofort und kurz
/// danach noch einmal, wenn sich die Regionen gesetzt haben).
private struct HingeObserver: ViewModifier {
    @Binding var generation: Int
    @Binding var partiallyOpen: Bool?

    func body(content: Content) -> some View {
        #if os(iOS) && canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            content.onHingeChange { old, new in
                let folded = new.hinge.map { $0.status == .partiallyOpen }
                if partiallyOpen != folded { partiallyOpen = folded }
                guard old.hinge?.status != new.hinge?.status else { return }
                generation += 1
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    generation += 1
                }
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

// MARK: - Zwei Bereiche

/// Zwei Ansichten, die der Falz trennt: Läuft er durch diese Ansicht, endet
/// der erste Bereich genau am Falz und der zweite beginnt dahinter –
/// nebeneinander bei senkrechtem, übereinander bei waagerechtem Falz. Auch
/// flach aufgeklappt, damit beim Zuklappen nichts springt. Ohne Falz zeigt
/// `single` den Inhalt in einem Stück.
///
/// Für Ansichten mit fester Höhe (nicht in einer Scroll-Ansicht), weil auch
/// ihre vertikale Lage gemessen wird.
struct FoldSplitPanes<First: View, Second: View, Single: View>: View {
    /// Mindestgröße jeder Seite entlang der Falzachse.
    var minimum: CGFloat = 200
    /// Grundflächen beider Seiten. Sie reichen jeweils bis zur Falzmitte, damit die Farbnaht genau auf dem
    /// Scharnier liegt – nicht am Rand des gemiedenen Bands (das läge sonst halb auf dem anderen Display).
    var firstFill: Color? = nil
    var secondFill: Color? = nil
    @ViewBuilder var first: First
    @ViewBuilder var second: Second
    @ViewBuilder var single: Single

    @Environment(\.displayFold) private var fold
    @State private var frame: CGRect = .zero

    var body: some View {
        Group {
            if let fold, let split = fold.split(of: frame, minimum: minimum) {
                if fold.isVertical {
                    HStack(spacing: split.gap) {
                        first.frame(width: split.first)
                        second.frame(maxWidth: .infinity)
                    }
                    .background { fills(split: split, vertical: true) }
                } else {
                    VStack(spacing: split.gap) {
                        first.frame(height: split.first)
                        second.frame(maxHeight: .infinity)
                    }
                    .background { fills(split: split, vertical: false) }
                }
            } else {
                single
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGlobalFrameChange($frame, tracksVerticalPosition: true)
    }

    @ViewBuilder
    private func fills(split: (first: CGFloat, gap: CGFloat, second: CGFloat), vertical: Bool) -> some View {
        if firstFill != nil || secondFill != nil {
            let seam = split.first + split.gap / 2
            let layout = vertical ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                (firstFill ?? .clear).frame(width: vertical ? seam : nil, height: vertical ? nil : seam)
                (secondFill ?? .clear)
            }
            .ignoresSafeArea()
        }
    }
}

// MARK: - Zentrierte Inhalte

extension View {
    /// Für zentrierte, nicht scrollende Inhalte (Leerzustände): Teilt der
    /// Falz die Fläche, wandert der Inhalt mittig auf eine Seite – oben bei
    /// waagerechtem Falz (aus der Distanz lesbar), hinten bei senkrechtem
    /// (dort, wo er beim Zuklappen erscheint) – statt auf dem Falz zu liegen.
    func centeredClearOfFold() -> some View { modifier(FoldClearCentering()) }
}

private struct FoldClearCentering: ViewModifier {
    @Environment(\.displayFold) private var fold
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        let split = fold.flatMap { $0.split(of: frame, minimum: 240) }
        let vertical = fold?.isVertical ?? false
        content
            .frame(maxWidth: split != nil && vertical ? split!.second : .infinity,
                   maxHeight: split != nil && !vertical ? split!.first : .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: split == nil ? .center : (vertical ? .trailing : .top))
            .background {
                Color.clear.onGlobalFrameChange($frame, tracksVerticalPosition: true)
            }
    }
}
