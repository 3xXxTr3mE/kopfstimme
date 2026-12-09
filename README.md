# Kopfstimme

**Bloggen mit deiner eigenen Stimme.** Eine native App für iPhone, iPad und Mac im Liquid-Glass-Design:
Du gibst ein paar Stichpunkte, Links und Fotos – Kopfstimme schreibt daraus einen emotionalen, gut gegliederten
Blogpost im Stil deiner bisherigen Beiträge auf kopfnotiz.de und legt ihn als Entwurf in WordPress an.
Du liest Korrektur und veröffentlichst oder planst.

> In App Store Connect als `de.patrickrathjen.kopfstimme` angelegt (iOS + macOS). Store-Texte: `fastlane/metadata*/`, siehe `fastlane/STORE.md`.

## Loslegen

```bash
brew install xcodegen      # einmalig
make open                  # erzeugt Kopfstimme.xcodeproj und öffnet es
```

In Xcode beim Target **Kopfstimme → Signing & Capabilities** dein Team wählen, dann auf iPhone, iPad oder Mac starten.

Beim ersten Start:
1. **Claude-API-Key** eintragen (https://platform.claude.com → API Keys). Er liegt danach nur im Schlüsselbund.
2. **WordPress verbinden:** Blog-Adresse eingeben, im Browser anmelden und „Kopfstimme“ erlauben.
   WordPress erzeugt ein Anwendungspasswort, das du jederzeit unter *Benutzer → Profil* widerrufen kannst.
   Tipp: einen eigenen Benutzer mit Rolle *Autor* oder *Redakteur* nutzen.
3. **Stil lernen:** Kopfstimme lädt deine letzten Posts und schreibt ein Stil-Dossier, das du lesen und anpassen kannst.

## Ablauf

Es gibt nur **Texte**. Die Liste „Texte“ ordnet sie nach Reife (`Maturity` im Kit, abgeleitet, nicht gespeichert):
*Notiz* → *In Arbeit* (ab 80 Wörtern) → *Bereit* (Titel und ab 300 Wörtern oder schon in WordPress) → *Geplant* →
*Online* (eingeklappt). Suche, „N Kommentare warten“, Einplanen, An anderen Text anhängen, Löschen per Kontextmenü/Wischen.

1. Schreiben – jeder Text öffnet sofort in der Schreibfläche. Am iPhone startet die App im zuletzt bearbeiteten Text
   (oder einem leeren Blatt); „Texte“ ist der Zurück-Knopf. iPad/Mac: Liste links, Text rechts.
2. Notizen zum Text (einklappbar über dem Text) – Gedanken tippen oder einsprechen, Links, Fotos, PDFs, Angaben.
   Solange es noch keinen Text gibt: „Gedanken sortieren“ oder „Ganz schreiben“ – Claude schreibt in deinem Stil.
3. Prüfen (Symbolleiste, Siegel) – Chips oben (Lesbarkeit, Hinweise, interne Links, Stil-Check), darunter
   Hinweise vor dem Senden, Lesbarkeit, interne Links, Stil- und Faktencheck, „Passt dazu“, Lernen aus deinen
   Korrekturen, Kosten. iPhone: Blatt; iPad/Mac: „Claude am Rand“ (⌥⌘I); Duo aufgeklappt: linke Falzseite.
   Code: `App/Sources/Views/Review/`.
4. Veröffentlichen (runder Akzent-Knopf, ⇧⌘P) – Blatt mit Prüf-Chips, „Beitrag“ (Titel mit Vorschlägen, Auszug,
   Kategorie, Schlagwörter, Unterseite „SEO & Beitragsbild“, „Titel, Tags & SEO vorschlagen“), „Beim Erscheinen“
   (Newsletter/Mastodon) und unten *Veröffentlichen …*, *Planen …*, *Als Entwurf senden*. Live/Geplant:
   *Änderungen übernehmen …*. Alles nur nach Bestätigung; danach „Teilen“ mit Social-Teasern.
   Code: `App/Sources/Views/Publish/`.

Der Redaktionsplan ist ein Umschalter in der Liste (Kalender-Knopf), die Stil-Einstellungen stehen unter
Einstellungen → „Deine Stimme“.

## Teilen, Erinnerungen, Kurzbefehle

- **Teilen/Exportieren** (Mehr-Menü „…“ eines Textes): *Als Markdown teilen* (YAML-Front-Matter mit Titel, Slug, Tags,
  Auszug, Meta-Beschreibung, Datum; Fotos verweisen auf ihre WordPress-URL, noch nicht hochgeladene erscheinen als Hinweis),
  *Als HTML teilen* (eigenständige Datei, Fotos eingebettet) und *Gutenberg-HTML kopieren* (für den Code-Editor in WordPress).
  Dateiname = Slug. Code: `App/Sources/Services/DraftExport.swift`.
- **Erinnerungen an den Redaktionsplan** (Einstellungen → Erinnerungen, je Gerät): Mitteilung „Heute vorgemerkt: …“ an
  vorgemerkten Tagen zur gewählten Uhrzeit (Standard 9:00), optional auch, wenn ein in WordPress geplanter Post erscheinen
  sollte. Geplant werden die nächsten 30 Tage, neu berechnet bei Start, Rückkehr in die App, jedem Speichern und iCloud-Importen.
  Code: `App/Sources/Services/PlanReminders.swift`.
- **„Gedanke speichern“** als App Intent (Siri, Kurzbefehle, Spotlight): Text plus optional ein Link, legt einen neuen
  Text (Notiz) an, ohne die App zu öffnen; der Link landet auch in den Notizen. Schnellerfassung (Aktionstaste, ⌥⌘D)
  legt ebenfalls einen Text an und öffnet ihn. Alle Teile des Prozesses nutzen denselben `ModelContainerFactory.shared`.

## Reichweite: Social-Teaser und interne Links

- **Social-Teaser** (Teilen-Menü eines Entwurfs → *Social-Teaser schreiben…*): Claude schreibt in deinem Stil kurze
  Ankündigungen für Mastodon (≤ 500 Zeichen, Link zählt 23, bis 4 Hashtags), Bluesky (≤ 300), Instagram (Caption mit
  „Link in Bio“ und Hashtag-Block) und eine Newsletter-Einleitung. Alles bearbeitbar, mit Zeichenzähler (rot bei
  Überschreitung), Kopieren und Teilen. Solange der Post nicht geplant oder veröffentlicht ist, steht
  „[Link zum Beitrag]“ als Platzhalter im Text, danach per Knopf ersetzbar. Gespeichert je Gerät (UserDefaults),
  kein CloudKit-Feld. Code: `App/Sources/Views/Share/SocialTeaserSheet.swift`, Kit `Social/`.
- **Intern verlinken** (Prüfen): eigene ältere Posts, die zu einer Stelle im Text passen, samt Anker im
  Satzausschnitt. *Verlinken* setzt `[Anker](URL)` direkt in den Text, *Rückgängig* nimmt ihn wieder raus. Rechnet
  lokal ohne Claude. Code: `App/Sources/Views/Review/InternalLinksSection.swift`, Kit
  `Analysis/InternalLinkSuggester.swift`.
- Demo: Mit `-demoConnected YES` liefern beide Funktionen Beispieldaten ohne Netz.

## Lesbarkeit und Versionsverlauf

- **Lesbarkeit** (Prüfen → „Lesbarkeit“): Amstad-Index mit Ampel, Sätze und Ø-Satzlänge, Absätze; aufklappbar lange
  Sätze (> 25 Wörter), Füllwörter, nahe Wortwiederholungen und Passiv. Rechnet entprellt im Hintergrund.
  Kit: `Analysis/TextAnalysis.swift`, App: `App/Sources/Views/Review/ReadabilitySection.swift`.
- **Verlauf** (iPhone/iPad: Teilen-Menü → Versionsverlauf…, Mac: Symbolleiste „Verlauf“ bzw. Post → Versionsverlauf… ⌥⌘Y): Kopfstimme sichert den Text vor und
  nach jedem Schreiben, Stil-Check und Umschreiben, vor dem Wiederherstellen und beim Tippen höchstens alle 10 Minuten
  (ab 15 geänderten Wörtern). Je Fassung farbiger Wort-Vergleich mit dem aktuellen Text, „Wiederherstellen“ sichert
  vorher den aktuellen Stand, „Rückgängig“ holt ihn zurück. Gespeichert nur auf dem Gerät
  (`Application Support/History/<Entwurf-ID>.json`, höchstens 50 Fassungen, kein CloudKit-Feld); gelöschte Entwürfe
  nehmen ihren Verlauf mit. Code: `Analysis/TextDiff.swift`, `App/Sources/Services/DraftHistoryStore.swift`,
  `App/Sources/Views/Editor/HistoryView.swift`. Im Demo-Modus hat der Beispielentwurf drei Fassungen.

## Schreibfläche und Claude

Der Text steht auf Papier (Serifenschrift, Lesebreite höchstens 620 pt). Darunter schwebt die Claude-Leiste:

- **Mikrofon**: Sprich in den Text. Claude baut das Gesagte an passender Stelle ein – als Vorschlag. Auf ein leeres
  Blatt wird das Diktat direkt zum Text, danach bietet die App „Gesagtes ordnen lassen“ an. Der Hinweis im Diktat-Blatt
  sagt ehrlich, ob die Spracherkennung auf dem Gerät oder über Apple-Server läuft.
- **Ordnen** (⌘1): Reihenfolge, Absätze, Zwischenüberschriften – deine Formulierungen bleiben.
- **Weiter** (⌘2): ein, zwei Absätze an der Schreibmarke, als Karte zum Übernehmen, Neu-Erzeugen („Anders“) oder
  Wegwerfen. Bringt der Vorschlag fremde Links mit oder verändert er Fotos, wird er verworfen.
- **Fragen** (⌘3): zwei bis vier Fragen dort, wo Erleben oder Details fehlen – als Karten nach dem betreffenden Absatz
  (ohne gefundene Stelle am Textende). „Erzählen“ öffnet das Diktat, „Tippen“ ein Textfeld; Claude baut die Antwort
  als Vorschlag ein. „Später“ nimmt die Frage aus dem Text, sie bleibt am Rand. Fragen leben nur in der laufenden
  Sitzung (kein SwiftData-/CloudKit-Feld).
- **Polieren** (⌘4): Sprache glätten, Inhalt und Stimme bleiben.
- **Mehr**: „Ganz schreiben“ (nur solange es noch keinen Text gibt) und Umschreiben (emotionaler, kürzer …) der
  Markierung bzw. des Absatzes an der Schreibmarke – ebenfalls als Vorschlag.

Eine Markierung gilt als Fokus (mit Offset, damit doppelte Sätze eindeutig sind), sonst die Schreibmarke, sonst der
ganze Text. Vorschläge ändern nichts von selbst: Die Bleistift-Ansicht zeigt Eingefügtes hinterlegt und Entferntes
durchgestrichen; ein Tipp auf einen Absatz übernimmt oder verwirft ihn einzeln, die dunkle Kapsel übernimmt den Rest.
Übernommen wird nur, wenn der Text seit der Anfrage unverändert ist; vorher wird eine Fassung im Versionsverlauf
gesichert („Vor dem Ordnen“ …). Solange ein Vorschlag offen ist, ist der Text gesperrt.

**Karten im Text:** SwiftUI kann keine Ansichten zwischen die Zeilen eines `TextEditor` setzen. Stehen Karten an,
zeigt die Schreibfläche den Text deshalb als Absatz-Blöcke mit Karten dazwischen (nur lesen); ein Tipp auf einen
Absatz oder „Weiterschreiben“ führt zurück in den Editor, die Fragen bleiben über „Fragen (n)“ in der Leiste
erreichbar. **iPad/Mac („Werkbank“):** Mit offener rechter Spalte stehen Vorschlag, Weiter-Karte und Fragen oben in
„Claude am Rand“, darunter „Prüfen“; der Text in der Mitte bleibt frei. Auf dem aufgeklappten Duo stehen die Karten
wie auf dem iPhone im Text. Mac: Menü „Claude“ (⌘1–⌘4); ⌥⌘D spricht bei offenem Text in den Text, sonst
Schnellerfassung eines neuen Gedankens.

## Aufbau

| Pfad | Inhalt |
| --- | --- |
| `App/` | SwiftUI-App (Liquid Glass, SwiftData + iCloud, Schlüsselbund) |
| `Packages/KopfstimmeKit/` | Kern-Bibliothek: Claude- & WordPress-Client, Markdown→Gutenberg, Stil-Engine |
| `Design/Icon/` | App-Icon-Ebenen (SVG) und Renderings |
| `docs/` | API-Vertrag, Konzept ([Schreibfläche mit Co-Autor](docs/KONZEPT-SCHREIBFLAECHE.md)) |
| `.claude/agents/` | Spezialisierte Claude-Agents für die Weiterentwicklung |

## Kosten

Grob 0,20–0,40 USD Claude-Gebühren pro Post (Sonnet schreibt, Opus prüft, Haiku macht Metadaten,
Stil-Dossier per Prompt-Caching). Ein Ausgabenlimit in der Claude Console ist empfehlenswert.

## Vorlagen und Kommentare

- **Briefing-Vorlagen:** „Neuer Post“ gedrückt halten (bzw. Pfeil daneben) → *Aus Vorlage …*. Mitgeliefert: Rezension,
  Reisebericht, Rückblick, Anleitung, Persönliche Gedanken, Liste, Veranstaltungsbericht. Eine Vorlage füllt Stichpunkt-Gerüst,
  Stimmung, Länge, Kategorie und Aufbau-Hinweise (als Abschnitt in den Notizen) – nur leere Felder. Eigene Vorlagen:
  Einstellungen → Vorlagen oder im Entwurf *Schritt → Als Vorlage speichern …*; sie liegen lokal je Gerät
  (`App/Sources/Services/TemplateStore.swift`).
- **Kommentare:** eigener Bereich in der Seitenleiste (iPad/Mac), auf dem iPhone über das Sprechblasen-Symbol im Plan –
  mit Plakette für wartende Kommentare. Ausstehend/Freigegeben/Alle, Antwortvorschlag von Claude Haiku in deinem Stil,
  Antworten nur nach Bestätigung (öffentlich), Freigeben, Spam, Papierkorb (mit Rückfrage). Moderieren braucht in WordPress
  die Rolle *Redakteur* oder *Administrator*. Code: `App/Sources/Views/Comments/`, Kit: `WordPressClient+Comments.swift`.

## Blog-Funktionen: SEO, Newsletter, Mastodon

Beim Verbinden fragt Kopfstimme ab, welche Felder der Blog per REST annimmt (`GET /wp-json`, `OPTIONS /wp/v2/posts`),
und schickt nur diese – unbekannte Meta-Felder verwirft WordPress kommentarlos. Einstellungen → Blog-Funktionen zeigt das Ergebnis.

- **SEO-Titel & Meta-Beschreibung:** Jetpack SEO (`jetpack_seo_html_title`, `advanced_seo_description`) funktioniert
  ohne Zusatz. Yoast bzw. Rank Math sind per REST standardmäßig nicht beschreibbar: Das Mini-Plugin
  `docs/wordpress/kopfstimme-seo-fields.php` nach `wp-content/mu-plugins/` kopieren, dann erkennt Kopfstimme sie.
- **Jetpack-Newsletter:** je Post „An Newsletter-Abonnenten mailen“ (`_jetpack_dont_email_post_to_subs`).
- **Share on Mastodon:** je Post „Auf Mastodon teilen“ (`_share_on_mastodon`).
- Beide Schalter gelten nur bis zum Erscheinen; sie werden je Gerät gespeichert (kein neues CloudKit-Feld), und
  die Bestätigung beim Veröffentlichen nennt immer, was passiert.
- **Einbettungen:** Ein YouTube-, Vimeo-, Spotify-, SoundCloud- … Link allein in einem Absatz wird zum Einbettungs-Block.
- **Fotos:** Fotos, die noch nicht im Text stehen, lassen sich im Material ans Textende einfügen; auf dem iPad auch per Drag & Drop.

## iPhone Duo

Kopfstimme richtet sich nach dem Falz (`App/Sources/Components/DuoLayout.swift`, gemeinsames Muster mit Balkonizer/Gridium/HomePanel):

- **Zugeklappt:** normale iPhone-Oberfläche mit Tabs.
- **Aufgeklappt:** zwei Spalten – Liste mit Bereichsmenü links, Entwurf rechts. Läuft der Falz knapp neben der Liste durch den Entwurf, rückt dessen Inhalt ganz auf die rechte Seite (`avoidsNarrowFoldSide`).
- **Buch-Ansicht:** Teilt der Falz den Editor (Seitenleiste ausgeblendet), stehen Vorschau und Text nebeneinander (senkrechter Falz) bzw. übereinander (waagerechter Falz, Laptop-Haltung) – ohne Umschalter.
- Leerzustände wandern vom Falz weg (`centeredClearOfFold`).

Erkenntnisse aus dem Simulator: Die dreispaltige `NavigationSplitView` legt die Liste auf iPhone-Hardware als Überlagerung über den Entwurf; eine feste, falzbreite Spalte erzwingt das ebenfalls; ein zusätzlicher `NavigationStack` in der Detailspalte verschluckt auf dem iPhone die Symbolleiste.

## Demo-Modus (nur Debug-Builds)

Startargumente für Simulator, Screenshots und Layout-Tests:

| Argument | Wirkung |
| --- | --- |
| `-demo YES` | Beispieltexte aller Reifestufen im Arbeitsspeicher, Onboarding/Einwilligung übersprungen; startet im zuletzt bearbeiteten Text |
| `-demoSection texts\|calendar\|comments\|settings\|voice\|appearance` | Start in der Liste „Texte“ bzw. im Redaktionsplan, Kommentar-Blatt (Beispielkommentare, ohne Netz), Einstellungen, Einstellungen → Deine Stimme oder Einstellungen → Darstellung (Mac: Reiter „Darstellung“) |
| `-demoOpen YES` | öffnet den Beispieltext im Feinschliff |
| `-demoOpenTitle "…"` | mit `-demoOpen`: Text mit diesem Titel bzw. Thema öffnen |
| `-demoReview YES` | mit `-demoOpen`: „Prüfen“ gleich offen (iPhone Blatt, iPad/Mac Rand, Duo links) |
| `-demoPublish YES` | mit `-demoOpen`: „Veröffentlichen“ gleich offen |
| `-demoNotes YES` | „Notizen zum Text“ aufgeklappt |
| `-demoCalendar month\|agenda` | Ansicht des Redaktionsplans |
| `-demoDump YES` | „Kopf ausleeren“: öffnet einen Text mit diktierten Gedanken, sortierten Angaben und zwei offenen Rückfragen; dazu ein Text nur mit unsortierten Gedanken (`-demoOpenTitle "Okay, also das mit"`) |
| `-demoClaude YES` | tut so, als wäre ein Claude-Key eingetragen (nur für Screenshots der Aktionsleiste; Aufrufe schlagen fehl) |
| `-demoConnected YES` | tut so, als wären Claude-Key und der Beispielblog „kopfnotiz.de“ verbunden: Stil-Dossier, Beispiel-Posts, Kategorien und „Live“-Einträge im Plan kommen aus dem Speicher; Schlüsselbund und Post-Cache bleiben unberührt, beim Start keine Netzaufrufe (für Store-Screenshots; Senden/Schreiben schlagen fehl) |
| `-demoPreview YES` | mit `-demoOpen`: startet in der Vorschau (sonst über „…“ → Vorschau bzw. ⌥⌘P) |
| `-demoSuggestion organize\|polish` | mit `-demoOpen`: Claudes Vorschlag (Ordnen bzw. Polieren) als Bleistift im Text |
| `-demoQuestions YES` | mit `-demoOpen`: drei Fragen von Claude als Karten im Text (iPad/Mac mit offener Spalte: am Rand) |
| `-demoContinue YES` | mit `-demoOpen`: Weiter-Vorschlag als Karte am Textende |
| `-demoDictation YES` | mit `-demoOpen`: Diktat-Blatt mit Beispieltext ohne Mikrofon (mit `-demoQuestions` als Antwort auf die erste Frage) |
| `-demoSheet history\|teaser\|template` | mit `-demoOpen`: Versionsverlauf, Social-Teaser bzw. „Als Vorlage speichern“ gleich offen |
| `-demoFocus YES` | Schreibmarke in der Schreibfläche (iPhone/iPad; z. B. Platzhalter und Schreibmarke im leeren Text prüfen) |
| `-demoNotesFocus YES` | mit `-demoNotes`/`-demoDump`: Schreibmarke im Gedanken-Feld der Notizen (Platzverteilung Notizen/Schreibfläche bei offener Tastatur) |
| `-demoAppearance light\|dark` | Hell- bzw. Dunkelmodus nur für die App (z. B. Mac-Screenshots, ohne das System umzustellen) |
| `-demoTheme papier\|weiss\|stein` | Grund der Darstellung (Theme), wird nicht gespeichert |
| `-demoAccent braun\|blau\|gruen\|bordeaux\|pflaume\|graphit` | Akzentfarbe, wird nicht gespeichert – mit `-demoTheme` jede Kombination prüfen (`Design/Themes`) |
| `-duoDebug YES` | zeigt den gemessenen Falz an |

```bash
xcrun simctl launch <udid> de.patrickrathjen.kopfstimme -demo YES -demoOpen YES
```

