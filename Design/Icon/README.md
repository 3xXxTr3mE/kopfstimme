# Kopfstimme – App-Icon

**Kopf auf Papier** (seit 08.12.2026): Ein Kopf im Profil in Tinten-Braun auf warmem Papier, darin eine Schallwelle
aus vier hellen Balken – die eigene Stimme im Kopf. Passt zum „Papier“-Look der Schreibfläche
(siehe `docs/KONZEPT-SCHREIBFLAECHE.md` → Design).

Ausgewählt aus zehn Konzepten (`Konzepte-2026-12/uebersicht.png`, oben hell, darunter dunkel; Generator `gen.py`):
Feder, Sprechblase, **Kopf auf Papier**, Anführungszeichen, Blatt mit Welle, Stimm-Kugel, Schreibmarke mit Klang,
Randnotiz, Tintentropfen, Kopf mit Feder. Begründung: stärkste Verbindung zum Namen, bei 60 px noch klar lesbar,
funktioniert hell, dunkel, getönt und „Clear“.

## Dateien

| Datei | Zweck |
|---|---|
| `App/Icon/AppIcon.icon/` | Das Icon, das die App benutzt (Icon Composer, Liquid Glass). Gruppen: „Welle“ oben, „Kopf“ darunter. |
| `Design/Icon/Kopfstimme.icon/` | Kopie zum Bearbeiten in Icon Composer |
| `AppIcon{,-dark,-tinted}-1024.png` | Renderings für Store/Website |
| `Konzepte-2026-12/` | Konzeptübersicht und Generator |
| `Archiv-2026-11/` | Das alte violette Icon (Kopf aus Glas auf Blau→Violett) mit Render-Skript |

## Farben

| | Hell | Dunkel |
|---|---|---|
| Hintergrund | `#FBF7EE` → `#EADCC3` | `#2A241E` → `#15110D` |
| Kopf | `#8A5A2B` | `#D9935A` |
| Welle | `#FFF8EC` | `#FFF8EC` |

## Varianten (12/2026)

Unter **Einstellungen → Darstellung → App-Icon** (nur iPhone/iPad) wählbar, passend zu den Theme-Akzenten
(`Design/Themes`). Jede Variante ist ein eigenes Icon-Composer-Bundle mit Hell/Dunkel/Getönt-Verhalten wie das Original,
nur andere Farben. Übersicht: `Varianten-2026-12/uebersicht.png` (Zeilen: hell, dunkel, getönt).

| Variante | Datei | Hintergrund hell / dunkel | Kopf hell / dunkel | Welle |
|---|---|---|---|---|
| Tintenbraun (Standard) | `App/Icon/AppIcon.icon` | Papier `#FBF7EE→#EADCC3` / `#2A241E→#15110D` | `#8A5A2B` / `#D9935A` | `#FFF8EC` |
| Königsblau | `AppIconBlau.icon` | Papier | `#2A4DB0` / `#8EAAF5` | `#FFF8EC` |
| Tannengrün | `AppIconGruen.icon` | Papier | `#22684A` / `#7CC4A0` | `#FFF8EC` |
| Bordeaux | `AppIconBordeaux.icon` | Papier | `#8C2443` / `#E58CA4` | `#FFF8EC` |
| Graphit auf Weiß | `AppIconGraphit.icon` | `#FFFFFF→#E7E9EC` / `#2B2D31→#131416` | `#434A54` / `#C3CAD3` | `#FFF8EC` |
| Nachtpapier | `AppIconNacht.icon` | `#2A241E→#15110D` (immer) | `#EAD9B8` | `#8A5A2B` |

- `python3 Design/Icon/Varianten-2026-12/gen.py` leitet die Bundles aus `App/Icon/AppIcon.icon` ab, rendert alle
  Varianten (Default/Dark/TintedLight) nach `Varianten-2026-12/` und legt die Vorschaubilder für den Wähler in
  `App/Resources/Assets.xcassets/IconVorschau/` ab. Nach Änderungen am Original erneut ausführen.
- Eingebunden über `project.yml`: jede `.icon`-Datei als Ressource, dazu
  `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES[sdk=iphone*]`. Im Produkt stehen sie in `CFBundleAlternateIcons`
  (Info.plist) und als `AppIcon<Name>` in `Assets.car`.
- Mac: kein Wähler. macOS kennt keine alternativen App-Icons; `NSApplication.applicationIconImage` gälte nur fürs Dock,
  solange die App läuft, und wäre ein flaches Bild statt Liquid Glass.
- Kein Automatismus „Icon folgt dem Akzent“: iOS meldet jeden Icon-Wechsel mit einem Hinweis – das würde bei jedem
  Akzentwechsel stören.

## Rendern

```sh
ICTOOL="/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
"$ICTOOL" App/Icon/AppIcon.icon --export-image --output-file AppIcon-1024.png \
  --platform iOS --rendition Default --width 1024 --height 1024 --scale 1   # auch Dark, TintedLight, ClearLight
```

Nach Änderungen in Icon Composer die Datei in `Design/Icon/Kopfstimme.icon` und `App/Icon/AppIcon.icon` gleich halten.
