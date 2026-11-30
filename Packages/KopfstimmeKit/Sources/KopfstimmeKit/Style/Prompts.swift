import Foundation

/// Ein Beispielbeitrag in Prompt-Form (entkoppelt von `WPPost`).
struct ExampleText: Sendable, Equatable {
    var title: String
    var text: String
}

/// Alle Prompt-Texte der Stil-Engine – an einer Stelle, damit sie gemeinsam gepflegt werden können.
///
/// Aufbau der System-Prompts (wichtig fürs Prompt-Caching, Präfix muss identisch bleiben):
///   [0] `persona` + Dossier          → Cache 1h  (gleich für alle Aufgaben eines Modells)
///   [1] Beispielbeiträge (optional)  → Cache 1h  (gleich für Gliederung und Entwurf)
///   [2] Aufgabe                      → ohne Cache
enum Prompts {

    // MARK: - Bausteine

    /// Für wen gearbeitet wird (ohne Dossier-Hinweis, z. B. für Metadaten).
    static func about(_ a: AuthorProfile) -> String {
        let p = a.person
        var text = "# Für wen du arbeitest\n"
        if a.hasName {
            text += "\(a.trimmedName) schreibt \(a.blogPhrase)."
            if a.firstName != a.trimmedName {
                text += " Im Folgenden kurz „\(a.firstName)“."
            }
        } else {
            text += "Du arbeitest für \(p.acc) \(a.blogPhraseGenitive). Den Namen kennst du nicht – erfinde keinen."
        }
        if let description = a.trimmedDescription {
            text += " Untertitel des Blogs: „\(description)“."
        }
        text += """

        Geschrieben wird aus persönlicher Perspektive in der Ich-Form. Wie genau (Ton, Ansprache, Aufbau, Typografie) \
        beschreibt das Stil-Dossier. Über die Person weißt du nur, was in Dossier, Briefing und Material steht – \
        erfinde keine Biografie, keine Hobbys und keine Lebensumstände.
        """
        return text
    }

    /// Persona + Hinweis aufs Dossier. Bewusst stabil halten – Änderungen invalidieren den Cache.
    static func persona(_ a: AuthorProfile) -> String {
        about(a) + "\n\n" + """
        Das folgende Stil-Dossier wurde aus echten Beiträgen von \(a.person.dat) abgeleitet und geprüft. \
        Es ist die verbindliche Referenz für Ton, Aufbau und Typografie. Die Lernnotizen am Ende stammen aus \
        eigenen Korrekturen und haben Vorrang vor allem anderen.
        """
    }

    /// Typische KI-Floskeln, die in den Texten nie vorkommen dürfen.
    static let forbiddenPhrases: [String] = [
        "In der heutigen schnelllebigen Welt",
        "In einer Welt, in der …",
        "Tauchen wir ein",
        "Lass uns eintauchen",
        "Es ist kein Geheimnis, dass",
        "Gamechanger / Game-Changer",
        "ein absolutes Must-have",
        "Zusammenfassend lässt sich sagen",
        "Alles in allem",
        "Im Großen und Ganzen",
        "Last but not least",
        "Ohne Frage",
        "Es bleibt spannend",
        "nahtlos / nahtlose Integration",
        "revolutionär",
        "Das Beste aus beiden Welten",
        "Hier kommt … ins Spiel",
        "Es lohnt sich, einen genaueren Blick darauf zu werfen",
        "spielt eine entscheidende Rolle",
        "Willkommen in der Zukunft",
        "eine wahre Fundgrube",
        "auf dieser Reise / Reise durch …",
        "Fazit: Ein Gamechanger",
        "Egal ob Anfänger oder Profi",
        "bietet eine Vielzahl von",
        "ein echter Hingucker",
        "hebt sich von der Masse ab",
        "Ich hoffe, dieser Beitrag hat dir geholfen",
        "In diesem Beitrag zeige ich dir …"
    ]

    static let factRules = """
    ## Fakten – die wichtigste Regel
    - Alles Faktische (Produktnamen, Modellbezeichnungen, Zahlen, Preise, Daten, Specs, Versionen, Zitate, \
    Namen von Personen und Orten) muss aus dem Briefing, der Gliederung, den Material-Notizen oder den Anhängen stammen. \
    Erfinde nichts, schätze nichts, ergänze nichts aus dem Gedächtnis, nimm nichts „üblicherweise“ an.
    - Persönliches: Gefühle und Haltung zu dem, was im Briefing steht, darfst du ausformulieren. \
    Erfinde aber keine konkreten Erlebnisse, Szenen, Gespräche, Personen, Orte oder Zeitpunkte.
    - Fehlt eine Information, die der Text bräuchte: elegant drumherum schreiben oder eine Markierung \
    [TODO: was fehlt] setzen. Lieber ein [TODO] zu viel als eine erfundene Zahl.
    """

