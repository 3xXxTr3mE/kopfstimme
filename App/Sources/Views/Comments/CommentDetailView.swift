import SwiftUI
import SwiftData
import KopfstimmeKit

/// Ein Kommentar: Original, Gesprächskontext, Antwortvorschlag (Claude) und Antworten/Moderieren.
/// Antworten ist öffentlich – deshalb nur nach ausdrücklicher Bestätigung.
struct CommentDetailView: View {
    @State var comment: WPComment
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Query private var profiles: [StyleProfile]
    private let inbox = CommentInbox.shared

    @State private var replyText = ""
    @State private var isSuggesting = false
    @State private var isSending = false
    @State private var confirmsReply = false
    @State private var pendingAction: CommentAction?
    @State private var errorMessage: String?
    @State private var sentReply: WPComment?
    @State private var suggestionTask: Task<Void, Never>?

    private var dossier: StyleDossier { profiles.first?.dossier ?? StyleDossier() }
    private var parent: WPComment? { inbox.parent(of: comment) }
    private var isBusy: Bool { isSuggesting || isSending }

    var body: some View {
        Form {
            Group {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(comment.authorName).font(.sans(.headline))
                        Spacer()
                        if let date = comment.date {
                            Text(date, format: .dateTime.day().month().hour().minute())
                                .font(.sans(.caption))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(comment.plainText)
                        .textSelection(.enabled)
                    if let host = comment.authorURL?.host() {
                        // Bewusst kein Link – Kommentar-Webseiten sind oft Spam.
                        Label(host, systemImage: "globe")
                            .font(.sans(.caption))
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(comment.postTitle.map { "Zu „\($0)“" } ?? "Kommentar")
            } footer: {
                Text(comment.status.label)
            }

            if let parent {
                Section("Davor im Gespräch") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(parent.authorName).font(.sans(.subheadline, weight: .semibold))
                        Text(parent.plainText).font(.sans(.subheadline)).foregroundStyle(.secondary)
                    }
                }
            }

            replySection

            if let sentReply {
                Section("Deine Antwort") {
                    Text(sentReply.plainText)
                    if sentReply.status == .hold {
                        Label("Wartet in WordPress noch auf Freigabe.", systemImage: "clock")
                            .font(.sans(.caption))
                            .foregroundStyle(.orange)
                    }
                }
            }
            }
            .paperRow()
        }
        .formStyle(.grouped)
        // Papier wie die Kommentarliste davor (sonst Systemgrau nach dem Antippen).
        .paperFormBackground()
        .navigationTitle(comment.authorName)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { ToolbarItem(placement: .primaryAction) { moderationMenu } }
        .confirmationDialog("Antwort veröffentlichen?", isPresented: $confirmsReply, titleVisibility: .visible) {
            Button("Öffentlich antworten") { send() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(replyConfirmationMessage)
        }
        .confirmationDialog(pendingAction?.title ?? "", isPresented: Binding(
            get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }
        ), titleVisibility: .visible, presenting: pendingAction) { action in
            Button(action.confirmLabel, role: .destructive) { moderate(action) }
            Button("Abbrechen", role: .cancel) {}
        } message: { action in
            Text(action.message)
        }
        .alert("Hat nicht geklappt", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear {
            inbox.beginViewing(comment.id)
            if let fresh = inbox.current(comment.id) { comment.status = fresh.status }
        }
        .onDisappear {
            suggestionTask?.cancel()
            inbox.endViewing(comment.id)
        }
    }

    /// Bestätigung mit Vorschau des Sendetexts – und einer Warnung, falls fremde Links drinstehen
    /// (z. B. aus einem Kommentar in den Vorschlag geschmuggelt).
    private var replyConfirmationMessage: String {
        let text = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let preview = text.count > 280 ? String(text.prefix(280)) + " …" : text
        var message = "Deine Antwort erscheint unter dem Kommentar auf \(app.blogNameDative) – sichtbar für alle:\n\n„\(preview)“"
        if let site = app.wordpressCredentials?.siteURL {
            let foreign = CommentReplySafety.foreignLinks(in: text, site: site)
            if !foreign.isEmpty {
                message += "\n\n⚠️ Enthält fremde Links: \(foreign.joined(separator: ", ")). Prüf, ob du die wirklich veröffentlichen willst."
            }
        }
        return message
    }

