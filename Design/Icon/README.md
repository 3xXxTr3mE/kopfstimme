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

## Rendern

```sh
ICTOOL="/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
"$ICTOOL" App/Icon/AppIcon.icon --export-image --output-file AppIcon-1024.png \
  --platform iOS --rendition Default --width 1024 --height 1024 --scale 1   # auch Dark, TintedLight, ClearLight
```

Nach Änderungen in Icon Composer die Datei in `Design/Icon/Kopfstimme.icon` und `App/Icon/AppIcon.icon` gleich halten.