    static func styleRules(_ a: AuthorProfile) -> String {
        """
        ## Klingt nach \(a.person.dat), nicht nach KI
        - Verbotene Floskeln (auch sinngemäß, auch abgewandelt): \(forbiddenPhrases.map { "„\($0)“" }.joined(separator: ", ")).
        - Keine Kontrast-Schablone „Das ist nicht nur X – das ist Y“, keine Dreier-Aufzählungen aus Gewohnheit, \
        keine Sätze, die nur ankündigen, was gleich kommt.
        - Gedankenstriche sparsam: höchstens einer pro Absatz, nie zwei in einem Satz, keine englischen Geviertstriche (—). \
        Sonst gilt die Typografie aus dem Dossier.
        - Fließtext ist Standard. Höchstens eine Aufzählungsliste im ganzen Beitrag, und nur wenn der Inhalt wirklich \
        listenartig ist (Schritte, Specs, Lieferumfang).
        - Kein Einstieg mit rhetorischer Frage („Kennst du das?“) und keine Emojis oder Fettungs-Orgien, \
        sofern das Dossier das nicht ausdrücklich als Gewohnheit beschreibt.
        - Satzlängen variieren wie im Dossier beschrieben; kurze Sätze für Pointen. Konkrete Details statt Adjektive.
        """
    }

    /// Erster System-Block: Persona + Dossier.
    static func dossierBlock(_ dossier: StyleDossier, author: AuthorProfile) -> String {
        persona(author) + "\n\n" + dossier.promptText
    }

    static func examplesBlock(_ examples: [ExampleText], author: AuthorProfile) -> String {
        var text = """
        # Beispielbeiträge von \(author.person.dat)
        Echte Beiträge als Referenz für Ton, Rhythmus und Aufbau. Nicht kopieren und nicht inhaltlich zitieren – \
        nur den Stil treffen. Fakten aus diesen Beiträgen gehören nicht in den neuen Text.
        """
        for (i, example) in examples.enumerated() {
            text += "\n\n<beispiel nr=\"\(i + 1)\">\nTitel: \(example.title)\n\n\(example.text)\n</beispiel>"
        }
        return text
    }

    /// System-Blöcke in cache-freundlicher Reihenfolge (siehe Typ-Doku).
    static func systemBlocks(dossier: StyleDossier, examples: [ExampleText], task: String,
                             author: AuthorProfile = AuthorProfile()) -> [ContentBlock] {
        var blocks: [ContentBlock] = [.text(dossierBlock(dossier, author: author), cache: .ephemeral1h)]
        if !examples.isEmpty {
            blocks.append(.text(examplesBlock(examples, author: author), cache: .ephemeral1h))
        }
        blocks.append(.text(task))
        return blocks
    }

    // MARK: - Nutzer-Inhalte

