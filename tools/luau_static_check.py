"""Dependency-free structural checker for Luau sources: block/bracket balance and undefined global names.
It is a safety net for environments without a Luau interpreter, not a type checker. Usage: python3 tools/luau_static_check.py FILE..."""
import sys, re

GLOBALS = set("""game workspace Enum Instance UDim2 UDim Vector2 Vector3 Color3 ColorSequence ColorSequenceKeypoint NumberSequence NumberSequenceKeypoint NumberRange
TweenInfo Rect CFrame getcustomasset gethui getsynasset isfile isfolder makefolder readfile writefile TweenInfo math string table os task pcall xpcall type typeof tostring tonumber ipairs pairs select setmetatable getmetatable rawget rawset rawequal
assert error warn print next unpack coroutine utf8 buffer bit32 tick time wait spawn delay require script shared _G _VERSION debug Random Font DateTime ctx""".split())
KEYWORDS = set("and break do else elseif end false for function if in local nil not or repeat return then true until while continue".split())

def tokenize(src):
    toks = []; i = 0; n = len(src); line = 1
    while i < n:
        c = src[i]
        if c == "\n": line += 1; i += 1; continue
        if c in " \t\r": i += 1; continue
        if src.startswith("--", i):
            m = re.match(r"--\[(=*)\[", src[i:])
            if m:
                close = "]" + m.group(1) + "]"; j = src.find(close, i)
                j = n if j < 0 else j + len(close)
                line += src[i:j].count("\n"); i = j; continue
            j = src.find("\n", i); i = n if j < 0 else j; continue
        m = re.match(r"\[(=*)\[", src[i:])
        if m:
            close = "]" + m.group(1) + "]"; j = src.find(close, i)
            j = n if j < 0 else j + len(close)
            toks.append(("str", src[i:j], line)); line += src[i:j].count("\n"); i = j; continue
        if c in "\"'":
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == "\\": j += 1
                if j < n and src[j] == "\n": line += 1
                j += 1
            toks.append(("str", src[i:j+1], line)); i = j + 1; continue
        m = re.match(r"0[xX][0-9a-fA-F_]+|\d[\d_]*\.?\d*(?:[eE][+-]?\d+)?|\.\d+", src[i:])
        if m and (c.isdigit() or (c == "." and i + 1 < n and src[i+1].isdigit())):
            toks.append(("num", m.group(0), line)); i += len(m.group(0)); continue
        m = re.match(r"[A-Za-z_][A-Za-z0-9_]*", src[i:])
        if m:
            w = m.group(0); toks.append(("kw" if w in KEYWORDS else "name", w, line)); i += len(w); continue
        for op in ("...", "..", "==", "~=", "<=", ">=", "+=", "-=", "*=", "/=", "//", "..=", "::", "->"):
            if src.startswith(op, i):
                if op == "..=" : pass
                toks.append(("op", op, line)); i += len(op); break
        else:
            toks.append(("op", c, line)); i += 1
    return toks

