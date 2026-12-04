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
| dir | 42 | */Textures/ | text, starts `3DI [DIRECTORY]`, lists texture names |
| din | 42 | */Textures/ | binary, magic `DBIN`, texture blobs |
| 3dw | 42 | WorldSet/*/Worlds/ | text, starts `3DW [COORD_SYSTEM]`, scene description |
| cho | 237 | CHData/Objects, Video/ | binary models (`V100ModelDesc`, `V100PartDesc`) |
| cha | 245 | CHData/Animations, Video/ | binary animations (`KeyFramedAnimationDesc`) |
| lib | 79 | Libs/ | **decoded** — sprite libraries, see below |
| img | 42 | Video/*/IMG | binary, `TRIG.IMG` looks like a trig lookup table |
| bin | 21 | Video/*/Objects | binary, unknown |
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
    +11 u8   action points: the per-field value the mission scripts read and write (see below)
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
  (20% against 12.5% chance; 41-47% against a 43% baseline), so it is not labelled as a facing.
  Byte +24 on human units follows (256 - 10 x total skill) mod 256 for 63% of them (e.g. -70, -90),
  but not reliably, so it is left undecoded.
* The byte at 0x222/0x223 (a small count; not the unit count) and the 0x20A...0x21E block (four 1500s).
* The ~200 KB after the units: fixed-capacity tables with unused slots, including a 900-entry array
  of 70-byte records at the end. Not yet examined.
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
