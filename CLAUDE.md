# CLAUDE.md — Incubation (native macOS reimplementation of Battle Isle 4: Incubation, 1997)

Swift 6 + Metal, Apple Silicon, macOS 14+. A clean-room reimplementation: **no original code or data is in this
repository**. The game's own files are read at runtime from `~/Games/incubation-original/app`
(`--data <path>`, else `$INCUBATION_DATA`). Never commit them (`.gitignore` excludes `*.exe`, `*.dll`, `original-data/`).

Where things are written down:

| File | What |
|------|------|
| `CLAUDE.md` (this file) | Rules, layout, how to build/test, **how to analyse the original** |
| [`PROGRESS.md`](PROGRESS.md) | Current state, what is known about the game, what is missing / to do |
| [`docs/binary-map.md`](docs/binary-map.md) | **Ledger of which routines/globals of `Incubation.exe` were already read** (generated; look here before disassembling) |
| [`docs/data-survey.md`](docs/data-survey.md) | Chronological log of every format, rule and routine worked out (≈2000 lines, "passes" 1–9). Its "not drawn" / "not modelled" lines are often **stale** — grep code and `git log` before trusting one |
| [`README.md`](README.md) | Build, run, the headless `--screen` / `--snapshot` / `--play` commands, viewer keys |
| [`tools/reverse/README.md`](tools/reverse/README.md) | What was learned about `Eng3d.dll` and how the emulator oracle works |

## Standing rules (from the owner)

1. **The executable is gospel.** `Incubation.exe`, `Eng3d.dll`, `ENG3DFX.DLL` are the source of truth; the owner's
   screenshots/videos of the real game are ground truth. Read the disassembly before choosing a behaviour; do not
   port behaviour from the manual or from memory when the code does not show it (e.g. the stimulant has no fire-point effect).
2. **Never invent.** No screens, steps, graphics or texts the original does not have ("remove the project's own
   texts and only print what the executable prints"). Controls come from the game's own libraries (`buttons.LIB`
   tiles named in the `.lcl` GUI scripts), not self-drawn stand-ins. Check the flow in the binary or ask for a screenshot first.
3. **Mark estimates honestly** — in code comments and in `docs/data-survey.md`; validate them against the binary later.
   A claim "read from the binary" can still be wrong: re-read the *callee*, not just the caller.
4. **Work autonomously.** Keep going until nothing is left that can't be done without the owner. Corrections arrive
   mid-turn; fold them in. Report outcomes faithfully (failing tests, things never seen on a screen, skipped steps).
5. Original **Ctrl shortcuts become Cmd** (also in any text the game shows); `ControlKey` maps Cmd+letter to the exe's code.
6. **No unprompted sub-agents.** Do the work as one agent; ask before spawning.
7. **Never run prettier.**
8. Commits end with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`. Commit each finished piece; update the
   `docs/data-survey.md` section and add a test in the same change. Commit/push only when asked, on a non-default branch if one is in use.
9. Treat the owner's identity/e-mail as private; never send it to external services. Use they/them for people whose pronouns are unknown.

## Layout

```
Package.swift                 targets: IncubationKit (library), Incubation (executable "incubation"), IncubationKitTests
Sources/IncubationKit/        data layer + game rules: original formats in, plain Swift values out. No UI, GPU or audio.
  LevelMap, GameState, GameScript, MissionScript, Combat, ComputerTurn, Equipment, Visibility, LineOfSight,
  MoveMap, FigureStage (animation of a turn), Blobs (effect objects), Battlefield (3D scene build), UserView,
  CameraGlide, SaveGame, Roster, *Decoder / *Library / Scene3DW / Character (file formats), EngineRandom, ...
Sources/Incubation/           the app: Metal renderers (PaletteRenderer, SceneRenderer), AudioEngine, PlaySession
  (a battle: state + stage + meshes), Viewer (asset viewer), Options (CLI), main.swift
