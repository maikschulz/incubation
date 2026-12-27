# Data formats of the original game (GOG 2.2.0.20)

What the files of the game are and how they are read. Everything here is implemented in `IncubationKit` and tested against
the real install (tests skip when it is absent). Open points are in [`open-questions.md`](open-questions.md); addresses of
the executable (`0x4xxxxx`) are cited so [`../binary-map.md`](../binary-map.md) can list what was read.

**Confidence words.** *read* = taken from the disassembly; *emulated* = a reference run in Unicorn agrees; *measured* = checked
against data or a screenshot of the real game; *assumed* = a guess that fits and has not been disproved. Anything without a word
is measured against the data.

## Files

| Ext | Count | Where | Reading |
|-----|-------|-------|---------|
| wav | 407 | `Briefing/`, `Waves/` | standard WAV |
| ogg | 32 | `music/` | standard Ogg Vorbis |
| bmp | 108 | `Graphics/` | standard 8-bit BMP |
| pal | 24 | `Graphics/` | BMP files used only for their palette |
| txt | 123 | `DATA/TXT` | mostly inverted text (briefings, campaign text) |
| lcl | 176 | `Missions/`, `DATA/`, `WorldDesc/` | inverted text: mission scripts, GUI scripts, data tables |
| gcl | 2 | `DATA/` | plain `[LCL]` settings |
| lib | 79 | `Libs/` and the 3D data | sprite libraries |
| lev | 155 | `Missions/` | mission maps (153 plus 2 editor backups) |
| din / dir | 42 + 42 | `*/Textures`, `*/Objects` | binary and text directories of textures and objects |
| bin | 21 | `WorldSet/*/Objects`, `Video/*/Objects` | `prototyp.bin`: 3D object meshes |
| 3dw | 42 | `WorldSet/*/Worlds` | scenes |
| cho / cha | 237 / 245 | `CHData/`, `Video/` | character models and animations |
| img | 42 | `Video/*/IMG` | binary tables (`TRIG.IMG` is a trigonometry table) |

Missions: 150 `_C_` (campaign), 50 `_M_` (multiplayer), 50 `_O_`, 20 `_S_` (skirmish), 30 `upgrade_*` (the supply scenes).
Executables: `Incubation.exe`, `Editor.exe`, `iDesigner.exe`; engine DLLs `Eng3d.dll`, `ENG3DFX.DLL` (Glide), `aWin.dll`, `BGLWin*.dll`.
The map names the game shows are matched to mission numbers in [`../campaign-maps.md`](../campaign-maps.md).

## Inverted text (`.lcl`, most `.txt`)

Every byte is inverted (`~byte`); a file whose first bytes are mostly >= 0x80 is inverted, and the decoded text starts `\x01[LCL]`
(`LCLScript`). A line starting `*` is a comment; a statement is `Name ( arg, arg, ... );` with integer or "quoted" arguments.

`DATA/Info.lcl` is the game's data-definition script:

| Statement | Count | Content |
|-----------|-------|---------|
| `SetCtrlMapInfo` | 11 | terrain classes: index, type, delay, cover %, name |
| `SetUnitInfo` | 36 | unit types: id, name, model, player, MP, HP, FP, front/rear armour, default weapon, special, species, experience, size, height, key |
| `SetWeaponInfo` / `SetWeaponInfo2` | 41 / 42 | weapons / their sounds |
| `SetEquipInfo` | 19 | equipment: id, name, cost, skill requirement (CON, LW, HW, TS, MS, LS), tech level, key, icon |
| `SetVolumeCtrl` | 103 | per-sound volumes |

`SetWeaponInfo` lists a weapon's skill requirement as LW, HW, TS, CON; `SetEquipInfo` and the unit record use CON, LW, HW, TS, MS, LS
(`GameRules` reorders). The header comment of `SetUnitInfo` documents the specials (2 refreshes all hit points, 14 no movement, 12 explodes
and hits neighbours ...) and the species (0 human, 1 alien, 2 unorganic, 3 mech). The weapons handbook's printed figures pin the
`SetWeaponInfo` columns (`OriginalRulesTests.weaponsAndEquipmentMatchTheHandbooks`).

