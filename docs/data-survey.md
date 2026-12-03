# Original data survey (GOG 2.2.0.20, 284 MB extracted)

Engine DLLs shipped with the game: `Eng3d.dll`, `ENG3DFX.DLL` (3dfx/Glide path), `aWin.dll`,
`BGLWin*.dll` (Blue Byte Game Library), `audiere.dll`, libogg/libvorbis. Executables:
`Incubation.exe`, `Editor.exe`, `iDesigner.exe`. `Manual.pdf` documents the rules.

| Ext | Count | Where | Status |
|-----|-------|-------|--------|
| wav | 407 | Briefing/, Waves/ | standard WAV |
| ogg | 32 | music/ | standard Ogg Vorbis |
| bmp | 108 | Graphics/ | standard 8-bit BMP |
| pal | 24 | Graphics/ | actually BMP files, used for their palette |
| txt | 123 | DATA/TXT, WorldDesc | plain text (localised strings, unit data — to check) |
| dir | 42 | */Textures/ | text, starts `3DI [DIRECTORY]`, lists texture names |
| din | 42 | */Textures/ | binary, magic `DBIN`, texture blobs |
| 3dw | 42 | WorldSet/*/Worlds/ | text, starts `3DW [COORD_SYSTEM]`, scene description |
| cho | 237 | CHData/Objects, Video/ | binary models (`V100ModelDesc`, `V100PartDesc`) |
| cha | 245 | CHData/Animations, Video/ | binary animations (`KeyFramedAnimationDesc`) |
| lib | 79 | Libs/ | **decoded** — sprite libraries, see below |
| img | 42 | Video/*/IMG | binary, `TRIG.IMG` looks like a trig lookup table |
| bin | 21 | Video/*/Objects | binary, unknown |
| lev | 155 | Missions/ | **decoded** (grid and units) — mission maps, see below. 153 in `Missions/`, 2 editor backups |
| lcl | 176 | Missions/ | obfuscated mission scripts/settings. Not a plain XOR key; per-offset scheme |
| gcl | 2 | DATA/ | plain text `[LCL]` settings |

Missions: 150 `_C_` (campaign), 50 `_M_`, 50 `_O_`, 20 `_S_`, 30 `upgrade`.

## Suggested order of attack

1. Standard formats first (BMP/PAL, WAV, OGG, text), so a window can show real art and play sound.
2. `.lib` sprite libraries and fonts, so the GUI can be drawn.
3. `.lev` maps plus unit/terrain tables, enough to render a battlefield.
4. `.lcl` decoding, for mission scripts and objectives.
5. `.cho`/`.cha`/`.din`/`.3dw`, the 3D models, animations and scene files, in Metal.
6. Game rules, then AI, using `Manual.pdf` and the data tables as the spec.

## Decoded: `.LIB` sprite libraries

All 79 `.LIB` files (58 under `Libs/`, 21 more among the 3D-object data) were checked; `Libs/` is
what the app browses. All values are little-endian `UInt32`.

    header (20 bytes)  magic 0xFF | entry count | end of payload | 20 | offset of pixel data
    directory          count x 36 bytes:
                         type (always 2) | width | height | reserved | pixel offset | index |
                         byte count (= width * height) | anchor x | anchor y
    pixel data         sprites back to back; offsets are relative to the start of this block

* Sprites are raw 8-bit palette indices, top row first. Palette index 0 is transparent.
* `pixel data offset = 20 + 36 * count`, and offsets chain with no gaps. Files can carry 1–3 stray
  bytes after the payload.
* The `reserved` word is sometimes garbage (uninitialised memory in the original tool); ignore it.
* The anchor is the point inside the sprite placed on its draw position: the hotspot for
  `mouse.LIB`, the baseline for fonts, the centre for `sm.LIB` markers, and a design-time position
  near (320, 259) for GUI libraries. Item libraries leave anchor y as garbage.
* Libraries carry no palette. `Graphics/<name>.pal` (a BMP used for its palette) is paired by name,
  with exceptions encoded in `GameData.paletteName(forLibrary:)`: `Items/item_e*` -> `items_e.pal`,
  `Items/item_w*` -> `items_w.pal` (13–16 have `itm_w_<N>.pal`), `uicons2` -> `UIcons.pal`.
  Verified visually for buttons, mouse, uicons2 and item_w13.

**Open question:** `font_0..3`, `addons` and `addons2` have no `.pal`; they must take their colours from
the screen they are drawn on. `addons` holds large dialog frames whose fill is a single index. None of
the palettes tried (MsgScr, GUI/plate_*, Ship, Credits, buttons, ui, options) looked right. The viewer
shows them in false colour. To resolve this, find which palette the engine selects when it draws them.

## Decoded: `.lev` mission maps

153 maps (campaign `_C_`, `_M_`, `_O_`, `_S_`, the `_I_001` logo wall and `upgrade_*`). Files are raw
dumps of the editor's in-memory structs: little-endian, fixed offsets, and unused bytes are the C
runtime's `0xCD` uninitialised-heap fill (so ignore anything that is `cd cd cd ...`). Implemented in
`LevelMap`.

    0x000  string[261]  mission that follows this one ("" for skirmish maps)
    0x105  string[261]  own id, e.g. "_C_104" (equals the file name in all 153 maps)
    0x244  string[261]  level name, e.g. "Level05b"
    0x349  string       world set, e.g. "E00"
    0x357  u32 height   0x35B u32 width        (height first!)
    0x360  width*height cells, 23 bytes each, row-major
    then   unit records, 91 bytes each, up to the first record whose first byte is 0
    then   ~200 KB more (see open questions)

**Cell** (23 bytes). The layout is easiest to see starting at the flag byte:

    +0  u8   flag, 1 almost always
    +1  u32  object word (see below)
    +5  u16  cell number (== its index; used as a consistency check)
    +7  u16  occupant: index of the unit standing here, 0xFFFF for none
    +9  u8   x (== index % width)      +10 u8 y (== index / width)
    +11 u8   marker (97% zero)
    +13 u8   terrain class, 0...4
    other bytes: constant 0, 0xFF or 0xCD padding

**Unit** (91 bytes): name in the first 21 bytes (NUL-terminated), x at +66, y at +67 (repeated at
+81/+82). The map size always bounds them.

How this was established, and how much to trust it:
* Sizes: file size = fixed + 23 * width * height exactly (verified on 40x40, 40x34 and 20x20 maps).
* Cell numbers count 0...n-1 with x/y matching in all 153 maps. The first cell starts at 0x360 and
  the last one runs straight into the first unit record, which is why an early attempt that started
  the table at 0x365 appeared to overlap the unit names by 5 bytes.
* Unit positions lie inside the map for all 2,434 units. For 75% of them the cell at that position
  names the unit back; the rest say "none" (unexplained).
* 152 of 153 maps resolve (world set, level name) to a real `WorldSet/.../*.3DW`; `_I_001` names a
  world set `Z00` that is not shipped.
* 26 maps have no units at all (22 are `_M_` multiplayer maps; also the `_C_XXX`/`_C_YYY` templates).

**Open questions**
* Meaning of the five terrain classes. Plotted, they form clear regions (open ground, corridors,
  enclosures, blocked areas) but nothing names them yet. Probably in `DATA/` or the `.lcl` files.
* The object word. Non-zero in ~20% of cells forming wall/equipment shapes; byte 0 looks like a
  rotation (0x40/0x80/0xA0/0xD0), byte 1 like an object number. It does **not** match the numbers
  in `WorldDesc/*.lcl` (131 of 153 maps use numbers absent from their world's catalogue), so the
  numbering is something else.
* The marker byte, the other 70+ bytes of each unit record (type, owner, stats, orders), the byte
  at 0x222/0x223 (a small count; not the unit count) and the 0x20A...0x21E block (four 1500s).
* The ~200 KB after the units: fixed-capacity tables with unused slots, including a 900-entry array
  of 70-byte records at the end. Not yet examined.
* Terrain height and geometry are not in `.lev`; they belong to the `.3DW` scene.
