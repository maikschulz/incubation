"""Runs the executable's camera glide `0x40eee0(eye x, y, z, target x, y, z)` in an x86 emulator on random starts and goals and writes the cases, with the cameras the routine hands to
`SetCamera` (`0x403560`) draw by draw, to `Tests/IncubationKitTests/glideCases.json`: the reference for `ViewGlide`. The wait `0x40b660`, the draw `0x40b6f0`, the getter `0x403780` (the camera as it is)
and `SetCamera` are stubs. The numbers are the executable's order: x, depth, height (the project's y is the third).  Requires: pip install unicorn pefile
    .venv/bin/python glide_emulator.py [count]
"""
import json, os, random, struct, sys
import pefile
from unicorn import Uc, UC_ARCH_X86, UC_MODE_32, UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_EIP, UC_X86_REG_ESP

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
camera, calls = [0] * 6, []

def u32(address): return struct.unpack("<I", uc.mem_read(address, 4))[0]
def s32(address): return struct.unpack("<i", uc.mem_read(address, 4))[0]
def hook(_uc, address, size, _data):
    esp = uc.reg_read(UC_X86_REG_ESP)
    if address == 0x403780:                                   # the camera as it is: six pointers
        for i in range(6): uc.mem_write(u32(esp + 4 + 4 * i), struct.pack("<i", camera[i]))
    elif address == 0x403560:                                 # SetCamera
        calls.append([s32(esp + 4 + 4 * i) for i in range(6)])
    uc.reg_write(UC_X86_REG_EIP, u32(esp)); uc.reg_write(UC_X86_REG_ESP, esp + 4)
for stub in (0x403780, 0x403560, 0x40b660, 0x40b6f0): uc.hook_add(UC_HOOK_CODE, hook, begin=stub, end=stub)

def run(start, goal):
    camera[:] = start; calls.clear()
    esp = STACK + 0x80000 - 40
    uc.mem_write(esp, struct.pack("<I", SENTINEL) + struct.pack("<6i", *goal))
    uc.reg_write(UC_X86_REG_ESP, esp)
    uc.emu_start(0x40eee0, SENTINEL, count=2_000_000)
    return [list(c) for c in calls]

random.seed(int(os.environ.get("SEED", "3")))
count = int(sys.argv[1]) if len(sys.argv) > 1 else 200
cases = []
while len(cases) < count:
    scale = random.choice([20, 50, 300, 2000, 30000, 40000])
    start = [random.randint(-50000, 50000) for _ in range(6)]
    goal = [start[i] + random.randint(-scale, scale) for i in range(6)]
    cases.append({"start": start, "goal": goal, "calls": run(start, goal)})
out = os.path.join(os.path.dirname(__file__), "..", "..", "Tests", "IncubationKitTests", "glideCases.json")
json.dump(cases, open(out, "w"))
print("wrote", len(cases), "cases to", os.path.normpath(out), "- longest", max(len(c["calls"]) for c in cases), "draws; jumps", sum(len(c["calls"]) == 1 for c in cases))
