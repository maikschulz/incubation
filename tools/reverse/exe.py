"""Helpers for reading Incubation.exe: sections, symbols from the Watcom debug information, disassembly, cross references.

    .venv/bin/python exe.py sym <regex>          # functions whose name matches
    .venv/bin/python exe.py dis <addr|name> [n]  # disassemble n instructions
    .venv/bin/python exe.py str <regex>          # strings in the image
    .venv/bin/python exe.py xref <addr>          # calls/jumps/uses of an address
"""
import os, re, struct, sys
import capstone, pefile

ROOT = os.environ.get("INCUBATION_DATA", os.path.expanduser("~/Games/incubation-original/app"))
PATH = os.path.join(ROOT, sys.argv[0] and os.environ.get("INCUBATION_EXE", "Incubation.exe"))
data = open(PATH, "rb").read()
pe = pefile.PE(PATH)
base = pe.OPTIONAL_HEADER.ImageBase
md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_32)

def section_of(va):
    for s in pe.sections:
        a = base + s.VirtualAddress
        if a <= va < a + max(s.Misc_VirtualSize, s.SizeOfRawData):
            return s
def read(va, n):
    s = section_of(va)
    if not s: return b""
    o = s.PointerToRawData + va - (base + s.VirtualAddress)
    return data[o:o + n]
def u32(va): return struct.unpack("<I", read(va, 4))[0]

def symbols():
    """name -> address, from entries of the form u32 offset, 01 00 01 00 04, u8 length, name (see README)."""
    out = {}
    code = [s for s in pe.sections if s.Characteristics & 0x20000000][0]
    cva = base + code.VirtualAddress
    for m in re.finditer(rb"\x01\x00\x01\x00\x04([\x01-\x7f])", data):
        n = m.group(1)[0]
        name = data[m.end():m.end() + n]
        if len(name) == n and re.fullmatch(rb"[A-Za-z_@$.?][\w@$.?]*", name):
            off = struct.unpack("<I", data[m.start() - 4:m.start()])[0]
            out[name.decode()] = cva + off
    return out

def dis(va, count=60):
    code = read(va, count * 12)
    return list(md.disasm(code, va))[:count]
def show(va, count=60, syms=None):
    names = {v: k for k, v in (syms or {}).items()}
    for i in dis(va, count):
        if i.address in names: print("%s:" % names[i.address])
        print("  %#x: %-6s %s" % (i.address, i.mnemonic, i.op_str))

if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "sections":
        for s in pe.sections: print(s.Name, hex(base + s.VirtualAddress), hex(s.Misc_VirtualSize), hex(s.Characteristics))
    elif cmd == "sym":
        for k, v in sorted(symbols().items(), key=lambda kv: kv[1]):
            if re.search(sys.argv[2], k, re.I): print("%#x %s" % (v, k))
    elif cmd == "dis":
        a = sys.argv[2]; syms = symbols()
        va = int(a, 16) if re.fullmatch(r"(0x)?[0-9a-fA-F]+", a) and a not in syms else syms[a]
        show(va, int(sys.argv[3]) if len(sys.argv) > 3 else 60, syms)
    elif cmd == "str":
        for m in re.finditer(rb"[\x20-\x7e]{5,}", data):
            if re.search(sys.argv[2].encode(), m.group(), re.I):
                print("file %#x: %s" % (m.start(), m.group().decode()))

# ---- cross references -------------------------------------------------------------------------------------------

def file_to_va(off):
    for s in pe.sections:
        if s.PointerToRawData <= off < s.PointerToRawData + s.SizeOfRawData:
            return base + s.VirtualAddress + off - s.PointerToRawData

_text = [s for s in pe.sections if s.Characteristics & 0x20000000][0]
TEXT_VA = base + _text.VirtualAddress
TEXT = data[_text.PointerToRawData:_text.PointerToRawData + _text.SizeOfRawData]

def uses_of(va):
    """Offsets (VAs) in the code holding the 32-bit value `va` as an immediate or displacement."""
    needle = struct.pack("<I", va)
    out, i = [], TEXT.find(needle)
    while i >= 0:
        out.append(TEXT_VA + i)
        i = TEXT.find(needle, i + 1)
    return out

def function_start(va):
    """Nearest preceding `push ebp; mov ebp, esp` (55 8B EC) at a 16-byte-ish boundary, a guess at the function's entry."""
    i = va - TEXT_VA
    while i > 0:
        if TEXT[i:i + 3] == b"\x55\x8b\xec" and (TEXT[i - 1] in (0xc3, 0xcc, 0x90) or TEXT[i - 3] in (0xc2,)):
            return TEXT_VA + i
        i -= 1
    return None

def string_va(text):
    off = data.find(text.encode() + b"\x00")
    return file_to_va(off) if off >= 0 else None

def functions_using_string(text):
    s = string_va(text)
    return sorted({function_start(u) for u in uses_of(s)}) if s else []

if __name__ == "__main__" and sys.argv[1] == "xs":
    for name in sys.argv[2:]:
        s = string_va(name)
        print(name, hex(s) if s else None, [(hex(u), hex(function_start(u) or 0)) for u in (uses_of(s) if s else [])])

def callee_before(use_va, window=70):
    """The call target nearest before an assertion that names a function (`push name` at use_va - 1): the function it checks."""
    target = use_va - 1   # the `push imm32` opcode byte
    best = None
    for start in range(target - window, target - 6):
        ins = []
        ok = False
        for i in md.disasm(TEXT[start - TEXT_VA:start - TEXT_VA + window + 8], start):
            ins.append(i)
            if i.address == target: ok = True; break
            if i.address > target: break
        if ok:
            calls = [i for i in ins if i.mnemonic == "call" and i.op_str.startswith("0x")]
            if calls and (best is None or len(ins) > len(best[0])): best = (ins, calls[-1])
    return int(best[1].op_str, 16) if best else None

if __name__ == "__main__" and sys.argv[1] == "callee":
    for name in sys.argv[2:]:
        s = string_va(name)
        print(name, sorted({hex(callee_before(u) or 0) for u in uses_of(s)}))

def callers_of(target):
    """Addresses of the `call rel32` instructions that call `target` (a byte scan: it can hit data that looks like a call)."""
    out = []
    for i in range(len(TEXT) - 5):
        if TEXT[i] == 0xe8 and TEXT_VA + i + 5 + struct.unpack("<i", TEXT[i + 1:i + 5])[0] == target:
            out.append(TEXT_VA + i)
    return out

if __name__ == "__main__" and sys.argv[1] == "callers":
    for arg in sys.argv[2:]:
        target = int(arg, 16)
        print(hex(target), [(hex(c), hex(function_start(c) or 0)) for c in callers_of(target)])
