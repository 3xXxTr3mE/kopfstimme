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
    @FocusState private var keyFocused: Bool

    var body: some View {
        Group {
            if app.claude != nil, let hint = app.claudeKeyHint {
                LabeledContent("Gespeicherter Key", value: "••••\(hint)")
            }
            // Erster String = Zeilenlabel (Mac-Formular), `prompt` = Platzhalter im Feld.
            SecureField(app.claude == nil ? "API-Key" : "Neuer Key", text: $key,
                        prompt: Text(verbatim: app.claude == nil ? "sk-ant-…" : "Neuen Key eintragen"))
                .autocorrectionDisabled()
                .textContentType(.password)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .onSubmit { if !key.trimmed.isEmpty, !isChecking { Task { await save() } } }
                .focused($keyFocused)
                #if os(macOS)
                // Kein Startfokus: Das Fenster macht sonst das Passwortfeld zum ersten Responder, und das
                // Passwortmanager-Overlay verdeckt „Prüfen & speichern“.
                .task {
                    try? await Task.sleep(for: .milliseconds(60))
                    keyFocused = false
                }
                #endif
            #if os(macOS)
            // Mac: Link links, Hauptknopf rechts – wie in Systemeinstellungen.
            HStack {
                keyLink
                Spacer()
                if isChecking { ProgressView().controlSize(.small) }
                saveButton
                    .buttonStyle(.hausschriftProminent)
            }
            #else
            saveButton
            #endif
            if let errorMessage {
                StatusLabel(errorMessage)
            } else if case .connected(let text) = app.claudeState {
                StatusLabel(text, kind: .success)
            }
            #if os(iOS)
            keyLink
            #endif
        }
    }

    private var saveButton: some View {
        Button {
            Task { await save() }
        } label: {
            #if os(macOS)
            Text("Prüfen & speichern")
            #else
            HStack {
                Text("Prüfen & speichern")
                if isChecking { Spacer(); ProgressView().controlSize(.small) }
            }
            #endif
        }
        .disabled(key.trimmed.isEmpty || isChecking)
    }

    @ViewBuilder
    private var keyLink: some View {
        if let url = URL(string: "https://platform.claude.com/settings/keys") {
            Link(destination: url) {
                Label("Key holen auf platform.claude.com", systemImage: "arrow.up.right.square")
            }
            .font(.sans(.footnote))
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
    @State private var site = ""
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
                // `verbatim`: Als LocalizedStringKey würde die Adresse zum blauen Link.
                TextField("Blog-Adresse", text: $site, prompt: Text(verbatim: "https://dein-blog.de"))
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif
                #if os(macOS)
                // Erklärung links, Knopf rechts – wie in Systemeinstellungen, statt eines einsamen Knopfs.
                HStack {
                    Text("Du meldest dich im Browser an und erlaubst Kopfstimme den Zugriff.")
                        .font(.sans(.callout))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    if isWorking { ProgressView().controlSize(.small) }
                    Button("Im Browser verbinden") {
                        Task { await connectViaBrowser() }
                    }
                    .buttonStyle(.hausschriftProminent)
                    .disabled(isWorking || site.trimmed.isEmpty)
                }
                #else
                Button {
                    Task { await connectViaBrowser() }
                } label: {
                    HStack {
                        Label("Im Browser verbinden", systemImage: "person.badge.key")
                        if isWorking { Spacer(); ProgressView().controlSize(.small) }
                    }
                }
                .disabled(isWorking || site.trimmed.isEmpty)
                #endif

                DisclosureGroup("Manuell mit Anwendungspasswort", isExpanded: $showManual) {
                    TextField("Benutzername", text: $username, prompt: Text("Benutzername"))
                        .autocorrectionDisabled()
                        .textContentType(.username)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                    SecureField("Anwendungspasswort", text: $appPassword, prompt: Text(verbatim: "xxxx xxxx xxxx xxxx xxxx xxxx"))
                        .textContentType(.password)
                    #if os(macOS)
                    HStack {
                        Spacer()
                        manualConnectButton
                    }
                    #else
                    manualConnectButton
                    #endif
                }
            }
            if let errorMessage {
                StatusLabel(errorMessage)
            }
        }
    }

    private var manualConnectButton: some View {
        Button("Verbinden") {
            Task { await connectManually() }
        }
        .disabled(isWorking || username.trimmed.isEmpty || appPassword.trimmed.isEmpty)
    }

    private var connectedName: String? {
        if case .connected(let name) = app.wordpressState { return name }
        return nil
    }

    private func connectViaBrowser() async {
        // Prüft auch auf https – bei http kommt eine klare deutsche Meldung statt eines späteren Fehlers.
        let siteURL: URL
        do {
            siteURL = try WordPressAuth.validatedSiteURL(site)
        } catch {
            errorMessage = userMessage(for: error)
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
            // Prüft, dass der Rückruf vom angefragten Blog kommt; `false` = im Browser abgelehnt.
            guard try await app.connectWordPress(callback: callback, requestedSite: siteURL) else {
                throw AppError.wordpressRejected
            }
            onSuccess?()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // Abgebrochen – kein Fehler.
        } catch {
            errorMessage = userMessage(for: error)
        }
    }

    private func connectManually() async {
        // Prüft auch auf https – bei http kommt eine klare deutsche Meldung statt eines späteren Fehlers.
        let siteURL: URL
        do {
            siteURL = try WordPressAuth.validatedSiteURL(site)
        } catch {
            errorMessage = userMessage(for: error)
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
