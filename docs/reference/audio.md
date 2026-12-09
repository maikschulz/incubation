# Sound, music and speech

`AudioEngine`, `GameSounds`, `Speech`, `BriefingVoice`. Confidence words as in [`data-formats.md`](data-formats.md).

## Engine behaviour

* DirectSound volumes and pans are hundredths of a decibel (the options bar steps in [`screens.md`](screens.md)). The project's `AudioEngine` hands out 16 voices, a free one first, and cuts the oldest only when all are busy (an earlier eight-voice round robin cut the briefing's voice after about eight beeps of the typing sound).
* **Levels in the project**: the effects level is applied to the samples of a sound as it starts (`AudioEngine.scaled`), not to the voice: an AVAudioPlayerNode that has not played yet takes a volume set while it is idle as a ramp from full volume, so after the options bar turned the effects down the first sound on each of the 16 voices was still heard (the user's report). Level 0 plays nothing; a loop already running keeps its level.
* **Loop flag**: `0x417710(handle, 1)` is DirectSound `Play(0, 0, DSBPLAY_LOOPING)` (`0x436ef0`), `0x417750` a `Release` that stops the sound (`0x4370d0`).

## Interface

* `PlayGUIClickSound` (`0x43e5e0`): 0 = `click_1.wav` (15 ms, a tick) when the pointer enters a gadget, 1 = `click_2.wav` (62 ms, the beep) when one is activated (`0x44b930`); panned by the speaker position (see the options bar). `textbeep.wav` is the briefing's typing sound; the briefing voice and the beep are loaded with the same call
  (`0x436b60(slot, path, 2, 0x460440(...))`: the **effects** volume for both) and the beep plays with a plain `Play` that sets no volume or pan, so the binary has them at the same level; the file is louder (RMS ~0.21 against 0.08-0.09 for the voices), which is what is heard.
* The camera turn plays **`select.wav`** (see [`battle-view.md`](battle-view.md)).

## Music

The CD tracks are `music/Track02.ogg`...`Track13.ogg` (`CDTrackProgram("6.5.3")` in mission scripts; cut-scene tracks 9-19, see [`cut-scenes.md`](cut-scenes.md); programs: menus `2,3,4,5,6,7`, mission report `7,3,2`, credits `8`, mission control `5,4,2,5`). Whether the `Arack*.ogg` set belongs to the add-on missions is a guess.

## Battle sounds

* **Doors**: `OpenDoor` and a door worked by the Use button (`0x410a20`, from `0x442122`, `0x46d184`, `0x40a6b5`) play `door.wav` (0.68 s) **looped through the ten draws of the slide and stopped after** (`0x410cc2`, `0x410d1f`), so the 0.5 s slide cuts it; `OpenTube` (`0x410f10`) and `OpenFrontDoor` (`0x4112e0`) play `tube.wav` (1.34 s) once and `air_current.wav` at the tenth draw (tubes); `OpenPlantTube` (`0x411150`) `planttube.wav`. The binary has no door that plays the grate's sound (the user hears doors like grates: the whole-file play was a candidate cause and is fixed; the exact door and map are still wanted).
* **Platforms** (`0x412a00`): `platform.wav` (byte for byte `air_current.wav`, 1.46 s, a whoosh) looped for the slide, `platform2.wav` (3.4 s, 95% of its energy under 100 Hz) once at the landing (`0x412ec1`) with the loop released at the same moment; the project plays the same files at the default effects level (-512 = 0.55); the user confirmed the platform sounds are right.
  `MoveWorld` (`0x40f230`): `platform.wav` looped for the 84 draws, then `platform2.wav` once while the 30 still draws run. `ParaBombs`: `bomber.wav`, `crush.wav` per landing. Barrier: `lbarrier.wav`. Box: `box.wav`. Mine: `mine.wav`. Jump: `jump.wav` at take-off (`0x4632b0` at `0x411721`; released at landing, so the 2.9 s file is cut after ~1.7 s) and `drop.wav` (0.03 s) at landing, a computer unit its own `S_ALI_<n>.wav`;
  the sounds go with their pictures: the weapon's sound when the fight animation starts (`0x40e217`), footsteps when the walk begins, ricochet/damage/alien cry when the shot lands; an alien model vanishes as its splatter starts; a killed barrel does not scream (only computer units' deaths do). Heal `heal.wav`, skill `skill.wav`, alerts `jammed.wav`, failure `damage.wav`/`jammed.wav`/`explosion.wav`, glow burst `gfire.wav`, explosion pack `explosion2.wav`, the computer's move bar `progress.wav`.

## Speech (unit voices)

* `LinkChrWithGroup(group, n)` writes record byte +0x55 (the voice, 1...12; 0 none) of every living unit of the group. The voice is part of the map's unit record (offset 85): Bratt 10, Major Rutherford 11, Chainsaw Steele 7, Dr. Reich 4, Casso/Lee/Wayne/Harvey 5, Knox 6, Simon 0...1, placeholders mostly 0; a fresh unit gets 0 (`0x476344`); the campaign's three soldiers have fixed voices (Bratt 10 `brno`, West 3 `maco`, Maxon 4 `mami`); **a recruit's is a random 1...5** (`0x478b36`; the project hashes the name so it stays the same between missions).
* **Voice -> files** (`0x47b660(x, y, kind)`; table `0x47bc28`): `Waves/Speech/<dir>/<prefix><cc><vv>.wav` (`"%sSpeech\%s\%s%02d%02d.wav"`, cc the category 1...7, vv the variant from 1): voice 1 `mano` (dir 1), 2 `mano` (2), 3 `maco` (3), 4 `mami` (4), 5 `mara` (7), 6 `mrd` (9), 7 `feno` (A), 10 `brno` (6), 11 `Rrd` (5), 12 `spdy` (8, six files `spdy0000..0005` at random, no category); 8 and 9 have no files. The player's type 20 (ComBot) and units of the computer never speak (`0x47b868`).
* **When**: only for a unit of the player whose turn it is (`0x43b2c0`); the previous voice is cut first (`0x4370d0`). Kind -> category: **1 and 2, selected** (kind 0 and 8; the press on a soldier with action points, `0x4714b0`; the select routine `0x471f00` only while his points are at least his allowance): category 1 when he has at least 3 hit points and 3 fire points, else 2; variants a draw `0x4638e0(0, 6)` / `(0, 5)`;
  **3, an order carried out** (kind 1, `0x471ad0`, a counter 0...5 shared by all soldiers: the line is said for the unit on the clicked cell if it belongs to the player and has points; with none silently); **4, a kill** (kind 2, `0x46c15e`, counter shared with category 7); **5, an object used** (kind 9, a draw `(1, 6)`: every working case of `ExecuteUse`, thirteen calls). Categories 6 and 7 are never asked for. The counters run 0...5 while the files start at variant 1 and stop at 3 or 4: a variant with no file is silent, the original's way.
* **Speech volume** step 0, -512, -1024, -10000 (silent) stepped 0 -> -10000 -> -1024 -> -512 -> 0 (`0x460c94`); `0x47bb72` passes it as the play volume; the project scales 0, 0.31, 0.55, 1. Not done: the multiplayer branches. The recruit window's soldiers' voices: *not found*.
