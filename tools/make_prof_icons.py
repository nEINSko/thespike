#!/usr/bin/env python3
"""Berufs-Icons: Rohbilder (weiße Silhouette auf Schwarz, JPG) -> Media/UI/prof-<name>.tga.

Aufruf: PYTHONPATH=/home/hermes/kumiki/projekt-fotos/.venv2/lib/python3.14/site-packages python3 tools/make_prof_icons.py
Quellen: Media/src/prof-roh/<name>.jpg (nur Quelle, kommt nicht ins ZIP).
Ablauf: Helligkeit -> Alphamaske (Weiß = deckend, Schwarz = transparent, weiche Kante), auf Inhalt
zuschneiden, zentrieren mit ca. 8 % Rand, 64x64, weiß mit Alpha, TGA 32 bpp unkomprimiert (Ursprung unten links).
Vorschau (hell/dunkel; 24/32/64 px): --preview PFAD.png
"""
import os
import struct
import sys

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "Media", "src", "prof-roh")
OUT = os.path.join(ROOT, "Media", "UI")
NAMES = ["alchemie", "schmieden", "verzauberung", "ingenieur", "kraeuter", "lederer",
         "bergbau", "kuerschner", "schneider", "kochen", "erste-hilfe", "angeln"]
SIZE, MARGIN = 64, 0.08


def write_tga(path, rgba):
    w, h = rgba.size
    hdr = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 8)
    px = rgba.convert("RGBA").tobytes()
    out = bytearray()
    for y in range(h - 1, -1, -1):  # Ursprung unten links
        row = px[y * w * 4:(y + 1) * w * 4]
        for x in range(w):
            r, g, b, a = row[x * 4:x * 4 + 4]
            out += bytes((b, g, r, a))
    with open(path, "wb") as f:
        f.write(hdr + bytes(out))


def make(name):
    im = Image.open(os.path.join(SRC, name + ".jpg")).convert("L")
    a = np.asarray(im, dtype=np.float32) / 255.0
    # weiche Kante: Schwarzpunkt 0.08, Weißpunkt 0.85 (JPG-Rauschen weg, Linien bleiben deckend)
    a = np.clip((a - 0.08) / (0.85 - 0.08), 0, 1)
    ys, xs = np.where(a > 0.12)
    if len(xs) == 0:
        raise SystemExit("leeres Bild: " + name)
    a = a[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    h, w = a.shape
    side = max(h, w)
    sq = np.zeros((side, side), dtype=np.float32)
    sq[(side - h) // 2:(side - h) // 2 + h, (side - w) // 2:(side - w) // 2 + w] = a
    inner = int(round(SIZE * (1 - 2 * MARGIN)))
    big = Image.fromarray((sq * 255).astype(np.uint8)).resize((inner * 4, inner * 4), Image.LANCZOS)
    small = big.resize((inner, inner), Image.LANCZOS)
    canvas = Image.new("L", (SIZE, SIZE), 0)
    off = (SIZE - inner) // 2
    canvas.paste(small, (off, off))
    rgba = Image.merge("RGBA", (Image.new("L", (SIZE, SIZE), 255),) * 3 + (canvas,))
    return rgba


def preview(path, icons):
    cell = 64 + 8
    sizes = (24, 32, 64)
    W = len(icons) * cell + 8
    img = Image.new("RGBA", (W, (len(sizes) * 2) * cell // 1 + 8), (0, 0, 0, 0))
    y = 4
    for bg, fg in (((37, 20, 10, 255), (224, 172, 132)), ((244, 233, 220, 255), (27, 13, 3))):
        for s in sizes:
            band = Image.new("RGBA", (W, cell), bg)
            img.paste(band, (0, y))
            for i, ic in enumerate(icons):
                r = ic.resize((s, s), Image.LANCZOS)
                tint = Image.new("RGBA", (s, s), fg + (255,))
                tint.putalpha(r.getchannel("A"))
                img.alpha_composite(tint, (4 + i * cell + (cell - s) // 2 - 4, y + (cell - s) // 2))
            y += cell
    img.save(path)


def main():
    icons = []
    for n in NAMES:
        ic = make(n)
        write_tga(os.path.join(OUT, "prof-" + n + ".tga"), ic)
        icons.append(ic)
        print("prof-" + n + ".tga")
    if "--preview" in sys.argv:
        preview(sys.argv[sys.argv.index("--preview") + 1], icons)


if __name__ == "__main__":
    main()
