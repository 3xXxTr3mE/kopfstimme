# Kopfstimme zu TestFlight hochladen

Der Upload läuft über **fastlane** auf einem macOS-Runner von GitHub Actions (Xcode 26). Signiert wird
automatisch über einen App-Store-Connect-API-Schlüssel – keine Zertifikate im Repo. Die App landet nur in
TestFlight (interne Tests), nicht im App Store.

## Einmalige Einrichtung (ca. 10 Minuten)

### 1. API-Schlüssel anlegen
App Store Connect → **Benutzer und Zugriff → Integrationen → App Store Connect API → Teamschlüssel** → „+“
- Name: `Kopfstimme fastlane`, Zugriff: **Admin** (nötig für automatische Signierung)
- `.p8` herunterladen (geht nur einmal!), **Key-ID** und **Issuer-ID** notieren.

### 2. Secrets im GitHub-Repo hinterlegen
github.com/3xXxTr3mE/kopfstimme → **Settings → Secrets and variables → Actions → New repository secret**

| Name | Inhalt |
| --- | --- |
| `ASC_KEY_ID` | Key-ID, z. B. `AB12CD34EF` |
| `ASC_ISSUER_ID` | Issuer-ID (UUID) |
| `ASC_KEY_P8_BASE64` | Terminal: `base64 -i AuthKey_AB12CD34EF.p8 \| pbcopy`, dann einfügen |
| `TEAM_ID` | 10-stellige Team-ID (developer.apple.com → Membership) |

Die Werte nie in Chats, Issues oder Commits einfügen.

### 3. Bundle-ID registrieren und App anlegen
1. GitHub → **Actions → TestFlight → Run workflow**, Haken bei **„Bundle-ID vorher registrieren“**, Plattform `ios`.
   (Der erste Lauf registriert `de.patrickrathjen.kopfstimme`; der Upload schlägt fehl, solange die App in App Store Connect fehlt – das ist ok.)
2. App Store Connect → **Apps → „+“ → Neue App**: Plattformen iOS + macOS, Name `Kopfstimme`
   (falls vergeben: `Kopfstimme – Blog`), Sprache Deutsch, Bundle-ID `de.patrickrathjen.kopfstimme`, SKU `kopfstimme`.
3. Optional in developer.apple.com → Identifiers → `de.patrickrathjen.kopfstimme`: iCloud (CloudKit, Container
   `iCloud.de.patrickrathjen.kopfstimme`) und Push Notifications aktivieren. Xcode erledigt das beim Signieren meist selbst.

## Hochladen
GitHub → **Actions → TestFlight → Run workflow** → Plattform `ios`, `mac` oder `beide`.
Nach 10–20 Minuten Verarbeitung erscheint der Build in TestFlight. Dich selbst als internen Tester hinzufügen,
TestFlight-App auf iPhone/iPad/Mac öffnen, installieren.

Die Build-Nummer ergibt sich aus der Lauf-Nummer, die Version steht in `project.yml` (`MARKETING_VERSION`).

## Lokal (empfohlen auf dem Mac)
```bash
fastlane ios beta    # iPhone/iPad
fastlane mac beta    # Mac
```
- Anmeldung automatisch über den Team-API-Schlüssel `~/.appstoreconnect/api_key.json` (kein `.env` nötig), Team NDR7H3272X.
- Signiert wird mit dem in Xcode angemeldeten Account (automatische Signierung inkl. iCloud-Container) – der
  Team-API-Schlüssel hat keine Rechte für Cloud-Signierung. Hochgeladen wird über den API-Schlüssel.
- Build-Nummer = letzte TestFlight-Nummer der Plattform + 1, Version aus `project.yml` (`MARKETING_VERSION`).
- Hochgeladen wird lokal (iOS und Mac) über `xcodebuild -exportArchive` mit dem in Xcode angemeldeten Account.
  Ist der API-Schlüssel ungültig, die Build-Nummer vorgeben: `BUILD_NUMBER=2026113002 fastlane ios beta`
  (muss höher sein als die letzte; am 30.11.2026 wurde 2026113001 für iOS und Mac hochgeladen).
- Store-Texte separat: `fastlane store_metadata` (siehe `fastlane/STORE.md`). Nie automatisch zur Prüfung einreichen.

## iCloud-Sync (CloudKit-Schema)
TestFlight- und App-Store-Builds synchronisieren über die **Production**-Umgebung von CloudKit. Nach jeder
Modelländerung (neue Felder in `Draft`, `DraftAttachment`, `StyleProfile`):
1. Mac-Debug-Build einmal mit `-initCloudKitSchema YES` starten (legt das Development-Schema an, siehe
   `App/Sources/Services/CloudKitSchema.swift`).
2. https://icloud.developer.apple.com → Container `iCloud.de.patrickrathjen.kopfstimme` → „Deploy Schema Changes…“.
Schemaänderungen nur additiv, Production-Felder lassen sich nicht mehr löschen.

Neu seit Ausbau 2026-11 (vor dem nächsten TestFlight-Build deployen), alle optional bzw. mit Standardwert:
- `Draft.wpSiteHost` (String?) – zu welchem Blog `wpPostID` und Medien-IDs gehören
- `Draft.writingDeviceID` (String?) – welches Gerät gerade schreibt (Start-Reparatur)
- `Draft.thoughts` (String, "") – „Kopf ausleeren“: lose Gedanken
- `Draft.thoughtsUpdatedAt` (Date?) – zuletzt an den Gedanken geändert
- `Draft.thoughtsExtractedAt` (Date?) – zuletzt sortiert
- `Draft.extractionData` (Data?) – letztes Sortier-Ergebnis inkl. offener Rückfragen (JSON)
- `Draft.briefingUserFieldsRaw` (String, "") – von dir gesetzte Briefing-Felder (Stimmung, Länge, Herkunft der Notizen), die Sortieren nie überschreibt