Terrain classes: 0 Undefined (ordinary floor in most maps), 1 Free Place, 2 Wall, 3 Hole, 4 Deep Hole, 5 Debris, 6 Poison,
7 Enormous Obstacle, 8 Ladder, 9 Teleporter Entry, 10 Teleporter Exit. Only 0...4 occur in the maps; 4 forms the big blocks, 2 the outlines.

## `.LIB` sprite libraries (`SpriteLibrary`)

All values little-endian `UInt32`. Header (20 bytes): magic 0xFF, entry count, end of payload, 20, offset of pixel data. Directory: count x 36
bytes: type (2), width, height, reserved (sometimes garbage; ignored), pixel offset, index, byte count (= w x h), anchor x, anchor y.
Pixels: raw 8-bit palette indices, top row first, index 0 transparent; offsets chain with no gaps; 1-3 stray bytes may follow.

The anchor is the point of the sprite placed on its draw position (hotspot for `mouse.LIB`, baseline for fonts, centre for `sm.LIB`).
Some libraries' anchors are garbage (item libraries leave y undefined; some read 318, 258): **use an anchor only when it lies inside the
sprite, else the centre**. Reticles 43-47 of `mp.LIB` anchor at (12, 5) of 25 x 16.

Libraries carry no palette. `Graphics/<name>.pal` is paired by name with the exceptions in `GameData.paletteName(forLibrary:)`
(`Items/item_e*` -> `items_e.pal`, `Items/item_w*` -> `items_w.pal`, 13-16 `itm_w_<N>.pal`, `uicons2` -> `UIcons.pal`).
`font_0..3` need no palette: a glyph's pixels are 1 (the letter) and 2 (its edge), coloured by the caller. The blit `0x4475d0` turns indices into colours through one table (`0x447bb0` sets it): the background picture's palette (`0x43c630`) or `buttons.pal` (`0x43c660`). `addons2` (one ruled panel, 492 x 53) is drawn under the background's palette, by the mission report (`0x45e690`). `addons` (two window frames and two small squares) is loaded and freed by the menu and mission-control screens (`0x44b2c0`, `0x4540b4`) and **never drawn**; its colours are `buttons.pal`'s.

## `.lev` mission maps (`LevelMap`)

