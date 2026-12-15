"""Runs the executable's start-up, its level loader and the part library in an x86 emulator, with the real unit models in the scene, to find out what hides a killed
unit's model: breakpoints are logged on the part's hide method `0x4a61ec`, the model's slot 4 `0x4a753e`, the base walk `0x49da33`, the scene's remove/destroy methods and
every entry point of Eng3d.dll.

    .venv/bin/python kill_emulator.py [--stop] [--shot] [--resume] [-v|-vv]
        (about 3 min: the characters' .cho files are parsed by the game's own code; the state after the level load is saved to
        kill_emulator.snapshot (game data, not committed) and --resume starts from it; --shot fires a forced-kill shot and counts the calls; a heartbeat every 5 s)

What runs, all from the user's own installed game: `Incubation.exe`, `NewToolsR.dll`, `ENGWLIB.DLL` (relocated to 0x20000000) and `Eng3d.dll` (relocated to 0x30000000);
the C runtime and the Win32 calls are small Python stubs (a bump allocator, string and file functions, `wsprintfA`, `__RTDynamicCast` over the executable's RTTI,
`type_info::name`, the x87 helpers `_ftol`/`_CIfmod`/`sin`...); `fs:` accesses (the exception chain) are patched out of the code. Steps: the engine loader `0x401000`,
the C++ static initialisers (`0x4aec68` over `0x4bf040..0x4bf044` and `0x4bf000..0x4bf03c`), the graphics start-up `0x4046a0` (Charisma, scene, every character file),
the game's own script loader `0x479050("Info.lcl")` (unit, weapon and terrain tables) and the level loader `0x4195a0(handle of _C_101.lev)`. After that six units
stand in the scene, each with its model; the script then sets the status byte to 5 (`0x405320`, what the kill dispatcher does) and runs the removal `0x405350`.
Requires: pip install unicorn pefile
"""
import os, re, struct, sys
import pefile
from unicorn import Uc, UC_ARCH_X86, UC_MODE_32, UC_HOOK_CODE, UC_HOOK_MEM_UNMAPPED, UcError
from unicorn.x86_const import *

ROOT = os.environ.get("INCUBATION_DATA", os.path.expanduser("~/Games/incubation-original/app"))
STACK, STACK_SIZE = 0x6000000, 0x400000
HEAP, HEAP_SIZE = 0x8000000, 0x8000000
STUBS = 0x7E00000
SENTINEL = 0x7FFF000


