import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers

/// Fotos und PDFs als Material. Fotos werden sofort verkleinert und ohne EXIF/GPS gespeichert.
struct MaterialSection: View {
    @Bindable var draft: Draft
    @Environment(\.modelContext) private var context
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showFileImporter = false
    @State private var isImporting = false
    @State private var importError: String?

    var body: some View {
        Section {
            ForEach(draft.sortedAttachments) { attachment in
                HStack(alignment: .top, spacing: 12) {
                    AttachmentThumb(attachment: attachment, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        if attachment.kind == .pdf {
                            Text(attachment.filename.nonEmpty ?? "PDF")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                        }
                        TextField(attachment.kind == .pdf ? "Worum geht's im PDF?" : "Bildunterschrift",
                                  text: Bindable(attachment).caption, axis: .vertical)
                            .lineLimit(1...4)
                    }
                }
                .padding(.vertical, 2)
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

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        isImporting = true
        defer { isImporting = false }
        for item in items {
            guard let raw = try? await item.loadTransferable(type: Data.self) else { continue }
            if let jpeg = await Self.process(raw) {
                add(kind: .image, mediaType: "image/jpeg", data: jpeg, filename: "foto.jpg")
            }
        }
    }

    private func importFiles(_ urls: [URL]) async {
        isImporting = true
        defer { isImporting = false }
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { continue }
            let type = UTType(filenameExtension: url.pathExtension)
            if type?.conforms(to: .pdf) == true {
                guard data.count < 30_000_000 else {
                    importError = "„\(url.lastPathComponent)“ ist zu groß (max. 30 MB)."
                    continue
                }
                add(kind: .pdf, mediaType: "application/pdf", data: data, filename: url.lastPathComponent)
            } else if let jpeg = await Self.process(data) {
                add(kind: .image, mediaType: "image/jpeg", data: jpeg, filename: url.lastPathComponent)
            } else {
                importError = "„\(url.lastPathComponent)“ kann ich nicht als Bild lesen."
            }
        }
    }

    /// Verkleinern & Neu-Kodieren abseits des Main Threads.
    private static func process(_ data: Data) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            ImageProcessor.prepareForUpload(data)
        }.value
    }

    private func add(kind: AttachmentKind, mediaType: String, data: Data, filename: String) {
        let nextOrder = (draft.attachments ?? []).map(\.order).max().map { $0 + 1 } ?? 0
        let attachment = DraftAttachment(kind: kind, mediaType: mediaType, data: data,
                                         filename: filename, order: nextOrder)
        context.insert(attachment)
        attachment.draft = draft
        draft.updatedAt = .now
    }

    private func delete(at offsets: IndexSet) {
        let sorted = draft.sortedAttachments
        for index in offsets where sorted.indices.contains(index) {
            context.delete(sorted[index])
        }
        draft.updatedAt = .now
    }
}
