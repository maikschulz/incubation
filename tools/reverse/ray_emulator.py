"""Runs the executable's line test `CheckLineOfSightEx` (`0x46c460`, with its ray `0x46c720` and the direction `0x46d400`) in an x86 emulator on random scenes and writes the cases with the executable's answers to
`Tests/IncubationKitTests/rayCases.json`: the reference for `GameState.lineCover`. The cell lookup `0x42f730` and the unit lookup `0x477ae0` are replaced by small routines over a table the script builds; the single-player
mode tests `0x43b700` (one human) and `0x43b1f0` (not a network game) are fixed. Requires: pip install unicorn pefile
    .venv/bin/python ray_emulator.py [count]
"""
import json, os, random, struct, sys
import pefile
from unicorn import Uc, UC_ARCH_X86, UC_MODE_32, UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_EIP, UC_X86_REG_ESP, UC_X86_REG_EAX, UC_X86_REG_FPCW

ROOT = os.environ.get("INCUBATION_DATA", os.path.expanduser("~/Games/incubation-original/app"))
path = os.path.join(ROOT, "Incubation.exe")
pe = pefile.PE(path)
base = pe.OPTIONAL_HEADER.ImageBase
raw = open(path, "rb").read()
uc = Uc(UC_ARCH_X86, UC_MODE_32)
uc.mem_map(base, (pe.OPTIONAL_HEADER.SizeOfImage + 0xFFFFF) & ~0xFFF)
uc.mem_write(base, raw[: pe.OPTIONAL_HEADER.SizeOfHeaders])
for s in pe.sections:
    uc.mem_write(base + s.VirtualAddress, raw[s.PointerToRawData: s.PointerToRawData + s.SizeOfRawData])
STACK, SENTINEL, CELLS, UNITS = 0x6000000, 0x7FFF000, 0x8000000, 0x9000000
uc.mem_map(STACK, 0x100000); uc.mem_map(SENTINEL, 0x1000); uc.mem_write(SENTINEL, b"\xf4")
uc.mem_map(CELLS, 0x100000); uc.mem_map(UNITS, 0x100000)
uc.reg_write(UC_X86_REG_FPCW, 0x27F)
W = 16
uc.mem_write(0x4ae7b6, bytes.fromhex("83EC04DB0C2458C3"))           # _ftol: truncate st(0) into eax
uc.mem_write(0x43b700, bytes.fromhex("B801000000C3"))               # one human player
uc.mem_write(0x43b1f0, bytes.fromhex("31C0C3"))                     # not a network game
# 0x42f730(x, y) -> CELLS + (y * W + x) * 0x20 ; 0x477ae0(id) -> UNITS + id * 0x5b
uc.mem_write(0x42f730, bytes.fromhex("8B442404" "8B4C2408" "C1E104" "01C8" "C1E005" "05" + struct.pack("<I", CELLS).hex() + "C3"))
uc.mem_write(0x477ae0, bytes.fromhex("8B442404" "6BC05B" "05" + struct.pack("<I", UNITS).hex() + "C3"))
# the first: eax=x; ecx=y; ecx<<=4 (W=16); eax+=ecx; eax<<=5; eax+=CELLS

HEIGHT_TABLE = 0x51c09c            # byte at +0x7e * type: the unit type's height byte
TYPE_HEIGHTS = [10, 18, 24, 30]
for t, h in enumerate(TYPE_HEIGHTS): uc.mem_write(HEIGHT_TABLE + t * 0x7E, bytes([h]))

def run(cells, units, a, z1, b, z2, flag):
    for y in range(W):
        for x in range(W):
            rec = CELLS + (y * W + x) * 0x20
            h, occ = cells[y][x]
            uc.mem_write(rec, bytes(0x20))
            uc.mem_write(rec + 1, struct.pack("<i", h)); uc.mem_write(rec + 7, struct.pack("<H", occ)); uc.mem_write(rec + 9, bytes([x, y]))
    for i, (x, y, t) in enumerate(units):
        rec = UNITS + i * 0x5B
        uc.mem_write(rec, bytes(0x5B)); uc.mem_write(rec + 0x42, bytes([x, y])); uc.mem_write(rec + 0x4C, bytes([t]))
    out = STACK + 0x70000
    uc.mem_write(out, struct.pack("<i", -1))
    esp = STACK + 0x80000 - 40
    uc.mem_write(esp, struct.pack("<I", SENTINEL) + struct.pack("<iiiiiiiI", a[0], a[1], z1, b[0], b[1], z2, flag, out))
    uc.reg_write(UC_X86_REG_ESP, esp)
    uc.emu_start(0x46c460, SENTINEL, count=2_000_000)
    return struct.unpack("<i", uc.mem_read(out, 4))[0], uc.reg_read(UC_X86_REG_EAX)

random.seed(int(os.environ.get("SEED", "7")))
count = int(sys.argv[1]) if len(sys.argv) > 1 else 400
cases = []
while len(cases) < count:
    cells = [[[random.choice([0, 0, 0, 0, 800, 2000, 2400, 3000, 6400, 1600]) if random.random() < 0.3 else 0, 0xFFFF] for _ in range(W)] for _ in range(W)]
    units = []
    want = random.randint(2, 5)
    while len(units) < want:
        x, y = random.randrange(W), random.randrange(W)
        if any((x, y) == (u[0], u[1]) for u in units): continue
        units.append((x, y, random.randrange(4)))
    for i, (x, y, t) in enumerate(units): cells[y][x][1] = i
    a = (units[0][0], units[0][1]); b = (units[1][0], units[1][1])
    z1 = random.choice([2240, 2880, 800 + 1600, 0xc80 + 2240]) + cells[a[1]][a[0]][0]
    z2 = random.choice([2240, 2880, 1000, 0xc80 + 2240]) + cells[b[1]][b[0]][0]
    flag = random.choice([0, 1, 1])
    cover, ret = run(cells, units, a, z1, b, z2, flag)
    assert ret == 1, (a, b, ret)
    cases.append({"heights": [cells[y][x][0] for y in range(W) for x in range(W)], "units": [list(u) for u in units], "a": list(a), "z1": z1, "b": list(b), "z2": z2, "single": flag == 0, "cover": cover})
from collections import Counter
print(Counter(c["cover"] for c in cases))
out = os.path.join(os.path.dirname(__file__), "..", "..", "Tests", "IncubationKitTests", "rayCases.json")
json.dump(cases, open(out, "w"))
print("wrote", len(cases), "cases to", os.path.normpath(out))
