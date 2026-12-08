# Kopfstimme neu: Schreibfläche mit Co-Autor

Stand: 08.12.2026 · Branch `umbau-schreibflaeche` (abgezweigt von `ausbau-2026-11`)

## Warum

Nach dem Ausbau (Lesbarkeit, Verlauf, Teaser, interne Links, Vorlagen, Kommentare) kann Kopfstimme viel – aber das
Schreiben selbst geht unter: sechs Bereiche, ein sechsstufiger Assistent, Funktionen verteilt über Feinschliff,
Details und mehrere Menüs. Kopfstimme wird deshalb umgebaut: **weniger Oberfläche, mehr Schreiben.**

## Leitsätze

1. **Der Text gehört dir.** Claude ist Co-Autor, nicht Ghostwriter: Du schreibst oder sprichst, Claude ordnet,
   fragt nach, ergänzt und poliert – und ändert nie etwas, ohne dass du es übernimmst.
2. **Schreiben ist die Mitte.** Die App öffnet direkt im Text. Verwaltung ist einen Schritt entfernt, nie im Weg.
3. **Werkzeuge nach Zusammenhang.** Alles, was funktioniert, bleibt – es erscheint dort, wo es gebraucht wird.
4. **Für Patrick und kopfnotiz.de.** WordPress bleibt das einzige Ziel. Nicht für fremde Blogger optimieren.
5. **iPhone zuerst.** Kurze Schreibmomente unterwegs, Diktat, Fotos. iPad und Mac erweitern für Feinschliff
   und lange Sitzungen.

## Entscheidungen

| # | Thema | Entscheidung |
|---|---|---|
| 1 | Problem | Die App ist überladen. |
| 2 | Rolle von Claude | Co-Autor. „Ganz schreiben“ bleibt als Option, ist aber nicht mehr der Regelfall. |
| 3 | Zielgruppe | Persönliche App für kopfnotiz.de. |
| 4 | Umbau | Produkt und Oberfläche neu; Kit, Clients, Stil-Engine, Analysen und SwiftData-Modell bleiben. |
| 5 | Ziel | Nur WordPress. Teilen/Teaser decken den Rest ab. |
| 6 | Mittelpunkt | Die App öffnet in der Schreibfläche (zuletzt bearbeiteter Text oder leeres Blatt). |
| 7 | Ideen + Entwürfe | Eine Liste „Texte“. Eine Idee ist ein sehr früher Text. |
| 8 | Ablauf | Kein Assistent mehr. Freier Editor plus Claude-Aktionen. Fotos und Links direkt im Text. |
| 9 | Werkzeuge | Bleiben im Code, verschwinden aus der ersten Ebene, erscheinen kontextbezogen. |
| 10 | Hauptgerät | iPhone zuerst. |
| 11 | Diktat | Gleichwertig zum Tippen; großer Mikrofon-Knopf in der Schreibfläche. |
| 12 | Navigation iPhone | Keine Tab-Leiste. Links „Texte“, rechts „Prüfen“ und „Veröffentlichen“. Einstellungen über die Liste. iPad/Mac: Liste als Seitenleiste. |
| 13 | Redaktionsplan | Kein eigener Bereich: Umschalter Liste ⇄ Kalender in „Texte“. Erinnerungen bleiben. |
| 14 | Stil-Dossier | In die Einstellungen als „Deine Stimme“. |
| 15 | Claude-Leiste | Schwebende Glas-Leiste: Mikrofon, Ordnen, Weiter, Nachfragen, Polieren; „Ganz schreiben“ im Mehr-Menü. Mit Markierung wirkt eine Aktion nur darauf. |
| 16 | Änderungen | Immer als Vorschlag mit farbigem Vergleich; Übernehmen/Verwerfen, auch absatzweise. |
| 17 | Veröffentlichen | Ein Blatt: Prüfen oben, Angaben darunter, Aktionen unten, danach Teaser. |
| 18 | Briefing | Einklappbarer Bereich „Notizen zum Text“ über dem Text; Claude liest ihn bei jeder Aktion mit. Datenmodell unverändert. |
| 19 | Reifestufen | Automatisch: Notiz → In Arbeit → Bereit → Geplant → Online. |
| 20 | Kommentare | Hinweiszeile oben in der Liste (nur wenn welche warten) und Plakette an Online-Texten; öffnet die bestehende Inbox als Blatt. |
| 21 | Nachfragen | 2–4 Fragekarten an der passenden Stelle; Antwort per Diktat/Tippen wird als Vorschlag eingebaut. |
| 22 | Diktat-Technik | Spracherkennung auf dem Gerät; nur Text geht an Claude. |
| 23 | Editor | Markdown bleibt Speicherformat; formatierte Darstellung als letzter Abschnitt, Rückfall: Umschalter Text/Vorschau. |
| 24 | Vorgehen | Dieses Dokument, dann Abschnitte mit je einem TestFlight-Build. |
| 25 | Alte Oberfläche | Wird gelöscht (Assistent, Ideen-Inbox, Plan-Tab, Stil-Bereich); Weiterlebendes zieht um. |

