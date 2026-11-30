import SwiftUI
import KopfstimmeKit

/// Der Schreibtisch: Text bearbeiten oder Vorschau ansehen, schwebende KI-Kapsel zum Umschreiben.
/// iPhone Duo: Teilt der Falz den Editor, stehen Text und Live-Vorschau auf je einer Seite – wie ein
/// aufgeschlagenes Buch (senkrechter Falz) bzw. Vorschau oben, Text unten (waagerechter Falz).
struct EditorView: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline

    enum Mode: String, CaseIterable, Identifiable {
        case text = "Text"
        case preview = "Vorschau"
        var id: String { rawValue }
    }

    @State private var mode: Mode = DemoData.showsPreview ? .preview : .text
    @Environment(\.displayFold) private var fold
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frame: CGRect = .zero
    /// Führende `# Titel`-Zeile samt Leerzeilen – im Editor ausgeblendet (der Titel steht im Inspector),
    /// beim Zurückschreiben unverändert vorangestellt. So geht nichts verloren.
    @State private var hiddenTitlePrefix = ""
    /// Sichtbarer Text mit rein kosmetischen Markdown-Attributen. Die Zeichen sind immer exakt der
    /// Markdown-String ohne `hiddenTitlePrefix`; zurückgeschrieben wird nur `String(styledText.characters)`.
    @State private var styledText = AttributedString()
    @State private var selection = AttributedTextSelection()
    /// Zuletzt abgeglichener Klartext – erkennt, ob eine Änderung vom Editor oder von außen kam.
    /// `nil` = noch nicht geladen (bzw. nach dem Live-Schreiben neu zu laden).
    @State private var syncedVisible: String?
    /// Entprelltes Neu-Stylen: erst nach einer Tipp-Pause, nie mitten in einer IME-/Diktat-Eingabe.
    @State private var restyleTask: Task<Void, Never>?
    /// Klartext, für den zuletzt gestylt wurde – reine Attribut-Änderungen (das Stylen selbst) lösen so kein
    /// neues Stylen aus (kein Ping-Pong).
    @State private var styledPlain: String?
    private static let restyleDelay: Duration = .milliseconds(350)

    /// Höhe der freien Leiste unter dem Text, in der die KI-Kapsel sitzt.
    private static let aiBarHeight: CGFloat = 76

    /// Mindestgröße jeder Falzseite, damit Text und Vorschau nebeneinander lesbar bleiben.
    private static let minimumPane: CGFloat = 300

    /// Der Falz teilt den Editor – dann gibt es keinen Umschalter, beide Seiten sind sichtbar.
    private var isFoldSplit: Bool {
        fold?.split(of: frame, minimum: Self.minimumPane) != nil
    }

    var body: some View {
        FoldSplitPanes(minimum: Self.minimumPane) {
            // Vorschau links bzw. oben (aus der Distanz lesbar), Text rechts bzw. unten an der Tastatur.
            LivePreview(draft: draft)
        } second: {
            textPane
        } single: {
            switch mode {
            case .text: textPane
            case .preview: LivePreview(draft: draft)
            }
        }
        .background {
            Color.clear.onGlobalFrameChange($frame, tracksVerticalPosition: true)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            statusBar
        }
        .onAppear {
            hiddenTitlePrefix = Self.titlePrefix(of: draft.markdown)
            loadEditorText()
        }
        .onChange(of: draft.id) {
            hiddenTitlePrefix = Self.titlePrefix(of: draft.markdown)
            loadEditorText()
        }
        .onChange(of: draft.markdown) {
            // Text kam von außen (Pipeline, Rückgängig, Sync) und beginnt nicht mehr mit dem ausgeblendeten Titel.
            if !draft.markdown.hasPrefix(hiddenTitlePrefix) {
                hiddenTitlePrefix = Self.titlePrefix(of: draft.markdown)
            }
            // Beim Live-Schreiben ist der Editor nicht zu sehen – nicht bei jedem Token neu stylen.
            if pipeline.isWriting {
                syncedVisible = nil
            } else if visibleMarkdown != syncedVisible {
                loadEditorText()
            }
        }
        .onChange(of: pipeline.isWriting) { _, writing in
            if !writing { loadEditorText() }
        }
        .onDisappear { restyleTask?.cancel() }
        .focusedSceneValue(\.editorModeActions, isFoldSplit ? nil : EditorModeActions(
            isPreview: mode == .preview,
            toggle: { mode = mode == .text ? .preview : .text }
        ))
        .toolbar {
            if !isFoldSplit {
                ToolbarItem(placement: .principal) {
                    Picker("Ansicht", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                // Der Picker bringt sein eigenes Glas mit – sonst doppelter Rand.
                .sharedBackgroundVisibility(.hidden)
            }
        }
    }

    /// Ein anderes Gerät schreibt gerade an diesem Entwurf (per iCloud) – hier nur lesen.
    private var isWrittenElsewhere: Bool {
        !pipeline.isRunning && draft.isBeingWrittenElsewhere()
    }

    /// Editor gesperrt: Claude überarbeitet hier oder ein anderes Gerät schreibt.
    private var isEditorLocked: Bool { pipeline.locksText || isWrittenElsewhere }

    /// Text (live oder bearbeitbar) mit schwebender KI-Kapsel.
    private var textPane: some View {
        ZStack(alignment: .bottomTrailing) {
            if pipeline.isWriting {
                streamingText
            } else {
                editor
            }

            if !pipeline.isWriting, !isWrittenElsewhere, draft.markdown.nonEmpty != nil {
                GlassAIButton(paragraphs: MarkdownTools.paragraphs(in: draft.markdown),
                              isBusy: pipeline.locksText,
                              isDisabled: pipeline.isRunning) { kind, target in
                    pipeline.rewrite(kind, target: target)
                }
                .padding(.trailing, 20)
                .padding(.bottom, 10)
            }
        }
    }

    /// Bearbeitbarer Text – angenehme Zeilenhöhe, Lesebreite max. ~720 pt.
    /// Während Stil-Check/Umschreiben gesperrt, damit deine Änderungen nicht überschrieben werden.
    private var editor: some View {
        TextEditor(text: $styledText, selection: $selection)
            .onChange(of: styledText) { editorTextChanged() }
            // Label direkt am Editor – nicht am Container samt Sperr-Hinweis.
            .accessibilityLabel("Text des Blogposts")
            .font(.body)
            .lineSpacing(6)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 12, for: .scrollContent)
            #if os(macOS)
            // NSTextView ignoriert den oberen Content-Rand – sonst klebt die erste Zeile an der Symbolleiste.
            .safeAreaPadding(.top, 16)
            #endif
            .contentMargins(.bottom, 24, for: .scrollContent)
            .frame(maxWidth: 720)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Weicher Auslauf am unteren Rand statt einer Kante mitten durch die Zeile.
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 28)
                }
            }
            // Eigene Zone für die KI-Kapsel: Der Text endet darüber, statt dauerhaft von ihr verdeckt zu werden.
            // (Ein Safe-Area-Einschub erreicht den Text-View auf iOS nicht zuverlässig.)
            .padding(.bottom, draft.markdown.nonEmpty != nil ? Self.aiBarHeight : 0)
            .disabled(isEditorLocked)
            .opacity(isEditorLocked ? 0.6 : 1)
            .overlay {
                if isEditorLocked {
                    Label(isWrittenElsewhere
                          ? "Wird gerade auf einem anderen Gerät geschrieben – hier erst mal nur lesen"
                          : "Claude überarbeitet gerade den Text – kurz warten",
                          systemImage: isWrittenElsewhere ? "lock.icloud" : "lock")
                        .font(.footnote.weight(.medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: .capsule)
                        .padding()
                }
            }
            .animation(reduceMotion ? nil : .snappy, value: isEditorLocked)
    }

    /// Markdown ohne ausgeblendete Titelzeile – ungetrimmt, damit Leerzeichen und Umbrüche bleiben, wie getippt.
    private var visibleMarkdown: String {
        let prefix = hiddenTitlePrefix
        guard !prefix.isEmpty, draft.markdown.hasPrefix(prefix) else { return draft.markdown }
        return String(draft.markdown.dropFirst(prefix.count))
    }

    /// Lädt den Editor aus dem Entwurf (beim Öffnen und wenn der Text von außen kam). Setzt die Auswahl zurück.
    private func loadEditorText() {
        restyleTask?.cancel()
        let visible = visibleMarkdown
        syncedVisible = visible
        var text = AttributedString(visible)
        MarkdownHighlighter.apply(to: &text)
        styledPlain = visible
        styledText = text
        selection = AttributedTextSelection()
    }

    /// Der Editor hat sich geändert: Klartext zurückschreiben (Zeichen 1:1), dann nur die Attribute neu setzen.
    private func editorTextChanged() {
        let plain = String(styledText.characters)
        if plain != syncedVisible {
            // Eingefügte Bilder/Anhänge wären Objektzeichen – die gehören nicht in den Markdown-Text.
            let cleaned = plain.replacingOccurrences(of: "\u{FFFC}", with: "")
            syncedVisible = cleaned
            let prefix = hiddenTitlePrefix
            let keepsPrefix = !prefix.isEmpty && draft.markdown.hasPrefix(prefix)
            draft.markdown = (keepsPrefix ? prefix : "") + cleaned
            // Echte Eingabe: „Rückgängig“ passt nicht mehr (Pipeline-/Sync-Änderungen kommen hier nie an).
            pipeline.userDidEdit()
            if cleaned != plain {
                loadEditorText()
                return
            }
        }
        // Nur neu stylen, wenn sich der Klartext geändert hat – das Stylen ändert nur Attribute.
        if String(styledText.characters) != styledPlain { scheduleRestyle() }
    }

    /// Stylt nach ~350 ms Ruhe neu – nur wenn sich der Klartext seitdem nicht geändert hat und keine
    /// markierte Eingabe (IME, Diktat) läuft. Der Klartext selbst ist da längst im Entwurf.
    private func scheduleRestyle() {
        restyleTask?.cancel()
        let expected = String(styledText.characters)
        restyleTask = Task { @MainActor in
            while true {
                guard (try? await Task.sleep(for: Self.restyleDelay)) != nil else { return }
                guard String(styledText.characters) == expected else { return }
                if !MarkedTextProbe.isComposing { break }
            }
            // Nur Attribute ändern sich – `transform(updating:)` hält Cursor und Auswahl gültig. Ist das Ergebnis
            // gleich, meldet `onChange` nichts mehr, es gibt also keine Schleife.
            styledPlain = expected
            styledText.transform(updating: &selection) { text in
                MarkdownHighlighter.apply(to: &text)
            }
            #if DEBUG
            EditorDiagnostics.restyleCount += 1
            #endif
        }
    }

    /// Führende Leerzeichen, `# Titel`-Zeile und die Leerzeilen danach – oder leer, wenn der Text nicht so beginnt.
    static func titlePrefix(of markdown: String) -> String {
        guard let start = markdown.firstIndex(where: { !$0.isWhitespace }),
              markdown[start...].hasPrefix("# "),
              let lineEnd = markdown[start...].firstIndex(of: "\n") else { return "" }
        var end = markdown.index(after: lineEnd)
        while end < markdown.endIndex, markdown[end].isNewline { end = markdown.index(after: end) }
        return String(markdown[..<end])
    }

    /// Während Claude schreibt: Live-Text, scrollt automatisch mit.
    private var streamingText: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    let visible = MarkdownTools.strippingLeadingTitle(draft.markdown)
                    Text(visible.isEmpty ? "…" : visible)
                        .font(.body)
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: 720)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 96)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: draft.markdown) {
                proxy.scrollTo("end", anchor: .bottom)
            }
        }
    }

    @ViewBuilder
    private var statusBar: some View {
        VStack(spacing: 8) {
            if pipeline.isRunning {
                StreamingIndicator(text: pipeline.progressText) { Announcer.stop(pipeline) }
            } else if pipeline.undoMarkdown != nil {
                HStack(spacing: 8) {
                    Label(pipeline.isRedoAvailable ? "Vorige Fassung zurückgeholt" : "Neue Fassung übernommen",
                          systemImage: pipeline.isRedoAvailable ? "arrow.uturn.backward" : "wand.and.sparkles")
                        .font(.footnote)
                    Button {
                        withAnimation(reduceMotion ? nil : .default) { pipeline.undo() }
                    } label: {
                        Text(pipeline.isRedoAvailable ? "Wiederherstellen" : "Rückgängig")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHint(pipeline.isRedoAvailable ? "Holt Claudes Fassung zurück"
                                                                : "Stellt die vorherige Fassung wieder her")
                    .help(pipeline.isRedoAvailable ? "Claudes Fassung zurückholen" : "Vorherige Fassung wiederherstellen")
                }
                .padding(.leading, 14)
                .padding(.trailing, 4)
                .glassEffect(.regular, in: .capsule)
            }
        }
        .padding(.top, 6)
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .snappy, value: pipeline.isRunning)
    }
}

/// Vorschau, die beim Tippen kurz wartet, statt bei jedem Zeichen das HTML samt Fotos neu zu bauen.
private struct LivePreview: View {
    let draft: Draft
    @State private var html: String?

    private struct Key: Equatable {
        var title: String
        var markdown: String
        var attachments: Int
    }

    var body: some View {
        Group {
            if let html {
                PreviewView(html: html)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: Key(title: draft.displayTitle, markdown: draft.markdown, attachments: draft.attachments?.count ?? 0)) {
            if html != nil {
                guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            }
            html = PreviewHTML.make(for: draft)
        }
    }
}

#if DEBUG
/// Zähler für Debug-Läufe: Wie oft wurde neu gestylt? Bleibt er ohne Tippen stehen, gibt es kein Ping-Pong.
@MainActor
enum EditorDiagnostics {
    static var restyleCount = 0 {
        didSet {
            if UserDefaults.standard.bool(forKey: "logRestyle") { print("EditorView: Restyle #\(restyleCount)") }
        }
    }
}
#endif
