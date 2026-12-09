import SwiftUI
import SwiftData
import KopfstimmeKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Gespeicherte Teaser eines Entwurfs – je Gerät in den UserDefaults, bewusst kein SwiftData-/CloudKit-Feld.
struct SavedSocialTeasers: Codable, Equatable {
    var teasers: SocialTeasers
    var generatedAt: Date
    /// So, wie Claude sie geliefert hat – um Handarbeit vor „Neu erzeugen“ zu erkennen (fehlt in alten Daten).
    var original: SocialTeasers?
}

enum SocialTeaserStore {
    private static func key(_ id: UUID) -> String { "socialTeasers.\(id.uuidString)" }

    static func load(for id: UUID) -> SavedSocialTeasers? {
        guard let data = UserDefaults.standard.data(forKey: key(id)) else { return nil }
        return try? JSONDecoder().decode(SavedSocialTeasers.self, from: data)
    }

    static func save(_ saved: SavedSocialTeasers, for id: UUID) {
        if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: key(id)) }
    }

    static func remove(for id: UUID) {
        UserDefaults.standard.removeObject(forKey: key(id))
    }
}

/// „Social-Teaser“: kurze Ankündigungen für Mastodon, Bluesky, Instagram und den Newsletter –
/// in deiner Stimme, bearbeitbar, mit Zeichenzähler, zum Kopieren und Teilen.
struct SocialTeaserSheet: View {
    @Bindable var draft: Draft
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var teasers: SocialTeasers?
    @State private var generatedAt: Date?
    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var copiedChannel: SocialChannel?
    @State private var task: Task<Void, Never>?
    /// Claudes letzte Fassung; weicht `teasers` davon ab, hast du von Hand nachgebessert.
    @State private var original: SocialTeasers?
    @State private var confirmsRegenerate = false
    /// Entprelltes Speichern – nicht bei jedem Tastendruck in die UserDefaults schreiben.
    @State private var persistTask: Task<Void, Never>?

    private var hasManualEdits: Bool { teasers != nil && original != nil && teasers != original }

    /// Öffentlicher Link: erst, wenn der Post erschienen oder geplant ist – Entwurfs-Links sehen Leser nicht.
    private var publicLink: URL? {
        guard draft.phase.isLiveOrScheduled, let link = draft.wpLink else { return nil }
        return URL(string: link)
    }

    private var canGenerate: Bool {
        DemoData.fakesConnection || app.makeClaudeClient() != nil
    }

