import SwiftUI
import KopfstimmeKit

/// Die Schreibfläche: Text auf Papier, darunter die schwebende Claude-Leiste (Ordnen, Weiter, Fragen, Polieren,
/// Diktat). Claudes Vorschläge erscheinen als Bleistift-Markierungen, Fragen und „Weiter“ als Karten im Text –
/// oder am Rand (`cardsInMargin`, iPad/Mac mit offener Spalte).
/// iPhone Duo: Teilt der Falz den Editor, stehen Text und Live-Vorschau auf je einer Seite – wie ein
/// aufgeschlagenes Buch (senkrechter Falz) bzw. Vorschau oben, Text unten (waagerechter Falz).
struct EditorView: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline
    /// Karten stehen in der rechten Spalte („Claude am Rand“) statt im Text.
    var cardsInMargin = false
    /// Diktat öffnen – optional als Antwort auf eine Frage, mit dem Fokus zum Zeitpunkt des Tippens.
    var onDictate: (TextQuestion?, CoAuthorTarget) -> Void = { _, _ in }
    /// Antwort tippen.
    var onType: (TextQuestion) -> Void = { _ in }
    /// „Ganz schreiben“ (mit Rückfrage beim Aufrufer).
    var onWriteWhole: () -> Void = {}
    var canWriteWhole = false
    /// Vorschau statt Schreibfläche (aus dem „…“-Menü bzw. ⌥⌘P). Der Editor selbst ist bereits formatiert,
    /// die Vorschau zeigt den Post so, wie er im Blog aussieht.
    @Binding var showsPreview: Bool
    /// Meldet nach oben, ob der Falz den Editor gerade teilt (dann ist die Vorschau ohnehin daneben zu sehen).
    @Binding var foldSplitActive: Bool

    @Environment(AppModel.self) private var app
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
    /// Wurde die Auswahl seit dem Laden bewegt? Sonst gilt der ganze Text als Fokus.
    @State private var selectionTouched = false
    /// Fragen/Weiter-Karten im Text zeigen (aus, sobald du zum Schreiben in einen Absatz tippst).
    @State private var showsCardsInText = true
    /// Abgelehnte Änderungsblöcke des offenen Vorschlags.
    @State private var rejectedHunks: Set<Int> = []
    /// Höhe der Entscheidungskapsel über der Leiste (samt Abstand) – der Vorschlagstext endet darüber.
    @State private var decisionCapsuleHeight: CGFloat = 62
    @FocusState private var editorFocused: Bool
    private static let restyleDelay: Duration = .milliseconds(350)

    /// Höhe der freien Zone unter dem Text, in der die Claude-Leiste sitzt.
    private static let aiBarHeight: CGFloat = 84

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
            if showsPreview {
                LivePreview(draft: draft)
                    .overlay(alignment: .bottom) { backToTextButton }
            } else {
                textPane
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
        .onChange(of: isFoldSplit, initial: true) { _, split in
            foldSplitActive = split
            // Sonst stünde nach dem Zuklappen plötzlich die Vorschau da.
            if split { showsPreview = false }
        }
        .onChange(of: draft.id) {
            showsPreview = false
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
        // Der formatierte Text hält die Akzentfarben fest – bei einem Theme-Wechsel nur die Attribute neu setzen
        // (`transform(updating:)` hält Schreibmarke und Auswahl).
        .onChange(of: ThemeStore.shared.revision) {
            // Während einer markierten Eingabe (IME, Diktat) nicht dazwischenfahren – nachholen, sobald sie endet.
            // `scheduleRestyle` setzt dann neu, weil sich die Farben geändert haben.
            if MarkedTextProbe.isComposing { scheduleRestyle(); return }
            styledText.transform(updating: &selection) { MarkdownHighlighter.apply(to: &$0) }
        }
        .onDisappear { restyleTask?.cancel() }
        // Nur echte Bewegungen zählen: Das Zurücksetzen beim Laden (Übernehmen, Rückgängig, Sync) ergibt wieder
        // die Standard-Auswahl und lässt den Fokus beim ganzen Text.
        .onChange(of: selection) { _, new in selectionTouched = new != AttributedTextSelection() }
        .onChange(of: pipeline.pendingSuggestion?.id) { rejectedHunks = [] }
        .onChange(of: pipeline.textQuestions.count) { old, new in
            if new > old { showsCardsInText = true }
        }
        .focusedSceneValue(\.coAuthorActions, CoAuthorActions(
            canAct: hasClaude && !pipeline.isRunning && !pipeline.locksText && draft.markdown.nonEmpty != nil,
            organize: { pipeline.organize(coAuthorFocus) },
            continueWriting: { pipeline.continueWriting(coAuthorFocus) },
            askQuestions: { pipeline.askQuestions(coAuthorFocus) },
            polish: { pipeline.polish(coAuthorFocus) },
            canDictate: !pipeline.isRunning && !pipeline.locksText && !isWrittenElsewhere,
            dictate: { onDictate(nil, coAuthorFocus) }
        ))
        .focusedSceneValue(\.editorModeActions, isFoldSplit ? nil : EditorModeActions(
            isPreview: showsPreview,
            toggle: { showsPreview.toggle() }
        ))
    }

    /// Zurück aus der Vorschau – schwebend unten, wo sonst die Claude-Leiste sitzt.
    private var backToTextButton: some View {
        Button {
            showsPreview = false
        } label: {
            Label("Zurück zum Text", systemImage: "pencil.line")
                .font(.sans(.callout, weight: .medium))
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
        }
        .buttonStyle(.glass)
        .padding(.bottom, 20)
        .keyboardShortcut(.escape, modifiers: [])
    }

    /// Ein anderes Gerät schreibt gerade an diesem Entwurf (per iCloud) – hier nur lesen.
    private var isWrittenElsewhere: Bool {
        !pipeline.isRunning && draft.isBeingWrittenElsewhere()
    }

    /// Editor gesperrt: Claude überarbeitet hier oder ein anderes Gerät schreibt.
    private var isEditorLocked: Bool { pipeline.locksText || isWrittenElsewhere }

    /// Claude erreichbar (Schlüssel da oder Demo mit `-demoClaude`)?
    private var hasClaude: Bool {
        if app.claude != nil { return true }
        #if DEBUG
        return DemoData.isActive && UserDefaults.standard.bool(forKey: "demoClaude")
        #else
        return false
        #endif
    }

    /// Fokus für Claude: nicht-leere Markierung → `.passage`, sonst Schreibmarke → `.cursor`, sonst ganzer Text.
    /// Offsets zählen in UTF-16 im kompletten Markdown (inklusive ausgeblendeter Titelzeile); bei einer Markierung
    /// macht der Offset (`passageOffset`) mehrfach vorkommende Sätze eindeutig.
    private var coAuthorFocus: CoAuthorTarget {
        guard selectionTouched, !pipeline.isWriting else { return .whole }
        let prefixLength = hiddenTitlePrefix.utf16.count
        func offset(of index: AttributedString.Index) -> Int {
            prefixLength + String(styledText.characters[styledText.startIndex..<index]).utf16.count
        }
        switch selection.indices(in: styledText) {
        case .insertionPoint(let index):
            return CoAuthorTarget(.cursor(offset(of: index)))
        case .ranges(let ranges):
            guard let first = ranges.ranges.first else { return .whole }
            let text = ranges.ranges.map { String(styledText.characters[$0]) }.joined(separator: "\n")
            if let passage = text.nonEmpty {
                return CoAuthorTarget(.passage(passage), passageOffset: offset(of: first.lowerBound))
            }
            return CoAuthorTarget(.cursor(offset(of: first.lowerBound)))
        }
    }

    /// Karten im Text statt im Editor? (Weiter-Karte immer, Fragen bis du zum Schreiben zurückkehrst.)
    private var showsCardFlow: Bool {
        guard !cardsInMargin, !pipeline.isWriting else { return false }
        if pipeline.continuation != nil { return true }
        return showsCardsInText && !pipeline.visibleQuestions.isEmpty
    }

    /// Fragen, die gerade nicht zu sehen sind (du schreibst) – die Leiste bietet „Fragen (n)“ zum Einblenden.
    private var hiddenQuestionCount: Int {
        guard !cardsInMargin, !showsCardFlow else { return 0 }
        return pipeline.visibleQuestions.count
    }

    /// Text (live, bearbeitbar, als Vorschlag oder mit Karten) mit schwebender Claude-Leiste.
    private var textPane: some View {
        ZStack(alignment: .bottom) {
            Paper.ground.ignoresSafeArea()
            VStack(spacing: 0) {
                if !pipeline.isWriting { titleLine }
                if pipeline.isWriting {
                    streamingText
                } else if let suggestion = pipeline.pendingSuggestion {
                    // Wie der Editor: Der Text endet weich über Leiste und Entscheidungskapsel – die letzte Zeile
                    // lässt sich bis darüber rollen, statt unter der Leiste zu verschwinden.
                    SuggestionReviewView(suggestion: suggestion, rejected: $rejectedHunks, bottomInset: 24)
                        .fadesAboveClaudeBar(height: Self.aiBarHeight + decisionCapsuleHeight)
                } else if showsCardFlow {
                    CoAuthorCardFlow(markdown: draft.markdown, pipeline: pipeline,
                                     onTell: { onDictate($0, .whole) }, onType: onType,
                                     onEdit: returnToEditor, bottomInset: 24)
                        .fadesAboveClaudeBar(height: Self.aiBarHeight)
                } else {
                    editor
                }
            }

            if !pipeline.isWriting, !isWrittenElsewhere {
                // Papier läuft unter der Leiste aus – Text scrollt nicht unruhig hinter Kapsel und Knöpfe.
                LinearGradient(colors: [Paper.ground.opacity(0), Paper.ground, Paper.ground],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.aiBarHeight + (pipeline.pendingSuggestion != nil ? 70 : 24))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                VStack(spacing: 10) {
                    if let suggestion = pipeline.pendingSuggestion {
                        SuggestionDecisionCapsule(suggestion: suggestion, rejected: rejectedHunks,
                                                  onAccept: { pipeline.acceptSuggestion(rejecting: rejectedHunks) },
                                                  onReject: { pipeline.rejectSuggestion() })
                            // Kapsel samt Abstand zur Leiste – so weit endet der Vorschlagstext darüber.
                            .onGeometryChange(for: CGFloat.self) { $0.size.height + 10 } action: {
                                decisionCapsuleHeight = $0
                            }
                    } else if let notice = pipeline.notice {
                        ClaudeNoticeCapsule(text: notice) { pipeline.notice = nil }
                    }
                    if pipeline.offersOrganizeAfterDictation, !pipeline.isRunning, hasClaude {
                        Button {
                            pipeline.offersOrganizeAfterDictation = false
                            pipeline.organize(.whole)
                        } label: {
                            Label("Gesagtes ordnen lassen", systemImage: "text.line.first.and.arrowtriangle.forward")
                                .font(.sans(.footnote, weight: .semibold))
                        }
                        .buttonStyle(.glass)
                    }
                    ClaudeBar(pipeline: pipeline,
                              focus: { coAuthorFocus },
                              hasText: draft.markdown.nonEmpty != nil,
                              isClaudeAvailable: hasClaude,
                              hiddenQuestionCount: hiddenQuestionCount,
                              onDictate: { onDictate(nil, coAuthorFocus) },
                              onShowQuestions: { showsCardsInText = true },
                              onWriteWhole: onWriteWhole,
                              canWriteWhole: canWriteWhole)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                .animation(reduceMotion ? nil : .snappy, value: pipeline.pendingSuggestion?.id)
            }
        }
    }

    /// Titel in Serifenschrift über dem Text (wie die Überschrift eines Blatts).
    @ViewBuilder
    private var titleLine: some View {
        if let title = draft.title.nonEmpty ?? Self.markdownTitle(of: draft.markdown) {
            Text(title)
                .font(Paper.title)
                .foregroundStyle(Paper.ink)
                // Fluchtet mit dem Text darunter: TextEditor setzt Zeilen 5 pt eingerückt (lineFragmentPadding).
                .padding(.horizontal, 5)
                .frame(maxWidth: 620, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// Text der führenden `# Titel`-Zeile.
    static func markdownTitle(of markdown: String) -> String? {
        let prefix = titlePrefix(of: markdown)
        guard let line = prefix.split(separator: "\n").first else { return nil }
        return line.trimmingCharacters(in: .whitespaces).dropFirst(2).trimmingCharacters(in: .whitespaces).nonEmpty
    }

    private func returnToEditor() {
        showsCardsInText = false
        // Der Editor kommt erst nach dieser Änderung in den Baum – Fokus danach setzen, sonst greift er ins Leere.
        Task { @MainActor in
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(60))
            editorFocused = true
        }
    }

    /// Hinweis über dem gesperrten Text – je nachdem, was gerade sperrt.
    private var lockMessage: (text: String, icon: String) {
        if isWrittenElsewhere {
            return ("Wird gerade auf einem anderen Gerät geschrieben – hier erst mal nur lesen", "lock.icloud")
        }
        if pipeline.continuation != nil {
            return ("Claudes Vorschlag zum Weiterschreiben steht am Rand – übernimm ihn oder wirf ihn weg", "text.append")
        }
        return ("Claude arbeitet an deinem Text – kurz warten", "lock")
    }

    /// Bearbeitbarer Text in Papier-Optik – Serifenschrift, ruhige Zeilenhöhe, Lesebreite max. 620 pt.
    /// Gesperrt, solange Claude an einem Vorschlag arbeitet oder einer offen ist (sonst passte er nicht mehr).
    private var editor: some View {
        ZStack {
            // Platzhalter als zweiter, gleich gesetzter TextEditor dahinter: gleiche Einzüge, Zeilenhöhe und Schrift
            // (auch bei Dynamic Type) – die erste Zeile steht exakt dort, wo die Schreibmarke blinkt und Getipptes
            // erscheint. Ein Text-Overlay mit festen Abständen lief bei jedem Schrift- oder Größenwechsel auseinander.
            if draft.markdown.nonEmpty == nil {
                paperTextLayout(TextEditor(text: .constant(Self.placeholderText)))
                    .foregroundStyle(Paper.inkSecondary.opacity(0.8))
                    .scrollDisabled(true)
                    .scrollIndicators(.never)
                    // Nie Erstantwortender: sonst landen Tastendrücke im Platzhalter statt im Text.
                    .disabled(true)
                    .focusable(false)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            paperTextLayout(TextEditor(text: $styledText, selection: $selection))
                .onChange(of: styledText) { editorTextChanged() }
                .focused($editorFocused)
                // Schreibfläche hat den Fokus → die Notizen darüber treten zurück (`NotesLayout`).
                .focusedValue(\.writingFocus, .editor)
                // Label direkt am Editor – nicht am Container samt Sperr-Hinweis.
                .accessibilityLabel("Text des Blogposts")
                .accessibilityHint(draft.markdown.nonEmpty == nil ? Self.placeholderText : "")
                .foregroundStyle(Paper.ink)
        }
            .fadesAboveClaudeBar(height: Self.aiBarHeight)
            .disabled(isEditorLocked)
            .opacity(isEditorLocked ? 0.6 : 1)
            .overlay {
                if isEditorLocked {
                    Label(lockMessage.text, systemImage: lockMessage.icon)
                        .font(.sans(.footnote, weight: .medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: .capsule)
                        .padding()
                }
            }
            .animation(reduceMotion ? nil : .snappy, value: isEditorLocked)
            .onAppear {
                #if os(macOS)
                // Mac: gleich lostippen können. iPhone: keine Tastatur ungefragt (z. B. nach der Schnellerfassung).
                if draft.markdown.nonEmpty == nil { editorFocused = true }
                #endif
            }
    }

    private static let placeholderText = "Fang einfach an – oder sprich."

    /// Papier-Satz eines TextEditors: Serifenschrift, ruhige Zeilenhöhe, Lesebreite max. 620 pt.
    /// Gilt für den Editor und seinen Platzhalter gleichermaßen, damit beide auf derselben Grundlinie stehen.
    private func paperTextLayout(_ textEditor: some View) -> some View {
        textEditor
            .font(Paper.body())
            .lineSpacing(8)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 12, for: .scrollContent)
            #if os(macOS)
            // NSTextView ignoriert den oberen Content-Rand – sonst klebt die erste Zeile an der Symbolleiste.
            .safeAreaPadding(.top, 16)
            #endif
            .contentMargins(.bottom, 24, for: .scrollContent)
            .autohidingTextEditorScrollers()
            .frame(maxWidth: 620)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        selectionTouched = false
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
                // Objektzeichen an Ort und Stelle entfernen – `transform(updating:)` hält den Cursor dort,
                // wo er war (statt ihn wie beim Neuladen an den Anfang zu setzen).
                styledText.transform(updating: &selection) { text in
                    while let index = text.characters.firstIndex(of: "\u{FFFC}") {
                        text.removeSubrange(index..<text.characters.index(after: index))
                    }
                }
                scheduleRestyle()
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
            // Nur zuweisen, wenn sich Attribute wirklich ändern – jede Zuweisung kann den Undo-Verlauf
            // des Textfelds zusammenfassen oder leeren.
            guard MarkdownHighlighter.styled(styledText) != styledText else { return }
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
                        .font(Paper.body())
                        .foregroundStyle(Paper.ink)
                        .lineSpacing(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: 620)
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

    /// Co-Autor-Schritte zeigen ihren Fortschritt in der Claude-Leiste – nicht doppelt oben.
    static func showsProgressInBar(_ step: DraftPipeline.Step) -> Bool {
        step.isCoAuthorEdit || step == .asking
    }

    @ViewBuilder
    private var statusBar: some View {
        VStack(spacing: 8) {
            if pipeline.isRunning, !Self.showsProgressInBar(pipeline.step) {
                StreamingIndicator(text: pipeline.progressText) { Announcer.stop(pipeline) }
            } else if pipeline.undoMarkdown != nil {
                HStack(spacing: 8) {
                    Label(pipeline.isRedoAvailable ? "Vorige Fassung zurückgeholt" : "Neue Fassung übernommen",
                          systemImage: pipeline.isRedoAvailable ? "arrow.uturn.backward" : "wand.and.sparkles")
                        .font(.sans(.footnote))
                    Button {
                        withAnimation(reduceMotion ? nil : .default) { pipeline.undo() }
                    } label: {
                        Text(pipeline.isRedoAvailable ? "Wiederherstellen" : "Rückgängig")
                            .font(.sans(.footnote, weight: .semibold))
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Paper.accent)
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

private extension View {
    /// Eigene Zone für die Claude-Leiste: Der Text endet darüber mit weichem Auslauf statt einer Kante mitten durch die
    /// Zeile, statt dauerhaft von der Leiste verdeckt zu werden. Gilt für Editor, Bleistift und Karten gleichermaßen.
    /// (Ein Safe-Area-Einschub erreicht den Text-View auf iOS nicht zuverlässig.)
    func fadesAboveClaudeBar(height: CGFloat) -> some View {
        self
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 28)
                }
            }
            .padding(.bottom, height)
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
