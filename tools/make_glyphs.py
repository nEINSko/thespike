#!/usr/bin/env python3
"""Erzeugt die Grafiken des Stils "Modern" nach Media/UI/*.tga (eigene Zeichnung, kein Fremdmaterial).

Aufruf: PYTHONPATH=/home/hermes/kumiki/projekt-fotos/.venv2/lib/python3.14/site-packages python3 tools/make_glyphs.py
Alle Glyphen: 32 bpp, unkomprimiert, Ursprung unten links, weiß mit Alpha (im Spiel per SetVertexColor
eingefärbt). Kantenglättung durch 8-faches Überabtasten. Größen sind Zweierpotenzen.
Vorschau (Hell/Dunkel): --preview PFAD.png
"""
import math
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Media", "UI")
SS = 8  # Überabtastung


def write_tga(path, rgba):
    """rgba: Pillow-Bild RGBA. TGA Typ 2, 32 bpp, Ursprung unten links, 8 Alphabits."""
    w, h = rgba.size
    arr = np.asarray(rgba.convert("RGBA"), dtype=np.uint8)
    bgra = arr[:, :, [2, 1, 0, 3]][::-1]  # unten links als Ursprung
    hdr = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 8)
    with open(path, "wb") as fh:
        fh.write(hdr)
        fh.write(bgra.tobytes())


def canvas(n):
    """Große Zeichenfläche (n*SS) und Zeichner; Weiß auf Transparent."""
    im = Image.new("RGBA", (n * SS, n * SS), (255, 255, 255, 0))
    return im, ImageDraw.Draw(im)


def finish(im, n):
    small = im.resize((n, n), Image.LANCZOS)
    arr = np.asarray(small, dtype=np.uint8).copy()
    arr[:, :, 0:3] = 255  # Farbe immer Weiß, nur Alpha zählt
    return Image.fromarray(arr, "RGBA")


def stroke(d, pts, n, width, joint=True):
    """Linienzug in Einheiten von 0..1 (relativ zur Kantenlänge)."""
    P = [(x * n * SS, y * n * SS) for x, y in pts]
    w = int(width * n * SS)
    d.line(P, fill=(255, 255, 255, 255), width=w, joint="curve" if joint else None)
    r = w / 2
    for x, y in (P[0], P[-1]):  # runde Enden
        d.ellipse((x - r, y - r, x + r, y + r), fill=(255, 255, 255, 255))


def g_check(n):
    im, d = canvas(n)
    stroke(d, [(0.22, 0.52), (0.42, 0.72), (0.80, 0.30)], n, 0.12)
    return finish(im, n)


def g_close(n):
    im, d = canvas(n)
    stroke(d, [(0.28, 0.28), (0.72, 0.72)], n, 0.11)
    stroke(d, [(0.72, 0.28), (0.28, 0.72)], n, 0.11)
    return finish(im, n)


def g_chevron(n, direction):
    im, d = canvas(n)
    pts = {
        "down": [(0.25, 0.38), (0.50, 0.63), (0.75, 0.38)],
        "up": [(0.25, 0.62), (0.50, 0.37), (0.75, 0.62)],
        "right": [(0.38, 0.25), (0.63, 0.50), (0.38, 0.75)],
        "left": [(0.62, 0.25), (0.37, 0.50), (0.62, 0.75)],
    }[direction]
    stroke(d, pts, n, 0.11)
    return finish(im, n)


def g_search(n):
    im, d = canvas(n)
    S = n * SS
    cx, cy, r = 0.43 * S, 0.43 * S, 0.22 * S
    w = 0.10 * S
    d.ellipse((cx - r - w / 2, cy - r - w / 2, cx + r + w / 2, cy + r + w / 2), fill=(255, 255, 255, 255))
    d.ellipse((cx - r + w / 2, cy - r + w / 2, cx + r - w / 2, cy + r - w / 2), fill=(255, 255, 255, 0))
    stroke(d, [(0.60, 0.60), (0.80, 0.80)], n, 0.11)
    return finish(im, n)


def g_gear(n):
    im, d = canvas(n)
    S = n * SS
    c = S / 2
    ro, ri, hole = 0.40 * S, 0.30 * S, 0.12 * S
    teeth = 8
    pts = []
    steps = teeth * 8
    for i in range(steps):
        a = 2 * math.pi * i / steps
        phase = (i % 8)
        rad = ro if phase in (1, 2, 3, 4) and phase != 0 else ri
        # Zahn: 4 von 8 Schritten außen
        rad = ro if 0 <= phase < 4 else ri
        pts.append((c + rad * math.cos(a), c + rad * math.sin(a)))
    d.polygon(pts, fill=(255, 255, 255, 255))
    d.ellipse((c - ri * 0.98, c - ri * 0.98, c + ri * 0.98, c + ri * 0.98), fill=(255, 255, 255, 255))
    d.ellipse((c - hole, c - hole, c + hole, c + hole), fill=(255, 255, 255, 0))
    return finish(im, n)


