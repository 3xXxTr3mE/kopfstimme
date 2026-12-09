"""Erzeugt aus `palette.py` die Swift-Tabelle, die Kontrasttabelle (README) und die Übersicht.

    python3 Design/Themes/gen.py            # alles
    python3 Design/Themes/gen.py --check    # nur Kontraste prüfen

Bricht ab, wenn eine Kombination die Kontrastregeln verfehlt.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import palette as P  # noqa: E402

SWIFT_OUT = os.path.join(ROOT, "App/Sources/Components/ThemePalettes.swift")
README = os.path.join(HERE, "README.md")
PNG = os.path.join(HERE, "uebersicht.png")

# Anteil des Akzents in der Einfügungs-Hinterlegung (hell, dunkel).
INSERTED_MIX = (0.22, 0.30)
# Papier × Tintenbraun behält die bisherigen Werte exakt.
INSERTED_OVERRIDE = {("papier", "braun"): (0xEAD9B8, 0x5A4426)}


def rgb(h):
    return ((h >> 16) & 0xFF, (h >> 8) & 0xFF, h & 0xFF)


def lum(h):
    def ch(c):
        c /= 255
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (ch(c) for c in rgb(h))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


def mix(a, b, t):
    ra, rb = rgb(a), rgb(b)
    c = [round(x * t + y * (1 - t)) for x, y in zip(ra, rb)]
    return (c[0] << 16) | (c[1] << 8) | c[2]


def hue(h):
    import colorsys
    r, g, b = (c / 255 for c in rgb(h))
    return colorsys.rgb_to_hls(r, g, b)[0] * 360


def build():
    """Alle Kombinationen: dict[(grund, akzent)] -> dict[token] -> (hell, dunkel)."""
    out = {}
    for g in P.ORDER_GROUNDS:
        gd = P.GROUNDS[g]
        for a in P.ORDER_ACCENTS:
            ad = P.ACCENTS[a]
            t = {k: gd[k] for k in ("ground", "card", "margin", "line", "ink", "inkSecondary")}
            t["accent"] = ad["accent"]
            t["accentDeep"] = ad["deep"]
            t["inserted"] = INSERTED_OVERRIDE.get((g, a)) or tuple(
                mix(ad["accent"][i], gd["card"][i], INSERTED_MIX[i]) for i in range(2))
            t["removed"] = P.REMOVED.get(a, P.REMOVED["default"])
            t["onAccent"] = tuple(
                max(P.ON_ACCENT_CANDIDATES, key=lambda c: contrast(c, ad["accent"][i])) for i in range(2))
            out[(g, a)] = t
    return out


# (Vordergrund, Hintergrund, Mindestwert, Beschreibung)
RULES = [
    ("accent", "ground", 4.5, "Akzent auf Grund"),
    ("accent", "card", 4.5, "Akzent auf Karte"),
    ("accent", "margin", 3.0, "Akzent auf Rand (Symbole/Labels)"),
    ("accentDeep", "card", 4.5, "Akzent kräftig auf Karte"),
    ("onAccent", "accent", 4.5, "Schrift auf Akzentfläche"),
    ("ink", "inserted", 4.5, "Text auf Einfügung"),
    ("removed", "card", 4.5, "Durchgestrichen auf Karte"),
    ("ink", "card", 7.0, "Tinte auf Karte"),
    ("inkSecondary", "ground", 4.5, "Tinte zweitrangig auf Grund"),
    ("inkSecondary", "card", 4.5, "Tinte zweitrangig auf Karte"),
]


def check(themes):
    failures = []
    for (g, a), t in themes.items():
        for fg, bg, minimum, _ in RULES:
            for i, mode in enumerate(("hell", "dunkel")):
                c = contrast(t[fg][i], t[bg][i])
                if c < minimum:
                    failures.append(f"{g}/{a} {mode}: {fg} auf {bg} = {c:.2f} < {minimum}")
        # Durchstreichung muss sich vom Akzent abheben (Farbton ≥ 15° – sie ist zusätzlich durchgestrichen oder Helligkeit deutlich anders).
        for i in range(2):
            dh = abs(hue(t["removed"][i]) - hue(t["accent"][i]))
            dh = min(dh, 360 - dh)
            if dh < 15 and contrast(t["removed"][i], t["accent"][i]) < 1.4:
                failures.append(f"{g}/{a}: removed zu nah am Akzent (Δh {dh:.0f}°)")
    return failures


def hx(h):
    return f"#{h:06X}"


def write_swift(themes):
    tokens = ["ground", "card", "margin", "line", "ink", "inkSecondary", "accent", "accentDeep",
              "onAccent", "inserted", "removed"]
    lines = [
        "// Erzeugt von Design/Themes/gen.py aus Design/Themes/palette.py – nicht von Hand ändern.",
        "// Kontrastwerte: Design/Themes/README.md.",
        "",
        "extension ThemePalette {",
        "    /// Farbwerte je Grund × Akzent (hell, dunkel) als 0xRRGGBB.",
        "    static func values(ground: ThemeGround, accent: ThemeAccent) -> ThemePalette {",
        "        switch (ground, accent) {",
    ]
    for (g, a), t in themes.items():
        args = ", ".join(f"{k}: .init(0x{t[k][0]:06X}, 0x{t[k][1]:06X})" for k in tokens)
        lines.append(f"        case (.{g}, .{a}):")
        lines.append(f"            .init({args})")
    lines += ["        }", "    }", "}", ""]
    with open(SWIFT_OUT, "w") as f:
        f.write("\n".join(lines))


def readme_table(themes):
    rows = []
    rows.append("| Grund | Akzent | Modus | Grund/Karte | Akzent | auf Grund | auf Karte | OnAccent | Kontrast | Einfügung | Tinte darauf | Durchstr. | auf Karte |")
    rows.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
    for (g, a), t in themes.items():
        for i, mode in enumerate(("hell", "dunkel")):
            rows.append(
                f"| {P.GROUNDS[g]['name']} | {P.ACCENTS[a]['name']} | {mode} | {hx(t['ground'][i])} / {hx(t['card'][i])} "
                f"| {hx(t['accent'][i])} | {contrast(t['accent'][i], t['ground'][i]):.2f} | {contrast(t['accent'][i], t['card'][i]):.2f} "
                f"| {hx(t['onAccent'][i])} | {contrast(t['onAccent'][i], t['accent'][i]):.2f} "
                f"| {hx(t['inserted'][i])} | {contrast(t['ink'][i], t['inserted'][i]):.2f} "
                f"| {hx(t['removed'][i])} | {contrast(t['removed'][i], t['card'][i]):.2f} |")
    return "\n".join(rows)


def write_readme(themes):
    start, end = "<!-- tabelle:start -->", "<!-- tabelle:ende -->"
    with open(README) as f:
        text = f.read()
    before, rest = text.split(start, 1)
    _, after = rest.split(end, 1)
    with open(README, "w") as f:
        f.write(before + start + "\n" + readme_table(themes) + "\n" + end + after)


def render_overview(themes):
    from PIL import Image, ImageDraw, ImageFont

    def font(size, bold=False):
        for path in (os.path.join(ROOT, "App/Resources/Fonts", "AlegreyaSans-Bold.ttf" if bold else "AlegreyaSans-Regular.ttf"),
                     "/System/Library/Fonts/Supplemental/Arial.ttf"):
            if os.path.exists(path):
                return ImageFont.truetype(path, size)
        return ImageFont.load_default()

    def serif(size, bold=False):
        path = os.path.join(ROOT, "App/Resources/Fonts", "Alegreya-Bold.ttf" if bold else "Alegreya-Regular.ttf")
        return ImageFont.truetype(path, size) if os.path.exists(path) else font(size, bold)

    W, H = 300, 210
    pad = 24
    label_w = 150
    cols = len(P.ORDER_ACCENTS)
    rows = len(P.ORDER_GROUNDS) * 2
    img = Image.new("RGB", (label_w + cols * (W + pad) + pad, 90 + rows * (H + pad) + pad), (250, 249, 246))
    d = ImageDraw.Draw(img)
    d.text((pad, 24), "Kopfstimme – Themes (Grund × Akzent), je hell und dunkel", fill=(30, 30, 30), font=font(34, True))
    for ci, a in enumerate(P.ORDER_ACCENTS):
        d.text((label_w + ci * (W + pad) + pad, 70), P.ACCENTS[a]["name"], fill=(60, 60, 60), font=font(22, True))
    for gi, g in enumerate(P.ORDER_GROUNDS):
        for mi, mode in enumerate(("hell", "dunkel")):
            ri = gi * 2 + mi
            y0 = 100 + ri * (H + pad)
            d.text((pad, y0 + H / 2 - 24), P.GROUNDS[g]["name"], fill=(30, 30, 30), font=font(24, True))
            d.text((pad, y0 + H / 2 + 4), mode, fill=(110, 110, 110), font=font(20))
            for ci, a in enumerate(P.ORDER_ACCENTS):
                t = {k: rgb(v[mi]) for k, v in themes[(g, a)].items()}
                x0 = label_w + ci * (W + pad) + pad
                d.rounded_rectangle((x0, y0, x0 + W, y0 + H), 18, fill=t["ground"], outline=(200, 200, 200))
                # Karte
                cx0, cy0, cx1, cy1 = x0 + 16, y0 + 16, x0 + W - 16, y0 + H - 58
                d.rounded_rectangle((cx0, cy0, cx1, cy1), 12, fill=t["card"], outline=t["line"], width=2)
                d.text((cx0 + 14, cy0 + 10), "FRAGE VON CLAUDE", fill=t["accent"], font=font(13, True))
                d.text((cx0 + 14, cy0 + 30), "Warum ich wieder spaziere", fill=t["ink"], font=serif(21, True))
                tx = cx0 + 14
                ty = cy0 + 62
                for word, kind in (("Mit der", "ink"), ("Kamera", "ins"), ("Linse", "rem"), ("draußen.", "ink")):
                    f = serif(18)
                    w = d.textlength(word, font=f)
                    if kind == "ins":
                        d.rectangle((tx - 2, ty + 2, tx + w + 2, ty + 24), fill=t["inserted"])
                        d.text((tx, ty), word, fill=t["ink"], font=f)
                    elif kind == "rem":
                        d.text((tx, ty), word, fill=t["removed"], font=f)
                        d.line((tx, ty + 14, tx + w, ty + 14), fill=t["removed"], width=2)
                    else:
                        d.text((tx, ty), word, fill=t["ink"], font=f)
                    tx += w + 7
                d.text((cx0 + 14, ty + 30), "Notiz am Rand", fill=t["inkSecondary"], font=font(15))
                # Knopf
                bx0, by0 = x0 + 16, y0 + H - 46
                d.rounded_rectangle((bx0, by0, bx0 + 130, by0 + 32), 16, fill=t["accent"])
                d.text((bx0 + 18, by0 + 5), "Übernehmen", fill=t["onAccent"], font=font(18, True))
                d.ellipse((x0 + W - 52, by0, x0 + W - 20, by0 + 32), fill=t["accent"])
                d.text((bx0 + 150, by0 + 6), "Link", fill=t["accent"], font=font(18, True))
    img.save(PNG)


def main():
    themes = build()
    failures = check(themes)
    if failures:
        print("\n".join(failures))
        sys.exit(1)
    print(f"{len(themes)} Kombinationen, alle Kontrastregeln erfüllt.")
    if "--check" in sys.argv:
        return
    write_swift(themes)
    write_readme(themes)
    render_overview(themes)
    print("geschrieben:", SWIFT_OUT, README, PNG)


if __name__ == "__main__":
    main()
