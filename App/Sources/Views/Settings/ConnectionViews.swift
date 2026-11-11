import SwiftUI
import AuthenticationServices
import KopfstimmeKit

/// Claude-API-Key eingeben, prüfen und im Schlüsselbund ablegen. Für Formular-Abschnitte gedacht.
struct ClaudeKeyFields: View {
    @Environment(AppModel.self) private var app
    @State private var key = ""
    @State private var isChecking = false
    @State private var errorMessage: String?
    var onSuccess: (() -> Void)?

    var body: some View {
        Group {
            if app.claude != nil, let hint = app.claudeKeyHint {
                LabeledContent("Gespeicherter Key", value: "••••\(hint)")
            }
            SecureField(app.claude == nil ? "sk-ant-…" : "Neuen Key eintragen", text: $key)
                .autocorrectionDisabled()
                .textContentType(.password)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
            Button {
                Task { await save() }
            } label: {
                HStack {
                    Text("Prüfen & speichern")
                    if isChecking { Spacer(); ProgressView().controlSize(.small) }
                }
            }
            .disabled(key.trimmed.isEmpty || isChecking)
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else if case .connected(let text) = app.claudeState {
                Label(text, systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(.green)
            }
            if let url = URL(string: "https://platform.claude.com/settings/keys") {
                Link(destination: url) {
                    Label("Key holen auf platform.claude.com", systemImage: "arrow.up.right.square")
                }
                .font(.footnote)
            }
        }
    }

    private func save() async {
        isChecking = true
        errorMessage = nil
        defer { isChecking = false }
        do {
            try await app.saveClaudeKey(key)
            key = ""
            onSuccess?()
        } catch {
            errorMessage = userMessage(for: error)
        }
    }
}

/// WordPress verbinden: bequem per Browser-Freigabe (Anwendungspasswort) oder manuell.
struct WordPressConnectFields: View {
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var site = "kopfnotiz.de"
    @State private var showManual = false
    @State private var username = ""
    @State private var appPassword = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    var onSuccess: (() -> Void)?

    var body: some View {
        Group {
            if let credentials = app.wordpressCredentials {
                LabeledContent("Blog", value: credentials.siteURL.host() ?? credentials.siteURL.absoluteString)
                LabeledContent("Benutzer", value: connectedName ?? credentials.username)
                Button("Verbindung trennen", role: .destructive) {
                    app.disconnectWordPress()
                }
            } else {
                TextField("Blog-Adresse", text: $site)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif
                Button {
                    Task { await connectViaBrowser() }
                } label: {
                    HStack {
                        Label("Im Browser verbinden", systemImage: "person.badge.key")
                        if isWorking { Spacer(); ProgressView().controlSize(.small) }
                    }
                }
                .disabled(isWorking || site.trimmed.isEmpty)

                DisclosureGroup("Manuell mit Anwendungspasswort", isExpanded: $showManual) {
                    TextField("Benutzername", text: $username)
                        .autocorrectionDisabled()
                        .textContentType(.username)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                    SecureField("Anwendungspasswort", text: $appPassword)
                        .textContentType(.password)
                    Button("Verbinden") {
                        Task { await connectManually() }
                    }
                    .disabled(isWorking || username.trimmed.isEmpty || appPassword.trimmed.isEmpty)
                }
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var connectedName: String? {
        if case .connected(let name) = app.wordpressState { return name }
        return nil
    }

    private func connectViaBrowser() async {
        guard let siteURL = WordPressAuth.normalizeSiteURL(site) else {
            errorMessage = AppError.invalidSite.errorDescription
            return
        }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        let authURL = WordPressAuth.authorizationURL(site: siteURL, appID: SettingsKey.wordpressAppUUID)
        do {
            let callback = try await webAuthenticationSession.authenticate(
                using: authURL,
                callback: .customScheme("kopfstimme"),
                preferredBrowserSession: nil,
                additionalHeaderFields: [:]
            )
            guard let credentials = WordPressAuth.credentials(fromCallback: callback) else {
                throw AppError.wordpressRejected
            }
            try await app.connectWordPress(credentials)
            onSuccess?()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // Abgebrochen – kein Fehler.
        } catch {
            errorMessage = userMessage(for: error)
        }
    }

    private func connectManually() async {
        guard let siteURL = WordPressAuth.normalizeSiteURL(site) else {
            errorMessage = AppError.invalidSite.errorDescription
            return
        }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        let credentials = WordPressCredentials(siteURL: siteURL, username: username.trimmed,
                                               appPassword: appPassword.trimmed)
        do {
            try await app.connectWordPress(credentials)
            appPassword = ""
            onSuccess?()
        } catch {
            errorMessage = userMessage(for: error)
        }
    }
}
