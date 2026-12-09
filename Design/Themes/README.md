# Kopfstimme – Themes

Seit 12/2026 lässt sich das Erscheinungsbild unter **Einstellungen → Darstellung** wählen: **Grund × Akzent**,
frei kombinierbar, jeweils mit Hell- und Dunkelvariante (Dunkelmodus folgt dem System).

- **Grund:** Papier (Standard, warmes Papier wie bisher), Weiß (reines Weiß, Karten leicht grau abgesetzt, Tinte fast
  schwarz; dunkel: neutrales Anthrazit), Stein (kühles Hellgrau; dunkel: Schiefer).
- **Akzent:** Tintenbraun (Standard), Königsblau, Tannengrün, Bordeaux, Pflaume, Graphit.

![Übersicht](uebersicht.png)

## Dateien

| Datei | Zweck |
|---|---|
| `palette.py` | Einzige Quelle aller Farbwerte (Grund, Akzent, Durchstreichung) |
| `gen.py` | Prüft die Kontraste, erzeugt `App/Sources/Components/ThemePalettes.swift`, die Tabelle unten und `uebersicht.png` |
| `App/Sources/Components/Theme.swift` | `ThemeGround`, `ThemeAccent`, `ThemeStore` (Auswahl, Speicherung) |
| `App/Sources/Components/PaperTheme.swift` | `Paper.*`-Tokens – lesen die Farben des aktiven Themes |

```sh
python3 Design/Themes/gen.py           # nach Änderungen an palette.py
python3 Design/Themes/gen.py --check   # nur prüfen
```

## Regeln (prüft `gen.py`, bricht sonst ab)

| Paar | Mindestkontrast |
|---|---|
| Akzent auf Grund und Karte (Text in Akzentfarbe) | 4,5:1 |
| Akzent auf Rand (Symbole, große Labels) | 3:1 |
| Akzent kräftig (`accentDeep`) auf Karte | 4,5:1 |
| Schrift auf Akzentfläche (`onAccent`, je Akzent/Modus berechnet: Weiß oder Fast-Schwarz, der kontrastreichere) | 4,5:1 |
| Tinte auf Einfügungs-Hinterlegung (Bleistift) | 4,5:1 |
| Durchgestrichener Text auf Karte | 4,5:1 |
| Tinte auf Karte | 7:1 |
| Zweitrangige Tinte auf Grund und Karte | 4,5:1 |
| Durchstreichung ↔ Akzent | Farbton ≥ 15° auseinander (bei Bordeaux ins Orange gedreht) |

Die Einfügungs-Hinterlegung mischt den Akzent in die Karte (hell 22 %, dunkel 30 %); Papier × Tintenbraun behält
die bisherigen Werte. Statusfarben (Reifestufen, Warnungen) bleiben Systemfarben und hängen nicht am Theme.

## Farbwerte und Kontraste

