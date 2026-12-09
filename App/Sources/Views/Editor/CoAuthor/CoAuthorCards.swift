import SwiftUI
import KopfstimmeKit

/// „Vorschlag · Weiter“: neue Absätze an der Schreibmarke – Übernehmen · Anders · Weg.
struct ContinuationCard: View {
    let proposal: ContinuationProposal
    let pipeline: DraftPipeline

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Vorschlag · Weiter").paperLabelStyle()
                if !proposal.isComplete {
                    ProgressView().controlSize(.mini)
                }
            }
            Text(proposal.text.isEmpty ? "…" : proposal.text)
                .font(Paper.body())
                .lineSpacing(5)
                .foregroundStyle(Paper.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            HStack(spacing: 8) {
                CardButton("Übernehmen", isPrimary: true) { pipeline.acceptContinuation() }
                    .disabled(!proposal.isComplete)
                CardButton("Anders") { pipeline.regenerateContinuation() }
                    .disabled(!proposal.isComplete || pipeline.isRunning)
                CardButton("Weg") { pipeline.rejectContinuation() }
            }
        }
        .paperCard()
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(Paper.accent).frame(width: 3).padding(.vertical, 12)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Vorschlag zum Weiterschreiben")
    }
}

/// Claudes Frage zu einer Stelle – Erzählen (Diktat), Tippen, Später.
struct QuestionCard: View {
    let question: TextQuestion
    let pipeline: DraftPipeline
    /// Diktat öffnen, Antwort wird eingebaut.
    let onTell: (TextQuestion) -> Void
    /// Tipp-Feld öffnen, Antwort wird eingebaut.
    let onType: (TextQuestion) -> Void
    var isDeferred = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Claude fragt").paperLabelStyle()
            Text(question.question)
                .font(Paper.claude(italic: true))
                .lineSpacing(4)
                .foregroundStyle(Paper.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let why = question.hint?.nonEmpty {
                Text(why)
                    .font(.sans(.footnote))
                    .foregroundStyle(Paper.inkSecondary)
            }
            // Schmale Spalte (Claude am Rand auf dem iPad, iPhone mit großer Schrift): erst die Symbole weglassen,
            // dann untereinander – nie „Erzäh…“.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions(withIcons: true) }
                HStack(spacing: 8) { actions(withIcons: false) }
                VStack(alignment: .leading, spacing: 8) { actions(withIcons: false) }
            }
            .disabled(pipeline.isRunning || pipeline.locksText)
        }
        .paperCard()
        .contextMenu {
            Button("Frage entfernen", systemImage: "xmark") { pipeline.removeQuestion(question.id) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Frage von Claude: \(question.question)")
        .accessibilityAction(named: "Frage entfernen") { pipeline.removeQuestion(question.id) }
    }

    @ViewBuilder
    private func actions(withIcons: Bool) -> some View {
        CardButton("Erzählen", systemImage: withIcons ? "mic.fill" : nil, isPrimary: true) { onTell(question) }
        CardButton("Tippen", systemImage: withIcons ? "keyboard" : nil) { onType(question) }
        if isDeferred {
            CardButton("Zurück in den Text") { pipeline.restoreQuestion(question.id) }
        } else {
            CardButton("Später") { pipeline.deferQuestion(question.id) }
        }
    }
}

/// Kleiner Knopf auf Papierkarten (kein Glas – Karten sind Inhalt).
struct CardButton: View {
    let title: String
    var systemImage: String?
    var isPrimary = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, systemImage: String? = nil, isPrimary: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isPrimary = isPrimary
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let systemImage {
                    Label(title, systemImage: systemImage)
                } else {
                    Text(title)
                }
            }
            .font(.sans(.subheadline, weight: isPrimary ? .semibold : .regular))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .foregroundStyle(isPrimary ? Paper.ground : Paper.accentDeep)
            .background(isPrimary ? Paper.accent : .clear, in: .capsule)
            .overlay(Capsule().strokeBorder(isPrimary ? .clear : Paper.line))
            .contentShape(.capsule)
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
    }
}

