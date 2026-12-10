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
| **Shock waves, glows (`GLOW1`/`GLOW2`), main map fires, tube lid** | Drawn as the creators read; the look (black see-through, lid built from the hatch's corners) is assumed | **[owner]** screenshots |

## B. Read only in part, or not read

**Engine and rendering**
* **`GroundUnit`'s scream** plays for units whose figure slot (`+0x4b`, `0x406500`) is odd. The project keeps the slots of the living units on the map (lowest free, the map's own units in record order, a soldier's when he is placed); not read: whether the executable creates the squad's models when the soldiers are placed or at the battle's start (the slots of the squad and so the parity of the first alien's would differ), and the short window between a unit's death and its figure's removal (`0x4779c0`). The same bit decides a sound of `RoofUnit` (`0x411d25`, `0x411b00`), not ported. [exe]
* **The Spore Cannon's player-side paths** (a soldier carrying a weapon of special 6, e.g. after a take-over; the player's click goes through the same shot test and so aims at the target's turn-start cell, not checked). [exe]
* The aliens' **claws are see-through** in the real game's cut-scene, but their polygons are kind 16, which the Glide driver draws with no key (only kind 20 is keyed, [`rendering.md`](rendering.md)); the project's key on figure atlases is a stand-in. Whether the character models (`.cho`) take another draw path in `Eng3d.dll` is unread: the engine's joint-data API is resolved but has no caller, while its sub-object and hide APIs are called by a C++ object wrapper (`0x4a6114` / `0x4a6180` / `0x4a61ec`) whose users were not read. [exe]
* The Gouraud light (`transform_gouraud_vectors`) never runs for the game's files (no kind 4 polygon); its sign conventions and the source of its corner vectors are moot.
* The user view's **collision lists**: `[0x4fa7b8]` (64-byte records, <= 150) is unidentified; whether the engine's scene holds the 2,000-high rail of `_C_108` (the project's soldier there is walled off in all four corners).
* **GLOW1/GLOW2** and the type-73 needle head, the Spike Gun's impact, what `0x42a7a0` does at a rod's end, the aliens' impact parts (`0x428e30` other callers), which side shell cases fly to (follows from the muzzle node's turn), whether the effect cards face the camera (their angles come from `0x403aa0`), the direction in which the ring of arrows and the heal crosses turn (assumed).
* **How the engine applies the tilt words** (`E3D_init_matrix_RzRxRy`, ordinal 13, read: the matrix is Rz(yaw) Rx Ry and the project reads it as the yaw first, then turns about the world's axes): the consumer of the matrix (the character and object transforms in Eng3d) was not read, so that a tilt acts about the world's axes and not the model's own is the reading of the matrix, not a seen result. The jet pack's pitch (tilt about x, 6 degrees at most) is drawn in the figure's own frame and could not tell the two apart. [exe]
* Whether the executable's heights of **`_C_118`** (floors at about -47,700) are shifted so floors are positive (every effect there dies below height 0 in the project, so `BlobSystem.floorLevel` is the lowest floor).

**Data**
* The cell object word's **byte 0 and upper two bytes**; how the cells' object numbers beyond a world's catalogue (about 25% of cells, up to 182) select a model (props cover them in the maps; the rule itself is unknown); the rotation of cell objects.
* Unit record bytes +23/+24, +60, +62, +64..65, +71..+90; the level struct fields not named in [`data-formats.md`](data-formats.md).
* `font_0..3`, `addons`, `addons2` have **no palette** (the viewer shows them in false colour; the game draws them on its screens): which palette the engine selects.
* `InsertUnit`'s fourth argument (0/1/2); how `AND`/`OR` combine in a rule (left to right is assumed); `CrushWall`'s effect on the cell (assumed passable, line-of-sight height dropped).

**Rules**
* **Poison**: the executable calls `ExecutePoision` once at battle start and after loading a state; the real game applies it every turn a soldier stands in acid (user's observation over ten rounds); the executable path for that is **not found**, and whether a soldier below the maximum loses a net 2 or a net 1 per turn was not checked.
* Specials 2, 4 and 6 and `0x46f210`'s other kinds (queries of the shot and the move that were not matched to project code).
* Experience byte `+0x18`'s second purpose (it receives the same gain as a kill, capped at 144); the weapon-trouble **kind 1 case**'s cell object removal is done for the shield only.
* Whether the executable's new unit from the Squee'Coo change may act in the same turn (read: full points; the project agrees).
* **Multiplayer, hot seat, network, play by mail** are not implemented (only player 1 plays); the 3/4 damage reduction under more than one human player is not copied.

**Cut-scenes**
* No script or place plays `Extro`'s speech; the speech of the scenes is not in the data folder under `extro.wav`.

**Screens and flow**
* **The camera at a battle's start and the user view after the first script** (the platform slide of Find Dr. Reich): the project starts the slide's glide from an eye over the first placement cell (inferred from the user's screenshots) and goes to the follow view when the script's animation ends. Searched in the executable: the place globals `0x5162fc/0x516300` are written only by `0x471fa0` (the Platform command, `0x412fea`, and two other callers `0x414fe2`, `0x4156a9` in the bridge and fall code) and `0x472990` (the click handlers `0x4719xx`-`0x4735xx` and a network message `0x47e68e`), never by the battle's start `0x47c0cf`; the view routines `0x450f60` (view at the selected place), `0x4510a0`/`0x451150`, `0x4533d0` (apply the current view mode) have only click/key/button callers, the script command `SelectNextUnit` (`0x441270`, unused by every script) and the state loader `0x41a6xx`; the turn manager `0x47d600`/`0x47dc60` calls none of them. The start camera of a battle is `0x452420`'s (middle of the map, almost straight down, see [`battle-view.md`](battle-view.md)); the free view over the first placement cell that the slide starts from is still inferred from the screenshots. Not found: what puts the camera back on the squad after a turn's script (the project does it when the animation ends). [exe]
* The **Recruit row** is not fully drawn (the weapon block `0x474220` and the badge `0x474af0`: their origin inside the row is unclear, the battle's frame stands at (206, 417) while the documented call origin is (205, 395)), and its two text lines ("CON LW HW / TS MS LS") are the project's own; the armour and fire-point lamps are drawn in the row, the battle panel and the Upgrade screen; sell icons (the unit rows' icons sell a soldier back: read, not ported) and the Unit Menu's undo button (never shown by the executable).
* **Load/save window**: the row code (15-pixel spacing was measured on a screenshot), slots beyond the ten shown (40 exist), the original's save format; whether the original keeps a battle in a save.
* **Level Options**: the co-op button, the network game's start, the saved window values before the first click.
* **Options bar**: the animation level's effect creators (level 1 skips them; the project always draws them), the animation resolution (`0x4604f0`), sprite 26's "disabled" states (`0x437540`, `0x461e80`, `0x42e8a0`: all answer here), the voices of recruits.
* **Campaign 2** (`_C_YYY`): its map's camera is a guess; how its squad gets into the pool (its missions place their own named soldiers).
* The credits' scroll speed; the real tips page stops after "...to the heat" (the file continues "diagrams.").
* The briefing voice numbering for place 90 and up (`MB139` does not exist; the files are one higher).
* The large uncited functions that remain are editor, network, DirectDraw set-up and library code (see [`../binary-map.md`](../binary-map.md)).

## C. Things the project does that the executable does not (decisions, not unknowns)

* Bratt starts with the Scan Module (a real-game report against the code's pool).
* The poison is applied every turn (a real-game report against the code).
* The heavy stimulant does **not** lift fire points (the code) although the handbook says so.
* The stack-of-props rule (`Battlefield.stackedProps`), the deployment's "click a placed soldier takes him back" (the user's rule), the mouse wheel as a stand-in for the both-buttons drag, the save format, the 1,500 ms splash timings are the project's.

* **Riders on a moving platform** (`_C_107`): all of them are drawn and none gets the detected spike, from the user's observation of the real game; the slide loop `0x412cee`...`0x412e25` reads no sight flag and the binary does not say why the flags the battle's start leaves on them do not hide or mark them (see `scripts.md`, `Platform`).
* **The Upgrade menu's name edit**: Escape and a click elsewhere while the name is typed are assumed (the modal loop `0x44b580` was not read). The record's byte +0x4d = 2 for the unit that cannot be renamed is taken to be Bratt.
* **The Upgrade menu's name field**: its width (the script's five 32-pixel tiles, 160 pixels, against 218 in an earlier screenshot of the real menu) and how the real gadget fills its rectangle were not found in the executable (`0x43cff0` makes the gadget, the draw of its kind was not read); what a click outside does to a running edit is not known (the input filter `0x4392e0` has no mouse case).

* **The battle's start camera over the deployment cells.** `0x452420` searches the cells for a first byte 70-73 and otherwise takes the middle of the eye's limits, but no file holds 70-73 in byte 0 and no code stores it (see `battle-view.md`), while the user's screenshots of the real game show the camera over the placement area. The project puts the free view (eye 24,000 high) over the first deployment cell in cell order, which a real screenshot of Advance to the Fort agrees with (marker spacing and position); that this is what `0x452420`/`0x450f60` do is *not read*, and a map whose first cell is not the one in the real view would show it.
* ~~**Side steps onto a ramp**~~ *settled (2026-12-10, the user watched the real game):* `_C_108`'s ramp at (22, 8)...(22, 11) (cell heights 599, 1,799, 2,998, 4,198) can be entered from the side in the real game too, as the move wave's height rule (`0x430d35`...`0x430d58`: the height difference over 1,600 at most 1) reads and the project does. Nothing to change.
* **The camera after a script's own camera move (`MoveCamera` at a turn's start, a lever's door).** Not found in the executable (`MoveCamera` `0x441aa0` and the glide `0x40eee0` save nothing, the turn function `0x47d600` calls no camera routine). The project gives the squad's camera back when nothing plays and the camera has stopped, **after a hold of 2 s *(assumed)*** for a view the script only set (`BattleScreen.scriptCameraHold`); before, a script that only moved the camera (`_C_103`, `_C_106`, `_C_109`, `_C_110`, `_C_113`, `_C_117`, `_C_119`) left it there for good, because the return was taken in the draw before the request arrived.
* **A walking alien's spike** shows when its walk is over, not before: the state has the alien on its end cell at once, and the spike there while the figure still walked in sight looked like one alien too many (`FigureStage.hiddenMarkers`, `walkers`). The executable's order of the marking (`0x4794b0` runs after each move) is not read for this.
