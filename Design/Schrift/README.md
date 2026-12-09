# Hausschrift: Alegreya + Alegreya Sans

Stand 09.12.2026. Ersetzt Gotham (kommerziell, Desktop-Lizenz erlaubt kein Einbetten in Apps).

## Anforderungen

1. **Frei einbettbar**: SIL Open Font License, damit App Store und TestFlight lizenzrechtlich sauber sind.
2. **Langer Fließtext auf Deutsch**: Umlaute, ß, „deutsche“ Anführungszeichen, gute Lesbarkeit bei 16–20 pt.
3. **Charakter passend zu „Kopf auf Papier“**: Tinte, Papier, Handschrift statt Tech-Grotesk.
4. **Ganze Familie**: mehrere Gewichte mit echten Kursiven, damit nichts synthetisch fett oder schräg gerechnet wird.
5. **Nicht die üblichen KI-Standardschriften** wie Inter, Geist, Space Grotesk, DM Sans, Manrope, IBM Plex, Fraunces,
   Instrument Serif, Newsreader, Playfair oder JetBrains Mono.

## Kandidaten (`vergleich.png`, erzeugt mit `specimen.py`)

| Schrift | Urteil |
|---|---|
| **Alegreya Sans + Alegreya** | Kalligrafisch, warm, für Literatur gebaut; Serife und Sans aus einer Hand; 7 bzw. 5 Gewichte mit Kursiven. **Gewählt.** |
| Vollkorn | Sehr gute deutsche Textschrift, aber nur Serife; für Knöpfe und Listen zu schwer. |
| Literata | Starke Leseschrift (Google Play Books), Sans-Partner fehlt, wirkt in der Bedienung behäbig. |
| Atkinson Hyperlegible Next | Hervorragend lesbar, aber kühl und technisch, passt nicht zu Papier. |
| Fira Sans | Solide, wirkt aber nach Mozilla/Tech. |
| iA Writer Quattro | Gehört zur Identität einer anderen Schreib-App; halbmonospace wirkt kalt. |

## Regel in der App

- **Dein Text = Alegreya (Serife)**: Editor, Titel des Blatts, Diktat, Bleistift-Vorschläge, Zwischenüberschriften.
- **Claude und Bedienung = Alegreya Sans**: Listen, Knöpfe, Leisten, „Claude fragt“-Karten, Randnotizen.

So erkennt man auf einen Blick, was von dir stammt und was von Claude.

Alegreya hat eine kleine x-Höhe (0,46 em statt 0,51 em bei SF). Die Grundgrößen in `Hausschrift.size(for:)` liegen deshalb
etwa 10 % über denen der Systemschrift.

## Dateien

Alegreya Sans kommt als statische TTF aus `google/fonts`. Alegreya gibt es dort nur als variable Schrift; die statischen
Schnitte wurden mit `fonttools varLib.instancer` erzeugt (wght 400/500/700/800/900, je auch kursiv) und tragen die
PostScript-Namen `Alegreya-<Schnitt>`. Einen SemiBold-Schnitt gibt es nicht, `semibold` wird zu Bold.
