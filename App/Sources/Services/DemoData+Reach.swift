import Foundation
import KopfstimmeKit

#if DEBUG
extension DemoData {
    /// Beispiel-Teaser für `-demoConnected YES` – ohne Netz, damit Screenshots und Layout-Tests funktionieren.
    static func socialTeasers(title: String, url: URL?) -> SocialTeasers {
        let link = url?.absoluteString ?? SocialLimits.linkPlaceholder
        return SocialTeasers(
            mastodon: """
            Ich gehe wieder mit der Kamera spazieren. Keine Route, kein Ziel, nur ein Objektiv und die Frage, \
            was mir heute auffällt. Warum mir das gerade so guttut, steht im Blog.

            \(link)

            #Fotografie #Spazierengehen #Achtsamkeit
            """,
            bluesky: """
            Kamera umhängen, losgehen, nichts erwarten. Warum ich wieder mit der Kamera spazieren gehe:

            \(link)
            """,
            instagram: """
            Kein Plan, ein Objektiv, eine Stunde Zeit.
            Ich gehe wieder mit der Kamera spazieren – und sehe plötzlich wieder Dinge, an denen ich jeden Tag vorbeilaufe.
            Die ganze Geschichte: Link in Bio.

            #Fotografie #Spazierengehen #Streetphotography #Achtsamkeit #Kopfnotiz
            """,
            newsletter: """
            Diese Woche geht es ums Losgehen ohne Ziel. Ich habe mir angewöhnt, mit der Kamera spazieren zu gehen, \
            und erzähle, was das mit meinem Blick auf den Alltag macht.
            """
        )
    }
}
#endif
