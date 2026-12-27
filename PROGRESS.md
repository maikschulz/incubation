# PROGRESS: state of the Incubation reimplementation

What works and what does not, as of the last commit. Rules and method: [`CLAUDE.md`](CLAUDE.md). The description of the game by topic is in [`docs/reference/`](docs/reference/README.md); everything unknown, unverified or not done is in
[`docs/reference/open-questions.md`](docs/reference/open-questions.md). "Seen" below means checked on a screen against the owner's screenshots of the real game; "read" means ported from the disassembly but not seen running. History is in git, not here.

## What works

**Data layer (decoded, tests against the real install)**
- Sprite libraries (`.LIB`), BMP/PAL, WAV/Ogg, inverted `.lcl` text, GUI scripts (`Menu_a/b/c.lcl`), text modules (`Txtmod_*`).
- `.lev` mission maps (grid, units, props, level struct incl. camera height and option defaults), mission scripts (all 153 parse; every command they use is handled).
- 3D: `prototyp.{din,bin}` meshes, `.3DW` scenes, `VISN` textures (the decoder matches `Eng3d.dll` pixel for pixel on all 306 pictures), `.cho` models and `.cha` animations, cut-scenes (`Video/`), the 3dfx splash (emulated against the DLL).

**Game (title -> menu -> campaign map -> briefing -> HQ screens -> battle -> report)**
- Screens: title, main menu (incl. the reduced menu), campaign/main map, briefing (typed text, voice), unit menu (with selling soldiers back in instant action), upgrade menu with flights, item list, recruit, level options, load/save, commendation, end-of-battle, report, credits, slide show, cut-scene player, options bar.
- Battle: deployment (the pool of soldiers still to be placed, stepped through on the unit panel, and taking one back, as the executable does), movement (move map and walk as the executable), line of sight (emulated), sight and scan markers, combat (hit roll, damage, scatter, armour, experience, statistics), weapon modes and area weapons, defence and reaction fire, rest/stimulants/first aid, equipment and box items, levers with their close-up, mines, shields, fires and glows, barrels, jet pack, pushing, roofs falling and walls crushing, poison, the Tr'Yn's brood, weapon failures, the computer's turn (`ComputerTurn`, all orders), mission scripts (doors, tubes, barriers, platforms, footbridge collapses with their falling models, `CrushWall`'s sinking walls, ParaBombs, GrowingLand, spores, statues, cameras, objectives, `GroundUnit`'s rise from its hole), undo/remind/recall as saved states, save/load.
- Camera: user view with the wall test, per-level highest eye, look-around, the four view directions, right-click turn, glide (emulated), script and event cameras, overview map.
- Effects: every weapon's effects and the blob engine (see [`docs/reference/effects.md`](docs/reference/effects.md)); sky ring, E/F distant backdrop.
- Sound: per-event sounds as the executable plays them, speech by voice and category, music tracks.
- Update check: the app menu's "Check for Updates…" and an optional silent check at every start (off until switched on in Settings, Cmd+,, which also holds the game folder) read the latest release from the public GitHub API and offer its release page, with the disk image, in the browser; the About panel shows the bundle's version. Nothing is downloaded or installed by the app. A bare binary has no bundle version, so it only says so.
- Headless render specs for almost every screen (`CLAUDE.md`), used to compare against screenshots.

## What is not done or not verified (the headlines; the full list with how to settle each is in `open-questions.md`)

- **Textured polygons** are drawn as their pictures alone in the battle (as the engine does, measured on a real screenshot) and in the cut-scenes; the viewer, main map, briefing and HQ screens still shade them by orientation (the project's own).
- **Not compared with the real game:** ParaBombs, the laser barrier beam, the platform slide (timing and look; its start camera was matched to screenshots), the eyes a walking unit is seen through (the walker is not drawn), the computer's first `NextPlayer` at mission start, the sinking walls of `CrushWall` (their smoke looks very bright), the roof falls, the Unit Menu's sell icons, the blood and explosion cards seen from one side.
- **Polygon kinds** are read in full (type 8 is plain textured, 32 `alpha_minus`; textured kinds ignore their colour word; only type 20 is chroma-keyed); what makes the aliens' claws see-through in the real game is not found.
- **Fires and smoke on an alien tube's grate:** the owner sees their position or depth wrong; comparing one frame of each found no difference (open).
- **Not implemented:** multiplayer, hot seat, network, play by mail; the original's save files; the report's one block a player in instant action and network games.
- **Unread code:** the other large uncited functions are editor, network and library code ([`docs/binary-map.md`](docs/binary-map.md)).
