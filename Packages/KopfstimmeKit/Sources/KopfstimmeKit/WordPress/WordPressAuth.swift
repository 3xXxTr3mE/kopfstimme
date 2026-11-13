import Foundation

public enum WordPressAuth {
    /// Host des Callback-URLs: kopfstimme://wp-auth
    public static let callbackHost = "wp-auth"

    /// /wp-admin/authorize-application.php?app_name=Kopfstimme&app_id=<uuid>&success_url=kopfstimme://wp-auth
    public static func authorizationURL(site: URL, appName: String = "Kopfstimme", appID: UUID,
                                        callbackScheme: String = "kopfstimme") -> URL {
        let base = siteBase(site) + "/wp-admin/authorize-application.php"
        let items: [(String, String)] = [
            ("app_name", appName),
            ("app_id", appID.uuidString.lowercased()),
            ("success_url", "\(callbackScheme)://\(callbackHost)"),
        ]
        let query = items.map { "\($0.0)=\(percentEncode($0.1))" }.joined(separator: "&")
        return URL(string: base + "?" + query) ?? site
    }

    /// kopfstimme://wp-auth?site_url=…&user_login=…&password=…  → Credentials; nil bei rejected/fehlerhaft,
    /// falschem Callback-Host oder http-Adresse. Wenn möglich `credentials(fromCallback:requestedSite:)` nutzen.
    public static func credentials(fromCallback url: URL) -> WordPressCredentials? {
        guard url.host()?.lowercased() == callbackHost,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let items = components.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first(where: { $0.name == name })?.value
        }
        if value("success") == "false" { return nil }
        guard let siteString = value("site_url"),
              let site = normalizeSiteURL(siteString),
              let user = value("user_login")?.trimmingCharacters(in: .whitespacesAndNewlines), !user.isEmpty,
              let password = value("password")?.replacingOccurrences(of: "+", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines), !password.isEmpty
        else { return nil }
        guard site.scheme == "https" else { return nil }
        return WordPressCredentials(siteURL: site, username: user, appPassword: password)
    }

    /// Wie `credentials(fromCallback:)`, prüft aber zusätzlich, dass die Freigabe vom angefragten Blog kommt
    /// (Host gleich, `www.` egal) und nur https im Spiel ist. Wirft deutsche Fehlermeldungen.
    /// - Returns: nil, wenn die Freigabe im Browser abgelehnt wurde.
    public static func credentials(fromCallback url: URL, requestedSite: URL) throws -> WordPressCredentials? {
        guard url.host()?.lowercased() == callbackHost else {
            throw KopfstimmeError.invalidURL(url.absoluteString)
        }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if items.first(where: { $0.name == "success" })?.value == "false" { return nil }
        if let siteString = items.first(where: { $0.name == "site_url" })?.value,
           let site = normalizeSiteURL(siteString) {
            if site.scheme != "https" { throw KopfstimmeError.insecureSite(site.host() ?? siteString) }
            guard sameSite(site, requestedSite) else {
                throw KopfstimmeError.siteMismatch(expected: requestedSite.host() ?? requestedSite.absoluteString,
                                                   actual: site.host() ?? siteString)
            }
        }
        guard let credentials = credentials(fromCallback: url) else {
            throw KopfstimmeError.decoding("Die WordPress-Freigabe war unvollständig.")
        }
        return credentials
    }

    /// Wie `normalizeSiteURL`, lehnt aber http mit klarer Meldung ab.
    public static func validatedSiteURL(_ input: String) throws -> URL {
        guard let url = normalizeSiteURL(input) else { throw KopfstimmeError.invalidURL(input) }
        try requireHTTPS(url)
        return url
    }

    /// Wirft `.insecureSite`, wenn die Adresse nicht https ist.
    public static func requireHTTPS(_ url: URL) throws {
        guard url.scheme?.lowercased() == "https" else {
            throw KopfstimmeError.insecureSite(url.host() ?? url.absoluteString)
        }
    }

    /// Gleicher Host (ohne Groß/Klein und ohne führendes `www.`).
    public static func sameSite(_ lhs: URL, _ rhs: URL) -> Bool {
        func bare(_ url: URL) -> String {
            var host = (url.host() ?? "").lowercased()
            if host.hasPrefix("www.") { host.removeFirst(4) }
            return host
        }
        let a = bare(lhs)
        return !a.isEmpty && a == bare(rhs)
    }

    /// Normalisiert Eingaben wie "kopfnotiz.de" → https://kopfnotiz.de
    public static func normalizeSiteURL(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: { $0.isWhitespace }) else { return nil }
        if !text.contains("://") {
            text = "https://" + text
        }
        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              host.contains(".") || host.lowercased() == "localhost"
        else { return nil }
        components.scheme = scheme
        components.host = host.lowercased()
        components.query = nil
        components.fragment = nil
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        components.path = path
        return components.url
    }

    // MARK: - Intern

    static func siteBase(_ site: URL) -> String {
        var text = site.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    static func percentEncode(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