    private var replySection: some View {
        Section {
            TextEditor(text: $replyText)
                .frame(minHeight: 110)
                .disabled(isBusy)
                .accessibilityLabel("Antwort")
            Button {
                suggest()
            } label: {
                if isSuggesting {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Claude formuliert…")
                    }
                } else {
                    Label(replyText.trimmed.isEmpty ? "Antwort vorschlagen" : "Neuer Vorschlag",
                          systemImage: "sparkles")
                }
            }
            .disabled(isBusy || app.claude == nil)
            Button {
                confirmsReply = true
            } label: {
                if isSending {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Sende…")
                    }
                } else {
                    Label("Antworten…", systemImage: "arrowshape.turn.up.left")
                }
            }
            .disabled(isBusy || replyText.trimmed.isEmpty)
        } header: {
            Text("Antwort")
        } footer: {
            if app.claude == nil {
                Text("Für Vorschläge brauchst du einen Claude-Key. Antworten geht auch ohne.")
            } else {
                Text("Der Vorschlag kommt in deinem Stil (Claude Haiku). Gesendet wird erst, wenn du bestätigst.")
            }
        }
    }

    private var moderationMenu: some View {
        Menu {
            if comment.status != .approved {
                Button("Freigeben", systemImage: "checkmark") { setStatus(.approved) }
            }
            if comment.status == .approved {
                Button("Zurückhalten", systemImage: "pause.circle") { setStatus(.hold) }
            }
            Button("Als Spam markieren…", systemImage: "xmark.octagon") { pendingAction = .spam(comment) }
            Button("In den Papierkorb…", systemImage: "trash", role: .destructive) { pendingAction = .trash(comment) }
        } label: {
            Label("Moderieren", systemImage: "ellipsis.circle")
        }
        .disabled(isBusy)
    }

    // MARK: Aktionen

    private func suggest() {
        guard let engine = app.styleEngine else {
            errorMessage = AppError.claudeMissing.localizedDescription
            return
        }
        let comment = comment
        let parent = parent
        let dossier = dossier
        let excerpt = app.corpus.first { $0.id == comment.postID }.map { String($0.plainText.prefix(1_200)) } ?? ""
        isSuggesting = true
        suggestionTask = Task {
            defer { isSuggesting = false }
            do {
                let text = try await engine.replySuggestion(to: comment, postExcerpt: excerpt, parent: parent,
                                                            dossier: dossier)
                guard !Task.isCancelled else { return }
                replyText = text
                Announcer.announce("Antwortvorschlag da")
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private func send() {
        let text = replyText.trimmed
        guard !text.isEmpty else { return }
        isSending = true
        Task {
            defer { isSending = false }
            do {
                sentReply = try await inbox.reply(to: comment, text: text, using: app)
                replyText = ""
                Announcer.announce("Antwort veröffentlicht")
            } catch {
                errorMessage = WPComment.isPermissionError(error)
                    ? "WordPress hat die Antwort abgelehnt – prüf, ob dein Konto auf diesem Blog kommentieren darf."
                    : error.localizedDescription
            }
        }
    }

    private func setStatus(_ status: WPCommentStatus) {
        Task {
            do {
                try await inbox.setStatus(status, for: comment, using: app)
                comment.status = status
                Announcer.announce(status == .approved ? "Kommentar freigegeben" : "Kommentar zurückgehalten")
            } catch {
                errorMessage = permissionAwareMessage(error)
            }
        }
    }

    private func moderate(_ action: CommentAction) {
        Task {
            do {
                switch action {
                case .spam: try await inbox.setStatus(.spam, for: comment, using: app)
                case .trash: try await inbox.trash(comment, using: app)
                }
                Announcer.announce(action.doneMessage)
                dismiss()
            } catch {
                errorMessage = permissionAwareMessage(error)
            }
        }
    }

    private func permissionAwareMessage(_ error: any Error) -> String {
        WPComment.isPermissionError(error)
            ? "Dein WordPress-Konto darf Kommentare nicht moderieren (nötig: Rolle „Redakteur“ oder „Administrator“)."
            : error.localizedDescription
    }
}

/// Plakette mit der Zahl ausstehender Kommentare (frischt sich gedrosselt auf).
struct CommentBadgeModifier: ViewModifier {
    @Environment(AppModel.self) private var app
    private let inbox = CommentInbox.shared

    func body(content: Content) -> some View {
        content
            .badge(inbox.pendingCount ?? 0)
            .task(id: app.wordpress == nil) { await inbox.refreshPendingCount(using: app) }
    }
}
