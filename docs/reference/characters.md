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
`F0`/`F1` fighting, `J0` jumping. The executable registers the descriptors in `0x407e90` (`a3DObjects.cpp`, `aCreateCHModelDescriptor`: 104 models and 30 standing animations, every one a file of `CHData`: models `P0`...`P3` 000-011 and 013-016 (no 012), `P0_020`, `P4_000`, `P5_000`, `PS_024`, `PS_031`, `PR_000`-`PR_016` (no 012), `PC_000`-`PC_012`, `PC_020`-`PC_023`, the alien arms `PC_ArmL_011` / `PC_ArmR_011`; animations `P0_S0_*` for ten models, `P4_S1_000`, `PS_S0_031`, `PR_S0_009` / `_013`, `PC_S0_*`, `PC_F1_011`; the walking, fighting and jumping animations are not in the list and are found by name); the project loads the same files by name, and which model belongs to which unit type is the executable's own switch (`0x42d070`, read: a switch on the unit's type through the byte table `0x42d788`; owner byte 252 (scenery) has none): types 0 to 3 and Sergeant Bratt (23, taken as type 0 of player 1) `P<owner>_<weapon>` by a weapon table (`0x42d840`) and the owner (0...3; the project's rule, `_000` for a weapon without a model, is not read from the switch), type 20 (the ComBot) `P0_020`, **21 (Dr. Reich) `P5_000`**, 22 (Cpt. Rutherford) `P4_000`, 24 (the Spider) `PS_024`, 25 (the Scout) `PS_031`, 26 (Major Rutherford) `PR_nnn` by a weapon table (`0x42da10`: weapons 0...11 `PR_000`...`PR_011`, 13...16 `PR_013`...`PR_016`, 30 `PR_002`, 31 `PR_001`, 32 `PR_016`, 40 `PR_007`, 41 `PR_006`, 42 `PR_008`, 43 `PR_009`, 44 `PR_011`, 45 `PR_010`, 46 `PR_013`, 47 `PR_014`, others none), 50...68 the aliens' `PC_` models, the other types `P0_000`. `CharacterCatalogue.fixedModel` has the types 20 to 26; the players' soldiers and the aliens keep the rules above. (The unit-type table `SetCharismaInfo` is in the executable and unused by any script.)

## Files that do not fit

Of the 114 `.cho` files only 102 are characters: `PC_S0_002`, `PC_S0_006`, `PC_S0_007`, `PC_S0_010`, `PC_F0_005`, `PC_F0_010`, `PC_M0_008` name meshes no world library contains,
`PC_ArmL_011` / `PC_ArmR_011` are detached limbs, `Model` is a template, the `_OLD` files are leftovers. The standing animations `P0_S0_004`, `P0_S0_007` (and the blow `P0_F1_002`)
drive `Dummy01`...`Dummy03` bones the models lack; those two models have no `M0` or `F0` of their own and use the `000` animations (`CharacterAnimation.fits`).
`INCUBATION_ONLY=<part,...>` and `INCUBATION_PARTS=1` make `--character` draw some parts and print bounds.

## Black in a character's picture

A figure's atlas picture (e.g. the alien's `al040000`) has black regions that are cut-outs, not colour. **Read in `ENG3DFX.DLL`: the Glide chroma key hits exactly the polygons of type word 20** (class 4 of the passes of `0x40c648`, the only one between `grChromakeyMode(1)` and off; [`rendering.md`](rendering.md)); a type-16 polygon is drawn at once with no key, no alpha test (`grAlphaTestFunction` is imported and never called) and no alpha from the picture, and the colour-keyed RLE texture download (`_ConvertAndDownloadRle`) is never called either. The soldiers' and the aliens' polygons are all kind 16, so **what makes the aliens' claws see-through in the real game is not in this driver** (the character models may go through another path of `Eng3d.dll`: its joint-data API is resolved but has no caller, while its sub-object and hide APIs are called by a C++ object wrapper at `0x4a6114` / `0x4a6180` / `0x4a61ec` — whether a character goes through that wrapper is unread; [`rendering.md`](rendering.md)); the project keys the black *regions* of figure atlases as a stand-in (an isolated black detail, such as stitching on a sleeve, stays), which is an assumption from the cut-scene picture (open).
