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
| txt | 123 | DATA/TXT | mostly inverted text like `.lcl` (briefings, campaign text); a few plain readmes |
| dir | 42 | */Textures/, */Objects/ | text directories (`3DI [DIRECTORY]` ... `ENDDIR`). Textures: `name type index offset size timestamp`. Objects: `name 0 index flag radius` |
| din | 42 | */Textures/, */Objects/ | binary directories. **Object** `prototyp.din` decoded (see below); `texture.din` not examined |
| 3dw | 42 | WorldSet/*/Worlds/ | **decoded** — text scenes, see below |
| cho | 237 | CHData/Objects, Video/ | character model descriptions: a tagged object graph (`V100ModelDesc`, `V100PartDesc`, a skeleton with float rotations) that names the mesh parts (`PC_010`) living in `prototyp.bin`. Inspected, not parsed |
| cha | 245 | CHData/Animations, Video/ | binary animations (`KeyFramedAnimationDesc`) |
| lib | 79 | Libs/ | **decoded** — sprite libraries, see below |
| img | 42 | Video/*/IMG | binary, `TRIG.IMG` looks like a trig lookup table |
| bin | 21 | WorldSet/*/Objects, Video/*/Objects | `prototyp.bin`: **decoded** 3D object meshes, see below |
| lev | 155 | Missions/ | **decoded** (grid and units) — mission maps, see below. 153 in `Missions/`, 2 editor backups |
| lcl | 176 | Missions/, DATA/, WorldDesc/ | **decoded** — inverted text, see below. `DATA/Info.lcl` holds the game's data tables |
| gcl | 2 | DATA/ | plain text `[LCL]` settings (the same syntax, not inverted) |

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
    +1  u32  object word; byte 1 is an object number (see below)
    +5  u16  cell number (== its index; used as a consistency check)
    +7  u16  occupant: index of the unit standing here, 0xFFFF for none
    +9  u8   x (== index % width)      +10 u8 y (== index / width)
    +11 u8   action points: the per-field value the mission scripts read and write; 1 = deployment cell
    +13 u8   terrain class, 0...4
    other bytes: constant 0, 0xFF or 0xCD padding

**Unit** (91 bytes), decoded against the unit definitions in `DATA/Info.lcl`:

    +0..20  name (NUL-terminated); an instance name: "Chainsaw Steele" uses the Scout type
    +21 movement points   +22 hit points   +25 fire points (3 for every human: "fighting strength")
    +26..+31 skill levels: condition, light weapon, heavy weapon, technical, medical, leadership
    +33..+52 equipment flags, 0/1, one per equipment id 0...19 (flag for id e at +33+e)
    +54 front armour      +55 rear armour  (determined by the armour item carried, see below)
    +61 ammunition (255 = unlimited)       +63 weapon id (an id of the weapon table)
    +66 x  +67 y          (+81/+82 repeat the position)
    +68 the unit's own index in the list (2434 of 2434)
    +69 owner: 0...3 human players 1...4, 252 destroyable scenery, 254 invalid, 255 computer
    +76 unit type id (an id of the SetUnitInfo table; the name matches the type for 98%)

**Inventory** (worked out from the manual's unit/upgrade-menu chapter and the tables in `Info.lcl`):
* A unit has six skill levels, and every weapon and equipment item requires minimum levels. The
  record's six bytes at +26 have the same order as `SetEquipInfo`'s columns (CON, LW, HW, TS, MS, LS).
  `SetWeaponInfo` lists its requirement as LW, HW, TS, CON instead, so `GameRules` reorders it.
* Equipment: the flag offset formula is confirmed three independent ways. No flag is ever set for
  equipment id 2, the one id `Info.lcl` skips (offset +35). Units with the Ammo Pack (id 6, flag +39)
  have exactly double the ammunition (36 of 38), and the armour items give fixed armour values.
* Ammunition at +61 equals the weapon's ammunition for 642 of 672 units without an Ammo Pack.
* Armour values: no armour item 0/0 (190 of 202 human units), Light Armor 3/2 (26 of 26),
  Standard Armor 4/2 (169 of 170), Attack Armor 5/0 (18 of 18, "no back protection" in the manual),
  Heavy Armor 6/4 (11 of 11).
* Human skills cover the requirements of carried equipment for 91% of units and of the weapon for
  95%; the rest are scripted units that were handed better gear than their skills allow.

The stat bytes are per-unit copies of the type's stats: for aliens they equal the type's values
(Gore'Ther 100/0 armour, Cy'Coo 100/100), and a mission may tweak them (Pyr'Coo appears as 6/4
armour against the type's 5/3). Evidence: +69 equals the type's player for 100% of the 2,018 computer
and scenery units, +63 the type's default weapon for 98%, +21 the type's movement points for 85%.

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

**Deployment cells.** Cells whose action points are exactly 1 form the area where the player places the
squad before the mission. Ground truth: the game's deployment screen for the first mission, "Secure the
halls" (`_C_100`, 20 x 20), shows three red dots as an upper pair with a third below-left; `_C_100` has
exactly three such cells, (11,9), (11,10), (12,10), which form that shape only if the screen's bottom edge is
map row 0. Other campaign maps have 3 to 9 in one block (`_C_101` a column of 3, `_C_104` a plus of 5, `_C_117`
a 2 x 3 block), 19 maps have none. The same screen shows green markers where the aliens are (8 of the 13
Ray'Ther) and a yellow marker (an objective or the squad leader; not decoded). The screen also confirms the
terrain class numbers do not carry meaning by themselves: this map uses class 0 ("Undefined") for ordinary floor.

**Open questions**
* Byte 0 of the object word (0x80, 0x40, 0xD0, ... , maybe a rotation) and its upper two bytes. Byte 1
  is an object number: every cell the scripts address with `Barrier` holds 12, `OpenPlantTube` 6,
  `FixedStatue` 28, `CrushWall` 12 (and `Elevator` cells hold 3 among others; 3 is the Elevator in
  world D's `WorldDesc` catalogue). It matches `WorldDesc/*.lcl` numbers only partly (131 of 153 maps
  use numbers absent from their world's catalogue), so the full numbering is not understood.
* In the unit record: the zero hit-point byte (a fifth of records, mostly human units, e.g. +22 = 0
  while the type says 5), bytes +23/+24, +60 and +62, +64..+65 and +70..+90. The manual says a unit
  also has experience points, commendations (up to three), current and maximum hit points and weapon
  heat. These are probably runtime values and not stored in the data, and the mission scripts (which
  never set them) do not name any of these bytes. Byte +70 takes the values 0...7 like the last
  argument of `InsertUnit`, but neither facing the nearest human nor facing open ground fits it
  (20% against 12.5% chance; 41-47% against a 43% baseline), so it is not labelled as a facing. The
  game's deployment screens explain part of why: the player places the squad on the deployment cells and
  chooses each soldier's facing, so a human unit's facing is not mission data. Whether aliens' facing is
  stored is still unknown.
  Byte +24 on human units follows (256 - 10 x total skill) mod 256 for 63% of them (e.g. -70, -90),
  but not reliably, so it is left undecoded.
* The byte at 0x222/0x223 (a small count; not the unit count) and the 0x20A...0x21E block (four 1500s).
* The ~200 KB after the units: fixed-capacity tables with unused slots. The last 2,500 x 70 bytes of every file are a
  per-cell table (`LevelMap.objectHeights`): the first `width * height` records are the cells in row order (a 40 x 40
  capacity; in 15 files the last 900 records are used for something else), and each repeats the cell's x and y at +68/+69
  (the check that finds it), holds its world x and y at +16 and +20 (3,200 a cell) and, at +24 (s32), a height of what
  stands in the cell: 3,280 for a tube wall, 4,080 with its post, 19,840 for the hall's solid corner blocks (object numbers
  77 and 78 of `_C_101`), 0 for open floor; cells the game flags specially hold negative or huge values. It matches the
  object's real height for walls, ramps and posts. **It is the cell's object word** (`+1`, u32) again: the executable's line-of-sight
  test (`0x46c720`) reads `[cell + 1]` as the cell's height and compares it with the ray, and `SetHeight(x, y, h)` writes `h * 160`
  there; the 'object number' (byte 1 of the word) is simply the word divided by 256, which is why the word and the number rise
  together everywhere. It is the engine's obstacle height; it is not always the object's drawn height (A's "Dead" bodies read 7,489). The rest of the block (units capacity of zero bytes, 0xCD fill) is not examined.
* Terrain height and geometry are not in `.lev`; they belong to the `.3DW` scene.

Terrain classes (from `Info.lcl` `SetCtrlMapInfo`): 0 Undefined, 1 Free Place, 2 Wall, 3 Hole, 4 Deep
Hole, 5 Debris, 6 Poison, 7 Enormous Obstacle, 8 Ladder, 9 Teleporter Entry, 10 Teleporter Exit. Only
0...4 occur; plotted, the big blocks in the campaign maps are Deep Holes and the thin outlines Walls.

## Decoded: `.lcl` scripts and `DATA/Info.lcl`

`.lcl` (and most `.txt`) files are plain text with **every byte inverted** (`~byte`); decoding is a
bitwise NOT. Detection: a file whose first bytes are mostly >= 0x80 is inverted. The first
decoded bytes are `\x01[LCL]`. (An earlier note here said the format was "not a plain XOR key"; it is
a NOT, not a XOR with a single byte.) Implemented in `LCLScript`.

Syntax: a line starting with `*` is a comment, a statement is `Name ( arg, arg, ... );` with integer
or "quoted" arguments and a comment allowed after the `;`. Multi-line statements are not handled yet
(none occur in `Info.lcl`).

`DATA/Info.lcl` is the game's own data-definition script, with documentation in its comments:

| Statement | Count | Content |
|-----------|-------|---------|
| `SetCtrlMapInfo` | 11 | terrain classes: index, type, delay, cover %, name |
| `SetUnitInfo` | 36 | unit types: id, name, model, player, MP, HP, FP, front/rear armour, default weapon, special, species, experience, size, height, key |
| `SetWeaponInfo` / `SetWeaponInfo2` | 41 / 42 | weapons: id, name, range min/max, accuracy, damage, defence modifier, skill requirement (LW, HW, TS, CON), action points, type, tech level, ammunition, heat, cost, special, parameter / their sounds |
| `SetEquipInfo` | 19 | equipment: id, name, cost, skill requirement (CON, LW, HW, TS, MS, LS), tech level, key, icon |
| `SetVolumeCtrl` | 103 | per-sound volumes |

Implemented in `GameRules`. The header comment of `SetUnitInfo` documents the specials (2 = refreshes
all hit points, 14 = no movement, 12 = explodes and hits neighbours, ...), species (0 human, 1 alien,
2 unorganic, 3 mech) and players. The manual agrees with it (Ee'Ther regenerates; Gore'Ther armoured
in front and weak behind).

The mission `.lcl` scripts (events, objectives) and `DATA/TXT` briefings use the same encoding but
have not been read yet.

## Manuals

`~/Downloads/manuals/` holds three PDFs: the main *Battle Isle 4 / Incubation* manual (39 pages, the
rules and screens), and two that are byte-identical to the installed `Manual.pdf` (the weapons and
opponents handbook) and `WM_Manual.pdf`. The main manual's unit and upgrade chapters describe what a
unit has (six skills, skill and experience points, commendations, hit points, ammunition, heat,
equipment) and were used to find the inventory in the unit record. The handbook prints each weapon's
cost, range, accuracy, damage, action points and ammunition, which pins the `SetWeaponInfo` columns
(`OriginalRulesTests.weaponsAndEquipmentMatchTheHandbooks`). Text was extracted with PDFKit.

## Decoded: mission scripts (`Missions/<id>.lcl`)

153 scripts (one per map, 1.8 to 15 KB), same inverted-text encoding as `Info.lcl`. Implemented in
`MissionScript`; `incubation --script Missions/_C_117.lev` prints one as an outline.

**Structure.** The engine runs one handler per event, selected by the environment variable `_A_Calltype`:
1 next player, 2 move unit, 3 attack, 4 use, 5 next turn, 6 init map, 100+ dialogue. The leading rules
of each file are that dispatcher (`>EnvVarCmpNum(_A_Calltype,5); Goto(NextTurn); <`); the sections that
follow (`:NextTurn;`, `:Use;`, `:InitMap;`, `:Dialog_0;`, `:Attack;`, `:MoveUnit:`, `:NextPlayer;`)
are the handlers, each ending in `[END]`. Inside a handler:

    >Condition(args);   starts a rule         &Condition(args);  adds an AND-ed condition
    |Condition(args);   adds an OR-ed one      Action(args);      runs when the rule's conditions hold
    <                   ends the rule          an Action outside a rule always runs

Statements may share a line; `*` starts a comment, and so does `#` at the start of a line (used to
disable a statement, e.g. `#SetVarNum (_E,0);` right after `SetVarNum (_E,5);`). Event arguments arrive
in `_B`, `_C`, ... (`:NextTurn` gets the turn in `_B`; `:Use` gets x, y, action points; `:MoveUnit` gets
x, y, z, action points and unit id). Variables are `_A`..`_O` (a suffix after the letter is just a
label: `_A_Calltype`, `_A_p0`). How AND/OR combine is assumed left to right; not verified.

**Vocabulary** (all 153 scripts parse completely): 12 conditions and 54 actions.

* Conditions: `EnvVarCmpNum` 1652, `VarCmpNum` 727, `EnvVarGreaterNum`, `VarLowerNum`, `UnitOnField`,
  `VarGreaterNum`, `NoUnitOnField`, `EnvVarLowerNum`, `HeroKilled` (always `(0)`), `GroupOnField`,
  `VarCmpVar`, `CheckCurrentTurn`.
* Game flow: `EnterNameOfNextMap("_C_118")` (74 scripts; 73 agree with the follow-up name stored in
  the `.lev` header, `_C_161` branches to `_C_163` instead of `_C_162`; the `_M_`/`_O_` maps have a
  header link but no script entry), `CDTrackProgram("6.5.3")` (CD track numbers 2...13; they exist as
  `music/Track02.ogg`...; whether the `Arack*.ogg` set belongs to the add-on missions is a guess),
  `SetGameControl(player, 0|1)` (reset to 0 at the start of `:NextPlayer;`, set to 1 by the win
  rules: 0...3 human players, 4 computer, and an unexplained 11; the script comments call these the
  win conditions), `SetTurnControl(turns)`.
* Units: `InsertUnit(player, unitType, name, ?, 0, x, y, ?)` (419 uses, 6 more with 7 arguments; player
  255 except one `Dr.Reich`; every type id exists in `Info.lcl` and every position lies inside the
  map), `InsertUnitWithGroup`, `GetUnits(var, player)`, `GetUnitsInGroup`, `GetUnitsInArea`,
  `SetAmmoForUnit`. The last argument is 0...7 (a facing?) and the fourth 0/1/2; unexplained.
* Fields: `SetActPt(x,y,v)` / `GetActPt(var,x,y)`, `SetHeight`, `GetHeight`, `SetCtrlMapType`,
  `GetCtrlMapType` (a cell's terrain class), `UnitOnField`.
* World mechanics, all positional: `OpenTube`, `OpenPlantTube`, `OpenDoor`, `OpenFrontDoor`, `Elevator`,
  `Platform`, `Barrier`, `FootBridge`, `FootBridge2`, `Bridge`, `CrushWall`, `FireCircle`,
  `FixedStatue`, `Statue2`, `GroundUnit`, `RoofUnit`, `GrowingLand`, `ParaBombs`, `Spores`, `FallingSpores`,
  `SetGroundFire`, `CreateBGB`.
* Camera and dialogue: `MoveCamera`, `CreateCameraPath`, `RotatingCamera`, `MoveWorld`,
  `LinkChrWithGroup`, `NewCommands`.

**What cross-checks the reading** (all pinned by tests): every `InsertUnit` type id is a real unit type
and its position is inside the map; every `Goto` names a section of the same script; every named next
mission exists.

**Findings about the map file, from the scripts.**
* The cell byte at +11 is the field's *action points*: the scripts' `GetActPt`/`SetActPt` target cells
  where it is non-zero 86% of the time (188 of 218), against 2.8% of all cells. It is what `:Use;`
  handlers zero to mark something used (`SetActPt (14,26,0)` after lowering a drawbridge), and what
  win rules test (`GetActPt (_K,9,3)` ... `VarCmpNum (_K,0)`). `LevelMap.Cell.marker` was renamed
  `actionPoints`.
* The object word's byte 1 is an object number (see the open questions above).

## Decoded: 3D objects (`prototyp.{din,bin}`) and scenes (`.3DW`)

Each world (`WorldSet/World_A00` ... `I00`) has a library of about 2,100 objects (19,449 in all): terrain
chunks (`LEVEL04C.000`...), scenery and equipment (`L010ED00.3DI`, "Wall - 4 m high"), effects, and the
parts of the character models (`P0_003_OBERKOERPER`, a torso). Implemented in `ObjectLibrary`.

**Directory** (`prototyp.din`): records of `u32 name length`, the name, a NUL, `u32 offset` into
`prototyp.bin`; an object ends where the next begins. The names equal the text `prototyp.dir`'s, whose last
column is the object's bounding radius (not a size; summing it gives 13 MB for a 1.3 MB file).

**Object** (packed little-endian; the vertex count is always the `u16` at 0x52):

    0x00  s32 radius, s32 xmin xmax ymin ymax zmin zmax
    0x1c  a table of (u16 type, s32 offset) chunk links; ends `ff ff <vertex count>`
    0x54  vertices, count * (s32 x, y, z)
    then  u16 k, k * (s16 x,y,z unit normal, 2.14 fixed point), u16 polygon count
    then  polygons, each 18 + 6n bytes: u16 type, s16 plane id, s32 plane distance, u16 record length,
          u16 colour, u16 n, n * u16 vertex index, n * (u16 u, u16 v), s32 trailer
    last  38 bytes (a BSP tree)

* The record length equals `18 + 6n` for every polygon, so records chain and can be found by scanning:
  accept a record only when that holds and every index is a valid vertex. On the 17,234 objects that
  follow the simple layout (89%) the scan finds exactly the polygons the layout gives. The rest
  (terrain chunks and larger objects) interleave BSP node records with polygon lists; the scan still
  finds their polygons, and 646 of 646 vertices of the 17 chunks of `LEVEL04C` are used by them, so the
  geometry is complete. The BSP nodes, the chunk table and the 38-byte tail are not interpreted (a GPU
  renderer does not need them).
* Objects with moving parts (doors `L100EA00`, `L100EX00`, `L108EX00`, `L111EX00`, hatches, the drawbridge, ammo boxes)
  have a longer chunk table, so the vertex count is not at 0x52: the table ends in `FF FF` and the count, and the
  vertices follow. Further vertex blocks follow one after another, each behind `u16 k, k * 6 bytes of planes,
  u16 count`, and the polygons number the vertices across all blocks (the door: 12 + 8 + 8 vertices, 16 polygons; the
  jambs first, then the leaves). The leaves are stored in a swung pose, partly outside the object's bounding box, so
  these blocks are accepted up to two box sizes outside it. The stored pose is the *open* door: a block that hangs
  below the object's bottom and ends well under its top is a leaf retracted into the floor, and raised until its top meets
  the box's top (by 3,200 for `L100EA00`, 3,680 for `L100EX00`) it fills the box exactly, which is the closed door
  (`Prototype.closedVertices`). The static field draws doors closed; the play view draws them itself, shut while their
  cell is still blocked terrain and open once a script has cleared it. (The player sees double doors that swing open; the data
  only gives these two poses.)
* A little under 1% of objects (fire, panels, some equipment) are billboards with another layout and are rejected.
* The vertex count and vertices are checked against the bounding box (99.3% of objects pass, standard layout).
* **Object axes: x right, y forward, z up** (a Z-up convention). Scene *positions* are x right, y down, z
  forward (`X_RIGHT_Z_INFRONT_Y_DOWN`), so an instance's vertex `(x, y, z)` is drawn at
  `(x + px, up = z - py, forward = y + pz)`. Established from `Level01e`: its floor and roof tiles are thin
  along vertex z (not y), a wall piece's y range starts exactly at -1,601 (the map edge) and its z range
  starts at -1 (the floor), and with this reading the whole scene's bounds are *exactly* -1,600 ... 62,400 in
  both horizontal directions, height 0 ... 32,000 (pinned by a test). Read the old way (y down, z forward)
  the scene was a jumble of slabs, which is why earlier fits of scenes to the map found nothing. One metre
  is about 800 units (a "4 m wall" is 3,202 long, a "2 m wall" 1,501), so a map cell of 4 m is **3,200
  units** (the wall objects measure whole numbers of half-cells).
* The **trailer** is the polygon's **texture index**: the 0-based position of its picture in the world's
  `Textures/texture.dir` (A00: 61 pictures, trailers up to 59; D00: 37 pictures, up to 36; all 100,000+
  polygons of the nine worlds stay in range, which is pinned by a test). The `(u, v)` pairs are 15-bit
  fixed point: 32768 = the whole 256-pixel width or height (observed maximum 32,766), so `u / 32768`
  is the texture coordinate; the pairs never exceed one picture, so there is no tiling by wrapping.
* The **colour** word is RGB565: 0 or a tint. Level geometry is mostly 0x7BEF (mid grey, 0.49), others are
  dark browns and greens (0x41C0, 0x1E0, ...). Polygons with colour 0 (the majority, "type 16, colour 0")
  show the picture as it is. The renderer multiplies the picture by `2 * colour`, which leaves mid grey
  neutral. *This tint rule is a guess:* it gives plausible results (a skyline on the sky box, teal wall
  panels with lights, machinery on crates, green leaves) but the engine's real shading was not examined.
  The type word (8, 16, 20, 28, 32) is still unexplained and does not separate textured from flat polygons.
* A barrel (`A_BARAL1`, 16 vertices, 9 polygons) renders as an octagonal prism, as it should.

**Scenes** (`.3DW`): *(quirks: World_A00's `LEVEL03A`/`LEVEL03B` use objects only world C's library has, so the viewer resolves a scene against the world supplying most of its objects; World_E00 and World_F00 ship byte-identical copies of their four levels.)* `3DW`, `[COORD_SYSTEM] X_RIGHT_Z_INFRONT_Y_DOWN`, a `[GRP]` listing, then
`[CLO] name / PROTOTYP name / ROTATION x y z / POSITION x y z / TYP OBJECT / EDITORDETAIL n / ENDCLO`.
42 files, 1,125 instances, every rotation zero. All prototypes exist in some world's library; two
scenes (`LEVEL03A`, `LEVEL03B`) are stray copies in a world that lacks their objects, so scenes are
found through the map header (`World_<worldSet>/Worlds/<level>.3DW`), which validates for every map.

**Scene positions are 16 times coarser than vertex coordinates** (`Scene3DW.positionScale`). On the x axis, with
`position * 16 + vertex` 77% of all vertices of `LEVEL04C` fall on one 800-unit lattice; with any other
factor about a third do. (An early version of the renderer, and a first attempt to fit scenes to the map,
added raw positions to vertices and so placed every chunk at 1/16 of its offset.) The scripts' world
coordinates (`CreateCameraPath`, `CreateBGB`) are in position units, with about 200 per cell.

**Not every scene is a ground.** The scenes of World_E00 and World_F00 (the `Level05*` maps: `_C_102`-`_C_104`,
`_C_108`-`_C_114`, `_C_119` and more, 49 of 153) are sets of large parts ("Floor 1", "Hanging wall", "Facade",
"Gargoyle"; a floor is 12 cells wide) spread over roughly a hundred times the grid's area, and placed on the grid they
show as props floating in space. They are probably the game's in-engine cutscene sets, not battlefields.
`Battlefield.sceneCovers` therefore accepts a scene as the ground only if it covers the grid and is no more than nine grids wide
(the widest real ground, `_C_158`, is six, with a stray triangle far out; the narrowest of the E and F sets is thirteen); otherwise `--battlefield` and the play view draw the schematic coloured cell blocks (the label
says `ground scene` or `ground cells`). **The real ground of those missions is the map's prop table** (found by drawing the props of a world E map: 12-cell floors, walls, a long beam and distant buildings fall exactly on the grid; see "Props" below). The scenes are backdrops and are not used as the ground.

**Worlds E and F: the catalogue does not describe what stands on the cells (the props do).** *Older reading, kept for the numbers: what follows about plain blocks and raised platforms is the stand-in used where a map has no prop table; with props the ground is flat (every prop's z is 0).* The catalogues of E00 and F00 are lists
of editor parts (`PART_A` ...; 24 m floors, facades) and only 9 "Equipment" entries, so a cell holding entry 12
("Floor 7", 24 m wide) is not that floor: placed, such pieces were the cyan "too large" markers that made up half of
these maps. The cells of 12 form one-cell-wide lines with terrain class 2, which is how 2 m walls look elsewhere, so
the cell objects of E and F are probably only the collision data and the visible scenery is baked into the level scene.
`Battlefield.usesHeightCodes` (20 or more `PART` entries in the catalogue) therefore draws such a cell as a plain block, as
high as the per-cell height table says, and no catalogue piece. (The word is the cell's height for the engine's sight test, so 12 -> 3,200 and 37 -> 9,600 in E are real obstacle heights.) What the cells carry in E and F: over the 49 maps, class 2 (wall) cells hold mostly 12 (2 m), and walkable cells (classes 0 and 1) hold,
in thousands, 18, 37 and 74 (heights of about 3 m, 6 m and 12 m), which reads as the elevation of platforms the player walks
on at several levels, so those cells are drawn raised too (and units, figures and plates stand on them). The ground blocks of such cells are textured from the world's own
parts: walkable tops with the picture of its first "Floor" part (each floor part is a 3 x 3 patch of 12,800-unit tiles
using quarter regions of one picture; here a cell takes 4,032 of its 16,128 texture units), wall tops and all block sides
with the picture of the first "Wall" part. That the game builds the ground of these levels from such floor and wall
parts is a guess, but it fits: E00 has only four level scenes (`LEVEL05A`-`D`) for its 22 maps, so a scene cannot be a
mission's ground.

**The scene is the map's ground.** A map's `levelName` and world select the scene, and the scene covers the
grid exactly: **cell (cx, cy) is centred at (3,200 cx, 3,200 cy)** in scene space, so the grid spans
-1,600 ... 62,400 for 20 cells (floor tiles, boundary walls and roof of `Level01e` span just that). This replaces
an earlier half-cell offset. Row 0 is at small z (the bottom of a top-down view). The roof is 32,000 up and the
walls 32,000 high: `--battlefield` leaves out polygons whose centre is above 9,600 units so the inside is
visible, and `INCUBATION_SCHEMATIC=1` brings back the old coloured per-cell blocks.

**Open questions (3D)**
* **Rotation.** Every scene instance seen has `ROTATION 0 0 0`; the rotation of cell objects (byte 0 of the
  object word) is unconfirmed.
* **Ground heights.** The scene's floor is flat at height 0 and pits, stairs and raised areas are separate
  geometry. The battlefield still stands scenery at heights taken from the terrain class
  (`Battlefield.topHeight`), which only roughly agrees with the scene.
* **What a cell's object number selects.** Read as a 0-based position in the world's catalogue
  (`WorldDesc/<world set>.lcl`, plain text, in file order) when the number is within the list, and
  otherwise as an L-number (`L<number>E<world>.3DI`, with the shared `EX` set for 100 and up). Pinned by the
  game's screens for the first mission, where the pipes it draws, each closed by an octagonal cap at both ends,
  stand on cells numbered 15, 12, 12, 15 = "Tube wall ending", "Tube wall - 4 m" x 2, "Tube wall ending"; the
  same map's other numbers read sensibly too (5 a column, 20 a crate tower, 22 a tube exit, 25 and 29 "Dead"
  bodies). World D's catalogue is numbered contiguously from L001, so its positions and L-numbers differ by
  one, which is why the L-number reading looked right there. About 25% of all cells use numbers beyond their
  world's list (up to 182; 1,573 class-0 cells in world A alone hold 182), and the rule does not explain
  those. Objects wider than 4 cells (the Elevator) are drawn as markers. Open: the rotation (byte 0 of the
  object word), and where the oversize numbers point.
* **Textures** are decoded (VISN section below) and applied: material = texture index, `(u, v)` / 32768.
  Open: the exact meaning of the colour tint and of the type word, transparency (colour-keyed sprites such
  as foliage and effect textures render opaque), and whether the engine mip-maps or filters the way the
  viewer does.
* **Characters** are decoded (section below).

## The schematic 3D battlefield

`Battlefield.mesh` builds a 3D picture from a map alone: one block per cell (3,200 units, height by terrain
class: Wall +2,400, Hole -1,600, Deep Hole -6,400, Debris +480, Enormous obstacle +4,000), the scenery named by
cell object numbers (real meshes where `L<n>E<world>.3DI` exists, markers otherwise), scenery units with their
models (barrels, crates), other units as pillars (white human, red computer) and the deployment cells as red
plates. Object numbers follow the rule in the 3D open questions (catalogue position, else L-number). Row 0 is at z = 0, the bottom edge of a top-down view, as on the game's screens. The ground is the level's real, textured scene (see above); scenery and units use the terrain class for their height, no rotation of objects (byte 0 of the object word is unconfirmed),

**Wall pieces.** Objects on blocked cells (terrain class other than floor) are asymmetric pieces: the straight
"Tube wall - 4 m" (`L040EA00`, catalogue entry 12) reaches 1.5 cells to one side of its origin and 0.5 to the
other, the "Tube wall ending" (`L043EA00`, entry 15) 1.25 and 0.5, and every cell of a wall holds one. Anchored at
their origins and turned to run along the wall they cover exactly the blocked cells (a four-cell wall:
ending, wall, wall, ending spans 10.5 to 14.5 cells). The cell stores no turn (byte 0 of the object word is the
same for walls in both directions), so `Battlefield.placeScenery` tries the four quarter turns and picks the one
that lies best over cells of the cell's own class. Before this, objects were centred on their cell and never
turned, so wall ends overhung into open cells and the ending's decorated end faced inward on one side; walls that
run north-south were drawn as stacks of east-west bars. `INCUBATION_MARK=1` (terrain frames) and
`INCUBATION_ROW=<y>` (object bounds of a row) help check this in `--battlefield`; `INCUBATION_VIEW` takes
`yaw,pitch,zoom,cellX,cellY`. Further switches for `--battlefield`: `INCUBATION_SKIP=<number>` leaves one object number out
(to find what a stray piece is), `INCUBATION_STANDINS=1` prints every object number drawn as a stand-in or not drawn, with
the reason, `INCUBATION_SCENEINFO=1` prints how far the scene reaches beyond the grid, `INCUBATION_FORCE_SCENE=1` uses the
scene as ground even where `sceneCovers` refuses it, and `INCUBATION_SCENE_SCALE=<n>` changes the scene position scale (16).
and the real scene is not used. On the first mission its pipes, deployment plates and the squad's surroundings
line up with the game's own screen. `incubation --battlefield Missions/_C_117.lev out.png` renders it; the viewer
has it as the last Tab section. In `_C_117` it shows the plateau, the central pit, the stairways and structures
around it and both squads; `_C_104` shows the base on its island in the void with its causeway.

**Objects stand on the scene's floor.** With a scene as the ground, `Battlefield.groundHeights` takes the height of the
highest upward-facing surface of at least two cells' area under each cell centre (so the tops of girders do not count; the fallen
girders of `_C_101` would lift its aliens 6 m); objects, units and the play view's plates and figures stand on it.
(Before, an object on a wall cell stood on the schematic block of its terrain class, 2,400 up, which floated every wall of
`_C_101` above the floor and put the posts of `_C_118`, a hall with floors at several heights, in the air.)

**Big objects cover many cells with their number.** A ramp (`L027ED00`, 5 x 3 cells), a crate tower (3 x 3) or a hangar
(15 x 12) has its number on every cell under it, so placing one copy per cell smears it (and made the 755 "Short ramp"
cells of the D-world maps look like markers). An object wider than a cell and a half both ways is an area object:
`Battlefield.placeArea` places it once per cluster, choosing from its four turns and the whole-cell origins that put its footprint
over the cell at hand the one covering the most still-unclaimed cells with that number (empty and differently numbered
cells count against it), and claims those cells. Long thin pieces (walls, rails) keep the per-cell placement described next.

**Wall posts and open tube ends.** The straight wall pieces are hexagonal tubes with no end caps at all, and the
"ending" has a cap on one end only. The game's own screens (the deployment view and play view of `_C_100`) show every
wall ending in a big upright octagonal post with a rope band: the catalogue's "Tube wall crossing" (`L042EA00`, entry
14, exactly one cell wide), standing on each cell that holds a "Tube wall ending" (entry 15); the ending's tube
runs from it into the wall. `Battlefield.mesh` places the post there. Where an ending's cap would face into its
wall it is turned half a turn about its footprint's middle (which keeps the footprint), and a straight piece's end
that faces open ground, with no ending (the long wall of `_C_100` has only straight pieces), is closed with a copy
of the ending's cap polygon.
`_C_101` shows the data does not mark every end with an ending: some walls end in a plain straight piece in the
open (its row 8). The game's play view shows those closed flat, by the tube's own cap, not with a post (a first
version put a post there; a screenshot of `_C_101` corrected it), so only the ending cells get a post. A wall piece is
also turned by the cells of its own wall only (other blocked cells, such as the marker symbols beside `_C_101`'s
short wall, no longer pull it sideways).

## Cross-checks from the game's own screens

Screenshots of the first mission ("Secure the halls", `_C_100`) taken from gameplay video gave ground truth that
the files alone could not. (The images are not in the repository.)
* **Orientation and scale.** The deployment screen draws the map with row 0 at the bottom and column 0 at the
  left; the three red deployment dots are the three cells with action points 1. On the gameplay camera one cell
  is about 81 pixels, and the pipes above and below the dots start in the same columns as the cells that hold
  tube-wall objects (see the object number note above).
* **Weapon table.** Bratt's panel (Advanced Combat Gun, action points 1, damage 3, ammunition 8/8, fighting
  strength 3, action points 3) agrees with `SetWeaponInfo` (id 1: action points 1, damage 3, ammunition 8), with
  the fire points byte (+25 is 3 for every human unit) and with the movement points of the Sgt. Bratt type (3).
* **Hit points are runtime values.** Bratt shows 6/6 hit points where his type says 5 and the record's hit-point
  byte is often 0: current and maximum hit points grow with skill and are computed when the game runs.
* **Facing is the player's choice** for human units: the three soldiers placed in the screenshots face
  different, arbitrary directions, and the player can turn them in play.

## Decoded: `VISN` textures (`texture.lib`)

Each world's `Textures/texture.lib` is a back-to-back archive of `VISN` pictures, listed by `texture.dir`
(`name type index offset size timestamp`, offsets chained). The nine worlds list 384 pictures, 133 of them
distinct (many are shared, e.g. `al040000`); with the cutscene libraries under `Video/` the game has 306
distinct pictures, **all 256 x 256, quality 93, mode 2**. Implemented in `VISNDecoder` and `TextureLibrary`.

The codec is JPEG-like with a private bit layout. It was worked out by disassembling `Eng3d.dll` (the
exported `_E3D_decode_picture`, hand-written assembly), and the decoder is verified against the DLL itself,
run in an emulator: every pixel of all 306 pictures is identical (`tools/reverse/compare_visn.py`).

    bytes 0..3  "VISN"; 4, 6 u16 width, height; 8 quality; 9 mode (2 = 4:4:4 in 8 x 8 blocks)
    10..        bit stream: little-endian 16-bit words, most significant bit first
                two Huffman table definitions, then for each 8 x 8 block in raster order: Cb, Cr, Y

* Table definition: 12-bit symbol count, then code lengths as deltas mod 16 written with a fixed 17-symbol
  canonical Huffman code (lengths 2,2,3,4,8,8,9,9,8,8,8,8,8,5,4,3,4); symbol 16 = a run of zero lengths with
  a 5-bit count. Codes are canonical (consecutive by length, then symbol). The first table codes the
  chroma blocks' AC symbols and the second the luma's; both have 129 symbols in the game.
* Block: 6-bit AC count n, 12-bit DC (value - 2048, stored undequantised), then n AC symbols in zigzag
  order. Symbols 0..116 mean the value `symbol - 58` directly (zero too: no run lengths), 117..128 are
  followed by `symbol - 116` raw bits holding a signed value.
* Dequantisation: `(value * q[rank]) >> 14` with `q = clamp((base * scale + 50) / 100, 1, 255) * aan` where
  `scale = 5000 / quality` below 50 and `(100 - quality) * 2` above, `base` the standard JPEG luma/chroma
  tables, `aan` the AAN scale factors x 2^14.
* Inverse DCT: the integer AAN transform of IJG's `jidctfst` (constants 362, 473, 277, -669 over 256), a column
  pass then a row pass ending in `>> 3`. Samples are biased by 128 (luma 0...255, chroma centred on 128).
* Colour: `R = Y + round(1.402 (Cr-128))`, `G = Y + round(-0.34414 (Cb-128)) + round(-0.71414 (Cr-128))`,
  `B = Y + round(1.772 (Cb-128))`, each clamped to 0...255 and packed to RGB565 as `v * max / 255`. The
  rounding is the x87 default (to nearest even).
* The DLL also has `_E3D_decode_picture_halve_size` (half-resolution output, 4 x 4 blocks) for mipmaps; not
  needed here.

The pictures are the game's art: alien and human skins, weapon sheets, explosion sprites, wall panels,
skylines, foliage and sky. `incubation --snapshot WorldSet/World_A00/Textures sheet.png` renders a whole
world's textures; `.../Textures/<name>` renders one.

## Game rules implemented so far (`GameState`)

A first playable slice, headless and tested; the viewer's last Tab section ("play") draws it.

* **The squad is not in the map.** `_C_100` holds only its 13 aliens; the deployment cells (action points 1)
  are where the player places the squad, which comes from the campaign roster (not in the data). The slice
  uses the first human unit types (`Human Soldier (n)`: 3 movement points, 5 hit points), one per cell.
* **Movement (manual, section 7.3):** a unit's action points per turn are its movement points; a step
  forward or sideways costs 1, a diagonal 2. Terrain classes carry a delay (`Info.lcl`: 0 open, 1 debris, 255
  impassable): delays below 255 are *added* to the cost of entering (an assumption for debris). Class 0
  ("Undefined") is ordinary floor, 336 of `_C_100`'s 400 cells; class 2 (Wall) marks the cells blocked by
  scenery.
* **Assumptions not in the manual:** no diagonal step past an impassable orthogonal neighbour; turning on the
  spot is free; units block each other's cells; facing after a move is the direction of the last step unless
  chosen.
* **Not implemented yet:** nothing of this old list (mines and the shield follow the executable, the Mine Thrower's own mines and the spider the manual).

## Combat (`Combat.swift`), worked out from `Incubation.exe`

The manuals print accuracy as 3% to 100% but give no formula, so it was read from the executable (a 32-bit
MSVC-style PE, no symbols, but error messages carry function names such as `aGetHitProbability`,
`aAttackUnit`; its in-memory unit record is the same 91 bytes as the map file's). The weapon table lives at
`0x51b2ee`, 67 bytes per weapon (min range, max range, hit, damage, defense modifier, ..., type at +9, ...),
the unit type table at `0x51c027`, 126 bytes per type. Addresses below are virtual addresses.

* **Hit chance** (`0x46a270`): distance `d` = the Euclidean distance between the cells, truncated, minus 1 for
  each *large* unit; out of range (`d` below min or above max range) means no shot. With accuracy `X` = the
  weapon's hit figure, capped at 100 and **doubled by a Target System** (equipment 5, flag at record +0x26; it is
  doubled only below 100): `chance = 100 - ((101 - X) / rangeMax) * d` (integer division) minus the cover along
  the line, never below 0. So the printed "accuracy" is the fall-off over the weapon's range: the Sniper Rifle
  (20, range 30) hits 98% at one cell and 40% at 30; the High Energy Laser (90) and flame thrower (100) never
  miss. Weapons with a different ground height pay extra distance (see below, modelled).
* **Cover / line of sight** (`0x46c460` and its ray `0x46c720`, **ported and checked against the executable**: `LineOfSight.swift`; `tools/reverse/ray_emulator.py` runs `0x46c460` on random scenes and 3,000 of them agree). It is a 3D ray between two cells, in steps along the longer axis, with the
  slope in the other and a climb of `(z2 - z1) / flat` per step (a climb beyond 4,000 either way is blocked at once; `flat` the truncated distance). Each step looks at the cell `(trunc(x + o), trunc(y + o))`: **the offset `o` (0.4 and 0.6 for two rays, 0.5 for one) moves the sampled cell sideways; it is
  not a height fraction**. A cell whose height (the object word) is above the ray makes the cover **255**; a unit standing on the cell itself whose top (`0x47ad70`: height byte x 160, on the cell's height) reaches the ray makes it **254** (unless it is 255); the result is the smaller value of the rays, so **0, 254 or 255 and nothing between**.
  The shooting routine `0x46a270` aims from and at `height byte x 80 + 800` on each cell's height (`0x47ad30`), both ends raised by 3,200 for the weapons 8, 13, 42 and 46 (`0x47b600`), with the two rays (0.4, 0.6) from the shooter to the target, but **an alien shoots with the single ray (0.5), cast from the target back to the shooter**; the single-player game never casts the other two. A chance below the cover (always, for 254 and 255) gives chance 0: the shot cannot be made, a unit in the way blocks it. The terrain classes' cover column (40 for an enormous obstacle) is **never read** by the executable: the old cover subtraction was wrong and is gone.
  The squad's sight (`0x4794b0`) uses the same call with both ends at the top of their unit (`height byte x 160` on the cell's height) and the two rays; 255 hides, 254 does not. Two cells next to each other (distance 1) more than 2,400 apart in height count as `|difference| x 0x1b4e81b5 >> 40` plus one cells apart (`0x46a33f`). A map without a height table (the test fields) falls back to the terrain classes' wall test.
* **Damage to the defender** (`0x46c960`): raw damage 254 forces 2 hit points; otherwise a roll in
  `[(d + 1) / 2, d]` (the top widens by 0, 1 or 2 with the difficulty, `0x46c9b6`: modelled, `GameState.difficulty`); a defender with
  **fire points** (record +25, "fighting strength") 0 or 1 takes extra rolls of `0...d+1` (two or one);
  **armour** then takes a roll in `[a / 2, a]` off the damage, using the *rear* armour when the attacker's
  facing is the defender's or one step either way, else the front armour (the original's tables at `0x46a930` and
  `0x46a9a0` make the three-direction arc; the facing is the byte at record +0x46 = 70, so that unlabeled byte
  *is* the facing). Armour 100 is immunity to anything the data contains. Concrete blocks (type 35) take no
  damage, units with special 10 only from weapon types 2 and 3 (explosive, energy), specials 12 and 13 die
  at once. A unit whose hit points reach 0 from a hit dies (hit points are set to 255 as the dead marker).
* **Not copied:** the 3/4 damage reduction under some difficulty/handicap setting (`0x43b700`, `0x43b1f0`), the
  attack kinds with damage 70%/50%/100 (`0x50`...`0x55`: splash, ground fire), and the dice for a hit: the game's
  roll is not known, a shot here hits when `random(1...100) <= chance`.
* **Soldiers' armour is 0 here:** their type says 255 ("none"); armour comes from equipment (not in the slice).

* **Exploding barrels** (`ExecuteBomb` 0x4702c0): a destroyed special 12 unit marks the eight cells around it, and every unit on
  a marked cell takes the damage function `0x46c960` with raw damage 30 (so 15...30 before armour; a barrel or case there goes
  off or breaks in turn). Implemented as `GameState.detonate`.

* **Sight and markers (`Visibility.swift`), from the executable:** see "Read in the executable" below. There is no sight range; a
  soldier sees a unit when the executable's ray (see "Cover / line of sight") from the top of his body to the top of its body
  clears every cell's height (the cell's object word); a Scan Module detects within 5 cells, a Long Range Scan within 7 (and sees outright within 5) when the line is blocked.
  A unit that is detected is drawn as a green ring and spike, one that is hidden not at all. The 8 markers of the first
  mission's deployment screen are the aliens within 7 cells of the deployment cells (`OriginalVisibilityTests`).
  Combat's own cover and blocked-line test still use the terrain classes.

## Mission scripts run (`GameScript.swift`) and the computer's turn (`ComputerTurn.swift`)

Every shipped mission script (160 of them) runs through three turns in a test with no unknown command.

* **Run now that were skipped:** `Platform(x, y, d, n)` (`0x412a00`: the 3 x 3 block of cells around (x, y) slides n cells, d = 0
  north (-y), 1 west, 2 south, 3 east; each cell hands its terrain class to the cell it lands on and becomes a deep hole; units on
  it are carried) and `SetHeight(x, y, h)` / `GetHeight` (`0x4428b0`: the cell's object word becomes h * 160).
* **Not run when this was written (counts over all scripts; see "Script commands read later" at the end):** `GroundUnit` 98, `Elevator(x, y, state, id)` 58,
  `RoofUnit` 49, `FootBridge2` 31, `FootBridge` 7: they move scenery and change what can be crossed, so missions that need a
  barrier or footbridge to be moved probably cannot be finished here (not tried).
* **Registers.** Variables are fifteen registers `A`...`O` and the environment another fifteen; only the letter
  after the first underscore counts (`_E_com` and `_E_computer` are the same register, the rest is a comment).
  Conditions combine left to right with their `&`/`|` connectors (the natural reading, unverified).
* **Events** (`_A_Calltype`, the dispatcher before the first label jumps to a section by `Goto`): 1 next
  player (B = turn, C = player), 2 move unit (B, C = new cell, E = action points left, F = unit), 3 attack (B, C =
  cell), 4 use (B, C = cell, D = its action points), 5 next turn (B = turn), 6 init map. The slice raises init at
  load, next turn at the start of every turn (including the first), next player after each side's moves, move
  and attack after those actions, use when a unit uses something.
* **Outcome.** `SetGameControl(0, 1)` means player 0 has won, `(4, 1)` the computer has; each "next player"
  handler first clears both, counts units with `GetUnits(var, player)` (255 = computer) and sets them again
  (`VarCmpNum(_A, 0) or HeroKilled(0)` -> lost; no computer units, or a unit on a goal cell -> won). Other
  indexes (11, ...) are mission flags. `HeroKilled` is Sergeant Bratt (type 23), the squad leader whose death
  fails the mission (the manual says so), so the default squad is Bratt and soldiers.
* **Groups.** Unit record byte **+78 is the AI group** that `GetUnitsInGroup` and `GroupOnField` test; 57 of the 61
  group numbers the scripts mention occur in their maps' records. Byte +70 holds small direction codes for
  aliens (0 for humans), the start facing in the engine's own numbering (a permutation of the compass whose
  ring order is 4, 2, 7, 1, 5, 0, 6, 3, from the neighbour tables at `0x46a930`/`0x46a9a0`); not mapped, so aliens
  start facing north. Some missions place the human squad in the map itself (`_C_104`).
* **Cells.** A cell's action points hold mission state (`GetActPt`/`SetActPt`; cell (0, 0) is the usual
  counter) and, on blocked cells, the cost of using them (31, 70, ...). `OpenTube`, `OpenDoor`, `OpenFrontDoor`,
  `OpenPlantTube` and `CrushWall` make a blocked cell enterable (class 1), `SetCtrlMapType` sets a class, and
  `InsertUnit` puts a unit on or beside a cell (the last argument is the facing; `InsertUnitWithGroup`'s is the
  group). Skipped as animation or presentation: cameras, music, fire, statues, platforms, elevators, bridges,
  heights.
* **Use** (`U`): the unit uses the blocked cell in front of it if its action points are 2...99 (a switch or
  hatch), for one action point; the script's use handler does the rest. *A guess for the hand icon's rule.*
* **The computer's turn is a stand-in, not the original AI** (that is in the engine and the units' orders, not
  decoded): each alien within 12 cells of a human wakes (`alertDistance`), shoots the human it hits best, else
  walks to the reachable cell nearest the nearest human and shoots if it got in range. Each alien shoots at
  most once a turn (an assumption; claws cost one action point and a unit has six). With an idle squad the first
  mission is lost in three turns.

## Equipment and actions (`Equipment.swift`), from `Incubation.exe`

* **Equipment flags** are the record bytes +33+id, as before; the executable confirms it (Target System +0x26,
  Light/Standard/Attack/Heavy Armor +0x2b...+0x2e, Servo System +0x2f).
* **Armour** (`0x475490` front, `0x4754f0` rear), used when the unit type's own armour is 255 ("none"): Heavy
  6 / 4, Standard 4 / 2, Attack 5 / 0, Light 3 / 2 (front / rear), none 0 / 0; the strongest worn counts.
* **Action points per turn** (`0x475160`): the type's movement points, +1 with a Servo System, -1 in Heavy
  Armor (the handbook's "costs one action point"), but a unit whose *fighting strength* (record +25, 3 at the
  start) has sunk to 1 gets 2 and at 0 only 1. Dead or stunned units get 0. (The function also adds **one point to every unit of a side within three cells of a unit carrying its Banner**, the carrier included: `0x46fad0` called at `0x4751f1`, then `inc bl`; `GameState.movementAllowance(of:)`, applied at the start of each turn and of the mission. It adds one when record byte +0x57 is 1 too, probably a stimulant; not modelled.)
* **Bayonets:** weapons with special 1 (assault rifle, Advanced Combat Gun) become the weapon named by their
  parameter at distance 1: accuracy 100, damage 3, no ammunition used.
* **Difficulty:** the damage roll's top is `raw + difficulty` (0, 1, 2; `0x460450`); the executable starts at 0, the toggle in the options goes 0, 2, 1, 0.
* **Fighting strength** drops by one with each damaging hit (`0x46c027` calls `0x47b150(unit, 1)`; the push of 2 when the area entry's kind byte is 0x5c is never reached: no weapon's area list holds a kind above 0x55, see the area results below) and with it the action points as above. It **comes back** at the start of the unit's turn (`0x478230`): +1 after a rest, then +1 a turn if it is above 0, or +2 with a Banner of its side within three cells (a unit at 0 recovers only that way), up to the maximum `0x475120`: 255 for a type whose own value is 255, otherwise **`max(3, experience total / 12)`** (read: `imul 0x2aaaaaab` is /6, then `sar 1`; a total of 48 gives 4, the cap of 144 gives 12; `GameState.maxFirePoints`, a soldier at full strength starts a mission at the new maximum). `GameState.recoverFightingStrength`. *Experience has a second byte, `+0x18`, that `0x47b090` fills with the same gain a kill gives, only while `+0x17 + gain` stays under 144 (and sets it to 0x90 when its own sum passes 144); the unit panel (`0x4757d6`) reads both; what it is for was not found. The 0x5c in `0x46c017` is `byte [ebx]` of the attack's record (`[esp + 0x28]` of the damage routine), not a cell: the shipped weapon table has ids up to 47, so it was not reached; not modelled.*
* **Actions (manual 7.4), parameters from the manual and handbook, not the data:**
  * *Defense mode* (`D`): two action points, only for projectile weapons (type 1: the handbook lists defense mode
    exactly for these); during the computer's turn the unit fires at any alien that is in range and within 45
    degrees of its facing, as long as it has points and rounds, before the alien acts.
  * *Rest* (`R`): only for a unit that has not acted; spends all points, +1 point next turn (read: state 7 gives record byte +0x57 = 1 at the next turn start, `0x4782fb`, and `0x475160` adds the point, but only at fighting strength 2 and up).
  * *Stimulants* (`P`): light +1 action point, heavy +2 and fighting strength back to 3 (handbook); used up.
  * *First aid* (`H`): one action point; the small medic kit heals one hit point, the large all of them, of the
    unit or of the one it faces; uses are unlimited (a guess).
* **Default squad** (the real one comes from the campaign roster and purchases): Bratt with the Standard Assault
  Rifle, Standard Armor and a Small Medic Kit; Human Soldier (1) with the Advanced Combat Gun and Light Armor;
  Human Soldier (2) with the Light Combat Gun and a Light Stimulant.

## Decoded: characters (`.cho` models, `.cha` animations)

`CHData/Objects/*.cho` (115 models) and `CHData/Animations/*.cha` (113), plus the cutscenes' `Model_*.cho` and
`Animation_*.cha` under `Video/` (237 and 245 files in all). They come from the **Charisma** engine linked into
`Incubation.exe` (RTTI names `SkeletonDesc`, `KeyFramedAnimationDesc`, ...), exported from 3ds Max Character
Studio bipeds, hence the `Bip01 ...` bone names (in German: Wirbelsäule, Becken, Bein, Fuß). Everything is
little-endian; a string is a `u32` length and Latin-1 bytes. Implemented in `Character.swift`; every file in the
game parses (a test pins 237 models, 245 animations and 7,246 tracks). Viewable with
`incubation --character P0_001 P0_M0_001 6 out.png`.

**Model (`.cho`)**

    u32 1, "V100ModelDesc", u32 0, u32 part count
    per part: "V100PartDesc", u16 0, mesh name (empty for a bone), u16 0, "V100Part", part name, u32 1, u16 0
    u16 1, "SkeletonDesc", u16 1, u32 node count, "SkeletonNode"
    per node: u16 0, name, parent name ("ROOT" for the first), 16 floats = a 4x4 matrix, row by row
    u16 0, "V100Model", model name

* A part's mesh is an object in the **world's** `prototyp.bin` (`P0_000_UNTERKOERPER`; every standard model's
  parts exist in all nine worlds), so the skin textures come from that world's texture list. The skeleton node
  with the part's name positions it. Banner poles are parts named `Wimpel`.
* The node matrices have the **translation in the last column** and are applied as `parent * local`. Units are
  1/16 vertex unit: a walk cycle moves the root 202 units, one 3,200-unit cell (a test pins it); a soldier is about
  3,070 vertex units tall, nearly a cell, the same factor 16 as scene positions.
* Skeleton space is the biped's: z up, the figure faces -y. Engine object space (x right, y forward, z up) is
  reached by turning half a turn about z, (x, y, z) -> (-x, -y, z); then the right arm lands on +x for a figure
  facing +y ("north").

**Animation (`.cha`)**

    u32 1, "KeyFramedAnimationDesc", u16 version (1; three older files use 0)
    v1: u32 event count, events (f32 frame, name), u16 0     v0: u16 event count, events
    u32 track count, per track:
      "<Linear|Bezier><Vector|Rotation|Float>MovementDesc", u16 version (0: one more u16), u32 key count,
      key class name, keys, trailer of 2, 4 or 6 bytes, u32 100, bone name, property, 6 bytes,
      "...Movement", "<bone>.<property>", u32 3, u16 0
    a copy of the skeleton, "KeyFramedAnimation", the model's name

* **Keys** are `u16, f32 frame, values`: 3 floats (position), 4 (rotation, a quaternion x y z w), 9 (Bezier
  position: value and two tangents) or 3 (Bezier float, used for `Visibility`). Properties are `Position`,
  `Rotation matrix` and `Visibility`.
* **Position keys are offsets** from the node's bind translation (a standing idle starts at 0, a walk's root
  drifts 202 units); **a rotation key's matrix is the transpose** of the standard quaternion matrix, which is the
  convention of the stored node matrices. **Frame 0 reproduces the bind pose** of the model to 1e-3 (a test),
  which pins both rules.
* Events: `BREAK` marks the frame a blow or shot lands. Durations: walks 20 frames (one cell), idles 90.
* Names: `P0`...`P3` are the four human players' colours (the same set of 16 models in each: the model number is
  the weapon the figure holds, `P0_001` for weapon 1...), `PC` the computer's aliens (the number is the unit
  type's key letter, A = 0: Ray'Ther `PC_000`, the armoured Cy'Coo `PC_005` a flat dome, the War'Coo `PC_010` a
  dome with a cannon), `PR` and `PS` special units, `P4` and `P5` named characters. Animation files are
  `<family>_<category>_<model number>`: `S0`/`S1`/`S2` standing, `M0`/`M2` moving, `F0`/`F1` fighting, `J0` jumping.
  The engine's own table that links unit types to models (`SetCharismaInfo`, `aCreateCHModelDescriptor`) is in the
  executable and not decoded; the unit-type mapping above is inferred from the models' shapes.

**Characters in the viewer and the game.** The viewer's last section animates a model through any animation of its
family (20 frames a second is a guess; a walk cycle is one cell). In play mode a unit with a model is drawn as its
character, standing and turned to its facing (in the battle it loops its stand animation, see "Idle animation"); the default squad's
weapons choose their models, aliens use `PC_<key letter>`.

**Files that are not characters or do not fit.** Of the 114 `.cho` files only 102 are characters: `PC_S0_002`,
`PC_S0_006`, `PC_S0_007`, `PC_S0_010`, `PC_F0_005`, `PC_F0_010` and `PC_M0_008` name meshes (`PC_S0_002_ZYLINDER01`...)
that no world library contains, `PC_ArmL_011` and `PC_ArmR_011` are detached limbs, `Model` is a template and the
`_OLD` files are leftovers; the viewer lists only models with exactly one underscore. The standing animations
`P0_S0_004` and `P0_S0_007` (and the blow `P0_F1_002`) drive `Dummy01`...`Dummy03` bones that the models lack and
set the body parts' rotations directly; applied to `P0_004`/`P0_007` they twist torso and legs apart. Those two
models have no `M0` or `F0` of their own either, so they stand, walk and fight with the `000` animations
(`CharacterAnimation.fits`; the viewer marks such animations "other skeleton"). Bones a model lacks otherwise
(`P0_013` has fewer arm bones, the pennant is `Banner` in animations and `Wimpel` in models) are harmless.
`INCUBATION_ONLY=<part,...>` and `INCUBATION_PARTS=1` make `--character` draw only some parts and print every
part's bounds.

**Playback.** `GameState` changes at once; `FigureStage` plays the change back. The state records `happenings`
(a walk's path, a shot with its outcome) and the stage shows them one after the other:

* a *walk* moves the figure cell by cell with the move animation (`M0`) looping. The root bone carries the whole
  stride (one cell per cycle, 20 frames for soldiers, 31 for aliens), so the animation is played *in place*
  (the root's horizontal travel dropped, its bobbing kept) and the stage supplies the movement at one cycle a
  cell, which also makes diagonal steps take longer;
* a *shot* turns the shooter to the target (eight directions, as the rules do), plays its fight animation (`F0`;
  `F1` when it is a blow and the model has one) and lets the hit land on the `BREAK` event (halfway if a file has
  none);
* a *kill* tips the target over backwards (there is no death animation in the data) and removes it.

Input during a playback ends it and the figures jump to where the state has them. The frame rate (30 a second in
play) and the turn and fall speeds are guesses; the files carry no timing.

## Read in the executable (`tools/reverse/exe.py`)

`Incubation.exe` (MSVC, no symbols) names its functions in the strings of its failed-assertion calls: `push name; push line; push file;
call 0x453e00` after a call that returned 0. `exe.py callee <name>` finds the call before each such assertion, so the address of
`aBuildVisibleMapForUnit` (0x4794b0), `aAISystemControl` (0x409940), `aExecuteBomb` (0x4702c0), `aExecuteUse` (0x46dc60),
`aPlayPlatformSequence` (0x412a00) and about 400 more is known; `exe.py dis`, `str` and `xs` read the rest. Unit records are 0x5b
bytes, 200 of them (+0x16 hit points, +0x15 action points, +0x45 owner, +0x42/+0x43 position, +0x47 order, +0x4e group, +0x4f
visible state 0 visible / 1 detected / 3 hidden); cells are 0x17 bytes (+1 height word, +5 own index, +9/+10 x and y, +0xb action
points, +0xd terrain class).

* **Sight and detection** (`BuildVisibleMap` 0x4798c0, `BuildVisibleMapForUnit` 0x4794b0, `CheckLineOfSightEx` 0x46c460): own units and
  the types 0x3d-0x3f are visible; every other unit is set hidden, then each soldier is run: a clear 3D line (rays aimed at 0.4 and
  0.6 of the target's height, no distance limit; a cell whose height word is above the ray gives cover 255) makes it visible;
  with the line blocked a Scan Module (equipment 0) detects within 5 cells, a Long Range Scan (1) within 7 and sees outright within
  5 (distance `0x44ae10`: Euclidean, truncated). A computer unit with order 8, 5 or 6 that becomes visible wakes its group
  (`0x47a810` copies +0x49/+0x4a over +0x47/+0x48 of every unit with that group number).
* **AI orders** (`0x409940`, a jump table on +0x47 with 11 entries): the editor lists them as Disturb, Clever (small units),
  Visibility (Wait), Defend, Range (Wait), Turn (Wait), Attack (Group), Move (Group), Attack (ActPt), Move (ActPt), Berserk. The data
  has 0 (hunt) on 477 aliens, 8 (waiting) on 274, then 7, 9, 6, 10, 5. Only the waiting and waking is implemented.
* **Cell codes** (the editor's list in the executable, also the action-points byte): 1-4 placement fields of players 0-3; 10-18 supply
  boxes (10 random of 11-13, 11 nothing, 12 full ammunition, 13 +50 equipment points, 14 light and heavy weapon skill +1, 15 condition
  +1, 16 technical +1, 17 +20 points, 18 +10); 30 standard door open, 31 closed, 32 jammed open, 33 jammed closed; 34/35 button a/b;
  36 lever up, 37 lever down (using one toggles them and runs the script's Use handler); 38-42 equipment (absorber, crowbar, cooler,
  explosion pack); 70 entry point (the alien tubes of `OpenTube`), 71 destroyed; 80-89 victory points (multiplayer). In `_C_101`: boxes
  at (7,15), entry points at (13,9) and (11,15), doors (31) at (6,10), (7,11), (12,12).
* **Audit of my earlier guesses against it:** a sight range of 14 (wrong: none), markers within 8.5 cells (wrong: scanners, 5 and 7; the
  8-of-13 count holds for 7), barrel blast of 3-6 (wrong: 30), alien alert distance 12 (still a stand-in; the real rule is the waiting
  orders), the object word as the number only (it is the height), eye height 0.9 of the unit's (unknown), aim at 0.6 only (it is
  0.4 and 0.6), `Platform`'s direction numbers (confirmed from the code). Not checked: how a cell number becomes an object (the
  executable parses the world's `OBJ` lines, so the catalogue order is probably right), turns of objects, the AI's hunting rules.

## Cut-scenes (`Video/<name>/`, `Sequence.swift`, `SequencePlayer.swift`)

The twelve folders (`Seq_1`, `Seq_3`-`Seq_5`, `Dialog_02`, `_03`, `_07`, `_09`, `_14`, `_15`, `_16`, `Extro`) are all the same kind of thing:
a *shot* is a `Model_<n>.cho` (a whole stage: every actor, prop and set piece is a part, plus the nodes `Cam1`, sometimes
`camera_target`, and `dumb`) with an `Animation_<n>.cha` that moves the nodes and carries "Focus N" events. The folder's own
`Objects/Prototyp.*` and `Textures/Texture.*` (the same formats as a world's; the folder may be spelt `OBJECTS` / `TEXTURES`)
hold the meshes and pictures of every shot. The characters inside are the game's own `P0_...` skeleton models, so a shot is
posed exactly as a battle figure is.

* **Camera.** The eye is `Cam1` (translation, 16 vertex units to a skeleton unit, through the same skeleton-to-renderer mapping as the
  figures) and it looks along that node's local y axis. Checked on `Seq_1` shot 2, where the `camera_target` node lies on that axis
  (the elevation of the camera-to-target line, 0.2, equals the axis' and the distance is ~7500 skeleton units). The picture is
  kept upright; no roll is applied, which is a simplification (the node's other axes are not consistent between shots).
* **Lens.** "Focus 24 / 28 / 35 / 43 / 50" is read as a focal length on a 36 x 24 mm gate: vertical field of view 2·atan(12/N). The pictures
  look right with it; it is not confirmed in the executable.
* **Timing.** Durations are animation frames (60-480 per shot); 25 frames a second is a guess from the lengths. The space shot of
  `Seq_1` starts out black (its first frames are a fade or the camera inside the ship).
* **Which files make a shot.** The executable opens `Model_<seq>_%d.cho` / `Animation_<seq>_%d.cha` (unpadded numbers). Seq_4 and Seq_5
  count from 0 and skip numbers (Seq_5 uses 0, 1, 2, 3, 7, 9, 10); `Dialog_09` is one model through 18 animations (`Model_D09` +
  `Animation_D09_%d`); `Dialog_16` has stray zero-padded models the executable never names; `Animaton_3_6` and `Animmation_3_18` are
  misspelt duplicates. `loadCutScene` encodes these rules.
* **What starts which sequence** is the campaign map (see "The campaign map" below): the dialogue places of the map play `Dialog_02` (place 10, the first step), `Dialog_03` (11, step 3),
  `Dialog_07` (15, step 9), `Dialog_14` (22, step 19) and `Dialog_15` (23, step 20); places 12-14 also name `Dialog_07` and 16-21 the closing sequence but no step opens them. `Seq_1` is the
  intro (id 0) and `Extro` the end. `Seq_3`-`Seq_5`, `Dialog_09` and `Dialog_16` are not reached by any place in the executable's tables (they may belong to the unfinished
  places, or to the loaders at 0x465d4a that choose by id 7 and 15). The speech of the scenes is not in the data folder under `extro.wav`; `Waves/Speech/<1-9,A>/` are unit voices.

## The game's screens (`Sources/Incubation/Game/`)

The flow (`GameFlow`) is title → main menu → (new campaign: intro cut-scene `Seq_1`) → briefing → mission control → loading → battle → report → next briefing or, after the last mission, the `Extro` cut-scene. Everything on the screens comes from the
install, not from code:

| Screen | Background | Layout | Texts |
|---|---|---|---|
| Title | `Graphics/Title.bmp` | none | none ("Press any key" is mine) |
| Main menu | `GUI/plate_4.bmp` (the red soldier) | `DATA/GUI/Menu_a.lcl` `MainMenu` | `Txtmod_a` |
| Briefing | `GUI/plate_3.bmp` | `Menu_b.lcl` `Briefing`, pictures from `Briefing/<mission>` | `Txtmod_b`, the briefing file |
| Mission control | `GUI/plate_1.bmp` | `Menu_b.lcl` `MainMenu` | `Txtmod_b` (10, 12, 13, 18-25, 83-90) |
| Loading | `Graphics/MsgScr.bmp` | none | `Txtmod_h` 0 |
| Report | `GUI/plate_4.bmp` (lost: `plate_2`) | `Menu_c.lcl` `MainMenu` | `Txtmod_d` |
| Battle | `GUI/plate_5.bmp` | slots measured from the plate | `mi.LIB`, `ui.LIB`, `uicons.LIB` |

Button size is 27 + 31·(width - 2) + 18 pixels (`buttons.LIB`: left cap, `width - 2` middle tiles, right cap, from the executable's draw routine 0x43a030). Text uses the `GUI` font libraries by the
script's font id, sprite index = character code - 0x20.

Build squad (`UpGrade`, `plate_6.bmp`, `UpgradeScreen.swift`) is in: the six slots of the middle column show the weapons (`uweapons.LIB`, sprite =
weapon id, ids 0-16) or the equipment (`uequip.LIB`, sprite = the `SetEquipInfo` icon column), the right panel turns the selected item
(`Libs/Items/item_w<id>.LIB` / `item_e<id>.LIB` are its rotation frames) with range, accuracy, damage and action points, and Buy Item / Undo
move equipment points. *Assumed, because the campaign state is not in the data:* a new campaign starts with 90 points (read off a real report) and the first
mission's default squad, a soldier carries at most 7 pieces of equipment (the most any human unit in the maps has), skill requirements are paid for with skill points as the executable does (see the second pass below; the tech level limit is applied in instant action), "Decorate unit" is
left out, and points found in a won mission are added to the pool. Not done: `Recruit`, `ItemList`, `Map` and `SlideShow`
windows, saving and loading, the network and instant-action entries. The battle screen's buttons are the executable's (see below), but their effects are only partly implemented. 

### The battle screen's buttons, from the executable

The side columns (`InitMapInterface` 0x450a80): slots **31** pixels apart from y = 66 (the hit test `0x451240` divides `y - 66` by 31, `0x8421085`, over y = 66..345; an earlier note said 33, which put the lower icons out of their holes: the plate's nine holes start at y = 67 and are 31 apart), left column x = 11..49, right column x = 594..632, nine
rows; the draw loop (`0x451d50`) puts each slot's picture at its top-left corner (x, 66 + 31 * row) and, for a slot that answers -1 (the eighth of each column always, others by game state), draws `mi.LIB` sprite 31, the blank button. Slot to command 0x451490, command to `mi.LIB` sprite (normal; the next is lit) 0x451a70, tooltips `Txtmod_h` 24-39 (0x451570's
neighbour). Left column, top to bottom: remind position (sprite 6), recall position (8), save game (2), load game (4), briefing (14),
undo last turn (33), undo mission (35), -, give up (16). Right column: overview map (20), free view (24), user view (26), unit view (28),
jump to the next unit (10), jump to a visible enemy (22), magnifying glass (18), -, next player (12). Hot keys: 1 overview, 2 unit view, 3 free
view, 4 user view, B briefing, G magnifier, T visible enemy. There are no camera tilt / rotate / zoom buttons; the cursor tooltips 20-23
("set viewing direction / camera position / camera height / centre camera on unit") name the mouse's camera modes, whose gestures are
not read (the game uses wheel = zoom and right-drag = turn). Some commands are only enabled in some states (the 0x43b2xx flags: campaign vs. mission,
network, turn).

The unit panel's action icons (`ui.LIB`, 0x472120): two rows of three placed on the plate's recessed molds (measured on `plate_5.bmp`: 24 x 32 pixels, centres x = 417, 447, 478 and y = 397 and 443; the executable's own coordinates were not found); row one is defense mode (sprite 2, tooltip 40, 2 AP),
heal (4, 43, 1 AP), change weapon mode (6, 42, 0 AP: cycles the unit's `+0x3f` through the weapons it carries); row two is stimulants
(8, 41), rest (10, 44, all AP), use (12, 45). Facing is not an action: units turn by moving and aiming. Implemented: all but the weapon change
(units have one weapon here), save/load, briefing and the undo commands.

### Menus and windows, second pass (checked against the executable)

**Read in the executable.**
* *Plates.* The start-up code (0x44bcc1-0x44c330) shows `BlueByte.bmp`, `title.bmp` (the game-intro window of `Menu_a`, with its "Start Game" text at 290, 420), `credits.bmp`
  (the credits window), then loads `GUI/plate_4.bmp` and selects `Menu_a` window 7, the main menu: the diagonal buttons stand on the red soldier, `title.bmp` is only the
  splash. `plate_1` backs window 12 (`ArenaMode`, the instant-action players) and the first window (0); `plate_2` the report; `plate_3` the briefing; `plate_6` `UpGrade`
  (window 2); `plate_7` the cut-scene window (`Menu_b` 8). The report (`Menu_c`) was drawn on `plate_4` by mistake before.
* *Buttons* (`aPrintGadget` 0x43a030): left cap (sprite 0), `width - 2` tiles (sprite 2), right cap (sprite 1), pressed 3/5/4; 27 + 31 tiles + 18 pixels. The script's
  x and y are added to the window origin (`GUI_SetWindow`, 0, 0), so they are screen coordinates. Input fields and list rows are 32 pixels per unit of width (the layouts add up that way).
  `GUI_SetIcon (id, n, x, y)` draws sprite `n` of `Libs/buttons.LIB` (30/32 up/down triangles, 44 the info icon, 48/50 small ones, 52 a red cross, 54 the `$` of the recruit window).
  The "Library" argument of the other gadgets is a font handle (0x50b26c, `font_0..3`); the style numbers of fields (6) and rows (12, 18, 24) are sprites of `buttons.LIB` (see "Fields and list rows" at the end).
* *The campaign.* The "start campaign" function (0x450950) loads `_C_100`, sets two flags (0x509ee8 = 1, 0x509ee9 = campaign 1) and creates the unit pool
  (`CreateUnitPoolForCampaign` 0x478710, argument 1). The same function has a second branch for `_C_140` (campaign 2, argument 2 = **no pool**), chosen by a flag the
  start-up sets from a file test (0x509a40). The `Campaign` window of `Menu_a` (buttons 10 and 11) dispatches to the same two maps (0x44e6f9); its texts are commented out in
  `Txtmod_a` here (300-304 are the credits' now), so the window is offered from the commented strings.
* *The squad.* The pool has 30 slots of the 91-byte unit record; a new campaign fills three: Bratt (type 23, light weapon 1, leadership 2), West (medical 2) and Maxon
  (heavy weapon 1), named by `Txtmod_h` 60-62. The type byte of West and Maxon is not set (0, `Human Soldier (1)`).
* *Cut-scenes.* A flag (0x510d48) chooses the window: full screen in campaign 1, a framed window on `plate_7` (65, 57, 518 x 306) in campaign 2. The ids of the sequence
  player include 16 (0x10): the end, `ship.bmp` with `extro.wav` (0x457430-0x457529), which is the slide show here. `%s_%d.bmp` is the screenshot writer, not a slide show.
* *Buying* (`BuyWeapon` 0x475680, `BuyEquipment` 0x4755d0, skill checks 0x47a600 / 0x47a6e0): **skills are bought with the items.** A weapon or item whose skill requirements are above the soldier's
  raises his skills to them and takes 12 skill points (`+0x18` of his record) for every level raised (`lea eax,[eax+eax*2]; shl eax,2`). Buying an owned item again takes it away
  (a toggle). Equipment has exclusive groups: clearing words at +0x21 (ids 0-1, the scanners), +0x24 (3-4, the stimulants), +0x2b (10-13, the armours) and +0x30 (15-16, the medic kits)
  before the flag is set; buying the Jet Pack (7) also sets the flag of id 1, the Long Range Scan. The record's +0x17 (17 for Bratt, 12 for the others) and +0x18 (0, 0, 12) are the total and
  the available skill points, which is why the "Skill Points" of the level options and the labels "Skill points" / "Skill points left" of the upgrade window exist. How skill points are earned
  (the `experience` column of the unit types is the likely source) was not read, **now it is**: a kill gives the soldier `trunc(score + figure x factor)` up to 144 (`0x47b100` with `0x47afd0`), the figure being the killed type's experience column and the factor 4, 3 or 1 (difficulty 0, 1, 2) less `factor x score / 72` below a score of 72, 1 from 72 to 108, and 0.5 above (0 for a figure of 1); the score is record byte +0x17 ("Exp": 17 for Bratt, 12 for the others at the start); `GameState.experienceScore`. Whether the level message's byte +0x18 follows the score the same way was not read; the roster still takes the points a soldier gained as skill points.
* *Strings.* `Txtmod_b` 35-43 (the map window's legend) and `Txtmod_a` 300-304 are commented out in this install. Everything else the windows use is live.

**From the data, not the executable.** The map list of "Level Options" is the `_M_` (multiplayer, mostly empty maps) and `_O_` maps; names are `Mission.lcl` numbered by the
map's number. A human unit carries up to seven items (600 units: 0 to 7), so seven is the squad's limit. The `[Infos]` part of a briefing file (`{:B0}`) is the "Infos about the map".

**Assumed (not found in the executable).**
* the starting equipment points of an instant-action game (500; the campaign's 90 is read off a real report) , the defaults of skill points (0), technical level (9) and time limit (none); what mercenary mode,
  solitaire mode and cooperative mode do (stored and shown only); skill points are given to every soldier recruited in an instant-action game; the technical level is applied as the highest tech level of weapons and equipment;
* the unit pool's contents beyond the three: the recruit window's five kinds are `Human Soldier (1)-(4)` and three named characters (22, 25, 26), the five candidates are made
  from a fixed formula, and a recruit costs 40 + 25 per skill level (double for commanders); a hired soldier joins the squad if there is a grid position;
* the layout of the load/save window (`loadsave.LIB` was not read), the save format (JSON in `~/Library/Application Support/Incubation/Saves`, not the original's
  `Work/Saves/_n_.sav`), and that a save made during a battle keeps the battle (`GameState.Snapshot`: units, turn, cells, script variables; whether the original did is not known) and loading it goes straight back in, without the briefing and the deployment screen (the wiring in the app is not covered by a test: the saves are the user's own folder);
* "Undo last turn" and "Undo mission" restore the state at the start of the turn and of the mission (the original's rule was not read);
* which dialogue and sequence follows which mission (see "Cut-scenes"), the exact scroll speed of the credits, hot-seat and network players (only player 1 plays), play by mail.

### The campaign map, the report and the briefing (checked against screenshots of the real game)

**The campaign map is a level.** `Missions/_C_XXX.lev` (campaign 1, 40 x 40, world A00, scene `CITY.3DW`, the orange-sky city) and `_C_YYY.lev` (campaign 2, scene `MAP2.3DW`, the wilderness) are the
"Main Map": a cell whose action points are a place number (1-8 upgrade places, 10-23 dialogues, 50+ battles, 90+ and 210-216 for the second campaign) is that place, and its x/y
is where it stands in the 3D picture. The executable's `CreateLocationMap` (0x431420, a jump table at 0x431cb8 over steps 1-79) opens the places of each step by calling 0x431350 (it sets the
cell's state byte: 0 hidden, 3 open); `LocationHandling` (0x45c7d0, tables at 0x45cf8c and 0x45cf2c) says what a place does: places 1-8 and 210-216 open the upgrade window
(`PlayLocationAnimation_Upgrade`, the `upgrade_<n>` maps), 10-23 play a sequence (ids 2, 3, 7, 14, 15 of the sequence player, 1 the closing one), 51-129 start a mission (`SelectLocation`
0x45c6d0 reads the mission name from the table at 0x45c538: 51 is `_C_100`, 52 `_C_101`, 53 `_C_102`, 54 `_C_103`, 55 `_C_105`, 58 `_C_104`, 59-87 `_C_108`-`_C_136`, 90-129 `_C_140`-`_C_179`). The tables
are in `CampaignTable` / `CampaignSteps` and a test checks that every place of every step is a cell of the two maps. Step 1 opens the upgrade place 1, the dialogue 10 and the battle 51
(three circles, as in a real screenshot); a battle won moves the campaign one step on (pairs of steps list the same two alternative battles); step 34 (place 84, `_C_133`) ends the first campaign,
step 79 the second. The names are `Campaign.lcl`. The picture is the scene rendered with a camera that was fitted to the real screenshot (vertical field of view 0.6, 60000 units from (6.5, 23.8)
cells at height 6454, yaw 4.24, pitch 0.18, markers 2190 above the floor plus the cell's object height): the three markers land within 2 pixels of the screenshot's. The camera of the second map is a guess.
Markers (three more screenshots, with the hand pointer over each place): `map.LIB` 7 is the white ring of an open place; the place under the pointer (or the one clicked) shows its framed picture, ring and name: 8/9 battle (red frame, soldier), 14/15 **upgrade** (blue frame), 11/12 **dialogue** (green frame; the first version had these two the wrong way round). "Enter Location" only appears once a place has been clicked. The pointer is a hand over a place (here the system's). The fires of the map's script (`CreateBGB (n, 7_fire, x, y, z)`, centimetres, 16 world units each) project onto the screenshots' flames for two of the four; the other two stand behind buildings in this view. The flames are the engine's own effect (see below). The frame is `plate_3`, the buttons `MainMap` of `Menu_b.lcl`.

**The report** (screenshot): "This mission was successful." / "You were defeated!"; "Equipment Points 90(+0)", "Commendations 0(+0)"; two blocks, In Mission and In Campaign, each with Kills (green),
Losses (red) and a Result; the best units with their kills. The numbers in the screenshot (10 kills, Result 120, 90 equipment points after the first mission, Bratt 7 and Maxon 3 kills) give:
a campaign starts with 90 equipment points, not 150 (corrected), and the Result is 12 times the experience of the kills (*assumed*, from one data point: all alien types in the first mission carry experience 1).
Soldiers get skill points for their kills in the same way (*assumed*). **The briefing** (screenshot): text from x = 82, about 12 pixels a line, blank lines count, bold white headings, light grey text (the
earlier green was wrong; all text colours are grey and white), pictures with their captions centred under them, and the mission's level dimly in the window behind.

### The upgrade menu, the item list, hover and sounds (screenshots, then the executable)

* **Upgrade menu.** The middle column of `plate_6` is the soldier's **six skills** (`uicons2.LIB` 0-5: battle fitness, light weapon, heavy weapon, technical, medical, leadership), each with its level as pips,
  not an item list; the items are in the right window, which the arrows step through, turning (`Libs/Items/item_w<n>.LIB` / `item_e<n>.LIB` are the turn frames) with the name (red when the
  soldier lacks the skill points for it), "Equipment Pts: <cost>" and "Skill points: <levels he lacks>". The left window shows the soldier **turning** (here: the `P0_<weapon>` model in its
  standing animation, `FigureView`), his portrait (`uicons2.LIB` 11 plate, 12 soldier), name, weapon (name, picture, action points, damage, ammunition), armour badge (17) and gauge (8).
  "Buy Item" is only there when the soldier can have the item, "Undo" when he carries it. **The info button** (`UpGrade` icon 16 at (570, 350); a screenshot of the real one): clicking it swaps the turning item in the right window for the item's text from the data base (`Info/Data.txt`: weapons `A2`, `B2`... in the order of the buyable list, equipment by its key letter and `1`; `@` ends a line), and for a weapon shows the script's statistics labels (Range 1-10, Accuracy 3%, Damage, Action Pts) under it; clicking again swaps back. *Assumed:* equipment shows no statistics, and the view stays while the arrows step through the items. **The item list** opens from "Select Weapon" and "Select Equipment" (the weapons or the equipment first; its "Toggle List" switches between them, "Back" returns to the menu, which stays in the mode chosen last; the arrows still step through the items there); an earlier version opened it from the info button (a guess).
* **Skill points are shown in levels.** The real window asks "Skill points: 1" for the Light Armor (one level lacking); the code counts 12 units a level, so a point is 12 units; "Skill points left: 0" is Bratt's.
  The Result of the report (120 for 10 kills) is in the code's units, i.e. 10 points. Campaign start: 100 equipment points (the executable stores 0x64 at 0x43ae96; the screenshot shows 100).
* **Item list.** What is on offer at the current tech level, in two columns (icon, name in red or white, "Cost n", "Skills n"), over a dim picture of the upgrade place, with "Toggle List" and "Back".
  At the first upgrade place only the Scan Module and the Light Armor are on offer (tech 0, as in the screenshot). *The rule was an assumption (a level that rises by one per visit); it is replaced by the executable's: see "Tech levels of the upgrade places" at the end.*
* **Hover and sounds.** **The pointer is the game's own hand everywhere** (`mouse.LIB` picture 0, the normal one, and 1 while a button is held, `0x45f030`; picture 10 is the battle's magnifier; the pointer is hidden where the game hides it): `PointerSprites` builds system cursors from them at the size the screen is shown at, with the sprite's anchor as the hot spot. A button under the mouse lights its LED (the pressed sprites 3-5 of `buttons.LIB`) and brightens its text, and the pointer is a hand over buttons and places. The executable's
  `PlayGUIClickSound` (0x43e5e0) has two cases: 0 plays `click_1.wav` (15 ms, a tick) and 1 plays `click_2.wav` (62 ms, the beep); the message loop (0x44b930) plays 0 when the pointer enters a
  gadget and 1 when one is activated, so a click is the tick of the hover followed by the beep. `textbeep.wav` is loaded with them (typing).

### The briefing pages, titles and the deployment screen (screenshots)

* **Briefing text** (measured on the real briefing and tips pages): a line is 12.3 pixels, a heading 13.5; any run of blank lines counts as one blank line, 10 pixels between a text and the next heading
  and a full line otherwise. The text column ends 70 pixels left of the first picture (mission page) or 94 pixels left of the big top picture (tips page). Pictures have a dim one-pixel frame two pixels
  outside them; captions sit 5 pixels under the picture and are up to 164 wide. The voice (`Briefing/MB<nnn>AIF.WAV`) plays with the mission page. *Unexplained:* the real tips page stops after "...to
  the heat" (the file continues "diagrams."); we show the whole line.
* **Titles.** The big font (`font_2`) puts the top of its capitals 17 pixels above the script's y, so every window title (y = 26) has its capitals from row 9 to row 25. The small fonts do not
  behave like this (their baseline is y + 10).
* **The pointer on the briefing pages and on the deployment screen is the hand everywhere**, not only over a button.
* **Deployment.** The cells to deploy on are red spots (`mp.LIB` 53). The one under the pointer is marked with four converging yellow arrows (`mp.LIB` 48) and its spot **blinks** (two graphics: spot and
  arrows; the blink rate, here 2.5 Hz, is a guess). "Deploy your units" is written in the middle of the picture (y about 63), not in the panel, and the top bar stays empty. The real deployment camera
  looks straight down (*not done yet*: ours is the tilted gameplay camera).

* **Battle top bar and overview map** (screenshot). The top bar of the battle screen names the button under the pointer with its tooltip (`Txtmod_h` 24-46, e.g. 38 "Overview map"), the button lights
  up as under a hover, and the bar is empty otherwise. The messages in the middle of the picture are `Txtmod_h` 123 "Deploy your units" while soldiers are left to place and 133 "No Units To Deploy!"
  when all are placed. **Overview map** (button 20, key 1): the viewport goes black and the field is shown from straight above in a square of about 224 pixels at (208, 91), without the plates and
  figures; soldiers are red dots with a white rim, aliens green markers (`mp.LIB` 32; also the ones the squad has not seen). A yellow ring with converging yellow arrows (`mp.LIB` 37 and 48) is also
  on the real map; what it marks is not known (not drawn).

### The battle camera, move numbers, facing, reticle and compass (screenshots, then the executable)

* **Four views, not a free orbit.** `0x452960` steps a view direction 0-3 (argument -1 counts up, +1 down; reset to 0 at `0x452940`); `0x452c33`... places the eye from it: the eye stands
  (level + 6) * 1600 along x and level * 1600 along z from the point looked at (signs (+,+), (+,-), (-,-), (-,+) for the four directions), (level + 3) * 1600 above the floor, the point looked at
  1600 above it. The screenshots fit level 10: yaw +-58 / +-122 degrees (off the z axis), pitch 35 degrees, about 36 pixels to a cell. Direction 2 is the first screenshot (N upper left, E upper
  right), direction 1 the second (N upper right). The cursor keys step the direction (*which key counts up is assumed*), with a whoosh (*assumed `air_current.wav`: it is the only wave of
  the right length; the executable's play call was not found*), the picture turns in 0.7 s, and the compass follows after it (0.5 s).
* **Compass** (green panel, bottom right): N S W E (`sm.LIB` 6 7 8 9) at the ends of the map's axes seen from above, N towards larger rows, turned by the same yaw; units as small crosses, 2.5
  pixels to a cell, relative to the selected soldier (aliens green; the squad yellow in the second screenshot; the white and red crosses of the screenshots are not explained).
* **Move numbers.** Every cell the selected soldier can reach shows the action points left there: `mp1.LIB` sprite n is a circled n (0-14; 17 is a red 0). His own cell has the four green corners
  (`mp.LIB` 51); the cell under the pointer gets four converging yellow arrows (48). The overlay function is at `0x417000`: it switches on the type of the cell record (10 move number, 27/60
  red 0, 30-34 reticle 43-47, 35-37 mp1 20/21/19, 50/100 corners 51, 70-73 mp1 18).
* **Direction to face.** A press on a cell to walk to shows eight marks around it (`dir.LIB`: N S W E in boxes, a dot on each diagonal, an X in the middle; grey, green when chosen, a red X for none);
  the pointer chooses one while the button is held and the move is made on release. **Read:** the nearest of the nine marks wins (`0x406ca0`: projects each mark's point, straight distance to the mouse, strictly smaller wins, index 8 the X in the middle; always one wins), and the release handler (`0x471b2a`) returns without ordering anything when it is 8 (`0x471d00` clears the order mode `[0x516310]`): **releasing on the X cancels the order**. A press and release without moving is therefore a cancel. The overlay (`0x418a60`...) draws the chosen mark green (+6), the others grey, and in blinking red (+12) a mark whose neighbour cell is blocked (a wall, an object or an action-point code 10...70; not drawn here). *An earlier note had "no choice: the way he walks" and a red X: neither is in the executable.*
* **Target reticle** (`mp.LIB` 43-47): a crosshair with a gauge of nine bars that fill from the outside in, red to green, five pictures. The executable picks the picture from the cell record's type
  (30-34 give 43-47); where those types are written was not found, so *the five levels are taken as hit chance in fifths* (the real thresholds are not known).

* **Hit and kill effects.** The executable has a family of `Blob_Create...` effects (`Blob_CreateHittingBlobs`, `Blob_CreateUnitSplatter`, `Blob_CreateBloodFlood`, `Blob_CreateFlyingDebris`,
  `Blob_CreateExplosion2`, `Blob_CreateFireExplosion`, `Blob_CreateFlash`, spark effects for spore, sting and plasma...) and the models they use sit in every world's object library:
  `A_HIT2.3DI` (one flat hexagon 1640 wide, a card that faces the camera), `A_BLUT1`-`3` (small flat blood cards, 520 wide) and `A_BLUT4`-`6` (large ones, 1700), `A_SPLAT1`-`5` (small solid
  chunks, 400-800). Their code was not read; the game now plays a **hit** as the exploding card growing and dying away over 0.45 s at the moment the shot's BREAK frame lands, and a **kill**
  as a red burst card plus 20 pieces (gibs and blood cards) thrown in all directions on arcs under gravity until they reach the floor, over 1.5 s, while the alien falls and vanishes. Colours,
  speeds, counts and times are guesses; the real cards carry animated pictures that are not drawn.

### The brightness of the battle picture (measured against a screenshot)

* The scene shader multiplied every textured colour by a fixed exposure of 1.6 ("the pictures are dark by design"). Measured against a real screenshot of the first mission's deployment (same level, same camera type; the interface frame, an identical asset, agreed within 10 %), the picture was **1.55 times too bright** (mean RGB 27 43 43 against 17 27 29, the 90th percentile 48 74 80 against 33 47 53). With exposure 1.0 the battle matches (17 27 27, 30 46 50). The battle now draws with 1.0 (`BattleScreen.exposure`); the viewer, the main map, the briefing backdrops and the cut-scenes keep 1.6 (not compared yet). The windows that keep one colour channel of the picture (box messages, the magnifier's pane) looked too see-through before this because the picture behind them was that much brighter.

### Frame rates (the executable)

* The frame limiter is `0x47f2e0 (a, b)`: it keeps `GetTickCount` of the last frame; a frame at least 1000 / a ms late (100 ms for `a` = 10) is not waited for, otherwise it waits until 1000 / b ms have passed. Its callers: **`(10, 20)` in the battle's frame function `0x40b6f0`** (`0x40b831`; it runs every animation, effect and camera sequence: attacks, the box, the alert, skill-up and heal cameras, the blobs and the blips) = **20 frames a second**; `(10, 25)` in the main map's loop (`0x454596`, `0x454edc`) = 25; `(10, 30)` in the interface loop `0x41a980` and at `0x454d12` = 30. Holding the right button in the frame function (when the interface is not in mode 3) skips the wait and draws every tenth frame: a fast forward.
* **20 a second is the pace of the draws** (`FigureStage.drawsPerSecond`, `BlobSystem.tick`): the sequences count calls of `0x40b6f0` (the box message's 5 + 20 + 15, the cameras' 40, the fight loop `0x40e2f2`: `(int)` of the animation's length, the walk loop `0x40ebb0`: **6** draws a cell, each moving the unit by a sixth of the way), and the blob update runs inside the render (`0x4032c0` calls `0x41e490`), so it is once a draw.
* **One animation frame per draw: no; 1.5 frames per draw (read, with one gap).** The Charisma animation (`KeyFramedAnimation`, linked into the executable) has the interface calls the game uses at `0x406300`: `+0x18` reset the time to 0, `+0x2c` set the speed (the float **1.5**, field +0x14 of the interface), `+0x24` read the length (field +0x10, untouched by the speed). Its update (`0x4a0c50`) is `time += speed * dt`, clamped to the length (`0x4a1b01`) with a "finished" flag. The game's own calls of the world's update (`[0x4fae30]`, vtable +0x40 with `dt` = **1.0**, then +0x38) are the only ones in the game code (`0x40708b`, `0x407370`); the per-draw call itself sits behind the 3D engine's imports and was not found, so 1.5 clip frames per draw (30 a second at 20 draws) is the reading the code supports, not a proven one. **The fight mismatch is settled:** the length the game reads (`+0x24`, field +0x60, set in the constructor `0x4a0b3a` from the descriptor's length) is the clip's whole length in key frames, and the update ends the clip when its time reaches that length (`0x4a1b01`, clamped, with the "finished" flag), so at 1.5 frames a draw the clip is over after length / 1.5 draws and holds its last pose, while the fight loop (`0x40e2f2`, count from `0x405460` = `(int)` of the stored length) keeps drawing `(int)length` times. A fight sequence therefore lasts `(int)length / 20` seconds (a 20-frame clip: 1 s) and its clip plays 30 frames a second (0.67 s) with the BREAK hit at its own time; `FigureStage` does that.
* **Walking does not follow the clip.** Both walk-step functions (`0x40ebb0` and its three-cell variant `0x40ea30`, chosen by the mode at `0x5106d8`) set the unit's position themselves, a sixth of the way per draw for 6 draws a step, and play the footstep sound every `0x4faecc` steps; the animation only plays on the figure. So a step is **0.3 s** (a diagonal one too): the stage now walks that fast and the clip no longer sets the speed (3.3 cells a second instead of the 1.5 the clip gave).

### Weapon heat, the alert camera, the alien's eyes, the unit panel and the compass (the executable)

* **Heat** (unit record bytes: +0x3d ammunition, +0x3e heat, +0x3f weapon). The limit is the weapon's `SetWeaponInfo` heat column (`0x475340`; 255 = none, doubled while byte +0x34 is 1, which is the Cooler's flag: the box opening at `0x46dfae` sets it, modelled as equipment 19). Every shot adds one up to the limit (`0x46c2b7`); each turn the weapon cools by one, by two for weapons 4, 6 and 41 (`0x478320`);
  a weapon at its limit is not fired (the computer's test at `0x46cd84`; assumed for the player). After a shot, ammunition 0 gives the alert "Out of ammo!" (text 7), otherwise heat at the limit
  "Weapon runs hot!" (text 6) (`0x46d090`).
* **The alert** (`0x4104a0`): interface mode 3 (`0x471090`; the side buttons, the unit panel and the compass are gone), the sound `jammed.wav` (a metallic jingle), the message at the top of the
  picture, the ring of arrows on the soldier (`0x422d40`, see "The ring of arrows and the poison skulls"), then **40 frames of a circling camera**: the eye starts 3200 north of the soldier and 3200 above his body height (the unit type's height byte times 160,
  `0x47ad70`), looks at his body height, and each frame (`0x40b6f0`) turns by 100 angle units about him (`0x4039a0`; with 4096 units to a turn that is 40 x 8.8 degrees, nearly a full circle: *assumed unit*).
  The 24-cell red gauge at the bottom is not understood (the screenshot shows 3 cells lit).
* **The alien's eyes** (`0x46e41b`): when a seen alien moves and the option "Enemy Move" (`Txtmod_h` 54) is on, camera mode 4 puts the eye on the alien at its body height and the aim at where it goes,
  160 lower. (The attack camera at `0x40c47c` is different: the eye 3200, or 5600 for a large unit, behind the attacker along the line of fire, 1600 above its body.)
* **Unit panel** (screenshots; text function `0x474c40`): the name, then in orange `Txtmod_h` 72 "- Weapon is hot" (RGB565 0xfcc0 on 0x61e0) or in red 73 "- Out of ammo!" (0xf800 on 0x6000), then (70 "In panic" at 0 fire points, 71 "Light panic" at 1: they come first; read in `0x474c40`).
  `uicons.LIB` 7 is the weapon frame (the ramp window at x 248-281, y 417-439; the cost, damage and ammunition under it), 8 the vertical gauge, 11 and 12 the plate and the soldier, 17 the ring with the action points left.
  The ramp's fill is *assumed* to be heat over the limit, drawn left to right from green to red.
* **Compass**: red dots for aliens a soldier can see, green crosses for aliens none can see, yellow crosses for the squad (screenshots).
* **Blobs** (the effect engine): 450 records of 88 bytes (`0x420950` creates one: model name, kind, position, three angle words, type byte, life in ticks, three velocities, delay). The tick behaviours are a jump table of
  78 types at `0x420814` (type 18 = a flying chunk: angles +140 a tick, position += velocity, vertical velocity -100 a tick, gone below height 0 or when its life is out). `Blob_CreateUnitSplatter` (`0x421c50`): for the
  special unit types 50, 51 and 56 it throws 30-tick chunks of type 18 with three velocities of 500-1000 each; the others get `Blob_CreateBloodFlood` (`0x420d80`, sprite blobs of type 60) and the death chunks of `0x4216d0` (model blobs; the flashes of type 50 are `0x421360`'s). The mapping of weapons to hit effects (some 120 creation calls) is **not decoded yet**; the effects in the game are still approximations.

### The effect engine, read further (the executable)

* **Art.** Sprite blobs draw cells of the world texture library's 256 x 256 pictures: `anim` (the engine loads it at `0x403011` with `fx_3` and `fx_4`; 8 x 8 cells of 32 pixels, `0x4040a0` takes the
  row from record word +0x24, the column from +0x26 and a size of byte +0x54 times 160), and `fx_1`, `fx_3`, `fx_4` hold bigger pictures: flames, an explosion, red blood splashes and gore chunks (`fx_3`), blood rain,
  lightning, the green radar disc of the compass, a skull. They are black-backed: they are added to the picture. `anim` rows: 0 orange puffs, 1 ring flashes, 2 dark red puffs, 3 green puffs, 4 grey smoke,
  5 white star flares, 6 green flashes, 7 red spots; the columns are the frames of an effect, big to small.
* **BloodFlood** (`0x420d80`, mode 0/1/2): 12/15/35 sprite blobs of row 5, type 60, size 5-10 x 160, life 8 ticks, sideways speeds -200...400, rising speed 100...(20/400/400), start height up to the unit's,
  spread 800/0/4800; each tick it moves by its speed, loses a third of it and shows frame 7 - life. **FlyingDebris** (`0x421360`, with the shooter, the target and a mode; an earlier note named `0x4216d0`): 4/15/35 flashes of row 1, type 50, size 10 x 160, standing still, the i-th one
  i ticks late. **Small kill** (`0x420b80`): 15 times a type 17 and a type 43 piece of `A_BLUT4.3DI` (15 ticks, gravity 50 and 640/32 a tick). **Unit splatter** (`0x421c50`): two `A_SPLAT5.3DI` chunks of type 18
  (gravity 100, spinning 140 units a tick), speeds 500-1000. Which one is used: a kill by a projectile (kind 1) of a large unit gives BloodFlood mode 2, of a machine FireExplosion (not read; flashes here), of a small
  unit the small kill; a hit gives BloodFlood mode 1. The dispatcher is `0x40dc50`; the other kinds of damage (explosive, energy, fire) call other effects and are not read. The tick is 20 a second (see the frame rate note under the unit panel notes).
* **The bar of the computer's move** (`0x47da00`): 22 cells of `vp.LIB` (0 lit, 1 dark) from x = 59, y = 406, 1 + 21 * done / total lit, `progress.wav` each time the count changes; it is in the unit panel's place with
  the interface in mode 3, which also holds while a seen alien walks and while a weapon alert plays.
* **Heat colours** (`0x474220`): the ramp has 30 * heat / limit columns (30 at most) from x = 247, column c in RGB (255, 8c, 0), so red at the left and yellow at the right; the other colour (0, 8c, 255) is for a limit
  the unit has doubled. Heights rise by one every 5, 5, 4, 3, 2, 1, 1... columns to 16. The ammunition shown is current / what he carries (doubled by an ammunition pack).

### Which weapon makes which effect, and what the combat messages show (the executable; only the tracers are drawn so far)

The shot animation is one large function (`0x40c3a0`...`0x40e0aa`) with two switches on the weapon's id (`SetWeaponInfo` first column):

* **The shot** (jump table `0x40e524`, byte map `0x40e5a4`, ids 2-47): *tracer bullets* (`Blob_CreateTracerBullet`, `0x4247c0`) for the Standard Assault Rifle (2), Sniper Rifle (3), Heavy Machine Gun (5), Rapid Fire (6) with size 10, for the
  Combot Weapon (12) as two shots, for the Rapid Fire in a burst (41) in a random count, and for every id without an entry (0 and 1, the combat guns, with size 5); `Blob_CreateDoubleFire` (`0x424d20`) for the Double Fire (4);
  `Blob_CreateFlameStream` (`0x427c80`, 4 or 10) for the Flame Throwers (7, 40); `Blob_CreateGrenade` (`0x425ca0`, `0x426070`) for the Mine Throwers (8, 42) and the Multi-target Destroyers (11, 44, several in a random count);
  `Blob_CreateSpidyMines` (`0x426b70`) for the Enhanced Mine Throwers (13, 46); `Blob_CreateLaser` (`0x426f90`, `0x427410`, `0x428200`, `0x428570`) for the lasers (10, 45, 47, 14); `Blob_CreateNeedles` (`0x424250`) for the
  Light Plasma Gun (16); `Blob_CreateSporeCannon` (`0x4268b0`) for the Spore Cannon (25), `Blob_CreateSpores` (`0x420a50`) for Spores (22), `Blob_CreateFlash` (`0x425810`, `0x427810`) for the Spike Gun (26) and the Plasma Gun
  (43); the Sting Thrower (23) and the Shock Weapon (29) use tracer variants (`0x425400`, `0x423d80`); the Plasma Gun (9) a random count of `0x4264a0`. Explosives (17) make a fire explosion, sparks, a second explosion and a shock wave
  at once. No effect: claws and bayonets (15, 20, 21, 27, 30-32), the mines (36, 37).
* **The impact** (jump table `0x40e5d4`, byte map `0x40e614`, ids 7-46): Flame Thrower (7, 40): fire marks on the cell and its eight neighbours (`0x42f840`); Mine Thrower (8) and Mine (37): `Blob_CreateFireExplosion`
  (`0x429a80`), `SparkingPlug` (`0x42acf0`) and `Explosion2` (`0x4295d0`); ParaBomb (36): `ShockWave` (`0x422b80`) and a fire explosion; Plasma Gun (9): a random count of `PlasmaExplosion2` (`0x42af10`); Plasma Gun
  (43): `PlasmaBallImpact` (`0x4294e0`); Enhanced Laser Gun (14): `LaserHit2` (`0x42a9d0`) at the unit; Multi-target Destroyer (44): `FireWheel` (`0x4228f0`); the spore and sting weapons (23, 25, 26):
  `SporeExplosion` (`0x429f40`); (42, 46): `LandingDust` (`0x4227c0`). Every other weapon leaves nothing on the cell (the unit's own hit effect, blood, still comes from `0x40dc50`).
* **The unit's death by kind** (`0x40dc50`, the kind of damage in `[esp + 0x1c]`, the unit type's size byte +0x74 (1 = large) and species byte +0x72 (3 = machine)): kind 2 (fire) gives `FireDeath` (`0x42b1d0`) only;
  kinds 0 and 3 give for a large unit BloodFlood mode 2 and FlyingDebris (a machine a fire explosion of size 2 instead), for a small one `UnitSplatter` (a machine a fire explosion); kind 1 (projectile) gives for a large unit
  BloodFlood mode 2 and a fire explosion of size 2 (a machine only the explosion), for a small unit the small kill (a machine the explosion); a hit gives BloodFlood mode 1 (mode 0 for the others) and FlyingDebris.
* **FireExplosion** (`0x429a80`, cell x, cell y, size): for 9 steps (counter 0, 2 ... 16) it makes 3 sprite blobs of `anim` each (type 50, life 8, row 0 (orange) for the first five steps and row 2 (dark red) after),
  at the cell's centre plus a random -1600...3200 sideways in both directions, 960 higher with every step plus a random 0...1600, and a random 5...15 plus the counter as their last argument (a delay or a size: *which was not settled*).
  The other creators are not read.
* **Tracer bullets** (`Blob_CreateTracerBullet`, `0x4247c0`; drawn). Arguments: the shooter, the three coordinates of the aim, a count (10 for the rifles, 9 for the Combot weapon, 5 for the combat guns) and a spacing (the shot function sets `ebx` to 1 before its
  switch, so the rifles' bullets are a tick apart). Per bullet it creates a model blob `A_LINE5.3DI` (a rod 1600 long, type 15: position += velocity each tick, `0x420734`), a spent case `A_CASE.3DI` (type 11, life 20: position += velocity,
  vertical velocity -100, spin +10 a tick, `0x4207b6`) and an orange puff at the muzzle (`0x423720`: row 0 of `anim`, size 10, 8 ticks). `0x423720(x, y, z, row, size, life)` makes one type-50 sprite blob; the rod calls it once, on its last tick, where it ends (the tick function counts the life byte +0x45 down and runs the type's handler;
  the handler makes the flash only when the count has reached 0; row 1, size rand(5, 15), life 8). **Speed:** `0x46d400` gives the direction as the horizontal differences over the larger of them (the longer axis is 1) and the height difference over the horizontal distance; each velocity part is
  `2240 * direction + rand`, the double at `0x4b1280` being -2240, with `rand` from -160 to 320 for both horizontal parts and from -80 to 160 for the vertical one (three `rand` calls, read to the end). Its life is the larger horizontal
  difference / 2240 less one. The case is thrown sideways at 128 and up at 320 + rand(0, 160), from a third of a bullet velocity behind the muzzle; the puff sits a fifth ahead. The game fires the burst at the shot's BREAK frame and lets the hit land
  when the first bullet arrives. *Not read:* the muzzle and aim heights (`0x42c660` places the muzzle from the model's attachment point), which side the cases fly to, the models' own pictures (drawn as flat colours).
* **The other creators, as far as they were read** (a stack-tracking script over the calls to `0x420950`; the models' sizes are in world units): **Double Fire** `0x424d20`: two `A_LINE5` rods and two `A_CASE` per bullet like the tracer, with a speed of about 2400
  (`0x4b1278`; steps are the distance / 2397) and a wider scatter (-200...400 sideways, -100...200 up). **Grenade** `0x425ca0`/`0x426070`: `A_MINE1.3DI` (a small bar), type 6, life and velocity from the throw; the type-6 tick makes a puff every tick (row 4 grey smoke, size 10,
  8 ticks, `0x41f8b6`) and does not move it, so the flight is not understood. **Spidy mines** `0x426b70`: `A_MINE2.3DI` (a small ball), type 77 (`0x41f75d`: five puffs a tick within +-20 of it). **Lasers** `0x426f90` (`A_LASERG.3DI`, a rod 3200 long, type 1, life 4, no velocity),
  `0x427410` (`A_BLASER.3DI`, a flat square 1200 wide, type 38, life 5), `0x428200`/`0x428570` (sprite blobs, types 70, 71 and 63, life 20, row 5); a type-1 blob moves by its velocity. **Plasma** `0x4264a0` and Grenade2 `0x426070`: sprite blobs of type 61 (`0x42030a`, which looks up a record
  by the blob's size byte); the light plasma gun's **needles** `0x424250` sprite blobs of row 1; the plasma gun `0x427810` a flat card `A_PLSMA1.3DI` (4200 wide, type 1) and two `A_BLIZ02/03.3DI` (1200 x 3200 cards, type 12, life 10); the **spore cannon** `0x4268b0` sprites of type 22,
  the sting thrower `0x425400` type 32, the shock weapon `0x423d80` type 69. **Flame stream** `0x427c80`: sprite blobs of type 49 (`0x41e7fc`: moves by its velocity, shows column 7 - life/2 (at most 4); when its life ends it becomes a type 7 piece with a new random velocity, 0...400 sideways
  and 200...400 up, life 6), the count being the call's last argument (4 or 10), the speed the double `0x4b12c0` times a direction, steps the distance / 1600. None of these is drawn.
* **Drawn now, from the creators above** (first versions: the numbers read are listed, the rest assumed): **Double Fire** (weapon 4): two rods and two cases at 2400 a tick, scatter -200...400 / -100...200, a muzzle puff each. **Laser** (10, 45, 47): `A_LASERG` pieces every 2400 along the line for (distance - 3200) / 2397
  pieces, type 1, life 4, all at once, and a green flash at the target (the real `LaserHit2` is not read). **Flame thrower** (7: 4, 40: 10): type-49 sprites (row 0) flying at 960 a tick, growing a step a tick; the life is the distance / 1600 (the real stream turns its pieces into type 7 embers at the end, not done).
  **Fire explosion** (`0x429a80`): nine steps of three puffs, rows 0 (five steps) then 2, 960 higher each step, each 5...15 + 2 x step ticks late; used for the Mine Thrower's impact (weapon 8, the grenade's flight is not understood: the type-6 tick only makes smoke) and for a machine's death. Not drawn: the other weapons.
* **Camera modes** (not decoded to the end): the camera mode is the global `0x5106d8`: 0 free (`0x453410`), 1 (`0x451150`), 2 (`0x4510a0`) and 4 (`0x450f60`, also what the others fall back to when no soldier is selected), each setter centring on the selected soldier's cell by its own routine
  (`0x452e90` a jump, `0x4529d0` a glide, `0x453150` a jump); `0x4533d0` reapplies the current mode. The computer's unit move (`0x46e220`, called from `0x472e61` with the kind in `[0x5162f4]`) decides what the player sees: when the option "Enemy Move" (`[0x5129f4]`) is on and the alien starts or ends its move in
  sight of a soldier (`0x4794b0`) the kind becomes 3 or 2; kind 2 puts the engine in view mode 4 (`0x4034e0`) and sets the camera in the alien's eyes (`0x40eee0`) for the walk, then back to mode 0; kind 1 only glides the camera to the alien (`0x40edb0`, which does nothing in modes 0, 1 and 4).
  Hot keys 1-4 and the buttons are cells of the side button grid (`0x451570`, `0x451490`).
* **When the side icons show** (`0x451a70`, slot to command by `0x451490`, the draw loop `0x451d50` puts the blank button `mi.LIB` 31 where it answers -1; commands then run through `0x453900`). With `0x43b280` the turn counter (a byte, 0 at the start, +1 each turn, wrapping at 200: so
  "0 = deployment"), `0x43b700` the number of human players, `0x43b1f0` the network test, `0x43b740` the game type (1 and 3 may save, 2 is the mail game, 4 the network game) and `0x460450` the difficulty `[0x5129f0]` (starts at 0; forced to 1 unless one human and no network):
  * always: overview map (cmd 1), free view (3), briefing (11), give up (9); load game (5) with one human and no network.
  * the battle has begun (counter != 0): user view (4), unit view (2), visible enemy (14), magnifier (13, one human or a network game), save game (6: one human, no network, type 1 or 3), next unit (12, and `0x43b240` = 0: computer not moving).
  * remind position (8): begun, difficulty not 2, one human, no network. Recall position (7): begun, difficulty not 2, type 1 or 3 and the flag `0x449400(0x20)`. Undo turn (15) and undo mission (16): begun, difficulty 0 (not 1, not 2), one human, no network and the flags `0x449400(0x21)` / `(0x1f)`.
  * next player (10): begun, or, before it, when the current player has a unit placed (`0x477c20`).
  The three flags are cells of the interface item table (132 bytes each from `0x50c778`); where they are set was not found. Your screenshots show the recall slot empty and the undo slots filled in play, so the game takes recall as "a position was remembered" and the undo flags as set.
* **View modes decoded** (`[0x5106d8]`, commands 1-4 run `0x453c56` (sets 0 and shows the overview map, `0x4532a0`), `0x453c82` (1), `0x453c65` (4) and `0x453c91` (2)): **0 = overview map** (button and key 1), **1 = unit view** (cmd 2: centred on the selected soldier by `0x452e90`), **2 = user view** (cmd 4: moves with
  the soldier by a glide, `0x4529d0`), **4 = free view** (cmd 3, `0x450f60`, also the fallback when no soldier is selected). `0x40edb0` (the camera glide to a unit that the computer moves) does nothing in modes 0, 1 and 4: only in the user view does the picture follow the aliens.
* **When a computer unit's move is shown** (`0x46e220`, decoded from its two visibility asks `0x4794b0`, one for the cell it leaves and one for the cell it enters; drawn now): only while the option "Enemy Move" (`[0x5129f4]`, `Txtmod_h` 54) is on. If the unit is in sight at the start
  (kind 3) the walk is shown and the camera stays where it is; if it starts out of sight and ends in sight (kind 2) the camera goes into its eyes (the eye on the alien, the aim at where it goes 160 lower, view mode 4 of the engine, `0x4034e0`) for the walk; every other move (both ends out of sight, or the option off) happens at once, unshown.
  The player's own units (kind 1) make the camera glide to them (`0x40edb0`), which only the user view (mode 2) does; the overview map (mode 0), the unit view and the free view stay put. **The glide** (`0x40eee0`, read; `CameraGlide`): a step a draw (20 a second) takes a third of what is left of each coordinate if any began 500 or more away, a sixth if all were nearer, and it ends on the goal once all are within 30; more than 32,000 along x is a jump. Drawn now for the user view's follow of the selected soldier (the goal moves the camera's look-at point only; *whether the real glide moves the eye by the same step was inferred from the call, not traced*); the glide to an alien the computer moves is not drawn.
* **The three camera modes, from the executable** (decoded; used now). The global `[0x5106d8]`: **mode 1 = unit view** (`0x452e90`, button "unit view", key 2): the soldier's own eyes, the eye 800 ahead of him per axis of his facing (`0x47abd0`), 640 above his body height, the aim 1600 further on and 320 lower;
  **mode 2 = user view** (`0x4529d0` called with 8 and 7 by `0x4510a0`; "user view", key 4): the follow camera, the eye (8 + 6) * 1600 = 22400 along x and 8 * 1600 = 12800 along y from him and (7 + 3) * 1600 = 16000 above the point it looks at (his body height above his base), on one of four corners
  by the rotation index `[0x510700]` (0 (+, +), 1 (+, -), 2 (-, -), 3 (-, +); `0x452960` steps it); **mode 4 = free view** (`0x453270`, "free view", key 3): the eye 24000 above the focus point, the aim at the ground 3200 further along y (a pitch of 82 degrees); the overview map (mode 0, `0x4532a0`) is the eye 146000
  above the middle of the map looking straight down. At the start of a battle `0x41a6a0` sets mode 2 and rotation 0, then `0x452420` places the camera over the first unit of type 70-73 of the map's object list (a camera marker; the maps here have none we parse) or over the middle of the map and sets mode 4: **the squad is placed from
  the free view from above**; the battle proper then runs in the user view. The game uses the placement area's middle where the marker would be. (The 8 and 7 replace an earlier fit of "level 10" to a screenshot.)
* **What a cell's object word is, again (first mission; screenshots).** The dword at +1 of a cell is the **height** of what stands there (the per-cell table at the end of the file repeats it at +24 beside the cell's centre x, y, 3200 per cell), and the "object number" is only its high byte: 29 is 7489 = 0x1d41. For the catalogue's
  "Dead" and symbol entries the number does not name what stands there. The 16 cells of number 29 (two blocks of 2 x 4 cells) hold the **Small storage house** (`L044EA00`, 12.8 x 6.4 x 4.7 m, the only model whose top is 7489), seen as a green shed in a screenshot; the 8 cells of number 11 (2862) hold **crates** (`L046EA00`/`L047EA00`, top 2863);
  the two cells of 25 (6463) match no model and are left empty. The game now takes, for a "Dead" or symbol cell, the catalogue model whose top is that high (and draws nothing for a "Dead" cell with none). The other numbers keep the catalogue reading, which fits the tube walls and caps.
* **Deployment spot, blink and arrows (the executable's cell overlay, `0x417f93`-`0x418400`; screenshots).** The overlay's switch on the cell type (byte map `0x418ea8`, jump table `0x418e68`) gives the placement fields (types 70-73) `mp1.LIB` sprite 18 (a 9 x 9 red disc), drawn
  whoever stands on the cell. For the cell under the pointer (matching x and y) the converging yellow arrows, `mp.LIB` sprite 48 (index 0x30, `0x418334`), are always drawn and the spot only while bit 0 of `[0x523068]` is clear; `0x47f1da` raises that counter whenever more than 100 ms (`GetTickCount`) have
  passed since its last step: **on 100 ms, off 100 ms**. The arrows are the game's own 2D sprite; `A_ARROW.3DI` belongs to an effect creator. Overview icons: `map.LIB` 0 a red dot for a soldier, 6 a green skull for an alien that waits, 4 the same in a yellow ring for one that is awake.
  of multiplayer maps, `0x431e30` over the event types 0x50-0x59; `GLOW1`/`GLOW2` exist only in world D.) The overview map's icons are `map.LIB`: 0 a red dot for a soldier, 6 a green skull for an alien that waits and 4 the same in a yellow ring for one that is awake.
* **The detected alien's marker turns and has no black box** (`0x479370`, `0x407160`; screenshot). `SetVisibleStateForUnit` sets the unit's character instance to draw mode 3 for "detected" (1 normal, 2 hidden) and its model becomes `A_BLIB.3DI` (`0x4c0464`, looked up at `0x407056`); the per-frame loop over the 200 instances
  (`0x407132`) adds **50 angle units (of 4096 to a turn) to its rotation** each frame in mode 3. The model's picture is drawn on black that is see-through (added to the picture behind), so the marker is a green glow with a spike and no dark square. The game draws it from the stage's per-frame mesh,
  turning 50 / 4096 of a turn a frame (frames at 20 a second), with the renderer's blending on for pictures flagged `clampsEdges` 2. **Brightness:** mode 3 draws the picture unshaded and a texel other than the black key is written as it is, opaque; the ring's polygons carry the colour word 0xC638 (twice about 0.77 = 1.55) and the spike mid grey (1.0), so the ring is brighter than the spike. The shader blended the marker by its brightness (alpha = 3 x brightness), which mixed every dim green pixel with the dark floor, and ignored the colour word; now the pixel is opaque above the key and the word tints it (checked only against the earlier look of this renderer, no screenshot of the original at hand).
* **Units with 0 hit points are dead at the start; crates (first mission, screenshots).** A computer unit whose record byte +22 is 0 (183 of the 1,114 computer units of the shipped maps) is not on the field: in the first mission the three such aliens, at (13, 12), (12, 13) and (16, 18), are absent from a screenshot of the
  overview (calibrated on the three placed soldiers, which land exactly on their cells: the picture shows the map at about 0.73 of the square's size) and of the placement view, which shows 1 alien where the file has the 2 x 2 group at (12..13, 12..13). The game keeps them in the unit list, dead and off the field. Two neighbouring cells of crate height
  (2862) are one `Crate - 2x4 m` (a screenshot shows one long cage-like box where the cells (14, 12) and (14, 13) are), a single cell a `Crate - 2x2 m`.
* **Experience message** (`0x40bf15`, drawn at `0x40bb79`; screenshot). After an attack that earned experience the executable formats `%s %s %d %s` (`0x4c11d4`) from the attacker's name, `Txtmod_h` 17 "received", the points and 18 "experience points" into a buffer (`0x4fc020`)
  and the frame renderer that the attack animation runs (`0x40b6f0`) draws it at (80, 54) in the small font, white (0xffff) on 0x632c, in interface mode 0. Only that renderer draws it, so it shows while the shot plays (about a second) and is gone when the normal
  screen takes over; an attack without experience writes an empty string. The points are the dead alien's experience column.
* **Skill level message and camera** (`0x410190`, called from the attack code at `0x46c283`; screenshot). The unit record's byte +0x18 counts skill points in the code's units (experience adds to it); when the attack takes `byte / 6` up, the game calls it with the number of levels
  gained: it plays `skill.wav`, sets the eye 3200 north of the soldier and 3200 above his body height looking at his body height (as the weapon alert), formats `%s %d` (`0x4c12f4`) from `Txtmod_h` 3 "increased skill level" and the number, and shows 40 frames with the eye
  turning 100 angle units a frame, the message drawn centred at x = 320, y = 84 (`0x40bb30`), white on 0x632c. The screenshot shows the normal buttons and panel during it, while the screenshot of the hot-weapon alert (the same call sequence at `0x4104a0`) shows the interface gone and a
  red gauge of 24 cells with 3 lit: both are as the screenshots show, and why the same call hides the interface in one and not the other is **not found**.
* **Heal** (`0x40fd18`; drawn): for a human soldier it formats `%s: %s %d` (`0x4c12d0`) from his name, text 4 "increased hit points by" and the amount (centred at y = 84 like the skill message), plays `heal.wav`, creates the flash circle
  and shows 40 frames of the eye 6400 north of him and 3200 above his body height, turning -40 units a frame. **Flash circle** (`Blob_CreateFlashCircle`, `0x423030`): eight crosses, `A_CROSS3`, `A_CROSS2`, `A_CROSS1`, `A_CROSS` (the models are the 12-corner outline of a plus,
  300 wide arms, 1800 across, no polygons) in pairs on opposite sides of the unit, the pairs 30 degrees apart from the first, 1600 from him (6400 for a large unit) at half his body height, type 37 (`0x41ef0e`), life 40: each tick it turns about him by 102 angle units,
  once round in the 40 ticks. *Assumed:* the direction of the turn; the real crosses are drawn with the models' own colours (here flat green).
* **Right mouse button** (no binary source: the user's description of the original). While deploying, holding it drags the map with the pointer. The executable's mouse code (`0x41d24f`) calls `0x451000` for one button and `0x4511a0` for another with the mouse movement;
  the game's pan is the same idea (the ground point under the pointer stays under it), not read from those routines.

### Opening a box: the message window (`Events.txt`, from a screenshot, then the executable)

* `ExecuteUse` (`0x46dc60`) switches on the cell's action points less 11 (a table of bytes at `0x46e1dc`): 11...18 and 38...42 each call `0x410780` with the message letter `E` (0x45) and a digit or letter (0x30 + n; 0x41 and up from 10): `E0` nothing, `E1` ammunition, `E2` 50 equipment points, `E3` weapon skills, `E4` condition, `E5` technical skill, `E6` 20 and `E7` 10 equipment points, then 38 `E8` absorber armour (+4 absorber points: record bytes `+0x33` = 1 and `+0x3a` = 4), 39 `E9` crowbar (`+0x32`), 40 `EA` cooler (`+0x34`), 41 `EB` batteries (no flag), 42 `EC` explosion pack (`+0x2a`). The cell's own byte `+0x0b` is cleared (the box is used up). The messages are the sections `{:E<n>}` ... `{*}` of `DATA/TXT/English/Info/Events.txt` (XOR-coded like the other texts): "Examine...", an empty line, "Found Equipment for our stock", an empty line, "+50 Equipment points"; `@` ends a line, `{§1}` is the heading style until `{§0}`.
* `0x410780` opens the text window (`0x43e740`: the file "Events", x = 230, y = 200, 180 wide, kind 0), plays `box.wav`, lifts the lid blob by 20 units for 20 frames after 5, waits 15 more, and closes the window (`0x43f130`): about 40 frames, which the stage plays as 40 frames at 20 a second (2 s).
* **How the window is drawn** (read from `0x43ed15`, kind 0 = case `0x43ee2b`, not approximated): a band 186 x 20 from (224, 197) and a pane from (224, 216) down to the text's height less 20 are not filled but *masked*: `0x43f2b0` ANDs every 16-bit pixel of the picture with a channel mask chosen by a letter, `'R'` (0xf800) for the band and `'B'` (0x001f) for the pane, so the scene shows through in red above and blue below (row 216 gets both and is black); then `0x43f4c0` draws a one pixel outline in 0xc800 from (224, 196) to (410, 196 + height + 1). (Kinds 1...3 of the same function draw other panes: letter `'G'` and others, a title text at the top.)
* **How the text is laid out** (`0x43d820` builds, `0x43e0a0` draws): the section `{:En}` is found by its letter and digit; characters are drawn one by one with `0x4399c0` at x from 230 (spacing = glyph width + 1); `@` ends a line; a line is wrapped when it passes the window's width less 8; `{§n}` picks font n (`0x439e20`: 0 is `font_0.LIB`, 1 is `font_1.LIB`); `{#n}` picks a colour set (0 the window's, 1 grey-brown 0x94b2 on 0x528a, 2 red 0xf800 on 0x6000). Both fonts are registered (`0x439440`, `0x439d60`) with line height 12, so every line is 12 below the last, whatever its font, the first baseline being y + 12 = 212. The window's text height is 12 x the line counter, which starts at 2 after the section header (it counts one line more than there is): 6 x 12 = 72 for the five lines of `E2`, so the outline ends at y = 269. All text of the window is white (0xffff on the shadow 0x632c, as the other messages), the second font being the bolder.
* **The items from boxes** (equipment ids are the record bytes at +33 + id): 38 gives the **Damage Absorber** (id 18, `+0x33` = 1 and 4 points at `+0x3a`; `0x4755b0` takes one off when it takes a hit, `0x475590` reads the points: in the attack code `0x46bd66`/`0x46bd8a` a hit that would do damage is taken by the absorber instead, `Combatant.absorberPoints`); 39 the **Hydraulic Crowbar** (17, `+0x32`: "Opens jammed doors", it makes the cells with action points 33 usable, below); 40 the **Cooler** (19, `+0x34`: the weapon's heat limit doubles, `0x475340`; "Cools your weapon so it'll last twice as long before overheating"); 41 **Batteries** (the executable only clears the box: nothing else); 42 the **Explosion Pack** (9, `+0x2a`: "For blowing up special entry tubes of the Scay'Ger": a soldier with one and shots at a cell with the code 70 (`0x47b410`) makes the cursor the bomb cursor 12 in the click handler `0x472728`; the placing and the tube's destruction are **not modelled**).
* **The camera and the lid while a box opens** (`0x410780`): it saves the camera (`0x403780`), puts it at the soldier's cell, **4000** above that cell's floor, looking at the box's cell **800** above its floor (`0x40eee0` with the two cells' records, +0x10/+0x14/+0x18 their world x, y and height; drawn: `FigureStage.eventView`, the camera goes back at the end), then finds the box's object in the scene (`0x406f20`, a search with 5000 tolerance) and adds 20 to the word at +0x26 of its record (the second of the three angle words at +0x24, +0x26, +0x28; the first is the spin the blips use) each frame for 20 frames: a tilt of 400 / 4096 of a turn, 35 degrees, which is the lid opening, then holds 15 frames. The box stays standing afterwards (it is not deleted). *Not drawn:* the tilt (the model's hinge is not known) and the open box staying in the scene.
* **What the hand cursor and the use button accept** (`0x47a530`, replacing the guess of 2...99 on blocked terrain): the cell in front of the unit, with nobody on it (`[cell + 7]` = 0xffff), whose action points are 10...49, except 32 (never) and 33 (only with the crowbar, `+0x32` = 1). 30...33 all run `0x46d170`/`0x410a20` (an opening sequence) before the script's `Use` handler; the handler (`0x43f6e0`) is told the cell and its code by the environment values 0x41...0x44.
* The number in the top bar's right box is the turn counter, centred at x = 554 (it had been at the bar's right end).

### The magnifier (the executable, a screenshot)

* **Mode** (command 13, `0x45391c`): the button or the key G toggles the flag `0x5106cc` (`0x451230` reads it) and the pointer (`0x45f030` with 10: picture 10 of `mouse.LIB`; 0 or 1 is the normal one). The tooltip is text 33 while it is on, 32 otherwise (`0x451816`). It stays on until toggled off (nothing else clears it but the start of a battle, `0x450c2d`); it replaces the zoom the first version made.
* **A click in the picture** (the left-click handler `0x4714b0`: buttons first through `0x473680`, then if the flag is set `0x432ab0(x, y)` and nothing else happens, so no selecting or moving in this mode): the cell's unit (word at cell +7, 0xffff none) must belong to the computer (record +0x45 = 0xff) and have visible state 0 (+0x4f); `0x432b20` opens the information window with the file `Data`, x = 230, y = 200, 180 wide, at most 300 high, section = the unit type's key letter (the last argument of `SetUnitInfo`: A..P for the aliens) and `0` (`{:F0}` for the Cy'Coo), and the section `**` ("No information available.") when there is none; the title is the unit's name (record +0). Equipment (`0x432b70`, from the item lists) and weapons (`0x432bd0`) use the same window with the digits `1` and `2`, not wired here.
* **The window** (`0x43e850` makes kind 2 of `0x43ed15`, case `0x43ed47`): green where the box message is red and blue: a pane 186 wide from (224, 176), 20 higher than the text and as high as it plus 20, that keeps only the **green** of the picture behind it (`0x43f2b0`, letter `'G'`, mask 0x07e0), a one pixel outline in 0x0320 (dark green) from (225, 176), 184 wide and the text's height + 19 high; the name at (230, 192) in the second font, white on the shadow 0x632c; the text in the first font from x = 230, lines 12 apart from a first baseline at 212 (as the box message), wrapped where a word would pass the width less 8 (172). Its height is 12 x (lines + 1): 108 for the Cy'Coo's 8 lines, and the screenshot's frame (176 to 303) agrees.
* **It goes away** on the next press of **either mouse button** (`0x41bc8a`, `0x41bbe7`: `0x43f130` closes it and answers 1, which swallows the click: nothing else happens with that press, not even on a button) or on the next **key** (`0x41b9a9`, the same). There is no timer: the age counters at `0x50b4c4`...`0x50b4d0` only count frames. The magnifier stays on afterwards: the pointer is still the magnifier until the button or G is used again.

### The commendation screen (the executable, a screenshot)

* **When:** the mission script's `SetGameControl (11, n)` (`0x440770` stores the value in the global slot 11, which `0x43b160`/`0x43b180` read and write and which is reset to 0 at the start of a mission, `0x43b7ad`; 14 of the shipped scripts set it, to 1, and `_C_107` to 2) is the number of commendations; at the end `0x43bb4a` adds it to every player's decorations (the byte at `0x509efc`, which the upgrade screen's "Commend Unit" spends, `0x43b120`). The screen comes after "Mission completed" and before the report, which then reads "Commendations n(+k)".
* **The screen** (`Menu_c.lcl` `Decoration`, texts 70 "Commendation" (font 2, centred, y = 26), 71 "Your squad earned a commendation." (font 1, centred, y = 280) and 73 "Continue" (a button at x = 220, y = 360)) on `plate_1` (the plate with the dragon at the bottom; the report uses `plate_2`). **The medal** (`0x45d7a0`, a frame function; `Medal.pal` and `medal.LIB`): each frame draws sprite (frame / 2) with its middle at (320, 180) (x = 320 less half its width, y = 180 less half its height), counts the frame up, and starts again when the sprites are used up: the spin is the library's own frames (front with the star, edge on, the back), each shown for two frames. (A second counter, `0x511970`, starting at 5, steps the same way and is not used by this function.) *Assumed:* 30 frames a second (the interface loop's limiter).

### The end of a battle (the executable, a screenshot)

* `0x47c2c0` is the screen shown after the last move (state 1 of `[0x5229d4]`, jump table `0x47d064`). It sets interface mode 0 and takes text 25 "Mission completed", or 26 "Mission failed" when player 0's
  result (`0x43b930(0)`) is 5, from the mode-0 text table (`Txtmod_g`); a game type other than 1 (`0x43b740`; 2 is the mail game) shows text 22 "End of game" instead. It draws it in `font_0` at (320, 200),
  white with the shadow 0x6b4d, then sets mode 3 and draws text 125 of the mode-3 table (`Txtmod_h`) "(Press left mouse button to continue)" in `font_1` at (320, 220), 0x9cd3 on 0x31a6. The picture is the plate's
  own dark window (a faint stone texture), the frame stays, the bar at the bottom has its first cell lit, and the game waits for a click (no timer) before the report. Drawn 11 pixels higher than the stored y, as the
  window titles are. *Not found:* any sound or music change at this point (the game stops the battle music here), and whether "Give up" takes the same screen (it goes straight to the report here).

### The load window, the version line and the main map, again (the executable, screenshots)

* **Load / save window** (`0x462440` initialises, `0x4627a0` draws): it keeps a copy of the screen it opens over and draws on that, so it appears as a window on the main menu (or whatever was there). The frame is sprite 0 of
  `loadsave.LIB` (about 240 x 265, skull header), the title in the small font centred at x = 320 (light grey, RGB565 0xce59 on 0x528a), then ten rows "<slot>_<name>" centred at x = 320 (about 15 pixels apart,
  measured on a screenshot: the row code itself was not read), the row under the pointer in white on a dark band, and "Exit" in the frame's bottom bar. The password prompts of the mail games are texts 14-17 of `Txtmod_f`.
* **Version line** (`0x450540`): "Ver.: " + the constant "1.52" + a letter for the language (e, d, j) and "Date: 5/12/98" (the executable's constants; `DATA/Version.gcl` is only read, it holds "1.50e"). The main menu's script
  has a text for it (id 1, font 3 at 445, 445; its stored text is dots) which the executable fills.
* **End of a battle** (`0x47c2c0`, see above).
* **Main map camera** (the executable; replaces the fitted camera of the earlier notes, which was wrong). Six globals (`0x510bb8`...`0x510bcc`) go to `SetCamera` (`0x403560`) as the eye (x, y, height) and the target.
  The target is the middle of the city, (56800, 56800) at height 0. The eye comes from a table (`0x45d130`, called with the campaign's step + 50 each time the step changes): the **default** eye is (-19072, 98096) at height 9088
  (steps 1-8 and 35-39), then it rises and goes round the city: steps 9-15 (-19072, 98096, 19088); 16-19 (79968, 140032, 19088); 20 (15248, -18944, 18848); 21-26 (101984, -16800, 19184); 27-30 (-15072, 104672, 19200);
  31-33 (14320, 132016, 18592); 34 (56912, 143168, 3984); 40-46 (73664, -27904, 19200); 47-50 (-21072, -21840, 19136); 51-54 (143104, 53360, 19200); 55-65 (121856, 0, 19200); 66-69 (74176, -27792, 19200);
  70-79 (-3776, -4736, 14336) (`MainMapCamera`). The 3D picture is drawn into a window of **518 x 306 at (65, 57)** (`0x4559e4`) by `0x403460`, which gives the engine a focal length of the width times 10 / 13 (the double at `0x4b1010`):
  398.5 pixels, a vertical field of view of 0.734 (the horizontal half angle has a tangent of 0.65 for any window). The fog of the executable (`0x462030`: black, 640000 to 1440000) lies beyond the scene. With this camera the five places of a
  screenshot (steps 3: places 1, 4, 53, 54, 11) fall within 1 pixel at the **middle of their cell**, at height 0 (3200 on the two on buildings: the cell's object height); the earlier offset of (-1172, -748) and the fitted heights were
  artefacts of the wrong camera. The camera-rotation function (`0x4558f0`) turns the eye round the target by an angle in `[0x510c50]`; the game's keys for it are not decoded here. **The sky** is an octagon of eight tall faces; lit by their
  normals they differed in brightness (a seam where two meet) and the repeating texture sampler bled an edge line, so it is drawn unlit and with clamped textures.

* **Turning the main map with the mouse** (the executable; implemented as `MainMapOrbit`). Only the **right** button does it (`0x4557c3` sets the flag byte `0x511b09` on WM_RBUTTONDOWN, the left button sets `0x511b08`; in the map's mode 6 the pointer is hidden, `0x45f270`). While it is held `0x455520` reads how far the pointer moved since the last frame
  (it warps it back to an anchor each frame, `0x45eef0`) and stores 2 x the horizontal movement in `0x510c44` and -50 x the vertical one in `0x510c48`; the frame loop (`0x454e4f`: held, `0x454ece`: not held, with zeros, so the map goes on turning) calls `0x4558f0` with them. **The axis is the vertical one through the target** (the middle of the city): the vector from the target to the eye in the
  ground plane, (eye - target) in x and y, is rotated by the angle `[0x510c50]` (4096 to a turn; the angle words are (0, 0, angle) given to `0x4039a0`, i.e. a turn about the third, upward axis) and added to the target again; the eye's height and its distance from the axis do not change, and `SetCamera` (`0x403560`) gets the new eye and the same target. With
  Eng3d's own `_E3D_init_matrix_RzRxRy` and `_E3D_c_rotate_coordinate` run in the emulator (the sine table at `0x48e6c0` filled), a positive angle carries +x to -y: (x, y) becomes (x cos a + y sin a, -x sin a + y cos a); dragging to the right gives positive angles. The angle grows by a swing `[0x510d28]`: the new movement if larger in size than the old swing,
  otherwise half the old swing (towards 0), once a frame (25 a second: the main map's loop calls the limiter with `(10, 25)`, `0x454edc` and `0x454596`). The vertical movement is added to the eye's height `[0x510bc0]` directly, clamped to -9600...19200 (`0x4b00`, `0xffffda80`): dragging up raises the eye (the target stays at height 0, so the camera also tilts). The step's eye is the table's eye of the campaign step, so a new step starts at angle 0.

### The battle view's window and lens (the executable)

* The engine's surface for the battle is **520 x 340** pixels (`0x40b4d0`: `[0x4fae94]` = 0x208, `[0x4fae98]` = 0x154; half that in the low-resolution mode), shown at **(60, 34)** (`[0x4faeb4]`, `[0x4faeb8]`). The focal length is the
  width times 10 / 13 (`0x403460`; the double at `0x4b1010`), **exactly 400**, so the vertical field of view is 2 atan(170 / 400) = **0.8035** (the guess of 0.8 was nearly right; the window was 58, 36, 524 x 336). The main map
  uses the same relation in its own 518 x 306 window at (65, 57) (`0x40b6b0` sets 259 x 153 at (65, 57) for the half-resolution surface).

### The opening screens (the executable)

* The first screen is the Glide driver's **3dfx splash** (the game's `ENG3DFX.DLL` imports `grSplash`; Glide loads `3DfxSpl.dll`, `3DfxSpl2.dll` or `3DfxSpl3.dll` for the card), **an animation**: a 3D scene of the logo that the DLL
  renders itself (a lit, extruded "3dfx" with an environment-mapped metal look and an orange swoosh) and hands to Glide as polygons and anti-aliased lines. Its resources: `ANIM` (978,550 bytes: two pictures, 74 meshes, a command
  stream of 90 frames at 30 a second) and `PLUG` (the 3dfx logo still, 44-byte header, 180 x 90 x 24 bit, bottom row first, BGR; it is not on the screen in the animation). **`SplashAnimation`** draws it: the file, the stream and the
  whole pipeline are written out in that file's comment, and checked against the DLL itself, which `tools/reverse/splash_emulator.py` runs in an x86 emulator with a recording Glide (`splash_port.py` is the Python
  form of the port): for all 90 frames every polygon, edge, shade and picture coordinate agrees, in the DLL's order. It plays 92 frames at 30 a second (the 90 of the stream and the last one twice), the first 32 under a black quad that
  fades out, then fades to black in 60 steps (`grBufferSwap(2)`: 30 a second): **5.07 s** in all. *Not read:* how the Voodoo would round the 16-bit colour (it dithers 4 x 4), how it mip-maps (these pictures are single level) and how wide
  its anti-aliased lines are (here one pixel); the screen is 640 x 480 with the origin at the lower left, as the DLL sets it. *Assumed:* the picture coordinates are in units of a 256-wide picture for the 128-wide picture too, and the swap
  interval of the fade-out is two vertical syncs at 60 Hz.
* Then **`Bluebyte.bmp`**, which the executable draws and then sleeps over (`Sleep(0x5dc)` = **1500 ms**, `0x44bcf1`), then `title.bmp` (`0x44bd06`). The mouse cursor calls around them (`0x45f270`) only switch the cursor shape.
  Nothing in the code shows a fade or a "press any key" text; the title waits for the player.

### The opening cut-scene and the others (the executable)

* **Soundtrack.** The audio is not in the animation files: every cut-scene has a **CD track** whose number the executable stores as the string `T,30` beside the folder's file names (`0x4cb770`-`0x4cbfb8`; the
  ogg files `music/TrackNN.ogg` stand for the CD tracks): `Seq_1` (the opening) **9**, `Seq_3` 10, `Seq_4` 11 (`Seq_5` has no track and goes on with it), `Dialog_02` 12, `_03` 13, `_07` 14, `_09` 15, `_14` 16, `_15` 17,
  `_16` 18, `Extro` 19. The tracks hold the music and the spoken dialogue together (the 3-7 s by which each outlasts its animation is the fade-out). The other programs: menus `2,3,4,5,6,7`, mission report `7,3,2`
  (`0x4cae2c`, in the mission-end code), credits `8` (`0x44c075`), mission control `5,4,2,5` (`0x4ca7b0`). The game used to leave the menu's track 2 playing under the opening.
* **Frame rate: 30.** At 25 frames a second the animations would run 3-18 s *longer* than their tracks; at 30 they run 3-7 s *shorter*, as an animation does that ends a little before its music. So the keys run
  at 30 a second (*inferred from the lengths; the constant was not found*). (The earlier 25 was a guess.)
* **Camera events.** An animation's text header holds events: `Focus N` (the lens) and **`Switch N` (the picture comes from the camera node `CamN`, from that frame on; before any, `Cam1`)**. The camera's own z axis is
  its up direction, which is why the opening's first walk is shot **on its side** (the soldiers' feet on the station's left wall: the ring's gravity) and the camera turns upright over the first 4 seconds. The
  exe also knows the event words `Fade`, `Soundstart` and `Soundstop`, none of which occurs in the data.
* **A cut-scene's set pieces draw one side of a polygon, its figures both.** The opening's shot 7 (the camera straight above the two soldiers, looking down) sits **above the tunnel's roof**: drawing both sides of the tunnel put the roof's picture right in front of the lens (a blurred close-up of material). Polygons are wound clockwise seen from their front (the renderer's frame, checked on that roof and the floor under the soldiers: `theTunnelRoofFacesAwayFromTheCameraAboveIt`), and with back faces not drawn the roof is gone from above and the soldiers show. **Figures must not get this:** their limbs are open sleeves (shot 4 showed the soldiers' arms hollow when culled), so only parts that do not hang off a biped bone are one-sided (vertex mode 5, discarded in the fragment function by `front_facing`); figures, the battle, the menus' backdrops and the viewer draw both sides. *(That the original is one-sided for set pieces is inferred from shot 7; the exe's rule was not read, and it is the same split as the chroma key below.)*
* **Why clockwise is the front (checked on the data).** For every polygon of `Seq_1` and `Seq_3` (about 15,000 in the objects that parse with the simple layout) the plane's stored normal and the polygon's winding (Newell normal on the stored vertex order) are exactly opposite when the plane id is positive and equal when it is negative, none the other way: so the **sign of the plane id says on which side of the stored normal the front lies, and the vertices always run clockwise seen from the front**. Culling by winding is the same test the engine can make from the plane id.
* **The opening's alien (shot 5) is not broken, the model is coarse.** Its 21 parts have 5 to 15 vertices and 3 to 14 polygons each (a thigh: 8 vertices, 7 polygons; the file says so in its own polygon count), several are open sleeves (an odd sum of polygon sides cannot close), and neighbouring parts end 15-60 units apart in the bind pose, the same as posed (`frame 30`), so the animation puts them where the skeleton does. Culling changes nothing visible there. Everything in the cut-scene objects is untinted (colour word 0 on 5,253 of 5,334 polygons; only barrels, window panels and the braid carry a colour), so any shading of them is ours: *whether the original lights them is not known*.
* **A figure's black is see-through, where it is a cut-out** (from a screenshot of the real shot 5, then the Glide driver and `Eng3d.dll`). The alien's picture, `al040000`, is an atlas: the claws, arms, head and the gun sit on pure black (53% of its pixels are exactly 0 after decoding), and in the real picture the black between the claws shows what lies behind. `ENG3DFX.DLL` sets the Glide **chroma key to 0** in one of its state setters (`0x4029c0`: `grChromakeyMode(1)`, `grChromakeyValue(0)`; `0x4029d4` turns it off). **Which polygons use it is the polygon's type word** (the `kind` of the records): `draw_objects` (`Eng3d.dll` `0x40508c`) calls `[table + kind]` with four tables (one per shading class, 16 entries each, entry = `kind / 4`): 0 flat, 4 Gouraud, 8 textured, 12 transparent flat, **16 perspective textured**, **20 masked textured** (`MT_text_mask_*`, chroma key), 24 transparent textured, 28 additive (`alpha_plus`), 32 `alpha_minus`, 36 environment mapped, 40 box. Kind 20 is in the data (effect sprites `fx_1`, `fx_3`, the debris `A_*DEBI*`, a few characters) and 28 for the flames and flashes. **But the alien's and the soldiers' polygons are all kind 16**, with the same colour word, plane data, object header and picture header: nothing in the files tells the alien's claws from the soldiers' sleeves, so what makes the claws see-through in the real game was **not found** (a guess: a Glide-side rule for plain textured polygons that the software renderer lacks; the screenshot is from hardware-filtered output). The stand-in used: every part that hangs off a biped bone (an ancestor `Bip...`) is keyed (set pieces are not: the tunnel's pictures hold plenty of black), but **only where the black is a region, not a detail**: a black texel is see-through when at least 7 of 8 taps three texels round it are black too (a gap in the atlas, the background of the claws), so the soldiers' black stitching and shading stay (keying every black texel punched holes in their sleeves).
* **The planet is unlit.** `MODEL_*_PLANET` (the opening's station shot, the Extro) is one picture on a 167-vertex ball of 144 polygons whose colour word is 0 (untinted). Lit per polygon (the stand-in light of the other objects) every facet shows as a tile and the ball looks cut; drawn as the picture alone it is round and seamless, as in the original. (*The original's own shading of it was not read, only that the colour words are 0.*)


## Box items, the explosion pack and the batteries (the executable)

* **Batteries (code 41) are only a mission objective.** `ExecuteUse` case 14 shows message `EB`, clears the box and sets no flag. Only `_C_148` has one, at (19, 12); its script reads the cell with `GetActPt` ("Akku gefunden") beside the three levers and wins when all are 0 (a test pins it).
* **The explosion pack (code 42, `+0x2a`) destroys alien entry points.** A cell of code **70** (the tubes `OpenTube` opens) is a hand-cursor target for a soldier who carries the pack (`0x47b410`: the cell holds no unit) and, used, becomes **71** (`ExecuteUse` case 16 at `0x46e0bf`), a fire object stands on the cell (`0x42f840` with kind 6: the model `A_FIRE1.3DI`, a scene object at the position of the cell's own object record moved by a random -300...300 along x and y; it stands still, the per-frame loop only turns kinds 1-5). The "160" in `ExecuteUse` is the height argument `cell height - 160`, which `0x42f840` only compares with the cell's own (it gives up when they differ by 1,600 or more): the ground does not sink, the game plays `explosion2.wav` with a fire explosion and draws until the effect is gone (the `aPlayDestryoEntrypointSequence` at `0x416cf0`), and the script's `Use` handler runs with 71. The pack is **not** used up, and the use costs one action point like any use. The "destroy the entry points" missions (`_C_110`-`113`, `_C_152`, `_O_053`...) read 71 with `GetActPt`; a test wins `_C_110` that way. Packs lie in boxes in `_C_150` and `_O_053`.
* **Props: the boxes, their models and their turns are in the level file (read from the executable).** The game creates up to 150 *props* (66-byte records, `0x404e30`; `0x404c70` indexes them, `0x406f20` finds the one nearest a position) when it loads the map; they are the table of 150 x 66 bytes directly in front of the per-cell table at the end of every `.lev`. Fields: +0x40 the world letter ('E'), +0x41 the object number (the model `L<number>EX00` from 100 on: **101 supply crate, 115 and 116 ammunition boxes**, 100 a door...), +0x10/+0x14/+0x18 the position (3,200 a cell; z the model's origin), +0x20/+0x22/+0x24 the turns about x, y and the vertical, **4096 to a turn**, and +0x26...+0x36 the angles of the model's parts (set to 0 on creation). Checked on every shipped map: a box of code 12 has an ammunition box (115 in 144 cases, 116 in 10) and every other box code a supply crate; `_C_126` ("Residential Area #1", location 77) has seven crates on the ring of box cells round the victory marker (code 81), turned along the ring to within the designer's hand, which is the picture of the screenshots (a test pins both). 37 crates and 2 ammunition boxes stand on cells that are not boxes (scenery); some cells carry two or more props (stacks).
* **The prop table is the scenery of every map, and the whole ground of worlds E and F** (11,619 props over the 153 missions, about 76 a map; every record has x and y a multiple of 3,200, no tilt, only the yaw word). Models: `L<number>E<world letter>00` below 100 (`L011EE00` is a 38,000-wide floor, `L022EE00` a 12-cell wall, `L070EE00` a 198,000-long beam, `L096EE00` a backdrop of 2.3 million), `L<number>EX00` from 100. In an A-D world the props sit on the 3DW ground and agree with what the cells' numbers gave (pipes and walls coincide, the props add the wall consoles, the hatches and some crates); in E and F they replace the cell blocks (`Battlefield.propScenery`; `INCUBATION_NOPROPS=1` draws the old way). Doors (models with moving parts) are drawn shut or open by the terrain of their cell (`propDoorMesh`); crates and ammunition boxes by `overlay`. Polygons above 9,600 (roofs) are left out, as for the scenes. Props with `z` 0 on a multi-level hall (`_C_118`) stand on the floor found under their cell.
* **Opening the lid (read).** `ExecuteUse` calls `0x410780`, which finds the prop at the box (`0x406f20`, within 5,000 of the cell's position), adds 20 to its word +0x26 twenty times (one per draw) and never turns it back. The prop record's nine angle words are three triples, the object's own (+0x20, +0x22, +0x24: about x, y and the vertical) and those of its first and second moving part (+0x26..+0x2a, +0x2c..+0x30; the doors turn +0x2a and +0x30, the third angle of two leaves, the tube hatches +0x26 and +0x2c, the first angle of two halves); so the box's lid turns **400 of 4096 (35 degrees) about its x axis**. **The lid is the model's last block of vertices**: its coordinates are relative to its own origin, a corner of its underside, and the record just before the end of the model file (`s32 x, y, z, first vertex, count, 0`) gives where that origin lies in the object: the supply crate's lid at (-1360, 640, 1280) (first vertex 8), the ammunition boxes' at (0, 560, 1360) (first vertex 24 and 40; their other blocks, stacked slabs twisted 15 degrees, are the body). Only these two models and a few others (`A_PANEL`, `L004ED00`, `L081EE00`, `L050EI00`) have such a record. **Which way is up:** the matrix routine (`_E3D_init_matrix_RzRxRy`, ordinal 13, which `0x42c900` calls with the three angle words and 0x800 added to the third), run in the Eng3d emulator with its sine table filled in, gives for 1024 (a quarter turn) about x `[[1,0,0],[0,0,-1],[0,1,0]]` and about the vertical `[[0,-1,0],[1,0,0],[0,0,1]]`; the crates' turns of `_C_126` only fit the ring if a model's x axis lands on `(cos t, -sin t)` in map (x, y), which is the matrix applied to a row vector (v . M); then a positive first angle takes a point at y < 0 of the lid (its far side from the hinge) to `z = L sin(a)`: **up**. The lid is drawn so, turned 35 degrees, shut for a box not yet opened.
* **Box cells are floor.** The cell carries the crate's height (the word of the cell, e.g. the prop's z plus 239 for a closed crate), which the old stand-in drew as dark blocks; a box cell now takes its neighbours' floor and no block, and the crate stands on it.


### Weapon modes and area weapons (from the executable, run in an emulator)

* **The weapon-mode button** (third icon of the unit panel; `0x473250` action 5 calls `0x47a8c0`): the unit's weapon byte (+0x3f) becomes `table[weapon]`, a table of weapon records (67 bytes from `0x51b2c0`) whose byte +0x3d is the second
  number after the sound name in `SetWeaponInfo2` (the "Weapon Toggle" column of `Info.lcl`): **6 <-> 41, 7 <-> 40, 8 <-> 42, 9 <-> 43, 10 <-> 45, 11 <-> 44, 13 <-> 46, 14 <-> 47**, every other weapon itself. It costs no action points and keeps the
  ammunition and the heat. The per-turn code (`0x478320`) puts a weapon of 20 or more back on its toggle, so a second mode lasts one turn (and cools by two for 41 like 6 and 4).
* **Who a shot reaches** (`0x46aa10(weapon, tx, ty, shooter x, shooter y, facing)`, called by the attack function `0x46b458` before its loop over the list): a switch on the weapon id fills a list of cells with a *kind* by `0x42f7d0`;
  every unit on a listed cell then rolls its own hit (the aimed unit with the shot's chance, the others with `0x46a270`'s, or the weapon's accuracy when no line exists). I ran the function in Unicorn for every weapon (`tools/reverse/area_emulator.py`).
  Kinds: **0x50** the weapon's damage, **0x51** 70 per cent of it (`(70 d + 1) / 100`), 0x52 half, 0x53 100, **0x54** none but a sure hit, **0x55** none, a sure hit that **paralyses** (`0x46cc80`: state 5, action points 0) unless a damage absorber is up (it
  loses a point instead). Results: a single cell at 0x50 for 0-4, 6, 10, 14-16, 20, 21, 23-25, 27, 29-32, 46 and 47; **7 Flame Thrower** one cell at 0x51; **8 Mine Thrower, 12 Combot weapon, 26 Spike Gun, 36 ParaBomb** the aim at 0x50 and its eight neighbours at 0x51;
  **40 Flame Thrower B** the 3 x 3 block, all 0x51; **42** the aim at 0x51; **43 Plasma Gun B** the aim at 0x54; **45 High Energy Laser B** the aim at 0x55; **13 Enhanced Mine Thrower** eighteen random cells within two of the aim at 0x50 (`rand(-2, 5)` twice each) and the aim at 0x51;
  **17 and 22 (Spidy, Spores)** the shooter's own cell at 0x50 and every neighbour holding a unit (not a barrel: owner 252) at 0x51 (a large unit at its own cell); **9 Plasma Gun** every unit within 4 of the aim, in sight of the shooter and in the three directions ahead of him;
  **11 Multi-target Destroyer** the same without the sight test; **44** every unit nearer than 4 to the aim from any side; **5 Heavy Machine Gun and 41 Rapid Fire B** a sweep: units within 1 of the aim (2 if the shooter is more than 2 away, 3 beyond 5) lying exactly along
  the line of fire. The ids 18, 19, 28, 33-35 and 37-39 log an error (no area). The direction rule (`0x46a760`, measured on every vector): along an axis when the slope is under 1/2 or over 3/2, diagonal in between (`Facing.nearest`; the earlier rounding to 45 degrees was wrong at the edges).
* **The Mega Laser's second mode (47)** sets the heat to the limit before the shot (`0x46b5df`) and, after a hit, **takes over** a survivor whose absorber is spent (`0x46bdad`: its owner byte becomes the shooter's, its action points are refilled).
  **Mines and the shield are in the executable** (corrected: an earlier search for code that lays them found none because it looked for the weapons, not the cells). The cells carry a *ground object state* (byte +0x10 of the 23-byte cell record, 0xff none; +0xf is the object's slot, +0xe a phase; the cell initialiser `0x42ecdf` clears them; a loader `0x4079d0` rebuilds the objects of every cell whose state is 1, 2 or 3 after a load): **1 fire, 2 a mine** (`A_MINE.3DI`, `0x42fa70`, on a free cell of terrain class 0, 1, 6 or 8), **3 a shield** (`A_SHILD.3DI`, `0x42fb90`; the Plasma Gun's second mode, impact `0x40d604`, with spark blobs `0x4294e0`).
  * **Laying:** the script command `ParaBombs (x1, y1, x2, y2, frames, camera, ...)` (`0x442270` -> `0x470790`; used in `_C_110` on turns 2 and 3 with (4,5,8,11,20,0) and (8,10,8,4,20,0), in `_C_111` with (15,17,12,12,20,0)) turns the camera to the middle of the rectangle for `frames` draws (`0x4160f0`), then makes **60 tries** at `rand(x1, x2)`, `rand(y1, y2)`, laying a mine on each cell with no unit (`[cell + 7]` = 0xffff) and no ground object (`+0x10` = 0xff). No map file holds mines: they exist only after the script has dropped them.
  * **Stepping:** every step of a walk (`0x46d8a0`) checks the cell: a mine goes (object and state removed), `ExecuteBomb` (`0x4702c0`) plays and the walk ends there. The blast is weapon 36 `ParaBomb`'s strike (`0x46aa10`, 0x24: the cell and its eight neighbours) and every unit on a marked cell takes **30** through the damage roll `0x46c960` (zero on a shielded cell; a unit of special 12 such as a barrel is simply killed); nobody gets experience (attacker 0xff). `GameState.detonate`.
  * **Who steps:** the move map (`0x430ceb`) closes a mine cell to every unit **except the computer's** (`unit +0x45` is the owner byte, 0xff for the computer): the soldiers cannot walk onto a mine, the aliens do (and die). The jet pack does not help: the jump's target routine (`0x430ee0`) clears every cell with a mine or a fire (`[cell+0x10]` 1 or 2) as well, so nobody lands on one (corrected: an earlier note said the jet pack's landing was the only way onto a mine).
  * **Shooting a mine:** a cell with a mine and no unit is a valid target like a unit (`0x418bfc`, `0x46ea2b`; the pointer takes sprite 0x25 over it instead of 0x24, `0x40be23`); the shot (`0x46dd0e` -> `PlayDestroyMineSequence` `0x46db80`, `0x416de0`, `mine.wav`) takes the mine away **without a blast**. `GameState.mineTargets` / `destroyMine`, the reticle `mp.LIB` 47 over the cell.
  * **Shield:** one cell (not the 5 x 5 guessed before): a unit on it takes no damage from a shot (`0x46bbf8`) or a blast (`0x4703cc`), and the shield goes when that unit fires (`0x46d374` in the weapon's explosion animation `0x46d2f0`). No expiry was found. *The manual's rest* (revitalising the soldier on it, and that he cannot move) is kept; the executable shows neither.
  *Not found:* what lays a mine from the Mine Thrower (42) and what the Spider (46) does (their strike has no damage; the spider unit type 24 occurs only in the skirmish maps `_O_058` and `_S_070`, two each). **From the manual** (`Placements.swift`, `GameState.place`): the Mine Thrower's mode B lays a mine of its side that does the Mine's damage (weapon 37, 5) to the first enemy that steps on it, the Enhanced Mine Thrower's mode B makes a Spider unit (type 24: 10 points, 1 hit point, the Explosives weapon 17, which blows its carrier up with its target) that the squad controls from the next turn. *Not modelled:* the burning cells (state 1: flame marks block every unit's move map, `0x430cd5`).

### The alien AI: what was read, what was not

* **Frame** (`AISystemControl`, `0x409940(player, callback)`): for each of two passes, an inner counter 0...5 (the *range class*), then every living unit of the player with action points left, a switch on its order byte (+0x47, eleven orders; +0x48 a countdown, +0x49/+0x4a the
  order it takes when the countdown is over, `0x40a6e0`) runs a short sequence of the helpers below, and the whole sweep repeats while any unit still had something to do. A unit with no action points left calls the interface's callback (the progress bar of the computer's move).
* **Attack step** (`0x40a440(unit, mode 8 or 9 + group, 0)`, called again until it returns 0): needs the weapon's action points (`+0x51b2fc`); builds the attack map (`0x42ff30`, default case read) and takes the list entry with the highest *kind*, kinds 0x1e...0x22 being **the class of the chance to hit that unit**
  (up to 20, 50, 70, 90, above; only targets with a chance above 0 and below 254, only visible ones, never type 0x3d or 0x23), the last entry among equals; mode 9 also requires the target's group (+0x4e). It turns to the target (`0x46b450`), pays the weapon's action points, sets state 4 and attacks (`0x46cca0`).
  For the Mega Laser's second mode (47) the map excludes targets with 4 or more hit points, and for 45 (the paralysing laser) ones of a kind it cannot hold. **Implemented now: this choice** (`GameState.chanceClass`; before, the best chance and then the fewest hit points).
* **Move step** (`0x40a750(unit, range class 0...5, goal kind, ...)`): temporarily sets the action points to 2 x, 30, 50, 100 or 250 (a move budget in action points) for the class, builds the move map with it (`0x430a40`), scans the list for a goal of the given kind (an enemy of a group, a door cell (code 31), a free cell by its cost, ...; evaluators `0x40b000`, `0x40b040`, `0x40b080`),
  walks there and restores the points. The orders combine these steps with the pass and the range class (for example: attack, move with class 2, attack again, defend `0x40a710`, end the unit's turn `0x40b380`); a unit beside a closed door (cell code 31) opens it (`0x40a600`).
  *Read afterwards:* the orders' sequences, the goal kinds, the move step's selection, the move map and the walk (below, "The move map").

* **The orders** (`0x409940`, class `c` = the range class 0...5, argument `a` = byte +0x48; *attack loop* = the attack step repeated until it returns 0, *tail* = end the unit's turn if the move or attack step set its flag +0x39):
  **0 hunts**: attack loop, then move goal 2 with class `c` for `c` 0...2 followed by the attack loop again, goal 3 for class 3, goal 2 for class 4, goal 1 for class 5, tail. **10 (berserk)** is the same with goal 2 always. **9 (124 aliens in the campaign)** looks for cover: classes 0...3 only. A melee unit (maximum range 1) with 2 points first goes for an enemy with the points less 2 (goal 2, class 0), attacks and ends its turn. A unit in an enemy's line of fire (a hit chance on its cell, `0x42ff30`
  of every enemy with 10 points more, weapons 8, 13, 42, 46 left out) with fewer than 3 hit points flees (goal 10, class 2), attacks and takes up its defence; with more it attacks, flees (class 3), attacks and defends. A unit that is not exposed goes to a closed door (goal 11), opens one beside it (`0x40a600`: 2 points, uses it for one), attacks and
  throws `rnd(0, 20)`: above 10 a ranged unit defends and a melee one flees (class 2) and attacks; otherwise a ranged unit goes for an enemy with 50 points (class 3, the points less 2) and defends, a melee one flees and attacks. Everything ends the unit's turn. **Goal 10** (`0x40b0d0`) scores each cell of the move map by 1.5 times the truncated distance to the *farthest* enemy, plus one for each
  of the eight neighbours that is a wall (terrain 2), plus 5 for leaving the unit's row or column and 10 for both; the highest score wins (the first among equals). **1, 2**: move goal 6 (the cell whose code is `a`), attack loop, tail. **3**: attack loop, move goal 7 (a unit of group `a`), tail. **4**: when no unit of group `a` lives (`0x40b210`) take the alert order, else the attack loop for the group (mode 9), move goal 7, the attack loop again; class 5: attack loop, goal 1.
  **5**: class 0 attack loop, move goal 2, attack loop; class 1 the count (`0x40a6e0`): at 0 the alert order (+0x49/+0x4a) is taken, else `a` falls by one and the unit's points go to 0. **6**: class 0 as 5; class 1 wakes the unit's group when any unit of another owner is within `a` cells (`0x40b250`). **7 holds**: attack loop (classes 0...4), defend in class 5 (`0x40a710`: weapon types 1 and 4 only), then the points go to 0 if it acted. **8** waits.
  The frame runs twice: the first pass only for units whose weapon's maximum range (`0x51b2ef`) is above 1, the second for all; each pass runs the classes 0...5, each class sweeping the units again while one has used its points up.
* **The move map** (`0x430a40(unit, passFriends, &out)`, the player's move numbers use the same call from `0x472ada`; `MoveMap.swift`). Read completely: the unit's cell gets its points (a byte; class 1 doubles them *as a byte*), then at most that many **waves** run, each offering the four
  orthogonal neighbours of every cell of the last wave (`0x4308c0` with its diagonal flag 0, so directions 4...7 are never used; order `(x,y+1)`, `(x-1,y)`, `(x,y-1)`, `(x+1,y)`). A neighbour is entered if its byte +0xc (the points left) is still **0**, the cell it comes from has *more* than
  the neighbour's delay (`[0x4feb81 + 23 * terrain class]`, the `Info.lcl` terrain delay), and the neighbour is free (a living unit blocks; with `passFriends`, which only the 30-point class sets, a unit of the same owner does not), its height differs from the source's by less than 2 x 1600 (`|d| / 1600 > 1` blocks;
  the height is the cell's object word, +1), flag +0x10 is not 1 or 2 (target marks), and for a large unit (size byte +0x74 = 1) the cell and its eight neighbours are free, class 0 or 1, same height (`0x47a410`). It then holds *points - delay - 1*, is marked type 10 and joins the next wave (at most 2,000 entries).
  Consequences: a diagonal cell is two steps away (the manual's "diagonal costs 2"); the **first wave to reach a cell keeps it**, so a longer way round over cheaper cells does not improve it; a cell left with 0 counts as unvisited and can be entered again. Ladder cells (class 8) next to each other skip the height rule and add the unit's
  movement allowance less one (`0x430d22`; `0x475160` is the allowance itself: the type's movement points, +1 Servo System, -1 Heavy Armour, 1 or 2 at fighting strength 0 or 1, which the project calls `maxActionPoints`; so a climb from rung cell to rung cell costs all of a soldier's points, and the walk then charges only the step and the cell's delay). Units of special 1 or 14 get no map. `0x430ee0` then adds the red-0 jump targets (type 60) for the jet pack and the bouncing alien (special 15): read (`GameState.jumpTargets`).
* **The path and the walk.** `0x4305e0(x, y, goalX, goalY, &blocked, &steps)` goes back from the goal: it marks the cell 100 and takes, among the **eight** neighbours in the order 0...7 (a diagonal only if both corner cells are free of units and not walls, `0x4303e0` -> `0x479c60`), the one with the most points left
  (16 times them, a diagonal one less one; a neighbour must have at least the current value, later directions win ties), until it stands on the unit's cell (300 steps at most); `blocked` counts the cells of another unit on the way; then every other cell is reset. The AI does not walk a path with `blocked` above 0 and does not
  move at all when the path has 0 steps. The walk (`0x46e220`) takes a step only while the points left are at least its weight (1, a diagonal 2), pays the weight **plus the delay of the cell entered**, and stops when the points are 0 or less; the total is subtracted from the unit's points (to 0 if it is more, `0x40ac97`).
* **The move step** (`0x40a750(unit, goal, a, class)`): the budget of the class is the unit's points, twice them, 30, 50, 100 or 250; the move map lists the cells within it; the cells are scanned in order (row by row) for the goal: **2** (evaluator `0x40b000`) a unit of another owner whose type's species byte (+0x72) is not 2 (unorganic), **12** the same and not in state 1 (`0x40b040`), **1 and 3** a living unit of the same owner of species 1 (an alien) other than itself (`0x40b080`, with the points limits 0, 2 and 255 tried one after the other: any), **7** a unit whose group is `a`, **6** a free cell whose code (byte +0xb) is `a`, **11** a closed door (code 31).
  For a unit the best standing cell is searched among its eight neighbours in the executable's direction order (`0x40adc0`: the cell with the most of the budget left, the first among equals; its own cell, when it is beside the target, counts as the whole budget); the walk then takes the path as far as the real points go. A unit already on the best cell (beside its target) does not move: the path has 0 steps and the step returns at `0x40abac` with its points untouched (an earlier reading, "loses all its points", was wrong: `0x40ac97` is the payment after a walk). The flag +0x39 is then set (3) and `0x46cca0` runs (the defending soldiers' fire).
  So a hunter (order 0) acts from the start of the mission whatever the distance: class 0 only for an enemy within its points, class 1 within twice, 2 within 30 ... and class 5 within 250, walking its points toward it. In the first mission 1 of the 10 aliens has order 0 (the single awake alien of the overview screenshot) and 9 have 8.
* **Implemented now** (`ComputerTurn.swift`): all of this except what is marked approximate; the stand-in (`alertDistance` 12, one shot a turn) is gone. The attack step repeats (a claw costs one point: a six-point alien strikes six times a turn, as the executable's loop does).

### The options bar at the bottom edge (a screenshot, then the executable)

* **Eight option buttons appear at the bottom left of every window while the pointer is in the bottom 30 pixels** (`0x460d30` draws them and the tooltip, `0x460700` tests the pointer: y >= 450, x from 11, 35 pixels a button; a click goes to the button, not to the window). Button i is the `options.LIB` sprite
  for its setting at x = 10 + 35 i, y = 450: **0 speaker position** (`[0x5129d8]` 1 or -1: sprites 6, 7: the "L R" icon), **1 music volume** (`[0x5129dc]` 0, 10000, 25000, 50000: 2...5), **2 effects volume** (`[0x5129e4]` -10000, -1024, -512, 0: 8...11), **3 speech volume**
  (`[0x5129ec]`, the same: 19...22), **4 cursor and animation level** (`[0x5129f8]` 1...3: 12...14), **5 Enemy Move** (`[0x5129f4]`: 15 on, 16 off), **6 animation resolution** (`[0x5129fc]` 1, 2: the HI / LO icons 17, 18) and **7 difficulty** (`[0x5129f0]` 0...2: skulls 23...25).
  Tooltips `Txtmod_h` 50, 51, 52, 57, 55, 54, 56, 58 (in that order of buttons), drawn at the button's left edge just above the bar (moved left to fit the screen). The sprite 26 is drawn over a button the game state disables (`0x437540`, `0x461e80`, `0x42e8a0`; *not decoded here: all answer*).
  Implemented now (`OptionsBar`): the icons and tooltips (compared with a screenshot), the music and effects steps (as is x 0, 0.5, 1, 1.5), Enemy Move, the difficulty (0, 2, 1 order) in the battle; the speaker position, speech, cursor level and resolution keep only their value. *The defaults and the exact volumes were not read.*
* **The item list marks what the soldier carries** (a screenshot): the weapon's (or item's) name stands between asterisks in red.
* **Tooltips beside the pointer in the upgrade menu** (reported from the real game): `Txtmod_b` 160-165 name the six skill icons, 166 "Squad information" (the figures at the top), 167 "Item to purchase" (the right window), 168 "Soldier profile" (the plate), 169 "Soldier's weapon information", 170 "Inventory",
  171 "Action points" (the blue badge), 172 "Total skill points, skill points available and commendations" and 173 "Unit to upgrade" (the left window). The areas, the position and the box are the executable's (next section).

## Upgrade menu: tooltips and turning (from the executable, `0x4543a0`)

The menu's per-frame function (`0x4543a0`, called through `0x454390`) holds the pointer tests of the tooltips (`0x454760`): text `160 + index`, a later test overriding an earlier one, bounds exclusive. Skill icons x 336-372, y 106-342 in rows of 42; 166 x 67-581 y 56-78; 167 x 406-566 y 94-362; 168 x 64-130 y 91-150; 169 x 64-171 y 273-351; 170 x 173-231 y 273-347; 171 x 239-269 y 279-324; 172 x 271-313 y 279-359; 173 x 71-329 y 151-276. The text stands at the pointer's x (ending at 636 when it would pass 640), its box 15 high ending 2 above the pointer, the box darkened to half (`0x463f00`).

The loop is held to 25 passes a second (`0x47f2e0(10, 25)`: minimum and maximum rate). The soldier prop is turned by `SetPropRotation(prop, 0, 0, -20 * counter)` (4096 to the turn) once a pass: 0.77 rad/s. The item shows frame `counter / 2` of its 30 frames (the library header's second field is the count): 12.5 frames a second, 2.4 s a turn.

## Unit Menu (`Menu_b.lcl` `SelectUnits`, from a screenshot)

"Select Unit" in the upgrade menu opens the **Unit Menu**, not the "Select Soldier" recruit window (that one, `Recruit`, is the mission control's): the script `SelectUnits` has the title (`Txtmod_b` 70), nine text rows (ids 0-8, texts 71-79, whose entries in the text file are placeholders) at x = 130, y = 70 + 30 i, width 240, the up and down arrows (`buttons.LIB` 30 and 32) at (425, 65) and (425, 98), the equipment points (83/84), "Grid positions on map" (87/88: a `?` in the screenshot) and "Units in squad" (89/90), and the go-back button (29, `Txtmod_b` 2); the recruit and undo buttons (27, 28) of the same script are not shown.
A row is the soldier's weapon picture (`uweapons.LIB`, centred at x = 110), his name (the squad's lead, Bratt, with a star after the name, as the user reads it; the one under the pointer white, the others green) and under it "Skills <points to spend>" and "Exp <n>". `UnitMenuScreen` draws it; a click on a soldier goes to the upgrade menu for him (reported from the real game). The experience a campaign starts with is 17 for Bratt and 12 for West and Maxon (reported); the skill points are 0, 0 and 1 (Maxon). *Assumed:* a won mission adds the experience each soldier earned to it. The item list now follows the chosen soldier too (it showed the first one's equipment).

**The campaign's soldiers at the start** (`CreateUnitPoolForCampaign` `0x478710`, read): the pool's three records are Bratt, West and Maxon in that order (`Txtmod_h` 60-62). Byte +0x17 is the experience (17, 12, 12: the Unit Menu's "Exp"), +0x18 the skill points in the code's units (Maxon 12 = one level, the others 0), the skills at +0x1a...+0x1f (Bratt light weapon 1 and leadership 2, West medical 2, Maxon heavy weapon 1) and the only
equipment is West's byte +0x30 = 1 (the medic kits group: the small one), which the Unit Menu shows beside his name. No weapon is set: all three carry the Light Combat Gun. The Unit Menu lists the soldiers in the squad's order, which in the real screenshot (a later state) was Bratt, Maxon, West.

**The upgrade places' backdrop is a still of a short flight** (the flight itself is played when the squad enters the place from the main map, `BackdropScene`: one picture per draw, 20 a second, on `plate_7` (the cut-scene window's plate, read: `0x417510` loads `GUI\plate_7.bmp` at `0x417580` and draws it on both buffers before the flight, in both campaigns; the flight's window is (65, 57, 518 x 306)); a mouse button or a key breaks it off (`0x40b6f0` takes WM_LBUTTONDOWN/UP, the other mouse buttons and WM_KEYDOWN/CHAR as the break), and then the picture on the screen at that moment, dimmed, stays behind the menus until the squad leaves the place; entering again plays it again. *Sound: none read.* Neither the flight routine (`0x417000`), the frame function it calls (`0x40b6f0`, with no window open) nor `0x417510` calls a sound primitive (`0x436b60` and its wrappers `0x4176c0`, `0x417710`, `0x417750`); the only ones reachable are the message window's closer (`0x43f130`, which returns at once when no window is open) and the GUI windows' hover click, so the music of the main map simply goes on.) (`PlayLocationAnimation_Upgrade` `0x417510` loads the map `upgrade_%d` (`0x4c1710`) of the place's own number, `CampaignTable.upgrade(n)`; every place 1-8 and 210-216 has its own map and its own `CreateCameraPath` points). Steps of the routine:
it gives every unit of player 0 in the map the animation file `P0_M2_000` (`0x4055e0` mode 4, the name string at `0x4c030c`: a march with the pennant; the map holds three red soldiers on cells (21,11), (20,12), (20,10) facing north in `upgrade_1`), sets the 3D surface
to 259 x 153 (`0x40b6b0`) and blits it double size into (65, 57, 518 x 306) (`0x40b670`), and runs the flight `0x417000`; then the menu loop (`0x41dec0`, `0x41e140`) keeps the last frame. The script's `InitMap` holds
`CreateCameraPath (0, 0, x, y, z)` once (what the camera looks at) and `CreateCameraPath (0, 1, x, y, z)` three or four times (the route; position units, 16 to a scene unit, 200 to a cell, x and y on the ground, z up). `GetCameraPath` (`0x4173e0`) returns the kind-0 point (and rewinds) or the next kind-1 point.
**The flight** (`UpgradeFlight`): `CreateCameraPath` (`0x416f14` for a route point, `0x416f9d` for the aim) stores **every coordinate shifted left by 4** (16 times the script's number: 3,200 to a cell, the renderer's world units), and the flight works in those units. The eye starts on the first route point and moves toward each next
one as a smoothed velocity (the direction `0x46d400`: the larger of x and y is 1, the climb is the height difference over the flat distance in eighths; speed 800, or toward the last point 800 x the Manhattan distance left over the distance at the start of that leg, ending when that is under 80; the velocity moves 1/n of the way to the wanted one,
n from 40 down to 5; a leg ends within 3,200, one cell, of the point on every axis) and `SetCamera(eye, target)` (`0x403560`) is called each frame (the frame function's limiter `0x47f2e0(10, 20)` makes that 20 a second). With the real points it takes 85 (place 4) to 242 (place 6) frames, 216 for `upgrade_1` (4 to 12 seconds). The routine
that opens the place then reads the camera back with `GetCamera` (`0x403780`) into `[0x510d2c...0x510d40]` (`0x45c885`...), and the menu's draw routine (`0x4559c0`-`0x455bfa`) re-applies it with `SetCamera`, draws the scene with `0x4032c0`, and halves the window's brightness twice (`0x463f00`: `(pixel & 0xf7de) >> 1` on a 565 picture). So the picture behind the item list and the Unit Menu is
**the still at the end of the flight**: `upgrade_1` ends at (110665, 57445, 24070), 34.6 cells east and 18 north, 7.5 cells up, looking down at the landed ship at (22.7, 32.7) with the squad marching, seen from behind, at the lower left (the third soldier is out of the frame). The port was checked against the executable's own routine run in an x86 emulator (`tools/reverse/flight_emulator.py`, the draw
and window calls stubbed, the points stored as `0x416f14` stores them): frame counts and end points of the six places agree **exactly**. The game runs its FPU at 53 bits: the C runtime's startup (`0x4ae921`, `0x4aec70`) calls `_controlfp(_PC_53, _MCW_PC)`, so the emulator is run with control word 0x27F (Unicorn's reset value 0x37F rounds at 64 bits and ends a few frames and 0.1 cell away on four of the six places), and the port's doubles round the same way.
The lens is read: the menu's draw routine gives `0x403460` the window's width and that makes the focal length 10/13 of it, as in the battle. *Animation speeds are read* (`0x4055e0`, one speed per mode: stand 2.0 with 100,000 repeats, move and fight 6.0 (`0x405b17`; the length in draws is the frames x 1/6, `0x405b26`), the fixed `P0_M2_000` 1.0 with 100,000 repeats (`0x405bde`...)): a speed is frames to a draw, so the march advances one frame for each of the flight's presents (`marchFrame`). *Assumed, not read:* that the animations start with the flight (read: `0x417636` sets them just before `0x417000`; accepted that the menu's later redraws do not matter). *Measured:* the exposure, **1.55**, on the white spike surfaces of a real Unit Menu screenshot (99th percentile 53, maximum 59 of 255; this renderer gives 55 and 61 at 1.6, 35 and 54 at the battle's 1.0, and scales linearly), one sample. The picture is drawn at the window's own 518 x 306 instead of 259 x 153 stretched by DirectDraw (the highest resolution, as the 3dfx mode gives the battle).

**Which place shows which picture** (`LocationHandling` `0x45c7d0`: the byte table at `0x45cf8c` indexed by place - 1 picks a jump-table entry at `0x45cf2c`, each of whose blocks pushes the map number for `0x417510`): places 1, 2, 4, 5, 7, 8 and 210-216 open `upgrade_<same number>`, **place 3 opens `upgrade_6` and place 6 opens `upgrade_3`**. Each of the 15 maps has its own scene, its own camera route and its own
player-0 soldiers (two or three, on different cells with their own facing byte +70: for example `upgrade_1` (21,11), (20,12), (20,10) facing 0; `upgrade_3` (27,39) facing 7 and (28,38) facing 2; `upgrade_6` three in a row on row 29 facing 3), and `upgrade_4` has six aliens (type 56, owner 255) beside them. So the picture differs from place to place (the flight's end, the squad's cells and the scene); nothing in the flight
or in the unit loop is random (the random calls of `0x41e140` and after belong to the effects system). The backdrop draws every map unit: the soldiers in `P0_M2_000`, the others in their standing animation.

**The bouncing alien (special 15, Ray'Coo, species 3, in 12 missions)**: `0x430a40` ends with `0x430ee0` for a unit with the jet pack on (+0x28 = 1) or of special 15 (`0x475380` gives the jump range 5, or 7 for special 15): every free plain cell (terrain 0, 1 or 8, type 1, not an action-point value 0x50...0x59, not marked) within that distance (`0x44ae10`, the Euclidean distance, truncated) becomes a record of type 0x3c (60), "jump here", with no points left (+0xc stays 0). The AI's cell picker `0x40adc0` takes a cell of type 10 *or 60*, but only one with more points left than the best so far (0 at the start; a large unit
may take an equal one), so a jump cell never wins for an ordinary unit and the jump call in the move step (`0x40abe6`, `0x46ef50`) is not reached: **the AI's Ray'Coo walks like the others**. The other caller of the jump (`0x472ff1`) is the player's click, i.e. the jet pack, which the game here still does not have.

**Facing codes** (a unit's byte +0x46, the map unit's +70): the numbering is that of the neighbour function `0x4308c0` (0 north = y + 1, 1 west, 2 south, 3 east, 4 south-east, 5 north-west, 6 north-east, 7 south-west): the walk `0x46e220` stores the direction index of each step in +0x46 (`0x46e75f`), and the map's starting codes use the same numbers (`upgrade_1`'s squad
faces 0, toward the ship in the north). `Facing.engineOrder` / `Facing(engineCode:)`; the map units now start facing their code (they all faced north before). Checked against the other tables: `0x46a6e0` turns a code into the model's yaw in 4096ths of a turn (0, 0xc00, 0x800, 0x400, 0x600, 0xe00, 0x200, 0xa00 for 0...7: north, west, south, east, south-east, north-west, north-east, south-west, clockwise from north), and `0x46a930` / `0x46a9a0` return the next code clockwise and counter-clockwise (0 -> 6 and 5, 1 -> 5 and ..., ...), which the damage code (`0x46cac8`...) uses for the rear arc: the attack direction equal to the defender's code or one of those two. That is the 45-degree arc `Combat` already uses, so nothing changes there.

**Idle animation** (the user's video: standing soldiers and aliens turn a little left and right and move their arms). The animation setter `0x4055e0(slot, unit, mode)` gives the *stand* mode (0) a repeat count of 100,000 (`0x405992`, `call [vtable + 0x44]`) and speed **2.0** (`0x40599c`, `call [vtable + 0x2c]`), so a standing figure plays its `S0` animation over and over; the move and fight modes (1-3) get speed 6.0 and the fixed march (mode 4, `P0_M2_000`) 1.0.
A speed is frames to a draw (the fights run 20 draws x 1.5 frames, `FigureStage.framesPerSecond`). The waiting battle draws through the interface routine `0x41a980`, which renders the scene (`0x417e10` -> `0x4032c0`) behind the limiter `0x47f2e0 (10, 30)`: 30 draws a second, so the stand animation runs at 60 frames a second (`FigureStage.idleFramesPerSecond`; `P0_S0_000` is 90 frames, 1.5 s a round, `PC_S0_000` 127). Nothing in the setter is random.
**The loop that drives it (read):** `WinMain`'s message pump (`0x44a38e`) calls `PeekMessage` and, when nothing is pending and `[0x523040]` is set, `0x44aae0`, which switches on the game state (`0x42e8a0`) and for the battle calls `0x41a980(1)`; its first act is the limiter `0x47f2e0(10, 30)` (a call that comes less than 1000/30 = 33 ms after the last waits out the rest, one later than 100 ms is the slow case that only resets the clock), so the battle draws **at most 30 times a second** and the stand animation advances 2.0 frames a draw: 60 frames a second at the cap (a slower machine draws less often). The stand mode has no random start (the setter has none); only the briefing's march (mode 4) starts at `rand(0, 10)` (`0x405bf2`, handed to the animation's set-position method `0x4a0f09`, which clamps it to the animation's length and stores it as the current frame), which `BriefingBackdrop.marchFrame` takes as its `start`. *Not read:* whether the setter is called again (and so the idle restarts at frame 0) when a figure's walk or fight ends, which would put figures out of phase; here all idles run from one clock.

**Reaction fire and defence** (`0x46cca0(actor)`, generic over the owners, run after every walk `0x472ee1`, jump `0x47304e` and **shot** `0x473224` of a soldier and after the aliens' own moves `0x40ac80` and shots `0x40a5ac`). Entering defence: `0x4753e0` allows it with **2 action points, ammunition, no status effect (+0x40) and the state byte +0x41 not yet 1, for a weapon of an odd type** (a projectile one; the steel weapons the AI's defend step `0x40a710` also lets through fail here); `0x478500` then sets +0x41 = 1 and gives the unit the next number of its owner's counter (`0x517f50`, one per owner, cleared by `0x4781c0` when a turn begins) in +0x59, and **both callers (`0x473341`, `0x40a744`) set the action points to 0**.
The reaction walks the defenders by +0x59 (1, 2, 3, ... up to the largest), and each unit of *another owner* with hit points, state 1, ammunition (+0x3d), heat (+0x3e) below the weapon's limit (`0x475340`: the table's byte, doubled by a Cooler, 255 for none) and a shot test `0x46a270` with a chance **above 0** and the actor in its arc fires once: `0x46b450` is the whole shot (animation, roll, damage) and neither asks for nor takes action points, and the defender's facing byte stays. The arc is `0x4790f0`: the direction from the defender to the actor by `0x46a760` (ratio of the offsets under 1/2: along the axis, over 3/2: along the other axis, between: diagonal; run in the emulator, `tools/reverse/dir_emulator.py`) must be the defender's facing or the next one either way (`0x46a930`, `0x46a9a0`); a defender for whom `0x46fad0` finds a living unit of its own owner with the **banner** (equipment 8, flag +0x29; the distance `0x44ae10` is the truncated Euclidean one, the defender itself counts) within 3 cells skips the arc and fires in every direction (`hasBannerNear`; the multiplayer branch counts any owner up to 4 instead of the same owner, not modelled). After the shot a defender with no ammunition or a weapon at its limit leaves defence (`0x4104a0`, +0x59 = 0); the others keep it and fire again at the next trigger. Defence ends when the owner's next turn starts.
Here: `GameState.reactionFire(against:)` does this for both sides, `defend` (soldiers) and `aiDefend` (aliens) share `enterDefence` (points to 0, the next number), `shoot(reaction: true)` takes no points and keeps the facing, and a soldier's `attack` and an alien's attack trigger it as the moves do. (The shot pays no points; the old soldiers' defence that took points per shot and fired several times in a row is gone.)

**The jet pack** (equipment 7, the record's flag byte +0x28; read from `0x430ee0`, `0x475380`, the click handler `0x471560`-`0x4716bb`, `0x472f10`, `0x46ef50`, the flight `0x411460`). A soldier carrying it with at least one action point has a jump range of 5 (`0x475380`; 7 for special 15). At the end of the move map `0x430ee0` turns every free cell within that range (the truncated Euclidean distance) that is of terrain class 0, 1 or 8, still of the plain type 1 (so not a cell of the walking map, which is type 10), not an action-point value 0x50...0x59 and not marked by the target overlay (flag +0x10 1 or 2) into a record of type 0x3c (60), drawn as `mp1` sprite 17, a red 0.
A press on such a cell sets the click state 3 (`0x471645`), the release calls `0x472f10(from, to)`, which has no facing: `0x46ef50` moves the unit to the cell (the occupancy, the position; `0x47a240`) with the flight `0x411460` and the unit's action points go to 0 (`0x473046`) and its flag +0x39 to 5, then the defenders' reaction fire `0x46cca0` runs, as after a walk. **The flight** `0x411460`: the camera is read (`0x403780`); the number of draws is the larger of |dx|, |dy| (world units) / 480 (`0x88888889`, shift 8), the unit moves that much in x and y a draw (the direction vector of `0x46d400` times 480.0, `0x4b11d8`), the height starts with an upward speed of 160 x half the draws plus the climb per draw and loses 160 a draw (a parabola
that peaks at about 5 cells of the 5-cell jump's height: 21,760 units; the unit lands where it left when the draws are odd), the model's position is set each draw (`0x4050a0`, 160 above the floor), the camera keeps its eye and looks at the unit (`0x403560`), a human unit plays `jump.wav` when it starts (`0x4632b0` at `0x411721`) and `drop.wav` on landing (`0x41189a`), a computer unit its own `S_ALI_<n>.wav`; the unit's final position is set exactly, **the jump sound is released at the landing** (`0x417750` -> `0x4370d0` releases the DirectSound buffer, which stops it: `jump.wav` is 2.9 s long and a 5-cell flight about 1.7 s, so it is cut off), then `drop.wav` (0.03 s) plays and the routine presents frames until the sound-busy flag `[0x4fe640]` (`0x42b4a0`) clears: a wait of one frame. `GameSounds` cuts the jump voice when `drop` plays.
Here (`JetPack.swift`, `FigureStage` `.jump`, the red zeros in `BattleScreen`): all of that except the aliens' own jump sounds (no alien jumps in the AI, see below) and the one-frame wait for `drop.wav`. **The facing:** the flight turns only the *figure*, once at take-off (`0x403aa0` gives the yaw of the direction exactly, not a multiple of 45 degrees, and a pitch; `0x4051e0` sets them, `0x41169f`); neither `0x46ef50`, `0x411460` nor the helpers they call write the unit's facing byte (+0x46), so the unit keeps its facing for the rules and `jump` leaves it unchanged. **The tilt** (`0x403aa0`, read): the yaw is `atan2(dx, dy)` of the straight line from take-off to landing, the pitch is the elevation of that same line (the vector turned by the yaw, `atan2(...) - 0x400`, a quarter turn less), so **0 for a jump between cells of the same height** and a few degrees (about 6 for one level, 1,600 units, over 5 cells) otherwise; both are set once before the loop, not per frame, and nothing in `0x46ef50` sets them back. Here the yaw is set at once and exactly; the pitch is not drawn (its sign was not worked out; the effect is under a few degrees). *Approximated:* the cell types: the executable's records carry other types only for the transient overlay marks, which a plain cell does not have when the soldier is selected.

**Equipment on the Unit Menu's rows** (`0x475a60(unit, surface, info, x, y, mode)` called by the row printer `0x459699`-`0x4599d8` with x = 300, y = the row's text line less 18 (96 + 30 row, so 78 + 30 row) and mode 1): for each equipment flag byte of the record that is 1 it draws a small picture of `Inv.LIB` (12 sprites: 0 and 1 the scanners, 2 target system, 3 and 10 other items, 4 servo system, 5 crowbar, 6 and 7 stimulants, **8 the small medic kit (flag +0x30), 9 the large one (+0x31)**, 11 the explosion pack),
anchored at (300 + 19 a, y + 15 b) where (a, b) is the item's own place in a grid (mode 0, the unit panel, uses steps of 18 and 18; mode 1, these rows, 19 and 15). A screenshot has West's small medic kit at about (319, 93) of its row, which is a = 1, b = 1. **All twelve places are now read** (the stack variables of the function in mode 1; the first value of a piece multiplies 15 and combines with the y argument, the second multiplies 19 and combines with x): a = across, b = down: scanners (0, 0), target system (1, 0), servo system (2, 0), the stimulants (3, 0), crowbar (4, 0), ammo pack (0, 1), the medic kits (1, 1), jet pack (2, 1), explosion pack (3, 1): five columns, two rows. The earlier table (servo 1, crowbar 2, jet pack and explosion pack elsewhere) was wrong for all but the target system and the medic kits.
The rows themselves (`0x459699`...): up to nine, from the soldier of index `[0x510bb0]`; the weapon's picture at x = 123 (`0x474150`), "Skills" (the record's +0x18 divided by 12) at x = 130 and "Exp" (+0x17) at x = 190 on the line y = 96 + 30 row, and two one-pixel lines 240 wide from x = 130 at y = 71 + 30 row (0x18e3) and 100 + 30 row (0x2945). The divider before the arrows is two one-pixel lines 298 long from (415, 62) and (416, 62) (0x632c and 0x2945; the user sees the first in the font's colour).
The 3D picture behind the lists is drawn in the window (65, 57, 518 x 306) and then halved twice (`0x455b86`...`0x455bea`, `0x463f00`).

**The main map's fires** (`CreateBGB (n, 7_fire, x, y, z, ...)`, four for each campaign map: `MainMapScreen.fireScripts`): each stands on the surface under its script position (a ray down from above it, the first surface at or below the script's height: the script's z is 270 to 900 units above the roof it burns on) and is drawn only when a ray from the eye to a point just above its foot meets none of the city's triangles (the sky left out; `nearestHit`), recomputed when the eye moves. **The flames are read** (`0x41df10`, `0x41e1a0`, `0x42a660`, `0x41f0ac`): `CreateBGB` makes a creator (position times 16, the script's *live* count as counter and reload, *random* as the range). Each tick a creator at counter 0 rolls `(int) rand(0, random)` and only a 0 lights it (one chance in `random`); it then counts down from `live` and makes **one flame puff a tick** (`Blob_CreateMainMapFire`, `0x42a660`: kind 3, row 0 and column 0 of `anim`, blob type 58, life 12, size 5, sideways speeds `rand(-48, 96)` twice, rising speed `rand(320, 160)`: 160 to 320 a tick). A type-58 puff (`0x41f0ac`) moves by its speed, grows one size step (160) a tick and shows column `7 - life / 2` once its life is under 9 (column 0 before): the orange puff of `anim` row 0, big to small. So a fire burns in bursts: `live` ticks (30, 20, 50, 30 ticks), then rests until the roll lights it again (about `random` ticks on average, 30-50). The puffs start at the script's own position (no ground search: the script's heights are just over the roofs) and are 3D sprites, so a building hides them; here each fire's column is tested by rays from the eye at five heights, and a puff is hidden where its height is blocked. *Assumed:* 25 ticks a second (the main map's frame limiter `0x454596` is `(10, 25)`; the blob tick runs from the 3D update `0x41e3d0`).

**Lighting: the engine shades the corners (Gouraud), not the faces** (`Eng3d.dll`, read for the cut-scenes' blocky look). The engine's polygon drawers are named `draw_gouraud_polygon`, `draw_shaded_texture_polygon` and `draw_perspective_texture_polygon_shaded`, with `gouraud_values`, `shade_table_ptr` and `transform_distance_shading` behind them. `transform_gouraud_vectors` (`0x410f7b`) takes a list of vectors (a count, then 4 words each), and for every one rotates it and computes `max(0, v . L) + 0x300` clamped to 0x3fff (a Q14 intensity: a little ambient light and a diffuse term) against **one global light vector** `L` (three words at `0x41a960` in the DLL's data): the lighting is a single directional light and per-corner values, interpolated across the polygon, which is why the original's surfaces look smooth where lighting each face with its plane's normal makes tiles. The object files carry only the planes' normals (`u16 k, k planes`), so `RenderMesh.append` gives every corner the mean of the normals of the planes that meet there (planes up to about 75 degrees apart; sharper turns, a crate's or a wall's edges, stay sharp), which the fragment shader then interpolates: the same for every object of every scene, in the battle, the menus and the cut-scenes alike. **The light vector is read:** the three values at `0x41a960`, `0x41a964` and `0x41a968` (dwords; only their low words are multiplied, `0x410fae`...) are **(0, -11585, 11585)**, Q14: the unit vector (0, -0.7071, 0.7071); nothing writes them (the only references are the three reads), so the engine has one constant light. The corner vectors are first rotated by `0x4115db` (the object's orientation: the product is taken in the engine's view space), so the light is **fixed relative to the camera**, not to the world (a headlight tilted 45 degrees); the intensity is `max(0, n . L) + 0x300` out of 0x4000. *Not settled:* the sign conventions of the engine's view axes (is +z away from or toward the eye, is +y down), which decide whether a floor seen from steeply above is bright or dark, so the stand-in shader keeps its world light until a screenshot of the original can fix it; and where the corner vectors come from (the table at `0x48cf48`). The four draw tables that `draw_objects` picks by a byte of each object (`0x41412c`) differ in the entries for every polygon kind, but their first lines are the same stream decoder: they are probably distance variants (`_E3D_change_distance_methode_switch_table` is exported), not lighting modes.

* **Gore pieces and the target plate** (corrections from play). The pieces `A_BLUT4.3DI` (type 17/43) and `A_SPLAT5.3DI` (type 18) of a kill are textured models: their polygons use material 12, the red blood splashes of the effect sheet (picture rectangles (147-255, 0-122) and (153-246, 149-252) of 256), drawn on black; they were drawn as flat red surfaces and are now drawn with their picture, black see-through (`clampsEdges` 2), and their pictures are pooled into the battle's texture array. The overlay had also put a **yellow plate under every alien the selected soldier could shoot** (`Battlefield.overlay`, from the first versions), which covered the floor's texture; the game draws only the 2D reticle (`mp.LIB` 43-47) there, so the plate is gone.

* **Mines: what triggers them, and the pointer.** The laying is the level script's: `ParaBombs` runs in the `NextTurn` handler, in `_C_110` on turn 2 (rectangle (4,5)-(8,11)) and turn 3 ((8,10)-(8,4)), in `_C_111` on turns 1 and 3 ((15,17)-(12,12)). Nothing else lays mines in the campaign. **There is no mine pointer**: `mouse.LIB` has 11 pictures (hand, hand pressed, eight scroll arrows, the magnifier), the battle uses the hand and the magnifier only (`0x45f030` is called with 0 or 10), and the one place that tells a mine cell from a plain one (`0x40be23`) picks the *firing animation* of the shooter (index 0x24, or 0x25 for a mine cell), not a picture. The hover marker over a mine is the unit-target reticle here (`mp.LIB` 43-47, 47 the sure hit), as over an alien.
* **Plasma graphics.** The Plasma Gun's second mode (43): the flash of `0x427810` (`A_PLSMA1.3DI`, 4200 wide, and two `A_BLIZ02/03.3DI` cards), then at the impact the shield `A_SHILD.3DI` (`0x42fb90`) and `Blob_CreatePlasmaBallImpact` (`0x4294e0`): **forty `A_FUNKE.3DI` sparks** (a model blob, type 24, life 60, rising speed `rand(200, 300)`, sideways `rand(-300, 600)`, 50 off the rising speed a tick), drawn here. A hit on a shielded unit has **no effect of its own** (the damage is just zero, `0x46bbf8`). The Plasma Gun A (9) makes `Blob_CreatePlasmaExplosion2` (`0x42af10`, once for every marked cell): a flat `A_PLSMA1` card (type 8, life 10), an `A_BLIZ01` card (type 8, life 20, random angles, 3 ticks late), `A_PARAB1` pieces (type 25) thrown up and a grey puff of the effect sheet (row 4, type 60); *not drawn yet*, nor are the flash cards of the second mode.
* **Burning cells** (`0x42f840`, `0x430cd5`): the Flame Thrower's mark calls it for the nine cells round the aim (`0x40d962`...: phase 4 for the aim, 3 for the others, the strike's height as a limit of 1600); a cell of terrain class 0, 1, 6 or 8 gets ground object state 1 (not when shielded; a mine or an older fire there is deleted first) and the model by phase (4 and up `A_FIRE1`, 2-3 `A_FIRE2`, 0-1 `A_FIRE3`). **The move map closes a cell in state 1 to every unit.** The explosion pack's fire on a destroyed entry point is the same call (phase 6). *No code that puts a fire out was found*, so here a fire burns for the rest of the mission (`GameState.fires`, `ignite`). `SetGroundFire` is something else: it scatters decorative smoke objects (`0x42fcb0`, in `_C_116`'s corridors) and blocks nothing.
* **The jump figure's tilt** is drawn: `FigureStage.Figure.pitch`, the elevation of the line from the floor at take-off to the floor at the landing, set once with the yaw; the engine's sign was not read, so a figure that flies up leans its head back (like a fall), which is what the executable's alignment with the flight line must give.
* **Spiders:** the unit type 24 (Spider, weapon 17 "Explosives", labelled "Spidy" in `Info.lcl`) is in no campaign map; the last level of the first campaign (`_C_118`) holds 31 Dec'Ther (type 52), whose weapon 22 "Spores" has the same blast at the unit's own cell and its neighbours.
* **The upgrade menu's turning item** is blitted by `0x447760` with the *first pixel of the picture* as the transparent colour (`cmp ah, byte [ebp + 0x20]`, loaded from the frame's first byte): the pictures of `item_w<n>.LIB` and `item_e<n>.LIB` have their background as index 1 or 15, never 0, so the grey rectangle was the background; `Canvas.draw(keyedOnCorner:)`.

### Unit voices and `LinkChrWithGroup` (the executable)

* **`LinkChrWithGroup(group, n)`** (`0x440cc0`) does **not** join anyone to a squad. It walks the 200 unit records and writes `n` into **record byte +0x55** of every living unit whose group (+0x4e) is `group`. That byte is the unit's **voice** (1...12; 0 = none), read only by the speech routine below. `_C_106` uses it right after inserting Dr. Reich: `LinkChrWithGroup(5, 4)` gives him voice 4. There is no command in the script language that changes a unit's owner; "freeing" a character is, as far as the data shows, either the character standing on the map as a player-1 unit from turn one, or `InsertUnit` with a human player (only Dr. Reich in `_C_106`).
* **The voice byte is part of the map's 91-byte unit record** (offset 85): Bratt 10, Major Rutherford 11, Chainsaw Steele 7, Dr. Reich 4, Casso/Lee/Wayne/Harvey 5, Knox 6, Simon 0...1, the map's placeholder "Human Soldier (1)" mostly 0. A freshly created unit gets 0 (`0x476344`); nothing else sets it except `LinkChrWithGroup`. *Not found:* how the recruit window's soldiers get a voice.
* **Voice -> files** (`0x47b660(x, y, kind)`; table at `0x47bc28`): the file is `Waves/Speech/<dir>/<prefix><cc><vv>.wav` (format `"%sSpeech\%s\%s%02d%02d.wav"`, cc the category 1...7, vv the variant from 1): voice 1 `mano` (dir 1), 2 `mano` (2), 3 `maco` (3), 4 `mami` (4), 5 `mara` (7), 6 `mrd` (9), 7 `feno` (A), 10 `brno` (6), 11 `Rrd` (5), 12 `spdy` (8, six files `spdy0000..0005`, picked at random 0...5, no category); 8 and 9 have no files. The player's types 20 (ComBot) and units of the computer never speak (`0x47b868`).
* **When:** only for a unit of the player whose turn it is (`[unit+0x45]` equal to the current player, `0x43b2c0`), and the previous voice is cut off first (`0x4370d0` stops the channel in `0x518350`). The `kind` the callers pass selects the category and how the variant comes (read again, with the callers' conditions):
  * **category 1 and 2, the soldier is selected** (kind 0 and 8): the **press** on a soldier of the player with action points left (`0x4714b0`, a soldier with none is not selected at all), and the select routine `0x471f00` (next soldier and the like) only while his action points are at least his movement allowance. **Category 1 when he has at least 3 hit points and 3 fire points, category 2 when he is under either.** Variants: category 1 a draw `0x4638e0(0, 6)` (0...5), category 2 a draw from `(0, 5)` (0...4);
  * **category 3, an order carried out** (kind 1, `0x471ad0`, the release of the button, a counter 0...5 shared by all soldiers): after the move the soldier stands on the clicked cell, and the line is said for the unit *on that cell*, if it belongs to the player and has action points left; with none the soldier is let go silently. (Done after an attack too, but then the cell holds the target: no line from an enemy.);
  * **category 4, a kill** (kind 2, `0x46c15e`, a counter 0...5 shared with category 7): the attack's loop over its targets (`0x46b9b2`...`0x46c04a`) sets a flag when a target has no hit points left (a destroyed object counts too: its type's kind 2) and the line, said by the attacker's cell, comes after the loop. A target that lives loses a fire point (`0x47b150`: 2 on a cell of kind 0x5c, otherwise 1 when a unit is attacking);
  * **category 5, an object used** (kind 9, a draw `(1, 6)`: 1...5): every working case of `ExecuteUse` (`0x46dc60`; thirteen calls: doors, switches, boxes, tubes);
  * kinds 3-5 name no category, 6 (category 5 with a 1...4 counter) and 7 (category 7) are never asked for: the files of categories 6 and 7 are not used by the executable.
  *The counters run 0, 1...5 and the draws 0...5, while the files start at variant 1 and stop at 3 or 4: a variant with no file is silent, which is the original's way. The categories' names (fit, hurt, order, kill, use) are from the callers' conditions, not from the recordings.*
* **Who gets which voice (read from `CreateUnitPoolForCampaign` `0x478710` and the unit creator `0x4789b0`):** the campaign's three starting soldiers are made with fixed voices, written into byte +0x55 of the first three pool records (`0x51f2f5`, `0x51f350`, `0x51f3ab`): **Bratt 10 (`brno`), West 3 (`maco`), Maxon 4 (`mami`)**. A recruit's voice is a random number `0x4638e0(1, 6)`, truncated: 1...5 (`0x478b36`). A map's own units carry theirs in the record.
* **The speech button** (the options bar's fourth, `[0x5129ec]`) is a four-step volume, not a switch: 0, -512, -1024, -10000 (DirectSound hundredths of a decibel; -10000 is silent), stepped 0 -> -10000 -> -1024 -> -512 -> 0 by a left click (`0x460c94`; the right click goes the other way). `0x47bb72` passes it as the volume of the play call.
* **Implemented now** (`Speech`, `PlaySession.speak`, `GameSounds.playSpeech`): the voices above (a recruit's from a hash of his name, so that it stays the same between missions without a roster field), the files and the counters as the code has them (a variant with no file is silent), `LinkChrWithGroup`, and the occasions of categories 1-5 as just described (selection by a click and by next soldier, an order after a move, a kill, an object used); the previous line is cut off; the speech step scales the volume (0, 0.31, 0.55, 1: the decibel values). *Not done:* the weapon-trouble texts and multiplayer. *Assumed:* that the draw `0x4638e0(a, b)` is a truncated uniform number in [a, b).
* **`ParaBombs`** takes six arguments in the executable (`0x442270` pushes `[0x50bef8]...[0x50bf0c]`); the scripts pass a seventh (1 on the first call, 0 on the second in `_C_110` and `_C_111`) that the executable never reads. The binary has no delayed bomb: the only cell states are 1 fire, 2 mine, 3 shield (the writes at `0x42fa4f`, `0x42fb7e`, `0x42fca4`), and a mine's phase byte (+0xe) is cleared at its creation (`0x42fad9`) and not counted up anywhere I found.

### The Nest, Heaters, poison and the weapon-trouble texts (the executable)

* **Campaign places 51-87 are `_C_100`...** (51 `_C_100`; 55 is `_C_105`, 58 is `_C_104`), with the names in `Campaign.lcl`: **067 "Heaters" is `_C_116`**, **069 "The Nest" is `_C_118`** (the last level of the first campaign), 056 "Find Dr. Reich" is `_C_106`, 057 "Escort Dr. Reich" `_C_107`, 070 "Rescue the Wounded Unit" `_C_119`. (`ParaBombs` occurs only in `_C_110` and `_C_111`, "Way to the Fort A" and "B".)
* **The Nest's spider** is the unit type **61 Norc'Yn** (1 of it at (26,19), on a poison cell; types 62 and 63 are the same name with 15 hit points): movement 0, 255 hit points, armour 255, special 14 (a unit that cannot move, as the move map has it), size 1 (large), weapon **20 "Claws"** (range 1, damage 2 in `Info.lcl`). *The acid it spits is not in the weapon table: the shot's picture and what it does were not found.*
* **Poison cells (terrain class 6)** are handled by `ExecutePoision` (`0x4706a0(player)`, the assertion name `aExecutePoision`): for every cell whose class's type byte (`0x42f6d0`) is 6 with a unit of the given player on it (not the computer's), the unit's **fire points (+0x19) drop by 2, to 0 at the lowest**, its action points are set to its movement allowance, and `0x40f8f0` plays the effect: the circling camera, `A_SKULL.3DI` skulls (`PlayPoisonAnimation`), the message `Txtmod_h` 5 "Fightingpower reduced!". Fire points come back by one every turn (`0x478320`: +1 up to the maximum, *but only from 1 up: a unit at 0 does not recover*). **The only call is at the end of the battle initialisation `0x419d90`** (state 3, reached from `0x42e690`, from the window procedure's activate case at `0x41d0ba`, and on loading), with the current player (`0x43b2c0`): the executable applies it **once when a battle begins, to the soldiers already standing on poison, not every turn**. *Not understood: whether a turn start reaches it some other way; the user's report is that standing on the tiles costs firepower in play.* `_C_118` has poison cells under four units; the other campaign maps checked have none.
* **Weapon-trouble texts:** `Txtmod_h` 14 "Technical problems with weapon", 15 "Weapon jammed", 16 "Weapon damaged" are shown in red (0xf800 on 0x6000) by `0x40f230` (kind 1, 2, 3; the sounds are `jammed.wav` for 2) after the same circling camera as the ammunition alert. **Its only caller is the script command `MoveWorld`'s handler (`0x441e50`)**, whose argument the routine tests is a multiple of 16 (the handler shifts it by 4), so kinds 1-3 are never produced there; nothing else (code or data pointer) reaches it. *No code was found that jams a weapon at random or for a number of turns, so "how long until it unjams" has no answer in the executable. The out-of-ammunition and hot-weapon alerts (`0x4104a0`) are the ones that run.* (`MoveWorld` is used once in the campaign, `_C_132`.)
* **`SetGroundFire(x, y, z, w, h, count)`** (`0x442730`, "Heaters" is its user) puts, `count` tries at random cells of the rectangle (a free cell of class 0 or 1 at height z x 160 with no glow yet), a **`GLOW1.3DI`** object (kind 2; kind 1 is `GLOW2.3DI`, both only in world D) through `0x42fcb0`, which notes it in the cell's bytes +0x11 (object), +0x12 (kind) and +0x13 (4; initialised to 0xff). *Nothing reads or counts down these bytes afterwards in the code I scanned, and nothing damages: the glows are decoration that stays.* In `_C_116` the script advances a column of them two cells a turn up x = 19 (y 31...19) and rotates three lanes (x = 12, 14, 16) by the value in cell (0,0). *A red glow that explodes after two moves was not found in the executable.*


### The option buttons, read again (the executable)

* **Defaults** (`0x460179`, when there is no options file): the speaker position 1, the music 25000 (step 2 of 0, 10000, 25000, 50000), the effects -512 (step 2 of -10000, -1024, -512, 0), the speech -512 (the same), the cursor and animation level 2, the animation resolution **2** (the LO icon; an earlier version here had 1), Enemy Move on, the difficulty 0. The game here starts the speech **off**, as asked.
* **Mouse buttons** (`0x460520`: the message minus 0x201 picks the handler): the left button (`0x4605e6`, argument 0) steps a setting on and the right button (`0x460549`, argument 1) steps it back: the volumes 0 -> -10000 -> -1024 -> -512 -> 0 and the music 0 -> 10000 -> 25000 -> 50000 -> 0 (the right the other way), the cursor level 1 -> 2 -> 3 -> 1, **the difficulty 0 -> 1 -> 2 -> 0** (an earlier version here had 0 -> 2 -> 1, which is the right button's order), the speaker position, Enemy Move and the resolution toggle. *Done: the right button on the bar.*
* **The difficulty answers only outside the battle** (`0x460780` returns at once when the game state `[0x4fea54]` is 3, the state `0x42e690` sets before the battle starts): it cannot be changed during a mission. What it does (`0x460450` is its getter; 1 in a network game): the damage roll's top (`0x46c9b6`: widened by 0, 1 or 2, done), the experience a kill gives (`0x47afd0`: the factor 4, 3 or 1 of the score, done) and **the movement of a Ray'Ther (unit type 50, `0x47516f`): one point less on difficulty 0** (done here).
* **The computer's units get their allowance from the unit type's table** (`0x475160` reads `[0x51c021 + 126 * type]`, not the record's byte): 1669 of the maps' 1760 computer units agree, the others (a Pyr'Coo with 6 against the type's 5, a Dec'Ther with 1 against 7) get the type's figure at the start of each turn here now.
* **Music volume** (`0x42c330` is handed the value) and the **effects** and **speech** (DirectSound hundredths of a decibel, handed to every play call: `0x460440` for the effects, `0x460480` for the speech) are as the notes above say; the music button is greyed (sprite 26 over it) when the game has no music device (`0x437540` is 0). The step gains here: music 0, 0.4, 1, 2 times the default level; effects and speech 0, 0.31, 0.55, 1 of the file.
* **Cursor and animation level** (`0x4604d0`, 1...3). *Two things hang on it.* **The pointer:** the click steps the level and calls `0x45f260(flag)` with 0 on entering level 1 or 2 and **1 on entering level 3**; the flag `[0x511f1c]` means "use the system's cursors": `0x45f030(kind)` then loads the system's arrow (`0x7f00`), or its cross (`0x7f03`) for kind 10, the magnifier, and `0x45f0f0` (the game's own drawing of the pointer from `mouse.LIB`) returns at once. So **levels 1 and 2 show the game's pointer and level 3 the system's** (done: `GameView.PointerMode`, the arrow and the cross, no pointer sprite drawn by the battle). **The animation level:** at level 1 the effect creators of the blobs (`0x41e1a0`), `0x4060c0` and extra drawing in the frame function `0x41a980` are skipped; *not done here, by choice: the effects are always drawn.* Both this and the animation resolution are fixed at 2 when the graphics mode `[0x512a78]` is 3 (the clicks only reset them).
* **Animation resolution** (`0x4604f0`, 1 = HI, 2 = LO): the attack and frame functions `0x40b6f0` double a coordinate pair when it is 1 or the picture mode is 2: it only changes the size of what the animation frames draw. *Not done.*
* **Speaker position** (`[0x5129d8]`, 1 or -1, flipped by `0x460990`): the interface sounds (the tick of `click_1.wav` and the click of `click_2.wav` of every window, `0x43c5c0`, `0x450e0e`, `0x4519fe`, `0x4713a5`, `0x472502`) are panned before they play: **`SetPan(1, sound, (320 - pointer x) * speaker * 10)`**, in hundredths of a decibel of DirectSound (`0x436fd0` kind 1 is the vtable's `SetPan`, +0x40; positive is to the right), so with the default 1 a sound for a pointer at the left of the picture comes out of the right side, and -1 mirrors it. Clicking the speaker button plays its click panned by `speaker * 1000` (10 dB, `0x460990`) so that the side can be heard. *Done* (`GameSounds.playInterface`; the equal-power pan of AVAudio is set so that the quieter channel is as many decibels down). The soldiers' voices and the other sounds are not panned.
* **Enemy Move** (`0x460510`, read in the movement of the computer's units at `0x46e3ae` and `0x46e3ce`): on, an alien's move is shown when a soldier sees it (mode 3) or the camera follows it (mode 2); off, the move is made without either. This is what the game does (`PlaySession.enemyMoves`).

## Equipment places, the upgrade menu's arrows, no "prepare for battle" (user corrections)

* **There is no "Prepare for battle" screen.** It was my invention (a `plate_2` picture with `Txtmod_g` text 20); the loading screen goes straight into the battle, and the screen and its phase are gone.
* **An equipment place on the main map ends in the Upgrade menu, never in the "Select Soldier" window.** `LocationHandling` (`0x45c7d0`) runs the flight (`0x417510`), reads the camera back, sets the game state to 4 (`0x510a38`, in `0x45c0c0`) and builds the window from the state's
  jump table (`0x4543a0`): the Upgrade menu (`plate_6`). The "Select Soldier" window (`Recruit`) is not on that path. Before, a squad of nobody (the second campaign, which has no pool: `CreateUnitPoolForCampaign` argument 2) was sent to the recruit window; now the
  Upgrade menu opens with only its points, "Select Unit" opens the recruit window from there, and the item list is off. *Not known:* how the second campaign's squad gets into the pool (its missions place their own named soldiers, Sgt. Bratt, Rock, Austin, Knox in `_C_140`).
* **The arrows are `GUI_SetIcon`s of the script, sprites of `buttons.LIB`**, not drawn: ids 20 and 21 (previous / next soldier, sprites 50 up and 48 down at (68, 227) and (68, 240)) and 6 and 7 (previous / next item, at (570, 227) and (570, 240)); each has a lit twin (the next sprite, 49 and 51), shown here under the pointer
  (*assumed*). Before there were three self-drawn triangles at slightly wrong places and only one for the soldier.

## Laser barriers (`Barrier`, read from `0x4423d0` and `0x413560`)

`Barrier (x, y, d, 90, 91, s)` (157 uses, in the second campaign's maps) **toggles** a laser tower. The wrapper `0x4423d0` takes x, y, d and the two states from the script's argument slots (`0x50bef8`...`0x50bf0c`, four bytes
each), gives a tower cell that has no state (action points 0) the sixth argument first, and calls `0x413560(x, y, d, 90, 91)`: **a tower in state 90 goes to 91 and nothing else happens** (it only sets the tower object's
word +0x2a to 0x800); **any other state becomes 90 and the beam fires**: from the cell beside the tower in direction d (the jump table `0x413a24`: **0 is +y, 1 is -x, 2 is -y, 3 is +x**, which differs from `Platform`'s numbering) the
routine steps until a cell is off the map or has terrain class 2 (a wall); every cell on the way that holds a unit (`[cell+7]` is not 0xffff) adds it to a list, then `0x428990` makes the beam picture (a blob of kind 0x33 along the line; the
sound is `lbarrier.wav`) and, **for each unit on the list with hit points, the routine kills it**: `0x42ab40`/`0x42a9d0` play the death, `0x43b8d0` counts the loss for its owner (the first four owners' counters at `0x509f50`...; types
above 30 and type 24 are not counted) and `0x4779c0` takes it off its cell, whatever side it is on. Nothing else reads the tower's state (the only other uses of 90 to 93 on a cell are the level loader, `0x40c54b`, which makes the tower
object for AP 90 to 93, one jump table entry for each), so **the beam does not stop a unit that walks into it later**: it is a trap that is sprung when it goes on. Implemented: `GameState.fireBarrier`. Not read: the beam's picture
and the death animations.

## Tech levels of the upgrade places (read: `LocationHandling` `0x45c7d0`, the item iterators `0x47a120` and `0x47a000`)

There is no tech level that rises. **Each upgrade place has its own range**: its case in `LocationHandling` stores a minimum and a maximum in `[0x510c5c]` and `[0x510c5d]` (after `PlayLocationAnimation_Upgrade`, `0x45c803`...`0x45cdd7`), and the iterators that walk the weapon table
(`0x51b2c0`, 99-byte records written by `SetWeaponInfo`, `0x4412a0`: the tech byte is at +0x38) and the equipment table list the entries with a name whose tech level lies between the two **inclusive**, so the window offers exactly that band. By the place's own number (`upgrade_<n>`):

| place | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 210 | 211 | 212 | 213 | 214 | 215 | 216 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| tech levels | 0 | 0-3 | 0-4 | 1 | 9 | 0-5 | 0-9 | 0-2 | 0 | 0-1 | 0-2 | 0-3 | 3 | 0-4 | 0-9 |

The range stays set after the squad leaves (the mission-control window of a campaign offers the last place's band); an instant-action game offers 0 up to its level option. `CampaignTable.techRanges`, `Roster.techRange`. The same cases set `[0x510c5e]` (1 for places 2, 6 and 8, 0 for the rest), whose use was not found.

## Fields and list rows are `buttons.LIB` tiles (user correction: self-drawn)

The input fields (`GUI_SetTextButton`, library argument 6) and the rows of a list (`GUI_SetListbox`, 12 for the first, 18 for the middle ones, 24 for the last) were drawn as dark rectangles with a coloured edge. The argument is the first of six sprites of
`buttons.LIB`: left cap, right cap, middle tile (the order of a button's 0, 1, 2; the border columns of sprites 6-8 show it: 6 has its edge on the left, 7 on the right, 8 none), then the same three in the lighter green (`+3`...`+5`); a 32-pixel tile each, `width` tiles.
The fields are 32 high and the rows 22 (23 for 15). *Assumed:* the lit set is for a field being typed in and the row chosen, the rows' sets are built like the fields' (their pictures look it), and the text's place inside (8 pixels in); the executable's draw for these two gadget kinds was not read.

## Script commands read later (the handlers `0x442150` and neighbours; all the arguments are four-byte slots from `0x50bef8`)

* **`GetTurn (var)`** (`0x442830`): the variable becomes the turn counter `0x43b280`, the number `CheckCurrentTurn` (`0x4409a0`) tests, so it is `GameState.turn`.
* **`SetAmmoForUnit (x, y)`** (`0x441710`): the unit on the cell gets ammunition (byte +0x3d) 0, whatever the name suggests.
* **`GroundUnit (x1, y1, x2, y2, type)`** (`0x442150`, 98 uses in 7 missions): both cells must be free of units and not walls (`0x479c60`); then the unit creator `0x479cf0` (the one `InsertUnit` uses, player 255) puts the alien on (x2, y2), the cell (x1, y1) it came out of becomes terrain class 4 (a deep hole, impassable), and `0x411fb0` plays the rise.
* **`RoofUnit (x, y, height, type)`** (`0x442030`, 49 uses): the same on one cell; the unit falls from `height` x 1,600 (`0x411b00`, an animation only).
* **`Elevator (x, y, state, steps)`** (`0x442590` -> `0x4125d0`, 58 uses in 10 missions; the fourth argument is the step count, not an id): the platform's object moves 800 units a step, up for state 0 and down for state 1, `steps` times; the cell's height word (+1) changes by the same, so the climb rule (1,600 a level) sees it. `GameState.moveElevator`.
* **`FootBridge (x, y, frames, limit)`** (`0x442650` -> `0x414a70`, 7 uses, in the move handler of `_C_106`): `0x46fba0` counts the units on the 3 x 3 cells around (x, y); above `limit` the bridge collapses: all nine cells become class 4, lose their ground object, and **every unit on them dies**
  (loss counted, taken off its cell). **`FootBridge2 (code, frames, turn)`** (`0x4426d0` -> `0x415110`, 31 uses in `_C_163`): on that turn every cell whose action points equal `code` collapses the same way and its action points go to 0. `GameState.collapse`.
* **`Bridge (x, y)`** (`0x441f00` -> `0x410da0`, 2 uses): only the drawbridge prop's rotation (80 steps of its object, `drawbridge.wav`): no cell changes. Left as sound only.
* **`NewCommands (group, order, _, alert order, argument)`** (`0x4410e0` -> `0x47a850`, 17 uses in 6 missions): every living unit of the group (byte +0x4e) gets order +0x47, argument +0x48 and the alert's argument +0x4a (both the fifth number) and alert order +0x49 (the fourth); the third number is never read.
* **`FireCircle (x, y)`** (`0x4424f0` -> `0x4131c0`, 34 uses in 7 missions): every unit on the eight cells around (x, y) whose height is within 6,400 of the centre's dies (loss counted, taken off its cell); the centre itself is not tested.
* **`FixedStatue (x, y, direction)`** (`0x442370` -> `0x414000`, 21 uses): the statue topples in the direction (0 +y, 1 -x, 2 -y, 3 +x) and crushes the first unit within ten cells, stopping at a wall; **no cell changes**. (The routine at `0x414550`, which turns a free cell into a wall, class 2, under a statue dropped from 32,000 units up, is another command's, probably `Statue2`: not implemented.)
* **Still skipped (see the later sections for the ones done since):** `MoveWorld` (1, read: a camera and world shake), `BuildVisibleMap` (6: it only rebuilds what is seen) and `Bridge`
  (sound only, see above).

## Impact effects read later (the mine and the Mine Thrower's shell)

The impact switch (`0x40e5d4`) gives weapons 8 and 37 (the Mine Thrower's shell, a mine) three creators at once: `FireExplosion` (done before), **`SparkingPlug`** (`0x42acf0`) and **`Explosion2`** (`0x4295d0`), now `BlobSystem.mineBurst`:
* `Explosion2`: fifteen `A_DEBRIS.3DI` pieces, blob type 5, life 100, at the prop of the cell; sideways speeds `rand(-300, 600)` twice, rising speed `rand(600, 700)`; the type-5 tick (`0x4202c8`) moves them, takes 90 off the rising speed and turns them 100 units a tick on all three axes (the project turns one).
* `SparkingPlug`: thirty `A_FUNKE.3DI` sparks, type 20, life 30, from 2,400 above the prop; sideways speeds `rand(-10, 20)` x 16 twice, rising speed `rand(5, 10)` x 32; the type-20 tick (`0x41fd7f`) moves them and takes 40 off the rising speed. (The creators' blob record is: x +0x10, +0x14, +0x18, height +0x1c; speeds +0x48, +0x4c, +0x50 with +0x50 the rising one.)
* **Read in part, not drawn:** `LandingDust` (`0x4227c0`, weapons 42 and 46): twenty sprite blobs of `anim` (type 2 and size 9 are among the arguments, life 10) whose velocity is the vector (3,200, 0, 0) turned by the angle steps of `0x4039a0` and divided by 3, a ring spreading on the ground; `ShockWave` (`0x422b80`, the ParaBomb):
  a ring of 30, 50 or 60 pieces (by its mode argument 0, 1 or 2) with the vector (160, 0, 0) turned by 4096 / count each, through `0x403aa0`. Both need the sprite-blob types they create (9 and the ring's) read before they can be drawn right.

## The flag `[0x510c5e]`: "Recruit unit" in the Unit Menu (read)

The place cases that set the tech band also set `[0x510c5e]`: 1 for places 2, 6 and 8, 0 for the rest. Its only reader is the Unit Menu's set-up (`0x459bb1`): in a game of type 1 with the flag 0 it destroys gadget 27 (`0x43aaf0(27)`), which is the `SelectUnits` button
"recruit unit" (`Menu_b.lcl`; gadget 28 is "undo", destroyed by `0x45c0c0` at every place). So **at the supply places 2, 6 and 8 the Unit Menu offers "Recruit unit"**, which opens the recruit window; elsewhere it does not. Done: `Roster.recruitAllowed`, `CampaignTable.recruitPlaces`, the button
opens `RecruitScreen`. *Not read:* what the undo button (28) does and when it comes back.
**The second campaign's pool:** the only writers of the unit pool (`0x51f2a0`, 4 x 15 records of 91 bytes) are the campaign start (`0x478710`), the compaction (`0x478630`) and the save/load of the whole block (`0x479220`, `0x479260`); no mission-end code copies soldiers
into it, so in the second campaign (no pool at the start) the Upgrade menu has only the soldiers recruited at a place.

## GrowingLand, Spores, Statue2, and the creator's argument map (read)

* **`GrowingLand (code, model)`** (`0x442010` -> `0x46ff20`, 5 uses in 3 missions): every cell whose action points equal `code` (and whose class is not 0xff) is a seed; it tries up to eight times to grow into a random orthogonal neighbour that is in the map, has no unit, action points 0, no ground object and nothing in its
  object slot (`0x42f6b0`, `[+0x14]`: not read exactly); the neighbour takes the code, the height 1,600 (`0x640`), the model's prop, and is marked class 0xff while the call runs (so it does not seed in the same call); at the end every 0xff cell becomes **class 2 (a wall)**. `GameState.growLand`.
* **`Spores (low, high, argument)`** (`0x441ff0` -> `0x46fc30`): see "Statue2, Spores, FallingSpores" below: it is implemented.
* **`Statue2 (low, high)`** (`0x4424b0` -> `0x413500` -> `0x413a40`, 1 use): a swinging statue that kills (implemented, see below).
* **The generic blob creator `0x420950` (argument map, read):** `(model name, kind (2 or 3 = sprite), x +0x14, z +0x18, height +0x1c, row word +0x24, column word +0x26, word +0x28, type byte +0x44, life byte +0x45, speed +0x48 (x), speed +0x4c (z), speed +0x50 (up), size byte +0x54 (x 160), byte +0x55)`;
  it returns -1 when there is no free slot of the 450 (`0x1c2`, 88 bytes each) or the life is 0. Every creator read before fits it; the ring creators (`LandingDust` `0x4227c0`: row 4, type 9, life 10, size 10, rising speed 800, sideways speeds a third of a vector of 3,200 turned by `0x4039a0`; `ShockWave`
  `0x422b80`) can now be drawn once the tick handler of type 9 (`0x420814` table) is read. *Not done.*
* **`LandingDust` is drawn now** (`BlobSystem.landingDust`, weapons 42 and 46's impact): the ring turns cumulatively (`0x4039a0` is called with the vector it returned the time before, 204 units of 4,096 each), the type-9 tick (`0x41e9b6`) moves a puff, takes 320 off its rising speed and shows
  frame 7 - life / 2. `PlasmaExplosion2` (`0x42af10`, the Plasma Gun's impact, weapon 9) makes, at the body height of the unit on the cell (`0x47ad30`), one model blob of type 8 (life 10) of `A_PLSMA1.3DI` (`0x4c24e8`), then two of `A_BLIZ01.3DI` (`0x4c25cc`) (type 20 pieces with random
  angles), and later a rain of sprite pieces (type 25); *read only as far as the argument lists*, not drawn.

## GrowingLand finished (read and drawn)

`0x42f6b0(cell)` is the terrain delay of the cell's class (`[0x4feb81 + 23 * class]`), so the neighbour test "`!= 0xff`" is **a delay that is not 255**: walls, holes, deep holes and enormous obstacles do not take growth (the project first excluded only walls). `[cell + 0x14]` is 0xff on every cell of every map but two of `_C_176`
(a per-cell attachment index; not modelled; the test treats it as 0xff). The model is `L022EH00.3DI` of the map's world set H00 (`_C_174`...`_C_178`): a thin slab, 3,200 square and 322 high, centred on its own origin: it is drawn on the floor of the cell's centre (`Battlefield.growthMesh`, `GameState.growths`; the slabs are not part of a saved game, the
walls are). `L016EH00.3DI` (`FallingSpores`) is a 2,800 x 3,080 x 3,700 model.

## Statue2, Spores, FallingSpores (read in full, implemented)

* **`Statue2 (low, high)`** (`0x413a40`, 1 use): a swinging statue. For each cell with action points in the range the routine flips the lowest bit of the action points; **a set bit swings the statue along x, a clear one along y**; it then walks the line six cells each way from the statue (it stops at a wall
  or the map's edge) and **kills the first unit it meets on each side** (`0x43b8d0` loss, `0x4779c0` off its cell). The prop's swing is an animation (`[prop + 0x2a]` turns 13 x 0x50, then back 0x400). `GameState.swingStatues`.
* **`Spores (low, high, type)`** (`0x4147d0`, 3 uses in `_C_174`): the cells in the range are spore pods; per call each bursts with a chance of 3 in 15 (`0x463870(0, 15)` at most 2; the engine's draw is in [low, high)): its action points and height go to 0 and **an alien of the type (player 255) is made on it** (`0x479cf0`). `GameState.releaseSpores`.
* **`FallingSpores (x1, y1, x2, y2, count, points, model, rise)`** (`0x441f60` -> `0x414550`, 1 use): `count` tries at a random cell of the rectangle (the draw is half-open); a free cell that is not a wall (`0x479c60`) gets the falling model (`L016EH00.3DI`), becomes **class 2** with `points` as its action points, and a landing-dust cloud rises (`0x4227c0`);
  the routine refuses when the game holds more than 140 props (`0x407410`). `GameState.dropSpores`; the model is drawn like the grown land.

## The script cameras (`MoveCamera` 230 uses, `MovePosition` 189, `MoveTarget` 19, `RotatingCamera` 1; read and played)

All four end in `0x40eee0(eye x, eye y, eye z, target x, target y, target z)`, the camera glide the project already has as `CameraGlide` (the wait `0x40b660(4)`, then a third or a sixth of what is left each draw, a jump when the eye has more than 32,000 to go along x; it
does not return until the camera has arrived, so the script waits). The engine's coordinates are (x, depth, height), the project's (x, height, depth); a cell is 3,200 across and its place is the cell's prop (`+0x10`, `+0x14`).
* **`MoveCamera (x1, y1, x2, y2, h)`** (`0x441aa0`): eye over the cell (x1, y1) at **h x 1,600**, looking at the floor (height 0) of the cell (x2, y2).
* **`MovePosition (x, y, h)`** (`0x441d00`): eye over the cell at **h x 3,200**; the camera keeps the point it looked at (`GetCamera`, `0x403780`, reads it first).
* **`MoveTarget (x, y)`** (`0x441c40`): the camera keeps its eye and looks at the floor of the cell.
* **`RotatingCamera (x, y, n)`** (`0x440fc0` -> `0x40ff30`): saves the camera, plays the effect on the soldier `0x422d40`, glides to the eye 3,200 beside the cell (in +y) and **n x 160** above the cell's prop, then 40 draws in which the eye's offset is turned by 100 units of 4,096 about the vertical (cumulatively: the circle
  of the weapon alerts) and looks at the cell, then glides back to the saved camera.
Played here: the script emits `GameState.Happening.camera` / `.cameraCircle`, the figure stage queues them in order with the other events (about 0.3 s for a glide, the circle's 2 s and the glide back), and `BattleScreen` runs the glides on its orbit camera (the eye and the target each by `CameraGlide`, the result
turned back into the orbit's distance, yaw and pitch). The ring of arrows `0x422d40` is drawn now. *Not done:* the stage waits a fixed time rather than for the camera to arrive.
* **`MoveWorld (x1, y1, z1, x2, y2, z2, frames, kind, ...)`** (`0x441e50` -> `0x40f230`, 1 use in `_C_132`): puts the camera at the first three numbers x 16 looking at the second three, then for `frames` draws moves **every object of the scene** (`0x407e30`: a step added to every prop's position and turn) while the camera stands still, an earth-shaking or
  sliding-world shot, then the camera comes back; the `kind` the script gives (0) is none of the 1, 2, 3 of the weapon-trouble texts. Not played (one picture of one mission).

## ShockWave (the ParaBomb's blast) and the defused mine's puffs (read, drawn)

* **`ShockWave (cell, mode)`** (`0x422b80`; the impact switch gives weapon 36, the ParaBomb, **mode 2**, at `0x40d7b0`): a ring of `A_EXPL05.3DI` pieces (a flat card, 1,900 x 1,617, lying at 320 above its origin), type 13; the mode gives the count, the life and the speed factor
  (0: 30, 5, 10; 1: 50, 60, 10; **2: 60, 20, 6**); the vector (160, 0) is turned `4096 / count` units from piece to piece, cumulatively (`0x4039a0`), times the factor is a piece's speed; the angle function `0x403aa0` turns the card to face its way. The type-13 tick (`0x41f117`) moves a piece and takes a twentieth
  of its speed off every tick (`v - v / 20`, truncated). With it a ParaBomb's blast draws the fire explosion too. `BlobSystem.shockWave`; a mine blown up by a step (`ExecuteBomb`) now makes `.blast`.
* **A mine shot away** (`PlayDestroyMineSequence` `0x416de0` -> `0x429d40`): three rounds (each 960 higher than the last), each one fire puff (type 50, life 8, row 0, 2 and 4 of the round: orange, dark red, grey) at -1,600...3,200 round the cell and eight grey puffs (row 4, type 10, life 12, size 10, rising 800) within
  -800...1,600. The type-10 tick (`0x41f08c`) is the type-58 one without the growth: it moves the puff and shows frame 7 - life / 2 from life 8 down. `BlobSystem.mineDefuse`, `.defused`. (Before, a shot mine was drawn as a fire explosion.)
* Where the other impact creators are called (case of the switch at `0x40e5d4`): `LaserHit2` (`0x42a9d0`) weapon 14; `PlasmaExplosion2` (`0x42af10`) weapon 9; `SporeExplosion` (`0x429f40`) weapons 23, 25, 26 (arguments 1, 0 pushed: its own mode); `FireWheel` (`0x4228f0`) weapon 44; `LandingDust` 42 and 46; the effect on the
  soldier `0x422d40` is called by `RotatingCamera`, the weapon alerts and the kill/level-up sequences (`0x4102d4`, `0x4105aa`, `0x473942`).

## PlasmaExplosion2 and LaserHit2 (read, drawn); FireWheel and SporeExplosion (read in part)

* **`PlasmaExplosion2`** (`0x42af10`, weapon 9, on each unit hit): at the unit's body height (`0x47ad30`) one `A_PLSMA1.3DI` card (type 8, life 10) and two `A_BLIZ01.3DI` cards (type 8, life 20, random turns). The **type-8 tick** (`0x4204f4`) shakes a card every tick, -100...200 on each axis, and gives it a random turn about all three axes: a flickering flash.
  (`0x42b070`, with `A_PARAB1.3DI`, is a different creator: a falling piece at height 48,000 and a ring of 40-odd, called from elsewhere; not used by a weapon.) `BlobSystem.plasmaExplosion2`.
* **`LaserHit2`** (`0x42a9d0`, weapon 14, on the unit hit): a white star flare (row 5, **type 51**, life 16, size 40; the tick `0x41efd9` only sets the frame 7 - life / 2) and **fifty** `A_SPARK.3DI` sparks (**type 34**, life `rand(4, 15)`), each towards a random point `rand(-12800, 25600)` sideways in both directions and
  `rand(-3200, 9600)` up, the direction as `0x46d400` gives it times **1,600** a tick (the double at `0x4b12b8`); the tick (`0x41f37c`) moves a spark and takes 1 off its rising speed. `BlobSystem.laserHit2`.
* **`FireWheel`** (`0x4228f0`, weapon 44): sprites of **type 44** (`0x41f166`: moves, gravity 60, frame 7 - life / 2, and when its life ends a ground flame by `0x428ed0(x, y, z, 10, 10)`), speeds `rand(400, 800)` and `rand(-100, 200)`, life 16, and a ring of **type 36** pieces (`0x41f1ea`: moves, drops 160 a tick,
  and each tick a fire mark at its place by `0x42a480(x, y, z, 5)`), life 15. **`SporeExplosion`** (`0x429f40`, weapons 23, 25, 26): sprites of row 3 (green puffs), type 50, life 8, size `rand(5, 15)`, within -1,600...3,200, and a second part of puffs within the same spread. Neither is drawn: they are alien weapons, the ground-flame creators `0x428ed0` and
  `0x42a480` and the ring's model and angles were not read.

## The recall and undo flags of the side buttons (read: they are snapshots)

`0x449400(n)` returns the first word of the n-th record (132 bytes from `0x50c778`) of the table the interface keeps its **saved states** in; the word is 1 once `0x448ad0(n)` has stored one there and `0x43aaf0`-style clearing sets it back. The three records the side buttons ask for are made by:
* **item 31 (0x1f), "undo mission"**: at the start of a battle of game type 1 while the turn counter is 0 (`0x419df5`): the state at the start of the mission, so the button works from the first move on;
* **item 33 (0x21), "undo turn"**: at the beginning of the first player's turn (`0x419e2d`, game type 1 and the current player 0; for other types at `0x419e47`): the state at the start of the turn;
* **item 32 (0x20), "recall position"**: by the command "remind position" (cmd 8, `0x41dad0` makes the record and `0x451d50` redraws the buttons): **it exists only after the player has pressed "remind position"**, which is why a screenshot shows the recall slot empty.
`0x448e60(n)` restores a record (the undo and recall commands, `0x41da94`...`0x41da9e`). The project's behaviour (recall enabled once a position is remembered, the undo buttons from the start) is the executable's.


### The ring of arrows and the poison skulls (the executable; both drawn)

* **The effect on the soldier `0x422d40(x, y)` is a ring of four arrows**, not the skulls: four `A_ARROW.3DI` (a 1,360-wide diamond of one polygon, a small red and yellow arrow of the effect picture `fx_4`, lying 480-830 above the floor, its tip at the model's -y end) at 4,800 from the cell's centre (9,600 for a large unit, the unit type's size byte), a quarter turn apart, at floor height, blob type **14** (`0x41ed5a`), life 15. Its tick: the vector from the arrow to the centre loses a tenth of itself while more than 3 ticks are left, is turned by **20 angle units for every tick left** (4,096 to the turn) and is laid from the centre again, so the arrow lands on the far side each tick, a little nearer and a little turned (the four stay a symmetric ring); the model turns to face along the line from the centre (`0x403aa0`); at life 1 the record's model is cleared. It is made at the start of the **weapon alerts** (`0x4105aa`), the **skill level message** (`0x4102d4`), the weapon-trouble texts (`0x40f571`) and the script's **`RotatingCamera`** (`0x40ffef`), always just before their sound and camera. *Assumed:* the tip points at the soldier (the model's y axis points away from him) and the direction of the turn.
* **The poison skulls `0x4232e0(x, y)`** (made by `0x40f8f0`, called by `ExecutePoision`): four `A_SKULL.3DI` (two polygons of one card, 1,920 wide and 2,400 high, the green skull of `fx_4` on black) at 1,600 from the soldier (6,400 for a large one), a quarter turn apart, their foot at half his body height, blob type **37** (the same tick as the heal's crosses: 102 angle units about him a tick), life 40. **This is the "four circling green skulls"** the user saw. The sequence `0x40f8f0` is the heal's: the sound `jammed.wav`, the eye 6,400 north and 3,200 above his body height turning -40 units a frame for 40 frames, the message `Txtmod_h` 5 "Fightingpower reduced!" (`%s`, white on 0x632c, only for a unit of the player whose turn it is). *Assumed:* the interface stays as in the heal's (the same `0x40b660(3)` call is in all of them).
* **When it happens: every turn.** The only call of `ExecutePoision` found is `0x41a6d1`, in the battle's start-up `0x419d90`, which looked like a once-only call; **the user's screenshot and report from the real game** (`_C_118`, soldiers on the acid floor beside the wooden pallets) say that soldiers standing on the acid are affected **every turn they stand in it** and soldiers on firm ground (wood) are not. So the start-up routine runs at the start of each of the player's turns (as the hot-seat turn change would need it to); the project calls `GameState.executePoison` at the start of each of the player's turns, the first included, before the turn's snapshot (so undoing a turn does not give the fire points back): fire points -2 (0 at the lowest), after the turn's +1 recovery (`0x478320`, only from 1 up), so a soldier that stays on the acid goes down by one a turn and stops at 0; action points = the movement allowance; skulls and message each time. Cells whose class type is 6: in `_C_118` the halls x 12-26, y 10-29; the deployment cells and the three map soldiers are on firm ground.
* **A floor below 0 ends every effect.** The tick of a blob drops it when its height (+0x1c) is below 0 (`0x41e531`, a signed compare). The halls of `_C_118` lie at about -47,700 in the scene's units, so every effect there (the skulls, the crosses, blood) was gone at its first tick; `BlobSystem.floorLevel` is the lowest floor of the map now (never above 0). Whether the executable's heights of that map are shifted so that its floors are positive is **not known**.

### Settled and read since: the Unit Menu's undo gadget, `MoveWorld`, the muzzle

* **The Unit Menu's gadget 28 ("undo") is never shown**: `0x45c0c0` (the Upgrade menu's opening, state 4) destroys it at every place, as it destroys 27 ("recruit unit") where recruiting is not allowed (see the recruit section). There is nothing to implement: `UnitMenuScreen.hiddenButtons` always hides 28.
* **`MoveWorld (x1, y1, z1, x2, y2, z2, frames, a, b, c)`** (`0x441e50` shifts all ten numbers left by 4 and calls `0x40f230`; the only script, `_C_132`, passes `(5105, 16280, 3250, 4755, 4257, 0, 84, 0, 100, 0)`): each of the `frames` (84) draws sets the camera (`0x403560`, eye (x1, y1, z1), target (x2, y2, z2) from the second to last numbers' running values), then `0x407e30(-a, -b, -c, 0, 0, 0)` adds **(0, -1,600, 0) to the position of every scene object** (the array `[0x4fa818]`, 64 bytes each: +0x10 x, +0x14 depth, +0x18 height; the three turn words +0x20...+0x24 get the zero angles) and the eye is moved by the same step (`esi -= a`, `edi -= b`, `ebx -= c`, `0x40f36b`): the scene and the camera slide together 134,400 units (42 cells) in 84 draws, so the picture of the scene stays and the **units, which are not scene objects, stay where they are**: a moving-platform ride seen from the platform. Before it the effect `0x422d40` on the soldier (the arrows), `0x4a`/`0x4b` sounds (`0x4c1278`, `0x4c1268`), and the interface in mode 4 (`0x40b660(4)`). The positions are **not put back** afterwards. **Drawn** (`FigureStage.WorldSlide`, the `.moveWorld` happening): the scenery is one baked mesh, so the picture is made in the scenery's own places: the eye stays where the script puts it, the target goes the other way by the step each draw and the units and effects are moved by the step the other way too, which looks the same as the scenery sliding with the camera; 84 draws at 20 a second, 30 more with it still (`0x40f3d8`), then the sounds `platform.wav` and `platform2.wav` (both started at the beginning; which one loops is not read) and the interface of the alerts. The script is `_C_132`'s win: the last alien dead, a soldier on (27, 18), the area empty, then the ride, then `SetGameControl (0, 1)`.
* **The muzzle (`0x42c660(handle, &x, &y, &z)`)**, used by thirteen weapon creators: it asks the character's object for its animation interface (`IAnimation`, a COM-style `QueryInterface` through the vtable at +0x1c), reads that interface's attachment matrix (vtable +0x38), adds the character's own offset and returns the point as three integers (times the double at `0x4b1330`). So the muzzle is the **position of the model's attachment point at the current animation frame**, a number the character files carry and the project does not decode; the heights the project uses (1,280 for the muzzle, 960 for the aim) stay estimates. Not read: which attachment the models name.

### The Mine Thrower's grenade (read, drawn) and what is read of the Multi-target Destroyer

* **Correction: the grenade does fly.** The type-6 tick `0x41f8b6` makes the smoke puff and then **falls through to `0x41f8f2`**, which the earlier reading missed: position += velocity (+0x48 x, +0x4c depth, +0x50 height), the three turn words +100, +200, +300 a tick, and 40 off the rising speed. **`Blob_CreateGrenade` (`0x425ca0`, the Mine Thrower 8 and 42)** makes one `A_MINE1.3DI` (7 polygons of the effect sheet's picture, 640 x 610 x 160 units) from the muzzle to the target's **whole body height** (the occupant's `0x47ad30` above the cell's floor; the tracer aims lower, which was assumed): the direction is `0x46d400`'s, the speed **800 a tick** (`0x4b12c8`), the life `dominant distance / 800 - 2` (the creator makes nothing for 0 or less), the rising speed the direction's height part x 800 **plus 40 x (life / 2)**, so that gravity (40 a tick) brings it down on the aim; it starts one step along. `BlobSystem.grenade`; the flight takes `life` ticks and the impact (`mineBurst`) follows. *Assumed:* the muzzle; the three turn words' axes and order (a tumble).
* **The shot dispatcher** (`0x40d077`...): weapon 8, 42 -> one `0x425ca0`; 13, 46 -> `0x426b70` (spidy mines, a ball `A_MINE2.3DI` of type 77); **the Multi-target Destroyer's mode 11 calls `0x426070` once for every cell of the map that holds a unit of class 0x50...0x5e (the aliens) with a target number, 10 and the unit's index, and mode 44 five times with 0xff (random targets)**. `0x426070` is a sky strike, not a lob: it places **six** model blobs (the name string at `0x4c2490`, type 26, or 27 for the random mode, life 100) at the target minus a velocity, the offsets from a table by the target number (`-12800/-9600 ... 6400/12800` sideways, `3200...9600` up; a random pick for 0xff), speed from the doubles at `0x4b12d0` and `0x4b12d8`. *Not read further:* the types 26 and 27 ticks, the model, and the impact (weapon 44 only: `FireWheel` `0x4228f0`: 30 type-44 sprites and 30 type-36 pieces of `A_EXPL03/04.3DI` with ground flames `0x428ed0` and fire marks `0x42a480`). Neither weapon shows anything of its shot yet.
* **Weapon 44 is the second mode of the Multi-target Destroyer (11)**, a weapon the player takes from the upgrade menu; no computer unit in any of the missions carries it (checked over every `.lev`), so the earlier note "an alien weapon" was wrong.
* **The muzzle's attachment is named "M"** (the string at `0x4c10d8` that `0x425ca0` hands to `0x42c660`).

### Reading creators by running them: `tools/reverse/creator_emulator.py`; the Multi-target Destroyer's rockets (read, drawn)

* **The tool.** `creator_emulator.py <address> <args...>` runs one `Blob_Create*` function of the executable in Unicorn with the map, units, random numbers and the DLL's angle functions stubbed (cells at (3,200 x, 3,200 y), a soldier of body height 2,880 on every one, `rand` gives the middle of its range, `--rand low|high` the ends) and prints every call of the blob creator `0x420950`: so the long stack arithmetic comes out as numbers. `0x403aa0` (angles) and `0x4039a0` (rotation) are in `Eng3d.dll` and are not computed (zeros, the vector unrotated).
* **Correction of every earlier "height over the horizontal distance":** `0x46d400` gives the height part of a direction **over the longer horizontal difference**, not over the distance (emulated with the rockets: dh 3,520 over dx 9,600, dz 6,400 gives 704 = 1,920 x 3,520 / 9,600; the distance would give 668). `BlobSystem` used the distance for the tracers, Double Fire, laser, flame stream and the grenade: corrected.
* **`0x426070` (weapon 11 once per target with the variant 0...5 by the target's number, weapon 44 five times with 0xff):** **six** `A_LASER.3DI` rockets (a rod 3,200 long; type 26, or 27 for 0xff; life 100; the delay byte +0x55 is 0...5 ticks; the byte +0x54 holds the target's unit number) start from **the shooter's body** (his prop plus `0x47ad30`) one step on, at 1,920 a tick towards a point in the air near the target: the target's prop plus (-12,800, -9,600, +6,400), (6,400, 3,200, 12,800), (-8,000, -11,200, 4,800), (6,400, 4,800, 8,000), (3,200, 3,200, 9,600) or (-12,800, -11,200, 12,800) (x, depth, height) by the variant; a target nearer than 6 cells (`0x44ae10`) gets no offset (the point on its floor) unless the number is 0xff, which draws x and depth from -4,800...9,600 and the height from 0...16,000. The **type-26/27 tick (`0x41f92f`) turns each rocket home**: the velocity loses a sixth of itself and gains 240 x the direction to the target unit's point (`0x405100`, direction as `0x46d400`), the position moves by it, the model turns along it; within 1,600 of the target on every axis (or when the life ends) it lands: a flash sprite (`0x423720`: row 0, size 30, 16 ticks) and the burst `0x42a7a0`: **a hundred `A_LINE2.3DI` rods** (type 19: moves by its velocity and loses a tenth of every velocity part a tick; life 9) from the spot towards random points (`rand(-12800, 25600)` both ways, `rand(-3200, 25600)` up, the direction as LaserHit2's) at 1,600 a tick. `BlobSystem.rockets`. *Assumed:* the target's point (half the body height), the shooter's body height (a soldier's 2,880), the colours; not read: what `0x42a7a0` does when a rod's life ends (it calls another creator with the spot), `FireWheel`.

### FireWheel and its ground flames (read with the emulator, drawn)

* **`FireWheel` (`0x4228f0`, the impact of weapon 44):** 30 sprites (`anim`, type 44, row 0, size 10, life 16, delay = number / 2) with a rising speed `rand(400, 800)` and sideways speeds `rand(-100, 200)`; the type-44 tick moves them, takes 60 off the rising speed, shows frame 7 - life / 2 and, at the end, makes the **ground flame `0x428ed0`**: ten `A_FUNKE.3DI` (type 23: moves, loses 50 of the rising speed, frame 7 - life / 2; life 10; speeds -100...200 sideways, 100...300 up). After a delay of 10 ticks a **ring of 30 fire cards** from the cell's centre 3,200 up: `A_EXPL03.3DI` (every fourth `A_EXPL04.3DI`; one hexagon each, 4,100 / 2,560 wide, picture of the effect sheet), type 36 (`0x41f1ea`: moves by its velocity, sinks 160 a tick, makes the **fire mark `0x42a480`**: one `A_EXPL04.3DI` of type 16, life 4, five ticks late, which rises 100 a tick), life 15, speed 640 (the vector (160, 0) turned 136 angle units from card to card, times 4; the ring closes: 30 x 136 = 4,080 of 4,096). `BlobSystem.fireWheel`. *Assumed:* the cards face the camera (their real angles come from `0x403aa0`), the sparks use the type-24 tick of the project (type 23 adds the frame).

### The Plasma Gun's bolts (read with the emulator, drawn)

* **`0x4264a0` (weapon 9, once for each marked target, the call's last argument is the number / 3 as a delay):** two `A_BLIZ03.3DI` (a card 1,280 wide and 3,200 long with a blue streak of `fx_4`, type **61**, life 100, the second a tick later) from the shooter's body at 1,920 a tick towards the target's floor. **The type-61 tick `0x42030a` is the rockets' tick** (a sixth of the velocity lost, 240 gained towards the target unit, landing within 1,600) without the flash and the burst; the impact is the unit's own `PlasmaExplosion2`. `BlobSystem.plasmaBolts`. *Assumed:* the card lies along its flight (its real angles come from `0x403aa0`).

* **The Enhanced Mine Thrower's mine (`0x426b70`, weapons 13 and 46)** is the grenade's creator and flight with `A_MINE2.3DI` (a ball of 770 across) and type **77** (`0x41f75d`: the same move, turn and fall as type 6; a puff of size `rand(5, 10)` within `-20...40` of its place each tick instead of the grenade's); read with the emulator (shooter (3, 3), target (10, 3): life 26 = 22,400 / 800 - 2, velocity (800, 0, 515) = 0 x 800 + 40 x 13, plus a puff of row 4, size 20 at the muzzle). `BlobSystem.grenade(spidy: true)`.

* **Read with the emulator, not drawn yet:** the Light Plasma Gun's needles (`0x424250`, weapon 16): 45 `anim` sprites (row 1, type **74**, life 8, the size byte 2, 3, 4 ... one more each) laid every 305 units along the line of fire from the muzzle, each flying at about 2,440 a tick (`0x4206d1`: moves by its velocity; the one whose size byte is 10 makes the impact flash `0x423720` (size 20, 30 ticks) where it ends); the Plasma Gun's second mode `0x427810` (weapon 43): three `A_PLSMA1.3DI` cards (type 1, life 4, delays 0, 5, 10, 4,800 wide) and pairs of `A_BLIZ02/03.3DI` (type 12, life 10) at the muzzle and 2,400 and more along the line; the alien weapons (Sting Thrower 23 `0x425400`, Spore Cannon 25 `0x4268b0`, Spike Gun 26 `0x425810`, Shock 29 `0x423d80`, Combot 12) are untouched.

### Checked in the executable (no way to run the original here): sounds of MoveWorld, the rockets' aim, the acid

* **`MoveWorld`'s sounds** (`0x40f230`, the stack slots tracked through the function): `platform.wav` (volume `0x460440(0x4a)`) is started with **`0x417710(handle, 1)`**, which is DirectSound's `Play(0, 0, flags)` with the flag 1 = `DSBPLAY_LOOPING` (`0x436ef0`: `push flag; push 0; push 0; call [vtable + 0x30]`): **it loops for the whole slide**; after the 84 draws it is stopped (`0x417750`, a `Release`) and **`platform2.wav` (volume `0x4b`) is played once** (`0x417710(handle, 0)`) while the 30 still draws run, then stopped. Done: `GameSounds` loops and stops the first and plays the second once.
* **The rockets' aim** (`0x405100(character, &x, &y, &z)`, the point the type-26/27/61 tick homes on): for a character with a model it is the **translation of the model object's matrix** (`0x42c820`: the matrix through the object's interface, three floats times `0x4b1330`), otherwise the character's own prop position (+0x10, +0x14, +0x18): in both cases the **character's origin, i.e. the floor under him**, not the middle of his body (my earlier assumption of half the body height was wrong); the rocket lands when within 1,600 of it on every axis, so its flash is up to a cell above the floor. Changed in `FigureStage` (rockets and plasma bolts aim at the floor). The grenade's aim is the other one (`0x425ca0`: the occupant's `0x47ad30` above the floor), unchanged.
* **The key case at `0x41d0ba`** that runs the battle start-up again is **not** a window activation: the switch at `0x41c0fc` is a **key** switch (the byte map at `0x41d598`, character code 5 = Ctrl+E), so the start-up runs only when a battle is entered (and on that key); an earlier note called it the window procedure's activate case.
* **Fire points on acid:** `ExecutePoision` takes 2 per call (read); the executable's turn code (`0x419d50`: the unit refresh `0x4781c0` with its +1 recovery, then `0x4312d0`) does not call it, and no other caller of `ExecutePoision` or `0x40f8f0` exists, so **how the real game reaches it every turn is not found in the code**. The user's report is that soldiers on acid are affected every turn; the project applies the read 2 once per turn. What the real number is per turn (2, or 2 less the +1 recovery) is to be taken from a screenshot of the fire points before and after a turn on the acid.

### The aliens' shots (read with the emulator, drawn first versions)

* **Sting Thrower (23) `0x425400`:** five bursts of two `anim` sprites (row 3, type 32, life distance / 1,600 - 1, delays 0, 1, 5, 6, 10, 11 ...) at 1,600 a tick; the type-32 tick (`0x41f52b`) moves a sprite, sets a random column (1...10) and a random size byte (5...40); the code after it, which makes more sprites, was not read. **Shock Weapon (29) `0x423d80`:** five sprites (row 6, column 3, type 69, life distance / 1,600 - 1, five ticks apart) at about 1,640 a tick; the type-69 tick (`0x42059a`) moves one, sets a random size (1...10) and at the end makes a flash (`0x423720`, row 5, size 5...15). **Spore Cannon (25) `0x4268b0`:** one sprite (row 3, size 15, type 22, life distance / 800 - 2, speed 800, rising speed the direction's x 800 + 80 x (life / 2)); the type-22 tick (`0x41f6ec`) moves it, takes 80 off the rising speed and steps the column 0...8, and leaves a trail by `0x428e30` (not read). **Not drawn:** the Spike Gun (26, `0x425810`: 132 blobs of type 46, row 6, which move a quarter of their velocity a tick and show frame 7 - life) and the aliens' trails and impacts (`0x428e30`, the code after the type-32 tick).

### The muzzle is the node "M" (found, drawn)

* The soldiers' character models (`P0_000`, `P1_000`; checked: 38 nodes each) have a **skeleton node and a part called `M`** (no mesh), which is the attachment `0x42c660` asks the model's animation interface for (the string `"M"` at `0x4c10d8`); the aliens' models (`PC_000`) have none, and the creators then use the prop's position plus the body height (`0x477990` false: `0x425d9a`: + 160). `CharacterModel.nodePosition` poses the skeleton and returns the node's place: for a standing soldier about (300, 2,250, 1,800) in renderer space (x, height, forward) from his feet, in the firing animation (`F0`, BREAK at frame 17 and 20) (260...320, 2,540...2,700, 1,900...1,960): **the barrel's tip, about 1,900 in front of him and 2,500 up**, where the project had 1,280 above the floor at his centre. `FigureStage.fireEffects` uses it for the soldiers (the pose at the moment the shot is made); the aliens keep the estimate. *Not done:* the side the cases fly to (it would follow from the node's turn, not read).

* **The Light Plasma Gun's needles (`0x424250`, weapon 16; called as (shooter, target, 3, 2, "M")):** three groups two ticks apart of **nine** `anim` sprites each (row 1, life 8, sizes 2...10, type 74, the head type 73), strung an eighth of the velocity apart from the muzzle, flying at 2,400 a tick plus `rand(-80, 160)` per axis: a comet of rings. Drawn (`BlobSystem.needles`); the head's own tick (type 73) and the impact it makes were not read (it is moved like the others). The creator is also handed the muzzle's attachment name, which is how the "M" of the muzzle section above was confirmed.

### Keyboard shortcuts: Ctrl is Cmd on the Mac (the executable's key switch)

* **The executable never asks for Ctrl.** It imports no `GetKeyState`/`GetAsyncKeyState`; its window procedure (`0x41c0c0`) turns `WM_KEYDOWN` (`0x47eea0`) and `WM_CHAR` (`0x47efa0`) into one small code and switches on it (`0x41c0fc`, byte map `0x41d598`). A Ctrl+letter reaches it only as the control character of `WM_CHAR` (`letter & 0x1f`). The codes: 1 Backspace (also Ctrl+A), 2 Esc, 3 PgUp, 4 PgDn and Tab, **5 line feed (Ctrl+Enter, Ctrl+J) and Ctrl+E**, 6 End, 7 Home, 8-11 Left/Up/Right/Down, 12 Del, 13 Ins, 15-26 F1-F12 (virtual key minus 0x61, so Ctrl+O/P/R/S/T give the same codes as F1/F2/F4/F5/F6), 30 Shift; the cases themselves are 1-6, 8-13, 15, 16, 18-20 and space, plus the typed keys `0-9 * + -`, `E F O P T W`, `b d e f n o p t w`. No text module and no string of the executable names a shortcut ("Ctrl", "Strg"), so **the game shows no shortcut anywhere**.
* **Rule for the Mac:** where the executable's code is a Ctrl combination, the Mac uses Cmd (`ControlKey`, `GameView.performKeyEquivalent`, which takes the key before the menu bar; Cmd+Q still quits); any label would say "Cmd" (`ControlKey.macLabel`). Done: **Cmd+E** (and Cmd+Return) = code 5 = the battle start-up again (`0x41d0ba`: `0x43b730(3)`, `0x43ad20`, `0x41a780`, `0x419d90`, `0x41a980(1)`; `PlaySession.startUpAgain`: the acid for the player on turn and the stored undo states; the project does not reload the mission).
* The other cases of that switch (F1, F2, F4-F6, Del, Ins, the typed letters) work on a **mode** word (`0x4fe274`, 1-6) and a selected unit (`0x4fe2c8`): they look like a development shell, not the player's battle input (which is `0x451240`, already done); they are not ported.

### The Spike Gun's stream (`0x425810`, weapon 26; read with the emulator, drawn)

* From the shooter's body (`0x47ad30` above his floor) to the target's body, points 960 apart along the line (`(the larger horizontal difference - 3,200) / 960 + 2` of them: 12 for four cells); at every point **six** `anim` sprites (row 6, size 5, **type 46**, life 8), the position and the velocity each shifted by `rand(-320, 640)` on every axis; the delay is the point's number / 4 (the stream runs out four points a tick). The type-46 tick (`0x41f66b`) moves a sprite by a **quarter** of its velocity (signed divide) and shows frame `7 - life`. `BlobSystem.spikeStream`, hooked for weapon 26 in `FigureStage.fireEffects` (the same body-to-body line as the rockets, not the muzzle). *Not read:* the impact (if the creator's caller adds one).

### The Plasma Gun's second mode (`0x427810`, weapon 43; read with the emulator, drawn)

* From the shooter's body to the target's body: **three `A_PLSMA1.3DI` bolts** (a vertical hexagon of `fx_4`, type 1, delays 0/5/10) set 2,400 from the shooter and flying along the line at 4,800 a tick with life `(the larger horizontal difference - 2,400) / 4,800` (0 for two cells, 1 for four, 2 for five, 3 for seven, 4 for nine), and **`difference / 2,400` pairs of `A_BLIZ02.3DI` + `A_BLIZ03.3DI`** (the lightning-streak cards of `fx_4`, type 12, life 10) at 2,400, 4,800 ... along it. The type-1 tick (`0x41f5cb`) moves a bolt by its velocity (the project's beam pieces of the Laser have a zero velocity, so nothing changes for them); the type-12 tick (`0x41f0fb`) turns a card by a random angle each tick. `BlobSystem.plasmaStream`; `A_PLSMA1`, `A_BLIZ01` and `A_BLIZ02` are shown with their own picture now (material 13/11), which also fixes the Plasma Gun's impact cards that were drawn flat red. *Assumed:* the cards face along the line (the creator's 2,048 turn is an angle the DLL computes).

* **Shell cases fly to the right of the line** (creator emulator on `0x4247c0` for four directions): the case's sideways velocity is `(direction.depth, -direction.x) * 128` (engine x, depth), plus a rise of 320 + rand(0, 160); it starts at the shooter's body height (2,880) a third of a bullet's velocity behind. This is `side` in `BlobSystem.tracerBullets` (checked: no change needed).

### The aliens' shots' trails (read: `0x428e30`, `0x429430`; drawn)

* **Spore Cannon (type 22, `0x41f731`):** each tick of its flight `0x428e30(x, depth, height, 10, 16)` makes **ten** `anim` sprites (row 6, **type 23**, size 3, life 16, delay 2) at the shot's point, thrown sideways `rand(-100, 200)` on both axes and up `rand(100, 300)`. The type-23 tick (`0x41f870`) moves a sprite by its velocity, takes 50 off the rising speed and shows frame `7 - life / 2`.
* **Sting Thrower (type 32, `0x41f597`):** after its move each tick `0x429430(x, depth, height, vx, vdepth)` makes **two** sparks (row 3, size 5, **type 33**, life 8, delay 1) at its point with the velocity `(-vdepth / 5, vx / 5)` and the opposite (a fifth of the speed, to either side; emulated for two directions). The type-33 tick (`0x41f4e3`) moves by the velocity and shows frame `7 - life / 2`.
* The shock's own flash is already in (type 69); the creator `0x428ed0` (called from `0x41e92c`, `0x41eafa`, `0x41eeda`, `0x41f1b6`) is the model variant of the spore puff (row 0, a model name at `0x4c24f8`), used by other types, not by these shots.

### Fire points on acid (confirmed) and the panic words (`0x474c40`, drawn)

* **The real game's acid takes 2 fire points** (the user's check: a soldier's fire points dropped by 2), which is the `ExecutePoision` number read in the executable; the project's `executePoison` does exactly that each turn, after the turn's +1 recovery (a soldier at the maximum, 3, goes to 1; one that keeps standing in it recovers 1 and loses 2 each turn, to 0). Whether a soldier below the maximum loses a net 2 or a net 1 a turn in the real game was not checked (the user's report was of one drop).
* **The panic words.** The unit panel's status function `0x474c40` takes the unit's fire points (+0x19) first: **0 shows `Txtmod_h` 70 "- In panic"** (red, 0xf800 on 0x6000, like "Out of ammo!") and **1 shows 71 "- Light panic"** (0x9980 on 0x60e0, a darker orange); only with 2 or more come the ammunition (73) and the heat (72) words. The earlier note that 70 and 71 are "not in this game's rules" was wrong. `BattleScreen.drawPanel`, `TextStyle.lightPanic`; headless: `battle:<mission>:fp=<n>`. *Not read:* whether panic (fire points 0/1) has a rule of its own beyond the word (the project's fighting-strength effects stay as they are).

### The Upgrade menu's pips, lamps and fire points (from the user's screenshot of the real menu; drawn)

* **The skill pips are round lamps** (not bars): `uicons.LIB` 19 (4x4, green) for each level the soldier has, in a row centred under the skill's icon, none at level 0; the missing levels of an item's requirement are drawn with `uicons2.LIB` 10 (the 4x4 red lamp, *assumed* for that case: the screenshot shows no missing ones). **The two ammunition bars after "40/40" are part of the weapon-stats frame, `uicons.LIB` 7** (the battle panel's sprite; `uicons2.LIB` 7 has the frame without them), so the menu draws that sprite and no rectangles of its own (the user's correction; the earlier drawn bars were wrong).
* **The fire-mode lamps**: `uicons.LIB` 24/25 (22x13, "A" and "B" with a red and a green lamp; 25 has A lit, 24 has B lit) sit at the left of the weapon's bottom row for a weapon that has a second mode (`weaponToggles` to another weapon, e.g. the Rapid Fire Machine Gun); the project draws 25 (mode A) there. *Position assumed* from the screenshot (the screenshot's layout is scaled and cropped, so its pixels are not exact).
* **The fire points next to the portrait are the soldier's own** (screenshot: Maxon, 9): `max(3, experience / 12)` (`0x475120`), not a fixed 3.
* The screenshot also shows a sixth button "Commend Unit" (Commendations 1) and "Buy Item" (a place with items), which the project shows only in those conditions; the name sits in a wide boxed field; both differ from the project's picture and were not changed here.

* **The fireball between the damage and the ammunition is also part of `uicons.LIB` 7** (user's correction): no extra sprite is drawn for it (the project drew `uicons2.LIB` 23 there). The armour value in the silver badge sits 1 px lower (y 293).

### The gauge `0x474850`: experience segments, skill lamps, rank bars and commendation ribbons (read; drawn in the battle panel and the Upgrade menu)

From the user's screenshots of the Upgrade menu (ribbons above the star) and the function itself, `0x474850(x, y, experience, skill points, commendations, rank)`, called by the battle's unit panel (`0x4757e0`) and the Upgrade menu (`0x4591c6`, x = 275, y = 278), draws with the same library (`uicons.LIB`), H = the height of sprite 8 (50):
* sprite **8**, the gauge frame with the star, at (x, y);
* **experience / 12** (at most 12) amber segments, sprite **9** (5x2), at (x + 7, y + H - 4 - 4 i) from the bottom up;
* **skill points / 12** rows (the byte at +0x18 holds 12 a level; at most 12) of two red lamps, sprite **10** (4x4), at (x + 2, y + H - 5 - 4 i) and (x + 14, same);
* above the star, from (x + 23, y + H - 24) going up by 7: sprite **18** (11x5, a dark ribbon) for each **commendation** of the soldier (the byte at +0x38 of his record, which "Commend Unit" `0x45ae00...` raises by 1 together with his skill points +12 and one of the player's decorations -1), and over the first ones the **rank bars**: sprite 16, 15, 14 (grey, grey, yellow) for rank 1, 2, 3, the rank being `0x475550`: 0 below 40 experience, 1 from 40, 2 from 60, 3 from 100. The Upgrade menu's "Commend Unit" is disabled once the soldier's commendations reach his rank (`0x4583e9`) or his skill points 120.
* `Canvas.drawGauge` (`Gauge.swift`); headless: `upgrade:<mission>:exp=<n>:skill=<n>`. The project keeps no commendation count per soldier yet (0 ribbons), so only the rank bars show.

### Commend Unit (`0x45ae00`...; done)

* **Where the commendations come from:** the mission scripts. `SetGameControl (11, n)` (14 shipped scripts set it to 1, `_C_107` to 2) gives the squad *n* decorations when the mission is won (`0x43bb4a` adds them to the player's decorations byte `0x509efc`, the "Commendations: n" of the Upgrade menu header); the commendation screen announces them. So it is a reward of particular missions, not a roll.
* **Spending one** ("Commend Unit", gadget 5 of the Upgrade menu): the soldier's commendation byte (+0x38) +1, his skill points (+0x18) +12 (a point of the project's), the player's decorations -1. **The gadget is destroyed (not shown) unless** a decoration is left (`0x43b0f0`), his commendations are below his rank (`0x475550`: 0 under 40 experience, 1 from 40, 2 from 60, 3 from 100; `0x4583e9`) and his skill points are under 120 (`0x458416`, 10 of the project's points).
* `Roster.commendationList` / `commendations(of:)` / `canCommend(slot:)` / `commend(slot:)` / `Roster.rank(experience:)`, kept with the soldiers (a recruit starts with 0, the dead leave with theirs); the button shows in the Upgrade menu (bottom left, as in the screenshot) only when it applies; the gauge draws the ribbons, in the battle panel too (`Combatant.commendations`). A commendation never exceeds the rank, and the rank bars are drawn over the first ribbons at the same places (`0x474850`), so the ribbons hide behind them; the rank bars are what shows. Headless: `upgrade:<mission>:exp=<n>:dec=<n>:commended=<n>`.

* **Checked in the executable: a commendation gives exactly one displayed skill point.** The Commend Unit handler (`0x45ae32`...`0x45aea5`) does three byte updates on the soldier's pool record: +0x38 (commendations) `inc`, +0x18 (skill points) **`add 0xc`**, and the player's decorations -1 (`0x43b120`); the only other call in it, `0x470e60(0x6e, unit)`, is a unit-event call (index below 400) that does not touch the skills. The Upgrade menu prints "Skill points left" as **+0x18 / 12** (`0x45935d`: the byte times `0x2aaaaaab`, shifted: a division by 12, formatted with `%d` from `0x4c11cc`), as does the gauge's lamp count (`0x474932`), and buying takes 12 a level (`0x475680`). So +12 is one point, as the project's `commend` gives.

### The fire points number, and which cells are poison (the user's 10-round observation)

* **The number** is drawn by `0x474dd0` from the unit's byte +0x19 (arg 8 of the call at `0x4757a4`): **red (0xf800 on 0x5800) at 0 or 1, yellow (0xffe0 on 0x5ac0) otherwise**, "--" for 255; the project drew it amber always, red at 0 or 1 now. The same byte drives the words (`0x474c40`: 0 "In panic", 1 "Light panic"). **Unresolved:** the user sees 1 as the lowest number on the interface, while the code shows 0 for a soldier at 0 (the acid sets 0 from 1 or 2). Either the user's panic soldiers show 1 with "In panic", which the code does not explain, or my reading of the order of events is off.
* **Per turn:** the start-up `0x419d90` also takes the undo-turn snapshot of the first player's turn (`0x419e2d`), so it is a per-turn routine; its only `ExecutePoision` call (no other call, no pointer to it anywhere in the image; the mission script `_C_118` has no poison command) is the one the project makes after the turn's recovery. No random number is used by `ExecutePoision` (-2, floor 0), by the recovery `0x478230` (rest +1, banner +2 or plain +1 above 0, never past the maximum), nor by `0x47b150` (-1 per damaging hit). The variation the user saw comes from hits during the aliens' turn, rest, and the zero rule.
* **Not every acid-looking cell is poison.** The map's own classes (`terrain:_C_118`): class 6 (Poison) 186 cells, but the hall also holds class 1 "Free Place" cells (the wood pallets, and the corridor at x 23 where the squad starts) and **class 0 "Undefined" cells (type 0, delay 0, walkable)**: x 9-14, y 15-24 round the inner rooms, and the cells at x 24-26, y 14, 24 and the left edge. A soldier on one of them is not poisoned and recovers: fire points go **up** by 1 or 2 though he stands on "acid" (the user's observation); the project reads the same classes per cell. A picture of the classes: `scratchpad/nest_terrain.png` (green poison, yellow free place, grey wall, black undefined, blue deep hole).

* **Confirmed against the real game (the user's 10-round observation of 7 soldiers, with the corrections the user made after re-watching):** the number shows 0 for a soldier in panic (red at 0 and 1), the words follow it (0 "In panic", 1 "Light panic", none from 2); the sequence is the end of the player's turn, the aliens' turn, the acid, then the player's turn; a soldier at 0 goes **straight to 2** after a rest or with a banner and otherwise stays at 0; fire points that went up were of soldiers not standing on poison cells (look-alike cells of class 0 or 1). No dice are involved: the variation is the aliens' hits (-1 each), rest, banner and the zero rule. `GameState.executePoison`, `Roster`/`recoverFightingStrength` and the panel's words and colours already follow this; nothing was changed.

* **The skulls turn clockwise** (the user's observation, seen from above with north up the screen; `BlobSystem` type 37, which the heal's crosses share, now turns by -102 angle units a tick in the project's x/z). The **ring of arrows** (type 14, alerts, skill-up, camera circle) turns by 20 x the ticks left; its sense is *assumed* to be the same function and sign as the skulls', so it is clockwise too. The Fire Wheel (weapon 44) has no turning sense: its ring of fire cards spreads outward from the cell (`FireWheel`).

* **Bug fixed: "Out of ammo!" without anyone being out of ammunition** (user, `_C_100`). The words of the alert (`Txtmod_h` 6 "Weapon runs hot!" / 7 "Out of ammo!") were drawn for *every* camera circling that ran while the interface was in mode 3 (the computer's turn, or a seen alien walking): the skill-level, heal and acid cinematics have `hot` false, so they showed text 7. Now only a real weapon alert (`Cinematic.isWeaponAlert`) shows them. *Not reproduced headless:* this is the cause found by reading the drawing code; a real alert (a unit's last round, `0x46d090`: ammunition 0, or the heat at its limit) is unchanged.

### `_C_101`: the squad, the lever, and two reports (user)

* **The squad was missing.** `GameState.defaultSquad` took any map with a human unit of its own as "places its own squad" and gave no roster soldiers. `_C_101` has **one** soldier of its own at (4, 12) and three deployment cells (4, 9)-(4, 11): the real game deploys the three campaign soldiers and the map's soldier is a fourth. The rule is now: only when the map's own soldiers stand **on** the deployment cells (`_C_118`: four of its six cells, `_C_154`/`_C_157`/`_C_160`/`_C_161`/`_C_163`...) do they stand for the squad and the roster is left out. Maps whose own soldiers stand elsewhere (`_C_101`, `_C_102`, `_C_103`, `_C_106`, `_C_107`, `_C_109`, `_C_113`, `_C_117`, `_C_119`, `_C_126`-`_C_128`, `_C_143`-`_C_149`...) take the squad. *Assumed:* maps with some soldiers on the cells and some off (`_C_111`: 1 of 4) take none, as before; `shot squads` prints each map's numbers.
* **The lever at (12, 12)** (cell points 31; the mission script's `Use` handler checks the cell (12, 12) and the progress word in cell (0, 0), 100) opens both tubes and inserts the first alien when a soldier **stands next to it facing it** (a test of the engine does exactly that and passes). A soldier has to face the cell (`usableCell`, the hand cursor's rule `0x47b410`); with the squad missing, the map's lone soldier at (4, 12) was the only one to try with.
* **No "Prepare for battle" screen in a campaign** (user): the briefing's start button now goes to the loading screen directly in a campaign (the mission-control screen, `Txtmod_b` 10 "Prepare for battle", stays only for instant-action and arena games, which have no main map to build a squad on).
* **Scan markers:** the green spikes for aliens nobody sees need a soldier with the Scan Module (5 cells) or Long Range Scan (7), the executable's rule (`0x4794b0`: the flags +0x21 and +0x22 of the observer); a campaign squad starts with neither (the Scan Module is bought at the first upgrade place). The compass's green crosses for unseen aliens are always drawn.

### The Scan Module in `_C_100`, the experience message's moment, and the defence shield (user reports)

* **`_C_100`'s soldiers carry their equipment in the map file.** The three soldiers on the deployment cells are the map's own units (so no roster squad is added), and their records have the flags: Sgt. Bratt the Scan Module (+0x21), standard armour and a small medic kit; Human Soldier (1) light armour; Human Soldier (2) a light stimulant. Nothing in the start-up adds or removes a scanner (the only direct write of +0x22 is the Jet Pack's `0x475603`; equipment otherwise comes with the copied record). **Only Bratt scans** (the flag is read from the *observing* soldier, `0x4794b0`), range 5, so the markers are Bratt's: at the start the two aliens at (12, 12) and (13, 13) (3.2 and 4.5 cells away) are marked, none else. `visinfo:` now prints "marked by a scanner".
* **The experience message comes when the fight animation starts.** In the attack routine (`0x40bd60`...) the attacker first plays a preparing animation (`0x4055e0`, a third of its length in draws), then the message is formatted into `0x4fc020` (`0x40bf15`), then the fight loop runs with the frame renderer drawing it (`0x40bb79`). `FigureStage` set it when the happening began, i.e. while the soldier was still turning towards the target; now it is set when the fight animation starts (a test pins it). The preparing animation itself is not played here.
* **The defence shield** is `mp.LIB` sprite 49 (0x31, a small yellow shield). The cell overlay (`0x417f93`...`0x418930`, run over every cell of the map) draws for each living soldier of the player to move, at his cell: with state byte +0x41 = 1 (defence) sprite 0x31 **in place of** the green corners (0x33), else with a status effect (+0x40 not 0) sprite 0x32 (50, a red ring), and for state 5 sprite 0x36 (54) beside it; a soldier with action points left also gets a white hit-point number (`mp.LIB` 0-15) and the corners alternate with sprite 0x34 (52) on the 100 ms counter. So the shield shows on **every** defending soldier, selected or not, and goes with the other markers while something moves. Done: the shield (`BattleScreen.drawCellMarkers`, `battle:<mission>:defend=<n>` renders it). *Not done:* sprites 50 and 54, the hit-point number and the corners' blink (read, not drawn).

### Using doors and levers (`ExecuteUse` cases 8-10; the `_C_101` report)

* **The Use button toggles doors and levers itself, before the script's `Use` handler runs.** `ExecuteUse` (`0x46dc60`) maps the cell code (less 11, byte table `0x46e1dc`, jump table `0x46e194`) to a case: **30...33 one case (8)** that calls `0x46d170` -> the door sequence **`0x410a20`**, **36 case 9** (code becomes 37, lever animation `0x416ad0`), **37 case 10** (becomes 36), 34 and 35 nothing of their own; then the common tail sets the script variables (`0x41` = 4 "use", `0x42`/`0x43` the cell, **`0x44` the cell's code as it is now**) and runs the script (`0x43f6e0`).
* **The door sequence `0x410a20`**: an *odd* code (31 closed, 33 jammed closed) goes down by one, the cell record's type byte +0xd becomes 1 (free) and its height word (+1) 0, the prop (the door model, found by `0x406f20` within 5,000 of the cell) slides 100 a draw with the sound `0x43`; an *even* code (30 open, 32) goes up by one, the type becomes 2 (wall) and the height rises by 3,200 (`0xc80`). So a door is opened and shut by using it; the aliens' open-door step (`0x40a600`) calls `0x410a20` directly (`0x40a6b5`) and **not** the script.
* **Why Use did nothing in `_C_101`:** the plain doors (6, 10) and (7, 11) have no line in the script's `Use` handler (it only knows the cell (12, 12)), and the project spent the point without opening them. Now `GameState.toggleDoor` / `toggleLever` do what the sequence does (the slide itself is not drawn; `Battlefield.doors` shows the state; sound cue `door`). The scripts of `_C_107`, `_C_115` and `_C_154` test the lever's code (36 and 37) and now see the *toggled* one, as the executable's do. *Not modelled:* the door model's slide, the lever's turn.

### The computer's turn: the order of events, the red bar, and the typed briefing (user reports, checked in the executable)

* **Who acts when** (`AISystemControl` `0x409940`, done earlier): two passes, in each the range classes 0...5, in each a sweep over the unit list (index order); a unit with no points left is skipped, the others run their order's steps (attack `0x40a440`, move `0x40a750`, defend `0x40a710`, end the turn `0x40b380`); the sweep repeats while some unit has just run out of points. The units that still have points at the end end their turns (`0x409c56`).
* **When an alien strikes and when a defender fires (validated).** The attack step plays the whole shot first (`0x46b450`: animation, roll, damage), then pays the points and **only then** calls the defenders' reaction (`0x46cca0`, `0x40a5ac`). A move does the same: the walk `0x46e220` runs to its end, the unit's flag +0x39 is set to 3 and then `0x46cca0` runs (`0x40ac80`). There are exactly five callers of `0x46cca0` (a soldier's walk, jump and shot, an alien's move and shot) and the walk itself never calls it: **no soldier fires at an alien while it is still walking, and none fires before an alien's shot.** What is seen as "defence before the strike" is the order *move, then answer, then attack*: an alien that walks into view is answered when its move ends, and its next step (the attack) comes after that. Done that way here already (`reactionFire`).
* **The red bar** (`0x47da00`, the interface callback `0x47c2c0` of `AISystemControl`): 22 cells of `vp.LIB`, `1 + 21 * done / total` lit with `done` = the living units of the computer whose points are **not** their full allowance (`0x477fb0`: `+0x15` against `0x475160`) and `total` = all its living units (`0x477bf0`); the shown count is the larger of the new one and the one stored before; `progress.wav` when it changes. **It is called**: once before the first unit (`0x40996f`), **each time a unit's points have run out in a sweep** (`0x409bc8`) and for each unit the closing loop ends (`0x409c84`). So the bar grows by 21/total of a unit that has *used any points*, at the moment that unit is done, and is full after the last one of the closing loop, still in the computer's turn; the interface then goes back to mode 1. (Before this the project counted walks and shots, and the bar vanished before it was full.) Now `Happening.progress(done:total:)`; the full call is held a third of a second (estimated) so the bar can be seen full.
* **The briefing is typed** (the user: the text comes slowly, with a sound). The briefing page's text is a *message window* made by `0x43eab0` with its typing flag clear (`0x456d96` mission page, `0x456de0` tips page): the box's three limits (`0x50b4c4` characters, `0x50b4c8` **words**, `0x50b4cc` lines, -1 for none) start at -1, **1**, -1 and the window's draw (`0x43f0c8`) adds one to the word limit each time it is drawn; the loop that draws it is held to **30 draws a second** (`0x47f2e0(10, 30)` at `0x454d12`). The text drawer (`0x43e0a0`) counts a word at each space and stops at the limit, and for each word beyond those shown before it plays `textbeep.wav` (`0x43e3b8`, DirectSound `Play`, which does nothing while the buffer still sounds, so the 0.116 s beep runs on in pieces). So: **30 words a second, the beep running while it types**; the pictures and captions are not part of it. Done: `ScreenPainter.briefing(words:)`, `GameController.briefingWords`.
* **The typing beep and the briefing voice (user report: the voice stopped after two words).** `AudioEngine` handed its eight voices out round-robin and stopped the one it took, so the beep that restarts every 0.116 s cut the briefing's voice off after about eight beeps. A sound now takes a free voice first (it knows when each ends; 16 voices); the oldest is cut only when all are busy. **Volume:** the executable loads `textbeep.wav` (`0x43bfba`) and the briefing voice (`0x456ea3`) with the same call, `0x436b60(slot, path, 2, 0x460440(...))`, whose last argument is the **effects volume** option for both, and plays the beep with a plain `Play` (`0x43e3b8`) that sets no volume or pan: the binary has the two at the same level. The file itself is louder (RMS about 0.21 against 0.08-0.09 for the voices), which is what is heard; no lower level was added.

* **Buying equipment pays only the new item (user report: 80 points, a 30 item, 60 left).** The Upgrade window's equipment path (`0x45a970`) debits the item's cost (`0x43b060(player, cost)`, cost byte of the item table `0x517bd0`) and calls `BuyEquipment` (`0x4755d0`), which clears the group's flags without giving anything back; only the **weapon** path refunds the old weapon (`0x45aac7`, `0x43b010`). `Roster.buyEquipment` refunded the replaced item of an exclusive group (*assumed* earlier, noted as such); that is removed, so 80 - 30 = 50 whatever the soldier carried.

### Corrections and the battle's sounds, deployment and camera pan (user reports)

* **Correction of the `_C_100` note above ("the soldiers' equipment is in the map file"): wrong.** `_C_100` has **no human units of its own** (`recbyte:_C_100:0x45`; the soldiers `visinfo:` printed were the project's stand-in default squad with `Loadout.standard`, whose first soldier carries a Scan Module). In a campaign the three soldiers come from the **pool** (`CreateUnitPoolForCampaign`: Bratt, West, Maxon with no scanner; West a small medic kit), and `0x477930` copies a pool record into the level as it is, so **nobody scans until a Scan Module is bought** (the Supply Shuttle place). With one the markers work (`MissionOneZeroZeroScannerTests`: with the module aliens within 5 cells are marked, without none). The first mission's deployment screenshot showing 8 markers is therefore not explained by `0x4794b0` (the placement-cell watchers with range 7 stay an assumption).
* **`_C_101`'s lone soldier stands at (4, 12)**, outside the three red cells (4, 9)-(4, 11), so the roster's three deploy and he is a fourth who is already on the field. Deploying moved *him* (the selection began on the first soldier of the list, who was he), so he left (4, 12) and the fourth roster soldier was never placed ("deploy all soldiers first"). Now the selection starts on the first soldier still to be placed, and a soldier standing outside the red cells is never moved by a placement click.
* **A shot's sounds go with its picture.** The weapon's sound is played when the fight animation starts (`0x417710(handle, 0)` at `0x40e217`, just before the fight loop `0x40e23c`...), not when the turn's events are queued; so are the footsteps (when the walk begins, not for a walk out of sight) and the ricochet / damage / alien cry (when the shot lands). `FigureStage.onShot`, `onImpact`, `onWalk`, `onHurt`.
* **The attack camera (read, not yet drawn).** The attack routine (`0x40bd70`, the camera part `0x40bf77`-`0x40c520`): it reads the camera (`0x403780`), then chooses by a coin (`rand(0, 10) >= 5.0`, `0x4b11d0`; in a network game by whose unit it is) between two views: **behind the attacker** (the eye `2,400` (small unit) or `5,600` (large) behind him along the line to the target, at his height plus the unit height scaled by the line's slope, looking at the target's top) or **behind the target** looking back at the attacker (the same distances on the other side); `0x453730` makes the view, `0x40eee0` takes the camera there. Its second half (`0x40c27d`...) is the case without that cinematic (the target is a computer unit): the camera only keeps both ends in the picture (`0x403960` projection, `0x453050`, `0x4529d0`). *The six distances' use and the second half are not decoded in full.*
* **Panning while giving orders.** The right button now pans the picture in every view (it leaves the unit and user views for the free view); the up and down arrows pan forward and back, `[` and `]` sideways (two cells); the turning is on the arrows left and right (90 degrees), A and S, the pitch on W and X, the wheel zooms. *Assumed:* the executable's own gestures for "camera position" (`Txtmod_h` 21) were not read.
* **The attack camera is drawn** (`FigureStage.startShotCamera`): when a shot's fight animation starts, a coin (`rand(0, 10) >= 5`) picks the view behind the attacker or behind the target (distances 2,400 / 5,600 for a large target, the units' eye heights; the alien's shots only when the squad sees him); it cuts to the view and back when the shot ends (the executable glides; the second half of `0x40bd70`, the view for shots the player's camera only has to keep in sight, is not done).
* **Camera limits (user: not from underneath).** The mouse orbit allowed a pitch of -1.5...1.5 (under the ground); now every camera change goes through `BattleScreen.limitCamera`: pitch 0.25...1.45 rad (14 to 83 degrees) and distance 3,000...48,000 from the target. *Estimates*, the executable's limits were not read (its views are the four user views at about 31 degrees and the free view at 82).

### The camera's gestures and limits, read from the executable (user request; replaces the invented ones)

* **Where.** The mouse-move handler of the battle (`0x41b98d`): with the right button not held it does the hovering (`0x450f10`, `0x471d10`); **with the right button held** (`0x45f000` = byte `0x511b09`) and while nothing moves (`0x406c10`) it calls the drag routine **`0x452500(dx, dy)`** with the pointer's movement in pixels (`0x45ef30`, `0x45ef40`). The mouse messages the handler takes are `0x201`...`0x206` (the two buttons): **no wheel, no middle button.** The keyboard of the battle (`0x451240`, byte table `0x451430`): the arrows Left and Right (codes 8 and 10) step the view direction (`0x452960`); Up, Down, PgUp and PgDn do nothing; the letters are the unit and view commands already done. There are no keys for pitch, zoom or pan.
* **The drag by mode** (`[0x5106d8]`): **mode 4, free view**: the focus moves 300 units a pixel in the drag's direction (x += 300 dx, depth -= 300 dy), then `0x453420` clamps it. **Mode 2, user view**, right button alone: the eye and the focus move together 80 units a pixel along the picture's directions (`dir` from `0x46d400`: forward `f`, sideways `(f.z, -f.x)`: the camera goes the way the pointer goes), each axis only if the *eye* stays inside the limits; with the **left button also held** (`0x45efe0`): the eye's height changes by `-dy x 64` (`0x452710`), kept between the focus' height less 4,800 and `[0x4fd0f4]` (19,200, set at `0x41994a`), and the view turns about the *eye* by `3 x dx / 4096` of a turn (`0x4039a0` on the eye-to-focus vector, the focus moves). **Mode 1, unit view**: the aim turns about the eye by `5 x dx / 4096` of a turn and rises `10 x -dy` units (no limit). Modes 0 (overview) and 3 do nothing.
* **The limits** (`0x453320`, the camera's start-up): x and depth between **800** and `(size - 1) x 3200` (`0x419a60` and `0x419a50` are the map's width and height; `0x453420` clamps the focus to them, the user view's pan tests the eye), height between 800 and `[0x4fd0f4]`. Nothing keeps the pitch above the ground: the eye may be 4,800 below the focus, about 10 degrees below the horizontal at the user view's distance.
* **Done** (`BattleScreen.rightDrag`): all of the above; the **left button** is also "Option held" on a Mac (no second button on a trackpad), the *sign* of the turn (a drag to the right turns the view to the right) was not traced (the engine's angle sign is unknown). The mouse wheel is **not in the executable**: here it moves the user view's eye height (a step as 20 pixels of the both-buttons drag). **Removed as invented:** the right-drag orbit, the keys A S W X + - , the arrows Up and Down, `[` `]`, and the pitch and distance limits of the previous note.
* **The attack camera, corrected.** Arguments of `0x40bd70`: attacker cell, target cell, **a flag (arg 5) that makes the cinematic**, and the experience. The two views and their heights are as in `FigureStage.startShotCamera` (the distance by the size of the unit the camera stands behind; both heights use the *attacker's* height), the camera is **sent with the script's glide (`0x40eee0`) and left there**: nothing in the function puts the old camera back, so the shot's view stays until the next selection or move moves it. What is not known: what the flag (arg 5, from `0x46b450`) is; here it is "a soldier's shot, or an alien's the squad sees".

### Supply places open the Unit Menu, dialogues stay on the map, rings stay in the window; `_C_101` has no fourth soldier; Bratt scans (read and user reports)

* **A supply place ends in the Unit Menu, not the Upgrade menu (corrects the note "An equipment place on the main map ends in the Upgrade menu" above).** `LocationHandling` (`0x45c7d0`) cases 1-8 and 210-216 run the flight, read the camera back and call `0x45c0c0`, which sets game state 4 and installs `0x4595f0` as the window's draw function; that function prints the nine soldier rows (`[0x510bb0]` is the first row) and is the Unit Menu. The click handler for state 4 (`0x45a770`, table `0x45bdb0`, gadget table `0x45be88`): a row (gadgets 10-18) stores its index in `[0x510a48]` and calls `0x45bf20(1)`, which opens state 2, the Upgrade menu, for him; gadget 29 (Back) goes to `0x457590`, the main map, in a campaign game (`0x43b740` = 1), else to `0x4578c0`. The Upgrade menu's "Back" (gadget 19, `0x45b583`) also ends at `0x457590`, and its "Select Unit" (gadget 4) calls `0x45c0c0`, the Unit Menu again. Done: `GameFlow.openUnitMenu`; Back from the Unit Menu in the campaign goes to the main map.
* **A dialogue place is not used up.** `LocationHandling` for the places 10-23 only calls the sequence player (`0x456fc0(n)`) and then falls to the common end (`0x45ce75`); nothing marks the place done. The project had added "First Action" (place 10, `Dialog_02`) to `done` when entered, which removed it from the map; now it stays until the campaign step that no longer lists it.
* **The rings and names of the places are painted only inside the picture's window** (518 x 306 at (65, 57)): sprites are clipped to it, a name is pushed inside it, and a place outside the window cannot be picked, so turning the map never paints over the plate's decoration. *The window clip is the user's request, not read from the executable.*
* **`_C_101` has no fourth soldier (user's report).** Its one soldier record, "Human Soldier (1)" at (4, 12), has **0 hit points** and stands off the three red cells; every campaign map's soldier placeholders have 0 hit points (the ones on the red cells are the squad's places). Now such a record off the red cells is left out (it is the map's last record, so no index moves), and the squad is the three of the pool. The earlier reading ("the map's soldier is kept as a fourth", from the c101 deployment fix) was wrong.
* **Bratt has a scanner from the start (user's report), against what the executable's pool shows.** `0x4789b0` zeroes the equipment flags (+0x21...+0x35) of every pool soldier and `CreateUnitPoolForCampaign` sets only West's +0x30, and `0x4794b0` needs +0x21 (Scan Module, 5) or +0x22 (Long Range Scan, 7) on the observer, so by the code nobody scans. The user sees the hidden aliens of `_C_100`/`_C_101` once Bratt is deployed, so `Roster.campaignStart` gives him the Long Range Scan (*a guess which one: 7 cells comes closest to the 8 markers of the first mission's real deployment screen; from the three red cells it gives 5-6 of the 10 living aliens, the Scan Module 2-3, so neither explains 8*). The earlier assumption that the red cells themselves scan out to 7 is gone: before anyone is placed nothing is marked.

### The camera's open points, checked (the attack camera's flag, the turn sign)

* **The attack function's fifth argument is not "a shot the squad sees"; it marks reaction fire.** `0x46b450(x1, y1, x2, y2, flag)` passes its flag on as the fifth argument of `0x40bd70` and is called with 0 by a soldier's own shot (`0x473197`) and an alien's (`0x40a56f`), and with 1 by the two reaction-fire calls (`0x46cdfe` in `0x46cca0`, `0x46d080`). In `0x40bd70` the flag (a) picks the attacker's preparing animation (`0x40be44`: 0 -> mode 3, 1 -> mode 6) and (b) switches on the **cinematic camera** (`0x40bfaf`: `test eax, eax; je 0x40c27d`). So the coin-flip camera behind the attacker or the target plays **only for reaction fire** (a soldier in defence firing at an alien that comes into view, or a defending alien). For flag 0 the second half (`0x40c27d`...`0x40c4f8`) runs only when the attacker is a computer unit (`+0x45 == 0xff`): it places the *unit-view camera* (`0x4529d0`, kind 9 or 5 near a target within 3 cells and 4,800 height, otherwise the smoothed path `0x46d400`), and it is skipped when the free camera is on (`0x4536d0 == 4`); a soldier's own shot moves **no camera at all**. Done: `Happening.defenceFire` (emitted before the shot of a reaction), `FigureStage.startShotCamera` only for it; the alien's unit-view camera for its ordinary shots is *not* drawn.
* **The turn's sign is read.** The two-button drag (`0x452500`) rotates the vector from the eye to the focus in the (x, depth) plane by the angle word `3 x (the pointer's x now less before)` (`0x4039a0`: `_E3D_init_matrix_RzRxRy` with the angles negated first, `0x411bf6`, then `_E3D_c_rotate_coordinate`). Run in the emulator with the engine's own sine table (`Video/*/IMG/TRIG.IMG`, `sin(2 pi i / 4096) x 16384`, checked): a positive angle turns (1000, 0) into (817, -576), x towards smaller depth rows, i.e. clockwise seen from above with the larger rows to the north: **dragging right turns the view to the right**, as built. Not re-read: the unit view's look-around gesture (`5/4096` per pixel across, 10 units per pixel up and down), whose sign is still the same assumption.

### `_C_102`: Casso, the door and the tube; the alien shot's camera; the unit view's look sign (read)

* **Casso joins the squad (user's report, mechanics read).** The map file places one named soldier, "Casso" (type 0, weapon 1, light weapon 1, 5 hit points, owner byte +0x45 = 0 = the player, at (7, 11), off the three red cells) whose record byte **+0x4d is 1**. He is a unit of the player like the pool's three, so he is playable from the start (nothing has to place him). At the end of a campaign mission (`0x45d46a`, game type 1) `0x478e50(0)` walks every cell of the map and, for each unit whose owner byte is the player's, recomputes its derived bytes (`0x4759e0`) and calls `0x478f20`: a unit whose **+0x4d is not 0** is added to the pool by `0x478c10` (first slot whose hit-point byte is 0) and taken off the field (`0x472920`). The squad's own soldiers carry 1 (Bratt 2, from `0x478b06` and `0x47883b`); the aliens, barrels and the 0-hit-point placeholders carry 0; Casso, `_C_103`'s Bakee and Lee carry 1. A dead unit stands on no cell, so it is not saved. So **a map's named soldiers who live to the end stay in the campaign's squad.** Done: `LevelMap.Unit.joinsSquad`, `Combatant.joinsSquad/fromMap`, `MissionReport.Joiner`, `Roster.finish` (the report lists the map's soldiers first; the roster's slots are matched with the campaign's own soldiers only: that was a misalignment); the experience bytes +0x17 and +0x18 of the record are his experience and skill points (10 of them, less than one level of 12, so the roster keeps 0 levels). *Not read:* what the first free pool slot means for a squad of more than the map's grid positions (the next battle takes the first soldiers).
* **`OpenFrontDoor`, `OpenTube` and `OpenPlantTube` change no cell.** The script commands run `0x4112e0`, `0x410f10` and `0x411150`: each looks up the cell's object (`0x404c40`), clones it (`0x406f20`, the parts of the model), plays `tube.wav` (sound 0x47), turns the parts 51 units a draw for 19 draws (the front door's two leaves one way and the other, `+0x2a` and `+0x30`; a tube's lid, `+0x26`), plays `air_current.wav` (0x48) at the tenth draw (tubes only) and ends; **nothing is written to the cell** (its type, height word and action points stay). So the front door of `_C_102` at (19, 10), in the border column, and the tubes at (9, 7) and (9, 15) stay walls (type 2, tubes with action points 70), and the script's `InsertUnit` puts the aliens on the tube cell and on the free cell in front of the door (18, 10). The project had made these cells walkable (an assumption); now `GameState.openedProps` only draws the model open (`Battlefield.doors`), the stage holds 19 draws with the two sounds (`Step.opening`, `Happening.opened`), and the cell stays a wall. `OpenDoor` is the real door sequence `0x410a20` (toggles by the code's lowest bit, see "Doors and levers"); its use on the many action-point-0 cells of other maps is still the old assumption (passable afterwards). *Not drawn:* the swing itself (the model jumps from shut to open when the queue of steps ends).
* **An alien's ordinary shot gets a camera (`0x40c27d`...`0x40c4f8`, read).** The flag of the attack function is 0 here, so the cinematic block is skipped, and (only when the attacker is a computer unit; a soldier's shot moves no camera) the code asks, for the attacker and the target, whether the camera sees them (`0x403960` projects the cell object's point and wants a screen scale between 20 and 100 for the attacker, under 100 for the target; `0x453050` sends a ray from the camera to the cell object 3,200 above it: clear = seen). Then: *same cell* -> if the attacker is seen, `0x4529d0(x, y, 5, 2, 1, 1)`; *both seen and the camera is not the free one* (`0x4536d0 != 4`) -> nothing moves; *within 3 cells and 4,800 (0x12c0) of height difference* -> `0x4529d0` behind the attacker (9, 5) if the target's cell is empty, behind the target (5, 3) if a unit stands there; *otherwise* the eye goes behind the attacker along the 3-D line to the target (`0x46d400`), 3,200 (5,600 for a large unit, byte `+0x4c` -> `0x51c09b`) back, 1,600 above the attacker's height plus the floor under him, looking at the target at the attacker's height above the target's floor, and `0x40eee0` glides there. `0x4529d0(x, y, back, up, kind 1, flag)` is the unit-view camera: the eye stands `back x 1,600` behind the unit along his facing (`0x47abd0` gives the facing's step; **plus 3,200 more when the facing is along an axis**, none on a diagonal), at the floor + his height + `up x 1,600` (capped at the map's top, `0x419b90`), the focus on the unit 1,600 above the floor; then `0x45f270(0)`, the glide `0x40eee0`, `0x45f270(1)` and `0x41d6a0(1)`. Done in `FigureStage.startAlienShotCamera` (the camera's view of a point is "on the screen", `PlaySession.cameraSees`; the scale test and the ray are *approximated*: the executable's are not reproduced, the alien must also be one the squad sees as before).
* **The unit view's look-around sign is read** (`0x452870`, game mode 1): the pointer's vertical movement `dy` changes the focus's height by `-10 x dy` (`[0x5106fc]`), and its horizontal movement rotates the vector from the eye to the focus by the angle word `5 x dx` with the same routine as the two-button drag (`0x4039a0`), whose positive angle was shown to turn clockwise seen from above (see above): dragging right turns the look to the right, dragging down looks down: as built.

### Briefing width, the scanner, hatches and doors, shot timing, the camera's sight (user reports, read in the executable)

* **The briefing's text box is 276 pixels wide** (`0x456d96` and `0x456de0` call the message window `0x43eab0(buffer, 84, 77, height, 276, typing flag, ...)` for both pages). The width was estimated from the first mission's picture; `_C_102`'s picture stands further left and made the pre-broken lines wrap twice.
* **Bratt's scanner is the Scan Module, not the Long Range Scan.** `0x4794b0`: a Long Range Scan (+0x22) shows an alien within 5 cells *outright*, only 5 to 7 cells away as a marker; the Scan Module (+0x21) marks within 5 and never shows one outright. The user sees markers only, so the squad's lead starts with the Scan Module (still *not* in the pool the executable builds).
* **Cell object numbers at or beyond the catalogue are heights, not objects.** The catalogue of world A00 has 45 entries; `_C_101`'s cells with numbers 77, 78 and 100 hold 19,840, 20,000 and 25,600, the heights of what stands there (the user: the "stray doors" at (10, 5), (19, 5), (10, 15), (19, 15) are tall columns). `Battlefield.resolveObjectName` falls back to `L100EA00` (a door) for such a number, which showed the columns as doors. Door models are now drawn only on cells whose action points are a door's (30...33) or that a script opens by name (`MissionScript.openTargets`); *the columns themselves are not drawn* (no model is known for them).
* **The shot's sound starts a third into the fight clip.** `0x40bd70`: the preparing animation `0x4055e0` starts the clip, the loop `0x40bec9` draws `length / 3` times (`0x405460`: the clip's length; at least once), and only then the weapon's sounds are played (`0x40e1e8`, `0x40e217`) before the fight loop `0x40e2f2`. The stage played them when the clip began.
* **An alien's model vanishes as its splatter starts** (the user's report of the original): at the impact (`spawnEffects`) and at a blast's `hurt`; a soldier still falls for 0.7 s.
* **The turn's end resets the camera.** When the computer's progress has ended and the stage is idle, the user view goes back to the selected soldier (`enterFollowView`); the executable refreshes the camera for its mode at the start of the turn (`0x4533d0`: overview, unit view `0x451150`, user view `0x4510a0`, otherwise `0x450f60`, the user view standing on the soldier with `0x4529d0(x, y, 8, 7, 0, 1)`, the "next unit" camera). *Not found:* the exact call at the turn's start (the end-of-turn handler `0x47dc60` ends in `0x47ea90`, which loads a picture, not the camera).
* **`OpenDoor` is the door sequence** (`0x4420c0` calls `0x410a20(x, y, -1, -1)`): it toggles by the lowest bit of the cell's action points whatever the code is (odd -> one down, type 1, height 0; even -> one up, type 2, height + 3,200), 10 draws with `door.wav`; the scripts set the code (31 opens, 30 shuts) and the type and height themselves. `GameState.doorSequence` does it (and `Happening.doorMoved`); the slide itself is not drawn.
* **A tube lets out smoke** (`0x423770`, called at the tenth draw of `0x410f10`): 15 sprite blobs of `anim` row 4, type 10, size 20 x 160, life 10, one more tick of delay each, sideways speeds `rand(-48, 96)`, rising `rand(320, 160)`: `BlobSystem.tubeSmoke`. With `tube.wav` at the start and `air_current.wav` (the hiss) at the tenth draw, as before. *Not drawn:* the lid of the hatch swinging open (the prop `L045EA00` has no moving part in the decoded model).
* **The camera's sight is the executable's test.** `0x403960` projects the cell object's point with the engine's own projection (`0x4112a9`: nothing at or behind the near distance; `x = (a + offset) x f / depth + centre`, the row `y` likewise, down); the attack function wants `y` strictly between 20 and 100 for the attacker and under 100 for the target, then `0x453050` sends a ray from the eye to the point 3,200 above the cell object (`0x403e90`, the collision walk `0x453490`) and wants it clear. Done in `BattleScreen.session.cameraSees` with `RayScene` (the battlefield's own triangles). *Open:* the executable's ray meets the engine's collision objects, which this scene mesh stands in for (the same models, without the dynamic doors and units).
* **Other triggers** of the script: every script event the executable names (`Dialog_0` 100 is empty in all scripts) is fired; every command and condition of the shipped scripts is known (`OriginalScriptRunTests`). *Not checked:* whether the executable also fires `MoveUnit` for the computer's units (this port fires it only for soldiers and the jet pack).

### Door slides and swings are drawn; the columns are not yet (from the user's screenshot of `_C_101`)

* **Slides and swings are drawn now** as a straight blend of each door model's leaves between their shut and open places (`Prototype.blended`): the door sequence over 10 draws, a tube's or front door's swing over 19 (`FigureStage.doorPoses`, `PlaySession.redrawDoors`). The state is ahead of the picture, so a door stays at the pose of its step until the whole queue has played. *Approximation:* the executable's swing turns the parts (51 units a draw about the part's own axis), the blend moves each vertex straight from the shut place to the open one; the slide of a sliding door is linear in the executable too.
* **The tall columns of `_C_101`** (the screenshot: a tall lattice column left of Bratt and another in the next room) are **still missing**. They are not the door models (see above) and the 8-vertex boxes `L030`...`L032` are not them either. They are scene geometry that the battle view drops with the roofs: `RenderMesh.append(skippingAbove:)` leaves out every polygon whose mean height is above 9,600, and a tall column's faces (0...25,600) have a mean above it. Keeping the narrow ones (under 1.5 cells across, standing on the floor) brought back a tall *black* slab: the column's lattice texture needs the engine's masked drawing (black see-through, like the character atlases), which the scene shader does not do for scene polygons. Not shipped (the slab hid the view). To do: find which polygon kind marks the masked ones (`_E3D_c_draw_texture_polygon_masked`), draw those with the key, then keep the narrow tall faces.
* **Also open:** the hatch's lid swinging (no moving part decoded for `L045EA00`); the executable's own collision objects for the camera's line; whether the executable fires `MoveUnit` for the computer's units.

### Shot timing at the executable's real speed, `InsertUnit`'s count, the cells' red A, placed cameras (read from the binary)

* **The fight clip runs at 6 key frames a draw, not 1.5.** `0x4055e0` makes the animation by kind: kind 0 (the idle) with speed 2.0 (`0x4059a3`), kinds 1, 2 and 3 (the shot, blow and hurt clips, `0x405ac0`...) with speed **6.0** (`0x405b1e`), played once, and stores the length as the clip's key-frame length times the float at `0x4b116c` (**1/6**, `0x405b26`) in the slot (`+0x14`, what `0x405460` returns): the number of draws the clip lasts. The earlier "1.5 frames a draw, the loop is longer than the clip" came from `0x406300`, another animation. A 60-frame `F0` is **10 draws, half a second**. The preparing loop (`0x40bec9`) draws `length / 3` times (3 of the 10, none under 3), and **then** the shot is made: the experience message (`0x40bf15`), the flying effects (`0x40cef4`...) and the weapon's sounds (`0x40e1e8`, `0x40e217`), which is the clip's frame 18 against `BREAK` at 17 and 20 (the executable never reads `BREAK`). The fight loop (`0x40e2f2`) then draws the length again while effects run. `FigureStage` now: clip rate 6 a draw (`Clip.rate`), the shot at `length / 3` draws, the sequence `length + length / 3` draws. The old reading put the sound at a third of the clip's *frames* in draws (six times too late).
* **`InsertUnit`'s last number is a count, not a facing** (`0x4418c0`; the creator `0x479cf0` is called with 0 for the place where a facing would be). 0 is exactly one unit; otherwise the difficulty (`0x460450`) gives `rand() % (n - 1)` (difficulty 0, n over 2), `rand() % n` (difficulty 0 with n of 1 or 2, and difficulty 1) or `rand() % n + 1` (difficulty 2), each made at the same cell (the nearest free one). A cell with action points 71 (a destroyed entry point) gets none. `_C_101`'s `NextTurn` inserts "3" and "2": at difficulty 0 each hatch brings 0 or 1 alien a turn, not one every time (the user: spawning too frequent). `InsertUnitWithGroup`'s last number is the group, as before.
* **The cells paint themselves** (`0x417e70`, called every frame with the hover cell and a flag 1). *Correction of the entry above in an earlier commit (which drew the red A on the entry points 70-73 in the normal view):* the overlay has two separate things. (1) A byte table (`0x418ea8`, jump table `0x418e68`) over the cell record's **type** byte (+0: 1 plain; the game code sets the others while a mark is shown, e.g. `0x4310f0` makes the placement fields of the player to move, the cells whose action points are 1...4, type `0x46 + player`, and the move map 10 and 60) picks the pictures: 10 the move number (`mp1` n), 27 `mp` 17, 30...34 the reticle `mp` 43...47, 35 / 36 / 37 `mp1` 20 / 21 / 19 (a flame, a swirl, a star), 50 and 100 the green corners (`mp` 51), 60 the red 0 (`mp1` 17), **70...73 `mp1` 18** (the red disc of the placement fields, drawn). (2) Independent of the type, a cell whose **action points** (+0xb) are **80...89** gets `mp.LIB` sprite `points - 63` (`0x41835b`: the letters A and B, 17 grey, 18 red, 19 white, 20 blue, 21 yellow, 22...26 the same for B; the editor's list of the codes, `0xca610`: 80 "VictoryPoint A - neutral", 81...84 A of players 1...4, 85 B neutral, 86...89 B of players 1...4) **only while the camera is 96,000 or more up** (`cmp [esp+0x40], 0x17700`, `0x418345`; the camera's third coordinate from `0x403750`), which is the overview map (eye 146,000 up). The red A the user missed in `_C_101` is the victory point 81 at (18, 12), drawn on the overview map (`BattleScreen.drawVictoryPoints`). The entry points (action points 70, 71 destroyed) are not drawn at all by the overlay. *Not drawn:* the types 27, 35, 36, 37 (the code that sets them was not found; the sprites are a flame, a swirl and a star on `mp1`).
* **A placed camera looks at its own point.** `OrbitCamera.viewProjection` aimed at the orbit's `target` even with `fixed` set, so the box-opening view (eye 4000 above the soldier's cell, looking at the box 800 above its floor, `0x410780`) looked at the soldier (a top-down picture of him) instead of the box. It now looks at `fixed.target`.
* **Edges are multisampled** (4 samples, resolved into the target): the polygons' edges were jagged in the battle view.

### Glowing polygons, the supply places' scenes (read from the data)

* **The polygon record's type word 28 marks the glowing polygons.** Every polygon of that kind shows the `licht` sheet (the cyan light strips, the gradient of the beam cones, the flame shapes) or `L049EE00`; 16 is an ordinary one, 8 and 20 are not read. `RenderMesh` draws kind 28 unlit with black see-through (mode 2) instead of solid. *Not found:* what the user calls the rotating light beams on the towers near Casso in `_C_102` (the cream blades on the pylons at (12, 12) and (14, 12), `L031EE00` "Light wall 2", are ordinary kind 16 polygons of the `wand_002` picture, and the world's beam models `L005EE00`, `L006EE00`, `L097EE00` and `A_SPOTL.3DI` are in no prop, cell or scene object of that map). The blob engine knows the beam: `CreateBGB` types 4, 5 and 6 make the models `A_FIRE3.3DI` (type 0x36), `A_SPOTL.3DI` (0x37) and `L049EE00.3DI` (0x39) as endless blobs, and the blob of type 0x37 turns its third angle word by 51 a tick (`0x41e713`: one round in 4 seconds); `_C_102` calls type 2 only (sparks, `0x42a4c0`).
* **The supply places' cut-scenes show the scene whatever it covers.** `upgrade_210` (`A00`, `LEVEL01E`) and `upgrade_4`, `upgrade_7` had their ground missing (flat grey): the scene covers a quarter of the map and `SceneLoader.battlefield` took it for "a set of props, not this map's ground" and drew the schematic cells. `BackdropScene` passes `forceScene`: the engine just loads the scene.
* **The experience message comes after the impact, not with the shot** (`0x40b6f0`, `0x40bb79`; the user: it came before the alien was removed). The fight function makes the message at `0x40bf15` (after the preparing draws) but the frame renderer draws it only in draw mode 0 (`[0x4fae80]`, `0x40baf5` -> `0x40bb79`, with the rising damage numbers). The wait for the flying effects (`0x40d4aa`: `0x40b660(4)`, then up to 100 draws until `0x42b480` says the effects are done) runs in mode 4, so nothing of the message is drawn; the results of every target (`0x40da75`: the hit's blood, the kill creators, state 5 for the target's instance `0x405320`) are processed after it, and `0x40e23a` sets mode 0 again before the fight loop (`0x40e2f2`, `length` draws). So: shot sound at the shot (`0x40d487`), then the flight, then alien gone + splatter + message together, then the fight loop's draws. `FigureStage` now sets `experienceNotice` at the impact and ends the step `length` draws after it.
* **First aid is `0x470890`** (the heal button's command 3 in the switch at `0x47331e`; one action point if it healed anyone, state byte +0x39 = 3): the amount is `0x4753c0`: **3 with the large medic kit (+0x31), 1 with the small (+0x30)**, not "all"; the unit in front (cell from `0x4308c0` with the facing) is healed first if it is of the healer's side and below its maximum, otherwise the healer; `0x47b180` adds up to the maximum, `0x40fbe0` plays the heal effect with the real change. Rest is `0x478570`: state 7 and no action points, no animation (the precondition "not acted" is the manual's, the command itself checks none). The battle screen's `act` did not play the happenings of an action, so a heal showed neither the circle, the message nor `heal.wav` (the user: heal and rest have no effect).
* **The rotating beams of `_C_102` are `CreateBGB` type 2, the warning light** (the user's screenshot: a pale wedge turning on the top of each antenna tower `L035EE00` at (12, 8) and (15, 8)). *Correction:* the dispatch `0x41df10` -> table `0x41e120` names its types by the error strings: 2 is `Blob_CreateWarningLight` (`0x42a4c0`, not "sparks" as noted above), 3 the computer light (`0x42a760`), 4 `A_FIRE3` (`0x42a520`), 5 `Blob_CreateSpot` (`A_SPOTL`), 6 `L049`. The warning light makes the model `A_FLIGHT.3DI` (a lamp box and **one glowing polygon, kind 28, 2,400 long and 1,224 wide at its end**, picture `fx_4`'s cream gradient) as an endless blob (type 0x29, life 0xff) whose third angle word (+0x28, the vertical) the update `0x41e55a` raises by `512 / [+0x48]` each tick; the creator puts 5 or -5 into +0x48 by a coin (`rand(0, 100) >= 50`): **+-102 of 4096 a tick, a round in two seconds**, either way. `InitMap` of `_C_102` calls `CreateBGB(1, 2, 3000, 1600, 340, 0, 0, 0)` and `(2, 2, 2400, 1600, ...)`: the script's numbers times 16 are the tower tops (x 48,000 / 38,400 = cells 15 and 12, y 25,600 = cell 8, height 5,440 over the tower's 5,281). `GameScript` keeps them (`GameState.beacons`), `FigureStage.appendBeacons` draws `A_FLIGHT` turning (the screen redraws every frame while any exist). Glowing polygons (kind 28) are drawn with their picture as it is: the polygon's tint colour (here yellow) is not applied.
* **Glowing polygons are added to the picture, not see-through** (the user: the beams look too solid). The type word 28 is the engine's `alpha_plus`: `ENG3DFX.DLL`'s state setter for it calls `grAlphaBlendFunction(ONE, ONE, ONE, ZERO)` (`0x402901`, `0x402942`; the opaque setters `(ONE, ZERO, ...)`, the `alpha_minus` one `(ZERO, 0xf, ...)`), so the polygon's colour is **added** to what lies behind it: black adds nothing, the cream gradient of `A_FLIGHT`'s beam brightens the tower top under it. The shader's mode 6 does that (`SceneRenderer`: fragments are premultiplied, mode 6 returns alpha 0), `RenderMesh` gives every kind-28 polygon mode 6 (before: mode 2, the black key with a hard alpha). Mode 2 stays for the marker and the gore pieces (chroma-keyed, opaque above the key).
* **The warning lights do not turn in step.** Read from `0x42a4c0`/`0x41e55a`: each light is its own blob with its own coin for the direction (5 or -5 as the divisor) and the same start angle 0, so two lights are in step exactly when their coins agree; the per-tick creator loop (`0x41e1a0`, jump table `0x41e300`) does nothing for type 2 (the light is made once, by `0x41df10`). The real game's random state cannot be known, so the lights made one after another here turn opposite ways (the first by a coin): at the same speed but never together.
* **Doors swing about hinges** (the user: the doors of `_C_101` opened by sinking into the floor). The door sequence `0x410a20` finds the door prop and, for 10 draws, adds `-100` (opening; `+100` closing) to the word `+0x2a` of its record and subtracts it from `+0x30`: **the two moving parts' vertical angles turn by 1,000 of 4,096, 87.9 degrees**, in opposite senses. The leaf blocks of a door model (`L100EX00` and `L106...L111EX00`, 16 vertices in two blocks of 8) are stored **relative to their hinge**: the part records at the file's end (`s32 x, y, z, first vertex, count, 0`) give the hinges, (+-1440, 0, 3680) at the doorway's outer edges and the top of the leaf (the leaves hang from z 3,680 down to 36), which is why the stored pose lay below the floor and the earlier reading made the leaves slide up and down. `Prototype.leaves` holds them; `blended` turns each about its hinge (the first part one way, the second the other). The older world A door `L100EA00` has another tail and keeps the old slide.
* **The hit roll and the damage rolls of the executable** (`0x46b9b2`..`0x46bd12`, `0x46c960`; read, and the roll function run in an emulator). The engine's `random(a, b)` (`0x463870`) is `a + [0, b - 1]`: **b is a count, not a top** (an emulated run of `(5, 10)` gives 5...14, of `(0, 100)` 0...99). So: **a shot hits when `random(0, 100) <= chance + 10`** (0...99; the chance of the preview plus ten: 55 hits 66 times in 100, 90 and above never miss; the earlier "roll 1...100 within the chance" was a guess); the damage is **`(d + 1) / 2 + [0, d - 1]`** (the count is `d + 1` / `d + 2` at difficulty 1 / 2), a defender with fighting strength 0 or 1 takes two or one more rolls of `[0, d]`, and the armour takes `a / 2 + [0, a - 1]` off (front or rear by the attacker's facing as before); a hit that leaves the defender at 0 or fewer points kills (`0x46cb8e`). The "reduction by 3/4" applies only with more than one human player or the mail game. Earlier the top was `d` and the armour's `a`.
* **The words that float up after a shot** (`0x40c549`...`0x40c78f`, `0x40bbc9`, `0x40e105`): the damage routine marks each cell it touched with a result: 0x5a **"Missed"** (`Txtmod_h` 10), 0x5b a hit that did no damage: **"0"** (the literal at `0x4c11d0`; "Paralyzed", text 19, when the target's state byte is 5 and the weapon 0x2d), 0x5c a hit that left the unit alive: **its damage** (`"%d"` of the record's byte +0xc), 0x5d a kill: **no word**. Each target's cell is projected to the screen (`0x403960`) and the word is drawn centred (`0x439610`, the small font) in the frame renderer's mode 0 together with the experience message, i.e. from the impact on: it starts at the cell's point, rises **2 pixels a draw** for 14 draws (the countdown `[0x4fc0a0]` starts at 15, `0x40c503`), white, and in its last 6 draws fades to black (the RGB565 grey of `count * 255 / 7`), edge colour 0x5acb. Both sides get them (soldier and alien shots, reaction fire, the other cells of an area weapon). `GameState.Happening.damageNumber`, `FigureStage.floatingNumbers`, `BattleScreen.drawFloatingNumbers`.
* **Rest is "has done nothing this turn", not "has all its points"** (`0x4725b3`, the click classifier; the user: validate the rule against the binary). The command is allowed (action 10, `0x472641`) when the unit's state byte **+0x39 is 0** and the type's species is not 3 (a machine); it asks for no action points. +0x39 becomes 3 after a move (`0x472ec9`), a shot (`0x473220`), defence (`0x473345`), a stimulant (`0x473357`), first aid (`0x4733f3`), rest (`0x473483`), use (`0x47355f`; 5 after a jump, `0x47304a`) and is cleared when the unit's turn starts (`0x4759bc`); turning on the spot sets nothing. `Combatant.acted` is that byte; the earlier rule (all points left and above 0) refused a unit with a stimulant's extra points or none. First aid's availability (`0x47b4c0`) is as ported: a kit, one point, a hurt friend in front or the healer himself hurt.
* **The bouncing alien does jump** (the user's report of `_C_102`; the earlier reading above that "the AI's Ray'Coo walks like the others" had the tie rule backwards). The cell picker beside a target (`0x40adc0`) starts with 0 points as the best and takes a cell of type 10 *or 60* (the jump cells of `0x430ee0`, which leave no points) with `jl` for a **small** unit (an equal number is accepted, so a jump cell can win when no walkable cell leaves any, and the last of equals wins) and `jle` for a large one (only more; the first of equals wins); `[type + 0x51c09b]` is the large flag. When the chosen cell is a jump cell the move step calls the flight (`0x40abc7`...`0x40abe6`, `0x46ef50`), the unit spends every point it has (`0x40ac13`...), and the soldiers in defence fire (`0x46cca0`). `ComputerTurn.aiMove` offers the jump cells of a special 15 unit (range 7, `GameState.jumpTargets(for:avoiding:)`) with 0 left, uses the tie rule above for the targets' neighbours, and flies (`.jumped`, the stage's flight) when the best cell is one; the tie rule also changes which of two equal walking cells a small alien takes (the later one now).
* **The kill and hit dispatcher, read to the end for bullets** (`0x40da75`..`0x40e0aa`, results by `0x40c549`): a target's result is 2 (a hit that leaves an organic or mech unit alive), 3 (a kill of such a unit), 4 (a hit on an unorganic unit, species 2: **nothing is made here**) or 5 (a kill of an unorganic one: the barrels' `0x429700`/`0x429a80`, special 13's `0x4298d0`). For a bullet (the default case, `0x40dd1e`): a hit is `BloodFlood` mode **0** (12 sprites, not 15) whoever it hits (`0x40e06f`); a kill is a fire explosion for a mech (species 3, `0x429a80`), `BloodFlood` mode 2 plus the death chunks `0x4216d0(x, y)` for a large unit, and for a small one `0x421c50`: `BloodFlood` mode 1 plus `0x4216d0`, and for the Ray'Ther types 50, 51 and 56 six times in ten (`rand(0, 10) <= 6`) the big sequence of `A_SPLAT5.3DI` blobs (two at random heights 500...1,500, two of the picture at `0x4fa524` of type 0x33 and a loop of 5 more, `0x421e77`...`0x422414`) *instead*. The pieces of `0x420b80` (`smallKill`) belong to the grenade kind (3), not to bullets. Done: the bullets' hits and kills as above, with the death chunks `0x4216d0` (`BlobSystem.unitDebris`: 12 chunks `A_SPLAT1`...`5` of type 18, life 50, speeds `rand(-1000, 2000)` and 500 more upward, each with four `A_BLUT1/1/2/3` pieces of life 30 at the same speeds, then 5 chunks of life 30 with speeds `rand(-250, 500)`; the count 12 is the high detail setting, `0x461e80` gives 5 otherwise). `0x421c50`'s big splat for the unit types 50, 51 and 56 (`BlobSystem.rayTherSplat`: six times in ten, `rand(0, 10) <= 6`, instead of the spray and the chunks; two `A_SPLAT5` chunks, two red flashes of row 7 and type 51, four body pieces `A_50A`...`A_56C` with four `A_BLUT` pieces each) is drawn. `0x421c50` first asks a game setting (`0x4604a0`): 1, or 2 with a unit that has a state byte +0x45, calls `0x4297f0` instead (a gore-free effect; the setting's menu was not found, the splat is taken as the default). *Not ported:* the aimed form of `0x421360`, the other weapon kinds' small kills.

* **Which way the door leaves swing (read).** The sequence's `+0x2a` is the first part's vertical angle word, `+0x30` the second's (the record's words `+0x26 +0x28 +0x2a` and `+0x2c +0x2e +0x30` are the two parts' x, y, z angles). **Opening is the odd-code branch** (31 closed: the cell turns free, height 0, `ebx` = -100): per draw -100 on the first part's word and +100 on the second's, closing the reverse (an earlier note and commit had the signs the other way round). The engine's matrix builder `Eng3d.dll 0x411bf6` (called by `_E3D_init_matrix_RzRxRy`) **negates all three angles** before the table lookup, so a word -A turns a part by +A (counter-clockwise seen from above), the sense of the project's prop yaw (`turn = -yaw` in `propMapping`) and the crate lid (`-400` for the lid's `+0x14 x 20`); that the part words use the same builder as the object's own angles is an inference (the exe never reads them, the DLL does). The part records in the file follow the vertex blocks, so block 0 is the first part. Result: in `L100EX00` and `L108EX00` (first hinge at +x, leaves reaching toward the middle) **both leaves swing out to the object's -y**. *Oddity:* in `L106EX00` (leaves lie along y at x = -+1440, first hinge at -x) the same turn takes the free edges to the middle of the cell (+-32), so opening *closes* the gap; that model's stored pose (angle 0) may be its open one. Pinned by `doorLeavesSwingToOneSide`.

* **Overlay types 35, 36, 37 drawn (inferred).** The cell record's ground-object state (+0x10: 1 fire, 2 mine, 3 shield) and the overlay's types 35/36/37 (`mp1` 20 a flame, 21 a red-yellow burst, 19 a yellow star) differ by 34 and the pictures fit (a flame for fire, a burst for a mine, a star for the energy field), so `BattleScreen.drawCellMarkers` draws them on the cells of `fires`, `mines` and `fields`. *The code that turns the state into the type was not found* (stores of 0x23...0x25 into a cell record's first byte do not exist; the type is probably computed), and whether the executable shows the computer's mines to the player is not known: all are drawn. Type 27 is the red 0 of a jump cell (already drawn), 70-73 the squad's placement discs.

* **Additive polygons were opaque (fixed).** The scene shader gave mode 6 (the type-28 polygons, `alpha_plus`) alpha 1, so the premultiplied blend *replaced* the picture behind them (the user: the c102 beams are still solid; their black far end was drawn black). Alpha is now 0, which adds the colour to what lies behind. This also changes the other type-28 polygons (the light strips, flames, `L049`): they glow instead of covering.
* **Blocked directions blink red (read).** In the direction choice (`0x418b7d`...`0x418d92`) a direction whose neighbouring cell (`0x4308c0`) has action points 10...70, holds an object, or carries a mine (ground state 2) is *blocked*: its mark shows only on the odd ticks of a counter that rises every 100 ms (`0x523068`, `0x47f1d0`), red (`dir.LIB` +12) unless it is the chosen one; a chosen blocked mark blinks green when the pointer is within 20 pixels of it and stays green further off. `GameState.facingBlocked`. (Objects are those the map was made with; ones a script removes are not tracked.)

### The next soldier, the camera after an order, the barrel's blast (user reports, read in the executable)

* **Next soldier (command 12, `0x453b00`):** `0x471e00(1)` then `0x4533d0`. `0x4721f0` picks by the argument: **1 = the next soldier in the unit list after the selected one with action points** (`0x477d40`: owner the player, alive, `+0x15` > 0, wrapping; with none the selected stays if alive), **0 = the nearest one with action points** (`0x477ec0`: the straight distance of `0x44ae10` between the cells, the first of equals, the selected excluded; none: the selected stays if alive). A soldier with no action points is not selected by a press at all (`0x4714b0`). `PlaySession.nextUnit`.
* **A soldier whose points are used up gives way (read, the tail of the order handler `0x471c0b`...`0x471d06`, the same tail at `0x4717ba`):** after an order (move, shot, jump...) `0x477ae0` finds the selected unit; **action points 0** and the computer not moving (`0x43b240`; while it moves a flag `[0x5162d0]` is set and it happens later) -> `0x471e00(0)`, the nearest soldier with points is selected, with the voice of a selection (`0x471f00`), and `0x4533d0`; points left -> the "order done" voice and `0x4533d0`. `PlaySession.noteOrderMade` / `performReselect`, after the picture has stopped. The turn is **not** ended by it: with no soldier left with points the last one stays selected.
* **The camera after it (`0x4533d0`):** by the view mode `[0x5106d8]`: overview stays, the unit view `0x451150` (his eyes), the user view `0x4510a0` (**back to its corner of the soldier**, `0x4529d0(x, y, 8, 7, 0, 1)`: the eye offset is the canonical one for the rotation index, and the focus glides to him, `CameraGlide`), the free view `0x450f60` -> `0x453150` (**centred on him**, clamped by `0x453420`). So a view the player had turned or tilted is put right by every order and by "next unit" (`BattleScreen.refreshCamera`). The limits of `0x453320`: x and depth 800...(size - 1) x 3200.
* **The pan could get stuck (fixed):** the user view's right-drag moves the eye and the focus together only while the *eye* stays inside the limits; a soldier near the map's edge puts the corner view's eye (14 cells off) outside, and every step was refused. A step that brings the eye nearer the limits is now allowed.
* **The barrel (special 12) dying (`0x40db08`...`0x40dbc7`, the kill dispatcher):** `0x429700` throws a blob of the barrel's **own model** (type 3, life 10, rising at 800 a tick with 80 gravity, turning 300 a tick), `0x429a80` makes the fire explosion, and the explosion sound plays (`0x460440(0x51)`); special 13 (a case) calls `0x4298d0`. The units on the eight cells around it are hurt by `ExecuteBomb` and shown like any area weapon's victims. Before this the barrel (scenery, no figure) showed nothing and the units its blast killed were killed in the state only: they stood on until the figures were reconciled at the turn's end. Now `Happening.exploded(cell, model)` and a `hurt` per victim carry them (`BlobSystem.barrelFlight`, type 3).

### Jumps, the invisible-alien markers, tube lids (user reports, read)

* **The jump's camera (`0x411460`, called by `0x46ef50` with the flag 1 for the player's jump and the AI's, `0x40abe6`):** the function reads the camera (`0x403780`: eye and aim) and, once a draw (`0x40b6f0`) for `max(|dx|, |dy|) / 480` draws, sets it again with `0x403560`: **the eye as it was, the aim on the flying unit**. Nothing puts the camera back afterwards, and nothing moves the eye to the alien first (the walk's "Enemy Move" logic is in `0x46e220`, not here). It first makes the unit visible (`0x479370(unit, 0)`: *the jump is shown whether the squad sees the alien or not*), faces it along the flight (`0x403aa0`, `0x4051e0`), plays sound 0x45 on take-off and 0x46 on landing and a trail (`0x423670`) at the unit. The project had all of this except the first: a jump of an unseen alien (c102's) played nothing because the stage has no figure for it. Now the jump step makes one for the flight (`FigureStage.modelNames`); after landing the state's visibility decides again.
* **The invisible aliens' markers are added to the picture:** `A_BLIB.3DI`'s polygons are all type 28, so they use the additive mode like the beams (the project had drawn them as an opaque cut-out with the black key); the real screenshot's rings glow.
* **Tube lids:** `OpenTube` turns the model's one part about x by 51 a draw for 19 draws (969 words, 85 degrees, as a word turns a part by its negative); `Prototype.lidPose` does it, the stage's opening step (19 draws) gives the pose, and a lid is open only when a script opened it (`openedProps`). Props with such a part were drawn as plain scenery with the lid collapsed at the model's origin before.
* **Masked polygons and the columns of `_C_101`.** Polygon type 20 is the engine's masked draw (`_E3D_c_draw_texture_polygon_masked`, the masked list of the flush `0x40c648`): a black texel is skipped, the rest is opaque; the scene shader's new mode 7 does it (lattices, grates, fences were drawn as solid black before). The tall columns (`LEVEL01A.004`, `.009`, `.016`: upright faces 1,600 across, 0...24,000 high, picture `hall6_1`, type 16, *not* masked: the lattice is in the picture) were dropped with the roofs because a face's mean height is above the ceiling of 9,600; an upright face that stands on the floor, is taller than 4,000 and narrower than 2,400 is now kept (`RenderMesh.isColumnFace`). The earlier note that they needed the masked draw was wrong.
* **The front door opens the other way from a cell door.** `OpenFrontDoor` (`0x4112e0`) adds +51 to the first part's word and -51 to the second's for 19 draws (969 words), the opposite sign of the door sequence's -100: a negative pose of `Prototype.blended`.
* **The camera's sight ray meets closed doors.** The executable's ray (`0x403e90`, the walk `0x453490`) meets the scene's collision objects, doors among them; the project's ray scene was the scenery only, so a closed door did not stop it. `PlaySession.updateRayDoors` adds the doors that are shut in the state (rebuilt when the set changes); units are not in it (not known to be).
* **MoveUnit for the computer's units (read):** the walk function `0x46e220` ends by setting the script variables (`0x42`/`0x43` the cell, `0x44` the height, `0x45` the points, `0x46`...) and running the handler (`0x46eefd`, `0x43f6e0`); it is called from the order `0x472e61` and from the AI's step `0x40ac43`, so the aliens' walks fire the event as the soldiers' do (their jumps too, `0x46f1d6`). `ComputerTurn.aiMove` now fires `.moveUnit` after a walk and a jump.
* **Weapon kinds of the kill dispatcher, still open.** `[esp+0x1c]` of the attack function holds, at `0x40c668`, `0x40c6e5` and `0x40ccb8`, the **largest result of the shot's targets so far (1 nothing, 2 hit, 3 kill)**, not a weapon kind; the four-way switch at `0x40dd05` that this note had called "by weapon kind" is therefore by the shot's worst result, and for results 2 and 3 the weapons' own effects come from the impact switch `0x40e5d4` (already done for the weapons that have one). What the dispatcher does with 1, 2 and 3 for the bullets is done; the others were not read to the end.
* **`L100EA00` (world A's old door), still open:** it has no part records, so the door sequence's angle words turn nothing of it; the executable sets its object's height at once (`[ebp+0x18]` 0 or +3,200). The 10-draw slide stays the project's choice.
