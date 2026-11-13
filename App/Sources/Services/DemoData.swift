import Foundation
import SwiftData
import KopfstimmeKit

/// Beispieldaten für Simulator, Screenshots und Layout-Tests – nur in Debug-Builds.
///
/// Startargumente (UserDefaults-Argumentdomäne):
/// - `-demo YES` – Speicher nur im Arbeitsspeicher mit Beispielentwürfen, Onboarding übersprungen.
/// - `-demoSection drafts|ideas|plan|style|settings` – Startbereich.
/// - `-demoOpen YES` – öffnet direkt den Beispielentwurf im Feinschliff.
/// - `-demoInspector YES` – mit `-demoOpen`: Details (Inspector) gleich offen.
/// - `-demoPlan calendar|ideas|live` – Bereich im Plan-Tab (iPhone).
/// - `-demoCalendar month|agenda` – Ansicht des Redaktionsplans.
/// - `-duoDebug YES` – zeigt den gemessenen Falz des iPhone Duo an (siehe `DuoLayout.swift`).
enum DemoData {
    #if DEBUG
    static var isActive: Bool { UserDefaults.standard.bool(forKey: "demo") }
    static var section: String? { isActive ? UserDefaults.standard.string(forKey: "demoSection") : nil }
    static var opensDraft: Bool { isActive && UserDefaults.standard.bool(forKey: "demoOpen") }
    static var showsInspector: Bool { opensDraft && UserDefaults.standard.bool(forKey: "demoInspector") }
    static var planSegment: String? { isActive ? UserDefaults.standard.string(forKey: "demoPlan") : nil }
    static var calendarMode: String? { isActive ? UserDefaults.standard.string(forKey: "demoCalendar") : nil }
    #else
    static let isActive = false
    static let section: String? = nil
    static let opensDraft = false
    static let showsInspector = false
    static let planSegment: String? = nil
    static let calendarMode: String? = nil
    #endif

    /// Blog-Funktionen wie bei einem Blog mit Jetpack und „Share on Mastodon“ (nur im Demo-Modus).
    static var siteFeatures: WPSiteFeatures? {
        guard isActive else { return nil }
        return WPSiteFeatures(namespaces: ["wp/v2", "jetpack/v4"], postFields: ["meta"],
                              postMetaKeys: ["advanced_seo_description", "jetpack_seo_html_title",
                                             "_jetpack_dont_email_post_to_subs", "_share_on_mastodon"])
    }

    /// Titel des Entwurfs, den `-demoOpen` öffnet.
    static let openTitle = "Warum ich wieder mit der Kamera spazieren gehe"

    @MainActor
    static func container() -> ModelContainer {
        let schema = Schema([Draft.self, DraftAttachment.self, StyleProfile.self])
        // swiftlint:disable:next force_try
        let container = try! ModelContainer(for: schema,
                                            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let context = container.mainContext
        let day: TimeInterval = 86_400

        let editing = Draft(phase: .editing, topic: "Fotospaziergänge")
        editing.title = openTitle
        editing.notes = "- jeden Sonntag eine Stunde\n- nur 35 mm\n- kein Ziel"
        editing.personalMoment = "Ich habe gemerkt, wie sehr mir das langsame Sehen gefehlt hat."
        editing.markdown = """
        # \(openTitle)

        Es fing mit einem verregneten Sonntag an. Keine Pläne, kein Termin, nur eine Kamera mit einer einzigen Festbrennweite und die Frage, ob ich überhaupt noch hinschauen kann, ohne gleich an das fertige Bild zu denken.

        ## Langsamer sehen

        Mit 35 mm kann ich nicht zoomen, also muss ich gehen. Näher ran, einen Schritt zur Seite, in die Knie. Plötzlich sehe ich Dinge, an denen ich jahrelang vorbeigelaufen bin: die Spiegelung im Schaufenster, den Schatten des Laternenpfahls auf dem nassen Kopfsteinpflaster.

        ## Kein Ziel ist auch ein Ziel

        Früher bin ich losgezogen, um *das eine* Foto zu machen. Heute gehe ich los, um eine Stunde lang aufmerksam zu sein. Manchmal kommt dabei kein einziges gutes Bild heraus – und trotzdem komme ich zufriedener nach Hause.

        ## Was bleibt

        Vielleicht ist das der eigentliche Grund: Die Kamera ist nur der Vorwand. Was ich wirklich suche, ist diese Stunde, in der nichts anderes zählt als das, was gerade vor mir liegt.
        """
        editing.excerpt = "Warum eine Stunde mit der Kamera ohne Ziel mehr bringt als jedes geplante Shooting."
        editing.tagsText = "Fotografie, Achtsamkeit, Sonntag"
        editing.updatedAt = .now
        context.insert(editing)

        let outline = Draft(phase: .outline, topic: "Ein Jahr Kopfnotiz")
        outline.notes = "- Rückblick\n- was ich gelernt habe\n- was als Nächstes kommt"
        outline.updatedAt = .now.addingTimeInterval(-3_600)
        context.insert(outline)

        let briefing = Draft(phase: .briefing, topic: "Herbst an der Stör")
        briefing.notes = "- Nebel am Morgen\n- Kraniche"
        briefing.updatedAt = .now.addingTimeInterval(-2 * day)
        briefing.plannedDate = Calendar.current.date(byAdding: .day, value: 3, to: .now)
        context.insert(briefing)

        for (topic, offset) in [("Lieblingsobjektiv im Test", 1.0), ("Bücher, die mich 2026 geprägt haben", 2.0),
                                ("Warum ich wieder Briefe schreibe", 4.0)] {
            let idea = Draft(phase: .idea, topic: topic)
            idea.updatedAt = .now.addingTimeInterval(-offset * day)
            context.insert(idea)
        }

        let scheduled = Draft(phase: .scheduled, topic: "Mein Arbeitsplatz")
        scheduled.title = "So sieht mein Arbeitsplatz wirklich aus"
        scheduled.markdown = "Ein ehrlicher Blick auf Schreibtisch, Kabelsalat und Kaffeetassen."
        scheduled.scheduledAt = Calendar.current.date(byAdding: .day, value: 6, to: .now)
        scheduled.wpPostID = 101
        context.insert(scheduled)

        let published = Draft(phase: .published, topic: "Sommer in Dänemark")
        published.title = "Zwei Wochen Dänemark mit einer Kamera"
        published.markdown = "Dünen, Wind und viel zu viele Fotos von Leuchttürmen."
        published.wpPostID = 99
        published.updatedAt = .now.addingTimeInterval(-10 * day)
        context.insert(published)

        try? context.save()
        return container
    }
}
