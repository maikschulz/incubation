"""Run functions of the original Eng3d.dll in an x86 emulator, to use them as a reference.

The DLL is the user's own copy from their installed game; nothing from it is stored in this repository.
Requires: pip install unicorn pefile
"""
import os
import struct

import pefile
from unicorn import Uc, UC_ARCH_X86, UC_MODE_32

DEFAULT_ROOT = os.environ.get("INCUBATION_DATA", os.path.expanduser("~/Games/incubation-original/app"))


class Engine:
    STACK = 0x6000000
    HEAP = 0x8000000
    SENTINEL = 0x7FFF000

    def __init__(self, path=None):
        path = path or os.path.join(DEFAULT_ROOT, "Eng3d.dll")
        self.pe = pefile.PE(path)
        self.base = self.pe.OPTIONAL_HEADER.ImageBase
        raw = open(path, "rb").read()
        self.uc = Uc(UC_ARCH_X86, UC_MODE_32)
        self.uc.mem_map(self.base, 0xA0000)                       # the image: code, data, bss, imports, relocations
        for section in self.pe.sections:
            data = raw[section.PointerToRawData : section.PointerToRawData + section.SizeOfRawData]
            self.uc.mem_write(self.base + section.VirtualAddress, data)
        self.uc.mem_map(self.STACK, 0x200000)
        self.uc.mem_map(self.HEAP, 0x2000000)                     # scratch buffers for arguments and results
        self.uc.mem_map(self.SENTINEL, 0x1000)                    # a return address that stops the emulation
        self.exports = {e.name.decode(): self.base + e.address for e in self.pe.DIRECTORY_ENTRY_EXPORT.symbols if e.name}

    def call(self, address, args=(), max_instructions=200_000_000):
        """Call a cdecl function (exports are cdecl) and return EAX."""
        from unicorn.x86_const import UC_X86_REG_EAX, UC_X86_REG_ESP
        sp = self.STACK + 0x1F0000
        for argument in reversed(args):
            sp -= 4
            self.uc.mem_write(sp, struct.pack("<I", argument & 0xFFFFFFFF))
        sp -= 4
        self.uc.mem_write(sp, struct.pack("<I", self.SENTINEL))
        self.uc.reg_write(UC_X86_REG_ESP, sp)
        self.uc.emu_start(address, self.SENTINEL, count=max_instructions)
        return self.uc.reg_read(UC_X86_REG_EAX)

    def write(self, address, data):
        self.uc.mem_write(address, bytes(data))

    def read(self, address, size):
        return bytes(self.uc.mem_read(address, size))

    def decode_picture(self, blob, width=256, height=256):
        """The DLL's own VISN decoder: returns width * height little-endian RGB565 pixels as bytes.

        _E3D_init_vision(0x565) must have run first (it builds the colour tables; the argument is the
        pixel format with one nibble per channel: 0x565 is RGB565).
        """
        source, destination = self.HEAP, self.HEAP + 0x1000000
        self.write(source, blob)
        self.write(destination, bytes(width * height * 2))
        self.call(self.exports["_E3D_decode_picture"], (source, destination, width))
        return self.read(destination, width * height * 2)

    @classmethod
    def ready(cls, path=None):
        engine = cls(path)
        engine.call(engine.exports["_E3D_init_vision"], (0x565,))
        return engine