def g_plus(n):
    im, d = canvas(n)
    stroke(d, [(0.50, 0.24), (0.50, 0.76)], n, 0.11)
    stroke(d, [(0.24, 0.50), (0.76, 0.50)], n, 0.11)
    return finish(im, n)


def g_minus(n):
    """0.14.0: wie das Plus (gleiche Strichstärke und Länge), nur der waagerechte Strich."""
    im, d = canvas(n)
    stroke(d, [(0.24, 0.50), (0.76, 0.50)], n, 0.11)
    return finish(im, n)


def g_reset(n):
    """Kreispfeil gegen den Uhrzeigersinn."""
    im, d = canvas(n)
    S = n * SS
    c, r, w = S / 2, 0.28 * S, 0.10 * S
    box = (c - r, c - r, c + r, c + r)
    d.arc(box, start=-40, end=250, fill=(255, 255, 255, 255), width=int(w))
    a = math.radians(-40)
    ex, ey = c + r * math.cos(a), c + r * math.sin(a)
    # Pfeilspitze am Anfangspunkt (Drehrichtung: gegen den Uhrzeigersinn)
    tip = (ex + 0.12 * S, ey - 0.02 * S)
    d.polygon([(ex - 0.09 * S, ey - 0.07 * S), (ex + 0.12 * S, ey - 0.09 * S), (ex + 0.06 * S, ey + 0.13 * S)],
              fill=(255, 255, 255, 255))
    return finish(im, n)


def g_eye(n):
    im, d = canvas(n)
    S = n * SS
    # Mandelform aus zwei Kreisbögen
    pts = []
    for i in range(41):
        t = i / 40
        x = 0.10 + 0.80 * t
        y = 0.50 - 0.26 * math.sin(math.pi * t)
        pts.append((x * S, y * S))
    for i in range(41):
        t = 1 - i / 40
        x = 0.10 + 0.80 * t
        y = 0.50 + 0.26 * math.sin(math.pi * t)
        pts.append((x * S, y * S))
    d.polygon(pts, fill=(255, 255, 255, 255))
    c, r = S / 2, 0.15 * S
    d.ellipse((c - r, c - r, c + r, c + r), fill=(255, 255, 255, 0))
    r2 = 0.07 * S
    d.ellipse((c - r2, c - r2, c + r2, c + r2), fill=(255, 255, 255, 255))
    return finish(im, n)


def g_users(n):
    """Zwei Köpfe mit Schultern (Gilde)."""
    im, d = canvas(n)
    S = n * SS
    def person(cx, top, scale):
        r = 0.13 * S * scale
        d.ellipse((cx - r, top, cx + r, top + 2 * r), fill=(255, 255, 255, 255))
        sw, sh = 0.24 * S * scale, 0.22 * S * scale
        y0 = top + 2 * r + 0.04 * S
        d.pieslice((cx - sw, y0, cx + sw, y0 + 2 * sh), 180, 360, fill=(255, 255, 255, 255))
    person(0.64 * S, 0.20 * S, 0.80)
    person(0.38 * S, 0.24 * S, 1.0)
    return finish(im, n)


def g_book(n):
    """Aufgeschlagenes Buch (Rezepte)."""
    im, d = canvas(n)
    S = n * SS
    w = int(0.075 * S)
    for sgn in (-1, 1):
        x0, x1 = 0.50 * S, (0.50 + sgn * 0.36) * S
        pts = [(x0, 0.30 * S), (x0 + sgn * 0.18 * S, 0.24 * S), (x1, 0.30 * S), (x1, 0.74 * S),
               (x0 + sgn * 0.18 * S, 0.68 * S), (x0, 0.74 * S), (x0, 0.30 * S)]
        d.line(pts, fill=(255, 255, 255, 255), width=w, joint="curve")
    d.line([(0.50 * S, 0.30 * S), (0.50 * S, 0.74 * S)], fill=(255, 255, 255, 255), width=w)
    return finish(im, n)


