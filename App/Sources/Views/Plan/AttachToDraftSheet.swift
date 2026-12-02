import SwiftUI
import SwiftData

/// „An Entwurf anhängen…“: Eine Idee wandert in einen Entwurf, der noch nicht geschrieben ist
/// (Idee, Briefing oder Gliederung). Das Anhängen selbst macht der Aufrufer (`Draft.absorb`).
struct AttachToDraftSheet: View {
    let idea: Draft
    let onAttach: (Draft) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Draft.updatedAt, order: .reverse) private var allDrafts: [Draft]

    /// Entwürfe vor dem Schreiben – andere Ideen ans Ende.
    private var candidates: [Draft] {
        let open = allDrafts.filter { draft in
            draft.id != idea.id && [.idea, .briefing, .outline].contains(draft.phase) && !draft.isUntouchedEmpty
        }
        return open.filter { $0.phase != .idea } + open.filter { $0.phase == .idea }
    }

    var body: some View {
        NavigationStack {
            Group {
                if candidates.isEmpty {
                    ContentUnavailableView("Kein passender Entwurf",
                                           systemImage: "tray",
                                           description: Text("Anhängen geht an Entwürfe, die noch nicht geschrieben sind."))
                } else {
                    List {
                        Section {
                            ForEach(candidates) { draft in
                                Button {
                                    onAttach(draft)
                                    dismiss()
                                } label: {
                                    DraftRow(draft: draft)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Hängt die Idee an diesen Entwurf an")
                            }
                        } header: {
                            Text("„\(idea.listTitle)“ anhängen an …")
                                .textCase(nil)
                                .lineLimit(2)
                        } footer: {
                            Text("Gedanken, Links und Fotos der Idee kommen in den Entwurf, die Idee verschwindet danach aus der Inbox.")
                        }
                    }
                }
            }
            .navigationTitle("An Entwurf anhängen")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 460, minHeight: 380, idealHeight: 480)
        #endif
    }
}
