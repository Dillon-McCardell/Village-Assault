# Effects

`summon_smoke.png` is the puff every troop bought from the shop arrives in. It has 16
frames of 72 x 80 px, 60 ms each, for a small troop and then again for one that is two
blocks wide or tall. The four rows are behind and in front of a blue troop, then the
same for a red one. The feet are at (36, 76).

`tools/art/draw_summon_smoke.lua` drew it. To change it, edit `summon_smoke.aseprite`,
then export it from the repository root and re-import the project:

```sh
aseprite -b --script-param out=village-assault/assets/effects/summon_smoke.aseprite \
  --script-param export=1 --script tools/art/draw_summon_smoke.lua
```

The troop appears 0.4 s in (`ARRIVAL_HIDDEN_SEC` in `scripts/test_unit.gd`), when the
smoke is thickest.

`dig_effects.png` is what `DigEffects` draws over the ground, in cells of 16 x 16 px:

| Row | Cells |
|---|---|
| 1 | Marks for a tile hit from its left side: soil, then ore with 3/4, 1/2 and 1/4 left |
| 2 | The same for a tile hit from its top left corner. Both are turned to fit other sides |
| 3 | The Miner's sack at the Hall: full, half empty, empty. Then the attention mark |
| 4 | A coin turning, 4 frames |

Chips and the pieces of a broken tile aren't here, because they copy the soil they come
from. `tools/art/draw_dig_effects.lua` drew it. To change it, edit `dig_effects.aseprite`
and export it the same way.
