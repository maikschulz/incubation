"""A static call graph of Incubation.exe with the virtual calls resolved by slot (over-approximated).

    ../../.venv/bin/python vcalls.py 0x4a61ec                 # who can reach this routine; the game-code roots and a shortest path from each
    ../../.venv/bin/python vcalls.py 0x4a61ec --from 0x405350 # a shortest path from a routine to it, if any

Nodes are function entries: every `call rel32` target, plus every code pointer in a run of two or more of them in .rdata (a vtable). Edges: `call rel32`,
a `jmp rel32` to another entry (thunks), and `call [reg + disp]` (disp a multiple of 4 below 0x200) linked to the entry in slot disp/4 of **every** vtable whose routine pops as many
arguments as the call site pushed (`ret N` against the pushes between the call and the instruction before the previous call or the prologue; thunks that
`jmp` to another routine take its count; a site that reads eax right after the call cannot be a routine listed in `void_routines`), so a path found here is a candidate, never a proof; no path is a proof that the code never calls the routine (a call through a data table other than a vtable, or a
`call reg`, is not followed). Slots are counted from the start of each run of code pointers; the pointer before it is the RTTI locator and is not a slot.
"""
import sys, struct, bisect, collections, re
sys.argv, _argv = [sys.argv[0]], sys.argv
import exe
sys.argv = _argv

TEXT, TEXT_VA = exe.TEXT, exe.TEXT_VA
TEXT_END = TEXT_VA + len(TEXT)

def in_text(v): return TEXT_VA <= v < TEXT_END

def vtables():
    """list of (start va, [entries])"""
    out = []
    for s in exe.pe.sections:
        name = s.Name.rstrip(b"\0").decode()
        if name == ".text": continue
        d = s.get_data(); va = exe.base + s.VirtualAddress
        run, start = [], None
        for i in range(0, len(d) - 3, 4):
            v = struct.unpack_from("<I", d, i)[0]
            if in_text(v):
                if not run: start = va + i
                run.append(v)
            else:
                if len(run) >= 2: out.append((start, run))
                run = []
        if len(run) >= 2: out.append((start, run))
    return out

def build():
    vts = vtables()
    ents = set()
    for i in range(len(TEXT) - 5):
        if TEXT[i] == 0xe8:
            t = TEXT_VA + i + 5 + struct.unpack_from("<i", TEXT, i + 1)[0]
            if in_text(t): ents.add(t)
    for _, run in vts: ents.update(run)
    ents = sorted(ents)
    slot = collections.defaultdict(set)
    for _, run in vts:
        for k, e in enumerate(run): slot[k].add(e)
    edges = collections.defaultdict(set)
    retn, jmp_to, sites = {}, {}, []
    for n, e in enumerate(ents):
        end = ents[n + 1] if n + 1 < len(ents) else TEXT_END
        window = []
        for ins in exe.md.disasm(TEXT[e - TEXT_VA:end - TEXT_VA], e):
            if ins.mnemonic == "ret" and e not in retn:
                retn[e] = int(ins.op_str, 16) // 4 if ins.op_str else 0
            if ins.mnemonic == "jmp" and ins.bytes[0] == 0xe9 and e not in jmp_to and len(window) <= 2:
                jmp_to[e] = ins.address + 5 + struct.unpack_from("<i", ins.bytes, 1)[0]
            if ins.mnemonic == "call" and re.search(r"\[e[a-z]{2}( \+ 0x[0-9a-f]+)?\]$", ins.op_str):
                pushes = 0
                for w in reversed(window[-14:]):
                    if w.mnemonic in ("call", "ret", "jmp") or w.mnemonic.startswith("j"): break
                    if w.mnemonic == "push": pushes += 1
                    if w.op_str.startswith("ebp, esp") or w.mnemonic == "sub" and w.op_str.startswith("esp"): pushes = max(0, pushes - 0); break
                sites.append([e, ins, pushes, False])
            if sites and sites[-1][1].address + sites[-1][1].size == ins.address and not sites[-1][3]:
                # the instruction after the call: does it read the result (eax)?
                sites[-1][3] = bool(re.search(r"\beax\b", ins.op_str.split(",")[-1] if ins.mnemonic == "mov" else ins.op_str))
            window.append(ins)
            if ins.mnemonic in ("call", "jmp") and ins.bytes[0] in (0xe8, 0xe9) and len(ins.bytes) == 5:
                t = ins.address + 5 + struct.unpack_from("<i", ins.bytes, 1)[0]
                if t in set_ents and t != e: edges[e].add(t)
    voids = set(void_routines)
    def pops(f, depth=0):
        if f in retn: return retn[f]
        if f in jmp_to and depth < 4: return pops(jmp_to[f], depth + 1)
        return None
    for e, ins, pushes, uses in sites:
        m = re.search(r"\+ (0x[0-9a-f]+)\]$", ins.op_str)
        d = int(m.group(1), 16) if m else 0
        if d % 4 or d >= 0x200: continue
        for f in slot[d // 4]:
            if pops(f) in (pushes, None) and not (uses and f in voids): edges[e].add(f)
    return ents, edges

set_ents = set()
# routines known to return nothing a caller could read (the hide method: its eax is whatever `0x49da33` left); a call that uses eax after it is a different slot-10 method
void_routines = [0x4a61ec]

def owner(ents, a):
    i = bisect.bisect_right(ents, a) - 1
    return ents[i]

def main():
    global set_ents
    args = sys.argv[1:]
    target = int(args[0], 16)
    ents, edges = build_with_set()
    tgt = owner(ents, target)
    rev = collections.defaultdict(set)
    for a, bs in edges.items():
        for b in bs: rev[b].add(a)
    # backwards closure with parents for a path
    parent = {tgt: None}; q = collections.deque([tgt])
    while q:
        x = q.popleft()
        for y in rev[x]:
            if y not in parent: parent[y] = x; q.append(y)
    if "--from" in args:
        src = owner(ents, int(args[args.index("--from") + 1], 16))
        if src not in parent: print("no path from 0x%x to 0x%x" % (src, tgt)); return
        p, x = [], src
        while x is not None: p.append(x); x = parent[x]
        print(" -> ".join("0x%x" % v for v in p)); return
    game = [x for x in parent if x < 0x4a0000 and x != tgt]
    print("0x%x is reached from %d routines (%d below 0x4a0000)" % (tgt, len(parent) - 1, len(game)))
    for x in sorted(game)[:60]:
        p, y = [], x
        while y is not None: p.append(y); y = parent[y]
        print("  0x%x: %s" % (x, " -> ".join("%x" % v for v in p[:8])))

def build_with_set():
    global set_ents
    # entries must be known before the edges: do the cheap first pass here
    vts = vtables()
    s = set()
    for i in range(len(TEXT) - 5):
        if TEXT[i] == 0xe8:
            t = TEXT_VA + i + 5 + struct.unpack_from("<i", TEXT, i + 1)[0]
            if in_text(t): s.add(t)
    for _, run in vts: s.update(run)
    set_ents = s
    return build()

if __name__ == "__main__": main()