class Machine:
    def __init__(self):
        self.uc = Uc(UC_ARCH_X86, UC_MODE_32)
        self.verbose = "-v" in sys.argv
        self.stage = "start-up"
        self.executed = 0
        import threading, time
        def heartbeat():
            started = time.time()
            while True:
                time.sleep(5)
                eip = getattr(self, "recent", [0])[-1] if getattr(self, "recent", None) else 0
                try: live, anim = struct.unpack("<I", self.uc.mem_read(0x4fe640, 4))[0], struct.unpack("<I", self.uc.mem_read(0x4fc0a0, 4))[0]
                except Exception: live = anim = -1
                print("[heartbeat %4ds] stage: %s, last address %#x, %d hooked instructions, live effects %d, numbers countdown %d" % (time.time() - started, self.stage, eip, self.executed, live, anim), file=sys.stderr, flush=True)
        threading.Thread(target=heartbeat, daemon=True).start()
        uc = self.uc
        uc.mem_map(STACK, STACK_SIZE)
        uc.mem_map(HEAP, HEAP_SIZE)
        uc.mem_map(STUBS, 0x100000)
        uc.mem_map(SENTINEL, 0x1000)
        uc.mem_write(SENTINEL, b"\xf4")
        self.heap_top = HEAP + 0x1000
        self.stub_top = STUBS
        self.stub_names = {}       # address -> (name, cleanup bytes)
        self.log = []
        self.watch = {}            # address -> callback(machine)
        self.images = {}
        self.exports = {}
        uc.hook_add(UC_HOOK_CODE, self._code_hook)
        uc.hook_add(UC_HOOK_MEM_UNMAPPED, self._unmapped)

    # ---- images ------------------------------------------------------------------------------------------------------------
    def load(self, name, nofs=True, base=None):
        path = os.path.join(ROOT, name)
        pe = pefile.PE(path)
        original = pe.OPTIONAL_HEADER.ImageBase
        base = base or original
        if base != original:
            pe.relocate_image(base)
        image = bytearray(pe.get_memory_mapped_image())
        for s in pe.sections:
            if nofs and s.Characteristics & 0x20000000:
                # the exception-handler chain at fs:[0]: there is no fs here, so the accesses become no-ops
                a, b = s.VirtualAddress, s.VirtualAddress + s.Misc_VirtualSize
                chunk = bytes(image[a:b])
                chunk = re.sub(rb"\x64\xa1\x00\x00\x00\x00", b"\x31\xc0\x90\x90\x90\x90", chunk)
                chunk = re.sub(rb"\x64\xa3\x00\x00\x00\x00", b"\x90" * 6, chunk)
                chunk = re.sub(rb"\x64\x8b([\x0d\x15\x1d\x25\x2d\x35\x3d])\x00\x00\x00\x00", lambda mo: bytes([0xb8 + ((mo.group(1)[0] >> 3) & 7)]) + b"\0\0\0\0\x90\x90", chunk)
                chunk = re.sub(rb"\x64\x89[\x0d\x15\x1d\x25\x2d\x35\x3d\x05]\x00\x00\x00\x00", b"\x90" * 7, chunk)
                image[a:b] = chunk
        size = (pe.OPTIONAL_HEADER.SizeOfImage + 0xFFFFF) & ~0xFFF
        self.uc.mem_map(base, size)
        self.uc.mem_write(base, bytes(image))
        self.images[name] = (pe, base, original)
        if hasattr(pe, "DIRECTORY_ENTRY_EXPORT"):
            for e in pe.DIRECTORY_ENTRY_EXPORT.symbols:
                if e.name:
                    self.exports[(name.lower(), e.name.decode())] = base + e.address
                self.exports[(name.lower(), "#%d" % e.ordinal)] = base + e.address
        return pe, base

    def bind_imports(self, name):
        pe, base, original = self.images[name]
        for d in pe.DIRECTORY_ENTRY_IMPORT:
            dll = d.dll.decode().lower()
            for imp in d.imports:
                label = imp.name.decode() if imp.name else "#%d" % imp.ordinal
                target = self.exports.get((dll, label))
                if target is None:
                    target = self.make_stub(dll, label)
                self.uc.mem_write(imp.address, struct.pack("<I", target))

    def make_stub(self, dll, label):
        address = self.stub_top
        self.stub_top += 16
        self.uc.mem_write(address, b"\xc3")
        self.stub_names[address] = (dll, label)
        return address

    def put_code(self, code):
        address = self.stub_top
        self.stub_top += (len(code) + 15) & ~15
        self.uc.mem_write(address, code)
        return address

    # ---- memory and registers ----------------------------------------------------------------------------------------------
    def alloc(self, size):
        address = self.heap_top
        self.heap_top += (size + 15) & ~15
        return address

    def reg(self, r): return self.uc.reg_read(r)
    def u32(self, a): return struct.unpack("<I", self.uc.mem_read(a, 4))[0]
    def arg(self, n): return self.u32(self.reg(UC_X86_REG_ESP) + 4 + 4 * n)
    def cstr(self, a, limit=200):
        out = b""
        while len(out) < limit:
            c = bytes(self.uc.mem_read(a, 1))
            if c == b"\0": break
            out += c; a += 1
        return out.decode("latin-1")

    def ret(self, value=None, cleanup=0):
        esp = self.reg(UC_X86_REG_ESP)
        address = self.u32(esp)
        self.uc.reg_write(UC_X86_REG_ESP, esp + 4 + cleanup)
        if value is not None: self.uc.reg_write(UC_X86_REG_EAX, value & 0xFFFFFFFF)
        self.uc.reg_write(UC_X86_REG_EIP, address)

    def call(self, address, args=(), ecx=None, stack_pointer=None, max_instructions=50_000_000):
        """Calls a function (arguments pushed right to left, `ecx` for a method) and returns EAX; the callee cleans or not, ESP is reset after."""
        sp = stack_pointer or (STACK + STACK_SIZE - 0x1000)
        for a in reversed(args):
            sp -= 4
            self.uc.mem_write(sp, struct.pack("<I", a & 0xFFFFFFFF))
        sp -= 4
        self.uc.mem_write(sp, struct.pack("<I", SENTINEL))
        self.uc.reg_write(UC_X86_REG_ESP, sp)
        if ecx is not None: self.uc.reg_write(UC_X86_REG_ECX, ecx)
        try:
            self.uc.emu_start(address, SENTINEL, count=max_instructions)
        except UcError as error:
            self.where(error)
            raise
        return self.reg(UC_X86_REG_EAX)

    def where(self, error):
        esp, ebp = self.reg(UC_X86_REG_ESP), self.reg(UC_X86_REG_EBP)
        print("FAULT %s at eip %#x; registers eax %#x ecx %#x edx %#x ebx %#x esi %#x edi %#x" % (error, self.reg(UC_X86_REG_EIP), *[self.reg(r) for r in (UC_X86_REG_EAX, UC_X86_REG_ECX, UC_X86_REG_EDX, UC_X86_REG_EBX, UC_X86_REG_ESI, UC_X86_REG_EDI)]))
        print("last instructions:", [hex(a) for a in getattr(self, "recent", [])])
        words = [self.u32(esp + 4 * i) for i in range(48)]
        print("code addresses on the stack:", [hex(w) for w in words if 0x401000 <= w < 0x4b1000 or 0x10001000 <= w < 0x1000c000])

    # ---- hooks -------------------------------------------------------------------------------------------------------------
    def _unmapped(self, uc, access, address, size, value, user):
        print("unmapped access %#x at eip %#x" % (address, self.reg(UC_X86_REG_EIP)))
        return False

    def _code_hook(self, uc, address, size, user):
        self.recent = (getattr(self, "recent", []) + [address])[-12:]
        self.executed += 1
        if address in self.watch:
            self.watch[address](self)
        if address in self.stub_names:
            dll, label = self.stub_names[address]
            handler = getattr(self, "s_" + re.sub(r"\W", "_", label), None)
            if handler is None:
                print("STUB %s!%s called from %#x (no handler: returns 0)" % (dll, label, self.u32(self.reg(UC_X86_REG_ESP))))
                self.ret(0)
            else:
                handler()

    # ---- stubs of the C runtime and Win32 -----------------------------------------------------------------------------------
    def s_malloc(self): self.ret(self.alloc(self.arg(0)))
    def s___2_YAPAXI_Z(self): self.ret(self.alloc(self.arg(0)))        # operator new
    def s___3_YAXPAX_Z(self): self.ret(0)                              # operator delete
    def s_free(self): self.ret(0)
    def s_GlobalAlloc(self): self.ret(self.alloc(self.arg(1)), 8)
    def s_GlobalFree(self): self.ret(0, 4)
    def s_GetVersion(self): self.ret(0x0A280105)
    def s_DisableThreadLibraryCalls(self): self.ret(1, 4)
    def s_strlen(self): self.ret(len(self.cstr(self.arg(0), 100000)))
    def s___dllonexit(self): self.ret(self.arg(0))
    def s__onexit(self): self.ret(self.arg(0))
    def s__name_type_info__QBEPBDXZ(self):
        # the run-time library gives the undecorated name: ".?AVName@@" becomes "class Name" (".?AUName@@": "struct Name")
        this = self.reg(UC_X86_REG_ECX); self.names = getattr(self, "names", {})
        if this not in self.names:
            raw = self.cstr(this + 8)
            mo = re.fullmatch(r"\.\?A([VU])((?:\w+@)+)@", raw)
            text = ("class " if mo and mo.group(1) == "V" else "struct ") + "::".join(reversed(mo.group(2).strip("@").split("@"))) if mo else raw
            address = self.alloc(len(text) + 1); self.uc.mem_write(address, text.encode() + b"\0"); self.names[this] = address
        self.ret(self.names[this])
    def _bytes(self, a, n): return bytes(self.uc.mem_read(a, n))
    def s_strncpy(self):
        d, src, n = self.arg(0), self.cstr(self.arg(1), 100000).encode("latin-1"), self.arg(2)
        self.uc.mem_write(d, (src[:n] + b"\0" * n)[:n]); self.ret(d)
    def s_strcpy(self):
        d = self.arg(0); self.uc.mem_write(d, self.cstr(self.arg(1), 100000).encode("latin-1") + b"\0"); self.ret(d)
    def s_strcmp(self):
        a, b = self.cstr(self.arg(0), 100000), self.cstr(self.arg(1), 100000); self.ret((a > b) - (a < b))
    def s__stricmp(self):
        a, b = self.cstr(self.arg(0), 100000).lower(), self.cstr(self.arg(1), 100000).lower(); self.ret((a > b) - (a < b))
    def s_strncmp(self):
        n = self.arg(2); a, b = self.cstr(self.arg(0), 100000)[:n], self.cstr(self.arg(1), 100000)[:n]; self.ret((a > b) - (a < b))
    def s__strnicmp(self):
        n = self.arg(2); a, b = self.cstr(self.arg(0), 100000)[:n].lower(), self.cstr(self.arg(1), 100000)[:n].lower(); self.ret((a > b) - (a < b))
    def s_strchr(self):
        s_ = self.arg(0); i = self.cstr(s_, 100000).find(chr(self.arg(1) & 255)); self.ret(0 if i < 0 else s_ + i)
    def s_strstr(self):
        s_ = self.arg(0); i = self.cstr(s_, 100000).find(self.cstr(self.arg(1), 100000)); self.ret(0 if i < 0 else s_ + i)
    def s_memcpy(self): self.uc.mem_write(self.arg(0), self._bytes(self.arg(1), self.arg(2))); self.ret(self.arg(0))
    def s_memset(self): self.uc.mem_write(self.arg(0), bytes([self.arg(1) & 255]) * self.arg(2)); self.ret(self.arg(0))
    def s_abs(self): v = struct.unpack("<i", struct.pack("<I", self.arg(0)))[0]; self.ret(abs(v))
    def s__strlwr(self): a = self.arg(0); self.uc.mem_write(a, self.cstr(a, 100000).lower().encode("latin-1")); self.ret(a)
    def s__strupr(self): a = self.arg(0); self.uc.mem_write(a, self.cstr(a, 100000).upper().encode("latin-1")); self.ret(a)
    def s_strtol(self):
        t = self.cstr(self.arg(0), 100); m_ = re.match(r"\s*[+-]?(0x[0-9a-f]+|\d+)", t, re.I)
        self.ret(int(m_.group(0), 0 if self.arg(2) == 0 else self.arg(2)) if m_ else 0)
    s_strtoul = s_strtol
    # -- Win32 --
    def s_LoadLibraryA(self):
        name = self.cstr(self.arg(0)).replace("\\", "/").split("/")[-1].lower()
        for image, (pe, base, original) in self.images.items():
            if image.lower() == name: self.ret(base, 4); return
        print("LoadLibraryA(%s): not available" % name); self.ret(0, 4)
    def s_GetModuleHandleA(self):
        a = self.arg(0)
        if a == 0: self.ret(0x400000, 4); return
        name = self.cstr(a).lower()
        for image, (pe, base, original) in self.images.items():
            if image.lower() == name: self.ret(base, 4); return
        self.ret(0, 4)
    def s_GetProcAddress(self):
        handle, ptr = self.arg(0), self.arg(1)
        label = ("#%d" % ptr) if ptr < 0x10000 else self.cstr(ptr)
        for image, (pe, base, original) in self.images.items():
            if base == handle:
                self.ret(self.exports.get((image.lower(), label), 0), 8)
                if self.reg(UC_X86_REG_EAX) == 0: print("GetProcAddress(%s, %s): not found" % (image, label))
                return
        self.ret(0, 8)
    def s_GetLastError(self): self.ret(0)
    def s_SetLastError(self): self.ret(0, 4)
    def s_HeapCreate(self): self.ret(0x7777000, 12)
    def s_HeapAlloc(self): self.ret(self.alloc(self.arg(2)), 12)
    def s_HeapFree(self): self.ret(1, 12)
    def s_HeapDestroy(self): self.ret(1, 4)
    def s_VirtualAlloc(self): self.ret(self.alloc(self.arg(1)), 16)
    def s_VirtualFree(self): self.ret(1, 12)
    def s_InitializeCriticalSection(self): self.ret(0, 4)
    s_DeleteCriticalSection = s_EnterCriticalSection = s_LeaveCriticalSection = s_InitializeCriticalSection
    def s_TlsAlloc(self): self.tls_next = getattr(self, "tls_next", 0) + 1; self.ret(self.tls_next)
    def s_TlsSetValue(self): self.tls = getattr(self, "tls", {}); self.tls[self.arg(0)] = self.arg(1); self.ret(1, 8)
    def s_TlsGetValue(self): self.ret(getattr(self, "tls", {}).get(self.arg(0), 0), 4)
    def s_TlsFree(self): self.ret(1, 4)
    def s_GetCommandLineA(self):
        if not hasattr(self, "cmdline"):
            self.cmdline = self.alloc(32); self.uc.mem_write(self.cmdline, b"incubation.exe\0")
        self.ret(self.cmdline)
    def s_GetFileType(self): self.ret(1, 4)
    def s_GetStdHandle(self): self.ret(0xF0000 + self.arg(0) % 16, 4)
    def s_GetModuleFileNameA(self):
        self.uc.mem_write(self.arg(1), b"C:\\game\\incubation.exe\0"); self.ret(21, 12)
    def s_GetCurrentThreadId(self): self.ret(1)
    def s_GetCurrentProcess(self): self.ret(0xFFFFFFFF)
    def s_GetActiveWindow(self): self.ret(0)
    def s_SetHandleCount(self): self.ret(self.arg(0), 4)
    def s_GetACP(self): self.ret(1252)
    def s_GetStartupInfoA(self): self.uc.mem_write(self.arg(0), bytes(68)); self.ret(0, 4)
    def s_GetEnvironmentStrings(self):
        a = self.alloc(8); self.uc.mem_write(a, b"\0\0\0\0"); self.ret(a)
    s_GetEnvironmentStringsA = s_GetEnvironmentStrings
    def s_FreeEnvironmentStringsA(self): self.ret(1, 4)
    s_FreeEnvironmentStringsW = s_FreeEnvironmentStringsA
    def s_MessageBoxA(self):
        print("MessageBox:", self.cstr(self.arg(1)), "|", self.cstr(self.arg(2))); self.ret(1, 16)
    def s__errno(self):
        if not hasattr(self, "errno"): self.errno = self.alloc(8)
        self.ret(self.errno)
    def _path(self, text):
        for prefix in ("", "CHData", "DATA", "Graphics", "WorldSet", "Missions", "Waves"):
            found = self._path1(prefix + "/" + text)
            if found: return found
        return None
    def _path1(self, text):
        parts = text.replace("\\", "/").split("/")
        here = ROOT if not text[1:2] == ":" else ROOT
        for part in [p for p in parts if p and p != "." and not p.endswith(":")]:
            try: entries = os.listdir(here)
            except OSError: return None
            hit = [e for e in entries if e.lower() == part.lower()]
            if not hit: return None
            here = os.path.join(here, hit[0])
        return here
    def s_CreateFileA(self):
        name = self.cstr(self.arg(0)); path = self._path(name)
        self.files = getattr(self, "files", {})
        if path is None or not os.path.isfile(path):
            print("CreateFileA(%s): missing" % name); self.ret(0xFFFFFFFF, 28); return
        self.next_handle = getattr(self, 'next_handle', 0x1000) + 1; handle = self.next_handle
        self.files[handle] = open(path, "rb"); self.paths = getattr(self, "paths", {}); self.paths[("f", handle)] = path; self.ret(handle, 28)
        if self.verbose: print("CreateFileA(%s) -> %#x" % (name, handle))
    def s_OpenFile(self):
        name = self.cstr(self.arg(0)); path = self._path(name)
        self.files = getattr(self, "files", {})
        if path is None or not os.path.isfile(path):
            print("OpenFile(%s): missing" % name); self.ret(0xFFFFFFFF, 12); return
        self.next_handle = getattr(self, 'next_handle', 0x1000) + 1; handle = self.next_handle; self.files[handle] = open(path, "rb"); self.paths = getattr(self, "paths", {}); self.paths[("f", handle)] = path
        if self.verbose: print("OpenFile(%s) -> %#x" % (name, handle))
        self.ret(handle, 12)
    def s__lread(self):
        data = self.files[self.arg(0)].read(self.arg(2)); self.uc.mem_write(self.arg(1), data); self.ret(len(data), 12)
    s__hread = s__lread
    def s__llseek(self):
        f = self.files[self.arg(0)]; f.seek(struct.unpack("<i", struct.pack("<I", self.arg(1)))[0], self.arg(2)); self.ret(f.tell(), 12)
    def s__lclose(self): self.files.pop(self.arg(0), None); self.ret(0, 4)
    def s_GetFileSize(self):
        f = self.files[self.arg(0)]; here = f.tell(); f.seek(0, 2); size = f.tell(); f.seek(here); self.ret(size, 8)
    def s_ReadFile(self):
        self.files = getattr(self, "files", {})
        if self.arg(0) not in self.files:
            print("ReadFile on unknown handle %#x from %#x" % (self.arg(0), self.u32(self.reg(UC_X86_REG_ESP)))); self.ret(0, 20); return
        f = self.files[self.arg(0)]; data = f.read(self.arg(2))
        self.uc.mem_write(self.arg(1), data)
        if self.arg(3): self.uc.mem_write(self.arg(3), struct.pack("<I", len(data)))
        self.ret(1, 20)
    def s_SetFilePointer(self):
        f = self.files[self.arg(0)]; f.seek(struct.unpack("<i", struct.pack("<I", self.arg(1)))[0], self.arg(3)); self.ret(f.tell(), 16)
    def s_GetFileInformationByHandle(self):
        f = self.files[self.arg(0)]; here = f.tell(); f.seek(0, 2); size = f.tell(); f.seek(here)
        info = bytearray(52); struct.pack_into("<I", info, 36, size); self.uc.mem_write(self.arg(1), bytes(info)); self.ret(1, 8)
    def s_CloseHandle(self):
        f = getattr(self, "files", {}).pop(self.arg(0), None)
        if f: f.close()
        self.ret(1, 4)
    def s_atoi(self):
        mo = re.match(r"\s*[+-]?\d+", self.cstr(self.arg(0))); self.ret(int(mo.group(0)) if mo else 0)
    def s_FreeLibrary(self): self.ret(1, 4)
    def s_wsprintfA(self):
        fmt = self.cstr(self.arg(1)); n = [2]
        def sub(mo):
            flags, width, conv = mo.group(1), mo.group(2), mo.group(3)
            v = self.arg(n[0]); n[0] += 1
            if conv == "s": text = self.cstr(v)
            elif conv in "di": text = str(struct.unpack("<i", struct.pack("<I", v))[0])
            elif conv == "u": text = str(v)
            elif conv in "xX": text = format(v, conv)
            elif conv == "c": text = chr(v & 255)
            else: text = ""
            if width:
                pad = "0" if flags == "0" else " "
                text = text.rjust(int(width), pad) if "-" not in flags else text.ljust(int(width))
            return text
        out = re.sub(r"%([-0]*)(\d*)l?([sdiuxXc])", sub, fmt).replace("%%", "%")
        self.uc.mem_write(self.arg(0), out.encode("latin-1") + b"\0"); self.ret(len(out))
    s_sprintf = s_wsprintfA
    def s__sopen(self):
        name = self.cstr(self.arg(0)); path = self._path(name)
        self.fds = getattr(self, "fds", {})
        if path is None or not os.path.isfile(path):
            print("_sopen(%s): missing" % name); self.ret(0xFFFFFFFF); return
        self.next_fd = getattr(self, 'next_fd', 2) + 1; fd = self.next_fd; self.fds[fd] = open(path, "rb"); self.paths = getattr(self, "paths", {}); self.paths[("fd", fd)] = path; self.ret(fd)
        if self.verbose: print("_sopen(%s) -> %d (oflag %#x)" % (name, fd, self.arg(1)))
    s__open = s__sopen
    def s__filelength(self):
        f = self.fds[self.arg(0)]; here = f.tell(); f.seek(0, 2); size = f.tell(); f.seek(here); self.ret(size)
    def s__read(self):
        data = self.fds[self.arg(0)].read(self.arg(2)); self.uc.mem_write(self.arg(1), data); self.ret(len(data))
    def s__lseek(self):
        f = self.fds[self.arg(0)]; f.seek(struct.unpack("<i", struct.pack("<I", self.arg(1)))[0], self.arg(2)); self.ret(f.tell())
    def s__close(self):
        f = self.fds.pop(self.arg(0), None)
        if f: f.close()
        self.ret(0)
    def s___RTDynamicCast(self):
        inptr, vfdelta, source, target = self.arg(0), self.arg(1), self.arg(2), self.arg(3)
        result = 0
        if inptr:
            vtable = self.u32(inptr + vfdelta)
            col = self.u32(vtable - 4)
            offset, cd = self.u32(col + 4), self.u32(col + 8)
            complete = inptr - offset
            if cd: complete -= self.u32(inptr - cd)
            hierarchy = self.u32(col + 16)
            count, array = self.u32(hierarchy + 8), self.u32(hierarchy + 12)
            name = lambda t: self.cstr(t + 8)
            for i in range(count):
                base = self.u32(array + 4 * i)
                td = self.u32(base)
                if td == target or name(td) == name(target):
                    mdisp, pdisp, vdisp = [struct.unpack("<i", struct.pack("<I", self.u32(base + 8 + 4 * k)))[0] for k in range(3)]
                    result = complete + mdisp
                    if pdisp >= 0: result += pdisp + struct.unpack('<i', struct.pack('<I', self.u32(self.u32(complete + pdisp) + vdisp)))[0]
                    break
        if self.verbose:
            print("   dynamic_cast(%#x [%s] -> %s) = %#x  from %#x" % (inptr, self.cstr(source + 8) if source else None, self.cstr(target + 8), result, self.u32(self.reg(UC_X86_REG_ESP))))
        self.ret(result)
    def s_strtok(self):
        text, delims = self.arg(0), self.cstr(self.arg(1), 100)
        here = text if text else getattr(self, "tok", 0)
        if not here: self.ret(0); return
        while self._bytes(here, 1) != b"\0" and chr(self._bytes(here, 1)[0]) in delims: here += 1
        if self._bytes(here, 1) == b"\0": self.tok = 0; self.ret(0); return
        start = here
        while self._bytes(here, 1) != b"\0" and chr(self._bytes(here, 1)[0]) not in delims: here += 1
        if self._bytes(here, 1) == b"\0": self.tok = 0
        else: self.uc.mem_write(here, b"\0"); self.tok = here + 1
        self.ret(start)
    def s_SetCursor(self): self.ret(0, 4)
    def s_ShowCursor(self): self.ret(0, 4)
    def s_GetCursorPos(self): self.uc.mem_write(self.arg(0), bytes(8)); self.ret(1, 4)
    def s_SetCursorPos(self): self.ret(1, 8)
    def s_GetTickCount(self): self.ticks = getattr(self, "ticks", 1000) + 20; self.ret(self.ticks)
    s_timeGetTime = s_GetTickCount
    def s_Sleep(self): self.ret(0, 4)
    def s__adjust_fdiv(self): pass


SNAPSHOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "kill_emulator.snapshot")      # not committed: it holds the game's data

def save_snapshot(m):
    import pickle
    regions = {}
    for name, (pe, base, original) in m.images.items():
        regions[base] = bytes(m.uc.mem_read(base, (pe.OPTIONAL_HEADER.SizeOfImage + 0xFFF) & ~0xFFF))
    regions[HEAP] = bytes(m.uc.mem_read(HEAP, m.heap_top - HEAP))
    attrs = {k: getattr(m, k) for k in ("heap_top", "next_handle", "next_fd", "names", "tok", "errno", "cmdline", "tls", "tls_next", "ticks", "seen") if hasattr(m, k)}
    files = {key: (path, (m.files[key[1]] if key[0] == "f" else m.fds[key[1]]).tell()) for key, path in getattr(m, "paths", {}).items() if key[1] in (m.files if key[0] == "f" else m.fds)}
    pickle.dump((regions, attrs, files), open(SNAPSHOT, "wb"), protocol=4)
    print("snapshot saved:", SNAPSHOT, "%d MB" % (os.path.getsize(SNAPSHOT) >> 20))

def load_snapshot(m):
    import pickle
    regions, attrs, files = pickle.load(open(SNAPSHOT, "rb"))
    for base, data in regions.items(): m.uc.mem_write(base, data)
    for k, v in attrs.items(): setattr(m, k, v)
    m.files, m.fds, m.paths = {}, {}, {}
    for (kind, handle), (path, position) in files.items():
        f = open(path, "rb"); f.seek(position)
        (m.files if kind == "f" else m.fds)[handle] = f; m.paths[(kind, handle)] = path
    print("snapshot loaded")

