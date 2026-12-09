"""App-Icon-Varianten aus App/Icon/AppIcon.icon ableiten und rendern.

    python3 Design/Icon/Varianten-2026-12/gen.py

1. Schreibt je Variante `App/Icon/AppIcon<Name>.icon` (Kopie des Originals, nur Farben geändert:
   Hintergrundverlauf hell/dunkel, Kopf hell/dunkel, Welle).
2. Rendert jede Variante (auch das Original) mit ictool als Default/Dark/TintedLight nach
   `Design/Icon/Varianten-2026-12/<name>-<rendition>.png` und baut `uebersicht.png`.
3. Legt kleine Vorschaubilder (hell + dunkel) für den Icon-Wähler in
   `App/Resources/Assets.xcassets/IconVorschau/` ab.
"""
import json
import os
import shutil
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
ORIGINAL = os.path.join(ROOT, "App/Icon/AppIcon.icon")
ASSETS = os.path.join(ROOT, "App/Resources/Assets.xcassets/IconVorschau")
ICTOOL = "/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"

PAPER_BG = (("FBF7EE", "EADCC3"), ("2A241E", "15110D"))
WHITE_BG = (("FFFFFF", "E7E9EC"), ("2B2D31", "131416"))
NIGHT_BG = (("2A241E", "15110D"), ("2A241E", "15110D"))
WAVE = "FFF8EC"

# Schlüssel = Name im Code (`AppIconChoice`), Icon-Name = Dateiname ohne .icon (Standard: AppIcon selbst).
VARIANTS = {
    "standard": dict(icon="AppIcon", bg=PAPER_BG, head=("8A5A2B", "D9935A"), wave=WAVE),
    "blau": dict(icon="AppIconBlau", bg=PAPER_BG, head=("2A4DB0", "8EAAF5"), wave=WAVE),
    "gruen": dict(icon="AppIconGruen", bg=PAPER_BG, head=("22684A", "7CC4A0"), wave=WAVE),
    "bordeaux": dict(icon="AppIconBordeaux", bg=PAPER_BG, head=("8C2443", "E58CA4"), wave=WAVE),
    "graphit": dict(icon="AppIconGraphit", bg=WHITE_BG, head=("434A54", "C3CAD3"), wave=WAVE),
    # Nachtpapier: dunkles Papier mit hellem Kopf, auch im Hellmodus; die Welle in Tintenbraun.
    "nacht": dict(icon="AppIconNacht", bg=NIGHT_BG, head=("EAD9B8", "EAD9B8"), wave="8A5A2B"),
}


NAMES = {"standard": "Standard", "blau": "Königsblau", "gruen": "Tannengrün", "bordeaux": "Bordeaux",
         "graphit": "Graphit", "nacht": "Nachtpapier"}


def srgb(hexstr):
    r, g, b = (int(hexstr[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return f"srgb:{r:.5f},{g:.5f},{b:.5f},1.00000"


def make_icon(key, v):
    target = os.path.join(ROOT, "App/Icon", v["icon"] + ".icon")
    if v["icon"] == "AppIcon":
        return ORIGINAL
    if os.path.exists(target):
        shutil.rmtree(target)
    shutil.copytree(ORIGINAL, target)
    path = os.path.join(target, "icon.json")
    with open(path) as f:
        data = json.load(f)
    (l0, l1), (d0, d1) = v["bg"]
    data["fill"]["linear-gradient"] = [srgb(l0), srgb(l1)]
    data["fill-specializations"][0]["value"]["linear-gradient"] = [srgb(d0), srgb(d1)]
    for group in data["groups"]:
        for layer in group["layers"]:
            if layer["name"] == "wave":
                layer["fill"] = {"solid": srgb(v["wave"])}
            elif layer["name"] == "head":
                layer["fill"] = {"solid": srgb(v["head"][0])}
                layer["fill-specializations"] = [{"appearance": "dark", "value": {"solid": srgb(v["head"][1])}}]
    with open(path, "w") as f:
        json.dump(data, f, indent=2)
    return target


def render(icon, out, rendition, size=1024):
    subprocess.run([ICTOOL, icon, "--export-image", "--output-file", out, "--platform", "iOS",
                    "--rendition", rendition, "--width", str(size), "--height", str(size), "--scale", "1"],
                   check=True, capture_output=True)


def preview_asset(key, icon):
    name = "IconVorschau" + key.capitalize()
    folder = os.path.join(ASSETS, name + ".imageset")
    os.makedirs(folder, exist_ok=True)
    render(icon, os.path.join(folder, "hell.png"), "Default", 180)
    render(icon, os.path.join(folder, "dunkel.png"), "Dark", 180)
    contents = {
        "images": [
            {"filename": "hell.png", "idiom": "universal"},
            {"appearances": [{"appearance": "luminosity", "value": "dark"}], "filename": "dunkel.png",
             "idiom": "universal"},
        ],
        "info": {"author": "xcode", "version": 1},
    }
    with open(os.path.join(folder, "Contents.json"), "w") as f:
        json.dump(contents, f, indent=2)


def overview(files):
    from PIL import Image, ImageDraw, ImageFont
    size, pad, top, left = 300, 30, 90, 190
    renditions = ["Default", "Dark", "TintedLight"]
    img = Image.new("RGB", (left + len(files) * (size + pad), top + len(renditions) * (size + pad)), (246, 244, 240))
    d = ImageDraw.Draw(img)
    fonts = os.path.join(ROOT, "App/Resources/Fonts")
    bold = ImageFont.truetype(os.path.join(fonts, "AlegreyaSans-Bold.ttf"), 30)
    reg = ImageFont.truetype(os.path.join(fonts, "AlegreyaSans-Regular.ttf"), 26)
    for ci, key in enumerate(files):
        d.text((left + ci * (size + pad), 30), NAMES[key], fill=(40, 40, 40), font=bold)
        for ri, r in enumerate(renditions):
            tile = Image.open(files[key][r]).convert("RGBA").resize((size, size), Image.LANCZOS)
            img.paste(tile, (left + ci * (size + pad), top + ri * (size + pad)), tile)
    for ri, r in enumerate(["Hell", "Dunkel", "Getönt"]):
        d.text((30, top + ri * (size + pad) + size / 2 - 15), r, fill=(60, 60, 60), font=reg)
    img.save(os.path.join(HERE, "uebersicht.png"))


def main():
    files = {}
    if os.path.exists(ASSETS):
        shutil.rmtree(ASSETS)
    os.makedirs(ASSETS)
    with open(os.path.join(ASSETS, "Contents.json"), "w") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
    for key, v in VARIANTS.items():
        icon = make_icon(key, v)
        files[key] = {}
        for r in ("Default", "Dark", "TintedLight"):
            out = os.path.join(HERE, f"{key}-{r}.png")
            render(icon, out, r)
            files[key][r] = out
        preview_asset(key, icon)
        print("fertig:", key)
    overview(files)


if __name__ == "__main__":
    main()
