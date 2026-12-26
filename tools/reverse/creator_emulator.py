"""Runs one of the executable's effect creators (`Blob_Create*`, which call the blob creator `0x420950`) in an x86 emulator with the map, units and random numbers stubbed,
and prints every blob it creates: name, kind, position, angles, type, life, velocities, size. The numbers the disassembly leaves to long stack arithmetic come out exactly.

    .venv/bin/python creator_emulator.py <address> <arg> [<arg> ...]  [--rand mid|low|high] [--unit-height N] [--large]

The stubs: cells are (x, y) with the prop at (3200 x, 3200 y, 0); every cell holds a soldier (type 1) unless `--empty`; a unit's body height is `--unit-height` (default 2880);
`rand(a, span)` (`0x4638e0`: a + r * span) gives the middle, the low or the high end of its range. Requires: pip install unicorn pefile
"""
import glob, os, struct, sys
import pefile
from unicorn import Uc, UC_ARCH_X86, UC_MODE_32, UC_HOOK_CODE
from unicorn.x86_const import *
from eng3d_emulator import Engine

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
STACK, SENTINEL, HEAP = 0x6000000, 0x7FFF000, 0x8000000
uc.mem_map(STACK, 0x100000); uc.mem_map(SENTINEL, 0x1000); uc.mem_map(HEAP, 0x200000)
uc.mem_write(SENTINEL, b"\xf4")
# The exception-handler chain at fs:[0] (Visual C++ prologues): there is no fs here, so the accesses become no-ops.
import re as _re
code = bytearray(raw)
for s_ in pe.sections:
    if s_.Characteristics & 0x20000000:
        a0, a1 = s_.PointerToRawData, s_.PointerToRawData + s_.SizeOfRawData
        chunk = bytearray(raw[a0:a1])
        chunk = _re.sub(rb"\x64\xa1\x00\x00\x00\x00", b"\x31\xc0\x90\x90\x90\x90", bytes(chunk))
        chunk = _re.sub(rb"\x64\x89[\x0d\x15\x1d\x25\x2d\x35\x3d\x05]\x00\x00\x00\x00", b"\x90" * 7, chunk)
        uc.mem_write(base + s_.VirtualAddress, chunk)

args = [a for a in sys.argv[2:] if not a.startswith("--")]
opts = sys.argv[2:]
rand_mode = "mid"
unit_height = 2880
for i, a in enumerate(opts):
    if a == "--rand": rand_mode = opts[i + 1]; args.remove(opts[i + 1])
    if a == "--unit-height": unit_height = int(opts[i + 1]); args.remove(opts[i + 1])
entry = int(sys.argv[1], 16)
args = [int(a, 0) for a in args]
empty = "--empty" in opts
large = 1 if "--large" in opts else 0

engine = Engine()
engine.write(0x48e6c0, open(glob.glob(os.path.join(ROOT, "Video", "*", "IMG", "TRIG.IMG"))[0], "rb").read())   # the engine's sine table

def rotate(vector, words):
    matrix, source, result = engine.HEAP + 0x100, engine.HEAP + 0x200, engine.HEAP + 0x300
    engine.call(engine.exports["_E3D_init_matrix_RzRxRy"], (*words, matrix))
    engine.write(source, vector)
    engine.call(engine.exports["_E3D_c_rotate_coordinate"], (source, matrix, result))
    return engine.read(result, 12)

def reg(r): return uc.reg_read(r)
def arg(n): return struct.unpack("<i", uc.mem_read(reg(UC_X86_REG_ESP) + 4 + 4 * n, 4))[0]
def ret(value=None, cleanup=0):
    esp = reg(UC_X86_REG_ESP)
    address = struct.unpack("<I", uc.mem_read(esp, 4))[0]
    uc.reg_write(UC_X86_REG_ESP, esp + 4)
    if value is not None: uc.reg_write(UC_X86_REG_EAX, value & 0xFFFFFFFF)
    uc.reg_write(UC_X86_REG_EIP, address)

# Fake records in the heap: cells at HEAP + 0x1000 + 32 * (y * 64 + x), props after them, one unit record.
CELLS, PROPS, UNIT = HEAP + 0x1000, HEAP + 0x80000, HEAP + 0x100000
uc.mem_write(UNIT, bytes(0x100))
uc.mem_write(UNIT + 0x45, bytes([1])); uc.mem_write(UNIT + 0x4c, bytes([1 + 61 * large])) if large else uc.mem_write(UNIT + 0x4c, bytes([1]))
def cell(x, y):
    a = CELLS + 32 * ((y & 63) * 64 + (x & 63))
    rec = bytearray(23); rec[0] = 1
    struct.pack_into("<H", rec, 5, (y & 63) * 64 + (x & 63))
    struct.pack_into("<H", rec, 7, 0xFFFF if empty else 1)
    rec[9] = x & 255; rec[10] = y & 255
    uc.mem_write(a, bytes(rec)); return a
def prop(index):
    x, y = index & 63, index >> 6
    a = PROPS + 0x40 * index
    uc.mem_write(a + 0x10, struct.pack("<iii", 3200 * x, 3200 * y, 0)); return a

blobs = []
def rand_value(a, span):
    # `0x4638e0`: a + r * span, r in [0, 1); the result is cut to an integer by the caller
    far = a + span - (1 if span > 0 else -1 if span < 0 else 0)
    return {"mid": a + span / 2, "low": min(a, far), "high": max(a, far)}[rand_mode]

