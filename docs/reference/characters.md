# Characters: `.cho` models and `.cha` animations

`CHData/Objects/*.cho` (115 models) and `CHData/Animations/*.cha` (113), plus the cut-scenes' `Model_*.cho` / `Animation_*.cha` under `Video/`
(237 and 245 files in all). They come from the **Charisma** engine linked into `Incubation.exe` (RTTI names `SkeletonDesc`,
`KeyFramedAnimationDesc`), exported from 3ds Max Character Studio bipeds (hence `Bip01 ...` bone names, some in German). Little-endian; a
string is a `u32` length and Latin-1 bytes. `Character.swift`; every file in the game parses (a test pins 237 models, 245 animations, 7,246 tracks).
View one with `incubation --character P0_001 P0_M0_001 6 out.png`.

## Model (`.cho`)

    u32 1, "V100ModelDesc", u32 0, u32 part count
    per part: "V100PartDesc", u16 0, mesh name (empty for a bone), u16 0, "V100Part", part name, u32 1, u16 0
    u16 1, "SkeletonDesc", u16 1, u32 node count, "SkeletonNode"
    per node: u16 0, name, parent name ("ROOT" for the first), 16 floats = a 4x4 matrix, row by row
    u16 0, "V100Model", model name

* A part's mesh is an object in the **world's** `prototyp.bin` (`P0_000_UNTERKOERPER`); every standard model's parts exist in all nine worlds, so the
  skin textures come from that world's texture list. The skeleton node with the part's name positions it. Banner poles are parts named `Wimpel`
  (`Banner` in animations; harmless).
* Node matrices have the translation in the last column and apply as `parent * local`. Units are 1/16 vertex unit: a walk cycle moves the root 202 units =
  one 3,200-unit cell; a soldier is ~3,070 vertex units tall.
* Skeleton space is the biped's: z up, the figure faces -y. Engine object space (x right, y forward, z up) is reached by (x, y, z) -> (-x, -y, z).

## Animation (`.cha`)

    u32 1, "KeyFramedAnimationDesc", u16 version (1; three older files use 0)
    v1: u32 event count, events (f32 frame, name), u16 0        v0: u16 event count, events
    u32 track count, per track:
      "<Linear|Bezier><Vector|Rotation|Float>MovementDesc", u16 version (0: one more u16), u32 key count,
      key class name, keys, trailer of 2, 4 or 6 bytes, u32 100, bone name, property, 6 bytes,
      "...Movement", "<bone>.<property>", u32 3, u16 0
    a copy of the skeleton, "KeyFramedAnimation", the model's name

* Keys are `u16, f32 frame, values`: 3 floats (position), 4 (rotation quaternion x y z w), 9 (Bezier position: value and two tangents), 3 (Bezier float, `Visibility`).
  Properties: `Position`, `Rotation matrix`, `Visibility`.
* **Position keys are offsets** from the node's bind translation; **a rotation key's matrix is the transpose** of the standard quaternion matrix. Frame 0 reproduces the
  bind pose to 1e-3 (a test), which pins both rules.
* Events present in the data: `BREAK` (the frame a blow or shot lands; the executable never reads it, it fires the shot at frame 18 of 60 regardless), `Focus N` (a
  cut-scene lens, 140 uses) and `Switch ...` (55 uses). The executable's sequence runtime also knows `Soundstart`, `Soundstop` and `Fade` but no data file uses them.
* Durations: walks 20 frames (one cell; 31 for aliens), idles 90.

## Names

