# Kopfstimme – Hinweise für Claude

Native App (iPhone, iPad, Mac) von Patrick Rathjen: schreibt Blogposts in der Stimme der Bloggerin bzw. des Bloggers
(entstanden für kopfnotiz.de) mit der Claude API und legt sie als Entwurf in WordPress an. In App Store Connect angelegt (`de.patrickrathjen.kopfstimme`,
Team NDR7H3272X); Store-Texte per fastlane (`fastlane/STORE.md`). Nie automatisch zur Prüfung einreichen.

## Aufbau
- `project.yml` → XcodeGen erzeugt `Kopfstimme.xcodeproj` (`make project`). Das .xcodeproj wird nicht committet.
- `Packages/KopfstimmeKit` – plattformunabhängige Logik (nur Foundation): Claude-Client, WordPress-Client,
  Markdown→Gutenberg, Stil-Engine. Öffentliche API ist in `docs/CONTRACT.md` festgelegt.
- `App/Sources` – SwiftUI-App (Liquid Glass, SwiftData + CloudKit, Keychain).
- `App/Icon/AppIcon.icon` – App-Icon (Icon Composer), Doku und Konzepte in `Design/Icon`, `make icon` rendert PNGs.
- Themes (Grund Papier/Weiß/Stein × 6 Akzente, je hell/dunkel): Farben nur über `Paper.*` (lesen `ThemeStore`, `Components/Theme.swift`), nie feste Farben fürs Erscheinungsbild; Werte in `Design/Themes/palette.py`, `python3 Design/Themes/gen.py` prüft Kontraste und erzeugt `ThemePalettes.swift`. App-Icon-Varianten (`App/Icon/AppIcon<Name>.icon`, nur iOS/iPadOS) aus `Design/Icon/Varianten-2026-12/gen.py`.
- Schrift: Alegreya-Familie (SIL OFL, `App/Resources/Fonts` samt `OFL-*.txt`, `Components/Hausschrift.swift`). Regel: eigener Text des Nutzers in der Serife (`.serif(...)`, `Paper.body`, `Paper.title`), Bedienung und Claude in Alegreya Sans (`.sans(...)`, `Paper.claude`). Echte Schnitte über das `weight:`/`italic:`-Argument, nie `.bold()`/`.italic()`. Vorschau (WKWebView) bleibt Systemschrift. Analyse: `Design/Schrift/README.md`.

## Regeln
- iPhone Duo: Layouts über `DuoLayout.swift` (Falz messen, nie nach Gerätemodell); Demo-Startargumente siehe README.
- Prompts sind persona-neutral (Autor/Blog kommen aus WordPress) – keine festen Namen in `Prompts.swift`.
- Swift 6, strict concurrency, iOS/macOS 26. Keine Fremd-Abhängigkeiten.
- Liquid Glass nur für die Steuerebene (Toolbars, schwebende Buttons), nie für Inhalt. Systemkomponenten bevorzugen.
- Geheimnisse (Claude-Key, WordPress-App-Passwort) nur im Schlüsselbund.
- Die App veröffentlicht nie ohne ausdrücklichen Tipp des Nutzers. Standard ist `status: draft`.
- UI-Texte deutsch, Du-Form, locker.
- Nach Änderungen: CI (`.github/workflows/build.yml`) muss für iOS und macOS grün sein.

## Agents in diesem Repo
Siehe `.claude/agents/`: `kit-engineer`, `swiftui-glass`, `macos-platform`, `style-prompter`, `flow-tester`, `ui-auditor`, `reviewer`.
