#!/usr/bin/env python3
"""Baut TheSpike-<version>.zip (Ordner TheSpike/ im ZIP-Root). Version aus VERSION-Datei,
wird in die TOCs im ZIP geschrieben (## Version). Aufruf: python3 build.py"""
import pathlib, re, sys, zipfile

ROOT = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT / "tools"))
import gen_changelog

# Changelog.lua frisch aus CHANGELOG.md erzeugen (bricht ab, wenn die Regeln verletzt sind).
try:
    gen_changelog.generate()
except ValueError as exc:
    sys.exit("CHANGELOG.md fehlerhaft:\n" + str(exc))
NAME = "TheSpike"  # Ordnername im ZIP = TOC-Basisname
version = (ROOT / "VERSION").read_text().strip()
out_dir = ROOT / "dist"
out_dir.mkdir(exist_ok=True)
out = out_dir / f"{NAME}-{version}.zip"

files = sorted(p for p in ROOT.rglob("*")
               if p.is_file() and p.suffix in {".lua", ".toc", ".md", ".xml", ".tga"}
               and p.name != "DEVELOPMENT.md"
               and not any(part in {"dist", ".git", "tests", "tools"} for part in p.relative_to(ROOT).parts))
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for p in files:
        rel = p.relative_to(ROOT).as_posix()
        data = p.read_bytes()
        if p.suffix == ".toc":
            txt = data.decode("utf-8")
            txt = re.sub(r"(?m)^## Version:.*$", f"## Version: {version}", txt)
            data = txt.encode("utf-8")
        z.writestr(f"{NAME}/{rel}", data)
print(out)
for n in zipfile.ZipFile(out).namelist():
    print("  ", n)