Übernommene Standards: Tastenkürzel ⌘1–⌘4 für die Claude-Aktionen auf dem Mac (auch im Menü), Modelle wie bisher
(Sonnet für Text, Haiku für Metadaten/Kommentare, Opus für den Faktencheck), Onboarding mit denselben drei Schritten.
Weiterhin gilt: Veröffentlicht wird nur auf deinen Tipp, Geheimnisse nur im Schlüsselbund, keine neuen CloudKit-Felder.

## Die Oberfläche

### iPhone

```
┌───────────────────────────────┐
│ ‹ Texte            Prüfen  ⇪  │   ⇪ = Veröffentlichen, „…“ = Mehr
│ ▸ Notizen zum Text            │   eingeklappt: Thema · Stimmung · 2 Links
│                               │
│ Titel                         │
│ Der Text, den du schreibst …  │
│ ░░ Vorschlag von Claude ░░    │   farbig, Übernehmen / Verwerfen
│ ┌ Wie hat das gerochen? ────┐ │   Fragekarte (Nachfragen)
│ └ 🎙 antworten · ✕ ─────────┘ │
│  ╭─────────────────────────╮  │
│  │ 🎙 Ordnen Weiter Fragen ✨ │  │   Claude-Leiste (Glas) über der Tastatur
│  ╰─────────────────────────╯  │
└───────────────────────────────┘
```

- **Texte** (Liste): oben ggf. „3 Kommentare warten“, darunter alle Texte nach Reifestufe, Suche, Umschalter
  Liste ⇄ Kalender, „+“ für ein leeres Blatt (gedrückt halten: aus Vorlage), Zahnrad für Einstellungen.
- **Leeres Blatt:** Fokus im Text, Mikrofon prominent, darunter dezent die Vorlagen.
- **Prüfen:** Lesbarkeit, interne Links, Faktencheck, Stil-Hinweise – ein Blatt, auch aus „Veröffentlichen“ erreichbar.
- **Veröffentlichen:** Prüf-Zusammenfassung → Titel (Vorschläge), Auszug, Tags, Kategorie, SEO, Beitragsbild,
  Newsletter, Mastodon, Zeitpunkt → *Als Entwurf senden* · *Planen* · *Veröffentlichen* (immer mit Bestätigung).
  Nach dem Erscheinen: Teaser schreiben.
- Mehr-Menü „…“ eines Textes: Verlauf, Teilen/Export, Teaser, Als Vorlage speichern, Löschen.

### iPad und Mac

Zwei Spalten: Liste als Seitenleiste, Schreibfläche rechts. Auf dem Mac zusätzlich Menü „Claude“ mit den Aktionen
(⌘1 Ordnen, ⌘2 Weiter, ⌘3 Nachfragen, ⌘4 Polieren) und Diktat. Prüfen und Veröffentlichen als Blätter.
iPhone Duo folgt dem bestehenden `DuoLayout` (aufgeklappt = zwei Spalten).

## Claude als Co-Autor

| Aktion | Was passiert | Wirkt auf |
|---|---|---|
| **Ordnen** | Bringt deinen Text in eine Reihenfolge mit Absätzen und Zwischenüberschriften, ohne deine Formulierungen umzuschreiben. Lose Notizen werden zu einem Gerüst. | Markierung oder ganzer Text |
| **Weiter** | Schreibt ab der Schreibmarke 1–3 Absätze in deinem Stil weiter, anhand von Notizen und bisherigem Text. | Schreibmarke |
| **Nachfragen** | 2–4 Fragen zu Stellen, an denen Erleben, Details oder Haltung fehlen; erscheinen als Karten an der Stelle. | Markierung oder ganzer Text |
| **Polieren** | Sprache glätten, Wiederholungen und Füllwörter raus, Rhythmus – Inhalt und Stimme bleiben. | Markierung oder ganzer Text |
| **Ganz schreiben** | Der bisherige Ghostwriter-Weg aus den Notizen (Mehr-Menü der Leiste). | ganzer Text |
| **Diktat** | Sprechen → Text auf dem Gerät → Claude fügt das Gesagte an passender Stelle ein. | Schreibmarke/Text |

