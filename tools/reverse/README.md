# Reverse-engineering tools

Scripts used to work out formats from the game's own code. They need the user's installed game (the
folder `INCUBATION_DATA`, default `~/Games/incubation-original/app`); nothing from it is kept here.

    # from the repository root (the venv lives at ./.venv, ignored by git)
    python3 -m venv .venv && .venv/bin/pip install unicorn pefile capstone pillow
    # then, from tools/reverse:  ../../.venv/bin/python exe.py sym <regex>

* `exe.py` reads `Incubation.exe`: `sym <regex>`, `dis <addr|name> [n]`, `str <regex>`, `xref <addr>`. `calls.py` is a call-graph helper. `vcalls.py <addr> [--from <addr>]` is a static call graph with the virtual calls linked by vtable slot (an over-approximation: a path is a candidate, only "no path" proves something; see its docstring).
* `kill_emulator.py` runs the executable's start-up, script loader and level loader with `NewToolsR.dll`, `ENGWLIB.DLL` and `Eng3d.dll` (stubs for the C runtime and Win32), puts real units into the scene and watches the hide method and the engine's entry points while a unit's model is removed and while a forced-kill shot runs (about 3 min, `--resume` from a saved snapshot, `--shot`; see `docs/reference/rendering.md`).
* `creator_emulator.py`, `ray_emulator.py`, `area_emulator.py`, `glide_emulator.py`, `flight_emulator.py`, `projection_emulator.py`, `dir_emulator.py`, `splash_emulator.py` run routines of the executable in Unicorn; their JSON output is the reference for tests in `Tests/IncubationKitTests`.
* `eng3d_emulator.py` runs functions of `Eng3d.dll` in an x86 emulator (Unicorn). It is the **oracle**: a
  decoder written from the disassembly is correct when its output equals the DLL's, byte for byte.
* `visn_reference.py` is a readable Python decoder for the `VISN` textures.
* `compare_visn.py` runs both over every distinct texture of the game (306 pictures, 0 differences).

## What was learned about Eng3d.dll

* A 32-bit Watcom-built DLL (sections `BEGTEXT` and `DGROUP`) with 89 exports and its Watcom debug
  information appended after the last section, which names about 900 functions and source files.
  Function symbols there are `u32 offset, 01 00 01 00 04, u8 length, name`, with offsets relative to the start
  of the code (0x401000).
* The picture decoder is hand-written assembly: `_E3D_decode_picture(source, destination, pitch)`
  (export 0x4023E8) enters at 0x41263C, checks `VISN`, reads the header, builds the two Huffman tables and
  dispatches on the mode byte through the table at 0x41A97C (mode 2 -> 0x412868, the 4:4:4 8 x 8 loop).
* `_E3D_init_vision(format)` (0x413BB6) must run once first: it builds the colour-conversion tables
  (format nibbles red/green/blue, so 0x565) and the fixed Huffman tree for table definitions
  (`0x412F80`). Skipping it makes the decoder bail out or crash, which is how that was found.
* Static data: fixed code lengths at 0x41A998, zigzag rank at 0x41A9AC, base quantiser tables at 0x41AA30 and
  0x41AA70 (the standard JPEG tables), AAN scale factors at 0x41AAB0, colour coefficients at 0x41ACB0.
