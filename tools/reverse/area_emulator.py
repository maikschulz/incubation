"""Runs the executable's area-of-effect builder (`0x46aa10`, called by the attack function `0x46b458`) in Unicorn for a weapon, a target cell, the shooter's cell and facing, and prints
which cells it adds to the list of targets and with which kind (`0x42f7d0(x, y, height, kind)`: 0x50 the cell itself, 0x51 and up the surroundings).

    .venv/bin/python area_emulator.py <weapon> [target_x target_y shooter_x shooter_y facing]
"""
import os, struct, sys
import pefile
from unicorn import *
from unicorn.x86_const import *

ROOT = os.environ.get("INCUBATION_DATA", os.path.expanduser("~/Games/incubation-original/app"))
PATH = os.path.join(ROOT, "Incubation.exe")
STACK, SENT, FAKE = 0x9100000, 0xA000000, 0xA100000

pe = pefile.PE(PATH)
BASE = pe.OPTIONAL_HEADER.ImageBase
IMAGE = open(PATH, "rb").read()

def make():
    mu = Uc(UC_ARCH_X86, UC_MODE_32)
    size = (pe.OPTIONAL_HEADER.SizeOfImage + 0xFFF) & ~0xFFF
    mu.mem_map(BASE, size)
    mu.mem_write(BASE, IMAGE[:pe.OPTIONAL_HEADER.SizeOfHeaders])
    for s in pe.sections:
        mu.mem_write(BASE + s.VirtualAddress, s.get_data())
    mu.mem_map(STACK - 0x100000, 0x200000)
    mu.mem_map(SENT, 0x1000); mu.mem_write(SENT, b"\xf4")
    mu.mem_map(FAKE, 0x10000)
    return mu

def area(weapon, tx, ty, ux, uy, facing, units=()):
    mu = make()
    out = []
    # an array of unit-list entries for the walk at the end of the function (none)
    LIST = FAKE + 0x2000
    def ret(n=0, value=None):
        sp = mu.reg_read(UC_X86_REG_ESP)
        r = struct.unpack("<I", mu.mem_read(sp, 4))[0]
        if value is not None: mu.reg_write(UC_X86_REG_EAX, value)
        mu.reg_write(UC_X86_REG_ESP, sp + 4 + n)
        mu.reg_write(UC_X86_REG_EIP, r)
    def arg(i):
        sp = mu.reg_read(UC_X86_REG_ESP)
        return struct.unpack("<i", mu.mem_read(sp + 4 + 4 * i, 4))[0]
    def hook(mu, address, size, user):
        if address == 0x42f7d0:
            out.append((arg(0), arg(1), arg(3))); ret(value=1)
        elif address == 0x42f730:
            mu.mem_write(FAKE, b"\0" * 0x100); ret(value=FAKE)
        elif address == 0x431070:
            ret(value=1)
        elif address == 0x42f650:
            ret(value=LIST)
        elif address == 0x42f660:
            ret(value=0)
        elif address == 0x453e00:
            raise RuntimeError("error log at %#x" % address)
    mu.hook_add(UC_HOOK_CODE, hook, begin=0x401000, end=0x500000)
    sp = STACK
    args = [weapon, tx, ty, ux, uy, facing]
    sp -= 4 * len(args)
    mu.mem_write(sp, struct.pack("<%di" % len(args), *args))
    sp -= 4
    mu.mem_write(sp, struct.pack("<I", SENT))
    mu.reg_write(UC_X86_REG_ESP, sp)
    mu.emu_start(0x46aa10, SENT)
    return out

def call(address, args, stubs=None):
    """Runs a small pure function of the executable (cdecl) and returns eax."""
    mu = make()
    sp = STACK - 4 * len(args)
    mu.mem_write(sp, struct.pack("<%di" % len(args), *args))
    sp -= 4
    mu.mem_write(sp, struct.pack("<I", SENT))
    mu.reg_write(UC_X86_REG_ESP, sp)
    mu.emu_start(address, SENT)
    return mu.reg_read(UC_X86_REG_EAX) & 0xFFFFFFFF

if __name__ == "__main__":
    w = int(sys.argv[1])
    rest = [int(x) for x in sys.argv[2:]] or [10, 10, 10, 8, 0]
    for e in area(w, *rest): print(e)