**Vorschläge:** Jede Aktion erzeugt einen Vorschlag, der als Wort-Vergleich erscheint (eingefügt grün, entfernt rot
durchgestrichen). Pro Absatz Übernehmen/Verwerfen, oben „Alle übernehmen“ / „Verwerfen“. Solange ein Vorschlag offen
ist, ist der Text gesperrt. Jede Übernahme sichert vorher eine Fassung im Verlauf.

**Kontext für Claude:** Stil-Dossier (gecacht), Notizen zum Text, der aktuelle Text und ggf. die Markierung.
Kosten wie bisher je Aufruf in `costUSD`.

## Reifestufen (automatisch, nie gespeichert)

| Stufe | Regel |
|---|---|
| Online | WordPress-Status veröffentlicht |
| Geplant | in WordPress geplant oder im Plan vorgemerkt |
| Bereit | Titel vorhanden und Text ≥ 300 Wörter, oder bereits als WordPress-Entwurf angelegt |
| In Arbeit | Text ≥ 80 Wörter |
| Notiz | alles darunter |

## Daten und Migration

- **Keine neuen oder geänderten CloudKit-Felder.** Der Text ist `markdown`; „Notizen zum Text“ sind die bisherigen
  Briefing-Felder (`topic`, `notes`, `personalMoment`, Stimmung, Länge, `linksText`, `category`, `thoughts`).
- `phaseRaw` bleibt für WordPress-Zustände und den Schreibvorgang maßgeblich; die Reifestufe wird abgeleitet.
- Alte Entwürfe in den Phasen Idee/Gedanken/Gliederung öffnen in der Schreibfläche: Text leer, Notizen gefüllt,
  oben das Angebot „Aus Notizen anfangen“ (Ordnen bzw. Ganz schreiben). Eine Gliederung erscheint in den Notizen.
- Vorschläge, Fragekarten und Prüfergebnisse sind flüchtig bzw. lokal (wie Verlauf und Vorlagen).

## Was wohin zieht

| Heute | Neu |
|---|---|
| Entwürfe + Ideen | Liste „Texte“ |
| Plan | Kalender-Ansicht in „Texte“ |
| Stil | Einstellungen → Deine Stimme |
| Kommentare | Hinweiszeile + Blatt |
| Briefing, Material, Gliederung | Notizen zum Text; Fotos/Links im Text |
| Feinschliff + Details/Inspector | Schreibfläche, Prüfen, Veröffentlichen |
| Lesbarkeit, interne Links | Prüfen |
| Teaser | Veröffentlichen (danach) und Mehr-Menü |
| Vorlagen | Leeres Blatt, „+“ gedrückt halten, Einstellungen |
| Verlauf, Export, Als Vorlage speichern | Mehr-Menü des Textes |

## Bauabschnitte

Jeder Abschnitt: ECC-Pipeline (Plan → TDD im Kit → Umsetzung → Swift- und ggf. Security-Review) → Builds iOS,
macOS, iOS Release → Commit, Push, TestFlight iOS + Mac. Nie zur Prüfung einreichen.

1. **Navigation und Liste** – ohne Tabs, Liste „Texte“ mit Reifestufen, Kalender-Umschalter, Kommentar-Hinweis,
   Einstellungen mit „Deine Stimme“; jeder Text öffnet in der Schreibfläche.
2. **Schreibfläche mit Claude-Leiste und Vorschlägen** – Notizen zum Text, Ordnen/Weiter/Polieren/Ganz schreiben,
   Vorschlags-Ansicht mit absatzweisem Übernehmen.
3. **Diktat und Nachfragen** – Mikrofon in der Leiste, Einbauen des Gesprochenen, Fragekarten.
4. **Prüfen und Veröffentlichen** – die beiden Blätter, Teaser danach, alter Inspector entfällt.
5. **Formatierter Editor** – Markdown formatiert anzeigen; Rückfall: Umschalter Text/Vorschau. **Umgesetzt (08.12.):** Editor formatiert live (`MarkdownSpans` im Kit), Markdown-Zeichen bleiben gedämpft sichtbar; Umschalter entfernt, Vorschau über „…“ bzw. ⌥⌘P mit „Zurück zum Text“.

## Design (entschieden 08.12.2026)

Designleinwand: https://claude.ai/artifact/BjUpRFQShQAN9Qpi9MtCgz (Richtungen A–F, „Mischung“ ist gewählt).