Raw dumps of the editor's structs: little-endian, fixed offsets, unused bytes are the runtime's `0xCD` fill. The first 0x360 bytes are the
**level struct**, loaded by the executable at `0x4fced0` (address - 0x4fced0 = file offset).

    0x000  string[261]  mission that follows ("" for skirmish)     0x105 string[261] own id ("_C_104")
    0x20a  4 x u32      equipment points (four 1500s)              0x21a u32 skill points   0x21e u32 tech level
    0x222  u8 game type (1 campaign, 2 skirmish, 3 multiplayer, 4 test, 5 arena)   0x223 u8 campaign step (the mission's: 1-34, 40-79)
    0x224  u32 camera ceiling (the highest eye of the user view; default 19,200, maps hold 19,200-64,000)
    0x228  28 bytes unused (0 in every map; no instruction addresses them)
    0x244  string[261]  level name ("Level05b")                    0x349 string[10]  world set ("E00")
    0x353  u32          run time only: the loaded mission script's handle (`0x4196fa`, released `0x417dd1`)
    0x357  u32 height   0x35B u32 width   (height first)
    0x35f  u8           a letter the level editor keeps (default 'a'); the loader hands it to `0x42c490`, which returns 1 without using it
    0x360  width x height cells, 23 bytes each, row-major
    then   unit records, 91 bytes each, up to the first whose first byte is 0
    then   ~200 KB of fixed-capacity tables (below)

`0x44d740` copies the level's equipment points, skill points and tech level to one human player unless the game being played is a network game (*read*; [`screens.md`](screens.md), "Level Options").

**Cell** (23 bytes): `+0` flag (1), `+1` u32 **object word**, `+5` u16 cell number (= index), `+7` u16 occupant (unit index, 0xFFFF none),
`+9`/`+10` x, y, `+11` **action points** (the per-field value scripts read and write; 1 = deployment cell), `+13` terrain class 0...4.

The object word is **the cell's obstacle height** for the engine's line-of-sight test (`0x46c720` reads `[cell + 1]`) and `SetHeight(x, y, h)`
writes `h x 160` there (`0x4428b0`). Both take all four bytes as one signed number (negative on lowered cells); byte 1 is simply the word / 256 (`LevelMap.Cell.heightByte`), a height and not the number of a model. A per-cell table at the end of the file (`LevelMap.objectHeights`, the last 2,500 x 70 bytes: x, y at
+68/+69, world x, y at +16/+20, height at +24 s32) repeats it; it is the engine's obstacle height, not always the drawn height.

**Prop table** (`LevelMap.props`): in front of the per-cell table, 150 records of 66 bytes behind a header of 724 bytes (0x2d4, read into `0x4fa528`; loader `0x407c70`: header, props, per-cell table). **Only the first `n` records exist in the game**, `n` the header's word at +0x28c (`[0x4fa7b4]`): the rest are what the editor's delete leaves behind (`0x406c30` moves the later records down and lowers the count; 59 of 153 maps have some) or were never used (0xCD). In `_C_105` seventeen of them stand on the deployment terminal.

**Unit** (91 bytes): `+0..20` name (instance name: "Chainsaw Steele" uses the Scout type), `+21` movement points, `+22` hit points (often 0:
hit points are computed at run time), `+25` fire points ("fighting strength", 3 for every human), `+26..+31` skill levels (condition, light
weapon, heavy weapon, technical, medical, leadership), `+33..+52` equipment flags 0/1 (flag for id e at +33+e; id 2 is skipped by `Info.lcl`),
`+54` front and `+55` rear armour, `+61` ammunition (255 unlimited; double with an Ammo Pack, id 6), `+63` weapon id, `+66/+67` x, y (repeated at
+81/+82), `+68` own index, `+69` owner (0-3 human players 1-4, 252 destroyable scenery, 254 invalid, 255 computer), `+70` **facing**
(see below), `+76` unit type id, `+78` **AI group** (what `GetUnitsInGroup` and `GroupOnField` test). Armour values follow the item worn: none
0/0, Light 3/2, Standard 4/2, Attack 5/0, Heavy 6/4 (front/rear); the executable's own tables are `0x475490` / `0x4754f0` (*read*).
The stat bytes are per-unit copies of the type's stats, which a mission may change (Pyr'Coo 6/4 against the type's 5/3).

Byte `+70` takes 0...7 and is the start facing in the engine's own numbering (a permutation of the compass; ring order 4, 2, 7, 1, 5, 0, 6, 3 from
the neighbour tables `0x46a930` / `0x46a9a0`); human facing is the player's choice and not mission data. The other bytes hold run-time values
(+23 experience, +24 skill points, +56 commendations, +62 heat, ...): see [`rules.md`](rules.md). Among them **+80** is the distance walked since the side's turn started, 10 for a straight step and 15 for a diagonal one (`0x46e7a1`, zeroed at
`0x4782f2`; only the test of special 4 reads it, and no unit type has that special), and **+86** the slot of the figure's running animation in the table at `0x4fa830` (`0x477970` sets it, `0x477980` clears it, `0x477990` reads it; 0 none).
No instruction was found that reads or writes **+59, +60 or +84**: the shipped maps hold leftovers there on a few alien records.

**Deployment cells**: cells with action points exactly 1 form the area where the player places the squad (`_C_100` has three, (11,9), (11,10),
(12,10), matching the real deployment screen with row 0 at the bottom edge); 19 maps have none. **The squad is not in the map** (it comes from the
roster); some missions place humans themselves (`_C_104`).

Row 0 is at small z (the bottom of a top-down view), column 0 at the left. File size = fixed part + 23 x width x height; 152 of 153 maps resolve
(world set, level name) to a real `.3DW` (`_I_001` names the unshipped world set `Z00`); 26 maps have no units (22 multiplayer maps and the
`_C_XXX` / `_C_YYY` templates).

## Mission scripts (`MissionScript`, 153 files)

Same inverted text. Language and commands: [`scripts.md`](scripts.md).

## 3D objects (`prototyp.din` / `.bin`, `ObjectLibrary`)

