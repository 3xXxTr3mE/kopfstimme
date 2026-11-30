import Foundation
import SwiftData
import KopfstimmeKit

/// Beispieldaten für Simulator, Screenshots und Layout-Tests – nur in Debug-Builds.
///
/// Startargumente (UserDefaults-Argumentdomäne):
/// - `-demo YES` – Speicher nur im Arbeitsspeicher mit Beispielentwürfen, Onboarding übersprungen.
/// - `-demoSection drafts|ideas|plan|style|settings` – Startbereich.
/// - `-demoOpen YES` – öffnet direkt den Beispielentwurf im Feinschliff.
/// - `-demoOpenTitle "…"` – mit `-demoOpen`: stattdessen den Entwurf mit diesem Titel bzw. Thema öffnen.
/// - `-demoInspector YES` – mit `-demoOpen`: Details (Inspector) gleich offen.
/// - `-demoPlan calendar|ideas|live` – Bereich im Plan-Tab (iPhone).
/// - `-demoCalendar month|agenda` – Ansicht des Redaktionsplans.
/// - `-demoDump YES` – „Kopf ausleeren“: öffnet einen Entwurf mit diktierten Gedanken, sortiertem Briefing und
///   zwei offenen Rückfragen; dazu ein zweiter Entwurf nur mit unsortierten Gedanken
///   (öffnen mit `-demoOpenTitle "Okay, also das mit"`).
/// - `-duoDebug YES` – zeigt den gemessenen Falz des iPhone Duo an (siehe `DuoLayout.swift`).
enum DemoData {
    #if DEBUG
    static var isActive: Bool { UserDefaults.standard.bool(forKey: "demo") }
    static var section: String? { isActive ? UserDefaults.standard.string(forKey: "demoSection") : nil }
    static var opensDraft: Bool {
        isActive && (UserDefaults.standard.bool(forKey: "demoOpen") || UserDefaults.standard.bool(forKey: "demoDump"))
    }
    static var showsInspector: Bool { opensDraft && UserDefaults.standard.bool(forKey: "demoInspector") }
    static var planSegment: String? { isActive ? UserDefaults.standard.string(forKey: "demoPlan") : nil }
    static var calendarMode: String? { isActive ? UserDefaults.standard.string(forKey: "demoCalendar") : nil }
    static var showsThoughtsDump: Bool { isActive && UserDefaults.standard.bool(forKey: "demoDump") }
    #else
    static let isActive = false
    static let section: String? = nil
    static let opensDraft = false
    static let showsInspector = false
    static let planSegment: String? = nil
    static let calendarMode: String? = nil
    static let showsThoughtsDump = false
    #endif

    /// Blog-Funktionen wie bei einem Blog mit Jetpack und „Share on Mastodon“ (nur im Demo-Modus).
    static var siteFeatures: WPSiteFeatures? {
        guard isActive else { return nil }
        return WPSiteFeatures(namespaces: ["wp/v2", "jetpack/v4"], postFields: ["meta"],
                              postMetaKeys: ["advanced_seo_description", "jetpack_seo_html_title",
                                             "_jetpack_dont_email_post_to_subs", "_share_on_mastodon"])
    }

    /// Titel (oder Thema) des Entwurfs, den `-demoOpen` öffnet.
    static var openTitle: String {
        UserDefaults.standard.string(forKey: "demoOpenTitle") ?? (showsThoughtsDump ? dumpTopic : editingTitle)
    }

    /// Thema des sortierten „Kopf ausleeren“-Beispiels (`-demoDump`).
    static let dumpTopic = "Drei Monate mit der Handmühle"

    /// Titel des Beispielentwurfs im Feinschliff.
    static let editingTitle = "Warum ich wieder mit der Kamera spazieren gehe"


    /// Der Entwurf, den `-demoOpen` öffnet – Ideen, Briefings und Gliederungen haben noch keinen Titel.
    static func isOpenTarget(_ draft: Draft) -> Bool {
        draft.title == openTitle || draft.topic == openTitle
            || (draft.topic.isEmpty && !openTitle.isEmpty && draft.thoughts.hasPrefix(openTitle))
    }

