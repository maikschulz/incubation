# The computer's turn, the move map and paths

`ComputerTurn.swift`, `MoveMap.swift`, `GameState`. All **read** from the executable and implemented; deviations are listed at the end.

## Frame (`AISystemControl` `0x409940(player, callback)`)

For each of **two passes** (the first only for units whose weapon's maximum range `0x51b2ef` is above 1, the second for all), an inner counter 0...5 (the *range class*), then every living unit of the player with
action points left: a switch on its order byte (+0x47, eleven orders; +0x48 a countdown, +0x49/+0x4a the order it takes when the countdown is over, `0x40a6e0`) runs a short sequence of the helpers below. The sweep
repeats while any unit still had something to do. A unit with no action points left calls the interface's callback (the progress bar).

**Attack step** (`0x40a440(unit, mode 8 or 9 + group, 0)`, repeated until it returns 0): needs the weapon's action points (+`0x51b2fc`); builds the attack map (`0x42ff30`) and takes the list entry with the highest *kind*, kinds
0x1e...0x22 being **the class of the chance to hit** that unit (up to 20, 50, 70, 90, above; only targets with a chance above 0 and below 254, only visible ones, never type 0x3d or 0x23), the last entry among equals; mode 9 also
requires the target's group (+0x4e). It turns to the target (`0x46b450`), pays the weapon's action points, sets state 4 and attacks (`0x46cca0`). For the Enhanced Laser Gun's second mode (47) the map excludes targets with 4 or more hit points,
and for 45 (the paralysing laser) ones of a kind it cannot hold (`GameState.chanceClass`). A claw costs one point, so a six-point alien strikes six times a turn.

**Move step** (`0x40a750(unit, goal, a, class)`): the budget of the class is the unit's points, twice them, 30, 50, 100 or 250 (class 0...5); the move map within it lists the cells; they are scanned row by row for the goal:
**2** (`0x40b000`) a unit of another owner whose type species (+0x72) is not 2 (unorganic), **12** the same and not in state 1 (`0x40b040`), **1 and 3** a living unit of the same owner of species 1 other than itself (`0x40b080`),
**7** a unit of group `a`, **6** a free cell whose code (+0xb) is `a`, **11** a closed door (code 31). The best standing cell is searched among the target's eight neighbours (`0x40adc0`: most budget left, the first among equals), no more than two levels above or below the target; **for a large unit among the neighbours of those neighbours**, two steps out, and when one of the unit's own nine cells is among them it has arrived (10,000 points); the walk
takes the path as far as the real points go. A unit already beside its target does not move (path of 0 steps, points untouched); the flag +0x39 is then set and `0x46cca0` runs (the defending soldiers' fire). A unit beside a
closed door (code 31) opens it (`0x40a600`). A path that crosses another unit is not walked and **does not set the flag +0x39** (`0x40abc1` jumps to the end, past the store at `0x40ac77`): the unit keeps its points, so a unit behind its mate in a corridor is tried again when the mate has moved and all of a group go. The attack step (`0x40a440`) ends by writing the unit type's armour back into the record (`0x40a5bd`, `0x40a5c6`).

## The orders (class `c` = range class, `a` = byte +0x48; *attack loop* = the attack step repeated until 0; *tail* = end the unit's turn if the move or attack step set +0x39)

* **0 hunts**: attack loop; then move goal 2 with class `c` for `c` 0...2, each followed by the attack loop; goal 3 for class 3; goal 2 for class 4; goal 1 for class 5; tail. A hunter acts from the start whatever the distance (class 0 only for an
  enemy within its points, 1 within twice, 2 within 30 ... 5 within 250). **10 (berserk)** is the same with goal 2 always.
* **9** (124 aliens in the campaign) looks for cover, classes 0...3 only: a melee unit (maximum range 1) with 2 points first goes for an enemy with the points less 2 (goal 2, class 0), attacks, ends its turn. A unit in an enemy's line of fire
  (a hit chance on its cell, `0x42ff30` of every enemy with 10 points more, weapons 8, 13, 42, 46 left out) with fewer than 3 hit points flees (goal 10, class 2), attacks and defends; with more it attacks, flees (class 3), attacks, defends. An unexposed
  unit goes to a closed door (goal 11), opens one beside it (2 points), attacks and throws `rnd(0, 20)`: above 10 a ranged unit defends and a melee one flees (class 2) and attacks; otherwise a ranged unit goes for an enemy with 50 points (class 3) and defends,
  a melee one flees and attacks. **Goal 10** (`0x40b0d0`) scores each cell of the move map by 1.5 x the truncated distance to the *farthest* enemy, +1 per neighbouring wall (terrain 2), +5 for leaving the unit's row or column and +10 for both; highest wins, first among equals.
* **1, 2**: move goal 6 (the cell whose code is `a`), attack loop, tail. **3**: attack loop, move goal 7, tail. **4**: when no unit of group `a` lives (`0x40b210`) take the alert order, else the attack loop for the group (mode 9), move goal 7, the attack loop again; class 5: attack loop, goal 1.
* **5**: class 0 attack loop, move goal 2, attack loop; class 1 the count (`0x40a6e0`): at 0 the alert order (+0x49/+0x4a) is taken, else `a` falls by one and the unit's points go to 0. **6**: class 0 as 5; class 1 wakes the unit's group when any unit of another owner is within `a` cells (`0x40b250`).
* **7 holds**: attack loop (classes 0...4), defend in class 5 (`0x40a710`: weapon types 1 and 4 only), then points to 0 if it acted. **8** waits.
* In the first mission 1 of 10 aliens has order 0 and 9 have 8.

## The move map (`0x430a40(unit, passFriends, &out)`; the player's move numbers use the same call from `0x472ada`)

The unit's cell gets its points (a byte; class 1 doubles them *as a byte*), then at most that many **waves** run, each offering the four orthogonal neighbours of every cell of the last wave (`0x4308c0`, diagonal flag 0; order `(x,y+1)`, `(x-1,y)`,
`(x,y-1)`, `(x+1,y)`). A neighbour is entered if its points byte (+0xc) is still **0**, the source has *more* than the neighbour's delay (`[0x4feb81 + 23 x terrain class]`), the neighbour is free (a living unit blocks; with `passFriends`, set only
by the 30-point class, a unit of the same owner does not), the heights differ by less than 2 x 1600 (the cell's object word), +0x10 is not 1 or 2 (fire or mine), and for a large unit (size byte +0x74 = 1) the cell and its eight neighbours are free,
class 0 or 1, same height (`0x47a410`). A large unit **covers nine cells** (`0x47a240` writes its number into the eight round its own), which block the others and are free to itself (`0x430c84`); the walk checks every step and stops before the first cell a large unit does not fit on (`0x46e6cc`...`0x46e716`). It then holds *points - delay - 1*, is marked type 10 and joins the next wave (at most 2,000 entries). Consequences: a diagonal cell is two steps away; the **first wave to reach a cell keeps it**; a cell left with 0
counts as unvisited. Ladder cells (class 8) next to each other skip the height rule and add the unit's allowance less one (`0x430d22`). Units of special 1 or 14 get no map. `0x430ee0` adds the red-0 jump targets (type 60) for the jet pack and the bouncing
alien (special 15): `GameState.jumpTargets`; it also clears every cell with a mine or fire so nobody lands on one. **The move map closes a mine cell to every unit except the computer's** (`0x430ceb`): soldiers cannot step on a mine, aliens do and die;
burning cells (state 1) block every unit (`0x430cd5`, `MoveMap`).

## The path and the walk

`0x4305e0(x, y, goalX, goalY, &blocked, &steps)` goes back from the goal: it marks the cell 100 and takes, among the **eight** neighbours in order 0...7 (a diagonal only if both corner cells are free of units and not walls, `0x4303e0` -> `0x479c60`), the one with the
most points left (16 x them, a diagonal one less one; a neighbour needs at least the current value; later directions win ties) until it stands on the unit's cell (300 steps at most); `blocked` counts the cells of other units on the way. The AI does not walk a path
with `blocked` above 0 and does not move at all with 0 steps. The walk (`0x46e220`) takes a step only while the points left are at least its weight (1, a diagonal 2), pays the weight **plus the delay of the cell entered** and stops when the points are 0 or less
(`0x40ac97`).

## What the player sees of the computer's move (`0x46e220`, two visibility asks `0x4794b0`)

Only while the option "Enemy Move" (`[0x5129f4]`, `Txtmod_h` 54) is on: a unit in sight at the start of its move (kind 3): the walk is shown and the camera stays; starts out of sight and ends in sight (kind 2): the camera goes into its eyes (eye on the alien at body
height, aim where it goes 160 lower, engine view mode 4 `0x4034e0`) for the walk, then back; any other move happens at once, unshown. Only the user view (mode 2) follows the aliens (`0x40edb0`, glide); the overview, unit and free views stay put.

The walk changes no unit's visible state: it only asks what the walker sees (`0x46e330`, `0x46e385`, `0x46ee55`), and the squad's sight is made again (`0x4798c0`) after it. A detected spike therefore stays where it is until its own alien moves, and a walking alien is marked anew only when its walk is over (`FigureStage.hiddenMarkers`, `waitingMarks`).

## Not implemented

* The 3/4 damage reduction under more than one human player (`0x43b700`) is not copied.
