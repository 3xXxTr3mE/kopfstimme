import SwiftUI
import KopfstimmeKit

/// Kommentar-Inbox: Ausstehend / Freigegeben / Alle, Pull-to-refresh, Moderation per Wischen.
struct CommentInboxView: View {
    @Environment(AppModel.self) private var app
    @Bindable private var inbox = CommentInbox.shared
    @State private var pendingAction: CommentAction?
    @State private var actionError: String?

    private var isAvailable: Bool { app.wordpress != nil || DemoData.isActive }

    var body: some View {
        Group {
            if !isAvailable {
                ContentUnavailableView {
                    Label("WordPress nicht verbunden", systemImage: "bubble.left.and.text.bubble.right")
                        .font(.sans(.title2, weight: .bold))
                } description: {
                    Text("Verbinde deinen Blog, dann landen neue Kommentare hier – samt Antwortvorschlag in deinem Stil.")
                        .font(.sans(.callout))
                } actions: {
                    SettingsJumpButton(title: "Zu den Einstellungen")
                }
                .centeredClearOfFold()
            } else {
                list
            }
        }
        .navigationTitle("Kommentare")
        .toolbar {
            if isAvailable {
                ToolbarItem(placement: .principal) {
                    Picker("Filter", selection: $inbox.filter) {
                        ForEach(WPCommentFilter.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .task(id: inbox.filter) {
            guard isAvailable else { return }
            await inbox.reload(using: app)
        }
        .confirmationDialog(pendingAction?.title ?? "", isPresented: Binding(
            get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }
        ), titleVisibility: .visible, presenting: pendingAction) { action in
            Button(action.confirmLabel, role: .destructive) { perform(action) }
            Button("Abbrechen", role: .cancel) {}
        } message: { action in
            Text(action.message)
        }
        .alert("Hat nicht geklappt", isPresented: Binding(
            get: { actionError != nil }, set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(actionError ?? "")
        }
    }

    private var list: some View {
        List {
            ForEach(inbox.comments) { comment in
                NavigationLink {
                    CommentDetailView(comment: comment)
                } label: {
                    CommentRow(comment: comment)
                }
                .swipeActions(edge: .leading) {
                    if comment.status == .hold {
                        Button("Freigeben", systemImage: "checkmark") { approve(comment) }
                            .tint(.green)
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button("Papierkorb", systemImage: "trash", role: .destructive) {
                        pendingAction = .trash(comment)
                    }
                    Button("Spam", systemImage: "xmark.octagon") { pendingAction = .spam(comment) }
                        .tint(.orange)
                }
                .contextMenu {
                    if comment.status == .hold {
                        Button("Freigeben", systemImage: "checkmark") { approve(comment) }
                    }
                    Button("Als Spam markieren…", systemImage: "xmark.octagon") { pendingAction = .spam(comment) }
                    Button("In den Papierkorb…", systemImage: "trash", role: .destructive) {
                        pendingAction = .trash(comment)
                    }
                }
            }
            .paperRow()
            if inbox.hasMore {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .task { await inbox.loadMore(using: app) }
            }
        }
        .overlay {
            if inbox.comments.isEmpty {
                emptyState.centeredClearOfFold()
            }
        }
        .refreshable {
            await inbox.reload(using: app)
            await inbox.refreshPendingCount(using: app, force: true)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if inbox.isLoading {
            ProgressView("Lade Kommentare…")
        } else if let error = inbox.errorMessage {
            ContentUnavailableView {
                Label(inbox.lacksPermission ? "Keine Berechtigung" : "Kommentare nicht geladen",
                      systemImage: inbox.lacksPermission ? "lock" : "exclamationmark.triangle")
                    .font(.sans(.title2, weight: .bold))
            } description: {
                Text(error)
                    .font(.sans(.callout))
            } actions: {
                Button("Nochmal versuchen") { Task { await inbox.reload(using: app) } }
            }
        } else {
            ContentUnavailableView(inbox.filter == .pending ? "Alles erledigt" : "Keine Kommentare",
                                   systemImage: "bubble.left.and.bubble.right",
                                   description: Text(inbox.filter == .pending
                                                     ? "Gerade wartet kein Kommentar auf dich."
                                                     : "Hier ist noch nichts."))
        }
    }

    private func approve(_ comment: WPComment) {
        Task {
            do {
                try await inbox.setStatus(.approved, for: comment, using: app)
                Announcer.announce("Kommentar freigegeben")
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    private func perform(_ action: CommentAction) {
        Task {
            do {
                switch action {
                case .spam(let comment): try await inbox.setStatus(.spam, for: comment, using: app)
                case .trash(let comment): try await inbox.trash(comment, using: app)
                }
                Announcer.announce(action.doneMessage)
            } catch {
                actionError = WPComment.isPermissionError(error)
                    ? "Dein WordPress-Konto darf Kommentare nicht moderieren (nötig: Rolle „Redakteur“ oder „Administrator“)."
                    : error.localizedDescription
            }
        }
    }
}

/// Destruktive Moderation – immer mit Rückfrage.
enum CommentAction: Identifiable {
    case spam(WPComment)
    case trash(WPComment)

    var id: String {
        switch self {
        case .spam(let c): "spam-\(c.id)"
        case .trash(let c): "trash-\(c.id)"
        }
    }

    var title: String {
        switch self {
        case .spam: "Als Spam markieren?"
        case .trash: "In den Papierkorb?"
        }
    }

    var confirmLabel: String {
        switch self {
        case .spam: "Spam"
        case .trash: "In den Papierkorb"
        }
    }

    var message: String {
        switch self {
        case .spam(let c): "Der Kommentar von \(c.authorName) verschwindet aus dem Blog und landet im Spam-Ordner von WordPress."
        case .trash(let c): "Der Kommentar von \(c.authorName) verschwindet aus dem Blog. In WordPress kannst du ihn aus dem Papierkorb zurückholen."
        }
    }

    var doneMessage: String {
        switch self {
        case .spam: "Als Spam markiert"
        case .trash: "In den Papierkorb gelegt"
        }
    }
}

/// Eine Zeile: Name, Post, Auszug, Zeitpunkt, Status.
struct CommentRow: View {
    let comment: WPComment

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(comment.authorName)
                    .font(.sans(.headline))
                    .lineLimit(1)
                if comment.parentID != nil {
                    Image(systemName: "arrowshape.turn.up.left")
                        .font(.sans(.caption))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Antwort")
                }
                Spacer(minLength: 8)
                if let date = comment.date {
                    Text(date, format: .relative(presentation: .named))
                        .font(.sans(.caption))
                        .foregroundStyle(.secondary)
                }
            }
            if let title = comment.postTitle {
                Text("zu „\(title)“")
                    .font(.sans(.caption))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(comment.plainText)
                .font(.sans(.subheadline))
                .lineLimit(3)
            if comment.status == .hold {
                Label("Wartet auf Freigabe", systemImage: "clock")
                    .font(.sans(.caption, weight: .medium))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