Each world (`WorldSet/World_A00` ... `I00`) has a library of ~2,100 objects (19,449 in all): terrain chunks (`LEVEL04C.000`), scenery and
equipment (`L010ED00.3DI`), effects and the parts of character models (`P0_003_OBERKOERPER`).

**Directory** (`prototyp.din`): records of u32 name length, the name, NUL, u32 offset into `prototyp.bin`; an object ends where the next begins.
`prototyp.dir` has the same names with the bounding radius in its last column.

**Object** (packed little-endian):

    0x00  s32 radius, s32 xmin xmax ymin ymax zmin zmax
    0x1c  table of (u16 type, s32 offset) chunk links; ends ff ff <vertex count>   (count = u16 at 0x52 for the plain layout)
    0x54  vertices, count x (s32 x, y, z)
    then  u16 k, k x (s16 x,y,z unit normal, 2.14 fixed point), u16 polygon count
    then  polygons: u16 type, s16 plane id, s32 plane distance, u16 record length, u16 colour, u16 n, n x u16 vertex index, n x (u16 u, u16 v), s32 trailer
    then  the collision section (named by the s32 at 0x2a)

* A **textured** polygon record is `18 + 6n` bytes; a **flat** polygon (colour word only, no texture coordinates) is `14 + 2n`. Records chain by
  their length. Complex objects (terrain chunks, larger objects) interleave BSP node records with polygon lists; scanning for records whose
  length and vertex indices are valid finds all polygons. The drawing's BSP nodes and the rest of the chunk table are not interpreted.
* **Collision** (`Eng3d.dll` `0x406635`): the s32 at **0x2a** is the offset, from 0x2a itself, of a list of (s16 type, s32 offset) sections ended by a negative type, followed by the s32 offset (from that word) of the collision tree. A node is s16 n: with n < 0 an inner node (its first child 8 bytes on, the second at the s16 offset 6 bytes on, from after n), otherwise n
  polygon records in the layout above. The tree holds every polygon of the model and every polygon in it stops the ray. **Offset 0 at 0x2a: the model has no collision data and no ray meets it** (the doors, levers and hatches `L1xxEX00`, `L045EA00`, `L100EA00`, the fires, `A_PANEL` and some scenery).
* Objects with moving parts (doors `L100EA00`, `L100EX00`, `L108EX00`, `L111EX00`, hatches, the drawbridge, ammo boxes) have a longer chunk
  table and further vertex blocks, numbered continuously, each behind its own plane table (up to 32 planes in the game's files). The **part records** at the end of the file are s32 x, y, z, first vertex, first plane, 0 (the block's first vertex and the index of its first plane, one less than the lowest plane id of its polygons, in all 36 records of the game); the block's length is the vertex count in front of it. They belong to the moving parts (the leaves of a door, the flaps of the plant tube, the lid of an alien tube). The stored pose is the *open* door; the closed pose is the open one with the
  retracted leaf raised until its top meets the box's top (3,200 for `L100EA00`, 3,680 for `L100EX00`; `Prototype.closedVertices`).
* About 1% of objects (fire, panels, some equipment) are billboards with another layout and are rejected.
* **Axes of an object: x right, y forward, z up.** Scene positions are x right, y down, z forward (`X_RIGHT_Z_INFRONT_Y_DOWN`): an instance's
  vertex `(x, y, z)` is drawn at `(x + px, up = z - py, forward = y + pz)`. About 800 units are a metre; a **map cell is 3,200 units**; cell
  (cx, cy) is centred at (3,200 cx, 3,200 cy), so a 20-cell grid spans -1,600...62,400.
* The polygon's **trailer is its texture index**, the 0-based position of its picture in the world's `Textures/texture.dir`; `(u, v)` are 15-bit
  fixed point (32768 = the full 256 pixels), never beyond one picture.
* The **colour** word is RGB565. For flat polygons it is the colour drawn, as it is ([`rendering.md`](rendering.md)). Colour 0 on a textured
  polygon means "no tint". A textured polygon's word is **not** applied as a tint (verified on three real cases: the docks of *Enter the Power
  Station*, the facades of *Way to the Power Station*, the tube lid).
