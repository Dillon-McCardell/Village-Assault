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

`tools/art/draw_grunt.lua` drew the first `grunt_lvl1.aseprite`. It won't replace the
file unless forced, because that would discard hand edits.

## Rules

- Names end in the troop's level: `grunt_lvl1`. Higher levels should look older and
  meaner. Only level 1 exists so far.
- One art pixel is one world pixel. The standing body fits the troop's tiles (16×16
  for a Grunt) inside a 32×32 frame. Weapons may stick out.
- Pixels are fully opaque or fully transparent, with a dark `#241f31` outline.
- Boots rest on the bottom row in every frame, except on ladders, in the air or lying down.
- Draw the blue team, facing right. The export swaps `#57caff`, `#3b8fd6` and
  `#28569b` for the red team, so use those only for team-colored parts.
- Keep arms short: a hand is about 9 px from its shoulder at most.
- Every animation is a tag, listed below. Don't draw recoil or knockback into them; the
  game moves the troop.
- The export measures how high the head is in each frame, and the health bar follows it.
  Keep the head near the middle of the frame.
- `climb` and `roll` play while stepping up or down one block. Set the troop's
  `climb_sec` and `drop_sec` to their lengths. Each tag's user data lists where the feet go in
  each frame as `x,y` pairs from the tile being left (x forward, y down). No pixel may
  overlap the block. `daze` is a walk that plays right after a roll.
- `ladder` and `ladder_top` show his back, because he faces the rungs. Each has 16
  frames, one per pixel climbed, and plays backward on the way down. `ladder_top` is the
  last tile, where there are no rungs left to reach for. The game picks the frame from
  his height, so a planted hand or boot must drop exactly 1 px per frame. Boots go on the
  rungs, between the rails.
- `ladder_up` and `ladder_down` are attacks on someone above or below, with the same
  frame times as `attack`. `ladder_hurt` matches `hurt`. Boots stay on one rung, in row
  30, or row 22 for `ladder_down`, which is drawn 8 px higher to fit the knife below him.
  A sheet without a `ladder` tag keeps walking and attacking normally on ladders.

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
| `daze` | The first steps after a roll | 0.4 s | `walk` |
| `fall` | Dropping straight down | Loop, 0.24 s | `walk` |
| `land` | Hitting the ground after a fall | 0.44 s, cut to 0.16 s if he walks on | `idle` |
| `ladder`, `ladder_top` | Climbing a ladder | One frame per pixel, 16 each | `walk` |
| `ladder_up`, `ladder_down` | Hitting someone from a ladder | Fixed: same as `attack` | `attack` |
| `ladder_hurt` | Hit on a ladder | Same as `hurt` | `hurt` |
| `arrive` | The smoke he was summoned in lets go of him | 0.68 s | `idle` |
| `knocked` | Thrown back by a heavy blow | Fixed: `KNOCK_FLIGHT_SEC`, 0.34 s | Slides |
| `slam`, `lie` | On the ground after one. `lie` comes with `knocked` | 0.22 s, then a loop | Stands and waits |
| `get_up` | Getting up again | Fixed: `GET_UP_SEC`, 0.65 s | Stands and waits |
| `cheer`, `sulk` | The match is won, or lost or drawn | Loop, 1 to 1.5 s | `idle` |

These come in sets: `attack_up` with `attack_down`, `fall` with `land`, `cheer` with
`sulk`, all the `ladder` tags, and `knocked` with `slam`, `lie` and `get_up`.

- **Attacks** start on the frame that hits and end in the wind-up for the next hit.
- **`climb` and `roll`:** each tag's user data lists where the feet go in each frame as
  `x,y` pairs from the tile being left (x forward, y down). No pixel may overlap the block.
- **`attack_up`, `attack_down`, `cheer` and `arrive`** use the same `x,y` pairs for hops,
  measured from where he stands. `attack_down` is drawn 4 px back and 8 px up, with `4,8`
  in every frame, to fit the knife below him.
- **`ladder` and `ladder_top`** show his back, because he faces the rungs. They play
  backward on the way down. `ladder_top` is the last tile, where there are no rungs left
  to reach for. The game picks the frame from his height, so a planted hand or boot must
  drop exactly 1 px per frame. Boots go on the rungs, between the rails.
- **Ladder fights:** boots stay on one rung, in row 30, or row 22 for `ladder_down`, which
  is drawn 8 px higher to fit the knife below him.
- **`knocked`** is drawn level. The game adds the arc.
- **`lie`** should be about as long as he is tall, flat on the ground, with one leg showing.

The smoke troops arrive in is shared by all of them; see `../effects/README.md`.

To add a look, export it, set it as `sheet` on a `TroopSprite` named `Sprite` in the
troop's scene, and add it to `sheets` on `Remains` in `game.tscn`.
`tests/test_troop_sprites.gd` checks every sheet in this folder.
