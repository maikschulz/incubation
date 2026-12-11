# Cut-scenes and the opening screens

`Sequence.swift`, `SequencePlayer.swift`, `SplashAnimation`. Confidence words as in [`data-formats.md`](data-formats.md).

## Structure

The twelve folders under `Video/` (`Seq_1`, `Seq_3`-`Seq_5`, `Dialog_02`, `_03`, `_07`, `_09`, `_14`, `_15`, `_16`, `Extro`) are all the same kind of thing. A *shot* is a
`Model_<n>.cho` (a whole stage: every actor, prop and set piece is a part, plus the nodes `Cam1`, sometimes `camera_target`, and `dumb`) with an `Animation_<n>.cha` that moves
the nodes and carries `Focus N` and `Switch N` events. The folder's own `Objects/Prototyp.*` and `Textures/Texture.*` (the formats of a world's; the folder may be spelt
`OBJECTS` / `TEXTURES`) hold the meshes and pictures. The characters inside are the game's own `P0_...` skeleton models.

**Which files make a shot.** The executable opens `Model_<seq>_%d.cho` / `Animation_<seq>_%d.cha` (unpadded numbers; the part loader `0x465cc0`, whose dialog cases include `0x46757d`: `Dialog_07\Animation_D07.cha`,
`Dialog_14`, `Dialog_15\Model_D15_%d.cho`, `Dialog_16\Model_D16_%d.cho` and `Img\`). `Seq_4` and `Seq_5` count from 0 and skip numbers (the loader names `Seq_4` 0, 1, 3, 4 and `Seq_5` 0, 1, 2, 3, 7, 9, 10);
`Dialog_09` is one model through 18 animations (`Model_D09` + `Animation_D09_%d`); `Dialog_16` has stray zero-padded models the executable never names; `Animaton_3_6` and
`Animmation_3_18` are misspelt duplicates. `loadCutScene` encodes these rules.

## Camera and lens

* The eye is `Cam1` (translation, 16 vertex units to a skeleton unit, through the figures' skeleton-to-renderer mapping) and it looks along that node's local y axis (checked on `Seq_1` shot 2,
  where `camera_target` lies on that axis). **`Switch N`**: from that frame on the picture comes from camera node `CamN` (before any, `Cam1`). The camera's own z axis is its up direction, which is why the
  opening's first walk is shot on its side (the ring's gravity) and the camera turns upright over the first 4 seconds. The picture is kept upright; no roll is applied (a simplification: the node's
  other axes are not consistent between shots).
* **Lens** (*read*, the sequence player's event handler `0x480300`): an event `Focus N` sets the focal distance in pixels on a 480-pixel-high picture from a table: N = 24 -> 400, 28 -> 500, 35 -> 613, 50 -> 877, 85 -> 1,477, 135 -> 2,350, 200 -> 3,500, **every other N (43 included) -> 765**; the player scales it by the picture's height / 480, so the vertical field of view is `2 atan(240 / distance)` in a window of any height (`CutScene.lensDistance`). The table is close to 17.5 x N pixels, which is a 36.5 mm-wide gate on 640 pixels. **The player keeps one lens for the whole sequence** (one object, field `+0x58`; nothing resets it when a shot or a part is loaded): a shot without a `Focus` event at its first frame (an event at frame 1 or 2 runs only after the first frame) keeps the lens the shots before it left, also across the parts of a sequence, and **the first shot starts with a focal distance of picture width x 10 / 13 pixels** (`0x4652c0`: 492 for 640 x 480, 398 for the 518 x 306 window, whose picture is 306 high, so its vertical field is narrower). Nearly every shot has one (`Dialog_09` mostly not, `Dialog_16`'s first shot not); an event's text can hold a `Switch` as well, so the lens is read from every command of the text, not from a text that starts with `Focus`.
* **Events** (the same handler, which cuts the event text into words at spaces, commas, tabs and line feeds, a carriage return staying on its word, and reads numbers with `atoi`: `Focus 43..0` is 43; one event can hold several commands, `Switch 4` and `Focus 50.0` on two lines, done in order; `CutScene.commands(in:)`): `Switch N` sets the camera node, `Focus N` the lens, `Soundstart N` / `Soundstop N` call the player's sound start / stop with the number N, `Fade P Q` stores a level P (0...100) and a second number Q in two fields of the player that **no code reads**, so it does nothing. **No data file uses `Soundstart`, `Soundstop` or `Fade`.** The handler's messages when a scene cannot be set up: "Couldn't find model descriptor.", "Couldn't find animation descriptor.", "Couldn't create model.", "Couldn't add animation to model." (`0x47fd00` loads the stage's model and animations by descriptor name).

## Timing and sound

* **30 frames a second** for the keys (*read*: the frame step `0x47f6a0`, called from `0x465b70`, advances the scene by the milliseconds since the last call x 0.03, `0x4b157c`; at that rate the animations end 3-7 s before the music). The picture of one call is the engine's usual frame (`Eng3d.dll` ordinals 12 `set_camera`, 8 `reset_object_list`, the scene's objects checked in, 5 `init_frame_rendering`, 11 `draw_unsorted_objects`, 10 `draw_sorted_objects`, 46 `flush_transparent_polygons`, 6 `exit_frame_rendering`; `0x47f798`...`0x47f848`); the camera is an engine object "Main camera" (`V100Camera`) in a scene called "Film" that takes the transform of the node `Cam<n>` each frame. A part (a shot) is over when the scene's first animation reports that it has finished (`+0x30`, answer 6): then the next shot is loaded, or the next part, and nothing is drawn in that call. Each shot's load sets the camera node back to `Cam1`.
* The audio is not in the animation files: each cut-scene has a **CD track program** (the string `T,30` beside the folder's names, `0x4cb770`-`0x4cbfb8`; the parser `0x42c040` splits at any of ` .,|;:*+/` and stops at a number above the CD's track count, so the `30` ends the program: the track plays once; `music/TrackNN.ogg` stand for the CD tracks): `Seq_1` 9, `Seq_3` 10, `Seq_4` 11
  (`Seq_5` has none and continues it), `Dialog_02` 12, `_03` 13, `_07` 14, `_09` 15, `_14` 16, `_15` 17, `_16` 18, `Extro` 19. The tracks hold music and speech together. Other programs: menus `2,3,4,5,6,7`, mission report `7,3,2`
  (`0x4cae2c`), credits `8` (`0x44c075`), mission control `5,4,2,5` (`0x4ca7b0`).

## What starts which sequence

The sequence player (`aSeqPlayer.cpp`: start `0x465b98`, frame step `0x465b70`, part loader `0x465cc0`) is started with a **sequence id** (`0x456fc0(id)`) and plays **one or more folders one after the other**: the loader picks the part by a counter that starts at 0, grows each time a part ends (`0x47f6a0` answers 6) and ends the sequence when it has no part left. The ids and their parts (the jump table `0x467fa4`; `CutScene.folders(forSequence:)`):

| id | parts, in order | started by |
|---|---|---|
| 0 | `Seq_1`, `Seq_3`, `Seq_4`, `Seq_5` | the opening of campaign 1 |
| 1 | `Extro` | places 16-21 (the closing sequence; no step opens them) |
| 2 | `Dialog_02` | place 10 (step 1) |
| 3 | `Dialog_03` | place 11 (step 3) |
| 7 | `Dialog_07`, `Dialog_09` | place 15 (step 9); places 12-14 name it too |
| 14 | `Dialog_14` | place 22 (step 19) |
| 15 | `Dialog_15`, `Dialog_16` | place 23 (step 20) |

Each part sets its own music program (below; `Seq_5` has none). The end of the whole campaign is `Extro` and then the slide show (`ship.bmp` with `extro.wav`, `0x457430`-`0x457529`). **The window** (*read*, `0x456fc0`, corrected 2026-12-11): the start clears the full-screen flag `[0x510dc0]` and only the two id-less starts set it, the opening (campaign step 1 and `[0x510d48]` set) and the closing (`Extro`); **every sequence started by its id (the dialogues 2, 3, 7, 14, 15) is framed**: `plate_7` with the picture 518 x 306 at (65, 57) and the focal distance scaled to that picture, in either campaign (`CutScene.isFullScreen(folder:)`; the earlier "full screen in campaign 1" was a guess that showed "Visit Urelis' Office" 640 x 480, a narrower view with the same vertical field; the user's screenshot of the real game fixed it). `Waves/Speech/<1-9,A>/` are unit voices, not cut-scene speech.
**How a sequence ends** (*read*): the main window's message handler (`0x4555ed`, `0x455796`, `0x45578d`) treats a left click, a double click, a right click or a character key in this state (8) as one event, and the player's own last frame posts a left click to the window (`0x454ce4`), so **the end of the last part and any click or key are the same path** (`0x457180`): all remaining parts are dropped, the music stops and the player is freed (`0x465c00`), the last picture stays for one second (`Sleep(1000)`), and the game goes on at `0x457590` (the main map, or the slide show after `Extro`). When the campaign's final step flag `[0x510c58]` is 0xff the handler first waits 4 seconds.

## Drawing

* **A shot's pictures are decoded for every part of its stage**, not only the parts the first frame shows: beams, impacts and figures that enter later (the alien shots and the impacts in `Seq_3`) are drawn with their own pictures. (A texture array built from the first frame left them mid grey.)
* **Set pieces draw one side of a polygon, figures both.** Polygons run clockwise seen from their front: for every polygon of `Seq_1` and `Seq_3` (~15,000) the stored plane normal and the winding are exactly opposite when the
  plane id is positive and equal when negative; the **sign of the plane id says which side of the stored normal the front lies**, so culling by winding is the engine's own test (`Eng3d.dll` `0x40693f`: the double-sided plane test). The opening's shot 7 (above the
  tunnel) only works so. Figures must not be culled: their limbs are open sleeves; only parts that do not hang off a biped bone are one-sided (vertex mode 5, `front_facing`).
* **A figure's black is see-through where it is a cut-out.** `ENG3DFX.DLL` sets the Glide chroma key to 0 in one state setter (`0x4029c0`: `grChromakeyMode(1)`, value 0; `0x4029d4` turns it off). Which polygons use it is the polygon's
  type word: `draw_objects` (`Eng3d.dll` `0x40508c`) calls `[table + kind]` with four tables (one per shading class): 0 flat, 4 Gouraud, 8 textured, 12 transparent flat, **16 perspective textured**, **20 masked textured**
  (chroma key), 24 transparent textured, 28 additive (`alpha_plus`), 32 `alpha_minus`, 36 environment mapped, 40 box. Kind 20 occurs in effect sprites, the debris models and a few characters. **The alien's and the soldiers' polygons are
  all kind 16** with the same colour word, plane data and headers, so what makes the alien's claws see-through in the real game is **not known**. The stand-in: every part hanging off a biped bone is keyed, but only where the black is a region
  (7 of 8 taps three texels round it also black), so stitching and shading stay.
* The alien of shot 5 is a coarse model (21 parts of 5-15 vertices, open sleeves), not broken. Everything in the cut-scene objects is untinted (colour word 0 on 5,253 of 5,334 polygons), and **the engine lights none of them**: the Glide driver draws a textured polygon as its picture and a flat one as its colour word (see [`rendering.md`](rendering.md)); the objects are kind 0, 16, 20 and 28 only, no Gouraud kind. The project draws cut-scenes unlit at the battle's exposure 1.0.
* The planet (`MODEL_*_PLANET`: one picture on a 167-vertex ball, colour words 0) is drawn unlit.

## The opening screens

1. **The 3dfx splash**: the Glide driver's own animation (`ENG3DFX.DLL` imports `grSplash`; Glide loads `3DfxSpl*.dll`): a lit, extruded "3dfx" logo. Resources `ANIM` (978,550 bytes: two pictures, 74 meshes, a 90-frame stream at 30 a second) and `PLUG`
   (the logo still, 180 x 90 x 24 bit). `SplashAnimation` draws it and is **emulated** against the DLL (`tools/reverse/splash_emulator.py`, `splash_port.py`): for all 90 frames every polygon, edge, shade and picture coordinate agrees. It plays 92 frames at 30
   a second (the 90 and the last one twice), the first 32 under a black quad that fades out, then fades to black in 60 steps: 5.07 s. *Not read:* the Voodoo's 4 x 4 dithering and its anti-aliased line width (one pixel here); *assumed:* the swap interval of the
   fade-out is two vertical syncs at 60 Hz, and the picture coordinates are in units of a 256-wide picture for the 128-wide one too.
2. `Bluebyte.bmp`, then `Sleep(0x5dc)` = **1,500 ms** (`0x44bcf1`), then `title.bmp` (`0x44bd06`); nothing in the code shows a fade or a "press any key" text; the title waits for the player.
3. The start-up code (`0x44bcc1`-`0x44c330`) then loads `GUI/plate_4.bmp` and selects `Menu_a` window 7, the main menu.

## Watching a scene in the viewer

The viewer's last section (`Tab`, or `Shift`+`Tab` from the first) plays a `Video/` folder as the game does (the parts of a sequence in the game's order with the lens carried over, 30 frames a second) and can be paused and stepped. The text on the picture names the folder, the shot (its place in the folder and the number in its files' names: `Seq_4` has `Model_4_0`, `_1`, `_3`, `_4`, so its third shot is `Model_4_3`), the frame inside the shot, the lens, the last animation event and the time in the scene; the same line goes to the terminal whenever the picture is stopped or stepped. The headless `viewseq:<folder>:<seconds>` draws and prints the same. The scene's soundtrack (the CD track of the folder, `Seq_5` continuing `Seq_4`'s) plays from where the picture is while it plays and stops when the picture is paused or stepped; the text names the track and the second in it.
