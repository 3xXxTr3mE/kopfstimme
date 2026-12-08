import SwiftUI
import SwiftData

/// „An anderen Text anhängen…“: Ein Text (meist eine Notiz) wandert in einen anderen, der noch nicht geplant oder
/// online ist. Das Anhängen selbst macht der Aufrufer (`Draft.absorb`).
struct AttachToDraftSheet: View {
    let idea: Draft
    let onAttach: (Draft) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Draft.updatedAt, order: .reverse) private var allDrafts: [Draft]

    /// Texte in Arbeit zuerst, Notizen ans Ende.
    private var candidates: [Draft] {
        let open = allDrafts.filter { draft in
            draft.id != idea.id && !draft.phase.isLiveOrScheduled && draft.phase != .writing && !draft.isUntouchedEmpty
        }
        return open.filter { $0.maturity != .note } + open.filter { $0.maturity == .note }
    }

    var body: some View {
        NavigationStack {
            Group {
                if candidates.isEmpty {
                    ContentUnavailableView("Kein passender Text",
                                           systemImage: "tray",
                                           description: Text("Anhängen geht an Texte, die noch nicht geplant oder online sind."))
                } else {
                    List {
                        Section {
                            ForEach(candidates) { draft in
                                Button {
                                    onAttach(draft)
                                    dismiss()
                                } label: {
                                    TextRow(draft: draft)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Hängt den Text an diesen an")
                            }
                        } header: {
                            Text("„\(idea.listTitle)“ anhängen an …")
                                .textCase(nil)
                                .lineLimit(2)
                        } footer: {
                            Text("Text, Gedanken, Links und Fotos kommen ans Ende des gewählten Textes, der angehängte verschwindet danach.")
                        }
                    }
                }
            }
            .navigationTitle("An Text anhängen")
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
