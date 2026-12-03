# Original data survey (GOG 2.2.0.20, 284 MB extracted)

Engine DLLs shipped with the game: `Eng3d.dll`, `ENG3DFX.DLL` (3dfx/Glide path), `aWin.dll`,
`BGLWin*.dll` (Blue Byte Game Library), `audiere.dll`, libogg/libvorbis. Executables:
`Incubation.exe`, `Editor.exe`, `iDesigner.exe`. `Manual.pdf` documents the rules.

| Ext | Count | Where | Status |
|-----|-------|-------|--------|
| wav | 407 | Briefing/, Waves/ | standard WAV |
| ogg | 32 | music/ | standard Ogg Vorbis |
| bmp | 108 | Graphics/ | standard 8-bit BMP |
| pal | 24 | Graphics/ | actually BMP files, used for their palette |
| txt | 123 | DATA/TXT, WorldDesc | plain text (localised strings, unit data — to check) |
| dir | 42 | */Textures/ | text, starts `3DI [DIRECTORY]`, lists texture names |
| din | 42 | */Textures/ | binary, magic `DBIN`, texture blobs |
| 3dw | 42 | WorldSet/*/Worlds/ | text, starts `3DW [COORD_SYSTEM]`, scene description |
| cho | 237 | CHData/Objects, Video/ | binary models (`V100ModelDesc`, `V100PartDesc`) |
| cha | 245 | CHData/Animations, Video/ | binary animations (`KeyFramedAnimationDesc`) |
| lib | 79 | Libs/ | binary sprite/GUI libraries (header of small ints, offsets) |
| img | 42 | Video/*/IMG | binary, `TRIG.IMG` looks like a trig lookup table |
| bin | 21 | Video/*/Objects | binary, unknown |
| lev | 155 | Missions/ | binary mission maps (_C_ campaign, _M_/_O_ multiplayer?, _S_ skirmish, ...) |
| lcl | 176 | Missions/ | obfuscated mission scripts/settings. Not a plain XOR key; per-offset scheme |
| gcl | 2 | DATA/ | plain text `[LCL]` settings |

Missions: 150 `_C_` (campaign), 50 `_M_`, 50 `_O_`, 20 `_S_`, 30 `upgrade`.

## Suggested order of attack

1. Standard formats first (BMP/PAL, WAV, OGG, text), so a window can show real art and play sound.
2. `.lib` sprite libraries and fonts, so the GUI can be drawn.
3. `.lev` maps plus unit/terrain tables, enough to render a battlefield.
4. `.lcl` decoding, for mission scripts and objectives.
5. `.cho`/`.cha`/`.din`/`.3dw`, the 3D models, animations and scene files, in Metal.
6. Game rules, then AI, using `Manual.pdf` and the data tables as the spec.