/// Text als Absätze mit Karten dazwischen (Fragen nach ihrem Anker-Absatz, „Weiter“ an der Schreibmarke).
///
/// Technik: Solange Karten im Text stehen, zeigt die Schreibfläche den Text nicht im `TextEditor`, sondern als
/// Absatz-Blöcke in einer `ScrollView` – SwiftUI kann keine Ansichten zwischen die Zeilen eines `TextEditor`
/// setzen, und ein Overlay mit gemessenen Zeilenpositionen wäre beim Umbrechen, Scrollen und mit Dynamic Type
/// brüchig. Die Blöcke sind nur zum Lesen; ein Tipp auf einen Absatz (oder „Weiterschreiben“) kehrt in den
/// Editor zurück, die Fragen bleiben erhalten und sind über die Claude-Leiste wieder einblendbar.
struct CoAuthorCardFlow: View {
    let markdown: String
    let pipeline: DraftPipeline
    let onTell: (TextQuestion) -> Void
    let onType: (TextQuestion) -> Void
    /// Zurück in den Editor (optional mit Absatz, an dessen Ende der Cursor stehen soll).
    let onEdit: () -> Void
    var bottomInset: CGFloat = 140

    var body: some View {
        let blocks = CoAuthorLayout.blocks(of: markdown)
        let placement = CoAuthorLayout.questionPlacement(pipeline.visibleQuestions, in: markdown, blocks: blocks)
        let continuationAnchor = pipeline.continuation.map { $0.anchorBlock(in: blocks) }
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(blocks) { block in
                        BlockText(text: block.text)
                            .contentShape(Rectangle())
                            .onTapGesture(perform: onEdit)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityHint("Doppeltippen, um weiterzuschreiben")
                        if continuationAnchor == .some(block.id), let proposal = pipeline.continuation {
                            ContinuationCard(proposal: proposal, pipeline: pipeline).id("continuation")
                        }
                        ForEach(placement[block.id] ?? []) { question in
                            QuestionCard(question: question, pipeline: pipeline, onTell: onTell, onType: onType)
                                .id(question.id)
                        }
                    }
                    if let anchor = continuationAnchor, anchor == nil, let proposal = pipeline.continuation {
                        ContinuationCard(proposal: proposal, pipeline: pipeline).id("continuation")
                    }
                    ForEach(placement[nil] ?? []) { question in
                        QuestionCard(question: question, pipeline: pipeline, onTell: onTell, onType: onType)
                            .id(question.id)
                    }
                    if pipeline.continuation == nil {
                        Button("Weiterschreiben", systemImage: "pencil", action: onEdit)
                            .buttonStyle(.plain)
                            .font(.sans(.subheadline))
                            .foregroundStyle(Paper.accent)
                            .padding(.top, 4)
                    }
                }
                // Gleiche Flucht wie der Text im Editor (TextEditor rückt Zeilen um 5 pt ein) und die Titelzeile darüber.
                .padding(.horizontal, 5)
                .frame(maxWidth: 620, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, bottomInset)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: pipeline.continuation?.id) { _, id in
                guard id != nil else { return }
                withAnimation { proxy.scrollTo("continuation", anchor: .center) }
            }
            .task {
                // Weiter-Karte steht meist am Textende – beim Erscheinen gleich hinscrollen.
                guard pipeline.continuation != nil else { return }
                try? await Task.sleep(for: .milliseconds(150))
                proxy.scrollTo("continuation", anchor: .center)
            }
        }
    }
}

/// Ein Absatz in Papier-Optik: Überschriften etwas größer, Markdown-Zeichen gedimmt.
private struct BlockText: View {
    let text: String

