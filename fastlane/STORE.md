# App Store Connect per fastlane

Store-Texte, Werbetext und Screenshots werden aus diesem Ordner nach App Store
Connect hochgeladen, nicht von Hand eingetragen. Die Lanes stehen in
`fastlane/Storefile`. Diese Datei ist in allen Projekten gleich; Vorlage ist
Gridium (`Docs/AppStoreConnect-fastlane.md`). Kein Lane lädt einen Build hoch
oder reicht zur Prüfung ein.

| Befehl | Wirkung |
| --- | --- |
| `fastlane store_check` | Prüft die Zeichenlimits in `fastlane/metadata*/` (ohne Anmeldung) |
| `fastlane store_pull [live:true]` | Lädt den Stand aus App Store Connect nach `fastlane/asc-stand/<ios\|osx>/` (gitignored), Standard: Version in Bearbeitung |
| `fastlane store_metadata [version:x.y] [platform:ios\|osx]` | Lädt die Texte hoch; mit `version:` wird die Version bei Bedarf angelegt |
| `fastlane store_promo` | Lädt nur den Werbetext hoch, auch für die Live-Version |
| `fastlane store_screenshots [version:x.y] [platform:ios\|osx]` | **Ersetzt** die Screenshots aus `fastlane/screenshots/<locale>/` (macOS: `screenshots-macos/`). Hängende Bilder werden neu geladen, Sätze nach Dateinamen sortiert |

**Quelle der Texte** ist `fastlane/metadata/<locale>/` (macOS:
`fastlane/metadata-macos/`), z. B. `de-DE/description.txt`. Felder: `name`
(30), `subtitle` (30), `promotional_text` (170), `description` (4000),
`keywords` (100), `release_notes` (4000), dazu URLs. Ein Feld ohne Datei
fasst fastlane nicht an. Neue Sprache = neuer Ordner (z. B. `en-US/`).
Ausgangsstand ist der Inhalt von App Store Connect vom 2026-11-12.

Review-Kontakt, Demo-Zugang und Händlerangaben liegen bewusst nicht im Repo
(gitignored) und werden in App Store Connect gepflegt.

**Anmeldung:** Team-API-Schlüssel `~/.appstoreconnect/api_key.json` (Felder
`key_id`, `issuer_id`, `key` = Inhalt der `.p8`), anderer Pfad über
`ASC_API_KEY_PATH`.

Ablauf bei einer neuen Version: Texte in `fastlane/metadata/` ändern (vor allem
`release_notes.txt`), `fastlane store_metadata version:x.y`, Build über Xcode
hochladen, in App Store Connect einreichen.
