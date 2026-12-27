"""Run tests/test_*.lua under Lua 5.1 via lupa. Exit 1 on any failure.

Run: uv run --with lupa python3 tests/run.py
"""
import pathlib
import sys

from lupa import lua51

root = pathlib.Path(__file__).resolve().parent.parent
lua = lua51.LuaRuntime(unpack_returned_tuples=True)
lua.globals().ROOT = str(root)
lua.execute((root / "tests" / "harness.lua").read_text())

for path in sorted((root / "tests").glob("test_*.lua")):
    print(f"-- {path.name}")
    try:
        lua.execute(path.read_text())
    except lua51.LuaError as e:
        print(f"ERROR in {path.name}: {e}")
        sys.exit(1)

sys.exit(1 if lua.eval("summary()") else 0)