    var body: some View {
        if Self.isPhotoLine(text) {
            // Eigenes Foto: als Platzhalter statt roher kopfstimme-image://-Zeile.
            Label("Foto", systemImage: "photo")
                .font(Paper.label)
                .foregroundStyle(Paper.inkSecondary)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(Paper.card, in: .rect(cornerRadius: Paper.cornerRadius))
                .overlay(RoundedRectangle(cornerRadius: Paper.cornerRadius).strokeBorder(Paper.line))
        } else if let heading = Self.heading(text) {
            Text(heading.text)
                .font(.serif(heading.level <= 2 ? .title3 : .headline, weight: .bold))
                .foregroundStyle(Paper.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        } else {
            Text(Self.inline(text))
                .font(Paper.body())
                .lineSpacing(6)
                .foregroundStyle(Paper.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static func heading(_ text: String) -> (level: Int, text: String)? {
        guard text.hasPrefix("#"), !text.contains("\n") else { return nil }
        let level = text.prefix(while: { $0 == "#" }).count
        let rest = text.dropFirst(level)
        guard (1...6).contains(level), rest.hasPrefix(" ") else { return nil }
        return (level, rest.trimmingCharacters(in: .whitespaces))
    }

    /// Zeile, die nur aus einem eigenen Foto besteht (Bild mit kopfstimme-image-Adresse).
    static func isPhotoLine(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.hasPrefix("![") && t.hasSuffix(")") && t.contains("](kopfstimme-image://") && !t.contains("\n")
    }

    /// Fett/kursiv über den Markdown-Parser; im Zweifel Klartext. Links bleiben sichtbar, sind aber nicht
    /// antippbar – im gesperrten Lesemodus soll nichts eine Seite öffnen.
    static func inline(_ text: String) -> AttributedString {
        var result = (try? AttributedString(markdown: text,
                                            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
        for run in result.runs where run.link != nil {
            result[run.range].link = nil
        }
        return result
    }
}

/// Antwort tippen statt sprechen – wird wie ein Diktat eingebaut.
struct TypedAnswerSheet: View {
    let question: TextQuestion?
    var busyReason: () -> String? = { nil }
    /// `false` = nicht übernommen, das Blatt bleibt offen.
    let onSubmit: (String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var blockedNotice: String?
    @State private var confirmsDiscard = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                if let question {
                    Text(verbatim: "Antwort auf: " + question.question)
                        .font(Paper.claude(.subheadline, italic: true))
                        .foregroundStyle(Paper.inkSecondary)
                }
                TextEditor(text: $text)
                    .font(Paper.body())
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Paper.card, in: .rect(cornerRadius: Paper.cornerRadius))
                    .overlay(RoundedRectangle(cornerRadius: Paper.cornerRadius).strokeBorder(Paper.line))
                    .focused($focused)
                    .accessibilityLabel("Deine Antwort")
                Text("Claude baut das an passender Stelle in deinen Text ein – du siehst vorher, was sich ändert.")
                    .font(.sans(.footnote))
                    .foregroundStyle(Paper.inkSecondary)
                if let blockedNotice {
                    Text(blockedNotice).font(.sans(.footnote)).foregroundStyle(Paper.removed)
                }
            }
            .padding()
            .background(Paper.ground)
            .navigationTitle("Antwort tippen")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        if text.nonEmpty == nil { dismiss() } else { confirmsDiscard = true }
                    }
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Einbauen") {
                        if onSubmit(text) {
                            dismiss()
                        } else {
                            blockedNotice = "\(busyReason() ?? "Gerade geht das nicht.") Deine Antwort bleibt hier stehen."
                        }
                    }
                    .disabled(text.nonEmpty == nil)
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                }
            }
            .onAppear { focused = true }
            .confirmationDialog("Antwort verwerfen?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                Button("Verwerfen", role: .destructive) { dismiss() }
                Button("Weiter tippen", role: .cancel) {}
            }
        }
        .interactiveDismissDisabled(text.nonEmpty != nil)
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 320)
        #endif
    }
}
