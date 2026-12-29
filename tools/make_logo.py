#!/usr/bin/env python3
"""Erzeugt Media/logo-256.tga, logo-64.tga und minimap-icon-64.tga aus Media/src/logo-original.png.

Der Hintergrund des Originals ist schwarz und eingebrannt (Alpha überall 255). Freistellung:
  1. Randverbundene dunkle Fläche (Flood-Fill, max-Kanal <= T) = Hintergrund.
  2. Dort läuft der Glow weich aus: alpha = max-Kanal / T, Farbe wird durch alpha geteilt
     (Glow lag additiv auf Schwarz). Überall sonst alpha = 1 (Innenflächen zwischen Ring und
     Laterne bleiben schwarz und deckend, keine Löcher).
  3. Dunkle Konturen am Objektrand bleiben: Pixel bis RIM px neben dem Objekt behalten alpha 1.
Benötigt Pillow und numpy (venv, kein System-pip):  python3 tools/make_logo.py
TGA: 32 bpp, unkomprimiert, Ursprung unten links, 8 Alphabits (wie die bisherigen Dateien).
"""
import os
import struct
import sys
from collections import deque

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "Media", "src", "logo-original.png")
OUT = os.path.join(ROOT, "Media")
T = 40      # Glow-Schwelle (max-Kanal)
RIM = 2     # Schutzsaum für dunkle Konturen in px
NECK = 3    # Halbbreite schmaler Verbindungen zwischen Hintergrund und Innentaschen
OBJ = 40    # "Objektpixel" für Rahmen/Kreis
GLOW_MIN = 18      # Glow-Auslauf: max-Kanal <= GLOW_MIN = reiner Schwarzrest -> alpha 0
GLOW_FULL = 150    # max-Kanal >= GLOW_FULL im Auslauf -> alpha 1 (dazwischen linear)
GLOW_SAT = 0.25    # Auslauf-Pixel unter dieser Sättigung (und dunkler als GLOW_BRIGHT) -> alpha 0
GLOW_BRIGHT = 90   # ab dieser Helligkeit zählt ein Auslauf-Pixel immer als leuchtend
PAD = 36           # Rand um das Motiv im Quadrat (Quellpixel, ~17 px bei 256)
BORDER = 4.0 / 256 # Anteil der Bildseite: ganz außen alpha 0 (>= 4 px bei 256)
FADE = 14.0 / 256  # Anteil der Bildseite: bis hierher läuft alpha linear auf den Wert hoch
MM_OBJ = 90        # Minimap: Motivkreis aus Pixeln mit max-Kanal > MM_OBJ (ohne Glow-Schweif)
MM_FILL = 0.94     # Minimap: Motivdurchmesser / Kreisdurchmesser
MM_EDGE = 1.0      # Minimap: Antialiasing der Kreiskante in Zielpixeln (64 px)
DARK_CUT_LO = 70   # dunkle Pixel (Farbe < DARK) mit alpha < DARK_CUT_LO -> alpha 0
DARK_CUT_HI = 150  # dunkle Pixel mit alpha >= DARK_CUT_HI -> deckend (Kontur bleibt geschlossen)
DARK = 40          # Messung: "dunkel" = max-Kanal der (un-premultiplizierten) Farbe < DARK


def flood_outside(mask):
    h, w = mask.shape
    seen = np.zeros_like(mask)
    dq = deque()
    for x in range(w):
        for y in (0, h - 1):
            if mask[y, x] and not seen[y, x]:
                seen[y, x] = True
                dq.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if mask[y, x] and not seen[y, x]:
                seen[y, x] = True
                dq.append((y, x))
    while dq:
        y, x = dq.popleft()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            yy, xx = y + dy, x + dx
            if 0 <= yy < h and 0 <= xx < w and mask[yy, xx] and not seen[yy, xx]:
                seen[yy, xx] = True
                dq.append((yy, xx))
    return seen


