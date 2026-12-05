"""Runs the executable's direction classifier `0x46a760(x1, y1, x2, y2)` (the direction code from (x2, y2) toward (x1, y1) in `0x4308c0`'s numbering, used by the arc check `0x4790f0`)
over a grid of offsets and prints the table: the reference for `Facing.nearest(to:)`. Requires: pip install unicorn pefile
    .venv/bin/python dir_emulator.py [radius]
"""
import os, struct, sys
import pefile
from unicorn import Uc, UC_ARCH_X86, UC_MODE_32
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
STACK, SENTINEL = 0x6000000, 0x7FFF000
uc.mem_map(STACK, 0x100000); uc.mem_map(SENTINEL, 0x1000); uc.mem_write(SENTINEL, b"\xf4")
uc.reg_write(UC_X86_REG_FPCW, 0x27F)
print("thresholds", struct.unpack("<ddd", uc.mem_read(0x4b15d0, 24)))

def direction(x1, y1, x2, y2):
    esp = STACK + 0x80000 - 20
    uc.mem_write(esp, struct.pack("<Iiiii", SENTINEL, x1, y1, x2, y2))
    uc.reg_write(UC_X86_REG_ESP, esp)
    uc.emu_start(0x46a760, SENTINEL, count=10000)
    return uc.reg_read(UC_X86_REG_EAX)

R = int(sys.argv[1]) if len(sys.argv) > 1 else 4
print("rows dy = -R..R (top to bottom), columns dx = -R..R; the code for a target at (x + dx, y + dy) seen from (x, y)")
for dy in range(-R, R + 1):
    print(" ".join("%d" % direction(dx, dy, 0, 0) if (dx, dy) != (0, 0) else "." for dx in range(-R, R + 1)), "   | other order:", " ".join("%d" % direction(0, 0, dx, dy) if (dx, dy) != (0, 0) else "." for dx in range(-R, R + 1)))
