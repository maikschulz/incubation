"""The mission-script command dispatcher of Incubation.exe (0x442de0): command name -> handler, and which handlers the ledger has not seen.

    ../../.venv/bin/python script_dispatch.py            # every command, its handler and whether the handler is cited in the ledger
    ../../.venv/bin/python script_dispatch.py --unused   # only commands that no real mission script (Missions/*.lcl) uses

0x442de0 takes the command word, jumps on its first letter (`A`...`V`, table 0x4447bc) and compares it with each name of that
letter (strings at 0x4c5xxx); a match calls the command's handler and returns 1. Handlers are thin wrappers (16-384 bytes) around
the routine that does the work (`Platform` 0x4422b0 -> 0x412a00 ...). Found 2026-12-08: 94 commands.
"""
import sys, os, re, glob, bisect
argv = sys.argv[1:]
sys.argv = [sys.argv[0]]
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import exe, coverage

START, END = 0x442de0, 0x444800

def table():
    out, cur = [], None
    for i in exe.md.disasm(exe.read(START, END - START), START):
        if i.mnemonic == "mov" and i.op_str.startswith("eax, 0x4c"):
            s = exe.read(int(i.op_str.split(", ")[1], 16), 40).split(b"\0")[0]
            if s and all(32 <= c < 127 for c in s): cur = s.decode()
        elif i.mnemonic == "call" and cur:
            out.append((cur, int(i.op_str, 16))); cur = None
    return out

def usage():
    """command -> number of uses in the mission scripts (inverted text, `bytes ^ 0xff`)."""
    count = {}
    for f in glob.glob(os.path.join(exe.ROOT, "Missions", "*.lcl")):
        text = bytes(b ^ 0xFF for b in open(f, "rb").read()).decode("latin1")
        for m in re.finditer(r"([A-Za-z_]\w*)\s*\(", text): count[m.group(1)] = count.get(m.group(1), 0) + 1
    return count

if __name__ == "__main__":
    ents, size, by_fn, _ = coverage.build()
    used = usage()
    for name, handler in table():
        e = ents[bisect.bisect_right(ents, handler) - 1]
        if "--unused" in argv and used.get(name): continue
        print("%-24s handler 0x%x (%3d bytes) %-7s uses in missions: %d" % (name, handler, size[e], "cited" if e in by_fn else "-", used.get(name, 0)))
