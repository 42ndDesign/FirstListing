"""Compile every addon .lua file under Lua 5.1 (catches syntax errors in files the tests don't load)."""
import pathlib, sys
from lupa import lua51
root = pathlib.Path(__file__).resolve().parent.parent
lua = lua51.LuaRuntime()
check = lua.eval("function(src, name) local f, err = loadstring(src, name); return err end")
bad = 0
for p in sorted(q for q in root.glob("*.lua") if q.is_file()):  # CI has a .lua/ folder
    err = check(p.read_text(), "@" + p.name)
    if err:
        bad += 1
        print("SYNTAX", err)
print("syntax ok" if not bad else f"{bad} file(s) failed")
sys.exit(1 if bad else 0)
