"""Farbwerte der Themes (Grund × Akzent) – einzige Quelle.

`python3 Design/Themes/gen.py` erzeugt daraus `App/Sources/Components/ThemePalettes.swift`,
die Kontrasttabelle in `Design/Themes/README.md` und `Design/Themes/uebersicht.png`.
Werte jeweils (hell, dunkel).
"""

# Grund: Flächen und Text. Papier = bisheriger Look.
GROUNDS = {
    "papier": dict(
        name="Papier",
        ground=(0xF7F3EA, 0x1C1916), card=(0xFFFAF0, 0x26221E), margin=(0xEFE7D8, 0x211D19),
        line=(0xE6DCCB, 0x3A332C), ink=(0x2A2520, 0xEDE6DA), inkSecondary=(0x6F6252, 0xB3A794),
    ),
    "weiss": dict(
        name="Weiß",
        ground=(0xFFFFFF, 0x1B1B1D), card=(0xF4F5F7, 0x262628), margin=(0xF7F8FA, 0x212123),
        line=(0xE2E4E8, 0x3A3A3D), ink=(0x18191C, 0xEDEDEF), inkSecondary=(0x5E626A, 0xA9ABB2),
    ),
    "stein": dict(
        name="Stein",
        ground=(0xEDEFF1, 0x1A1F24), card=(0xF8F9FA, 0x242A31), margin=(0xE4E7EA, 0x1F252B),
        line=(0xD6DADF, 0x38414B), ink=(0x22272D, 0xE5EAEF), inkSecondary=(0x55606B, 0xA2ACB7),
    ),
}

# Akzent: Text-/Symbolfarbe und kräftigere Variante (accentDeep). Die Hinterlegung für Einfügungen
# (Bleistift) wird je Grund aus Akzent und Karte gemischt (siehe gen.py → INSERTED_MIX).
ACCENTS = {
    "braun":    dict(name="Tintenbraun", accent=(0x8A5A2B, 0xD09B66), deep=(0x5E3C1B, 0xE8BE90)),
    "blau":     dict(name="Königsblau",  accent=(0x2A4DB0, 0x8EAAF5), deep=(0x1B3478, 0xBACCFA)),
    "gruen":    dict(name="Tannengrün",  accent=(0x22684A, 0x7CC4A0), deep=(0x154630, 0xAADDC2)),
    "bordeaux": dict(name="Bordeaux",    accent=(0x8C2443, 0xE58CA4), deep=(0x5E142C, 0xF2B8C8)),
    "pflaume":  dict(name="Pflaume",     accent=(0x6F3A7D, 0xC79AD8), deep=(0x4A2354, 0xDEC2E8)),
    "graphit":  dict(name="Graphit",     accent=(0x434A54, 0xB9C1CC), deep=(0x262B31, 0xDCE1E7)),
}

# Durchstreichung (entfernt): rötlich. Bei Bordeaux ins Orange gedreht, damit sie sich vom Akzent abhebt.
REMOVED = {"default": (0xB5523B, 0xE08A72), "bordeaux": (0xA84C0E, 0xF0A060)}

# Schrift auf gefüllten Akzentflächen: Kandidaten, der kontrastreichere gewinnt (≥ 4,5:1 wird geprüft).
ON_ACCENT_CANDIDATES = (0xFFFFFF, 0x141210)

ORDER_GROUNDS = ["papier", "weiss", "stein"]
ORDER_ACCENTS = ["braun", "blau", "gruen", "bordeaux", "pflaume", "graphit"]