def g_hammer(n):
    """Hammer (Berufe)."""
    im, d = canvas(n)
    S = n * SS
    d.line([(0.30 * S, 0.80 * S), (0.62 * S, 0.40 * S)], fill=(255, 255, 255, 255), width=int(0.11 * S))
    d.polygon([(0.50 * S, 0.20 * S), (0.64 * S, 0.14 * S), (0.86 * S, 0.36 * S), (0.80 * S, 0.50 * S)],
              fill=(255, 255, 255, 255))
    return finish(im, n)


def g_note(n):
    """Blatt mit Zeilen (Patchnotes)."""
    im, d = canvas(n)
    S = n * SS
    w = int(0.075 * S)
    d.line([(0.24 * S, 0.14 * S), (0.76 * S, 0.14 * S), (0.76 * S, 0.86 * S), (0.24 * S, 0.86 * S),
            (0.24 * S, 0.14 * S)], fill=(255, 255, 255, 255), width=w, joint="curve")
    for y in (0.36, 0.52, 0.68):
        d.line([(0.36 * S, y * S), (0.64 * S, y * S)], fill=(255, 255, 255, 255), width=w)
    return finish(im, n)


def g_disc(n, margin=0.0):
    """Volle Kreisscheibe, randlos (Rand = Textur-Rand), für Kapseln, Knobs, Punkte."""
    im, d = canvas(n)
    S = n * SS
    m = margin * S
    d.ellipse((m, m, S - m - 1, S - m - 1), fill=(255, 255, 255, 255))
    return finish(im, n)


def g_shadow(n):
    """Weicher Fensterschatten für 9-Slice: gefülltes Quadrat in der Mitte, unscharf. Randpixel = 0."""
    S = n * SS
    im = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(im)
    inner = 0.5 * S
    d.rectangle((S / 2 - inner / 2, S / 2 - inner / 2, S / 2 + inner / 2, S / 2 + inner / 2), fill=255)
    im = im.filter(ImageFilter.GaussianBlur(radius=0.11 * S))
    a = np.asarray(im.resize((n, n), Image.LANCZOS), dtype=np.float32) / 255.0
    a = a * 0.75
    a[0, :] = a[-1, :] = a[:, 0] = a[:, -1] = 0
    out = np.zeros((n, n, 4), dtype=np.uint8)
    out[:, :, 3] = np.clip(a * 255 + 0.5, 0, 255).astype(np.uint8)
    out[:, :, 0:3] = 255
    return Image.fromarray(out, "RGBA")


GLYPHS = {
    "check": lambda: g_check(32),
    "close": lambda: g_close(32),
    "chevron-down": lambda: g_chevron(32, "down"),
    "chevron-up": lambda: g_chevron(32, "up"),
    "chevron-right": lambda: g_chevron(32, "right"),
    "chevron-left": lambda: g_chevron(32, "left"),
    "search": lambda: g_search(32),
    "gear": lambda: g_gear(32),
    "plus": lambda: g_plus(32),
    "minus": lambda: g_minus(32),
    "reset": lambda: g_reset(32),
    "eye": lambda: g_eye(32),
    "users": lambda: g_users(32),
    "book": lambda: g_book(32),
    "hammer": lambda: g_hammer(32),
    "note": lambda: g_note(32),
    "dot": lambda: g_disc(16),
    "disc-64": lambda: g_disc(64),
    "shadow-64": lambda: g_shadow(64),
}


def preview(path):
    names = list(GLYPHS)
    cell = 96
    cols = 7
    rows = (len(names) + cols - 1) // cols
    img = Image.new("RGB", (cols * cell, rows * cell * 2), (0, 0, 0))
    for half, bg in enumerate(((22, 28, 42), (240, 242, 248))):
        for i, name in enumerate(names):
            g = GLYPHS[name]()
            tint = (92, 200, 255) if half == 0 else (20, 40, 80)
            col = Image.new("RGBA", g.size, tint + (255,))
            col.putalpha(g.split()[3])
            x, y = (i % cols) * cell, (i // cols) * cell + half * rows * cell
            ImageDraw.Draw(img).rectangle((x, y, x + cell, y + cell), fill=bg)
            big = col.resize((64, 64), Image.NEAREST) if g.size[0] < 64 else col
            img.paste(big, (x + 16, y + 16), big)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path)


def main():
    os.makedirs(OUT, exist_ok=True)
    total = 0
    for name, fn in GLYPHS.items():
        p = os.path.join(OUT, name + ".tga")
        write_tga(p, fn())
        total += os.path.getsize(p)
        print("geschrieben:", os.path.relpath(p, ROOT), os.path.getsize(p), "Byte")
    print("Summe:", total, "Byte")
    if "--preview" in sys.argv:
        preview(sys.argv[sys.argv.index("--preview") + 1])


if __name__ == "__main__":
    main()