<!-- tabelle:start -->
| Grund | Akzent | Modus | Grund/Karte | Akzent | auf Grund | auf Karte | OnAccent | Kontrast | Einfügung | Tinte darauf | Durchstr. | auf Karte |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Papier | Tintenbraun | hell | #F7F3EA / #FFFAF0 | #8A5A2B | 5.30 | 5.64 | #FFFFFF | 5.87 | #EAD9B8 | 10.92 | #B5523B | 4.77 |
| Papier | Tintenbraun | dunkel | #1C1916 / #26221E | #D09B66 | 7.14 | 6.44 | #141210 | 7.62 | #5A4426 | 7.40 | #E08A72 | 6.05 |
| Papier | Königsblau | hell | #F7F3EA / #FFFAF0 | #2A4DB0 | 6.80 | 7.24 | #FFFFFF | 7.54 | #D0D4E2 | 10.26 | #B5523B | 4.77 |
| Papier | Königsblau | dunkel | #1C1916 / #26221E | #8EAAF5 | 7.68 | 6.93 | #141210 | 8.20 | #454B5E | 6.99 | #E08A72 | 6.05 |
| Papier | Tannengrün | hell | #F7F3EA / #FFFAF0 | #22684A | 6.03 | 6.41 | #FFFFFF | 6.67 | #CEDACB | 10.49 | #B5523B | 4.77 |
| Papier | Tannengrün | dunkel | #1C1916 / #26221E | #7CC4A0 | 8.55 | 7.71 | #141210 | 9.13 | #405345 | 6.66 | #E08A72 | 6.05 |
| Papier | Bordeaux | hell | #F7F3EA / #FFFAF0 | #8C2443 | 7.74 | 8.24 | #FFFFFF | 8.58 | #E6CBCA | 9.94 | #A84C0E | 5.45 |
| Papier | Bordeaux | dunkel | #1C1916 / #26221E | #E58CA4 | 7.18 | 6.48 | #141210 | 7.67 | #5F4246 | 7.19 | #F0A060 | 7.45 |
| Papier | Pflaume | hell | #F7F3EA / #FFFAF0 | #6F3A7D | 7.36 | 7.83 | #FFFFFF | 8.15 | #DFD0D7 | 10.22 | #B5523B | 4.77 |
| Papier | Pflaume | dunkel | #1C1916 / #26221E | #C79AD8 | 7.54 | 6.80 | #141210 | 8.05 | #564656 | 7.04 | #E08A72 | 6.05 |
| Papier | Graphit | hell | #F7F3EA / #FFFAF0 | #434A54 | 8.08 | 8.60 | #FFFFFF | 8.95 | #D6D3CE | 10.17 | #B5523B | 4.77 |
| Papier | Graphit | dunkel | #1C1916 / #26221E | #B9C1CC | 9.64 | 8.69 | #141210 | 10.29 | #525252 | 6.30 | #E08A72 | 6.05 |
| Weiß | Tintenbraun | hell | #FFFFFF / #F4F5F7 | #8A5A2B | 5.87 | 5.38 | #FFFFFF | 5.87 | #DDD3CA | 11.92 | #B5523B | 4.55 |
| Weiß | Tintenbraun | dunkel | #1B1B1D / #262628 | #D09B66 | 7.01 | 6.16 | #141210 | 7.62 | #59493B | 7.36 | #E08A72 | 5.79 |
| Weiß | Königsblau | hell | #FFFFFF / #F4F5F7 | #2A4DB0 | 7.54 | 6.91 | #FFFFFF | 7.54 | #C8D0E7 | 11.41 | #B5523B | 4.55 |
| Weiß | Königsblau | dunkel | #1B1B1D / #262628 | #8EAAF5 | 7.55 | 6.63 | #141210 | 8.20 | #454E66 | 7.09 | #E08A72 | 5.79 |
| Weiß | Tannengrün | hell | #FFFFFF / #F4F5F7 | #22684A | 6.67 | 6.12 | #FFFFFF | 6.67 | #C6D6D1 | 11.67 | #B5523B | 4.55 |
| Weiß | Tannengrün | dunkel | #1B1B1D / #262628 | #7CC4A0 | 8.40 | 7.38 | #141210 | 9.13 | #40554C | 6.85 | #E08A72 | 5.79 |
| Weiß | Bordeaux | hell | #FFFFFF / #F4F5F7 | #8C2443 | 8.58 | 7.86 | #FFFFFF | 8.58 | #DDC7CF | 11.00 | #A84C0E | 5.20 |
| Weiß | Bordeaux | dunkel | #1B1B1D / #262628 | #E58CA4 | 7.06 | 6.20 | #141210 | 7.67 | #5F454D | 7.35 | #F0A060 | 7.12 |
| Weiß | Pflaume | hell | #FFFFFF / #F4F5F7 | #6F3A7D | 8.15 | 7.47 | #FFFFFF | 8.15 | #D7CCDC | 11.35 | #B5523B | 4.55 |
| Weiß | Pflaume | dunkel | #1B1B1D / #262628 | #C79AD8 | 7.40 | 6.50 | #141210 | 8.05 | #56495D | 7.16 | #E08A72 | 5.79 |
| Weiß | Graphit | hell | #FFFFFF / #F4F5F7 | #434A54 | 8.95 | 8.21 | #FFFFFF | 8.95 | #CDCFD3 | 11.27 | #B5523B | 4.55 |
| Weiß | Graphit | dunkel | #1B1B1D / #262628 | #B9C1CC | 9.47 | 8.32 | #141210 | 10.29 | #525459 | 6.48 | #E08A72 | 5.79 |
| Stein | Tintenbraun | hell | #EDEFF1 / #F8F9FA | #8A5A2B | 5.09 | 5.57 | #FFFFFF | 5.87 | #E0D6CC | 10.50 | #B5523B | 4.70 |
| Stein | Tintenbraun | dunkel | #1A1F24 / #242A31 | #D09B66 | 6.77 | 5.90 | #141210 | 7.62 | #584C41 | 6.87 | #E08A72 | 5.55 |
| Stein | Königsblau | hell | #EDEFF1 / #F8F9FA | #2A4DB0 | 6.54 | 7.15 | #FFFFFF | 7.54 | #CBD3EA | 10.06 | #B5523B | 4.70 |
| Stein | Königsblau | dunkel | #1A1F24 / #242A31 | #8EAAF5 | 7.29 | 6.36 | #141210 | 8.20 | #44506C | 6.65 | #E08A72 | 5.55 |
| Stein | Tannengrün | hell | #EDEFF1 / #F8F9FA | #22684A | 5.79 | 6.33 | #FFFFFF | 6.67 | #C9D9D3 | 10.28 | #B5523B | 4.70 |
| Stein | Tannengrün | dunkel | #1A1F24 / #242A31 | #7CC4A0 | 8.11 | 7.07 | #141210 | 9.13 | #3E5852 | 6.37 | #E08A72 | 5.55 |
| Stein | Bordeaux | hell | #EDEFF1 / #F8F9FA | #8C2443 | 7.44 | 8.14 | #FFFFFF | 8.58 | #E0CAD2 | 9.70 | #A84C0E | 5.38 |
| Stein | Bordeaux | dunkel | #1A1F24 / #242A31 | #E58CA4 | 6.81 | 5.94 | #141210 | 7.67 | #5E4754 | 6.92 | #F0A060 | 6.83 |
| Stein | Pflaume | hell | #EDEFF1 / #F8F9FA | #6F3A7D | 7.07 | 7.73 | #FFFFFF | 8.15 | #DACFDE | 10.00 | #B5523B | 4.70 |
| Stein | Pflaume | dunkel | #1A1F24 / #242A31 | #C79AD8 | 7.15 | 6.23 | #141210 | 8.05 | #554C63 | 6.67 | #E08A72 | 5.55 |
| Stein | Graphit | hell | #EDEFF1 / #F8F9FA | #434A54 | 7.76 | 8.49 | #FFFFFF | 8.95 | #D0D2D5 | 9.93 | #B5523B | 4.70 |
| Stein | Graphit | dunkel | #1A1F24 / #242A31 | #B9C1CC | 9.14 | 7.97 | #141210 | 10.29 | #515760 | 6.02 | #E08A72 | 5.55 |
<!-- tabelle:ende -->
