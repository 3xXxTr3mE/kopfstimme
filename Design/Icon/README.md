# Kopfstimme – App-Icon

Konzept: Kopf im Profil (Blick nach rechts) aus Glas, darin eine Schallwelle aus vier runden Balken.
Die Kopfstimme ist die eigene Stimme, die im Kopf klingt.

## Dateien

| Datei | Zweck |
|---|---|
| `layers/background.svg` | Verlauf Blau → Violett, randabfallend (das System maskiert die Ecken) |
| `layers/head.svg` | Kopf-Silhouette, Pfad-ID `head`, Weiß mit 32 % Deckkraft |
| `layers/wave.svg` | 4 Balken, Gruppen-ID `wave`, deckendes Weiß |
| `variant-{light,dark,tinted}.svg` | Kompositionen (Glaskante, Schatten, Glow). Beziehen die Formen per `<use href="layers/…#id">` |
| `AppIcon-1024.png`, `AppIcon-dark-1024.png`, `AppIcon-tinted-1024.png` | gerenderte Varianten, deckend, ohne Alpha |
| `preview.png` | Vorschau 1024/180/120/58 px mit Squircle-Maske (Hell, Dunkel, Tinted) |
| `mask-squircle.svg` | Superellipse, nur für die Vorschau |
| `Kopfstimme.icon/` | Icon-Composer-Paket (Liquid Glass, Xcode 26) |

Neu rendern (nach jeder Änderung an den SVGs):

```sh
scripts/render-icon.sh
```

Das Skript schreibt außerdem `App/Resources/Assets.xcassets/AppIcon.appiconset/` (iOS 1024 any/dark/tinted
und macOS 16–512 @1x/@2x im 824er Rundrechteck mit Schatten) und kopiert die Ebenen nach
`Kopfstimme.icon/Assets/`. Dort ist der Kopf voll deckend, weil Icon Composer die Transparenz selbst steuert.

## Farben

| Name | Hell | Dunkel |
|---|---|---|
| Hintergrund-Verlauf | `#3D7BFA` → `#6A5CF6` → `#8E46F0` | `#2A1640` → `#0C0812` |
| AccentColor | `#6E4BF2` | `#A08BFF` |
| BrandViolet | `#7B5CFA` | `#A08BFF` |
| BrandCoral | `#FF6B5B` | `#FF8A7A` |
| Welle (Dunkel) | Verlauf `#B49BFF` → `#C77DFF` → `#FF7A66` | |

## Feinschliff in Icon Composer

1. Auf dem Mac `Kopfstimme.icon` doppelklicken (oder Xcode 26 → Open Developer Tool → Icon Composer → Datei öffnen).
2. Aufbau: Hintergrund ist ein Verlaufs-Fill auf Dokumentebene (mit Dark-Variante). Gruppe „Welle“ liegt oben,
   Gruppe „Kopf“ darunter. Beide Ebenen haben Liquid Glass aktiviert.
3. Zum Anpassen eine Gruppe auswählen und rechts Translucency, Shadow, Specular und Blur einstellen.
   Oben zwischen Default / Dark / Mono umschalten und die Vorschau für iPhone, iPad und Mac prüfen.
4. Speichern. Wer die SVGs ändert, muss danach `scripts/render-icon.sh` laufen lassen, damit die Assets synchron bleiben.

## Auf das .icon-Paket umstellen

Im Moment nutzt das Target `AppIcon` aus dem Asset-Katalog. So wechselst du:

1. `Design/Icon/Kopfstimme.icon` nach `App/Resources/AppIcon.icon` kopieren. Der Dateiname ohne Endung muss dem Icon-Namen entsprechen.
2. `AppIcon.appiconset` aus `Assets.xcassets` entfernen, sonst gibt es zwei Icons mit demselben Namen.
   AccentColor und die Brand-Farben bleiben im Katalog.
3. `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon` in `project.yml` bleibt unverändert. Dann `make project`.
   Xcode 26 kompiliert das `.icon` und erzeugt für ältere Systeme selbst Fallback-Bitmaps.

Hinweis: Das `icon.json` ist von Hand geschrieben. Es folgt echten Icon-Composer-Exporten
(`linear-gradient`/`orientation`, `fill-specializations`, `glass`, `translucency`, `shadow`, `supported-platforms`;
die erste Gruppe im Array liegt oben). Ein Mal in Icon Composer öffnen und speichern normalisiert die Datei.
