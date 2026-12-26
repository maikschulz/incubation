# Open questions and unfinished work

Everything that is **not known, not verified against the real game, or not done**, in one place. Each entry says what is known, what is missing and what would settle it. Items marked **[owner]** need a screenshot, a recording or an answer from the owner; **[exe]** can be settled by reading the executable; **[code]** is work in the project that needs no new information.
When an item is settled, delete it here and write the result into the topic's reference document (do not leave a "corrected" note behind).

## A. Not compared with the real game (the project's picture is plausible, never seen side by side)

| Topic | State | To settle |
|---|---|---|
| **Orientation shade on the other screens** | The engine has none (Glide: texture alone). The battle now draws the picture alone (measured on a real screenshot of the first mission, dir 2); the viewer, the main map, the briefing backdrops and the HQ screens still shade textured polygons by 0.65 + 0.35 x \|n . L\| and their exposures (1.6, 1.55...) were measured with it | **[owner]** a screenshot of each of those screens with a wall and a floor in view (then drop the shade there and re-measure) |
| **ParaBombs (`_C_110`), laser barrier beam (`_C_166`/`_C_167`), platform slide (`_C_105`)** | Render headlessly (`battle:<m>:use=`, `endturn=`, `animate=`) and look plausible; timing, camera and the beam's look not compared | **[owner]** recordings of the real game |
| **The 8 markers of the real first-mission deployment** | `0x4794b0` does not give them (nobody scans in the pool); the project gives Bratt the Scan Module | **[owner]** which equipment the real soldiers had; **[exe]** whether placement cells scan |
| **Exposure 1.6** of viewer and main map | The battle's 1.0 was measured (cut-scenes follow it), the briefing backdrops' 1.55 too; these two not | **[owner]** screenshots |
| **The Cy'Coo's hit chance** (`_C_107`) | The chance, the roll and the damage follow the executable; the Spore Cannon now aims at where the target stood when its side's turn began ([`rules.md`](rules.md)), which the owner's report of the project's Cy'Coos killing the whole squad in two rounds did not know of. Not compared with the real game after this change | **[owner]** a replay of the escort level |
| **Shock waves, glows (`GLOW1`/`GLOW2`), main map fires, tube lid** | Drawn as the creators read (all added to the picture); the look, and the lid built from the hatch's corners, are assumed | **[owner]** screenshots |
| **Fires and smoke on an alien tube's grate** (`_C_110`) | The owner sees the position or depth of both wrong. Compared by eye with one screenshot each (a burning grate; an opening one at about 2.2 s: lid, smoke width, where the smoke rises from): no difference found. The smoke's height over time and the flicker were not compared | **[owner]** a recording, or several screenshots of one grate from the moment it opens |
| **A door that sounds like a grate** ([`audio.md`](audio.md)) | The binary has no door that plays that sound; the whole-file play of `door.wav` was a candidate cause and is fixed | **[owner]** which door on which map |

## B. Read only in part, or not read

**Battle control**
* **The turn's own end after a keyboard order**: the check for spent action points was read on the battle loop's press and release paths (`0x41be7c`, `0x41bf9e`); whether a key order reaches it before the next mouse event is not traced. The project checks after every order. [exe]

**Engine and rendering**
* **`GroundUnit`'s scream** plays for units whose figure slot (`+0x4b`, `0x406500`) is odd. The project keeps the slots of the living units on the map (lowest free, the map's own units in record order, a soldier's when he is placed); not read: whether the executable creates the squad's models when the soldiers are placed or at the battle's start (the slots of the squad and so the parity of the first alien's would differ), and the short window between a unit's death and its figure's removal (`0x4779c0`). The same bit decides a sound of `RoofUnit` (`0x411d25`, `0x411b00`). **`RoofUnit`'s fall is not ported:** its aliens simply appear, without the drop from above and its `alien_scream.wav`, `crush.wav` and `drop.wav`. [exe]
* **The Spore Cannon's player-side paths** (a soldier carrying a weapon of special 6, e.g. after a take-over; the player's click goes through the same shot test and so aims at the target's turn-start cell, not checked). [exe]
* The aliens' **claws are see-through** in the real game's cut-scene, but their polygons are kind 16, which the Glide driver draws with no key (only kind 20 is keyed, [`rendering.md`](rendering.md)); the project's key on figure atlases is a stand-in. Whether the character models (`.cho`) take another draw path in `Eng3d.dll` is unread: the engine's joint-data API is resolved but has no caller, while its sub-object and hide APIs are called by a C++ object wrapper (`0x4a6114` / `0x4a6180` / `0x4a61ec`, see [`rendering.md`](rendering.md)) whose users were not read. [exe]
* The Gouraud light (`transform_gouraud_vectors`) never runs for the game's files (no kind 4 polygon); its sign conventions and the source of its corner vectors are moot.
* The user view's **collision lists**: `[0x4fa7b8]` (64-byte records, <= 150) is unidentified; whether the engine's scene holds the 2,000-high rail of `_C_108` (the project's soldier there is walled off in all four corners).
* **GLOW1/GLOW2** and the type-73 needle head, the Spike Gun's impact, what `0x42a7a0` does at a rod's end, the aliens' impact parts (`0x428e30` other callers), which side shell cases fly to (follows from the muzzle node's turn), whether the effect cards face the camera (their angles come from `0x403aa0`), the direction in which the ring of arrows turns (assumed).
* Whether the executable's heights of **`_C_118`** (floors at about -47,700) are shifted so floors are positive (every effect there dies below height 0 in the project, so `BlobSystem.floorLevel` is the lowest floor).

