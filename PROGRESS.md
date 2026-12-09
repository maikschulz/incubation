# PROGRESS: state of the Incubation reimplementation

What works and what does not, as of the last commit. Rules and method: [`CLAUDE.md`](CLAUDE.md). The description of the game by topic is in [`docs/reference/`](docs/reference/README.md); everything unknown, unverified or not done is in
[`docs/reference/open-questions.md`](docs/reference/open-questions.md). "Seen" below means checked on a screen against the owner's screenshots of the real game; "read" means ported from the disassembly but not seen running. History is in git, not here.

## What works

**Data layer (decoded, tests against the real install)**
- Sprite libraries (`.LIB`), BMP/PAL, WAV/Ogg, inverted `.lcl` text, GUI scripts (`Menu_a/b/c.lcl`), text modules (`Txtmod_*`).
- `.lev` mission maps (grid, units, props, level struct incl. camera height and option defaults), mission scripts (all 153 parse; every command they use is handled).
- 3D: `prototyp.{din,bin}` meshes, `.3DW` scenes, `VISN` textures (the decoder matches `Eng3d.dll` pixel for pixel on all 306 pictures), `.cho` models and `.cha` animations, cut-scenes (`Video/`), the 3dfx splash (emulated against the DLL).

**Game (title -> menu -> campaign map -> briefing -> HQ screens -> battle -> report)**
- Screens: title, main menu (incl. the reduced menu), campaign/main map, briefing (typed text, voice), unit menu, upgrade menu with flights, item list, recruit, level options, load/save, commendation, end-of-battle, report, credits, slide show, cut-scene player, options bar.
- Battle: deployment, movement (move map and walk as the executable), line of sight (emulated), sight and scan markers, combat (hit roll, damage, scatter, armour, experience, statistics), weapon modes and area weapons, defence and reaction fire, rest/stimulants/first aid, equipment and box items, mines, shields, fires and glows, barrels, jet pack, pushing, poison, weapon failures, the computer's turn (`ComputerTurn`, all orders), mission scripts (doors, tubes, barriers, platforms, footbridge collapses with their falling models, ParaBombs, GrowingLand, spores, statues, cameras, objectives), undo/remind/recall as saved states, save/load.
- Camera: user view with the wall test, per-level highest eye, look-around, the four view directions, right-click turn, glide (emulated), script and event cameras, overview map.
- Effects: every weapon's effects and the blob engine (see [`docs/reference/effects.md`](docs/reference/effects.md)); sky ring, E/F distant backdrop.
- Sound: per-event sounds as the executable plays them, speech by voice and category, music tracks.
- Headless render specs for almost every screen (`CLAUDE.md`), used to compare against screenshots.

## What is not done or not verified (the headlines; the full list with how to settle each is in `open-questions.md`)

- **Textured polygons** are shaded by orientation in the battle (the project's own; the engine has no light there), with the battle's exposure measured together with it.
- **Not compared with the real game:** ParaBombs, the laser barrier beam, the platform slide (timing and look; its camera was matched to screenshots, but the executable's own start camera is not traced), the cut-scene lighting, the E/F backdrop on maps other than *Way to the Power Station*, the other three view directions of Bratt, the door sound, the defence-kill report.
- **Polygon type words 8 and 32** and the colour word's rule for non-textured kinds; which polygons the Glide chroma key hits besides type 20.
- **Poison** is applied every turn as the real game does (observed), though the executable's path for that is not found.
- **Not implemented:** multiplayer, hot seat, network, play by mail; the Recruit row's armour lamps, weapon block and badge; the real deployment camera (straight down); the options' animation level and resolution effects.
- **Unread code:** the other large uncited functions are editor, network and library code ([`docs/binary-map.md`](docs/binary-map.md)).
