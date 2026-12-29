# Where gameplay rules live

`scripts/game.gd` and `scripts/world/territory_manager.gd` connect the game's parts. Most
rules live in a smaller file beside them. This page says which one, which peer owns the
state, and where the tests are. Paths are relative to `village-assault/scripts/`, and tests
to `village-assault/tests/`.

## Terrain

`TerritoryManager` holds the tiles: what is solid, ore, health, ladders, where a troop can
stand and walk, spawn points and the ground under the Halls. It owns these:

| File | What it does | Who owns the state | Tests |
|---|---|---|---|
| `world/map_generator.gd` | New maps: height, caves, overhangs, gold | Every peer makes the same map from the seed | `test_map_generator.gd` |
| `world/terrain_noise.gd` | The repeatable noise behind maps and tile pictures | None | `test_map_generator.gd` |
| `world/terrain_tiles.gd` | Which picture each tile gets | Each peer | `test_map_generator.gd` |
| `world/fog_of_war.gd` | What each team has explored and sees, and the fog picture | See below | `test_fog_of_war.gd`, `test_fog_performance.gd` |
| `world/miner_navigator.gd` | Miner routes | Worked out from terrain | `test_miner_ladders.gd` |
| `world/ladder_upkeep.gd` | Which ladders fall apart | Host | `test_miner_ladders.gd` |
| `world/mining_overlay.gd` | Drawing the marks for mining orders | Each peer | `test_mining_overlay.gd` |
| `world/dig_effects.gd` | Marks on half-dug tiles, chips, crumbling tiles, the sack at the Hall | Each peer, from `tile_hit` and `get_dig_marks()` | `test_miner_sprites.gd` |
| `world/terrain_sync.gd` | Sending terrain changes to the other player | None | `test_terrain_changes.gd` |

The rest is in `test_territory_manager.gd` and `test_miner_ladders.gd`.

## Match

`game.gd` runs the match: Halls, results and rematches, spawning, checking and sending
orders, pausing, reconnecting, and passing input on. It holds the network calls, because
Godot sends them between nodes with the same path. It owns these:

| File | What it does | Who owns the state | Tests |
|---|---|---|---|
| `ui/troop_selection.gd` | Choosing troops, by click, box or command bar | Each player | `test_troop_selection.gd`, `test_troop_crowd.gd` |
| `ui/mining_selection.gd` | Marking tiles to dig or ore to harvest | Each player, until they confirm | `test_mining_rules.gd`, `test_mining_selection.gd` |
| `troops/miner_jobs.gd` | Checking mining orders and sharing out the work | Host. Each Miner keeps its own job | `test_mining_rules.gd` |
| `troops/team_vision.gd` | What each team can see, and fading enemies | Each peer. The host can ask for either team | `test_ranger_arrows.gd`, `test_mining_selection.gd` |
| `combat/arrow_volley.gd` | Every arrow: flying, hitting, drawing | Host decides hits. Each peer draws them, starting at the bow | `test_ranger_arrows.gd`, `test_ranger_sprites.gd` |
| `combat/enemy_index.gd` | Finding enemies near a place | Each peer, from positions | `test_combat_spatial_index.gd` |
| `troops/troop_catalog.gd` | The list of troops | None | `test_troop_catalog.gd` |

The rest is in `test_match_lifecycle.gd`, `test_unit_spawning.gd`, `test_village_halls.gd`
and `test_disconnect_handling.gd`. The order in `game._physics_process()` matters: Halls
fall first, then spawning, then selections, then vision.

## Changing the terrain

Digging and using up ore both go through `TerritoryManager._open_tile()`, which tells fog,
Miner routes, ladders and ore. Anything new that remembers the terrain belongs there.

The host reports each change through `TerritoryManager.changed`, and `TerrainSync` sends
it. Clients apply it with `apply_changes()`, which also takes the full state from
`get_state()` after a reconnect. To add a kind of change, such as player-built terrain
(#36):

1. Emit `changed` with a new key where the host makes the change.
2. Handle that key in `apply_changes()`.
3. If it has to survive a reconnect, add it to `get_state()`.

`test_terrain_changes.gd` makes random changes and checks that both copies match. Add the new
kind there.

Hits that don't break a tile are changes too (`hits`), so that both players see them land.
`get_dig_marks()` remembers them for tiles that are still there. A returning player gets the
marks (`dig_marks`) but never the old hits, so nothing replays.

## Troops

`troops/troop_catalog.gd` lists every troop once: its shop item, scene and icon. The shop,
spawning, the command bar and test sessions read from it. To add a troop, write its shop
item in `shop/troops/` and its scene in `scenes/troops/`, then add one entry.
`test_troop_catalog.gd` fails if a scene isn't listed or an icon doesn't exist.

`TroopSprite` draws what every troop does. A troop with work of its own extends it and
returns that animation from `_get_task_animation()`, as `troops/miner_sprite.gd` does.

## Fog of war

`FogOfWar` is one object, `territory_manager.fog`, with no scene node of its own. It has
three kinds of state, and the owner differs for each:

| State | Owner | How the other peer gets it |
|---|---|---|
| Explored ground, per team | Host | `TerrainSync`, as it happens and in full after a reconnect |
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
| Something new that gives vision (#29) | Give it a `VisionComponent`, which lets its team see. It won't explore yet: `TeamVision.explore()` only looks at troops |
| When enemies fade from view | `TeamVision._to_alpha()`, and `FADE_SEC` for how fast |

`TerritoryManager` tells fog about terrain with `reset()` for a new map, `forget_terrain()`
when tiles open or close, and `refresh_around()` to redraw near one tile.

Run its tests with `./tools/run_all_tests.sh --only fog`. To look at it, run the
`fog_cavern` scenario with two players and `--screenshot`.

## Moving the next piece

1. Pick a part that few others write to, and list what it asks of the rest.
2. Record what it does today before moving anything: focused tests, and a throwaway one
   that does random things and saves the results to compare afterward.
3. Move the code without renaming it, so `git diff --color-moved` shows what changed.
4. Move the callers and tests over, so nothing is left that only passes calls on.
5. Fix bugs you find in a separate commit.
