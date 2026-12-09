# Cut-scenes and the opening screens

`Sequence.swift`, `SequencePlayer.swift`, `SplashAnimation`. Confidence words as in [`data-formats.md`](data-formats.md).

## Structure

The twelve folders under `Video/` (`Seq_1`, `Seq_3`-`Seq_5`, `Dialog_02`, `_03`, `_07`, `_09`, `_14`, `_15`, `_16`, `Extro`) are all the same kind of thing. A *shot* is a
`Model_<n>.cho` (a whole stage: every actor, prop and set piece is a part, plus the nodes `Cam1`, sometimes `camera_target`, and `dumb`) with an `Animation_<n>.cha` that moves
the nodes and carries `Focus N` and `Switch N` events. The folder's own `Objects/Prototyp.*` and `Textures/Texture.*` (the formats of a world's; the folder may be spelt
`OBJECTS` / `TEXTURES`) hold the meshes and pictures. The characters inside are the game's own `P0_...` skeleton models.

**Which files make a shot.** The executable opens `Model_<seq>_%d.cho` / `Animation_<seq>_%d.cha` (unpadded numbers; the dialog set-up is `0x46757d`: `Dialog_07\Animation_D07.cha`,
`Dialog_14`, `Dialog_15\Model_D15_%d.cho`, `Dialog_16\Model_D16_%d.cho` and `Img\`, read only for its strings). `Seq_4` and `Seq_5` count from 0 and skip numbers (`Seq_5` uses 0, 1, 2, 3, 7, 9, 10);
`Dialog_09` is one model through 18 animations (`Model_D09` + `Animation_D09_%d`); `Dialog_16` has stray zero-padded models the executable never names; `Animaton_3_6` and
`Animmation_3_18` are misspelt duplicates. `loadCutScene` encodes these rules.

## Camera and lens

* The eye is `Cam1` (translation, 16 vertex units to a skeleton unit, through the figures' skeleton-to-renderer mapping) and it looks along that node's local y axis (checked on `Seq_1` shot 2,
  where `camera_target` lies on that axis). **`Switch N`**: from that frame on the picture comes from camera node `CamN` (before any, `Cam1`). The camera's own z axis is its up direction, which is why the
  opening's first walk is shot on its side (the ring's gravity) and the camera turns upright over the first 4 seconds. The picture is kept upright; no roll is applied (a simplification: the node's
  other axes are not consistent between shots).
* **Lens**: `Focus 24 / 28 / 35 / 43 / 50` is read as a focal length on a 36 x 24 mm gate: vertical field of view `2 atan(12 / N)`. The pictures look right with it; *not confirmed in the executable*.
* The executable's sequence runtime (`0x47fd00`, C++) also knows the events `Fade`, `Soundstart`, `Soundstop`; **no data file uses them**.

## Timing and sound

* **30 frames a second** for the keys (*inferred from the lengths*: at 25 the animations run 3-18 s longer than their tracks, at 30 they end 3-7 s before the music, as an animation does; the constant was not found).
* The audio is not in the animation files: each cut-scene has a **CD track** (the string `T,30` beside the folder's names, `0x4cb770`-`0x4cbfb8`; `music/TrackNN.ogg` stand for the CD tracks): `Seq_1` 9, `Seq_3` 10, `Seq_4` 11
  (`Seq_5` has none and continues it), `Dialog_02` 12, `_03` 13, `_07` 14, `_09` 15, `_14` 16, `_15` 17, `_16` 18, `Extro` 19. The tracks hold music and speech together. Other programs: menus `2,3,4,5,6,7`, mission report `7,3,2`
  (`0x4cae2c`), credits `8` (`0x44c075`), mission control `5,4,2,5` (`0x4ca7b0`).

## What starts which sequence

The dialogue places of the campaign map: `Dialog_02` (place 10, the first step), `Dialog_03` (11, step 3), `Dialog_07` (15, step 9), `Dialog_14` (22, step 19), `Dialog_15` (23, step 20); places 12-14 also name `Dialog_07`,
16-21 the closing sequence but no step opens them. `Seq_1` is the intro (id 0), `Extro` the end (id 16: `ship.bmp` with `extro.wav`, `0x457430`-`0x457529`, which is the slide show). `Seq_3`-`Seq_5`, `Dialog_09`, `Dialog_16` are
reached by no place in the executable's tables (they may belong to unfinished places or to the loaders at `0x465d4a` that choose by id 7 and 15; **open**). A flag (`0x510d48`) chooses the window: full screen in campaign 1,
a framed window on `plate_7` (65, 57, 518 x 306) in campaign 2. `Waves/Speech/<1-9,A>/` are unit voices, not cut-scene speech.

## Drawing

* **Set pieces draw one side of a polygon, figures both.** Polygons run clockwise seen from their front: for every polygon of `Seq_1` and `Seq_3` (~15,000) the stored plane normal and the winding are exactly opposite when the
  plane id is positive and equal when negative; the **sign of the plane id says which side of the stored normal the front lies**, so culling by winding is the engine's own test (`Eng3d.dll` `0x40693f`: the double-sided plane test). The opening's shot 7 (above the
  tunnel) only works so. Figures must not be culled: their limbs are open sleeves; only parts that do not hang off a biped bone are one-sided (vertex mode 5, `front_facing`).
* **A figure's black is see-through where it is a cut-out.** `ENG3DFX.DLL` sets the Glide chroma key to 0 in one state setter (`0x4029c0`: `grChromakeyMode(1)`, value 0; `0x4029d4` turns it off). Which polygons use it is the polygon's
  type word: `draw_objects` (`Eng3d.dll` `0x40508c`) calls `[table + kind]` with four tables (one per shading class): 0 flat, 4 Gouraud, 8 textured, 12 transparent flat, **16 perspective textured**, **20 masked textured**
  (chroma key), 24 transparent textured, 28 additive (`alpha_plus`), 32 `alpha_minus`, 36 environment mapped, 40 box. Kind 20 occurs in effect sprites, the debris models and a few characters. **The alien's and the soldiers' polygons are
  all kind 16** with the same colour word, plane data and headers, so what makes the alien's claws see-through in the real game is **not known**. The stand-in: every part hanging off a biped bone is keyed, but only where the black is a region
  (7 of 8 taps three texels round it also black), so stitching and shading stay.
* The alien of shot 5 is a coarse model (21 parts of 5-15 vertices, open sleeves), not broken. Everything in the cut-scene objects is untinted (colour word 0 on 5,253 of 5,334 polygons): any lighting of them is ours (**the original's is not known**).
* The planet (`MODEL_*_PLANET`: one picture on a 167-vertex ball, colour words 0) is drawn unlit.

## The opening screens

1. **The 3dfx splash**: the Glide driver's own animation (`ENG3DFX.DLL` imports `grSplash`; Glide loads `3DfxSpl*.dll`): a lit, extruded "3dfx" logo. Resources `ANIM` (978,550 bytes: two pictures, 74 meshes, a 90-frame stream at 30 a second) and `PLUG`
   (the logo still, 180 x 90 x 24 bit). `SplashAnimation` draws it and is **emulated** against the DLL (`tools/reverse/splash_emulator.py`, `splash_port.py`): for all 90 frames every polygon, edge, shade and picture coordinate agrees. It plays 92 frames at 30
   a second (the 90 and the last one twice), the first 32 under a black quad that fades out, then fades to black in 60 steps: 5.07 s. *Not read:* the Voodoo's 4 x 4 dithering and its anti-aliased line width (one pixel here); *assumed:* the swap interval of the
   fade-out is two vertical syncs at 60 Hz, and the picture coordinates are in units of a 256-wide picture for the 128-wide one too.
2. `Bluebyte.bmp`, then `Sleep(0x5dc)` = **1,500 ms** (`0x44bcf1`), then `title.bmp` (`0x44bd06`); nothing in the code shows a fade or a "press any key" text; the title waits for the player.
3. The start-up code (`0x44bcc1`-`0x44c330`) then loads `GUI/plate_4.bmp` and selects `Menu_a` window 7, the main menu.
