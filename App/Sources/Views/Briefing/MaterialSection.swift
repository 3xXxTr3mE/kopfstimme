import SwiftUI
import SwiftData
import PhotosUI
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
            ForEach(draft.sortedAttachments) { attachment in
                HStack(alignment: .top, spacing: 12) {
                    AttachmentThumb(attachment: attachment, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        if attachment.kind == .pdf {
                            Text(attachment.filename.nonEmpty ?? "PDF")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                        }
                        TextField(attachment.kind == .pdf ? "Worum geht's im PDF?" : "Bildunterschrift",
                                  text: Bindable(attachment).caption, axis: .vertical)
                            .lineLimit(1...4)
                    }
                }
                .padding(.vertical, 2)
                .contextMenu {
                    Button("Entfernen", systemImage: "trash", role: .destructive) {
                        remove([attachment])
                    }
                }
            }
            .onDelete(perform: delete)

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
            Text("Fotos werden auf 2000 px verkleinert und ohne Standortdaten gespeichert.")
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
            if let jpeg = await Self.process(raw) {
                guard fits(jpeg.count, name: "Foto") else { break }
                add(kind: .image, mediaType: "image/jpeg", data: jpeg, filename: "foto.jpg")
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
                add(kind: .image, mediaType: "image/jpeg", data: jpeg, filename: url.lastPathComponent)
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

    /// Wartet erst einen laufenden KI-Schritt ab (der ggf. in den Anhang schreibt), dann wird gelöscht.
    private func remove(_ attachments: [DraftAttachment]) {
        guard !attachments.isEmpty else { return }
        let draftID = draft.id
        Task {
            await app.cancelPipelineAndWait(for: draftID)
            for attachment in attachments where attachment.modelContext != nil && !attachment.isDeleted {
                context.delete(attachment)
            }
            if isDraftAlive { draft.updatedAt = .now }
        }
    }
}
