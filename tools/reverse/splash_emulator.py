"""Run the original 3dfx splash DLL (3DfxSpl.dll, the user's own copy) in an x86 emulator, with a fake Glide that records
every call. Used to read how the splash animation (the DLL's ANIM resource) is drawn: the recorded triangles are the reference
for the native player. Requires: pip install unicorn pefile
"""
import os
import re
import struct

import pefile
from unicorn import Uc, UC_ARCH_X86, UC_HOOK_CODE, UC_HOOK_MEM_READ_UNMAPPED, UC_HOOK_MEM_WRITE_UNMAPPED, UC_HOOK_MEM_FETCH_UNMAPPED
from unicorn.x86_const import UC_X86_REG_EAX, UC_X86_REG_ESP, UC_X86_REG_EIP, UC_X86_REG_EDX, UC_X86_REG_ECX
from unicorn import UC_MODE_32
from unicorn.x86_const import UC_X86_REG_GDTR, UC_X86_REG_FS, UC_X86_REG_FS_BASE

DEFAULT_ROOT = os.environ.get("INCUBATION_DATA", os.path.expanduser("~/Games/incubation-original/app"))


class Splash:
    STACK = 0x6000000
    HEAP = 0x8000000
    SENTINEL = 0x7FFF000
    IMPORTS = 0x7E00000

    def __init__(self, name="3DfxSpl.dll", verbose=False):
        path = os.path.join(DEFAULT_ROOT, name)
        self.pe = pefile.PE(path)
        self.base = self.pe.OPTIONAL_HEADER.ImageBase
        raw = open(path, "rb").read()
        self.uc = Uc(UC_ARCH_X86, UC_MODE_32)
        size = (self.pe.OPTIONAL_HEADER.SizeOfImage + 0xFFF) & ~0xFFF
        self.uc.mem_map(self.base, size)
        self.uc.mem_write(self.base, raw[: self.pe.OPTIONAL_HEADER.SizeOfHeaders])
        for s in self.pe.sections:
            self.uc.mem_write(self.base + s.VirtualAddress, raw[s.PointerToRawData : s.PointerToRawData + s.SizeOfRawData])
        self.uc.mem_map(self.STACK, 0x200000)
        self.uc.mem_map(self.HEAP, 0x4000000)
        self.uc.mem_map(self.SENTINEL, 0x1000)
        self.uc.mem_map(self.IMPORTS, 0x10000)
        self.brk = self.HEAP + 0x100000
        # fs:[0] is the C++ exception chain, which the DLL's functions touch: give the emulator a TEB
        self.uc.mem_map(0x7D00000, 0x10000)
        gdt, teb = 0x7D00000, 0x7D08000
        def descriptor(base, limit, access, flags):
            return struct.pack("<HHBBBB", limit & 0xFFFF, base & 0xFFFF, (base >> 16) & 0xFF, access, ((limit >> 16) & 0xF) | (flags << 4), (base >> 24) & 0xFF)
        self.uc.mem_write(gdt, bytes(8) + descriptor(0, 0xFFFFF, 0x9A, 0xC) + descriptor(0, 0xFFFFF, 0x92, 0xC) + descriptor(teb, 0xFFF, 0x92, 0x4))
        self.uc.reg_write(UC_X86_REG_GDTR, (0, gdt, 0x1F, 0))
        from unicorn.x86_const import UC_X86_REG_CS, UC_X86_REG_SS, UC_X86_REG_DS, UC_X86_REG_ES
        self.uc.reg_write(UC_X86_REG_CS, 0x08)
        for r in (UC_X86_REG_SS, UC_X86_REG_DS, UC_X86_REG_ES):
            self.uc.reg_write(r, 0x10)
        self.uc.reg_write(UC_X86_REG_FS, 0x18)
        self.verbose = verbose
        self.calls = []          # (name, args) of the Glide calls since the last clear
        self.qpc = 0
        self.resources = {}
        for t in self.pe.DIRECTORY_ENTRY_RESOURCE.entries:
            for n in t.directory.entries:
                for l in n.directory.entries:
                    self.resources[str(t.name)] = self.pe.get_data(l.data.struct.OffsetToData, l.data.struct.Size)
        self.resource_addr = {}
        self.exports = {e.name.decode(): self.base + e.address for e in self.pe.DIRECTORY_ENTRY_EXPORT.symbols if e.name}
        self.hooks = {}
        slot = self.IMPORTS
        for e in self.pe.DIRECTORY_ENTRY_IMPORT:
            for i in e.imports:
                name = i.name.decode()
                nargs = int(re.search(r"@(\d+)$", name).group(1)) // 4 if "@" in name else {"FindResourceA": 3, "SizeofResource": 2, "LoadResource": 2, "QueryPerformanceFrequency": 1, "QueryPerformanceCounter": 1, "Sleep": 1, "HeapAlloc": 3, "HeapFree": 3, "HeapReAlloc": 4, "HeapSize": 3, "HeapCreate": 3, "HeapDestroy": 1, "VirtualAlloc": 4, "VirtualFree": 3}.get(name, 0)
                self.uc.mem_write(i.address, struct.pack("<I", slot))
                self.hooks[slot] = (e.dll.decode(), name, nargs)
                self.uc.mem_write(slot, b"\xC3")
                slot += 0x10
        def fault(uc, access, address, size, value, user):
            print("FAULT", access, hex(address), "at eip", hex(uc.reg_read(UC_X86_REG_EIP)))
            return False
        self.uc.hook_add(UC_HOOK_MEM_READ_UNMAPPED | UC_HOOK_MEM_WRITE_UNMAPPED | UC_HOOK_MEM_FETCH_UNMAPPED, fault)
        self.uc.hook_add(UC_HOOK_CODE, self._code, begin=self.IMPORTS, end=self.IMPORTS + 0x10000)
        # The C runtime inside the DLL: replace malloc and free (0x10005d70, 0x10005d80) with a bump allocator.
        self.native = {self.base + 0x5D70: self._malloc, self.base + 0x5D80: self._free, self.base + 0x6320: self._malloc, self.base + 0x6370: self._malloc, self.base + 0x75F0: self._free}
        for a in self.native:
            self.uc.hook_add(UC_HOOK_CODE, self._native, begin=a, end=a)
        self.uc.mem_write(self.base + 0x16F18, struct.pack("<I", 0x1234))   # the module handle the resource calls use

    # --- helpers
    def _arg(self, i):
        return struct.unpack("<I", self.uc.mem_read(self.uc.reg_read(UC_X86_REG_ESP) + 4 + 4 * i, 4))[0]

    def _ret(self, value, pop=0):
        esp = self.uc.reg_read(UC_X86_REG_ESP)
        ret = struct.unpack("<I", self.uc.mem_read(esp, 4))[0]
        self.uc.reg_write(UC_X86_REG_ESP, esp + 4 + 4 * pop)
        self.uc.reg_write(UC_X86_REG_EAX, value & 0xFFFFFFFF)
        self.uc.reg_write(UC_X86_REG_EIP, ret)

    sizes = {}
    constant = 0xFFFFFF
    VERTEX = 60

    def _alloc(self, size):
        address = self.brk
        self.brk += (size + 15) & ~15
        self.sizes[address] = size
        return address

    def _malloc(self):
        self._ret(self._alloc(self._arg(0)))

    def _free(self):
        self._ret(0)

    def _native(self, uc, address, size, user):
        self.native[address]()

    def _code(self, uc, address, size, user):
        dll, name, nargs = self.hooks[address]
        args = [self._arg(i) for i in range(nargs or 0)]
        value = 1
        if dll.lower() == "kernel32.dll":
            value = self._kernel(name, args)
        else:
            self.calls.append((name, args))
            value = self._glide(name, args)
        self._ret(value, nargs or 0)

    def _kernel(self, name, a):
        n = name.split("@")[0]
        if n == "FindResourceA":
            kind = {0x65: "ANIM", 0x6B: "PLUG"}.get(a[1] if a[1] < 0x10000 else 0, "ANIM")
            return {"ANIM": 1, "PLUG": 2}[kind]
        if n == "SizeofResource":
            return len(self.resources["ANIM" if a[1] == 1 else "PLUG"])
        if n == "LoadResource":
            key = "ANIM" if a[1] == 1 else "PLUG"
            if key not in self.resource_addr:
                data = self.resources[key]
                self.resource_addr[key] = self.brk
                self.uc.mem_write(self.brk, data)
                self.brk += (len(data) + 15) & ~15
            return self.resource_addr[key]
        if n in ("HeapAlloc", "VirtualAlloc"):
            return self._alloc(a[2] if n == "HeapAlloc" else a[1])
        if n == "HeapSize":
            return self.sizes.get(a[2], 0)
        if n == "HeapReAlloc":
            new = self._alloc(a[3])
            old = self.sizes.get(a[2], 0)
            if old: self.uc.mem_write(new, bytes(self.uc.mem_read(a[2], min(old, a[3]))))
            return new
        if n == "HeapCreate":
            return 0x5555
        if n == "QueryPerformanceFrequency":
            self.uc.mem_write(a[0], struct.pack("<II", 1000000, 0))
            return 1
        if n == "QueryPerformanceCounter":
            self.qpc += 1000
            self.uc.mem_write(a[0], struct.pack("<II", self.qpc & 0xFFFFFFFF, self.qpc >> 32))
            return 1
        return 1

    def _glide(self, name, a):
        n = name.split("@")[0].lstrip("_")
        if n == "grTexCalcMemRequired":
            return 0x20000
        if n == "grTexMaxAddress":
            return 0x200000
        if n == "grTexMinAddress":
            return 0
        if n == "grSstQueryHardware":
            return 1
        if n == "grDrawTriangle":
            self.calls[-1] = (name, a, [struct.unpack("<20f", self.read(ptr, 80)) for ptr in a], self.constant)
        if n == "grTexSource":
            self.calls[-1] = (name, a, self.read(a[3], 20) if a[3] else None)
        if n == "grConstantColorValue":
            self.constant = a[0]
        if n == "grAADrawLine":
            self.calls[-1] = (name, a, [struct.unpack("<20f", self.read(ptr, 80)) for ptr in a], self.constant)
        if n == "grDrawPolygonVertexList":
            count, ptr = a
            self.calls[-1] = (name, a, [struct.unpack("<20f", self.read(ptr + i * self.VERTEX, 80)) for i in range(count)], self.constant)
        return 1

    def call(self, address, args=(), pop=0, count=50_000_000):
        sp = self.STACK + 0x1F0000
        for argument in reversed(args):
            sp -= 4
            self.uc.mem_write(sp, struct.pack("<I", argument & 0xFFFFFFFF))
        sp -= 4
        self.uc.mem_write(sp, struct.pack("<I", self.SENTINEL))
        self.uc.reg_write(UC_X86_REG_ESP, sp)
        self.uc.emu_start(address, self.SENTINEL, count=count)
        return self.uc.reg_read(UC_X86_REG_EAX)

    def read(self, address, size):
        return bytes(self.uc.mem_read(address, size))


if __name__ == "__main__":
    s = Splash(verbose=True)
    r = s.call(s.exports["_fxSplashInit@24"], (1, 640, 480, 2, 1, 0))
    print("init ->", r, len(s.calls), "glide calls")
    for c in s.calls[:80]:
        print(c)
