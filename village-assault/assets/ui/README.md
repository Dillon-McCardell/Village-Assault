# UI Art

The UI matches the terrain tiles: 16-color pixel art drawn in the same browns,
gold, steel and parchment, with a 1-unit dark outline (`#241509`).

- `ui_frames.png`: 9-slice frames (panel, button states, parchment, inset,
  grabber, bar fill), each 16×16 art units at 2 px per unit.
- `ui_icons.png`: 24×24 icons in `scripts/ui/ui_art.gd` `ICON_NAMES` order:
  orders, troop types, stats, shop categories and job actions.
- `ui_theme.tres`: the project theme (`gui/theme/custom`). Every Control uses it,
  so prefer theme types over per-control style overrides.
- `fonts/Jersey10-Regular.ttf`: Jersey 10 by the Soft Type Project Authors, SIL
  Open Font License 1.1 (`fonts/OFL.txt`). Source: github.com/google/fonts
  (`ofl/jersey10`). It's chosen for unambiguous digits. It sits on a 10 px grid,
  so use sizes that are multiples of 10 (20 body, 30 headings, 40+ titles).
  It's imported without antialiasing, hinting or oversampling, so it rasterizes
  once at its design size and scales with nearest filtering like the tiles.
  Below 1x window scale that would drop pixel rows, so
  `UserSettings._update_font_rendering()` switches the font to MSDF there.

All of the art except the font is generated, not hand-edited. Change the recipes
in `scripts/tools/generate_ui_art.gd`, then rebuild from `village-assault/`:

```sh
GODOT=/Applications/Godot.app/Contents/MacOS/Godot
$GODOT --headless --path . --script res://scripts/tools/generate_ui_art.gd
$GODOT --headless --path . --import
$GODOT --headless --path . --script res://scripts/tools/generate_ui_art.gd -- theme
```

The project uses Nearest canvas texture filtering so pixel art scales cleanly.
