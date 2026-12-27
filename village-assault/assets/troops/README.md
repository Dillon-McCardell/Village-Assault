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
- Boots rest on the bottom row in every frame, except on ladders.
- Draw the blue team, facing right. The export swaps `#57caff`, `#3b8fd6` and
  `#28569b` for the red team, so use those only for team-colored parts.
- Tags are `idle`, `walk`, `attack`, `hurt`, `climb`, `roll`, `daze` and `death`. A walk loop covers 32 px at the
  troop's speed. `attack` starts on the frame that hits and lasts one attack interval,
  ending in the wind-up for the next hit. Keep `hurt` under about 0.3 s. The game adds
  the recoil, so don't draw the troop sliding.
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

To add a look, export it, set it as `sheet` on a `TroopSprite` named `Sprite` in the
troop's scene, and add it to `sheets` on `Remains` in `game.tscn`.
`tests/test_troop_sprites.gd` checks every sheet in this folder.