def dilate(b, r):
    out = b.copy()
    for _ in range(r):
        p = out.copy()
        p[1:] |= out[:-1]
        p[:-1] |= out[1:]
        p[:, 1:] |= out[:, :-1]
        p[:, :-1] |= out[:, 1:]
        out = p
    return out


def cutout(rgb):
    m = rgb.max(2)
    out = flood_outside(m <= T)
    # Dunkle Taschen im Motiv, die nur über schmale Hälse (<= 2*NECK px) mit dem Rand verbunden sind
    # (Lücken zwischen Ring und Laterne), bleiben schwarz und deckend statt Löcher zu bilden.
    core = ~dilate(~out, NECK)
    out = dilate(flood_outside(core), NECK) & out
    near_obj = dilate(~out, RIM)
    # Glow im Auslauf: additiv auf Schwarz -> Alpha folgt der Helligkeit (m), Farbe wird auf volle
    # Helligkeit normiert (rgb * 255 / m). Reiner Schwarzrest (m < GLOW_MIN) wird transparent.
    glow = np.clip((m - GLOW_MIN) / float(GLOW_FULL - GLOW_MIN), 0.0, 1.0)
    # Nur leuchtende (genug gesättigte oder helle) Pixel behalten Alpha, graue Dunkelreste nicht.
    sat = (m - rgb.min(2)) / np.maximum(m, 1.0)
    glow = np.where((sat >= GLOW_SAT) | (m >= GLOW_BRIGHT), glow, 0.0)
    alpha = np.where(out, glow, 1.0)
    alpha = np.where(near_obj, 1.0, alpha)
    boost = 255.0 / np.maximum(m, 1.0)
    col = np.where((out & ~near_obj)[..., None], rgb * boost[..., None], rgb)
    col = np.clip(col, 0, 255)
    return np.dstack([col, alpha * 255.0]), out


def resize_premul(rgba, size):
    a = rgba[..., 3:4] / 255.0
    pm = np.dstack([rgba[..., :3] * a, rgba[..., 3:4]]).astype(np.float32)
    chans = [np.array(Image.fromarray(pm[..., i], "F").resize((size, size), Image.LANCZOS)) for i in range(4)]
    r = np.dstack(chans)
    al = np.clip(r[..., 3:4], 0, 255) / 255.0
    rgb = np.where(al > 1e-3, r[..., :3] / np.maximum(al, 1e-3), 0)
    return np.dstack([np.clip(rgb, 0, 255), al * 255.0])


def square_crop(rgba, center, side):
    h, w = rgba.shape[:2]
    cx, cy = center
    x0, y0 = int(round(cx - side / 2)), int(round(cy - side / 2))
    out = np.zeros((side, side, 4), np.float32)
    for y in range(side):
        sy = y0 + y
        if 0 <= sy < h:
            xs0, xs1 = max(0, x0), min(w, x0 + side)
            if xs1 > xs0:
                out[y, xs0 - x0:xs1 - x0] = rgba[sy, xs0:xs1]
    return out


def write_tga(path, rgba):
    img = np.clip(np.rint(rgba), 0, 255).astype(np.uint8)
    h, w = img.shape[:2]
    hdr = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 8)
    bgra = img[::-1][..., [2, 1, 0, 3]]
    with open(path, "wb") as f:
        f.write(hdr + bgra.tobytes())


def min_circle(pts):
    """Grober Mittelpunkt+Radius des kleinsten umschließenden Kreises (Gitter-Suche)."""
    ys, xs = pts
    cx0, cy0 = (xs.min() + xs.max()) / 2, (ys.min() + ys.max()) / 2
    best = None
    for cy in np.arange(cy0 - 30, cy0 + 31, 2):
        for cx in np.arange(cx0 - 30, cx0 + 31, 2):
            r = np.sqrt((xs - cx) ** 2 + (ys - cy) ** 2).max()
            if best is None or r < best[0]:
                best = (r, cx, cy)
    return best


