import SwiftUI
import KopfstimmeKit

/// Versionsverlauf eines Entwurfs: frühere Fassungen mit Anlass und Wort-Bilanz, farbiger Vergleich mit dem
/// aktuellen Text und „Wiederherstellen“ (der aktuelle Stand wird vorher gesichert).
struct HistoryView: View {
    let draft: Draft
    let pipeline: DraftPipeline
    @Environment(\.dismiss) private var dismiss
    @State private var history = DraftHistoryStore.shared
    @State private var selection: DraftVersion.ID?
    /// Wort-Bilanz je Fassung gegenüber dem aktuellen Text (im Hintergrund berechnet).
    @State private var summaries: [DraftVersion.ID: TextDiff.Summary] = [:]

    private var versions: [DraftVersion] { history.versions(for: draft.id) }

    var body: some View {
        NavigationStack {
            Group {
                if versions.isEmpty {
                    ContentUnavailableView {
                        Label { Text("Noch kein Verlauf").font(.sans(.title2, weight: .bold)) }
                            icon: { Image(systemName: "clock.arrow.circlepath") }
                    } description: {
                        Text("Vor jeder KI-Änderung und beim Schreiben sichert Kopfstimme deinen Text hier – nur auf diesem Gerät.")
                            .font(.sans(.body))
                    }
                } else {
                    list
                }
            }
            .paperFormBackground()
            .navigationTitle("Verlauf")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationDestination(for: DraftVersion.self) { version in
                VersionDetailView(version: version, current: draft.markdown,
                                  canRestore: !pipeline.isRunning) {
                    pipeline.restoreVersion(version)
                    Announcer.announce("Fassung wiederhergestellt – Rückgängig möglich")
                    dismiss()
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                }
            }
        }
        .presentationBackground(Paper.ground)
        #if os(macOS)
        .frame(minWidth: 620, idealWidth: 720, minHeight: 480, idealHeight: 620)
        #endif
        .task(id: versions.map(\.id)) { await computeSummaries() }
    }

    private var list: some View {
        List {
            Section {
                ForEach(versions) { version in
                    NavigationLink(value: version) {
                        VersionRow(version: version, summary: summaries[version.id],
                                   isCurrent: version.markdown == draft.markdown)
                    }
                }
            } footer: {
                Text("Höchstens \(DraftHistoryStore.limit) Fassungen je Entwurf, nur auf diesem Gerät gespeichert.")
            }
            .paperRow()
        }
    }

    /// Je Fassung einzeln im Hintergrund – die Zeilen füllen sich nach und nach, statt alle auf die
    /// langsamste zu warten.
    private func computeSummaries() async {
        let current = draft.markdown
        var result: [UUID: TextDiff.Summary] = [:]
        for version in versions {
            if Task.isCancelled { return }
            guard result[version.id] == nil else { continue }   // doppelte IDs aus einer alten Datei
            let text = version.markdown
            let summary = await Task.detached(priority: .utility) {
                TextDiff.summary(of: TextDiff.diff(from: current, to: text))
            }.value
            if Task.isCancelled { return }
            result[version.id] = summary
            summaries[version.id] = summary
        }
    }
}

/// Eine Zeile: Anlass, Zeitpunkt, Wortzahl und was sich gegenüber jetzt ändern würde.
private struct VersionRow: View {
    let version: DraftVersion
    let summary: TextDiff.Summary?
    let isCurrent: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: version.symbol)
                .foregroundStyle(version.kind == .ai ? Paper.accent : .secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(version.label)
                    .font(.sans(.body, weight: .medium))
                Text("\(version.date.formatted(.relative(presentation: .named))) · \(version.wordCount.formatted()) Wörter")
                    .font(.sans(.caption))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if isCurrent {
                Text("Aktuell")
                    .font(.sans(.caption))
                    .foregroundStyle(.secondary)
            } else if let summary {
                HStack(spacing: 6) {
                    if summary.insertedWords > 0 {
                        Text("+\(summary.insertedWords)").foregroundStyle(.green)
                    }
                    if summary.removedWords > 0 {
                        Text("−\(summary.removedWords)").foregroundStyle(.red)
                    }
                }
                .font(.sans(.caption).monospacedDigit())
                .accessibilityLabel("\(summary.insertedWords) Wörter kämen zurück, \(summary.removedWords) fielen weg")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Vergleich einer Fassung mit dem aktuellen Text: Grün kommt zurück, Rot fällt weg.
private struct VersionDetailView: View {
    let version: DraftVersion
    let current: String
    let canRestore: Bool
    let onRestore: () -> Void

    @State private var showsChanges = true
    @State private var segments: [TextDiff.Segment]?
    @State private var confirmsRestore = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Ansicht", selection: $showsChanges) {
                    Text("Änderungen").tag(true)
                    Text("Nur Text").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if showsChanges {
                    Text("Grün kommt mit dieser Fassung zurück, Rot fällt weg.")
                        .font(.sans(.caption))
                        .foregroundStyle(.secondary)
                    if let segments {
                        Text(Self.attributed(segments))
                            .textSelection(.enabled)
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    Text(version.markdown)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(version.label)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Wiederherstellen", systemImage: "arrow.uturn.backward") {
                    confirmsRestore = true
                }
                .disabled(!canRestore || version.markdown == current)
                .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
            }
        }
        .confirmationDialog("Diese Fassung wiederherstellen?", isPresented: $confirmsRestore, titleVisibility: .visible) {
            Button("Wiederherstellen") { onRestore() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Dein aktueller Text landet vorher im Verlauf – und „Rückgängig“ holt ihn sofort zurück.")
        }
        .task {
            let old = current
            let new = version.markdown
            segments = await Task.detached(priority: .userInitiated) { TextDiff.diff(from: old, to: new) }.value
        }
    }

    static func attributed(_ segments: [TextDiff.Segment]) -> AttributedString {
        var result = AttributedString()
        for segment in segments {
            var part = AttributedString(segment.text)
            switch segment.kind {
            case .equal:
                break
            case .inserted:
                part.foregroundColor = .green
                part.backgroundColor = Color.green.opacity(0.12)
            case .removed:
                part.foregroundColor = .red
                part.strikethroughStyle = .single
                part.backgroundColor = Color.red.opacity(0.1)
            }
            result += part
        }
        return result
    }
}