def run_shot(m, units, where, quiet, counts=None):
    """Runs the whole shot `0x46b450 (x, y, target x, target y, flag)` of one unit at another with the frame draw `0x40b6f0` stubbed, and logs what reaches the scene."""
    shooter, target = units[0], units[1]
    m.watch[0x4176c0] = lambda mm: mm.ret(1)           # the sound play call (DirectSound is not emulated)
    # the frame draw is replaced by the effects' tick `0x41e3d0` (what the frame does with the effect records, `[0x4fe640]` counts the live ones); the engine's check-in of
    # blobs and slots (`0x403cc0`) needs the game's camera and screen set-up and is skipped
    m.watch[0x403cc0] = lambda mm: mm.ret(1)
    def frame(mm):
        countdown = mm.u32(0x4fc0a0)                                 # the floating numbers (`0x40bbaf`) count down once per draw
        if 0 < countdown < 0x1000: mm.uc.mem_write(0x4fc0a0, struct.pack("<I", countdown - 1))
        mm.uc.reg_write(UC_X86_REG_EIP, 0x41e3d0)
    m.watch[0x40b6f0] = frame
    quiet[0] = True
    before = dict(counts or {})
    (sx, sy), (tx, ty) = where[shooter[0]], where[target[0]]
    print("-- shot of unit %d at (%d, %d) on unit %d at (%d, %d)" % (shooter[0], sx, sy, target[0], tx, ty))
    m.uc.mem_write(target[1] + 0x16, bytes([1]))                         # one hit point left: any hit kills
    for attempt in range(1, 13):
        m.stage = "shot %d" % attempt
        result = m.call(0x46b450, (sx, sy, tx, ty, 0), max_instructions=1_000_000_000)
        mrec = m.call(0x404bd0, (target[3],))
        hp = m._bytes(target[1] + 0x16, 1)[0]
        print("   shot %d: result %d, target hit points byte %d, slot status %d, object %#x" % (attempt, result, hp, m._bytes(mrec + 0x40, 1)[0], m.u32(mrec + 0x45)))
        if hp == 255 or not m._bytes(mrec + 0x40, 1)[0]:
            break
    print("   engine and hide-method calls during the shot(s):", {k: v - before.get(k, 0) for k, v in (counts or {}).items() if v != before.get(k, 0)})


