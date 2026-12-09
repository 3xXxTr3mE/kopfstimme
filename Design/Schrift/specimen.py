import sys, os
from PIL import Image, ImageDraw, ImageFont
K = sys.argv[1]; OUT = sys.argv[2]
G = os.path.expanduser("~/Library/Fonts")
def f(path, size, wght=None):
    ft = ImageFont.truetype(path, size)
    if wght is not None:
        try:
            axes = ft.get_variation_axes()
            ft.set_variation_by_axes([wght if a.get('name', b'') in (b'Weight','Weight') or i==len(axes)-1 else (a['default']) for i,a in enumerate(axes)])
        except Exception as e: print("var", path, e)
    return ft
C = [
 ("Gotham (bisher, kommerziell)", f"{G}/Gotham-Bold.otf", f"{G}/Gotham-Book.otf", f"{G}/Gotham-BookIta.otf", None, None, None),
 ("Alegreya Sans", f"{K}/alegreyasans/AlegreyaSans-Bold.ttf", f"{K}/alegreyasans/AlegreyaSans-Regular.ttf", f"{K}/alegreyasans/AlegreyaSans-Italic.ttf", None, None, None),
 ("Alegreya (Serif)", f"{K}/alegreya/Alegreya[wght].ttf", f"{K}/alegreya/Alegreya[wght].ttf", f"{K}/alegreya/Alegreya-Italic[wght].ttf", 700, 400, 400),
 ("Vollkorn", f"{K}/vollkorn/Vollkorn[wght].ttf", f"{K}/vollkorn/Vollkorn[wght].ttf", f"{K}/vollkorn/Vollkorn-Italic[wght].ttf", 700, 400, 400),
 ("Literata", f"{K}/literata/Literata[opsz,wght].ttf", f"{K}/literata/Literata[opsz,wght].ttf", f"{K}/literata/Literata-Italic[opsz,wght].ttf", 700, 400, 400),
 ("Atkinson Hyperlegible Next", f"{K}/atkinson/AtkinsonHyperlegibleNext[wght].ttf", f"{K}/atkinson/AtkinsonHyperlegibleNext[wght].ttf", f"{K}/atkinson/AtkinsonHyperlegibleNext-Italic[wght].ttf", 700, 400, 400),
 ("Fira Sans", f"{K}/fira/FiraSans-Bold.ttf", f"{K}/fira/FiraSans-Regular.ttf", f"{K}/fira/FiraSans-Italic.ttf", None, None, None),
 ("iA Writer Quattro", f"{K}/iawriter/iAWriterQuattroS-Bold.ttf", f"{K}/iawriter/iAWriterQuattroS-Regular.ttf", f"{K}/iawriter/iAWriterQuattroS-Italic.ttf", None, None, None),
]
W, H = 1100, 560; cols = 2
img = Image.new("RGB", (W*cols, H*((len(C)+1)//2)), "#EADCC3")
ink, acc, mute = "#2A241E", "#8A5A2B", "#7A6A58"
body = ("Gestern Abend, auf dem Heimweg, kam mir der Gedanke: Ich schreibe zu selten "
        "über das, was mich wirklich beschäftigt. Größere Ideen verschwinden, bevor sie "
        "„fertig“ sind – also schreibe ich sie jetzt halb auf. 0123456789 · ÄÖÜ äöü ß")
def wrap(d, text, font, width):
    words, lines, cur = text.split(), [], ""
    for w in words:
        t = (cur+" "+w).strip()
        if d.textlength(t, font=font) > width: lines.append(cur); cur = w
        else: cur = t
    lines.append(cur); return lines
for i,(name, b, r, it, wb, wr, wi) in enumerate(C):
    x0, y0 = (i%cols)*W, (i//cols)*H
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([x0+20, y0+20, x0+W-20, y0+H-20], 28, fill="#FBF7EE")
    x, y = x0+60, y0+50
    d.text((x, y), name.upper(), font=f(r, 22, wr), fill=acc); y += 48
    d.text((x, y), "Warum ich wieder schreibe", font=f(b, 52, wb), fill=ink); y += 82
    fb = f(r, 30, wr)
    for ln in wrap(d, body, fb, W-140): d.text((x, y), ln, font=fb, fill=ink); y += 44
    y += 10
    d.text((x, y), "„Das ist nur eine Randnotiz von Claude.“", font=f(it, 30, wi), fill=mute); y += 56
    d.text((x, y), "Entwürfe   Ordnen   Weiter   Fragen   Polieren", font=f(b, 26, wb), fill=acc); y += 44
    d.text((x, y), "Zuletzt bearbeitet vor 3 Min. · 412 Wörter · Entwurf", font=f(r, 21, wr), fill=mute)
img.save(OUT); print(OUT)