def hook(uc, address, size, user):
    if address == 0x420950:
        a = [arg(i) for i in range(15)]
        name = b""
        p = a[0]
        while True:
            c = uc.mem_read(p, 1)[0]
            if c == 0: break
            name += bytes([c]); p += 1
        blobs.append((name.decode(), a[1:]))
        ret(len(blobs) - 1)
    elif address == 0x42f730: ret(cell(arg(0), arg(1)))
    elif address == 0x404c40: ret(prop(arg(0) & 0xFFFF))
    elif address in (0x477ae0, 0x404bd0): ret(UNIT)
    elif address == 0x47ad30 or address == 0x47ad70: ret(unit_height)
    elif address == 0x477990: ret(0)
    elif address == 0x44ae10: ret(max(abs(arg(0) - arg(2)), abs(arg(1) - arg(3))))
    elif address == 0x43b2c0: ret(1)
    elif address == 0x42c660:
        # the muzzle: three integers through the pointers (x, y, z) of the character; here the cell (0, 0) and 1280 above it
        for k in (1, 2, 3):
            uc.mem_write(arg(k), struct.pack("<i", 1280 if k == 3 else 0))
        ret(1)
    elif address == 0x453e00:
        print("assert", hex(arg(0)), hex(arg(1))); uc.emu_stop()
    elif address == 0x4638e0:
        # rand(a, b) leaves the number on the FPU stack: fild/fistp is easier through a tiny routine
        value = rand_value(arg(0), arg(1))
        uc.mem_write(HEAP + 0x10, struct.pack("<f", value))
        esp = reg(UC_X86_REG_ESP)
        address_ret = struct.unpack("<I", uc.mem_read(esp, 4))[0]
        # fld dword [HEAP+0x10]
        uc.mem_write(HEAP + 0x20, bytes.fromhex("D905") + struct.pack("<I", HEAP + 0x10) + b"\xC3")
        uc.reg_write(UC_X86_REG_EIP, HEAP + 0x20)
    elif address == 0x403aa0:
        # the angles that turn a model from one point to another (`0x403aa0(x1, y1, z1, x2, y2, z2, 0, &pitch, &yaw)`): the yaw is `_E3D_calc_angle_dx_dy(x2 - x1, y2 - y1)`, which Eng3d.dll's
        # table makes `atan2(dx, dy)` in 4096ths of a turn (0 along +y, 1024 along +x, read by running the function); the pitch (`0x4f84d4` over the turned line, less 0x400) is the elevation, 0 for a level line,
        # and here is only computed for that case (a slope gives 0 as before).
        import math
        dx, dy = arg(3) - arg(0), arg(4) - arg(1)
        yaw = int(round(math.atan2(dx, dy) * 4096 / (2 * math.pi))) % 4096
        uc.mem_write(arg(7), struct.pack("<i", 0)); uc.mem_write(arg(8), struct.pack("<i", yaw))
        ret(1)
    elif address == 0x4039a0:
        # rotation of a vector by three angle words: Eng3d.dll builds the matrix (`_E3D_init_matrix_RzRxRy`, `0x411bf6`, sine table of `TRIG.IMG`) and applies it (`_E3D_c_rotate_coordinate`)
        words = struct.unpack("<hhh", bytes(uc.mem_read(arg(1), 6)))
        uc.mem_write(arg(2), rotate(bytes(uc.mem_read(arg(0), 12)), words)); ret(1)
    elif address == 0x4ae7b6: pass

for a in (0x420950, 0x42f730, 0x404c40, 0x477ae0, 0x404bd0, 0x47ad30, 0x47ad70, 0x477990, 0x44ae10, 0x43b2c0, 0x42c660, 0x453e00, 0x4638e0, 0x403aa0, 0x4039a0):
    uc.hook_add(UC_HOOK_CODE, hook, begin=a, end=a)
uc.reg_write(UC_X86_REG_FPCW, 0x27f)
uc.mem_write(0x4ae7b6, bytes.fromhex("83EC04DB0C2458C3"))   # _ftol (fisttp)
# the string constructors of the muzzle's name (calls through 0x525714 / 0x52571c): a ret
for a in (0x525714, 0x52571c):
    try:
        t = struct.unpack("<I", uc.mem_read(a, 4))[0]
        uc.mem_write(t, b"\xC2\x04\x00") if a == 0x525714 else uc.mem_write(t, b"\xC3")
    except Exception: pass
esp = STACK + 0x80000
frame = [SENTINEL] + args
for i, v in enumerate(frame): uc.mem_write(esp - 4 * len(frame) + 4 * i, struct.pack("<I", v & 0xFFFFFFFF))
uc.reg_write(UC_X86_REG_ESP, esp - 4 * len(frame))
last = []
uc.hook_add(UC_HOOK_CODE, lambda uc, a, sz, u: (last.append(a), last.__delitem__(0) if len(last) > 12 else None))
try:
    uc.emu_start(entry, SENTINEL, count=20_000_000)
except Exception as e:
    print("stopped:", e, hex(reg(UC_X86_REG_EIP)), "after", [hex(a) for a in last])
print(len(blobs), "blobs; each: name  kind, x, depth, height, angle1, angle2, angle3, type, life, vx, vdepth, vheight, size, 0")
for name, a in blobs:
    print(name, a)
