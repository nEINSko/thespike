#!/usr/bin/env python3
"""Syntaxcheck (Lua-Parser via lupa) + Mock-Lauf für beide TOCs.
Aufruf: PYTHONPATH=<lupa-Pfad> python3 tests/run_tests.py"""
import pathlib, sys
from lupa import LuaRuntime

ROOT = pathlib.Path(__file__).resolve().parent.parent
rc = 0

# 1) Syntax
lua = LuaRuntime()
for p in sorted(ROOT.rglob("*.lua")):
    if "dist" in p.parts:
        continue
    ok, err = lua.eval("function(s,n) local f,e=load(s,n) return f~=nil,e end")(p.read_text(encoding="utf-8"), "@" + p.name)
    print(("OK   " if ok else "FAIL ") + str(p.relative_to(ROOT)), "" if ok else err)
    rc |= 0 if ok else 1

# 2) TOC-Dateien existieren
for toc in ("TheSpike.toc", "TheSpike_Forever.toc"):
    for line in (ROOT / toc).read_text(encoding="utf-8").splitlines():
        if line.strip().endswith(".lua"):
            if not (ROOT / line.strip().replace("\\", "/")).exists():
                print("FAIL TOC verweist auf fehlende Datei:", toc, line); rc = 1

# 3) Mock-Lauf je TOC
for toc in ("TheSpike.toc", "TheSpike_Forever.toc"):
    rt = LuaRuntime()
    g = rt.globals()
    g.ROOT_DIR = str(ROOT); g.TOC = toc
    print("--- Mock-Lauf", toc)
    fails = rt.execute((ROOT / "tests" / "mock_ui.lua").read_text(encoding="utf-8"))
    chat = [str(m) for m in g.CHAT.values()]
    for m in chat:
        if "Fehler" in m or "UI-Fehler" in m:
            print("Chat-Fehler:", m)
    rc |= 1 if fails else 0

# 4) Gildensync-Mock: mehrere simulierte Clients, Fake-Netz
for toc in ("TheSpike.toc", "TheSpike_Forever.toc"):
    rt = LuaRuntime()
    g = rt.globals()
    g.ROOT_DIR = str(ROOT); g.TOC = toc
    print("--- Sync-Lauf", toc)
    fails = rt.execute((ROOT / "tests" / "mock_sync.lua").read_text(encoding="utf-8"))
    rc |= 1 if fails else 0
sys.exit(rc)