**Data**
* The cell object word's **byte 0 and upper two bytes**; how the cells' object numbers beyond a world's catalogue (about 25% of cells, up to 182) select a model (props cover them in the maps; the rule itself is unknown); the rotation of cell objects.
* Unit record bytes +59, +60, +76, +80, +84, +86; the level struct fields not named in [`data-formats.md`](data-formats.md).
* `font_0..3`, `addons`, `addons2` have **no palette** (the viewer shows them in false colour; the game draws them on its screens): which palette the engine selects.
* `InsertUnit`'s fourth argument (0/1/2); how `AND`/`OR` combine in a rule (left to right is assumed); `CrushWall`'s effect on the cell (assumed passable, line-of-sight height dropped).

**Rules**
* **Poison**: the executable calls `ExecutePoision` once at battle start and after loading a state; the real game applies it every turn a soldier stands in acid (user's observation over ten rounds); the executable path for that is **not found**, and whether a soldier below the maximum loses a net 2 or a net 1 per turn was not checked.
* Specials 2, 4 and 6 and `0x46f210`'s other kinds (queries of the shot and the move that were not matched to project code).
* Experience byte `+0x18`'s second purpose (it receives the same gain as a kill, capped at 144); the weapon-trouble **kind 1 case**'s cell object removal is done for the shield only.
* Whether the executable's new unit from the Squee'Coo change may act in the same turn (read: full points; the project agrees).
* **Multiplayer, hot seat, network, play by mail** are not implemented (only player 1 plays); the 3/4 damage reduction under more than one human player is not copied.

**Cut-scenes**

**Screens and flow**
* **The camera at the first script and at a turn start** (see [`battle-view.md`](battle-view.md)). The project starts the first turn's platform glide from an eye over the first placement cell, which agrees with the user's screenshots; where the executable takes that eye from is not read. At a turn start the start-up first sets a fixed camera (`0x41a71b`) and then the view mode's: whether the original is seen to glide in from that fixed camera is not checked (the project glides from where the last picture left it). [exe, owner]
* The **Recruit row** is not fully drawn (the weapon block `0x474220` and the badge `0x474af0`: their origin inside the row is unclear, the battle's frame stands at (206, 417) while the documented call origin is (205, 395)); the armour and fire-point lamps are drawn in the row, the battle panel and the Upgrade screen; sell icons (the unit rows' icons sell a soldier back: read, not ported) and the Unit Menu's undo button (never shown by the executable).
* **Load/save window**: the row code (15-pixel spacing was measured on a screenshot), slots beyond the ten shown (40 exist), the original's save format; whether the original keeps a battle in a save.
* **Level Options**: the co-op button, the network game's start, the saved window values before the first click.
* **Options bar**: the animation level's effect creators (level 1 skips them; the project always draws them), the animation resolution (`0x4604f0`), sprite 26's "disabled" states (`0x437540`, `0x461e80`, `0x42e8a0`: all answer here), the voices of recruits.
* **Campaign 2** (`_C_YYY`): its map's camera is a guess; how its squad gets into the pool (its missions place their own named soldiers).
* The credits' scroll speed; the real tips page stops after "...to the heat" (the file continues "diagrams.").
* The briefing voice numbering for place 90 and up (`MB139` does not exist; the files are one higher).
* The large uncited functions that remain are editor, network, DirectDraw set-up and library code (see [`../binary-map.md`](../binary-map.md)).

* **Elevators** (`_C_115`): the rides, the floors and the models were checked headlessly, not against the real game; how long a draw of the ride lasts (the project takes 20 a second, as for the platforms) and whether `elevator2.wav` is heard at all
  (the executable releases it as soon as it has started) are not known.

## C. Things the project does that the executable does not (decisions, not unknowns)

* Bratt starts with the Scan Module (a real-game report against the code's pool).
* The poison is applied every turn (a real-game report against the code).
* The heavy stimulant does **not** lift fire points (the code) although the handbook says so.
* The stack-of-props rule (`Battlefield.stackedProps`), the deployment's "click a placed soldier takes him back" (the user's rule), the mouse wheel as a stand-in for the both-buttons drag, the save format, the 1,500 ms splash timings are the project's.

* **Riders on a moving platform** (`_C_107`): all of them are drawn and none gets the detected spike, from the user's observation of the real game; the slide loop `0x412cee`...`0x412e25` reads no sight flag and the binary does not say why the flags the battle's start leaves on them do not hide or mark them (see `scripts.md`, `Platform`).
* **The Upgrade menu's name edit**: Escape and a click elsewhere while the name is typed are assumed (the modal loop `0x44b580` was not read). The record's byte +0x4d = 2 for the unit that cannot be renamed is taken to be Bratt.
* **The Upgrade menu's name field**: its width (the script's five 32-pixel tiles, 160 pixels, against 218 in an earlier screenshot of the real menu) and how the real gadget fills its rectangle were not found in the executable (`0x43cff0` makes the gadget, the draw of its kind was not read); what a click outside does to a running edit is not known (the input filter `0x4392e0` has no mouse case).

