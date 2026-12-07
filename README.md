# incubation

A native macOS (Apple Silicon) port of *Battle Isle 4: Incubation* (Blue Byte, 1997),
written in Swift with Metal. It is a clean-room reimplementation: no original code or
data is in this repository. The app reads the user's own copy of the game data at runtime.

Working rules, the method for analysing the original and the project state: [CLAUDE.md](CLAUDE.md), [PROGRESS.md](PROGRESS.md).

## Original data

The GOG installer (`setup_battle_isle_incubation_*.exe`) is an Inno Setup archive.
Unpack it outside the repo:

    brew install innoextract
    innoextract --silent -d ~/Games/incubation-original ~/Downloads/setup_battle_isle_incubation_2.2.0.20.exe

The game lives in `~/Games/incubation-original/app`. See [docs/data-survey.md](docs/data-survey.md).

## Build and run

Needs a Swift 6 toolchain on Apple Silicon (the Command Line Tools are enough; Xcode is not required).

    swift build
    swift run incubation              # the game: title, menu, briefing, battle, report (`--viewer` for the asset viewer)
    scripts/test                      # swift test, retrying a known toolchain flake (see the script)

The game folder is `--data <path>`, else `$INCUBATION_DATA`, else `~/Games/incubation-original/app`.

Asset viewer keys: `←` `→` previous/next item, `Tab` cycle bitmaps / sprite libraries / mission maps / 3D scenes / 3D battlefields / **play** / **characters** (in characters `↑` `↓` choose the animation, `←` `→` the model; drag to orbit, scroll to zoom), in the play section: click a red cell to deploy the squad, `Return` to start, click a unit and then a pale cell to move it (1 action point per step, 2 per diagonal), click a yellow-marked alien to fire (the title shows each target's chance), `Q` `E` turn, `U` use the object ahead, `D` defense mode, `R` rest, `P` stimulant, `H` first aid, `N` next unit, `Return` ends the turn (units walk and fight in animation; any key or click skips it; an alien no soldier can see is drawn as a green ring with a spike if it is within about 8 cells, and not at all farther off; doors stand closed until a script opens them; shooting a barrel sets off the ones beside it); `S` random sound effect, `M` next music track, `.` stop audio.

Headless checks (no window needed):

    swift run incubation --snapshot Graphics/Title.bmp /tmp/title.png   # render a bitmap, a .LIB contact sheet or a .lev map overview to a PNG
    swift run incubation --snapshot WorldSet/World_D00/Worlds/LEVEL04C.3DW /tmp/scene.png   # 3D scene or one object (.../Objects/<name>)
    swift run incubation --battlefield Missions/_C_117.lev /tmp/field.png                   # the 3D battlefield of a mission (INCUBATION_SCHEMATIC=1: coloured blocks)
    swift run incubation --play Missions/_C_100.lev /tmp/play.png                          # a scripted game session: deploy, start, step; also checks picking
    swift run incubation --character P0_001 P0_M0_001 6 /tmp/c.png                          # a posed character (model, animation or -, frame)
    swift run incubation --snapshot WorldSet/World_A00/Textures /tmp/sheet.png      # all textures of a world (or .../Textures/<name>)
    swift run incubation --screen briefing:_C_100 /tmp/b.png           # a game screen: title, menu, briefing:<m>, loading, prepare, end, battle:<m>, seq:<folder>:<shot>:<frame>
    swift run incubation --game-script "key x;click 320,150;tick 3;shot /tmp/s.png;quit"   # the game's flow without a window; also `sequence Seq_4 5`
    swift run incubation --screen leveloptions /tmp/l.png              # also: arena, campaign, credits, slideshow, map:<m>, recruit, itemlist, upgrade:<m>[:hover=x,y], control:<m>, aisim:<m>:<turns> (the computer's turns against an idle squad)
    swift run incubation --check-audio                                   # decode every shipped WAV/Ogg file

## Layout

- `Sources/IncubationKit`: the data layer. Original file formats in, plain Swift values out; no UI, GPU or audio.
- `Sources/Incubation`: the app. Metal rendering (palette lookup in the fragment shader), AVAudioEngine playback, the viewer window.
- `Tests/IncubationKitTests`: unit tests on synthetic data. One suite also runs against the real install when it exists and is skipped otherwise.

`tools/reverse/` has the Python scripts used to work formats out from the game's own code
(an emulator that runs `Eng3d.dll` as a reference, and a readable reference decoder); see its README.
