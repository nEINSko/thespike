#!/usr/bin/env python3
"""Erzeugt Changelog.lua aus CHANGELOG.md (einzige Quelle der Wahrheit).

Aufruf:  python3 tools/gen_changelog.py          # schreibt Changelog.lua
         python3 tools/gen_changelog.py --check  # nur prüfen (Exit 1 bei Abweichung)

Format von CHANGELOG.md:
    # Patchnotes
    ## 0.4.2 (29.12.2026)
    - Kurzer Satz.
Regeln (hart geprüft): neueste Version zuerst, je Version 1-4 Punkte, je Punkt max. 80 Zeichen,
keine Fachbegriffe, oberste Version = Datei VERSION.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MD = ROOT / "CHANGELOG.md"
LUA = ROOT / "Changelog.lua"
VERSION_FILE = ROOT / "VERSION"

MAX_ITEMS = 4
MAX_LEN = 80
# Begriffe, die in Patchnotes für Spieler nichts verloren haben (Kleinschreibung, Teilstring).
FORBIDDEN = ["zirkel", "anker", "debounce", "prefix", "toc", "ringpuffer", "api", "lua",
             "savedvariables", "event", "frame", "queue", "protokoll", "template", "mock",
             "refactor", "slash", "addon-nachricht", "throttle", "checksum", "parser"]

HEAD_RE = re.compile(r"^## (\d+\.\d+\.\d+) \((\d{2})\.(\d{2})\.(\d{4})\)\s*$")


def parse(text):
    """Liste von {version, date, items}; wirft ValueError bei Formfehlern."""
    entries, cur = [], None
    for n, raw in enumerate(text.splitlines(), 1):
        line = raw.rstrip()
        if not line.strip() or line.startswith("# "):
            continue
        m = HEAD_RE.match(line)
        if m:
            cur = {"version": m.group(1), "date": f"{m.group(2)}.{m.group(3)}.{m.group(4)}", "items": []}
            entries.append(cur)
        elif line.startswith("- "):
            if cur is None:
                raise ValueError(f"CHANGELOG.md Zeile {n}: Punkt vor der ersten Version")
            cur["items"].append(line[2:].strip())
        else:
            raise ValueError(f"CHANGELOG.md Zeile {n}: unerwartet: {line!r}")
    return entries


def validate(entries):
    """Liste von Fehlertexten (leer = ok)."""
    errs = []
    if not entries:
        return ["CHANGELOG.md enthält keine Version"]
    seen = set()
    prev = None
    for e in entries:
        v = e["version"]
        vt = tuple(int(x) for x in v.split("."))
        if v in seen:
            errs.append(f"{v}: doppelt")
        seen.add(v)
        if prev is not None and vt >= prev:
            errs.append(f"{v}: Reihenfolge falsch (neueste Version muss oben stehen)")
        prev = vt
        d, mth, y = (int(x) for x in e["date"].split("."))
        if not (1 <= d <= 31 and 1 <= mth <= 12):
            errs.append(f"{v}: Datum {e['date']} ungültig")
        if not 1 <= len(e["items"]) <= MAX_ITEMS:
            errs.append(f"{v}: {len(e['items'])} Punkte, erlaubt sind 1-{MAX_ITEMS}")
        for it in e["items"]:
            if len(it) > MAX_LEN:
                errs.append(f"{v}: Punkt zu lang ({len(it)} > {MAX_LEN}): {it}")
            low = it.lower()
            for w in FORBIDDEN:
                if w in low:
                    errs.append(f"{v}: Fachbegriff '{w}' in: {it}")
    return errs


def lua_str(s):
    out = s.replace("\\", "\\\\").replace('"', '\\"')
    return '"' + re.sub(r"[\x00-\x1f]", lambda m: "\\%d" % ord(m.group(0)), out) + '"'


def render(entries):
    lines = [
        "-- The Spike / Changelog.lua",
        "-- AUTOMATISCH ERZEUGT aus CHANGELOG.md (python3 tools/gen_changelog.py). NICHT von Hand ändern.",
        "local _, ns = ...",
        "ns = ns or {}",
        "",
        "ns.Changelog = {",
    ]
    for e in entries:
        lines.append(f"  {{ version = {lua_str(e['version'])}, date = {lua_str(e['date'])}, items = {{")
        for it in e["items"]:
            lines.append(f"    {lua_str(it)},")
        lines.append("  } },")
    lines.append("}")
    return "\n".join(lines) + "\n"


def current_version():
    return VERSION_FILE.read_text(encoding="utf-8").strip()


def problems():
    """Alle Probleme: Formfehler, Regelverstöße, Changelog.lua veraltet, oberste Version != VERSION."""
    try:
        entries = parse(MD.read_text(encoding="utf-8"))
    except ValueError as exc:
        return [str(exc)]
    errs = validate(entries)
    if entries and entries[0]["version"] != current_version():
        errs.append(f"oberste Version in CHANGELOG.md ({entries[0]['version']}) != VERSION ({current_version()})")
    want = render(entries)
    have = LUA.read_text(encoding="utf-8") if LUA.exists() else None
    if have != want:
        errs.append("Changelog.lua passt nicht zu CHANGELOG.md (python3 tools/gen_changelog.py ausführen)")
    return errs


def generate():
    """Schreibt Changelog.lua; wirft ValueError bei Formfehlern/Regelverstößen/falscher Version."""
    entries = parse(MD.read_text(encoding="utf-8"))
    errs = validate(entries)
    if entries and entries[0]["version"] != current_version():
        errs.append(f"oberste Version in CHANGELOG.md ({entries[0]['version']}) != VERSION ({current_version()})")
    if errs:
        raise ValueError("\n".join(errs))
    LUA.write_text(render(entries), encoding="utf-8", newline="\n")
    return LUA


if __name__ == "__main__":
    if "--check" in sys.argv:
        errs = problems()
        for e in errs:
            print("FEHLER:", e)
        sys.exit(1 if errs else 0)
    try:
        print("geschrieben:", generate())
    except ValueError as exc:
        print("FEHLER:", exc)
        sys.exit(1)