* **The battle's start camera over the deployment cells.** The marks `0x452420` searches for are set by `0x4310f0` (see `battle-view.md`: the cells whose points byte is 1); the project puts the free view (eye 24,000 high, aim 3,200 further) over the first such cell in cell order, which real screenshots of Advance to the Fort and of Way to the Fort A agree with. *Not read:* where the free view's height and aim come from when `0x453150` finds no soldier on the selected place (the straight reading of `0x452420` would leave the eye at the object's height looking down).
* **A walking alien's spike** shows when its walk is over, not before: the state has the alien on its end cell at once, and the spike there while the figure still walked in sight looked like one alien too many (`FigureStage.hiddenMarkers`, `walkers`). The executable's order of the marking (`0x4794b0` runs after each move) is not read for this.
* **The parachutes of `ParaBombs` start higher than the executable puts them.** It places every bomb 48,000 up over its cell (`0x42b12e`), starts it `rand(0, 200)` ticks late, and watches from (0, 0, 3,200) aimed at the first one, 8,000 up, through the battle lens; by those numbers a bomb over a far cell (Way to the Fort B) shows up as much as a fifth of the picture below its top edge. The user's report of the real game: they glide in from the top. The project raises such a start until the model is above the edge, by whole ticks of the fall (`FigureStage.heightAboveView`), so that bomb lands a little later. *Not found:* what does this in the original. [exe]
* **The camera shows the grates of Way to the Fort B (`_C_111`).** Its script opens three grates at the first turn with no camera command, and `OpenTube` (`0x410f10`) moves no camera, so the original opens them wherever the view happens to be; 143 of the 146 grate openings in the `_C_` scripts have a camera command before them, these three are the rest. The project adds a `MoveCamera` before each (`MissionScript.addedGrateViews`); the eye cells and heights were chosen from headless pictures. [owner, scripts]
* **The bomber of `ParaBombs` (2026-12-11).** Built from `0x415e90`, `0x42a8e0`, `0x41e631` and `0x42b150` (emulator-checked creators): plane, falling bombs, camera and the looping `bomber.wav` are in; the heading (yaw word 512) and the volume by distance (`0x436fd0`) were read from the executable and the DLL. Not read: the direction of the plane's bank (the second angle word grows 3 a tick; the project banks one way). Not compared with the real game.
* **A large unit is found on all nine of its cells** for pointing, placing and movement, but area effects (grenades, fire, mines, the flame thrower's cells) hit it only through its middle cell. The executable's area code also reads the cells' occupant words; whether it strikes a large unit once or once per covered cell is not read.
* **The Ray'Coos that The Hole's script inserts** (`NextTurn`, turns 3 to 7). The executable creates them on their cells (`0x4418c0`) with no entrance animation, after the computer's moves and before the player's view is rebuilt (`0x47d600`, `0x419d50`), so one a soldier has a line to is drawn at the player's turn start; the project does the same. A player's report of the real game says they do not appear but jump in, with the camera on them. Not explained: either something that hides them is not read, or what was seen are the Ray'Coos' own jumps (the project shows those, with the camera).
* **A marked cell outside the picture and the pointer.** The picker (`0x406d70`) takes whatever the engine's projection (`0x403960`, a routine of the 3D DLL) accepts; whether it accepts a floor point outside the view was not read. The project takes only points inside the picture.
* **The equipment in the battle panel** (`0x475a60`, mode 0 from `0x4757e0`): pictures from `Inv.LIB` on an 18 x 18 grid from (335, 415); places read from the function's stack variables, checked against one screenshot (Harvey: servo system and explosion pack).

* **Where `Explosion2`'s pieces start:** the cell record's prop (`[cell + 5]`, `0x404c40`) gives x, y and z (`+0x10`, `+0x14`, `+0x18`), the same record `0x42fa70` puts the mine model on, so the debris starts where the mine stands; the project uses the cell's middle and the scene's floor under it for both. Where a cell's record has a z that differs from the scene's floor the two would differ; the project has only the map's ~50 props, not a record for every cell.

* **How the original lets the player pick the jet pack landing facing.** The press shows the walk's nine marks (`0x4721a0`, click state 3), but the release (`0x471b00`) hands only coordinates to `0x472f10` -> `0x46ef50` -> the flight `0x411460`, and the chosen mark `[0x5162d4]` is read only by the pointer-move handler. The project uses the walk's choice as a stand-in (`GameState.jump(_:to:facing:)`).