* The **type word** (8, 16, 20, 28, 32) selects the engine's draw path: 16 perspective-textured, 20 masked (a black texel is skipped:
  lattices, grates, fences; `_E3D_c_draw_texture_polygon_masked`), 28 glowing (added to the picture, `alpha_plus`, `grAlphaBlendFunction(ONE, ONE, ONE, ZERO)`).
  8 is plain textured (drawn like 16), 32 is `alpha_minus` (the frame buffer times the inverted picture, [`rendering.md`](rendering.md)). A polygon with colour 0 and no texture (six one-quad pieces of `LEVEL05A`, 74,000 x 174,400, black) is left out.

**Scenes** (`.3DW`): text. `[COORD_SYSTEM] X_RIGHT_Z_INFRONT_Y_DOWN`, a `[GRP]` list, then `[CLO] name / PROTOTYP name / ROTATION x y z / POSITION x y z /
TYP OBJECT / EDITORDETAIL n / ENDCLO`. 42 files, 1,125 instances, every rotation zero. **Positions are 16 times coarser than vertices**
(`Scene3DW.positionScale`): a vertex is drawn at `position x 16 + vertex`. A map's scene is found through its header
(`World_<worldSet>/Worlds/<level>.3DW`); `World_E00` and `World_F00` ship byte-identical copies of their four levels; `LEVEL03A`/`B` in
World_A00 use objects only world C has (resolve against the world that supplies most of the objects).

What a scene is differs by world: **worlds A-D**: the scene is the ground (floor, walls, roof; `Level01e` spans exactly -1,600...62,400 and
0...32,000). **Worlds E and F** (the `Level05*` scenes, 49 of 153 maps): the scene is a set of very large parts spread over ~100 times the
grid, the **distant backdrop** (towers, long structures 100,000-800,000 units out, e.g. `LEVEL05A` instances 000-054); **the ground of
those maps is the map's prop table**, below. The scene's `.3DW` is also read as the ray scene of the user view's wall test.

**Where the models come from.** A map's models are built from its **prop table alone**: the level loader `0x407c70` hands the first `n` records to `0x404d30`, the only caller of the routine that forms the `L<number>...` file names (`0x407540`). Nothing is built from a cell's record, so the four maps without props (`_C_180`, `_I_001`, and the campaign maps `_C_XXX` and `_C_YYY`) show their scene, units and items only. The world catalogues (`WorldDesc/<world set>.lcl`) fill the level editor's list boxes (`0x465140`).

**Props** (`prop` table, the scenery of every map; `Battlefield.propScenery`): 11,619 props over the 153 missions, ~76 a map; each has x and y a
multiple of 3,200, no tilt, only a yaw word and its own absolute `z`. Models: `L<number>E<world letter>00` below 100, `L<number>EX00` from 100
(`L011EE00` a 38,000-wide floor, `L022EE00` a 12-cell wall, `L070EE00` a 198,000-long beam, `L096EE00` the sky ring). In A-D worlds props sit on
the scene (pipes, walls, wall consoles, hatches, some crates); in E and F they **are** the
ground. Doors (models with moving parts) are drawn shut or open by the terrain of their cell (`propDoorMesh`); crates and ammunition boxes by
`overlay`. Props with z 0 on a multi-level hall (`_C_118`) stand on the floor found under their cell. **A prop's `z` is absolute** (0 in most maps, 6,400 in `_O_051`, 11,200 in `_C_165`, 4,799 on a floor of 4,800 in `_C_126`): over a shaft the scene's floor is the bottom of the shaft (`groundHeights` -360,000 in `_C_105`, `_C_107`, `_O_003`, `_O_009`, `_O_060`; -548,800 in `_C_106`, `_O_065`; about -50,000 to -136,000 in `_C_155`, `_C_163`-`_C_165`, `_O_051`, `_O_052`), so props are placed at their own `z`, and a prop's own top surface replaces a cell's floor where it lies more than 20,000 above it (`SceneRenderer.battlefield`; the docks `L002EB00` of `_C_105`). `INCUBATION_NOPROPS=1` draws the cell-block stand-in instead.

