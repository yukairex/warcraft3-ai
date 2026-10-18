"""Build AI maps: bundle src/*.lua, append to each base map's war3map.lua,
write dist/<Map>_AI.w3x.

    python3 tools/build.py            # all maps in maps/base
    python3 tools/build.py EchoIsles  # one map
"""
import glob
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from mpq import MPQ  # noqa: E402


def bundle():
    parts = ["-- ===== Warcraft companion AI (generated, do not edit) =====\n"]
    for path in sorted(glob.glob(os.path.join(ROOT, "src", "*.lua"))):
        name = os.path.basename(path)
        with open(path, encoding="utf-8") as f:
            parts.append("-- ----- %s -----\ndo\n%s\nend\n" % (name, f.read()))
    return "".join(parts)


def luac_check(path):
    luac = shutil.which("luac5.3") or shutil.which("luac")
    if luac is None:
        print("  (luac not found, skipping syntax check)")
        return
    subprocess.run([luac, "-p", path], check=True)


def build_map(src_map, ai_code, out_dir):
    name = os.path.splitext(os.path.basename(src_map))[0]
    m = MPQ(src_map)
    if not m.has("war3map.lua"):
        raise SystemExit("%s: no war3map.lua (map script must be Lua)" % name)
    script = m.read("war3map.lua").decode("utf-8")
    if "MeleeStartingAI()" not in script:
        print("  warning: %s never calls MeleeStartingAI(); the AI won't start" % name)
    merged = script.rstrip() + "\n\n" + ai_code
    os.makedirs(out_dir, exist_ok=True)
    lua_out = os.path.join(out_dir, name + "_AI.lua")
    with open(lua_out, "w", encoding="utf-8") as f:
        f.write(merged)
    luac_check(lua_out)
    out = os.path.join(out_dir, name + "_AI.w3x")
    m.write_patched(out, replace={"war3map.lua": merged.encode("utf-8")})
    # read back to prove the archive is valid
    assert MPQ(out).read("war3map.lua").decode("utf-8") == merged
    print("  %s  (%d KB)" % (os.path.relpath(out, ROOT), os.path.getsize(out) // 1024))
    return out


def main():
    want = sys.argv[1:]
    code = bundle()
    out_dir = os.path.join(ROOT, "dist")
    maps = sorted(glob.glob(os.path.join(ROOT, "maps", "base", "*.w3x")))
    if want:
        maps = [p for p in maps if any(w.lower() in os.path.basename(p).lower() for w in want)]
    if not maps:
        raise SystemExit("no maps found in maps/base")
    print("bundle: %d lines" % code.count("\n"))
    for p in maps:
        build_map(p, code, out_dir)


if __name__ == "__main__":
    main()