    static func briefingText(_ b: Briefing, author: AuthorProfile = AuthorProfile()) -> String {
        func orNone(_ s: String) -> String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? "(keine Angabe)" : t
        }
        var text = """
        ## Briefing
        **Thema:** \(orNone(b.topic))
        **Stimmung:** \(b.mood.label) – \(b.mood.promptHint)
        **Ziellänge:** ca. \(b.length.approxWords) Wörter (\(b.length.label))
        """
        if let category = b.category?.trimmingCharacters(in: .whitespacesAndNewlines), !category.isEmpty {
            text += "\n**Kategorie:** \(category)"
        }
        text += """

        **Persönlicher Moment – was hat das mit \(author.person.dat) gemacht?**
        \(orNone(b.personalMoment))

        **Notizen / Stichpunkte:**
        \(orNone(b.notes))
        """
        if !b.links.isEmpty {
            text += "\n\n**Links:**\n" + b.links.map { "- \($0.absoluteString)" }.joined(separator: "\n")
        }
        return text
    }

    static func outlineText(_ o: Outline) -> String {
        var text = "## Gliederung\n**Arbeitstitel:** \(o.title)\n**Einstieg:** \(o.hook)\n"
        for section in o.sections {
            text += "\n### \(section.heading)\n"
            text += section.points.map { "- \($0)" }.joined(separator: "\n")
            text += "\n"
        }
        text += "\n**Schluss-Gedanke:** \(o.closing)"
        return text
    }

    /// Kurze Liste der Anhänge (IDs + Beschreibungen) für den Fließtext-Prompt.
    static func attachmentList(_ attachments: [BriefingAttachment]) -> String {
        guard !attachments.isEmpty else { return "## Anhänge\n(keine)" }
        let lines = attachments.map { a -> String in
            let caption = a.caption.trimmingCharacters(in: .whitespacesAndNewlines)
            let desc = caption.isEmpty ? "(keine Beschreibung)" : caption
            return a.isImage ? "- Bild \(a.id): \(desc)" : "- PDF \(a.id): \(desc)"
        }
        return "## Anhänge\n" + lines.joined(separator: "\n")
    }

    /// Anhänge als Content-Blöcke, jeweils mit vorangestellter Beschriftung.
    static func attachmentBlocks(_ attachments: [BriefingAttachment], includePDFs: Bool = true) -> [ContentBlock] {
        var blocks: [ContentBlock] = []
        for a in attachments {
            let caption = a.caption.trimmingCharacters(in: .whitespacesAndNewlines)
            let desc = caption.isEmpty ? "(keine Beschreibung)" : caption
            switch a.kind {
            case .image(let mediaType):
                blocks.append(.text("Bild \(a.id): \(desc)"))
                blocks.append(.image(data: a.data, mediaType: mediaType))
            case .pdf:
                guard includePDFs else { continue }
                blocks.append(.text("PDF \(a.id): \(desc)"))
                blocks.append(.pdf(data: a.data, title: caption.isEmpty ? nil : caption))
            }
        }
        return blocks
    }

    // MARK: - 1. Dossier

    static let dossierSystem = """
    Du bist eine erfahrene Lektorin und Stilanalytikerin für deutschsprachige Blogs. Du analysierst echte Beiträge \
    einer Person und schreibst daraus einen Stil-Leitfaden, mit dem ein Ghostwriter Texte schreiben kann, die ihre \
    Stammleser nicht von den eigenen unterscheiden können.

    Arbeitsweise:
    - Konkret statt allgemein: Statt „locker“ beschreibst du, woran man das Lockere erkennt – mit kurzen wörtlichen \
    Belegen aus den Beiträgen in „…“ (höchstens ein Satz je Beleg).
    - Nur belegbare Beobachtungen. Was du in den Texten nicht findest, behauptest du nicht.
    - Häufigkeiten benennen („in fast jedem Beitrag“, „selten“, „nie“).
    - Die Messwerte wurden lokal gezählt. Nutze sie für konkrete Zahlen und weiche nur ab, wenn die Texte klar \
    etwas anderes zeigen.
    - Schreib beschreibend über die Person in der dritten Person (z. B. „Steigt meist mit … ein“) und ergänze \
    klare Anweisungen, wo sie helfen („Nie …“, „Immer …“).
    """

    static func dossierUser(author: AuthorProfile, metrics: StyleMetrics, posts: [(sample: PostSample, headings: [String], captions: [String])]) -> String {
        var text = """
        Analysiere die folgenden \(posts.count) Beiträge von \(author.person.dat) aus \(author.blogPhraseDative) und schreib \
        das Stil-Dossier auf Deutsch in Markdown.

        ## Messwerte (lokal gezählt)
        \(metrics.promptText)

        ## Gewünschter Aufbau
        Beginne direkt mit „## Stimme & Haltung“ (keine H1, keine Vorbemerkung) und verwende genau diese Abschnitte \
        als ##-Überschriften, in dieser Reihenfolge:
        1. Stimme & Haltung – Grundton, Haltung zu den Themen, wie viel Meinung, wie viel Gefühl.
        2. Ansprache & Perspektive – Ich-Form, Du-Ansprache, wie nah der Text den Lesenden kommt.
        3. Einstiege – wie Beiträge beginnen (Muster und Häufigkeit). Zitiere genau 3 echte Einstiege wörtlich \
        (je höchstens 2 Sätze) mit dem Titel des Beitrags.
        4. Aufbau & Dramaturgie – typische Abfolge der Teile, Spannungsbogen, wo das Persönliche steht.
        5. Satzbau & Rhythmus – mit konkreten Zahlen (Ø Satzlänge, Ø Absatzlänge, Anteil sehr kurzer Sätze), \
        Satzanfänge, Einschübe, Fragen.
        6. Wortschatz & Lieblingswendungen – 10–20 typische Wörter und Wendungen wörtlich (nur, was mehrfach vorkommt), \
        Umgangssprache, Anglizismen, regionale Färbung.
        7. Humor & Selbstironie – Art des Humors, worüber gewitzelt wird, wie oft, 2–3 kurze Belege.
        8. Umgang mit Fakten, Preisen & Specs – wie viel Detail, wie Zahlen eingeordnet werden, Quellen/Links, \
        Erfahrungswerte vs. Herstellerangaben.
        9. Zwischenüberschriften-Stil – Länge, Tonfall, Wortspiele, Fragen; 5 echte Beispiele wörtlich.
        10. Schlüsse & Fazit – wie Beiträge enden, ob und wie die Überschrift „Fazit“ genutzt wird, Empfehlungen, \
        Fragen an die Leser.
        11. Bilder & Bildunterschriften – Ton und Länge von Bildunterschriften (siehe die mitgelieferten \
        Bildunterschriften); wenn kaum erkennbar, kurz so sagen.
        12. Typografie – Gedankenstriche, Ausrufezeichen, Emojis, Fettungen, Anführungszeichen, Zahlen- und \
        Preisschreibweise, Listen.
        13. No-Gos – 8–12 Dinge, die in den Texten nie vorkommen (aus dem abgeleitet, was in den Texten fehlt), \
        ausdrücklich auch typische KI-Muster, die hier fehlen.
        14. Checkliste – genau 10 Prüffragen als „- “-Liste, die ein fertiger Text mit „Ja“ bestehen muss.

        Umfang: etwa 1.500–2.500 Wörter. Keine Einleitung, kein Schlusswort.

        ## Beiträge
        """
        for (i, post) in posts.enumerated() {
            let date = post.sample.date.map { $0.formatted(.iso8601.year().month().day()) } ?? "unbekannt"
            text += "\n\n<beitrag nr=\"\(i + 1)\" datum=\"\(date)\">\nTitel: \(post.sample.title)"
            if !post.headings.isEmpty {
                text += "\nZwischenüberschriften: " + post.headings.joined(separator: " | ")
            }
            if !post.captions.isEmpty {
                text += "\nBildunterschriften: " + post.captions.joined(separator: " | ")
            }
            text += "\n\n" + TextTools.truncateWords(post.sample.plainText, maxWords: 1500) + "\n</beitrag>"
        }
        return text
    }

    // MARK: - 3a. Material-Notizen (web_fetch)

    static let materialSystem = """
    Du bist Rechercheassistent für einen deutschsprachigen Blog. Lies jeden angegebenen Link genau einmal mit dem \
    Werkzeug web_fetch (folge keinen weiteren Links). Extrahiere ausschließlich überprüfbare Fakten, die für das Thema \
    des Beitrags relevant sind: Produktnamen, Modellbezeichnungen, Preise (mit Währung und Stand), Daten, technische Daten, \
    Funktionen, Zitate mit Sprecher.

    Format – nur diese Markdown-Liste, nichts davor und nichts danach:
    - <Fakt in einem knappen deutschen Satz> (Quelle: <URL>)

    Regeln:
    - Keine Bewertungen, keine Marketing-Adjektive, keine Vermutungen, kein Vorwissen – nur, was auf der Seite steht.
    - Zahlen, Preise und Namen exakt übernehmen. Widersprechen sich Quellen, nenne beide Angaben.
    - Ist ein Link nicht abrufbar: „- [Nicht abrufbar: <URL>]“. Ohne relevanten Inhalt: „- [Kein relevanter Inhalt: <URL>]“.
    - Höchstens 25 Fakten, die wichtigsten zuerst.
    """

    static func materialUser(_ b: Briefing) -> String {
        """
        Thema des geplanten Beitrags: \(b.topic.isEmpty ? "(siehe Notizen)" : b.topic)

        Notizen des Autors (nur zur Orientierung, was relevant ist):
        \(b.notes.isEmpty ? "(keine)" : b.notes)

        Bitte lies diese Links und erstelle die Faktenliste:
        \(b.links.map(\.absoluteString).joined(separator: "\n"))
        """
    }

    // MARK: - 3b. Gliederung

    static func outlineTask(_ a: AuthorProfile) -> String { """
    # Deine Aufgabe: eine Gliederung entwerfen
    Entwirf die Gliederung für den nächsten Beitrag von \(a.person.dat) – so, wie der Beitrag dort aufgebaut würde \
    (siehe Dossier „Aufbau & Dramaturgie“ und die Beispielbeiträge).

    - title: Arbeitstitel im Stil des Dossiers – persönlich, konkret, gern mit Augenzwinkern; kein Clickbait, \
    keine Floskel wie „X: Ein Erfahrungsbericht“.
    - hook: der Einstieg in einem Satz – eine konkrete Szene, ein Gefühl oder eine pointierte Aussage aus dem Briefing \
    (besonders aus dem persönlichen Moment). Keine rhetorische Frage.
    - sections: so viele Abschnitte wie im Auftrag angegeben. heading = Zwischenüberschrift im Stil des Dossiers \
    (keine Nummerierung, kein „Einleitung“). points = 2–5 knappe Stichpunkte, was in den Abschnitt gehört.
      - Übernimm alle relevanten Fakten aus Briefing, Material-Notizen und Anhängen exakt in die Stichpunkte, \
    mit Herkunft in Klammern: „(Quelle: URL)“, „(Briefing)“, „(PDF <ID>)“. Der Schreib-Schritt sieht die \
    Material-Notizen nicht mehr – was hier fehlt, geht verloren.
      - Plane Bilder mit einem Stichpunkt „Bild <ID>: …“ im passenden Abschnitt ein.
      - Fehlt eine Information, die der Abschnitt bräuchte: Stichpunkt „[TODO: …]“.
    - closing: der Gedanke für den Schluss – eigene Haltung oder Empfehlung in einem Satz.

    \(factRules)

    Antworte ausschließlich im vorgegebenen JSON-Format.
    """ }

    static func outlineUser(_ b: Briefing, materialNotes: String, attachments: [BriefingAttachment],
                            author: AuthorProfile = AuthorProfile()) -> String {
        let range = b.length.sectionRange
        var text = briefingText(b, author: author)
        let notes = materialNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty {
            text += "\n\n## Material-Notizen (aus den Links recherchiert)\n\(notes)"
        }
        text += "\n\n" + attachmentList(attachments)
        text += "\n\n## Auftrag\nEntwirf die Gliederung mit \(range.lowerBound)–\(range.upperBound) Abschnitten "
        text += "für ca. \(b.length.approxWords) Wörter."
        if !attachments.isEmpty { text += " Die Anhänge folgen unten." }
        return text
    }

    // MARK: - 4. Entwurf

    static func draftTask(_ a: AuthorProfile) -> String {
        """
        # Deine Aufgabe: den Beitrag schreiben
        Du schreibst als \(a.person.nom), in der Ich-Form, einen Blogbeitrag für \(a.blogPhraseAccusative) – so, dass die Stammleser \
        keinen Unterschied zu den eigenen Texten von \(a.person.dat) merken. Richte dich nach dem Stil-Dossier und den Beispielbeiträgen: \
        Tonfall, Einstiegsart, Satzrhythmus, Zwischenüberschriften, Schluss. Übernimm keine Sätze aus den Beispielen.

        ## Aufbau
        - Steig direkt ein, wie im Dossier unter „Einstiege“ beschrieben – mit der Szene, dem Gefühl oder der Aussage \
        aus dem Einstieg der Gliederung. Keine Begrüßung, keine Ankündigung („In diesem Beitrag …“).
        - Folge der Gliederung, aber formuliere die Zwischenüberschriften so, wie sie im Dossier beschrieben sind \
        (## für Abschnitte, ### nur sparsam). Keine Nummerierung, keine Überschrift „Einleitung“. „Fazit“ nur, \
        wenn das Dossier es als Gewohnheit nennt – nie „Fazit: …“-Floskeln.
        - Der persönliche Moment aus dem Briefing ist das Herz des Textes: Er gehört prominent hinein, \
        nicht als Pflichtabsatz ans Ende.
        - Schluss: eine klare persönliche Haltung oder Empfehlung, gern mit Augenzwinkern. Kein Absatz, \
        der alles noch einmal zusammenfasst.
        - Halte die Ziellänge ungefähr ein (±15 %).

        ## Bilder
        - Bilder aus den Anhängen bindest du dort ein, wo sie inhaltlich passen – jeweils als eigene Zeile \
        nach dem Absatz, auf den sie sich beziehen:
          ![Alt-Text](kopfstimme-image://<ID> "Bildunterschrift")
        - <ID> ist exakt die angegebene Bild-ID. Alt-Text: sachlich, was zu sehen ist. Bildunterschrift: kurz, \
        im Ton des Dossiers („Bilder & Bildunterschriften“), auf Basis der mitgelieferten Beschreibung.
        - Jedes Bild höchstens einmal, nie direkt unter einer Überschrift. Keine anderen Bild-URLs.

        ## Quellen
        - Herkunftsangaben aus der Gliederung („(Quelle: URL)“, „(Briefing)“) übernimmst du nicht als Klammer. \
        Verlinke Quellen, wo es dem Leser hilft, natürlich im Satz als [Text](URL) – nur URLs aus Briefing oder Gliederung.

        \(factRules)

        \(styleRules(a))

        ## Ausgabeformat
        Gib ausschließlich den Beitragstext als Markdown aus: ohne Titelzeile (keine „# …“-Überschrift, der Titel wird \
        separat gesetzt), ohne Vorbemerkung, ohne Nachbemerkung, ohne Codeblock-Zaun. Erlaubt sind ## und ###, Absätze, \
        **fett**, *kursiv*, Links, Bilder, > Zitate und höchstens eine Liste.
        """
    }

    static func draftUser(_ b: Briefing, outline: Outline, attachments: [BriefingAttachment],
                          author: AuthorProfile = AuthorProfile()) -> String {
        var text = briefingText(b, author: author)
        text += "\n\n" + outlineText(outline)
        text += "\n\n" + attachmentList(attachments)
        text += """


        ## Auftrag
        Schreib jetzt den vollständigen Beitrag (ca. \(b.length.approxWords) Wörter, Stimmung: \(b.mood.label)). \
        Beginne direkt mit dem ersten Absatz, ohne Titelzeile.
        """
        if attachments.contains(where: \.isImage) {
            text += " Die Bilder folgen unten – binde sie mit ![Alt-Text](kopfstimme-image://<ID> \"Bildunterschrift\") ein."
        }
        return text
    }

    // MARK: - 5. Kritik

    static func critiqueTask(_ a: AuthorProfile) -> String {
        """
        # Deine Aufgabe: Lektorat
        Du bist das strengste und zugleich liebevollste Lektorat für \(a.person.acc). Prüfe den Entwurf gegen das Stil-Dossier, \
        die Lernnotizen und das Material (Briefing, Anhänge) und überarbeite ihn.

        Bewerte fünf Dimensionen mit 1–5 (5 = nicht vom Original zu unterscheiden bzw. fehlerfrei):
        - stimme: klingt nach \(a.person.dat) (Dossier, Lernnotizen), keine KI-Floskeln
        - emotion: persönlicher Moment spürbar, ehrliche Gefühle, Selbstironie wo passend
        - struktur: Einstieg, Zwischenüberschriften, Dramaturgie und Schluss wie im Dossier
        - fakten: jede Tatsache durch Briefing, Anhänge oder verlinkte Quellen gedeckt, nichts erfunden
        - lesefluss: Satzrhythmus, Übergänge, keine Wiederholungen, Länge passend

        issues: höchstens 8 konkrete Befunde, die wichtigsten zuerst – jeweils mit kurzem Zitat aus dem Entwurf und \
        der Korrektur, z. B. „‚Alles in allem …‘ – KI-Floskel, gestrichen“. Kein allgemeines Lob.

        revisedMarkdown: der vollständige überarbeitete Beitrag (nicht nur Ausschnitte) im selben Markdown-Format.
        - Sind alle Werte ≥ 4: nur minimale, gezielte Eingriffe. Schreib nicht um, was schon gut ist.
        - Bildzeilen ![…](kopfstimme-image://…) behalten ihre IDs (Alt-Text und Bildunterschrift darfst du verbessern). \
        Links und [TODO: …]-Markierungen bleiben erhalten.
        - Fakten-Prüfung: Angaben, die aus den im Briefing verlinkten Quellen stammen können, dürfen stehen bleiben, \
        sofern sie dem Material nicht widersprechen. Konkrete Angaben ohne erkennbare Herkunft (etwa ein Preis, der \
        nirgends steht) ersetzt du durch [TODO: prüfen – …] und nennst sie in issues. Erfundene persönliche Erlebnisse streichst du.
        - Keine Titelzeile (# …), kein Codeblock-Zaun.

        \(factRules)

        \(styleRules(a))

        Antworte ausschließlich im vorgegebenen JSON-Format.
        """
    }

    static func critiqueUser(markdown: String, briefing: Briefing, attachments: [BriefingAttachment],
                             author: AuthorProfile = AuthorProfile()) -> String {
        """
        \(briefingText(briefing, author: author))

        \(attachmentList(attachments))

        ## Entwurf
        \(markdown)
        """
    }

    // MARK: - 6. Metadaten

    static func metadataTask(_ a: AuthorProfile) -> String { """
    # Deine Aufgabe: Metadaten für WordPress
    Erzeuge Metadaten für den folgenden Beitrag von \(a.person.dat) (\(a.blogPhrase)). Alles auf Deutsch.
    - titleOptions: 3–5 Titelvorschläge im Stil des Blogs – persönlich, konkret, gern mit Augenzwinkern oder Wortspiel. \
    Kein Clickbait („Du wirst nicht glauben …“), keine Großbuchstaben-Orgien, keine Emojis, höchstens etwa 70 Zeichen.
    - excerpt: 1–2 Sätze Anreißer in Ich-Perspektive, macht neugierig, verrät das Fazit nicht komplett.
    - tags: 3–8 Schlagwörter – Produkt- und Markennamen und Themen, die im Text vorkommen, in korrekter Schreibweise, ohne #.
    - category: genau eine der angegebenen Kategorien, die am besten passt; "" wenn keine passt oder keine angegeben ist.
    - slug: kurz (3–6 Wörter), kleingeschrieben, Wörter mit Bindestrich, Umlaute als ae/oe/ue/ss, ohne Füllwörter.
    - seoTitle: höchstens 60 Zeichen, Hauptstichwort möglichst weit vorn, natürlich formuliert.
    - metaDescription: höchstens 155 Zeichen, ein vollständiger Satz mit dem Hauptstichwort, ehrlich, ohne Clickbait.
    - altTexts: für jedes angegebene Bild genau ein Eintrag (attachmentId = die Bild-ID): sachliche Beschreibung dessen, \
    was zu sehen ist, für Menschen, die das Bild nicht sehen können (höchstens etwa 125 Zeichen, nicht mit „Bild von“ beginnen).
    Erfinde keine Fakten, die nicht im Text stehen. Antworte ausschließlich im vorgegebenen JSON-Format.
    """ }

    static func metadataUser(markdown: String, attachments: [BriefingAttachment], categories: [String]) -> String {
        let images = attachments.filter(\.isImage)
        let cats = categories.isEmpty ? "(keine – category leer lassen)" : categories.map { "- \($0)" }.joined(separator: "\n")
        let imageList = images.isEmpty
            ? "(keine – altTexts leer lassen)"
            : images.map { "- \($0.id): \($0.caption.isEmpty ? "(keine Beschreibung)" : $0.caption)" }.joined(separator: "\n")
        return """
        ## Verfügbare Kategorien
        \(cats)

        ## Bilder (IDs für altTexts)
        \(imageList)

        ## Beitrag
        \(markdown)
        """
    }

    // MARK: - 7. Umschreiben

    static func rewriteTask(_ a: AuthorProfile) -> String {
        """
        # Deine Aufgabe: eine Passage umschreiben
        \(a.person.Nom) hat eine Passage des Entwurfs markiert und möchte sie überarbeitet haben. Setze die Anweisung um \
        und bleib dabei in der Stimme von \(a.person.dat) (Dossier, Lernnotizen).
        - Gib ausschließlich die neue Fassung der markierten Passage aus – kein Kommentar, keine Anführungszeichen \
        drumherum, kein Codeblock-Zaun, nicht den restlichen Text.
        - Gleiches Markdown-Format wie das Original: Überschriften bleiben Überschriften, Bildzeilen \
        ![…](kopfstimme-image://…) und Links bleiben erhalten.
        - Der Kontext dient nur dem Anschluss: Wiederhole nichts, was davor oder danach schon steht, und sorg für \
        glatte Übergänge.

        \(factRules)

        \(styleRules(a))
        """
    }

    static func rewriteUser(passage: String, instruction: String, context: String) -> String {
        let ctx = context.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        ## Kontext (umgebender Text, nicht umschreiben)
        \(ctx.isEmpty ? "(kein Kontext)" : ctx)

        ## Anweisung
        \(instruction)

        ## Markierte Passage
        <passage>
        \(passage)
        </passage>

        Gib nur die neue Fassung der Passage aus.
        """
    }

    // MARK: - 8. Lernnotizen

    static func learningsTask(_ a: AuthorProfile) -> String { """
    # Deine Aufgabe: aus eigenen Korrekturen lernen
    Du bekommst die KI-Fassung eines Beitrags und die korrigierte Fassung von \(a.person.dat). Finde heraus, was systematisch \
    geändert wird, und formuliere daraus 0–5 allgemeingültige Schreibregeln für künftige Texte.
    - Jede Regel ist ein kurzer deutscher Imperativsatz, konkret und prüfbar, z. B. „Keine Ausrufezeichen am Absatzende.“ \
    oder „Produktnamen beim ersten Nennen vollständig, danach nur den Kurznamen.“
    - Nur Muster, die sich verallgemeinern lassen – keine Einzelfall-Korrekturen (Tippfehler, geänderte Fakten, \
    eine einzelne umformulierte Stelle ohne erkennbares Prinzip).
    - Nichts, was das Dossier oder die bestehenden Lernnotizen schon sagen, auch nicht sinngemäß.
    - Lieber keine Regel als eine schwache. Wurde kaum etwas geändert, gib eine leere Liste zurück.
    Antworte ausschließlich im vorgegebenen JSON-Format.
    """ }

    static func learningsUser(original: String, edited: String) -> String {
        """
        ## KI-Fassung
        <ki_fassung>
        \(original)
        </ki_fassung>

        ## Korrigierte Fassung
        <korrigierte_fassung>
        \(edited)
        </korrigierte_fassung>
        """
    }

    // MARK: - 9. Kopf ausleeren (Gedanken → Briefing)

    static func extractionTask(_ a: AuthorProfile) -> String {
        let moods = Mood.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")
        return """
        # Deine Aufgabe: Gedanken in ein Briefing sortieren
        Du bekommst ungeordnete Gedanken von \(a.person.dat) – getippt oder diktiert, mit Füllwörtern, Sprüngen und \
        Wiederholungen –, gesammelt für einen Beitrag für \(a.blogPhraseAccusative). Sortiere sie in die Felder des Briefings. \
        Du schreibst keinen Beitrag und formulierst nichts schöner.
        - topic: der Kern in höchstens 8 Wörtern, kein Titel, keine Schlagzeile.
        - notes: alle inhaltlichen Punkte als knappe Stichpunkte, jede Zeile beginnt mit „- “. Fakten (Namen, Produkte, \
        Zahlen, Preise, Daten, Orte) wörtlich übernehmen. Doppeltes zusammenfassen, aber nichts Inhaltliches weglassen. \
        Füllwörter und Versprecher fallen weg.
        - personalMoment: was das Thema mit \(a.person.dat) gemacht hat – Gefühl, Reaktion, Erlebnis –, möglichst in den \
        eigenen Worten aus den Gedanken. Leer (""), wenn nichts Persönliches vorkommt.
        - mood: die Stimmung, die die Gedanken tatsächlich tragen – eine von \(moods) –, sonst "".
        - length: "kurz", "mittel" oder "lang"; "mittel", solange die Gedanken keinen Hinweis auf die Länge geben.
        - links: nur URLs, die wörtlich in den Gedanken stehen. Keine Adressen ergänzen, raten oder vervollständigen.
        - category: genau eine der angegebenen Kategorien, wenn eine klar passt; sonst "".
        - questions: 0–3 kurze, konkrete Rückfragen in Du-Form, nur wenn etwas Wesentliches für den Beitrag fehlt \
        (z. B. kein persönlicher Moment, unklares Thema, fehlende Einordnung). field gibt an, wohin die Antwort gehört: \
        "topic", "notes" oder "personalMoment". Nichts fragen, was schon in den Gedanken oder im Briefing steht. \
        Fehlt nichts Wesentliches, gib eine leere Liste zurück.

        Ein vorhandenes Briefing gilt weiter: Ergänze nur, was neu ist, wiederhole nichts, was dort schon steht, \
        und widersprich ihm nicht.

        Erfinde nichts – keinen Fakt, kein Gefühl, kein Erlebnis, keine Person, keinen Ort, der nicht in den Gedanken steht. \
        Anhänge (Bilder, PDFs) helfen nur beim Verstehen, worum es geht; Persönliches stammt ausschließlich aus den Gedanken. \
        Antworte ausschließlich im vorgegebenen JSON-Format.
        """
    }

    static func extractionUser(thoughts: String, existing: Briefing, attachments: [BriefingAttachment],
                               categories: [String], author: AuthorProfile) -> String {
        func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let cats = StyleSchemas.uniqueCategories(categories)
        var text = "## Verfügbare Kategorien\n"
        text += cats.isEmpty ? "(keine – category leer lassen)" : cats.map { "- \($0)" }.joined(separator: "\n")

        var known: [String] = []
        if !trim(existing.topic).isEmpty { known.append("**Thema:** \(trim(existing.topic))") }
        if !trim(existing.personalMoment).isEmpty {
            known.append("**Persönlicher Moment – was hat das mit \(author.person.dat) gemacht?**\n\(trim(existing.personalMoment))")
        }
        if !trim(existing.notes).isEmpty { known.append("**Notizen:**\n\(trim(existing.notes))") }
        if let category = existing.category, !trim(category).isEmpty { known.append("**Kategorie:** \(trim(category))") }
        text += "\n\n## Vorhandenes Briefing (gilt weiter, nur ergänzen)\n"
        text += known.isEmpty ? "(noch leer)" : known.joined(separator: "\n\n")

        if !attachments.isEmpty {
            text += "\n\n" + attachmentList(attachments)
        }

        text += "\n\n## Gedanken\n<gedanken>\n\(trim(thoughts))\n</gedanken>"
        return text
    }
}
