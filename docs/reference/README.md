# Reference: what the game is and how this project does it

The current description of the original game (*Battle Isle 4: Incubation*, 1997, GOG 2.2.0.20) as it was worked out from `Incubation.exe`, `Eng3d.dll`, `ENG3DFX.DLL`, the data files and the owner's screenshots, and of what the project implements. **These documents state what is true now.** History lives in git; the old chronological log is archived in
[`../archive/data-survey-log.md`](../archive/data-survey-log.md) (derivations and addresses, not authoritative).

| Document | Contents |
|---|---|
| [`data-formats.md`](data-formats.md) | Every file format: sprite libraries, `.lev` maps (level struct, cells, units, props), inverted text, 3D objects and scenes, `VISN` textures |
| [`characters.md`](characters.md) | `.cho` models and `.cha` animations, naming, chroma key |
| [`rules.md`](rules.md) | Memory layout of the executable, movement, line of sight, sight, hit chance, damage, weapons, buying, statistics, the turn change |
| [`computer-turn.md`](computer-turn.md) | The alien AI, the move map, paths |
| [`scripts.md`](scripts.md) | The mission script language and every command |
| [`battle-view.md`](battle-view.md) | Battle window, camera modes and gestures, buttons, panels, overlays, messages |
| [`effects.md`](effects.md) | The blob engine and every weapon's effect |
| [`rendering.md`](rendering.md) | What the engine draws and how, how the executable loads and calls the engine (export table by ordinal), and where the project's own choices are |
| [`screens.md`](screens.md) | Menus, windows, the campaign map, briefing, upgrade/unit/recruit, options, load/save |
| [`cut-scenes.md`](cut-scenes.md) | The `Video/` folders, camera, timing, the opening screens |
| [`audio.md`](audio.md) | Sounds, music, speech |
| [`routines.md`](routines.md) | An index of the routines of `Incubation.exe` by role |
| [`tools.md`](tools.md) | The headless picture and inspection specs and the reverse-engineering tools |
| [`open-questions.md`](open-questions.md) | **Everything not known, not verified against the real game, or not done** |

Conventions: addresses `0x4xxxxx` are in `Incubation.exe` unless the line says `Eng3d.dll` / `ENG3DFX.DLL`; confidence words are *read* (from the disassembly), *emulated* (a Unicorn run agrees), *measured* (against data or a screenshot), *assumed* (a guess that fits). A statement without a word is verified against the data. The ledger of what of the executable was read is
[`../binary-map.md`](../binary-map.md) (generated from the addresses cited in these documents, `Sources/`, `Tests/` and `tools/reverse/`).
