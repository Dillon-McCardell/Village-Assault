# Troop Art

Troops are drawn in [Aseprite](https://www.aseprite.org) 1.3.18.7 on a fixed pixel
grid, not made with an image generator. For each look:

- `NAME.aseprite`: the source, with one layer per body part, one tag per animation
  and a `body` slice whose pivot marks the feet. Edit this one.
- `NAME.png` and `NAME.tres`: exported for the game. Never edit these by hand.

After changing a source file, export and import it from the repository root:

```sh
./tools/build_troop_art.sh
/Applications/Godot.app/Contents/MacOS/Godot --headless --path village-assault --import
```

Set `ASEPRITE_BIN` if Aseprite isn't at `~/Repos/aseprite/build/bin/aseprite`.

`tools/art/draw_grunt.lua` drew the first `grunt_lvl1.aseprite`, and
`tools/art/draw_brute.lua` the first `brute_lvl1.aseprite`. They won't replace a file
unless forced, because that would discard hand edits. The Brute, the Miner and the
Ranger are jointed figures whose parts change order from pose to pose, so their files have a
single layer: change poses in the script, and use the file for touch-ups.
`tools/art/draw_ranger.lua` draws the Ranger. `tools/art/draw_miner.lua`
draws both of the Miner's files. Run it once for each, with `--script-param loaded=1` for
the one with the sack, or the two won't match.

## Choosing the art for a new troop

1. **Style:** draw 10 that differ in body, weapon, armor and personality, each with its
   idle running, beside a Grunt and in both team colors. One is picked, or described
   better and drawn again.
2. **Animations:** draw 3 options for each one the troop needs, in a scene from the game,
   in rounds: fighting, getting around, big moments.
3. **Finish:** redraw the picks, check every frame, and build them into the game. An arm or
   weapon in front of a troop never crosses its face, and from behind a raised arm passes
   behind its head.

Styles stay in `art/NAME/`, with a README of what was chosen for each animation. Attach
animation previews to the troop's GitHub issue instead of committing them.

## Rules

- Names end in the troop's level: `grunt_lvl1`. Higher levels should look older and
  meaner. Only level 1 exists so far.
- One art pixel is one world pixel. The standing body fits the troop's tiles: 16×16 for a
  Grunt in a 32×32 frame or a Miner in a 68×68 one, 32×32 for a Brute in a 124×78 one. The
  Ranger is only 24 px tall in her 16×32 (80×60 frame), so that the Brute towers over her.
  Weapons may stick out. The
  pivot is in the middle of the frame, which is mirrored to face left.
- The `body` slice is as wide as the troop's tiles. A sheet too wide for one row continues
  in further pairs of rows.
- Pixels are fully opaque or fully transparent, with a dark `#241f31` outline.
- Boots rest on the bottom row in every frame, except on ladders, in the air or lying down.
- Draw the blue team, facing right. The export swaps `#57caff`, `#3b8fd6` and
  `#28569b` for the red team, so use those only for team-colored parts.
- Keep arms short: a hand is about 9 px from its shoulder at most.
- Every animation is a tag, listed below. Don't draw recoil or knockback into them; the
  game moves the troop.
- The export measures how high the head is in each frame, and the health bar follows it.
  Keep the head near the middle of the frame.

## Animations

`idle`, `walk`, `attack` and `death` are required. Without one of the others, the troop
skips it and uses what the last column says. Timings are the Grunt's. "Fixed" ones are
set by the game, so the frames must add up to exactly that.

| Tag | Plays when | Length | Without it |
|---|---|---|---|
| `idle` | Standing | Loop | Required |
| `walk` | Walking | Loop, covers 32 px at the troop's speed | Required |
| `attack` | Hitting something level with him | Fixed: `attack_interval`, 1 s | Required |
| `attack_up`, `attack_down` | Hitting someone one block higher or lower | Fixed: same as `attack` | `attack` |
| `hurt` | Hit | Under 0.3 s | Nothing |
| `death` | Killed | 1 s | Required |
| `climb`, `roll` | Stepping up or down one block | Fixed: `climb_sec`, `drop_sec` | Slides |
| `climb_two`, `roll_two` | Stepping up or down two blocks | Fixed: `climb_two_sec`, `drop_two_sec` | Slides |
| `daze` | The first steps after a roll | 0.4 s | `walk` |
| `fall` | Dropping straight down | Loop, 0.24 s | `walk` |
| `land` | Hitting the ground after a fall | 0.44 s, cut to 0.16 s if he walks on | `idle` |
| `ladder`, `ladder_top` | Climbing a ladder | One frame per pixel, 16 each | `walk` |
| `ladder_high` | The tile below `ladder_top`, for a tall troop | Same | `ladder` |
| `ladder_up`, `ladder_down` | Hitting someone from a ladder | Fixed: same as `attack` | `attack` |
| `ladder_hurt` | Hit on a ladder | Same as `hurt` | `hurt` |
| `arrive` | The smoke he was summoned in lets go of him | 0.68 s | `idle` |
| `knocked` | Thrown back by a heavy blow | Fixed: `KNOCK_FLIGHT_SEC`, 0.34 s | Slides |
| `slam`, `lie` | On the ground after one. `lie` comes with `knocked` | 0.22 s, then a loop | Stands and waits |
| `get_up` | Getting up again | Fixed: `GET_UP_SEC`, 0.65 s | Stands and waits |
| `cheer`, `sulk` | The match is won, or lost or drawn | Loop, 1 to 1.5 s | `idle` |

Only the Miner has these, and he needs all of them. Hits land on the first frame, like
attacks. The dig swings last `attack_interval`, 1 s.

| Tag | Plays when | Length |
|---|---|---|
| `dig`, `dig_up`, `dig_down` | Hitting a tile beside, above or below him | 1 s |
| `dig_up_side`, `dig_down_side` | Hitting a tile across a corner | 1 s |
| `dig_up_shaft` | `dig_up` between two walls | 1 s |
| `dig_ladder` | Hitting a tile beside the ladder he's on | 1 s |
| `place_ready` | Holding the next piece of ladder until he may place it | Loop |
| `place` | Setting it down | 0.13 s |
| `call`, `call_low` | Gold blocks his job, with and without room to jump | Loop |
| `blocked` | He can't reach the rest of his job | Loop |

Only the Ranger has these. All of her shots last `attack_interval`, 1 s. The arrow leaves on
the first frame, and the last one holds the next arrow at full draw.

| Tag | Plays when |
|---|---|
| `attack`, `attack_up`, `attack_down` | Shooting about level, 35° up or 28° down |
| `attack_steep`, `attack_lob`, `attack_low` | Shooting 65° or 80° up, or 50° down |
| `ladder_shot`, with the same endings | The same from a ladder, leaning out |
| `confused` | Not used yet. For orders she can't finish (#72) |

These come in sets: `attack_up` with `attack_down`, `fall` with `land`, `cheer` with
`sulk`, all the `ladder` tags, and `knocked` with `slam`, `lie` and `get_up`.

- **Attacks** start on the frame that hits and end in the wind-up for the next hit. A
  heavy blow starts with its windup instead, and hits `blow_windup` seconds in.
- **A wide troop** is drawn on ladders with the ladder under its left half. Its climbs end
  8 px further on than the step and its drops start 8 px further back, because the game
  draws it that far from an edge.
- **`climb` and `roll`:** each tag's user data lists where the feet go in each frame as
  `x,y` pairs from the tile being left (x forward, y down). No pixel may overlap the block.
  Set the troop's `climb_sec` and `drop_sec` to their lengths.
- **`attack_up`, `attack_down`, `cheer` and `arrive`** use the same `x,y` pairs for hops,
  measured from where he stands. `attack_down` is drawn 4 px back and 8 px up, with `4,8`
  in every frame, to fit the knife below him.
- **`ladder` and `ladder_top`** show his back, because he faces the rungs. They play
  backward on the way down. `ladder_top` is the last tile, where there are no rungs left
  to reach for. The game picks the frame from his height, so a planted hand or boot must
  drop exactly 1 px per frame. Boots go on the rungs, between the rails.
- **Ladder fights:** boots stay on one rung, in row 30, or row 22 for `ladder_down`, which
  is drawn 8 px higher to fit the knife below him.
- **Shots:** `ranger_sprite.gd` lists where the arrow's point is in the last frame of each.
  `draw_ranger.lua` prints those numbers, so copy them over after changing a pose. Her arms
  and bow go in front of her fur collar, and behind her head when they would cross her face.
- **Her `climb`, `climb_two`, `roll` and `roll_two`** leave out any pixel inside the block, as
  if she were behind it.
- **Digging and calling** happen in tunnels one block high and wide, so his hands and arms
  stay within his tile. Swings may lean 3 or 4 px away from the tile he digs
  (`DIG_LEAN` in `miner_sprite.gd`); with a wall behind him, the game moves him back.
  Their hops are drawn into the picture, unlike those of `attack_down` or `cheer`.
- **The Miner's two sheets** have the same tags and timings, because the game swaps them
  when he picks up or drops his load.
- **`knocked`** is drawn level. The game adds the arc.
- **`lie`** should be about as long as he is tall, flat on the ground, with one leg showing.

The smoke troops arrive in is shared by all of them; see `../effects/README.md`.

To add a look, export it, set it as `sheet` on a `TroopSprite` named `Sprite` in the
troop's scene, and add it to `sheets` on `Remains` in `game.tscn`.
`tests/test_troop_sprites.gd` checks every sheet in this folder.