    @MainActor
    static func container() -> ModelContainer {
        let schema = Schema([Draft.self, DraftAttachment.self, StyleProfile.self])
        // swiftlint:disable:next force_try
        let container = try! ModelContainer(for: schema,
                                            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let context = container.mainContext
        let day: TimeInterval = 86_400

        let editing = Draft(phase: .editing, topic: "Fotospaziergänge")
        editing.title = editingTitle
        editing.notes = "- jeden Sonntag eine Stunde\n- nur 35 mm\n- kein Ziel"
        editing.personalMoment = "Ich habe gemerkt, wie sehr mir das langsame Sehen gefehlt hat."
        editing.markdown = """
        # \(editingTitle)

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
        // Eine fertige Gliederung, damit sich die Gliederungsansicht ohne Claude-Key prüfen lässt.
        outline.outline = Outline(
            title: "Ein Jahr Kopfnotiz – was das Schreiben mit mir gemacht hat",
            hook: "Vor einem Jahr habe ich den ersten Post veröffentlicht, ohne zu wissen, ob ihn jemand liest.",
            sections: [
                Outline.Section(heading: "Wie alles anfing", points: [
                    "Der erste Post: drei Abende für 600 Wörter",
                    "Warum ich überhaupt wieder schreiben wollte",
                ]),
                Outline.Section(heading: "Was ich gelernt habe", points: [
                    "Regelmäßig schlägt perfekt",
                    "Die besten Ideen kommen beim Spazierengehen",
                    "Kommentare sind seltener, aber dafür ehrlicher als gedacht",
                ]),
                Outline.Section(heading: "Zahlen, die mich überrascht haben", points: [
                    "Der meistgelesene Post war der, den ich fast nicht veröffentlicht hätte",
                    "Sonntagabend ist die beste Zeit zum Veröffentlichen",
                ]),
                Outline.Section(heading: "Was als Nächstes kommt", points: [
                    "Mehr Fotostrecken",
                    "Ein Newsletter – vielleicht",
                ]),
            ],
            closing: "Danke fürs Mitlesen – das zweite Jahr wird noch persönlicher."
        )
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

        let inWordPress = Draft(phase: .inWordPress, topic: "Passwortmanager")
        inWordPress.title = "Der Geheimschlüssel und ich: 1Password macht die Zwei-Faktor-Einrichtung einfacher"
        inWordPress.markdown = "Zwei-Faktor-Codes im Passwortmanager – bequem oder leichtsinnig?"
        inWordPress.wpPostID = 102
        inWordPress.updatedAt = .now.addingTimeInterval(-15 * 3_600)
        context.insert(inWordPress)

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

        if showsThoughtsDump { insertThoughtsDump(into: context) }

        try? context.save()
        return container
    }

    /// Zwei Entwürfe für „Kopf ausleeren“: einer sortiert mit offenen Rückfragen, einer nur mit Gedanken.
    @MainActor
    private static func insertThoughtsDump(into context: ModelContext) {
        let sorted = Draft(phase: .briefing, topic: dumpTopic)
        sorted.thoughts = """
        Okay, also ich will was über meine Kaffeemühle schreiben. Die Comandante C40, hab ich mir im August gekauft, \
        hat 249 Euro gekostet, was ehrlich gesagt ziemlich viel ist für eine Mühle, die man mit der Hand drehen muss. \
        Aber äh, das ist genau der Punkt irgendwie. Morgens dieses Drehen, so vierzig Sekunden, das ist wie so ein \
        kleines Ritual geworden. Vorher hatte ich die elektrische von Graef, die war laut und hat immer so gestaubt.

        Was mich genervt hat am Anfang: der Mahlgrad. Man zählt Klicks, und für Espresso ist das echt fummelig. \
        Hab dann die Red-Clix-Achse nachgekauft, gibt's hier: https://www.comandantegrinder.com/red-clix \
        Und ich glaub, das Gefühl ist eigentlich: Ich bin morgens ruhiger. Klingt kitschig, ist aber so.
        """
        sorted.notes = """
        - Comandante C40, gekauft im August, 249 Euro
        - vorher elektrische Mühle von Graef: laut, staubig
        - Mahlen dauert ca. 40 Sekunden – ist zum Morgenritual geworden
        - Mahlgrad per Klicks, für Espresso fummelig → Red-Clix-Achse nachgekauft
        """
        sorted.personalMoment = "Ich bin morgens ruhiger, seit ich von Hand mahle."
        sorted.mood = .nachdenklich
        sorted.linksText = "https://www.comandantegrinder.com/red-clix"
        sorted.thoughtsUpdatedAt = .now.addingTimeInterval(-900)
        sorted.thoughtsExtractedAt = .now.addingTimeInterval(-600)
        sorted.extraction = BriefingExtraction(
            briefing: sorted.briefing, moodDetected: true,
            questions: [
                FollowUpQuestion(text: "Was hat die Red-Clix-Achse gekostet, und hat sie das Problem wirklich gelöst?",
                                 field: .notes),
                FollowUpQuestion(text: "Gab es einen bestimmten Morgen, an dem dir das Ritual zum ersten Mal aufgefallen ist?",
                                 field: .personalMoment)
            ])
        sorted.updatedAt = .now.addingTimeInterval(-600)
        context.insert(sorted)

        let unsorted = Draft(phase: .briefing)
        unsorted.thoughts = """
        Okay, also das mit dem Balkonkraftwerk muss ich aufschreiben. Zwei Module, 800 Watt, seit Mai dran. \
        Laut App 412 Kilowattstunden bis jetzt, das sind bei unserem Tarif so um die 130 Euro. Hätte ich nicht gedacht. \
        Und der Vermieter war am Ende total entspannt, obwohl ich vorher echt Bammel hatte.
        """
        unsorted.thoughtsUpdatedAt = .now.addingTimeInterval(-120)
        unsorted.updatedAt = .now.addingTimeInterval(-120)
        context.insert(unsorted)
    }
}