- **iPhone = „Mischung“:** Grundton *Papier* – warmes Papier (`#F7F3EA`, Fläche/Karten `#FFFAF0`, Linien `#E6DCCB`),
  Tinte `#2A2520`, Akzent Braun `#8A5A2B` (dunkel `#5E3C1B`), Markierung `#EAD9B8`, Entfernt `#B5523B`.
  Fließtext und Titel in einer Serifenschrift (System: New York), Bedienelemente in SF Pro. Dunkelmodus als
  abgeleitete Variante (dunkles Papier, gleicher Akzent aufgehellt).
  - Claude spricht über **Karten zwischen den Absätzen** (Fragen: kursiv, „Erzählen · Tippen · Später“; Weiter-Vorschlag:
    Text in der Karte, „Übernehmen · Anders · Weg“).
  - **Ordnen/Polieren** zeigen Änderungen wie Bleistift im Text (durchgestrichen + hinterlegt), dazu eine dunkle
    Kapsel „N Änderungen · Alle übernehmen“ über der Claude-Leiste; einzelne Absätze per Tipp übernehmen/verwerfen.
  - **Diktat:** helles Blatt von unten mit Live-Text, Pegel und großer Kugel (Braun); Ende = Claude baut ein (Vorschlag).
  - **Texte:** Schreibtisch-Liste mit Karten-Zeilen, Gruppen nach Reifestufe, „Online“ eingeklappt, oben nur Wartendes.
  - **Veröffentlichen:** Blatt mit Prüf-Chips oben, Angaben als gruppierte Zeilen, unten „Veröffentlichen …“ groß,
    „Planen …“ und „Als Entwurf senden“ daneben.
- **iPad/Mac = „Werkbank“:** drei Zonen – Texte (Seitenleiste), Manuskript (Lesebreite ≤ 620 pt, Claude-Leiste mit
  Kürzeln ⌘1–⌘4), **„Claude am Rand“** (Inspector-Spalte) mit Fragen, Vorschlägen und Prüfen. Auf dem iPhone Duo
  aufgeklappt: Texte | Manuskript (Rand als Blatt).
- **„Faden“** (Gesprächsmodus) kommt später als Modus für das leere Blatt; **„Stapel“** ist zurückgestellt.
- Liquid Glass bleibt der Steuerungsebene vorbehalten (Leiste, Knöpfe, Kapseln); Inhalte sind Papier.

## Aufgabenplan (ECC)

Größe: *large* (quer durch App und Kit, neue Kit-API). Runden mit parallelen Arbeitskopien, danach Merge, Review,
Builds, TestFlight.

**Runde 1 (parallel)**
- **K – Co-Autor-Kern im Kit** (TDD): `CoAuthor`-Aufgaben in `StyleEngine` (Ordnen, Weiter (gestreamt), Polieren,
  Nachfragen mit wörtlichem Anker, Einbauen von Diktat/Antworten) mit Prompts und JSON-Schema;
  `SuggestionReview` (Vorschlag in absatzweise Änderungsblöcke zerlegen, beliebige Teilmenge übernehmen:
  alle = Vorschlag, keine = Original); `TextQuestion.anchorRange(in:)`.
- **A1 – Navigation und Liste**: `Maturity` im Kit (TDD); Wurzel ohne Tabs (iPhone: Liste → Schreibfläche, Start im
  zuletzt bearbeiteten Text; iPad/Mac: zwei Spalten); eine Liste „Texte“ mit Reifestufen, Suche, Liste ⇄ Kalender,
  Kommentar-Hinweis, „+“ (gedrückt: Vorlage), Einstellungen inkl. „Deine Stimme“; jeder Text öffnet im Editor mit
  „Notizen zum Text“ (Gedanken, Thema, Moment, Stimmung, Länge, Links, Kategorie, Fotos/PDFs, Rückfragen) und
  „Aus Notizen anfangen“; Mehr-Menü „…“; neue Texte und Schnellerfassung schreiben in `markdown`; Assistent,
  Gliederungs-Editor, Ideen-Inbox, Plan-Tab und Stil-Bereich entfallen.

**Runde 2 (parallel)**
- **A2+A3 – Claude-Leiste, Vorschläge, Diktat, Nachfragen** (nutzt K).
- **A4 – Prüfen und Veröffentlichen** (Blätter aus dem Inspector gelöst; Inspector entfällt).

**Runde 3**
- **A5 – Formatierter Editor** (Rückfall: Umschalter).

Nach jeder Runde: Swift-Review (+ Security-Review bei Netz/Eingaben), Fixes, Builds iOS/macOS/iOS-Release,
Commit, Push, TestFlight iOS + Mac.