Sources/Incubation/Game/      the game's screens: GameController (flow), BattleScreen, MenuScreens, HQScreens,
  LoadSaveScreen, MainMapScreen, MapOverview, UpgradeScreen, Screens (ScreenPainter for `Menu_*.lcl`), GameShots (--screen specs)
Tests/IncubationKitTests/     ~35 files; some read the real install (skipped when absent); emulator-agreement cases as JSON
tools/reverse/                Python analysis tools (see below)
scripts/test                  `swift test` with retries for a known toolchain flake
docs/data-survey.md           the research log
```

Rule of thumb: rules, parsing and anything testable without a GPU go in `IncubationKit`; drawing, input and audio in `Incubation`.

## Build, test, run

    swift build                       # debug; `swift build -c release` gives .build/release/Incubation (used for headless renders)
    scripts/test                      # swift test; retries only on "plugin for module 'TestingMacros' not found" (CLT flake)
    swift run incubation              # the game (--viewer: asset viewer)

Headless renders, no window (all take the game folder from `--data`/`$INCUBATION_DATA`):

    .build/release/Incubation --screen "<spec>" out.png
    # specs: title, menu, briefing:<m>, battle:<m>, battle:<m>:deploy:overview, battle:<m>:pull=<alien>:by=dx,dy,
    #   battle:<m>:...:overview:clickxy=x,y, props:<m>, libinfo:<lib>, leveloptions[:<m>], map:<m>, recruit, control:<m>,
    #   upgrade:<m>[:hover=x,y], aisim:<m>:<turns>, seq:<folder>:<shot>:<frame>   (see GameShots.swift)
    .build/release/Incubation --game-script "key x;click 320,150;tick 3;shot /tmp/s.png;quit"
    .build/release/Incubation --play Missions/_C_100.lev out.png ; --battlefield, --snapshot, --character, --units, --script, --check-audio

Script handlers can be run headlessly with extra options on a `battle:` spec: `use=<x>,<y>` (a soldier uses that cell: lever, terminal,
door), `endturn=<s>` (end the turn, show the picture s seconds in), `turns=<n>` (n whole turns), `animate=<s>` (play on), `blobs`
(print the live effect records by type). Example: `battle:_C_105:use=16,5:animate=2` (platform slide), `battle:_C_110:endturn=5` (ParaBombs).
Always look at the picture: the first look at ParaBombs found a missing-texture bug that no unit test caught.

## How to analyse the original

Tooling is Python in `tools/reverse` using the venv at the repo root (`unicorn pefile capstone pillow`):

    cd tools/reverse
    ../../.venv/bin/python exe.py sym <regex>      # function names from the Watcom debug info (≈900 named in Eng3d; exe has its own)
    ../../.venv/bin/python exe.py dis <addr|name> [n]
    ../../.venv/bin/python exe.py str <regex>      # strings
    ../../.venv/bin/python exe.py xref <addr>      # who calls / uses an address
    calls.py                                       # call graph helpers
    creator_emulator.py                            # runs the `Blob_Create*` effect creators in Unicorn to read their real arguments
    ray_emulator.py, area_emulator.py, glide_emulator.py, flight_emulator.py, projection_emulator.py, dir_emulator.py,
    eng3d_emulator.py, splash_emulator.py          # run the real routine, emit JSON cases; Swift tests compare the port to them

**Keep the ledger — do not read the same code twice.** The ledger is `docs/binary-map.md`, generated by
`tools/reverse/coverage.py` from every `0x4xxxxx` address cited in `docs/data-survey.md`, `Sources/`, `Tests/` and the
`tools/reverse` scripts (Eng3d.dll addresses are excluded; they overlap the exe's). So:

- **Before** disassembling anything: `../../.venv/bin/python coverage.py 0x<addr>` (or grep `docs/binary-map.md`). It prints the
  function and every place that cites it; open that survey line first and continue from it. `coverage.py --unread` lists the biggest uncited functions.
- **While** reading: write each address you read into the survey section and into a comment next to the code you port, as `0x40eee0`.
  An uncited address is, for the ledger, an unread one. Say what was learned and how sure it is (read / ported / emulated / guess).
- **After**: run `coverage.py` (no arguments) to regenerate `docs/binary-map.md` and commit it with the change.
- Limits: function entries are the targets of `call rel32` (the exe has no symbols), so a jump-table-only routine counts as part of
  the function before it; a citation means "looked at", not "fully understood" — the cited line says how far.

Method that has worked (in order of preference):

1. **Find the routine** by a string it uses (`exe.py str`), a script command name, or `xref` on a known global; then `dis`.
   Disassembly is x86-32, Watcom calling convention (args on the stack, as `push`ed right to left in the listing).
2. **Port it** with the same constants and operation order; comment the address (`0x40eee0`) next to the code.
3. **Emulate it** in Unicorn on random inputs, dump cases to `Tests/IncubationKitTests/*.json`, and test the Swift port against them
   (done for line of sight, projection, flight, glide, textures). A first emulation fed wrong inputs once (script numbers
   instead of the 16×-stored ones) — check how the game *stores* data before trusting a reference run.
4. **Compare with a screenshot** from the owner for anything visual; measure (brightness, sizes) rather than eyeball.

Facts you need to read the code correctly:

- Memory layout: image base 0x400000; level struct is the first 0x360 bytes of a `.lev`, loaded at `0x4fced0`
  (address − 0x4fced0 = file offset). Script command arguments are four-byte slots from `0x50bef8`.
- **Engine `rand(a, b)` (`0x463870`, `0x4638e0`) = `a + r×b`: `b` is a *width*, not a limit.** Use `EngineRandom` / `BlobSystem.random`.
  Never read a pair of pushed numbers as `low...high`.
- Combat rolls (hit, damage `0x46c960`, strike scatter, box code) all follow `a + r×b`; verified.
- Effects are "blobs": 78 types in the tick table at `0x420814`; each has a creator (`Blob_Create*`), a tick routine and an emitter.
- Camera moves are glides (`0x40eee0`, `ViewGlide`): one divisor fixed at the start, ends when the step just taken is
  within 30 on all six coordinates, no snap to the goal; a jump if the eye heights differ by more than 32,000.
- Level struct fields: +0x105 id, +0x244 name, +0x349 world set, +0x357 height, +0x35b width, +0x20a equipment points ×4,
  +0x21a skill points, +0x21e tech level, +0x222 game type (1 campaign, 2 skirmish, 3 multiplayer, 4 test, 5 arena),
  +0x223 mission no., +0x224 camera ceiling (default 19,200; maps hold 19,200–64,000).
- Sprite libraries (`.LIB`) hold per-sprite anchors; some libraries' anchors are garbage (e.g. 318,258) — use an anchor only
  when it lies inside the sprite, else the centre. Reticles 43–47 of `mp.LIB` anchor at (12,5) of 25×16.
- Overview map (`0x4532a0`): eye 146,000 straight above the middle of the eye limits through the battle lens; whole viewport; 8.8 px/cell.
- The original's text/label strings come from `DATA/TXT/English/GUI/Txtmod_*.lcl` and `DATA/GUI/Menu_*.lcl`; trust them over invented wording.

## Conventions

- Swift 6 strict concurrency; value types (`struct`, `enum`) with `Sendable`; the state machine (`GameState`) is deterministic and
  takes `EngineRandom` so results can be tested. UI never mutates rules state except through `GameState`/`GameScript`.
- Happenings (`GameState.Happening`) carry what the animation needs; `FigureStage` plays them; the app draws.
- Comment the **address** of the original routine a piece of code ports, and mark guesses with "assumed"/"estimate".
- A new behaviour = a test (unit test on synthetic data; emulator-agreement test where a reference run exists) + a
  `docs/data-survey.md` section + `PROGRESS.md` if it changes the open list.
- Keep `docs/data-survey.md` append-only in spirit; correct stale claims in place with a dated note when found.