def main():
    m = Machine()
    exe_pe, exe_base = m.load("Incubation.exe")
    tools_pe, tools_base = m.load("NewToolsR.dll")
    wlib_pe, wlib_base = m.load("ENGWLIB.DLL", base=0x20000000)
    eng_pe, eng_base = m.load("Eng3d.dll", base=0x30000000)
    m.bind_imports("NewToolsR.dll")
    m.bind_imports("Incubation.exe")
    print("loaded; stubs:", len(m.stub_names))
    # _initterm(begin, end): calls every non-null function pointer in between
    m.exports[("msvcrt.dll", "_initterm")] = m.put_code(bytes.fromhex("56 8b7424 08 3b7424 0c 730d 8b06 85c0 7402 ffd0 83c604 ebed 5e c3".replace(" ", "")))
    m.exports[("msvcrt.dll", "_EH_prolog")] = m.put_code(bytes.fromhex("6aff50 6a00 8b44240c 896c240c 8d6c240c 50 c3".replace(" ", "")))
    m.exports[("msvcrt.dll", "_ftol")] = m.put_code(bytes.fromhex("83ec10 d93c24 668b0424 660d000c 6689442404 d96c2404 df7c2408 d92c24 8b442408 8b54240c 83c410 c3".replace(" ", "")))
    for fname, body in (("sin", "d9fa".replace("d9fa", "d9fe")), ("cos", "d9ff"), ("sqrt", "d9fa"), ("atan", "d9e8d9f3"), ("fabs", "d9e1"), ("tan", "d9f2ddd8")):
        if fname == "atan": body = "d9e8" + "d9f3"          # fld1; fpatan (atan(x) = atan2(x, 1))
        if fname == "atan": code = bytes.fromhex("dd442404" + "d9e8" + "d9f3" + "c3")
        else: code = bytes.fromhex("dd442404" + body + "c3")
        m.exports[("msvcrt.dll", fname)] = m.put_code(code)
    m.exports[("msvcrt.dll", "fmod")] = m.put_code(bytes.fromhex("dd442404 dd44240c d9c9 d9f8 dfe0 9e 7af9 ddd9 c3".replace(" ", "")))
    m.exports[("msvcrt.dll", "atan2")] = m.put_code(bytes.fromhex("dd442404 dd44240c d9f3 c3".replace(" ", "")))
    m.exports[("msvcrt.dll", "_CIfmod")] = m.put_code(bytes.fromhex("d9c9 d9f8 dfe0 9e 7af9 ddd9 c3".replace(" ", "")))
    m.bind_imports("NewToolsR.dll")
    m.bind_imports("Incubation.exe")
    m.bind_imports("ENGWLIB.DLL")
    m.bind_imports("Eng3d.dll")
    print("DllMain ->", m.call(tools_base + tools_pe.OPTIONAL_HEADER.AddressOfEntryPoint, (tools_base, 1, 0)))
    dll_name = m.alloc(32); m.uc.mem_write(dll_name, b"ENG3D.DLL\0")
    m.stage = 'engine loader'
    print("engine loader 0x401000 ->", m.call(0x401000, (dll_name,)))
    m.call(0x4aec68, (0x4bf040, 0x4bf044)); m.call(0x4aec68, (0x4bf000, 0x4bf03c))   # the C runtime's static initialisers
    if "-vv" in sys.argv:
        def text(mm, obj):
            p_ = mm.u32(obj + 4) if obj else 0
            try: return mm.cstr(p_, 40)
            except Exception: return "?"
        def cmp_(mm): print("   compare %r with %r" % (text(mm, mm.reg(UC_X86_REG_ECX)), text(mm, mm.arg(0))))
        m.watch[m.u32(0x52572c)] = cmp_
    if "-vv" in sys.argv:
        m.watch[m.u32(0x5256e4)] = lambda mm: print("   list insert into %#x" % mm.reg(UC_X86_REG_ECX))
        m.watch[m.u32(0x525738)] = lambda mm: print("   iterator over %#x" % mm.arg(0))
        def lookup(mm):
            name = mm.arg(0); print("   LOOKUP object %#x" % name, "str", mm.cstr(mm.u32(name + 4), 40) if name else None, "list words", [hex(mm.u32(0x524310 + 4 * i)) for i in range(4)])
        m.watch[0x4af63a] = lookup
        m.watch[m.u32(0x52573c)] = lambda mm: print("   IsPastEnd on", hex(mm.reg(UC_X86_REG_ECX)), [hex(mm.u32(mm.reg(UC_X86_REG_ECX) + 4 * i)) for i in range(4)])
        m.watch[0x4af36d] = lambda mm: print("   register class %#x" % mm.arg(0))
    resumed = "--resume" in sys.argv and os.path.exists(SNAPSHOT)
    if resumed: load_snapshot(m)
    m.stage = 'graphics start-up (parses the character files)'
    if not resumed: print("graphics start-up 0x4046a0 ->", m.call(0x4046a0, max_instructions=400_000_000))
    scene = m.u32(0x4fae30); charisma = m.u32(0x4f68f0)
    print("charisma %#x scene %#x" % (charisma, scene))
    def message(mm):
        a = [mm.arg(i) for i in range(4)]
        texts = []
        for v in a:
            try: texts.append(mm.cstr(v, 80) if 0x400000 <= v < 0x600000 else hex(v))
            except Exception: texts.append(hex(v))
        key = tuple(texts); mm.seen = getattr(mm, "seen", {})
        mm.seen[key] = mm.seen.get(key, 0) + 1
        if mm.seen[key] <= 2: print("   game message/assert:", texts)
    m.watch[0x453e00] = message
    counts = {}
    quiet = [True]
    for address, label in ((0x4a61ec, "part hide method"), (0x4a753e, "model slot 4"), (0x49da33, "base hide walk"), (0x4971e6, "scene RemoveObject"), (0x49761d, "scene DestroyObject")):
        m.watch[address] = (lambda text: lambda mm: (counts.__setitem__("<" + text + ">", counts.get("<" + text + ">", 0) + 1), print("  >>", text, "called from", hex(mm.u32(mm.reg(UC_X86_REG_ESP)))) if not quiet[0] else None))(label)
    engine_names = {a: n for (img, n), a in m.exports.items() if img == "eng3d.dll" and not n.startswith("#")}
    def engine_hook(name):
        def hook(mm):
            counts[name] = counts.get(name, 0) + 1
            if not quiet[0] and name not in ("_E3D_check_collision", "_E3D_c_rotate_and_project_coord", "_E3D_init_matrix_RzRxRy", "_E3D_set_collision_vector"): print("     engine call", name, "from", hex(mm.u32(mm.reg(UC_X86_REG_ESP))))
        return hook
    for a, n in engine_names.items(): m.watch[a] = engine_hook(n)
    m.stage = 'Info.lcl script'
    if not resumed: print("Info.lcl script 0x479050 ->", m.call(0x479050, (0x4c5fe0,), max_instructions=1_000_000_000))
    print("  model of unit type 1:", repr(m.cstr(0x51c08c + 126, 40)))
    m.files = getattr(m, "files", {}); m.files[0x777] = open(os.path.join(ROOT, "Missions", "_C_101.lev"), "rb")
    m.stage = 'level load'
    if not resumed:
        print("level load 0x4195a0 ->", m.call(0x4195a0, (0x777,), max_instructions=2_000_000_000))
        save_snapshot(m)
    print("world %r level %r" % (m.cstr(0x4fd114, 40), m.cstr(0x4fd219, 40)))
    units = []
    for i in range(200):
        rec = m.call(0x477ae0, (i,))
        if rec and m._bytes(rec + 0x16, 1)[0]:
            slot = m._bytes(rec + 0x4b, 1)[0]; mrec = m.call(0x404bd0, (slot,))
            units.append((i, rec, m._bytes(rec + 0x4c, 1)[0], slot, m.u32(mrec + 0x45) if mrec else None, m._bytes(mrec + 0x40, 1)[0] if mrec else None))
    print("units with a record:", len(units)); [print("   unit", i, "record %#x type %d slot %d object %s status %s" % (r, t, sl, hex(o) if o else o, st)) for i, r, t, sl, o, st in units[:6]]
    if "--stop" in sys.argv: return
    where = {}
    for y in range(64):
        for x in range(64):
            cell = m.call(0x42f730, (x, y))
            if cell:
                index = struct.unpack("<H", m._bytes(cell + 7, 2))[0]
                if index != 0xFFFF: where[index] = (x, y)
    print("unit cells:", where)
    if "--shot" in sys.argv:
        run_shot(m, units, where, quiet, counts)
        return
    victim = units[0]
    print("   engine calls so far:", dict(sorted(counts.items(), key=lambda kv: -kv[1])[:12])); quiet[0] = False
    svt = m.u32(scene)
    def draw_pass(label):
        before = dict(counts)
        quiet[0] = True
        try: m.call(m.u32(svt + 0x38), (), ecx=scene, max_instructions=200_000_000)
        except UcError as error: print("   draw pass failed:", error)
        delta = {k: v - before.get(k, 0) for k, v in counts.items() if v != before.get(k, 0)}
        print("   %s: scene slot 14 (+0x38) made engine calls %s" % (label, dict(sorted(delta.items(), key=lambda kv: -kv[1])[:8])))
        quiet[0] = False
    draw_pass("all six units, status 1")
    print("-- status 5 (the kill dispatcher's 0x405320) on unit", victim[0], "->", m.call(0x405320, (victim[3], 5)))
    draw_pass("unit 0 at status 5")
    print("-- removal 0x405350 of unit", victim[0])
    m.call(0x405350, (victim[1],))
    mrec = m.call(0x404bd0, (victim[3],))
    draw_pass("unit 0 removed")
    print("   after: status byte", m._bytes(mrec + 0x40, 1)[0], "object", hex(m.u32(mrec + 0x45)))


if __name__ == "__main__":
    main()