`P0`...`P3` are the four human players' colours (the same 16 models each; the model number is the weapon the figure holds: `P0_001` for weapon 1...), `PC` the
computer's aliens (the number is the unit type's key letter, A = 0: Ray'Ther `PC_000`, the armoured Cy'Coo `PC_005` a flat dome, the War'Coo `PC_010` a dome with a
cannon), `PR` and `PS` special units, `P4` / `P5` named characters. Animation files are `<family>_<category>_<model number>`: `S0`/`S1`/`S2` standing, `M0`/`M2` moving,
`F0`/`F1` fighting, `J0` jumping. The executable registers the descriptors in `0x407e90` (`a3DObjects.cpp`, `aCreateCHModelDescriptor`: 104 models and 30 standing animations, every one a file of `CHData`: models `P0`...`P3` 000-011 and 013-016 (no 012), `P0_020`, `P4_000`, `P5_000`, `PS_024`, `PS_031`, `PR_000`-`PR_016` (no 012), `PC_000`-`PC_012`, `PC_020`-`PC_023`, the alien arms `PC_ArmL_011` / `PC_ArmR_011`; animations `P0_S0_*` for ten models, `P4_S1_000`, `PS_S0_031`, `PR_S0_009` / `_013`, `PC_S0_*`, `PC_F1_011`; the walking, fighting and jumping animations are not in the list and are found by name); the project loads the same files by name, and which model belongs to which unit type is the executable's own switch (`0x42d070`, read: a switch on the unit's type through the byte table `0x42d788`; owner byte 252 (scenery) has none): types 0 to 3 and Sergeant Bratt (23, taken as type 0 of player 1) `P<owner>_<weapon>` by a weapon table (`0x42d840`) and the owner (0...3; the table has no model for the weapons 12, 17...29 and 33...39, which no soldier model carries; the project takes `_000` there), type 20 (the ComBot) `P0_020`, **21 (Dr. Reich) `P5_000`**, 22 (Cpt. Rutherford) `P4_000`, 24 (the Spider) `PS_024`, 25 (the Scout) `PS_031`, 26 (Major Rutherford) `PR_nnn` by a weapon table (`0x42da10`: weapons 0...11 `PR_000`...`PR_011`, 13...16 `PR_013`...`PR_016`, 30 `PR_002`, 31 `PR_001`, 32 `PR_016`, 40 `PR_007`, 41 `PR_006`, 42 `PR_008`, 43 `PR_009`, 44 `PR_011`, 45 `PR_010`, 46 `PR_013`, 47 `PR_014`, others none), 50...68 the aliens' `PC_` models (61 the body `PC_011`, 62 and 63 the arms `PC_ArmL_011` and `PC_ArmR_011`) (by the type, whoever owns the unit: an alien the Enhanced Laser Gun's second mode took over keeps its model, and its animations follow it), the other types `P0_000`. **Dr. Reich's walk and fight** are the soldiers' `P0_M0_000` (the walk-name routine `0x42da46`: type 21 falls through to the default case `0x42dbef`) and `P0_F0_000` (`0x42e220`, byte table `0x42e4ec`: type 21 -> the case `0x42e45b`); his own files are only `P5_S0_000` (`CharacterCatalogue.animationNames` falls back to `P0` for a family with none of the category). `CharacterCatalogue.fixedModel` has the types 20 to 26; the players' soldiers and the aliens keep the rules above. (The unit-type table `SetCharismaInfo` is in the executable and unused by any script.)

## Files that do not fit