    var body: some View {
        NavigationStack {
            Group {
                if let teasers {
                    teaserForm(teasers)
                } else {
                    emptyState
                }
            }
            .paperFormBackground()
            .navigationTitle("Social-Teaser")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                }
                if teasers != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Neu erzeugen", systemImage: "arrow.clockwise") {
                            if hasManualEdits { confirmsRegenerate = true } else { generate() }
                        }
                            .disabled(isGenerating || !canGenerate)
                            .help("Alle Teaser neu schreiben lassen")
                        .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                    }
                }
            }
        }
        .presentationBackground(Paper.ground)
        #if os(macOS)
        .frame(minWidth: 520, idealWidth: 600, minHeight: 560, idealHeight: 720)
        #endif
        .onAppear(perform: load)
        .onDisappear {
            task?.cancel()
            persistTask?.cancel()
            persist()
        }
        .onChange(of: teasers) { schedulePersist() }
        .confirmationDialog("Teaser neu schreiben lassen?", isPresented: $confirmsRegenerate,
                            titleVisibility: .visible) {
            Button("Neu erzeugen", role: .destructive) { generate() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Du hast die Teaser bearbeitet. Neu erzeugen ersetzt deine Änderungen.")
        }
    }

    // MARK: Leerzustand

    private var emptyState: some View {
        ContentUnavailableView {
            Label { Text("Teaser für deinen Post").font(.sans(.title2, weight: .bold)) }
                icon: { Image(systemName: "megaphone") }
        } description: {
            Group {
                if canGenerate {
                    Text("Claude schreibt dir kurze Ankündigungen für Mastodon, Bluesky, Instagram und deinen Newsletter – in deinem Stil. Du kannst alles anpassen, bevor du es teilst.")
                } else {
                    Text("Dafür braucht Kopfstimme deinen Claude-Key. Trag ihn in den Einstellungen ein.")
                }
            }
            .font(.sans(.body))
        } actions: {
            if isGenerating {
                ProgressView("Schreibt Teaser…")
            } else if canGenerate {
                Button("Teaser schreiben", systemImage: "sparkles") { generate() }
                    .buttonStyle(.hausschriftProminent)
            }
            if let errorMessage {
                Text(errorMessage).font(.sans(.footnote)).foregroundStyle(.red).multilineTextAlignment(.center)
            }
        }
    }

    // MARK: Teaser

    private func teaserForm(_ current: SocialTeasers) -> some View {
        Form { Group {
            if isGenerating {
                Section {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Schreibt neue Teaser…").foregroundStyle(.secondary)
                    }
                }
            }
            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }
            linkSection(current)
            ForEach(SocialChannel.allCases) { channel in
                channelSection(channel)
            }
            if let generatedAt {
                Section {
                    EmptyView()
                } footer: {
                    Text("Erzeugt \(generatedAt.formatted(.relative(presentation: .named))). Gespeichert nur auf diesem Gerät.")
                }
            }
        }.paperRow() }
        .formStyle(.grouped)
        .disabled(isGenerating)
    }

    @ViewBuilder
    private func linkSection(_ current: SocialTeasers) -> some View {
        if current.hasPlaceholder {
            Section {
                if let publicLink {
                    Button("Link zum Beitrag einsetzen", systemImage: "link") {
                        teasers = current.fillingLink(publicLink)
                        original = original?.fillingLink(publicLink)
                        Announcer.announce("Link eingesetzt")
                    }
                } else {
                    Label("Noch kein öffentlicher Link", systemImage: "link.badge.plus")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text(publicLink == nil
                     ? "„\(SocialLimits.linkPlaceholder)“ steht als Platzhalter im Text. Sobald der Post geplant oder veröffentlicht ist, kannst du hier den echten Link einsetzen."
                     : "Ersetzt den Platzhalter „\(SocialLimits.linkPlaceholder)“ durch den Link deines Posts.")
            }
        }
    }

    private func channelSection(_ channel: SocialChannel) -> some View {
        let text = teasers?[channel] ?? ""
        return Section {
            TextField(channel.displayName, text: binding(for: channel), axis: .vertical)
                .lineLimit(3...14)
                .labelsHidden()
            HStack {
                Button(copiedChannel == channel ? "Kopiert" : "Kopieren",
                       systemImage: copiedChannel == channel ? "checkmark" : "doc.on.doc") {
                    copy(text, channel: channel)
                }
                Spacer()
                ShareLink(item: text) {
                    Label("Teilen", systemImage: "square.and.arrow.up")
                }
            }
            .buttonStyle(.borderless)
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            HStack {
                Label(channel.displayName, systemImage: symbol(for: channel))
                Spacer()
                CharacterCounter(text: text, channel: channel)
            }
        }
    }

    private func binding(for channel: SocialChannel) -> Binding<String> {
        Binding(
            get: { teasers?[channel] ?? "" },
            set: { newValue in teasers?[channel] = newValue }
        )
    }

    private func symbol(for channel: SocialChannel) -> String {
        switch channel {
        case .mastodon: return "bubble.left.and.text.bubble.right"
        case .bluesky: return "bird"
        case .instagram: return "camera"
        case .newsletter: return "envelope"
        }
    }

    // MARK: Aktionen

    private func load() {
        guard teasers == nil, let saved = SocialTeaserStore.load(for: draft.id) else { return }
        teasers = saved.teasers
        generatedAt = saved.generatedAt
        original = saved.original
    }

    private func schedulePersist() {
        persistTask?.cancel()
        persistTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            persist()
        }
    }

    private func persist() {
        guard let teasers else { return }
        SocialTeaserStore.save(SavedSocialTeasers(teasers: teasers, generatedAt: generatedAt ?? .now,
                                                  original: original), for: draft.id)
    }

    private func generate() {
        guard !isGenerating else { return }
        errorMessage = nil
        isGenerating = true
        let markdown = draft.markdown
        let title = draft.displayTitle
        let link = publicLink
        #if DEBUG
        if DemoData.fakesConnection {
            task = Task {
                try? await Task.sleep(for: .milliseconds(600))
                finish(with: DemoData.socialTeasers(title: title, url: link), cost: 0)
            }
            return
        }
        #endif
        guard let client = app.makeClaudeClient() else {
            isGenerating = false
            errorMessage = AppError.claudeMissing.localizedDescription
            return
        }
        let engine = StyleEngine(client: client, author: app.authorProfile)
        let dossier = StyleProfile.current(in: modelContext).dossier ?? StyleDossier()
        task = Task {
            do {
                let result = try await engine.socialTeasers(for: markdown, title: title, url: link, dossier: dossier)
                finish(with: result, cost: await client.totalCostUSD)
            } catch {
                let cost = await client.totalCostUSD
                if cost > 0 { draft.costUSD += cost }
                isGenerating = false
                if !isCancellation(error) { errorMessage = userMessage(for: error) }
            }
        }
    }

    private func finish(with result: SocialTeasers, cost: Double) {
        if cost > 0 { draft.costUSD += cost }
        generatedAt = .now
        original = result
        teasers = result
        isGenerating = false
        Announcer.announce("Teaser fertig")
    }

    private func copy(_ text: String, channel: SocialChannel) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        copiedChannel = channel
        Announcer.announce("\(channel.displayName)-Teaser kopiert")
        Task {
            try? await Task.sleep(for: .seconds(2))
            if copiedChannel == channel { copiedChannel = nil }
        }
    }
}

/// „123 / 500“ – rot, sobald der Kanal das Limit überschreitet.
private struct CharacterCounter: View {
    let text: String
    let channel: SocialChannel

    var body: some View {
        let length = SocialLimits.length(of: text, for: channel)
        if let limit = channel.limit {
            let over = length > limit
            Text("\(length) / \(limit)")
                .monospacedDigit()
                .foregroundStyle(over ? Color.red : Color.secondary)
                .accessibilityLabel(over ? "\(length - limit) Zeichen zu lang" : "\(limit - length) Zeichen frei")
        } else {
            Text("\(length) Zeichen").monospacedDigit().foregroundStyle(.secondary)
        }
    }
}
