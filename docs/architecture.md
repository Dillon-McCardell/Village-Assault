# Where gameplay rules live

`scripts/game.gd` and `scripts/world/territory_manager.gd` hold most of the game's rules.
This page maps what each one does, which peer owns the state, and what has already moved
into a file of its own. Paths are relative to `village-assault/`. Line counts are from
December 2026 and only show relative size.

## Terrain: `scripts/world/territory_manager.gd`

| Responsibility | Lines | Who owns the state | Tests |
|---|---|---|---|
| Generating the map | 480 | Every peer builds it from the shared seed | `test_territory_manager.gd` |
| Walking, climbing and paths | 400 | Worked out from terrain, not stored | `test_territory_manager.gd` |
| Tiles, digging and ore | 240 | Host, sent to the client | `test_territory_manager.gd`, `test_mining_selection.gd` |
| Setup, layers and snapshots | 240 | Each peer | `test_territory_manager.gd` |
| Mining overlays | 160 | Each peer, for its own screen | `test_mining_selection.gd` |
| Spawn points and Hall ground | 160 | Worked out from terrain, not stored | `test_unit_spawning.gd`, `test_village_halls.gd` |
| Ladders | 60 | Host, sent to the client | `test_miner_ladders.gd` |

Already separate, and owned by `TerritoryManager`:

| File | What it does | Tests |
|---|---|---|
| `world/fog_of_war.gd` | What each team has explored and sees, and the fog picture | `test_fog_of_war.gd`, `test_fog_performance.gd` |
| `world/miner_navigator.gd` | Miner routes | `test_miner_ladders.gd` |
| `world/ladder_upkeep.gd` | Which ladders fall apart | `test_miner_ladders.gd` |

## Match: `scripts/game.gd`

| Responsibility | Lines | Who owns the state | Tests |
|---|---|---|---|
| Mining selection | 420 | Each peer, until the player confirms | `test_mining_selection.gd` |
| Troop selection and orders | 390 | Selection: each peer. Orders: host | `test_troop_selection.gd`, `test_troop_combat.gd` |
| Miner jobs | 290 | Host, then replicated on the miner | `test_mining_selection.gd` |
| Spawning | 190 | Host | `test_unit_spawning.gd` |
| Match flow | 170 | Host, through `GameState` | `test_match_lifecycle.gd`, `test_village_halls.gd` |
| Pause and reconnect | 170 | Host, through `GameState` | `test_reconnect_routing.gd`, `test_disconnect_handling.gd` |
| Finding enemies in range | 140 | Rebuilt by each peer from positions | `test_combat_spatial_index.gd` |
| Vision sources and hiding troops | 140 | Each peer; the host can ask for either team | `test_mining_selection.gd`, `test_ranger_arrows.gd` |
| Sending terrain changes | 120 | Host | `test_stabilization.gd`, reconnect harness |
| Camera, HUD and debug | 90 | Each peer | `test_camera_behavior.gd`, `test_debug_overlay.gd` |

`_ready()`, `_input()` and `_physics_process()` connect these together, in about 200 more
lines. The order in `_physics_process()` matters: Halls fall first, then spawning, then
fog.

## Where one change spreads too far

- **A new kind of terrain change.** Ladders needed a signal, a handler, a network call, an
  argument in three snapshot functions and a reset, split across both scripts. Player-built
  terrain (#36) would repeat all of it (#66).
- **Opening a tile.** `destroy_tile()` and `deplete_ore_tile()` each list everything that
  must hear about it: fog, miner routes, ladders and revealed ore. The two lists can drift
  apart.
- **Starting or ending a mining selection.** Five functions each clear about nine
  variables by hand (#67).

## Troops

`troops/troop_catalog.gd` lists every troop once: its shop item, scene and icon. The shop,
spawning, the command bar and test sessions read from it. To add a troop, write its shop
item in `shop/troops/` and its scene in `scenes/troops/`, then add one entry.
`test_troop_catalog.gd` fails if a scene isn't listed or an icon doesn't exist.

## Fog of war

`FogOfWar` is one object, `territory_manager.fog`, with no scene node of its own. It has
three kinds of state, and the owner differs for each:

| State | Owner | How the other peer gets it |
|---|---|---|
| Explored ground, per team | Host | `game._sync_revealed_fog`, and a full snapshot after a reconnect |
| What a team sees now | Each peer, from the troops it knows | Not sent |
| Mask, fade and overlay | Each peer | Not sent, and never read by gameplay |

To change a rule:

| Change | Where |
|---|---|
| How far a troop sees | `vision_radius_tiles` in its shop item, as the Scout does |
| How soft the edge of sight is | `troops/vision_component.gd` |
| What blocks sight | `_find_connected_air_for_circle()` |
| How walls are lit | `_stamp_fog_vision_image()` for the picture and `_get_fog_wall_strength()` for single points. A test checks that they agree |
| Darkness of explored ground, and fade speed | The constants at the top of `fog_of_war.gd` |
| Something new that gives vision (#29) | Give it a `VisionComponent`, which lets its team see. It won't explore yet: `game._process_troop_fog_reveal()` only looks at troops |
| When enemies fade from view | `game._troop_fog_alpha()` |

`TerritoryManager` tells fog about terrain with `reset()` for a new map, `forget_terrain()`
when tiles open or close, and `refresh_around()` to redraw near one tile.

The fog functions still on `TerritoryManager` only pass calls on, so older callers keep
working. New code should use `fog` directly.

Run its tests from `village-assault/`:

```sh
./addons/gdUnit4/runtest.sh --godot_binary "$GODOT_BIN" \
  --add res://tests/test_fog_of_war.gd --add res://tests/test_fog_performance.gd
```

To look at it, run the `fog_cavern` scenario with two players and `--screenshot`.

## Moving the next piece

1. Pick a part that few others write to, and list what it asks of the rest.
2. Record what it does today in focused tests, and run them before moving anything.
3. Move the code without renaming it, so `git diff --color-moved` shows what changed.
4. Leave the old functions passing calls on until their callers have moved.
5. Fix bugs you find in a separate commit.
