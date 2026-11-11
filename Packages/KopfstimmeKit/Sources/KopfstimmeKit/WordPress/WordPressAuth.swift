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

    /// kopfstimme://wp-auth?site_url=…&user_login=…&password=…  → Credentials; nil bei rejected/fehlerhaft
    public static func credentials(fromCallback url: URL) -> WordPressCredentials? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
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
        return WordPressCredentials(siteURL: site, username: user, appPassword: password)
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