def check(path):
    src = open(path, encoding="utf-8").read()
    toks = tokenize(src)
    problems = []
    # block + bracket balance
    stack = []; br = []; pairs = {")": "(", "]": "[", "}": "{"}
    for k, (t, v, ln) in enumerate(toks):
        if t == "kw":
            if v in ("function", "if", "do", "repeat"): stack.append((v, ln))
            elif v == "end":
                if not stack or stack[-1][0] == "repeat": problems.append(f"line {ln}: stray 'end'")
                else: stack.pop()
            elif v == "until":
                if not stack or stack[-1][0] != "repeat": problems.append(f"line {ln}: stray 'until'")
                else: stack.pop()
        elif t == "op":
            if v in "([{": br.append((v, ln))
            elif v in pairs:
                if not br or br[-1][0] != pairs[v]: problems.append(f"line {ln}: bracket mismatch '{v}' (open: {br[-1] if br else None})")
                else: br.pop()
    for o, ln in stack: problems.append(f"line {ln}: unclosed '{o}'")
    for o, ln in br: problems.append(f"line {ln}: unclosed '{o}'")
    # name resolution
    scopes = [set(GLOBALS)]; kinds = []
    undefined = {}
    def declare(nm): scopes[-1].add(nm)
    def known(nm): return any(nm in s for s in scopes)
    bstack = []  # bracket kind stack for key detection
    i = 0; n = len(toks)
    while i < n:
        t, v, ln = toks[i]
        prev = toks[i-1] if i else (None, "", 0)
        nxt = toks[i+1] if i + 1 < n else (None, "", 0)
        if t == "op" and v in ("(", "["): bstack.append(v)
        elif t == "op" and v == "{": bstack.append("{")
        elif t == "op" and v in (")", "]", "}") and bstack: bstack.pop()
        if t == "kw":
            if v == "local":
                if nxt[1] == "function":
                    declare(toks[i+2][1]); i += 1; continue
                j = i + 1; names = []
                while j < n and toks[j][0] == "name":
                    names.append(toks[j][1]); j += 1
                    if toks[j][1] == ":":   # type annotation: skip
                        j += 2
                    if toks[j][1] == ",": j += 1
                    else: break
                # declare after RHS is scanned: do deferred by scanning RHS now
                if j < n and toks[j][1] == "=":
                    # scan RHS tokens until a statement boundary at bracket depth 0: approximate by processing normally, then declare
                    pending = names; i = j + 1
                    # process RHS in a nested loop with same logic by recursion-lite: set marker
                    deferred.append((len(kinds), pending)) if False else None
                    for nm in names: declare(nm)   # accept rare self-reference false-negatives
                else:
                    for nm in names: declare(nm)
                    i = j
                continue
            if v == "function":
                j = i + 1; fname = []
                while j < n and toks[j][1] != "(":
                    fname.append(toks[j]); j += 1
                if fname:
                    first = fname[0][1]
                    if len(fname) == 1: declare(first)
                    elif not known(first): undefined.setdefault(first, []).append(fname[0][2])
                j += 1; params = []
                while j < n and toks[j][1] != ")":
                    if toks[j][0] == "name": params.append(toks[j][1])
                    if toks[j][1] == "..." : params.append("...")
                    j += 1
                if any(x[1] == ":" for x in fname): params.append("self")
                scopes.append(set(params)); kinds.append("fn"); bstack.append("(")  # params already consumed; fix below
                bstack.pop()
                i = j + 1; continue
            if v == "for":
                j = i + 1; names = []
                while j < n and toks[j][1] not in ("=", "in"):
                    if toks[j][0] == "name": names.append(toks[j][1])
                    j += 1
                scopes.append(set(names)); kinds.append("for"); i = j + 1; continue
            if v == "while": scopes.append(set()); kinds.append("while"); i += 1; continue
            if v == "if": scopes.append(set()); kinds.append("if"); i += 1; continue
            if v == "repeat": scopes.append(set()); kinds.append("repeat"); i += 1; continue
            if v == "do":
                if kinds and kinds[-1] in ("for", "while") and not getattr(check, "_x", None):
                    # the do of a for/while: already has its scope; mark so the matching end pops once
                    kinds[-1] = kinds[-1] + "_do"
                else:
                    scopes.append(set()); kinds.append("do")
                i += 1; continue
            if v in ("end", "until"):
                if kinds: kinds.pop(); scopes.pop()
                i += 1; continue
            i += 1; continue
        if t == "name":
            if prev[1] in (".", ":"): i += 1; continue
            if bstack and bstack[-1] == "{" and nxt[1] == "=" and prev[1] in ("{", ",", ";"): i += 1; continue
            if not known(v): undefined.setdefault(v, []).append(ln)
        i += 1
    for nm, lines in sorted(undefined.items()):
        problems.append(f"undefined name '{nm}' (lines {lines[:4]})")
    return problems

if __name__ == "__main__":
    bad = 0
    for p in sys.argv[1:]:
        res = check(p)
        print(("OK   " if not res else "FAIL ") + p)
        for r in res[:40]: print("   -", r)
        bad += bool(res)
    sys.exit(1 if bad else 0)
