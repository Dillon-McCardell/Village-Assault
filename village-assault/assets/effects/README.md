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
