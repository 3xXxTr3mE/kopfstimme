import SwiftUI
import SwiftData
import PhotosUI
import KopfstimmeKit
import UniformTypeIdentifiers

/// Fotos und PDFs als Material. Fotos werden sofort verkleinert und ohne EXIF/GPS gespeichert.
struct MaterialSection: View {
    @Bindable var draft: Draft
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showFileImporter = false
    @State private var isImporting = false
    @State private var importError: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Section {
            let sorted = draft.sortedAttachments
            let featuredID = sorted.first { $0.kind == .image }?.id
            ForEach(sorted) { attachment in
                row(attachment, isFeatured: attachment.id == featuredID, sorted: sorted)
                    // Solange Claude arbeitet, liest der Schritt ggf. das Material – Löschen erst danach.
                    .deleteDisabled(isPipelineBusy)
            }
            .onDelete(perform: delete)
            .onMove(perform: move)

            PhotosPicker(selection: $pickerItems, maxSelectionCount: 10, matching: .images) {
                Label("Fotos hinzufügen", systemImage: "photo.on.rectangle.angled")
            }

            Button {
                showFileImporter = true
            } label: {
                Label("Datei hinzufügen (Bild oder PDF)…", systemImage: "doc.badge.plus")
            }

            if isImporting {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Bereite Material vor…").foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Material")
        } footer: {
            Text("Fotos werden auf 2000 px verkleinert und ohne Standortdaten gespeichert. Kameradaten landen als Notiz im Material. Das erste Foto wird das Beitragsbild.")
        }
        .onChange(of: pickerItems) {
            let items = pickerItems
            guard !items.isEmpty else { return }
            pickerItems = []
            Task { await importPhotos(items) }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.image, .pdf],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await importFiles(urls) }
            }
        }
        #if os(macOS)
        .dropDestination(for: URL.self) { urls, _ in
            Task { await importFiles(urls) }
            return true
        }
        #else
        // iPad/iPhone: Fotos per Drag & Drop, z. B. aus der Fotos-App daneben.
        .onDrop(of: [.image], isTargeted: nil) { providers in
            Task { await importDropped(providers) }
            return true
        }
        #endif
        .alert("Das hat nicht geklappt", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }

    // MARK: Zeile

    @ViewBuilder
    private func row(_ attachment: DraftAttachment, isFeatured: Bool, sorted: [DraftAttachment]) -> some View {
        let index = sorted.firstIndex { $0.id == attachment.id } ?? 0
        let canMoveUp = index > 0
        let canMoveDown = index < sorted.count - 1
        HStack(alignment: .top, spacing: 12) {
            AttachmentThumb(attachment: attachment, size: 64)
                .overlay(alignment: .topLeading) {
                    if isFeatured {
                        Image(systemName: "star.fill")
                            .font(.gotham(.caption2))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(.tint, in: Circle())
                            .padding(3)
                            .accessibilityHidden(true)
                    }
                }
            VStack(alignment: .leading, spacing: 6) {
                if isFeatured {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                        Text("Beitragsbild")
                    }
                        .font(.gotham(.caption, weight: .semibold))
                        .foregroundStyle(.tint)
                        .accessibilityElement(children: .combine)
                }
                if attachment.kind == .pdf {
                    Text(attachment.filename.nonEmpty ?? "PDF")
                        .font(.gotham(.subheadline, weight: .medium))
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                }
                TextField(attachment.kind == .pdf ? "Worum geht's im PDF?" : "Bildunterschrift",
                          text: Bindable(attachment).caption, axis: .vertical)
                    .lineLimit(1...4)
                    .accessibilityLabel(attachment.kind == .pdf ? "Beschreibung des PDFs" : "Bildunterschrift")
                if attachment.kind == .image {
                    TextField("Bildbeschreibung für Screenreader",
                              text: Bindable(attachment).altText, axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityLabel("Alt-Text")
                        .accessibilityHint("Beschreibt das Foto für Menschen, die es nicht sehen können.")
                    if attachment.altText.nonEmpty == nil {
                        Label("Ohne Alt-Text nimmt Kopfstimme den aus dem Text – besser, du beschreibst das Foto selbst.",
                              systemImage: "info.circle")
                            .font(.gotham(.footnote))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if draft.markdown.nonEmpty != nil, !isInText(attachment) {
                        Button {
                            insertIntoText(attachment)
                        } label: {
                            Label("Steht noch nicht im Text – ans Ende einfügen", systemImage: "text.badge.plus")
                                .font(.gotham(.footnote))
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            if attachment.kind == .image, draft.markdown.nonEmpty != nil, !isInText(attachment) {
                Button("Ans Textende einfügen", systemImage: "text.badge.plus") { insertIntoText(attachment) }
            }
            if attachment.kind == .image && !isFeatured {
                Button("Als Beitragsbild", systemImage: "star") { makeFeatured(attachment) }
            }
            if canMoveUp {
                Button("Nach vorne", systemImage: "arrow.up") { shift(attachment, by: -1) }
            }
            if canMoveDown {
                Button("Nach hinten", systemImage: "arrow.down") { shift(attachment, by: 1) }
            }
            Divider()
            Button(isPipelineBusy ? "Entfernen (Claude arbeitet gerade)" : "Entfernen",
                   systemImage: "trash", role: .destructive) {
                remove([attachment])
            }
            .disabled(isPipelineBusy)
        }
        #if os(iOS)
        .swipeActions(edge: .leading) {
            if attachment.kind == .image && !isFeatured {
                Button("Als Beitragsbild", systemImage: "star") { makeFeatured(attachment) }
                    .tint(.orange)
            }
        }
        #endif
        // VoiceOver: Sortieren und Beitragsbild ohne Kontextmenü erreichbar.
        .accessibilityActions {
            if attachment.kind == .image, draft.markdown.nonEmpty != nil, !isInText(attachment) {
                Button("Ans Textende einfügen") { insertIntoText(attachment) }
            }
            if attachment.kind == .image && !isFeatured {
                Button("Als Beitragsbild") { makeFeatured(attachment) }
            }
            if canMoveUp {
                Button("Nach vorne") { shift(attachment, by: -1) }
            }
            if canMoveDown {
                Button("Nach hinten") { shift(attachment, by: 1) }
            }
        }
    }

    // MARK: Im Text

    private func isInText(_ attachment: DraftAttachment) -> Bool {
        draft.markdown.contains(Gutenberg.imageScheme + attachment.id)
    }

    /// Hängt `![Alt](kopfstimme-image://<id> "Unterschrift")` als eigenen Absatz ans Textende –
    /// verschieben kannst du die Zeile danach im Editor.
    private func insertIntoText(_ attachment: DraftAttachment) {
        guard isDraftAlive, !isInText(attachment) else { return }
        func clean(_ text: String, _ forbidden: [String]) -> String {
            var result = text.trimmed.replacingOccurrences(of: "\n", with: " ")
            for character in forbidden { result = result.replacingOccurrences(of: character, with: "") }
            return result
        }
        let alt = clean(attachment.altText, ["[", "]"])
        let caption = clean(attachment.caption, ["\"", ")"])
        var line = "![\(alt)](\(Gutenberg.imageScheme)\(attachment.id)"
        if !caption.isEmpty { line += " \"\(caption)\"" }
        line += ")"
        var text = draft.markdown
        while text.hasSuffix("\n") || text.hasSuffix(" ") { text.removeLast() }
        draft.markdown = text + "\n\n" + line + "\n"
        draft.updatedAt = .now
    }

    // MARK: Sortieren

    /// Schreibt `order` lückenlos 0…n in der gegebenen Reihenfolge.
    private func applyOrder(_ attachments: [DraftAttachment]) {
        guard isDraftAlive else { return }
        for (position, attachment) in attachments.enumerated() where attachment.order != position {
            attachment.order = position
        }
        draft.updatedAt = .now
    }

    private func move(from source: IndexSet, to destination: Int) {
        var sorted = draft.sortedAttachments
        sorted.move(fromOffsets: source, toOffset: destination)
        applyOrder(sorted)
    }

    private func shift(_ attachment: DraftAttachment, by delta: Int) {
        var sorted = draft.sortedAttachments
        guard let index = sorted.firstIndex(where: { $0.id == attachment.id }) else { return }
        let target = index + delta
        guard sorted.indices.contains(target) else { return }
        sorted.swapAt(index, target)
        applyOrder(sorted)
    }

    /// Ganz nach vorne – das erste Foto wird in WordPress zum Beitragsbild.
    private func makeFeatured(_ attachment: DraftAttachment) {
        var sorted = draft.sortedAttachments
        guard let index = sorted.firstIndex(where: { $0.id == attachment.id }) else { return }
        sorted.insert(sorted.remove(at: index), at: 0)
        applyOrder(sorted)
    }

    // MARK: Import

    static let maxPDFBytes = 20_000_000
    /// Grenze für das gesamte Material eines Entwurfs – alles geht pro Anfrage an Claude.
    static let maxTotalBytes = 24_000_000

    private var isDraftAlive: Bool {
        draft.modelContext != nil && !draft.isDeleted
    }

    private var totalBytes: Int {
        (draft.attachments ?? []).reduce(0) { $0 + $1.sizeInBytes }
    }

    /// Prüft, ob noch Platz ist; sonst freundliche Meldung.
    private func fits(_ byteCount: Int, name: String) -> Bool {
        guard totalBytes + byteCount <= Self.maxTotalBytes else {
            importError = "Für „\(name)“ ist kein Platz mehr – pro Post passen insgesamt etwa 24 MB Material. Nimm lieber ein paar Dateien raus."
            return false
        }
        return true
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        isImporting = true
        defer { isImporting = false }
        for item in items {
            guard let raw = try? await item.loadTransferable(type: Data.self) else { continue }
            // Kameradaten vor dem Verkleinern lesen – danach sind die Metadaten weg.
            let facts = await Self.facts(raw)
            if let jpeg = await Self.process(raw) {
                guard fits(jpeg.count, name: "Foto") else { break }
                add(kind: .image, mediaType: "image/jpeg", data: jpeg, filename: "foto.jpg")
                appendToNotes(facts)
            }
        }
    }

    private func importDropped(_ providers: [NSItemProvider]) async {
        isImporting = true
        defer { isImporting = false }
        for provider in providers.prefix(10) {
            guard let raw = await Self.loadImageData(provider) else { continue }
            let facts = await Self.facts(raw)
            if let jpeg = await Self.process(raw) {
                guard fits(jpeg.count, name: "Foto") else { break }
                add(kind: .image, mediaType: "image/jpeg", data: jpeg, filename: "foto.jpg")
                appendToNotes(facts)
            }
        }
    }

    private static func loadImageData(_ provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(for: .image) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }

    private func importFiles(_ urls: [URL]) async {
        isImporting = true
        defer { isImporting = false }
        for url in urls {
            guard let data = await Self.read(url) else { continue }
            let type = UTType(filenameExtension: url.pathExtension)
            if type?.conforms(to: .pdf) == true {
                guard data.count <= Self.maxPDFBytes else {
                    importError = "„\(url.lastPathComponent)“ ist zu groß (max. 20 MB pro PDF)."
                    continue
                }
                guard fits(data.count, name: url.lastPathComponent) else { continue }
                add(kind: .pdf, mediaType: "application/pdf", data: data, filename: url.lastPathComponent)
            } else if let jpeg = await Self.process(data) {
                guard fits(jpeg.count, name: url.lastPathComponent) else { continue }
                let facts = await Self.facts(data)
                add(kind: .image, mediaType: "image/jpeg", data: jpeg, filename: url.lastPathComponent)
                appendToNotes(facts)
            } else {
                importError = "„\(url.lastPathComponent)“ kann ich nicht als Bild lesen."
            }
        }
    }

    /// Datei lesen (inkl. Security-Scope) abseits des Main Threads – PDFs können 20 MB groß sein.
    private static func read(_ url: URL) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try? Data(contentsOf: url)
        }.value
    }

    /// Verkleinern & Neu-Kodieren abseits des Main Threads.
    private static func process(_ data: Data) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            ImageProcessor.prepareForUpload(data)
        }.value
    }

    /// Kameradaten aus den Originaldaten (EXIF/TIFF, nie GPS) abseits des Main Threads.
    private static func facts(_ data: Data) async -> String? {
        await Task.detached(priority: .userInitiated) {
            ImageProcessor.photoFacts(data)
        }.value
    }

    /// Hängt eine Zeile an die Notizen (nicht an die Bildunterschrift); doppelte Zeilen bleiben draußen.
    private func appendToNotes(_ line: String?) {
        guard let line, isDraftAlive else { return }
        let lines = draft.notes.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard !lines.contains(line) else { return }
        draft.notes = draft.notes.nonEmpty == nil ? line : draft.notes.trimmed + "\n" + line
        draft.updatedAt = .now
    }

    private func add(kind: AttachmentKind, mediaType: String, data: Data, filename: String) {
        // Der Entwurf kann während des Imports gelöscht worden sein.
        guard isDraftAlive else { return }
        let nextOrder = (draft.attachments ?? []).map(\.order).max().map { $0 + 1 } ?? 0
        let attachment = DraftAttachment(kind: kind, mediaType: mediaType, data: data,
                                         filename: filename, order: nextOrder)
        context.insert(attachment)
        attachment.draft = draft
        draft.updatedAt = .now
    }

    private func delete(at offsets: IndexSet) {
        let sorted = draft.sortedAttachments
        remove(offsets.filter { sorted.indices.contains($0) }.map { sorted[$0] })
    }

    /// Läuft gerade ein KI-Schritt für diesen Entwurf? Dann ist Löschen gesperrt.
    private var isPipelineBusy: Bool {
        app.pipeline(for: draft).isRunning
    }

    /// Wartet einen laufenden KI-Schritt ab, ohne ihn abzubrechen (er liest bzw. schreibt ggf. den Anhang),
    /// dann wird gelöscht. Die UI sperrt das Löschen währenddessen ohnehin – das hier ist das Sicherheitsnetz.
    private func remove(_ attachments: [DraftAttachment]) {
        guard !attachments.isEmpty else { return }
        let pipeline = app.pipeline(for: draft)
        Task {
            await pipeline.waitForIdle()
            for attachment in attachments where attachment.modelContext != nil && !attachment.isDeleted {
                context.delete(attachment)
            }
            if isDraftAlive { draft.updatedAt = .now }
        }
    }
}