**Ground heights.** The executable stands everything on its cell's object, at the height in the cell's record (`+1`; a unit 160 above it, `0x47af25`; the walk `0x40ea30`), and the move map compares the same numbers. The project's floor
under every cell a unit can be on or stands on (some stand on walls) is therefore that height (`PlaySession.cellFloors`, live: `Elevator`, `SetHeight` and doors change it): 0, 6,400, 9,600, 12,800 and higher on the multi-level maps, whose upper decks are separate models over
the scene. A wall or a hole without a unit, and the few cells whose word is no height (above 64,000: `_C_128`, `_C_172`, `_C_174`), keep the floor found in the picture: `Battlefield.groundHeights` takes, under each cell centre, the highest upward-facing
surface of at least two cells' area below `Battlefield.floorCeiling` (9,600), so girder tops and roofs do not count; props with an absolute z count as floor over a shaft, and so do the tops of the footbridges a script lets collapse
(`FootBridge`, drawn apart from the scenery). Platforms are their own floor (`updateFloors`); the cells one covers at the start keep the picture's floor, so the shaft is under them once it has left. `battle:<m>:floor=x,y,w,h` prints the floors.

**Schematic blocks.** Where a map has no scene to stand on (and with `INCUBATION_SCHEMATIC=1`) the project draws a block per cell by terrain class (Wall +2,400, Hole -1,600, Deep -6,400, Debris +480, Enormous +4,000); the original has no such view.

Debug switches for `--battlefield`: `INCUBATION_MARK=1`, `INCUBATION_VIEW=yaw,pitch,zoom,cellX,cellY`,
`INCUBATION_SCENEINFO=1|all`, `INCUBATION_FORCE_SCENE=1`, `INCUBATION_SCENE_SCALE=<n>`, `INCUBATION_SCHEMATIC=1`,
`INCUBATION_NOBACKDROP=1`, `INCUBATION_MESHINFO=1`.

## `VISN` textures (`texture.lib`, `VISNDecoder`, `TextureLibrary`)

Each world's `Textures/texture.lib` is a back-to-back archive of `VISN` pictures listed by `texture.dir`; 306 distinct pictures, all 256 x 256, quality 93,
mode 2. The codec is JPEG-like with a private bit layout, read from `Eng3d.dll` (`_E3D_decode_picture`) and **emulated: every pixel of all 306 pictures
equals the DLL's output** (`tools/reverse/compare_visn.py`).

    "VISN"; u16 width, height at 4, 6; quality at 8; mode at 9 (2 = 4:4:4 in 8 x 8 blocks); bit stream from 10: little-endian 16-bit words, MSB first;
    two Huffman table definitions, then per 8 x 8 block in raster order: Cb, Cr, Y

* Table definition: 12-bit symbol count, code lengths as deltas mod 16 written with a fixed 17-symbol canonical code (lengths 2,2,3,4,8,8,9,9,8,8,8,8,8,5,4,3,4);
  symbol 16 = run of zero lengths (5-bit count). Codes are canonical. Table 1 codes chroma AC symbols, table 2 luma's; both have 129 symbols.
* Block: 6-bit AC count n, 12-bit DC (value - 2048, undequantised), n AC symbols in zigzag order. Symbols 0..116 mean `symbol - 58` directly (zero too), 117..128
  are followed by `symbol - 116` raw bits holding a signed value.
* Dequantisation `(value x q[rank]) >> 14`, `q = clamp((base x scale + 50) / 100, 1, 255) x aan`, `scale = 5000 / quality` below 50 else `(100 - quality) x 2`.
* Inverse DCT: IJG `jidctfst` integer AAN (362, 473, 277, -669 over 256), columns then rows ending `>> 3`; samples biased by 128.
* Colour: `R = Y + round(1.402 (Cr-128))`, `G = Y + round(-0.34414 (Cb-128)) + round(-0.71414 (Cr-128))`, `B = Y + round(1.772 (Cb-128))`, clamped, packed to RGB565
  as `v x max / 255`; rounding is the x87 default (nearest even). `_E3D_decode_picture_halve_size` (mipmaps) is not needed.

`incubation --snapshot WorldSet/World_A00/Textures sheet.png` renders a world's pictures.

## Characters (`.cho`, `.cha`)

See [`characters.md`](characters.md).