def main():
    img = Image.open(SRC).convert("RGB")
    rgb = np.array(img).astype(np.float32)
    rgba, _ = cutout(rgb)
    ys, xs = np.where(rgba[..., 3] > 128)
    bx0, bx1, by0, by1 = xs.min(), xs.max(), ys.min(), ys.max()
    side = int(max(bx1 - bx0, by1 - by0) + 1 + 2 * PAD)
    sq = square_crop(rgba, ((bx0 + bx1) / 2, (by0 + by1) / 2), side)
    for n in (256, 64):
        res = edge_fade(resize_premul(sq, n), n)
        write_tga(os.path.join(OUT, "logo-%d.tga" % n), res)
        measure("logo-%d" % n, res)

    # Minimap-Icon: Original (dunkler Grund) rund maskiert, Motiv groß im Kreis (MM_FILL)
    m = rgb.max(2)
    oy, ox = np.where(m > MM_OBJ)
    r, cx, cy = min_circle((oy, ox))
    S = int(2 * r / MM_FILL) + 2
    base = np.dstack([rgb, np.full(m.shape, 255.0)])
    crop = square_crop(base, (cx, cy), S)
    # Maske auf 64 px (nach dem Verkleinern), antialiased über MM_EDGE Zielpixel
    ico = resize_premul(crop, 64)
    yy, xx = np.mgrid[0:64, 0:64]
    d = np.sqrt((xx - 31.5) ** 2 + (yy - 31.5) ** 2)
    edge = np.clip((32.0 - d) / MM_EDGE + 0.5, 0, 1)
    ico[..., 3] = ico[..., 3] * edge
    write_tga(os.path.join(OUT, "minimap-icon-64.tga"), ico)
    measure("minimap-icon-64", ico)
    print("bbox", bx0, bx1, by0, by1, "side", side, "circle r=%.0f c=(%.0f,%.0f) S=%d" % (r, cx, cy, S))


def edge_fade(rgba, n):
    """Alpha am Bildrand: BORDER*n px ganz transparent, danach linear bis FADE*n (Ecken damit 0)."""
    yy, xx = np.mgrid[0:n, 0:n]
    dist = np.minimum(np.minimum(xx, n - 1 - xx), np.minimum(yy, n - 1 - yy)) + 0.5
    k = np.clip((dist - BORDER * n) / ((FADE - BORDER) * n), 0.0, 1.0)
    out = rgba.copy()
    out[..., 3] *= k
    # Dunkle Randpixel (Lanczos-Auslauf der schwarzen Kontur) entschleiern: schwach -> 0, stark -> deckend.
    dark = out[..., :3].max(2) < DARK
    a = out[..., 3]
    a = np.where(dark & (a < DARK_CUT_LO), 0.0, a)
    a = np.where(dark & (a >= DARK_CUT_HI) & (k >= 1.0), 255.0, a)
    out[..., 3] = a
    return out


def measure(name, rgba):
    a = np.rint(np.clip(rgba[..., 3], 0, 255))
    semi = (a > 0) & (a < 255)
    dark = semi & (rgba[..., :3].max(2) < DARK)
    n = a.shape[0]
    b = max(1, int(round(BORDER * n)))
    border = np.concatenate([a[:b].ravel(), a[-b:].ravel(), a[:, :b].ravel(), a[:, -b:].ravel()])
    print("%s: halbtransparent %.1f %%, davon dunkel (Farbe<%d) %.1f %%, Ecken alpha %s, Randband(%d px) max alpha %d" % (
        name, 100.0 * semi.mean(), DARK, 100.0 * dark.sum() / max(1, semi.sum()),
        [int(a[0, 0]), int(a[0, -1]), int(a[-1, 0]), int(a[-1, -1])], b, int(border.max())))


if __name__ == "__main__":
    sys.exit(main())
