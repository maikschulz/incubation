# Open questions and unfinished work

Everything that is **not known, not verified against the real game, or not done**, in one place. Each entry says what is known, what is missing and what would settle it. Items marked **[owner]** need a screenshot, a recording or an answer from the owner; **[exe]** can be settled by reading the executable; **[code]** is work in the project that needs no new information.
When an item is settled, delete it here and write the result into the topic's reference document (do not leave a "corrected" note behind).

## A. Not compared with the real game (the project's picture is plausible, never seen side by side)

| Topic | State | To settle |
|---|---|---|
| **ParaBombs (`_C_110`), platform slide (`_C_105`)** | Render headlessly (`battle:<m>:use=`, `endturn=`, `animate=`) and look plausible. From the owner's reports and screenshots: the parachutes glide in from the top (section C), and the slide's start camera matches. Timing and the other camera moves are not compared | **[owner]** recordings of the real game |
| **The second campaign's squad** | Read from the executable ([`rules.md`](rules.md), "Which soldiers deploy") and run through the first two missions' start without a window; the start of The Two Gore'Ther and the squad's deployment after it are not seen in the real game | **[owner]** the start of the first two wilderness missions |
| **Elevators** (Under-city, `_C_115`) | The rides are read from the executable (`0x4125d0`, [`scripts.md`](scripts.md)); they, the floors and the models were checked without a window only | **[owner]** a recording of a ride |

## B. Read only in part, or not read

**Rules**
* **Multiplayer, hot seat, network, play by mail** are not implemented (only player 1 plays); the 3/4 damage reduction under more than one human player is not copied.

**Screens and flow**
* **The original's save files** are not loaded. Their blocks and sizes are read ([`screens.md`](screens.md)), but no save of the original is at hand to build and test a loader against, and the fields inside the script and turn blocks would need one to be told apart. [owner]

## C. Things the project does that the executable does not (decisions, not unknowns)

* **`elevator2.wav` plays out.** The original starts it at the end of a ride and releases its buffer with only the sight rebuild between (`0x4128d4`...`0x412969`), so at most its onset is heard ([`audio.md`](audio.md)).
* **Speeds the original leaves to the machine**: the commendation's medal turns at 30 frames a second, and the computer's full progress bar is held for about a third of a second; the original times neither ([`battle-view.md`](battle-view.md)).
* **A recruit's voice** is decided by the name, so that it stays the same from mission to mission; the original draws one of 1...5 once, when the soldier is made (`0x478b36`, the recruit window `0x478cc4`; [`audio.md`](audio.md), "Speech").
* **The mouse wheel and the trackpad**, which the original does not take: a scroll up or down raises and lowers the eye in the user view, and a two-finger sideways swipe turns the view ([`battle-view.md`](battle-view.md)); both scroll the list of the load and save window ([`screens.md`](screens.md)).
* **Save files** are the project's own JSON, not the original's `Work/Saves/_n_.sav` ([`screens.md`](screens.md)).
* **The parachutes of `ParaBombs` start higher on Way to the Fort B (`_C_111`) than the executable puts them.** It places every bomb 48,000 up over its cell (`0x42b12e`; neither the creator `0x420950` nor the tick `0x41e725` adds to it), starts it `rand(0, 200)` ticks late, and watches from (0, 0, 3,200) aimed at the first one, 8,000 up, through the battle lens (`0x4162ea`). By those numbers most bombs of Way to the Fort A (`_C_110`) are above the picture when they start and glide in from the top, while every bomb of the Fort B drop appears inside it, its lowest point typically a fifth of the picture below the top edge (median 65 of 340 pixels, 97 at most). The user's report of the real game: they glide in from the top. The project raises such a start until the model is above the edge, by whole ticks of the fall (`FigureStage.heightAboveView`), so that bomb lands a little later. *Not known:* which of the two maps the report is of, or what would do this in the original. **[owner]** a recording of the start of Way to the Fort B
* **The camera shows the grates of Way to the Fort B (`_C_111`).** Its script opens three grates at the first turn with no camera command, and `OpenTube` (`0x410f10`) moves no camera, so the original opens them wherever the view happens to be; 143 of the 146 grate openings in the `_C_` scripts have a camera command before them, these three are the rest. The project adds a `MoveCamera` before each (`MissionScript.addedGrateViews`); the eye cells and heights were chosen from headless pictures.
* **Cut-scene soundtracks.** The release's `audio.dll` answers the game's CD calls with `music/Arack*.ogg`, whose tracks 9-14 are other pieces than `Track09`...`14` and which has no track 15-19; the project plays `Track*.ogg`, which fit the cut-scenes ([`audio.md`](audio.md)). *Not known:* what the original sounds like in a cut-scene on the owner's machine. **[owner]** by ear
* **Keys in a battle.** The original's unit commands answer to capital letters only (D, H, S, W, R, U: `0x473680`) and the briefing to a capital B (`0x451240`). The project takes either case ([`battle-view.md`](battle-view.md)).
