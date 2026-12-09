import Foundation
import SwiftData
import KopfstimmeKit

/// Beispieldaten für Simulator, Screenshots und Layout-Tests – nur in Debug-Builds.
///
/// Startargumente (UserDefaults-Argumentdomäne):
/// - `-demo YES` – Speicher nur im Arbeitsspeicher mit Beispielentwürfen, Onboarding übersprungen.
/// - `-demoSection texts|calendar|comments|settings|voice|appearance` – Start in der Liste „Texte“ statt im zuletzt
///   bearbeiteten Text; `calendar`: Redaktionsplan, `comments`: Kommentar-Blatt mit Beispielkommentaren (siehe
///   `DemoComments`), `settings`: Einstellungen, `voice`: Einstellungen → Deine Stimme, `appearance`: → Darstellung.
/// - `-demoOpen YES` – öffnet direkt den Beispieltext im Feinschliff.
/// - `-demoOpenTitle "…"` – mit `-demoOpen`: stattdessen den Text mit diesem Titel bzw. Thema öffnen.
/// - `-demoReview YES` – mit `-demoOpen`: „Prüfen“ gleich offen (iPhone: Blatt, iPad/Mac: Rand, Duo: linke Seite).
/// - `-demoPublish YES` – mit `-demoOpen`: „Veröffentlichen“ gleich offen.
/// - `-demoNotes YES` – „Notizen zum Text“ in jedem Text aufgeklappt.
/// - `-demoCalendar month|agenda` – Ansicht des Redaktionsplans.
/// - `-demoDump YES` – „Kopf ausleeren“: öffnet einen Text mit diktierten Gedanken, sortierten Angaben und
///   zwei offenen Rückfragen; dazu ein zweiter Text nur mit unsortierten Gedanken
///   (öffnen mit `-demoOpenTitle "Okay, also das mit"`).
/// - `-demoConnected YES` – tut so, als wären Claude-Key und der Beispielblog „kopfnotiz.de“ verbunden: Stil-Dossier,
///   Beispiel-Posts und Kategorien kommen aus dem Speicher, Schlüsselbund und Post-Cache bleiben unberührt, beim Start
///   gibt es keine Netzaufrufe (nur für Screenshots – Aktionen wie „Senden“ schlagen fehl).
/// - `-demoPreview YES` – mit `-demoOpen`: Editor startet in der Vorschau statt im Text.
/// - `-demoAppearance light|dark` – Hell/Dunkel nur für diese App.
/// - `-demoSuggestion organize|polish` – mit `-demoOpen`: Claudes Vorschlag (Ordnen bzw. Polieren) als Bleistift im Text.
/// - `-demoQuestions YES` – mit `-demoOpen`: drei Fragen von Claude als Karten im Text bzw. am Rand.
/// - `-demoContinue YES` – mit `-demoOpen`: Weiter-Vorschlag als Karte am Textende.
/// - `-demoDictation YES` – mit `-demoOpen`: Diktat-Blatt mit Beispieltext (ohne Mikrofon), als Antwort auf eine Frage,
///   wenn zusätzlich `-demoQuestions YES` gesetzt ist.
/// - `-demoSheet history|teaser|template` – mit `-demoOpen`: Verlauf, Social-Teaser bzw. „Als Vorlage speichern“ offen.
/// - `-demoFocus YES` – Schreibmarke in der Schreibfläche (iPhone/iPad, siehe `DemoLayoutProbe`).
/// - `-demoNotesFocus YES` – mit `-demoNotes`/`-demoDump`: Schreibmarke im Gedanken-Feld der Notizen (Platzverteilung
///   zwischen Notizen und Schreibfläche bei offener Tastatur prüfen, siehe `NotesLayout`).
/// - `-demoTheme papier|weiss|stein` – Grund der Darstellung (wird nicht gespeichert).
/// - `-demoAccent braun|blau|gruen|bordeaux|pflaume|graphit` – Akzentfarbe (wird nicht gespeichert).
/// - `-duoDebug YES` – zeigt den gemessenen Falz des iPhone Duo an (siehe `DuoLayout.swift`).
enum DemoData {
    #if DEBUG
    static var isActive: Bool { UserDefaults.standard.bool(forKey: "demo") }
    static var section: String? { isActive ? UserDefaults.standard.string(forKey: "demoSection") : nil }
    static var opensDraft: Bool {
        isActive && (UserDefaults.standard.bool(forKey: "demoOpen") || UserDefaults.standard.bool(forKey: "demoDump"))
    }
    static var showsReview: Bool { opensDraft && UserDefaults.standard.bool(forKey: "demoReview") }
    static var showsPublish: Bool { opensDraft && UserDefaults.standard.bool(forKey: "demoPublish") }
    static var showsNotes: Bool { isActive && UserDefaults.standard.bool(forKey: "demoNotes") }
    static var focusesNotes: Bool { isActive && UserDefaults.standard.bool(forKey: "demoNotesFocus") }
    static var calendarMode: String? { isActive ? UserDefaults.standard.string(forKey: "demoCalendar") : nil }
    static var showsThoughtsDump: Bool { isActive && UserDefaults.standard.bool(forKey: "demoDump") }
    static var fakesConnection: Bool { isActive && UserDefaults.standard.bool(forKey: "demoConnected") }
    static var showsPreview: Bool { opensDraft && UserDefaults.standard.bool(forKey: "demoPreview") }
    /// `-demoSuggestion organize|polish`: offener Vorschlag von Claude im geöffneten Text.
    static var suggestionKind: String? { opensDraft ? UserDefaults.standard.string(forKey: "demoSuggestion") : nil }
    /// `-demoQuestions YES`: Claudes Fragen als Karten im geöffneten Text.
    static var showsQuestions: Bool { opensDraft && UserDefaults.standard.bool(forKey: "demoQuestions") }
    /// `-demoContinue YES`: Weiter-Karte am Textende.
    static var showsContinuation: Bool { opensDraft && UserDefaults.standard.bool(forKey: "demoContinue") }
    /// `-demoDictation YES`: Diktat-Blatt mit Beispieltext offen.
    static var showsDictation: Bool { opensDraft && UserDefaults.standard.bool(forKey: "demoDictation") }
    /// `-demoAppearance light|dark`: Hell/Dunkel nur für die App (Mac-Screenshots, ohne das System umzustellen).
    static var appearance: String? { isActive ? UserDefaults.standard.string(forKey: "demoAppearance") : nil }
    /// `-demoTheme papier|weiss|stein`: Grund der Darstellung (siehe `ThemeStore`).
    static var themeGround: ThemeGround? {
        isActive ? UserDefaults.standard.string(forKey: "demoTheme").flatMap(ThemeGround.init) : nil
    }
    /// `-demoAccent braun|blau|gruen|bordeaux|pflaume|graphit`: Akzentfarbe.
    static var themeAccent: ThemeAccent? {
        isActive ? UserDefaults.standard.string(forKey: "demoAccent").flatMap(ThemeAccent.init) : nil
    }
    #else
    static let isActive = false
    static let section: String? = nil
    static let opensDraft = false
    static let showsReview = false
    static let showsPublish = false
    static let showsNotes = false
    static let focusesNotes = false
    static let calendarMode: String? = nil
    static let showsThoughtsDump = false
    static let fakesConnection = false
    static let showsPreview = false
    static let showsDictation = false
    static let themeGround: ThemeGround? = nil
    static let themeAccent: ThemeAccent? = nil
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
        // Ohne `cloudKitDatabase: .none` spiegelt SwiftData auch den In-Memory-Speicher in die private iCloud-
        // Datenbank (Standard `.automatic`) – Beispielentwürfe landeten dann in den echten Entwürfen.
        // swiftlint:disable:next force_try
        let container = try! ModelContainer(for: schema,
                                            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true,
                                                                               cloudKitDatabase: .none)])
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

        Inzwischen ist der Sonntagsspaziergang ein fester Termin. Kein Handy in der Hand, keine Kopfhörer, nur die Kamera und ein grober Weg durchs Viertel. Ich gehe meistens dieselben Straßen, und trotzdem sieht es jedes Mal anders aus: Mal liegt Nebel über dem Kanal, mal steht die Sonne so tief, dass jede Hauswand leuchtet.

        Was sich verändert hat, merke ich vor allem unter der Woche. Ich bleibe öfter stehen, auch ohne Kamera. Ich sehe, wie das Licht morgens durch die Küche wandert, und freue mich über Dinge, die ich früher gar nicht bemerkt hätte. Das klingt größer, als es ist – aber es fühlt sich gut an.

        Und noch etwas: Ich vergleiche weniger. Früher habe ich nach jedem Ausflug sofort durch fremde Fotos gescrollt und mich gefragt, warum meine nicht so aussehen. Heute ist mir das ziemlich egal. Meine Bilder müssen niemandem gefallen, sie sollen mich nur an diese eine Stunde erinnern.

        ## Und die Bilder?

        Die meisten Fotos lösche ich am Abend wieder. Zwei, drei bleiben – und die erzählen mir mehr über meine Woche als jedes Tagebuch. Wenn du das selbst ausprobieren willst: Nimm eine Festbrennweite, lass das Ziel weg und gib dir eine Stunde. Mehr braucht es nicht.
        """
        editing.excerpt = "Warum eine Stunde mit der Kamera ohne Ziel mehr bringt als jedes geplante Shooting."
        editing.metaDescription = "Eine Stunde, eine Festbrennweite, kein Ziel: Warum mir der Sonntagsspaziergang mit der Kamera wieder das langsame Sehen beibringt."
        editing.seoTitle = "Fotospaziergang ohne Ziel: Warum ich wieder losgehe"
        editing.slug = "fotospaziergang-ohne-ziel"
        editing.category = "Fotografie"
        editing.lengthRaw = TargetLength.kurz.rawValue
        editing.mood = .nachdenklich
        editing.plannedDate = PlanCalendar.anchor(for: .now)
        editing.createdAt = .now.addingTimeInterval(-3 * day)
        editing.tagsText = "Fotografie, Achtsamkeit, Sonntag"
        DraftHistoryStore.shared.seedDemo(for: editing.id, current: editing.markdown)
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
        outline.plannedDate = Calendar.current.date(byAdding: .day, value: 14, to: .now).map(PlanCalendar.anchor(for:))
        context.insert(outline)

        let briefing = Draft(phase: .briefing, topic: "Herbst an der Stör")
        briefing.notes = "- Nebel am Morgen\n- Kraniche"
        briefing.updatedAt = .now.addingTimeInterval(-2 * day)
        briefing.plannedDate = Calendar.current.date(byAdding: .day, value: 3, to: .now).map(PlanCalendar.anchor(for:))
        context.insert(briefing)

        for (topic, offset) in [("Lieblingsobjektiv im Test", 1.0), ("Bücher, die mich 2026 geprägt haben", 2.0),
                                ("Warum ich wieder Briefe schreibe", 4.0)] {
            let idea = Draft(phase: .idea, topic: topic)
            idea.updatedAt = .now.addingTimeInterval(-offset * day)
            idea.createdAt = idea.updatedAt
            if offset == 2 { idea.plannedDate = Calendar.current.date(byAdding: .day, value: 10, to: .now).map(PlanCalendar.anchor(for:)) }
            context.insert(idea)
        }

        // Eingesprochen per Schnellerfassung: Notiz direkt im Text.
        let spoken = Draft.text(fromTranscript: "Mir ist heute aufgefallen, dass ich seit Wochen keine Musik mehr beim Arbeiten höre. Vielleicht ein Post über Stille?")
        spoken.updatedAt = .now.addingTimeInterval(-1_800)
        spoken.createdAt = spoken.updatedAt
        context.insert(spoken)

        // „In Arbeit“: schon ein paar Absätze, aber noch ohne Titel.
        let working = Draft(phase: .editing)
        working.markdown = """
        Seit zwei Monaten fahre ich jeden Morgen mit dem Rad zur Arbeit, auch bei Regen. Am Anfang war das reine Sturheit, \
        inzwischen ist es der beste Teil des Tages. Zwanzig Minuten, in denen niemand etwas von mir will.

        Was ich nicht erwartet hätte: Ich komme wacher an als mit dem Auto, und abends ist der Kopf schneller leer. \
        Die Strecke am Kanal entlang kenne ich jetzt in jeder Jahreszeit, und ich freue mich auf den Moment, wenn \
        hinter der Brücke die Sonne über das Wasser kommt.

        Was noch fehlt: die Sache mit dem Regenzeug, und warum ich mir am Ende doch Schutzbleche gekauft habe.
        """
        working.updatedAt = .now.addingTimeInterval(-5 * 3_600)
        working.createdAt = .now.addingTimeInterval(-4 * day)
        context.insert(working)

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
            .flatMap { Calendar.current.date(bySettingHour: 7, minute: 30, second: 0, of: $0) }
        scheduled.wpPostID = 101
        context.insert(scheduled)

        let published = Draft(phase: .published, topic: "Sommer in Dänemark")
        published.title = "Zwei Wochen Dänemark mit einer Kamera"
        published.markdown = "Dünen, Wind und viel zu viele Fotos von Leuchttürmen."
        published.wpPostID = 99
        published.updatedAt = .now.addingTimeInterval(-10 * day)
        context.insert(published)

        if showsThoughtsDump { insertThoughtsDump(into: context) }
        #if DEBUG
        if fakesConnection {
            let profile = StyleProfile()
            profile.dossier = connectedDossier
            profile.postCount = connectedCorpus.count
            profile.corpusUpdatedAt = .now.addingTimeInterval(-2 * 3_600)
            profile.blogHost = connectedSiteURL.host() ?? ""
            context.insert(profile)
        }
        #endif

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

// MARK: - Vorgetäuschte Verbindung (`-demoConnected YES`)

#if DEBUG
extension DemoData {
    /// Adresse des Beispielblogs, so wie sie in der App erscheint.
    static let connectedSiteURL = URL(string: "https://kopfnotiz.de")!

    /// Zugang, den der Demo-Client wirklich benutzt: `.invalid` löst nie auf (RFC 2606) – versehentliche
    /// Aufrufe scheitern also lokal, statt beim echten Blog zu landen.
    static let unreachableCredentials = WordPressCredentials(
        siteURL: URL(string: "https://demo.invalid")!, username: "demo", appPassword: "demo")

    static let connectedAuthor = AuthorProfile(authorName: "Patrick", blogName: "Kopfnotiz",
                                               blogDescription: "Gedanken, Fotos und Alltagskram")

    static let connectedCategories: [WPTerm] = [
        WPTerm(id: 2, name: "Alltag", slug: "alltag"),
        WPTerm(id: 3, name: "Bücher", slug: "buecher"),
        WPTerm(id: 4, name: "Fotografie", slug: "fotografie"),
        WPTerm(id: 5, name: "Technik", slug: "technik"),
    ]

    /// Beispiel-Posts: Stil-Korpus, „Passt dazu“ und „Live“-Einträge im Redaktionsplan.
    static var connectedCorpus: [WPPost] {
        let day: TimeInterval = 86_400
        let posts: [(Int, String, String, Double, Int)] = [
            (99, "Zwei Wochen Dänemark mit einer Kamera", "Dünen, Wind und viel zu viele Fotos von Leuchttürmen. Was ich aus zwei Wochen mit nur einem Objektiv mitgenommen habe.", 10, 4),
            (98, "Mein Morgen ohne Handy", "Vier Wochen lang lag das Handy bis zum ersten Kaffee in der Schublade. Ein ehrlicher Zwischenstand.", 3, 2),
            (97, "Analog fotografieren für Ungeduldige", "36 Bilder, keine Vorschau, zwei Wochen Warten aufs Labor – und warum genau das so gut tut.", 6, 4),
            (96, "Drei Bücher, die ich zweimal gelesen habe", "Manche Bücher wirken beim zweiten Mal ganz anders. Diese drei haben mich gleich doppelt erwischt.", 13, 3),
            (95, "Warum mein Schreibtisch jetzt am Fenster steht", "Ein Umzug um drei Meter, der meinen Arbeitstag spürbar verändert hat.", 17, 2),
            (94, "Notizen auf Papier, Ordnung im Kopf", "Ich habe drei Notiz-Apps ausprobiert und bin beim Notizbuch gelandet. Warum Papier für mich gewinnt.", 20, 5),
            (93, "Herbstlicht im Hafen", "Eine kleine Fotostrecke vom frühen Morgen, als der Nebel noch über dem Wasser lag.", 24, 4),
            (92, "Was ich vom Bloggen nach einem Jahr gelernt habe", "Regelmäßig schlägt perfekt, und die besten Ideen kommen beim Spazierengehen.", 31, 2),
            (91, "Kaffee, langsam", "Warum ich morgens wieder Filterkaffee mache und dabei fünf Minuten nichts anderes tue.", 38, 2),
            (90, "Ein Wochenende ohne Plan", "Kein Programm, keine Liste – nur zwei Tage, die einfach passieren durften.", 45, 2),
            (89, "Die Kamera, die ich immer dabeihabe", "Klein, leise, ein Objektiv. Warum die beste Kamera die ist, die in die Jackentasche passt.", 52, 4),
            (88, "Bahnfahren als Schreibzeit", "Zwei Stunden ohne WLAN zwischen Hamburg und Kiel – mein produktivster Schreibort.", 59, 2),
        ]
        return posts.map { id, title, text, age, category in
            WPPost(id: id, title: title, contentRaw: "<!-- wp:paragraph --><p>\(text)</p><!-- /wp:paragraph -->",
                   excerpt: text, date: .now.addingTimeInterval(-age * day), status: .publish,
                   link: connectedSiteURL.appending(path: "\(id)"), categories: [category])
        }
    }

    /// Ein gelerntes Stil-Dossier wie nach „Stil lernen“.
    static var connectedDossier: StyleDossier {
        StyleDossier(
            markdown: """
            ## Ton
            Persönlich und ruhig, wie ein Gespräch beim Kaffee. Du-Form gegenüber den Lesern, Ich-Perspektive im Text. \
            Lieber leise Begeisterung als Superlative.

            ## Satzbau
            Kurze bis mittellange Sätze, gern ein Gedankenstrich für die Pointe. Ab und zu ein Ein-Wort-Satz. \
            Absätze mit höchstens vier Sätzen.

            ## Einstieg
            Fast immer eine konkrete Szene: ein Ort, ein Wochentag, ein kleines Detail. Nie mit einer Definition anfangen.

            ## Aufbau
            Drei bis vier Zwischenüberschriften, kurz und bildhaft. Am Ende ein Gedanke statt einer Zusammenfassung, \
            manchmal eine Einladung zum Selbst-Ausprobieren.

            ## Wortwahl
            Alltagssprache, keine Anglizismen, wo es ein gutes deutsches Wort gibt. Zahlen konkret („vierzig Sekunden“ \
            statt „kurz“). Keine Ausrufezeichen im Fließtext.
            """,
            learnings: [
                "Keine rhetorischen Fragen als Zwischenüberschrift.",
                "„Spazieren“ statt „Walk“ – auch bei Fotothemen deutsch bleiben.",
                "Den Schluss nicht mit „Fazit“ überschreiben.",
            ],
            examplePostIDs: [97, 93],
            version: 3,
            updatedAt: .now.addingTimeInterval(-2 * 86_400))
    }
}
#endif
