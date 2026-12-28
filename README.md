# Incubation

A native macOS (Apple Silicon) port of *Battle Isle 4: Incubation* (Blue Byte, 1997), written in Swift and Metal.

It is a clean-room reimplementation: **no original code or data is in this repository.** The game's rules, screens and
behaviour were worked out from the original executable and its data files, and the app reads **your own copy of the game** at
runtime. You need to own the game (it is sold on GOG) and install its files once as described below.

Status: the campaign flow from title and menu through briefing, headquarters screens, battle and mission report is playable;
some details are still missing or unverified. See [PROGRESS.md](PROGRESS.md) for what works and what does not.

## Download (no development tools needed)

You need an Apple Silicon Mac with macOS 14 or later, and **your own copy of the game** (*Battle Isle: Incubation* from GOG; the app contains none of the game's files).

1. Download `Incubation-<version>.dmg` from the [latest release](https://github.com/maikschulz/incubation/releases/latest), open it and drag **Incubation** to **Applications**. The app is signed with a Developer ID and notarized by Apple.
2. Unpack the GOG installer as described next.
3. Start Incubation. The first time it asks for the folder that holds `Incubation.exe` (the `app` folder from step 2); it remembers the choice. **Settings…** in the app menu (Cmd+,) changes it.

### Graphics
The game is drawn as the original draws it, 640 x 480 stretched to the window. Tick **Full resolution** under **Graphics** in **Settings…** (Cmd+,; off by default) and the 3D views are drawn at the window's own resolution; the interface keeps its pixels, enlarged. The switch takes effect at once.

### Updates
**Incubation > About Incubation** shows the version. The app contacts nothing until you ask: **Check for Updates…** asks `api.github.com` (the public releases list of this project; no key, nothing about you in the request) whether a newer release exists and always answers. If you tick **Check for updates at launch** in **Settings…** (Cmd+,; off by default), it asks at every start and tells you only when one does. Nothing is installed by the app: the dialog's **Visit Downloads** button opens the release page, which offers the disk image, in your browser, and you drag **Incubation** to **Applications** again.

### Unpacking the GOG installer

The GOG installer (`setup_battle_isle_incubation_2.2.0.20.exe`, version 2.2.0.20 was used) is a Windows Inno Setup archive. Do not run it; unpack it to a folder of your own, for example `~/Games/incubation-original`.

- **With a Mac app, no Terminal and no Homebrew: [Extractor](https://github.com/tomkidd/Extractor)** (a window around `innoextract`). Download it from its [releases page](https://github.com/tomkidd/Extractor/releases), open it, choose the installer and the destination folder. Afterwards the destination holds an `app` folder with `Incubation.exe` in it. macOS may ask you to confirm opening an app downloaded from the internet. If you prefer the Terminal, use the next way.
- **With the Terminal: `innoextract`**, which needs [Homebrew](https://brew.sh) (or MacPorts) to install:

      brew install innoextract
      innoextract --silent -d ~/Games/incubation-original ~/Downloads/setup_battle_isle_incubation_2.2.0.20.exe

Either way you end up with `incubation-original/app` containing `Incubation.exe`, `Eng3d.dll`, `Missions/`, `Graphics/`, `Libs/`, `Waves/`, `music/`, `WorldSet/`, `DATA/` and the rest.

## Build from source

### Requirements

- A Mac with Apple Silicon, macOS 14 or later.
- A Swift 6 toolchain (the Command Line Tools are enough, Xcode is not required): `xcode-select --install`.
- The game's files, unpacked as described above.

### 1. Where the game data is found

The app finds the unpacked game in this order:

1. `--data <folder>` on the command line,
2. the environment variable `INCUBATION_DATA`,
3. the folder it remembers from an earlier choice, then `~/Games/incubation-original/app`; if neither holds the game, the app asks.

The app reads the data files and a few resources of the 3dfx splash DLLs; nothing is ever executed. `Incubation.exe` and `Eng3d.dll` are
the reference for development (see `tools/reverse`). Nothing from the game is copied into this repository, and `.gitignore` keeps it out.

### 2. Build

    git clone https://github.com/maikschulz/incubation.git
    cd incubation
    swift build -c release

### 3. Run the game

    swift run -c release incubation              # the game: title, menu, briefing, battle, report
    swift run -c release incubation --data /path/to/app    # with the game data somewhere else
    swift run -c release incubation --viewer     # the asset viewer: browse sprites, maps, 3D scenes, characters, sounds

The game is played with the mouse as in the original; the manual of the original (`Manual.pdf` in the installed game folder)
describes the rules and the screens. Keyboard shortcuts of the original that used Ctrl are Cmd here. Quit with Cmd+Q; Cmd+F (or the View menu or the green button) toggles full screen, where the 4:3 picture is drawn as large as fits and centred on black.

To check that the setup is right without opening a window:

    swift run -c release incubation --check-audio                     # decodes every shipped sound and music file
    swift run -c release incubation --screen title /tmp/title.png     # renders the title screen to a PNG

### 4. Make a double-clickable app

`scripts/package` builds the release binary and wraps it into `dist/Incubation.app` and `dist/Incubation-<version>.dmg` (the app, an Applications link, this README and the licence). It needs the Command Line Tools only. `dist/` is not committed.

    scripts/package                                    # ad-hoc signed: runs on this Mac, not for handing out

What it does, in order: `swift build -c release`, assemble the bundle (the icon is drawn by `Sources/Incubation/AppIcon.swift`, which `tools/package/make-icon` turns into an iconset; `Info.plist` is written by the script), sign it, optionally notarize and staple it, build the disk image, sign, notarize and staple that too.

For a build to hand to others, sign with your Developer ID and notarize. Store the notarization credentials once (an app-specific password from appleid.apple.com):

    xcrun notarytool store-credentials incubation-notary --apple-id <id> --team-id <TEAMID> --password <app-specific password>

then run

    SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=incubation-notary scripts/package

The script reads these settings from the environment:

| Variable | Meaning | Default |
|---|---|---|
| `SIGN_IDENTITY` | the codesigning identity | the first "Developer ID Application" identity in the keychain, else ad-hoc (`-`) |
| `NOTARY_PROFILE` | the `notarytool` keychain profile; without it nothing is notarized | unset |
| `VERSION` | the version in `Info.plist` and the disk image's name | the latest git tag without its `v`, else `0.1.0` |

The build number is the number of commits. To release a version: commit, tag it (`git tag v0.1.2`), run the script as above (the tag sets the version), push the commit and the tag, and attach `dist/Incubation-<version>.dmg` to a GitHub release. A signed build uses the hardened runtime; the program needs no entitlements.

The app contains the program only, never the game's files. Started from Finder it uses the folder it remembers, then `~/Games/incubation-original/app`, and otherwise asks for the folder with `Incubation.exe`; the game folder in **Settings…** changes it for the next start. `--data` and `INCUBATION_DATA` still win when given. Saves live in `~/Library/Application Support/Incubation`.

## Tests

    scripts/test      # swift test, retrying a known Command Line Tools flake (see the script)

The unit tests run on synthetic data. One group also runs against your installed game and is skipped when the data is not found.

## For developers

- [CLAUDE.md](CLAUDE.md): rules, layout, how to build and test, and **how to analyse the original executable** (the Python tools in
  `tools/reverse`, the emulators, and the ledger of what has been read).
- [PROGRESS.md](PROGRESS.md): current state and what is still to do.
- [docs/reference/](docs/reference/README.md): the current description of the game and the project, by topic; [docs/reference/open-questions.md](docs/reference/open-questions.md): what is unknown or not done. [docs/binary-map.md](docs/binary-map.md): which parts of the executable were read. [docs/archive/](docs/archive/data-survey-log.md): the old research log (not authoritative).

### More ways to run it

Asset viewer keys: `←` `→` previous/next item, `Tab` cycle bitmaps / sprite libraries / mission maps / 3D scenes / 3D battlefields / **play** / **characters** / **cut-scenes** (`Shift`+`Tab` goes back; in cut-scenes `Space` pauses, `,` `.` step one frame, `[` `]` one shot, `↑` `↓` one second, `←` `→` the previous/next scene, `0` restarts, `i` hides the text on the picture that names the scene, the shot, its file number, the frame and the soundtrack, which plays with the picture; `INCUBATION_VIEWER_SEQUENCE=Seq_4` opens the viewer on a scene), (in characters `↑` `↓` choose the animation, `←` `→` the model; drag to orbit, scroll to zoom), in the play section: click a red cell to deploy the squad, `Return` to start, click a unit and then a pale cell to move it (1 action point per step, 2 per diagonal), click a yellow-marked alien to fire (the title shows each target's chance), `Q` `E` turn, `U` use the object ahead, `D` defense mode, `R` rest, `P` stimulant, `H` first aid, `N` next unit, `Return` ends the turn (units walk and fight in animation; any key or click skips it, except in a script's camera sequence (a platform's slide, a footbridge's fall, a box's window), which runs to its end as in the original; an alien no soldier can see is drawn as a green ring with a spike if it is within about 8 cells, and not at all farther off; doors stand closed until a script opens them; shooting a barrel sets off the ones beside it); `S` random sound effect, `M` next music track, `.` stop audio.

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

- `Sources/IncubationKit`: the data layer and game rules. Original file formats in, plain Swift values out; no UI, GPU or audio.
- `Sources/Incubation`: the app. Metal rendering (palette lookup in the fragment shader), AVAudioEngine playback, the screens, the viewer window.
- `Tests/IncubationKitTests`: unit tests.
- `tools/reverse/`: Python scripts used to work formats out from the game's own code (emulators that run routines of the original as a reference); see its README.

## Licence and legal

The code in this repository is released under the [MIT licence](LICENSE).

*Battle Isle* and *Incubation* and all of the game's data (graphics, sounds, music, maps, texts, 3D models, the executable and DLLs)
belong to their rights holders and are **not** covered by this licence, nor distributed here. This project is not affiliated with
or endorsed by them.
