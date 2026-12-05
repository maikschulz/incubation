"""Runs the executable's camera flight of the upgrade places (`0x417000`, called by `PlayLocationAnimation_Upgrade` `0x417510`) in an x86 emulator with the
window and draw calls stubbed, and prints the eye and target of every `SetCamera` (`0x403560`) call: the reference for `UpgradeFlight`. Requires: pip install unicorn pefile
    .venv/bin/python flight_emulator.py [x,y,z ...]      # the camera points: first the kind-0 point (the target), then the kind-1 points; default upgrade_1
"""
import os, struct, sys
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
STACK, SENTINEL = 0x6000000, 0x7FFF000
uc.mem_map(STACK, 0x100000)
uc.mem_map(SENTINEL, 0x1000)
uc.mem_write(SENTINEL, b"\xf4")

# `CreateCameraPath` (0x416f14, 0x416f9d) stores every coordinate shifted left by 4: the table holds 16 times the script's numbers.
pts = [tuple(16 * int(v) for v in a.split(",")) for a in sys.argv[1:]] or [tuple(16 * v for v in p) for p in [(4542, 6545, 125), (4052, -585, 125), (4647, 2302, 625), (7260, 3637, 1625)]]  # script units
target, route = pts[0], pts[1:]
# path 0 of the table: count at +0 (0x4fcbe8), index at +4, the kind-1 points from +8 (12 bytes each), the kind-0 point at +0x80
T = 0x4fcbe8
uc.mem_write(T, struct.pack("<ii", len(route), 0))
for i, p in enumerate(route): uc.mem_write(T + 8 + 12 * i, struct.pack("<iii", *p))
uc.mem_write(T + 0x80, struct.pack("<iii", *target))

frames, cams = [0], []
def reg(r): return uc.reg_read(r)
def arg(n): return struct.unpack("<i", uc.mem_read(reg(UC_X86_REG_ESP) + 4 + 4 * n, 4))[0]
def hook(uc, address, size, user):
    if address == 0x403560: cams.append((frames[0], tuple(arg(i) for i in range(6))))
    elif address == 0x40b6f0: frames[0] += 1
    elif address == 0x453e00: print("assert", hex(arg(0))); uc.emu_stop()
for a in (0x403560, 0x40b6f0, 0x40b660, 0x40b670, 0x40b6b0, 0x453e00):
    uc.mem_write(a, b"\xB8\x01\x00\x00\x00\xC3")   # mov eax, 1; ret (the present call and the window set-ups)
    uc.hook_add(UC_HOOK_CODE, hook, begin=a, end=a)
# The executable's startup (0x4aec70) calls _controlfp(_PC_53, _MCW_PC): the FPU rounds to 53 bits (control word 0x27F), not Unicorn's reset 0x37F (64 bits). FPCW=0x37f shows the other.
uc.reg_write(UC_X86_REG_FPCW, int(os.environ.get("FPCW", "0x27f"), 16))
esp = STACK + 0x80000
esp -= 4; uc.mem_write(esp, struct.pack("<I", SENTINEL))
uc.reg_write(UC_X86_REG_ESP, esp)
uc.mem_write(0x4ae7b6, bytes.fromhex("83EC04DB0C2458C3"))   # _ftol: truncate st(0) into eax (fisttp)
_ = (lambda: 0) and uc.hook_add(UC_HOOK_CODE, lambda uc,a,sz,u: print("ret at", hex(a), "esp", hex(reg(UC_X86_REG_ESP)), "->", hex(struct.unpack("<I", uc.mem_read(reg(UC_X86_REG_ESP),4))[0])), begin=0x4174ea, end=0x4174ea)
if os.environ.get("TRACE2"):
    uc.hook_add(UC_HOOK_CODE, lambda uc,a,sz,u: print(hex(a)), begin=0x46d400, end=0x46d540)
try:
    uc.emu_start(0x417000, SENTINEL, count=5_000_000)
except Exception as e:
    print("stopped:", e, hex(reg(UC_X86_REG_EIP)))
print(len(cams), "SetCamera calls,", frames[0], "frames")
for i, (f, c) in enumerate(cams):
    if i < 3 or i % 25 == 0 or i == len(cams) - 1: print(f, c)
