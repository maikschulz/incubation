# Open questions and unfinished work

Everything that is **not known, not verified against the real game, or not done**, in one place. Each entry says what is known, what is missing and what would settle it. Items marked **[owner]** need a screenshot, a recording or an answer from the owner; **[exe]** can be settled by reading the executable; **[code]** is work in the project that needs no new information.
When an item is settled, delete it here and write the result into the topic's reference document (do not leave a "corrected" note behind).

## A. Not compared with the real game (the project's picture is plausible, never seen side by side)

| Topic | State | To settle |
|---|---|---|
| **Flat polygons ~1.45x too bright** | Our own factor (colour x 1.7 x shade, [`rendering.md`](rendering.md)); the one measurement (roofs of *Way to the Power Station*, word 0x18A1) fits ~1.0; every flat polygon of every scene is affected, the A-D worlds were tuned with it | **[owner]** a screenshot with a large flat-coloured surface in a known light (a roof again, a second map); **[exe]** the Glide driver's flat-polygon path (`ENG3DFX.DLL` `0x402ca8` forwards to a table at `0x40ccd7` that the disassembler does not follow) |
| **Colour word, type words 8 and 32** | Kind 16 untinted (three real cases); type 20 masked, 28 additive, 16 perspective textured; 8 and 32 unknown; the rule for a colour word on polygons of other kinds is the project's | **[exe]** the rasteriser behind `[0x41508c]` (handler `0x41061b` only stores the word in `[0x445088]`) |
| **ParaBombs (`_C_110`), laser barrier beam (`_C_166`/`_C_167`), platform slide (`_C_105`)** | Render headlessly (`battle:<m>:use=`, `endturn=`, `animate=`) and look plausible; timing, camera and the beam's look not compared | **[owner]** recordings of the real game |
| **Door sound** | `door.wav` looped and cut after ten draws as the executable does; the user still hears doors "like grates"; the binary has no door that plays `tube.wav` | **[owner]** the exact door and map |
| **Defence kill shows only the soldier's hands and weapon** (user report) | Not reproduced in `_C_100` (reaction fire with the camera behind attacker and target shows the whole soldier) | **[owner]** map name and screenshot |
| **Arrival view's wall glyph ("p")** | Placed at the top of a wall in the project, far lower in the real game; probably an effect of the ceiling cut the project no longer has | **[owner]** a screenshot with the same camera (or **[code]** re-render and compare) |
| **Black behind far polygons when looking up** with the wheel | At the lowest eye (aim - 4,800, ~33 degrees up) the view reaches the sky ring only where it or the backdrop is drawn | **[owner]** which map |
| **Other E/F maps vs real screenshots** | Only *Way to the Power Station* was compared for the backdrop; `_C_126` unchanged, `_C_123` 1,443 pixels differ | **[owner]** screenshots of other E/F maps |
| **Dir-0 view of Bratt** (and the other three directions) | Dir 3 and dir 2 were compared | **[owner]** a screenshot of dir 0 |
| **The real deployment camera** looks straight down | Ours is the tilted gameplay camera | **[owner]** a screenshot; **[exe]** the deployment camera setter |
| **The 8 markers of the real first-mission deployment** | `0x4794b0` does not give them (nobody scans in the pool); the project gives Bratt the Scan Module | **[owner]** which equipment the real soldiers had; **[exe]** whether placement cells scan |
| **Cut-scene lighting, lens, timing** | Untinted objects drawn with our light, `Focus N` as a focal length on a 36 x 24 gate, 30 frames a second inferred from track lengths | **[owner]** video of a real cut-scene; **[exe]** the sequence runtime `0x47fd00` |
| **Exposure 1.6** of viewer, main map, briefing backdrops, cut-scenes | The battle's 1.0 was measured; the others not | **[owner]** screenshots |
| **Shock waves, glows (`GLOW1`/`GLOW2`), main map fires, tube lid** | Drawn as the creators read; the look (black see-through, lid built from the hatch's corners) is assumed | **[owner]** screenshots |

## B. Read only in part, or not read

**Engine and rendering**
* The Gouraud light's **sign conventions** and the source of the corner vectors (`0x48cf48`); the project's shader keeps a world light until a screenshot fixes them.
* Which polygons the Glide **chroma key** hits besides type 20 (`[0x411064]` setter not traced): the alien's claws are kind 16 like the soldiers' sleeves.
* The user view's **collision lists**: `[0x4fa7b8]` (64-byte records, <= 150) is unidentified; whether the engine's scene holds the 2,000-high rail of `_C_108` (the project's soldier there is walled off in all four corners).
* **GLOW1/GLOW2** and the type-73 needle head, the Spike Gun's impact, what `0x42a7a0` does at a rod's end, the aliens' impact parts (`0x428e30` other callers), which side shell cases fly to (follows from the muzzle node's turn), whether the effect cards face the camera (their angles come from `0x403aa0`), the direction in which the ring of arrows and the heal crosses turn (assumed).
* Whether the executable's heights of **`_C_118`** (floors at about -47,700) are shifted so floors are positive (every effect there dies below height 0 in the project, so `BlobSystem.floorLevel` is the lowest floor).

**Data**
* The cell object word's **byte 0 and upper two bytes**; how the cells' object numbers beyond a world's catalogue (about 25% of cells, up to 182) select a model (props cover them in the maps; the rule itself is unknown); the rotation of cell objects.
* Unit record bytes +23/+24, +60, +62, +64..65, +71..+90; the level struct fields not named in [`data-formats.md`](data-formats.md).
* `font_0..3`, `addons`, `addons2` have **no palette** (the viewer shows them in false colour; the game draws them on its screens): which palette the engine selects.
* `InsertUnit`'s fourth argument (0/1/2); how `AND`/`OR` combine in a rule (left to right is assumed); `CrushWall`'s effect on the cell (assumed passable, line-of-sight height dropped).

**Rules**
* **Poison**: the executable calls `ExecutePoision` once at battle start and after loading a state; the real game applies it every turn a soldier stands in acid (user's observation over ten rounds); the executable path for that is **not found**, and whether a soldier below the maximum loses a net 2 or a net 1 per turn was not checked.
* The paralysis counter `+0x40` (5 -> 4 -> 3 -> 0, 2 -> 1 -> 0): what sets it (`0x46d24e`, `0x46d268`, weapon specials) is not worked out.
* Specials 2, 4 and 6 and `0x46f210`'s other kinds (queries of the shot and the move that were not matched to project code).
* Experience byte `+0x18`'s second purpose (it receives the same gain as a kill, capped at 144); the weapon-trouble **kind 1 case**'s cell object removal is done for the shield only.
* Whether the executable's new unit from the Squee'Coo change may act in the same turn (read: full points; the project agrees).
* **Multiplayer, hot seat, network, play by mail** are not implemented (only player 1 plays); the 3/4 damage reduction under more than one human player is not copied.

**Cut-scenes**
* `Seq_3`-`Seq_5`, `Dialog_09`, `Dialog_16` are reached by no place in the executable's tables (the loaders at `0x465d4a` choose by id 7 and 15: **[exe]**); the dialog set-up `0x46757d` (models/animations of `Dialog_07/14/15/16`) and the sequence runtime `0x47fd00` (events `Fade`, `Soundstart`, `Soundstop` that no data file uses) are identified by strings but **not read**.
* No script or place plays `Extro`'s speech; the speech of the scenes is not in the data folder under `extro.wav`.

**Screens and flow**
* The **Recruit row** is not fully drawn (armour lamps `uicons.LIB` 9 and 10, the weapon block, the badge), and its two text lines ("CON LW HW / TS MS LS") are the project's own; the battle panel draws no armour lamps either; sell icons (the unit rows' icons sell a soldier back: read, not ported) and the Unit Menu's undo button (never shown by the executable).
* **Load/save window**: the row code (15-pixel spacing was measured on a screenshot), slots beyond the ten shown (40 exist), the original's save format; whether the original keeps a battle in a save.
* **Level Options**: the co-op button, the network game's start, the saved window values before the first click.
* **Options bar**: the animation level's effect creators (level 1 skips them; the project always draws them), the animation resolution (`0x4604f0`), sprite 26's "disabled" states (`0x437540`, `0x461e80`, `0x42e8a0`: all answer here), the voices of recruits.
* **Campaign 2** (`_C_YYY`): its map's camera is a guess; how its squad gets into the pool (its missions place their own named soldiers).
* The report's first number: "Equipment Points 90" is from a screenshot, the campaign start by the code is 100.
* The credits' scroll speed; the real tips page stops after "...to the heat" (the file continues "diagrams.").
* The briefing voice numbering for place 90 and up (`MB139` does not exist; the files are one higher).
* **Unread large functions with possible game content**: `0x407e90` (character descriptors, read by name only), `0x46757d`, `0x47fd00`, `0x418f40` (a per-cell world-object update switching on object codes 1, 8, 0xd2, 0xd9, 0xa, 0x18, 0x32, 0x81, citing `GetSymbolObjectPtr`). The others of the largest uncited functions are editor, network, DirectDraw set-up and library code (see [`../binary-map.md`](../binary-map.md)).

## C. Things the project does that the executable does not (decisions, not unknowns)

* Bratt starts with the Scan Module (a real-game report against the code's pool).
* The poison is applied every turn (a real-game report against the code).
* The heavy stimulant does **not** lift fire points (the code) although the handbook says so.
* The stack-of-props rule (`Battlefield.stackedProps`), the deployment's "click a placed soldier takes him back" (the user's rule), the mouse wheel as a stand-in for the both-buttons drag, the save format, the 1,500 ms splash timings are the project's.