Of the 114 `.cho` files only 102 are characters: `PC_S0_002`, `PC_S0_006`, `PC_S0_007`, `PC_S0_010`, `PC_F0_005`, `PC_F0_010`, `PC_M0_008` name meshes no world library contains,
`PC_ArmL_011` / `PC_ArmR_011` are the models of the Norc'Yn's arms (unit types 62 and 63), `Model` is a template, the `_OLD` files are leftovers. The standing animations `P0_S0_004`, `P0_S0_007` (and the blow `P0_F1_002`)
drive `Dummy01`...`Dummy03` bones the models lack. **The executable never names them** (no string `P0_S0_004`/`_007` exists; the stand namer `0x42ddf0`, run for every weapon, gives weapons 0, 1, 2, 4, 7, 16 and 40 `P0_S0_000`, 3 -> 003, 5 -> 005, 6 and 41 -> 006, 8 and 42 and 13 and 46 -> 008, 9 and 43 -> 009, 10 and 45 and 14 and 47 -> 010, 11 and 44 -> 011, 15 -> 015; weapons 12 and 17...39 get no name), so the models need no such bones. `CharacterCatalogue.humanStandNumbers` is that table (it also drops the unused `P0_S0_001`/`_002`). The namer goes by unit type first: the ComBot (type 20, model `P0_020`, weapon 12) stands with `P0_S0_020`, and Cpt. Rutherford (type 22, `P4_000`) with `P4_S1_000`. **Model by weapon** (`0x42d070`'s byte table `0x42d840`, jumps `0x42d7d0`, read for all 48 weapons): the weapon's own number for 0...11 and 13...16; 30 -> 2, 31 -> 1, 32 -> 16; **the second modes 40 -> 7, 41 -> 6, 42 -> 8, 43 -> 9, 44 -> 11, 45 -> 10, 46 -> 13, 47 -> 14** (there is no `P0_040`); 12, 17...29 and 33...39 none (`CharacterCatalogue.weaponModelNumbers`).
`INCUBATION_ONLY=<part,...>` and `INCUBATION_PARTS=1` make `--character` draw some parts and print bounds.

## The Ee'Ther

All 118 polygons of `PC_003` are type 28 (`alpha_plus`, [`rendering.md`](rendering.md)): the picture is added to what lies behind, so the figure is see-through. The other aliens' polygons are solid (type 16).

## Black in a character's picture

**Every polygon is one-sided** (*read*): each carries a plane and the engine's polygon loop draws it from the front only ([`rendering.md`](rendering.md)); on all 35,517 polygons of the figure files (the battle models with the `A00`/`D00` libraries and the twelve cut-scene folders) the plane test agrees with the winding. A figure's parts are the engine's ordinary objects, so the project culls them like scenery.

**A type-16 polygon's black is drawn** (*read, and run*). The Glide chroma key hits exactly the polygons of type word 20 (class 4 of the passes of `0x40c648`, the only one between `grChromakeyMode(1)` and off, `0x40c69d`...`0x40c6b2`); the type-16 handlers draw at once (`ENG3DFX.DLL` `0x40c128`...`0x40c2a1`), and the software renderer's (`Eng3d.dll` `0x41061b`...`0x4107a9`) fill through `0x408b38` / `0x409733`, which have no test for a black texel. No code was found that changes a polygon's type word (a pattern search, not exhaustive). The soldiers', the aliens' and the cut-scene alien's solid polygons are all type 16.

**So the black between an alien's claws is solid**, in cut-scenes and battles, as is the soldiers' black armour (vertex mode 5; only type-20 polygons are cut out, mode 4). Checked three ways:
* *Data:* the loader `0x401010` of both drivers takes the model as it lies in the file, and the program's picture callback `0x4041d0` only reads and decodes, so neither a polygon's type nor a black texel is changed on the way.
* *Run:* `Eng3d.dll` in an emulator, given the files of `Seq_1` and the cut-scene's own calls, draws the hand (`Hand_L01`) as solid wedges, black included. `ENG3DFX.DLL` with a logging stand-in for the 3dfx card submits the frame's polygons with the chroma key off, blending one/zero and depth writing on, in a second frame as in the first.
* *Seen:* two screenshots of the real game (`Seq_1`, shot 5, frames 8.5 and 28) against the same frames of the project drawn both ways. The lit stripe behind the raised hand breaks off in front of the fingers (brightness 12, then 1-2, then 9-12 again), where the wedge's black corner lies; the corner of the jaw and the knee are black where see-through black would show the white parts behind them. The dim brown between the fingers of the raised hand is brighter than the project's solid drawing has it; the scaling and compression of the video may account for that, which is not shown.
