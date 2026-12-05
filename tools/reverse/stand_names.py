"""Runs the executable's stand-animation namer `0x42da40(unit, buffer)` (called by the setter `0x4055e0` for mode 0) for every unit type and prints the animation name it gives: the reference for
`CharacterCatalogue`'s choice of the stand animation. Requires: pip install unicorn pefile
    .venv/bin/python stand_names.py
"""
import os, struct
import pefile
from unicorn import Uc, UC_ARCH_X86, UC_MODE_32
from unicorn.x86_const import UC_X86_REG_ESP, UC_X86_REG_EAX, UC_X86_REG_FPCW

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
STACK, SENTINEL, UNIT, BUF = 0x6000000, 0x7FFF000, 0x9000000, 0x9100000
uc.mem_map(STACK, 0x100000); uc.mem_map(SENTINEL, 0x1000); uc.mem_write(SENTINEL, b"\xf4"); uc.mem_map(UNIT, 0x10000); uc.mem_map(BUF, 0x1000)
uc.reg_write(UC_X86_REG_FPCW, 0x27F)
def name(t, fn=0x42da40, owner=0):
    uc.mem_write(UNIT, bytes(0x5B)); uc.mem_write(UNIT + 0x4C, bytes([t])); uc.mem_write(UNIT + 0x45, bytes([owner]))
    uc.mem_write(BUF, bytes(64))
    esp = STACK + 0x80000 - 12
    uc.mem_write(esp, struct.pack("<III", SENTINEL, UNIT, BUF))
    uc.reg_write(UC_X86_REG_ESP, esp)
    try: uc.emu_start(fn, SENTINEL, count=100000)
    except Exception as e: return "ERR %s" % e
    return uc.mem_read(BUF, 16).split(b"\0")[0].decode("latin1") + " (ret %d)" % uc.reg_read(UC_X86_REG_EAX)

import sys
fn = int(sys.argv[1], 16) if len(sys.argv) > 1 else 0x42da40
for t in list(range(0, 4)) + [20, 22, 23, 24, 25, 26] + list(range(50, 70)):
    print(t, name(t, fn))
