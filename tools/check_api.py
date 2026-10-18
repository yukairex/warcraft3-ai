"""Static check of src/*.lua against the game API (tools/api/common.j,
Blizzard.j): every Capitalized global we call must exist with the right
argument count, every CONSTANT we read must be defined.

Our own code never defines Capitalized globals (it lives under WAI), so any
Capitalized call is a game API call — except the few listed in OURS.
"""
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
API = os.path.join(ROOT, "tools", "api")

OURS = {"MeleeStartingAI", "WAI"}
LUA_BUILTINS = {"FourCC"}  # Reforged Lua helper, not in common.j


def parse_api():
    funcs, names = {}, set()
    sig = re.compile(r"^\s*(?:constant\s+)?(?:native|function)\s+(\w+)\s+takes\s+(.+?)\s+returns\s+(\w+)")
    glob_re = re.compile(r"^\s*(?:constant\s+)?\w+\s+(?:array\s+)?(\w+)\s*(?:=|$)")
    for fn in ("common.j", "Blizzard.j"):
        in_globals = False
        with open(os.path.join(API, fn), encoding="utf-8", errors="replace") as f:
            for line in f:
                s = line.split("//")[0]
                if re.match(r"^\s*globals\b", s):
                    in_globals = True
                    continue
                if re.match(r"^\s*endglobals\b", s):
                    in_globals = False
                    continue
                m = sig.match(s)
                if m:
                    args = m.group(2).strip()
                    n = 0 if args == "nothing" else len(args.split(","))
                    funcs[m.group(1)] = (n, m.group(3))
                    continue
                if in_globals:
                    g = glob_re.match(s)
                    if g:
                        names.add(g.group(1))
    return funcs, names


def strip_lua(src):
    src = re.sub(r"--\[\[.*?\]\]", "", src, flags=re.S)
    src = re.sub(r"--[^\n]*", "", src)
    src = re.sub(r'"(?:\\.|[^"\\])*"', '""', src)
    src = re.sub(r"'(?:\\.|[^'\\])*'", "''", src)
    return src


OPEN_KW = {"function", "if", "do", "repeat"}
CLOSE_KW = {"end", "until"}


def count_args(src, start):
    """src[start] == '(' ; returns (#top-level args, end index).
    Commas inside nested brackets or function...end blocks don't count."""
    depth, n, i, nonempty = 0, 0, start, False
    while i < len(src):
        c = src[i]
        if c.isalpha() or c == "_":
            j = i
            while j < len(src) and (src[j].isalnum() or src[j] == "_"):
                j += 1
            word = src[i:j]
            if word in OPEN_KW:
                depth += 1
            elif word in CLOSE_KW:
                depth -= 1
            if depth >= 1:
                nonempty = True
            i = j
            continue
        if c in "([{":
            depth += 1
            if depth > 1:
                nonempty = True
        elif c in ")]}":
            depth -= 1
            if depth == 0:
                return (n + 1 if nonempty else 0), i
        elif c == "," and depth == 1:
            n += 1
        elif depth >= 1 and not c.isspace():
            nonempty = True
        i += 1
    return -1, i


def main():
    funcs, names = parse_api()
    errors = 0
    for path in sorted(glob.glob(os.path.join(ROOT, "src", "*.lua"))):
        src = strip_lua(open(path, encoding="utf-8").read())
        rel = os.path.relpath(path, ROOT)
        local_names = set()
        for decl in re.finditer(r"\blocal\s+(?:function\s+)?([\w\s,]+?)\s*(?:=|\(|\n)", src):
            local_names.update(n.strip() for n in decl.group(1).split(","))
        for m in re.finditer(r"(?<![\w.:])([A-Z]\w*)\s*(\()?", src):
            name, call = m.group(1), m.group(2)
            line = src.count("\n", 0, m.start()) + 1
            if name in OURS or name in LUA_BUILTINS or name in local_names:
                continue
            if re.match(r"\s*=(?!=)", src[m.end(1):]):
                continue  # table key or assignment target
            prev = src[max(0, m.start() - 9):m.start()]
            if re.search(r"function\s+$", prev):
                continue
            if call:
                if name not in funcs:
                    print("%s:%d unknown function %s" % (rel, line, name))
                    errors += 1
                    continue
                n, _ = count_args(src, m.end() - 1)
                if n != funcs[name][0]:
                    print("%s:%d %s takes %d args, called with %d" % (rel, line, name, funcs[name][0], n))
                    errors += 1
            elif name.isupper() or "_" in name:
                if name not in names and name not in funcs:
                    print("%s:%d unknown constant %s" % (rel, line, name))
                    errors += 1
    print("api check: %d problem(s), %d natives/functions known" % (errors, len(funcs)))
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()
