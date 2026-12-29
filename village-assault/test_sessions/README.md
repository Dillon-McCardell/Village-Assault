# Custom Test Sessions

Custom test sessions launch a deterministic game directly from a JSON map and troop
description. They use the normal lobby, multiplayer spawner, terrain manager, and game
scene, so they are suitable for visual QA and multiplayer reproduction cases.

To launch two independent game windows at the main menu, run:

```sh
./tools/run_local_multiplayer.sh
```

Use the normal Host and Join flow to exercise the menus, lobby, and gameplay. Both
windows remain open until they are closed or the launcher is stopped with `Ctrl-C`.

From the repository root, launch one local player:

```sh
./tools/run_test_session.py village-assault/test_sessions/fog_cavern.json
```

Launch host and client windows against the same scenario:

```sh
./tools/run_test_session.py village-assault/test_sessions/fog_cavern.json --players 2
```

Use `--headless --exit-after-ready` for an automated setup smoke test. Event and process
logs are written to the artifact directory printed by the launcher.

Scenarios with an `automation` object can run an end-to-end multiplayer acceptance flow:

```sh
./tools/run_test_session.py \
  village-assault/test_sessions/grouped_mining_multiplayer.json \
  --players 2 --headless --run-automation
```

The grouped mining flow issues the role action from the configured peer, waits for both
peers to observe the partitioned jobs, releases the frozen workers, and verifies matching
terrain, task, order, status, and defense-anchor state after completion.

To see both Halls take damage, run the two-player assault scenario:

```sh
./tools/run_test_session.py village-assault/test_sessions/hall_assault.json --players 2 --run-automation
```

The client sends a Grunt to attack the left Hall, then the host sends a Brute
to attack the right Hall. Each orders Defend after the first hit. Both peers
must observe 999 HP on the left and 982 on the right. Visible runs save both
screens to the printed artifact directory. Add `--headless` to skip rendering.

To verify match results, reconnect restoration and a rematch on both peers, run:

```sh
./tools/run_test_session.py village-assault/test_sessions/match_lifecycle.json --players 2 --run-automation
```

## Scenario Schema

The `map` object requires positive `width` and `height` values and accepts a deterministic
`seed`. Set either `surface_y` for a flat map or `surface_heights` with one height per map
column. Omitting both retains the seeded procedural surface.

`map.carve` and `map.fill` accept three shape lists:

```json
{
  "tiles": [[4, 8], [5, 8]],
  "rects": [{"position": [8, 10], "size": [12, 4]}],
  "lines": [{"from": [4, 8], "to": [10, 14], "thickness": 2}]
}
```

Coordinates are tile coordinates. Fill shapes are applied after carve shapes, which makes
it possible to add supports or terrain islands inside a carved region.

Pass `--screenshot` (not combinable with `--headless`) to save per-peer viewport
screenshots into the artifacts directory when the scenario becomes ready and when
automation completes; the runner prints each saved path. For ad-hoc captures inside
GdUnit scene tests, use `scripts/testing/screenshot_probe.gd`
(`await ScreenshotProbe.capture_world_position(game, world_pos, path)`).

`map.explored` pre-explores underground fog for a team, using the same shape lists as
`map.carve` plus a required `team`. Use it when a scenario assumes a team has already
discovered a carved region, for example before ordering digs that chain to that air:

```json
"explored": [
  {"team": "right", "rects": [{"position": [26, 14], "size": [14, 6]}]}
]
```

`map.ore` lists tiles that hold gold, for example `"ore": [[21, 14]]`. They must be
solid ground.

Each troop entry supports `type`, `team`, `tile`, optional `unit_id`, optional `frozen`,
and optional `spawn_payload` overrides. `tile` is the troop's standing air tile. Supported
types are `troop_grunt`, `troop_ranger`, `troop_brute`, `troop_scout`, and `troop_miner`.

```json
{
  "type": "troop_scout",
  "team": "left",
  "tile": [12, 16],
  "unit_id": 101,
  "frozen": true,
  "spawn_payload": {"vision_radius_tiles": 6.0}
}
```

Camera settings may define a `default` preset and override it with `host` or `client`.
Each preset accepts a center `tile` and scalar `zoom`.

An optional `automation` object with `type: "grouped_mining"` takes a
`command_role` of `host` or `client`, `job: "dig"`, selected miner `unit_ids`, target
`tiles`, and an optional positive `timeout_sec`. Automated workers should be marked
`frozen` so both peers can observe their initial assignments before the harness releases
the host-authoritative simulation.

With `type: "miner_ladders"`, the first troop harvests `map.ore` and brings one load
home. The client then disconnects, the host adds `ladders_while_away` and removes the
second ladder it had, and the client reconnects. Both peers must have seen exactly
`expected_ladder_log` before the disconnect and `expected_ladders` after it.

With `type: "hall_assault"`, provide one combat troop for each side near its
target, an `expected_health` pair in left/right order and an optional positive
`timeout_sec`. Both troops start in Defend with physics enabled. Each peer also logs
the arrows it saw launch and land, and the runner requires identical logs. An optional
`expected_arrows` sets how many must land. `ranger_volley.json` uses this to check
Ranger arrows, and with `--screenshot` it also captures the first arrow in flight.

With `type: "troop_animation"`, provide opposing troops that have sprites. They advance,
or go to their tile in `move_to` (keyed by unit id), and the host first builds any
`ladders`. Each peer must show everything listed in `animations`: names from the troop's
sheet plus `_left` or `_right` for the way the picture faces, and `death`. On a ladder
the right team is `_left`. `grunt_duel.json` and `grunt_ladder.json` use this. With
`--screenshot` it captures the first moment of each.

It can also simulate what fighting alone won't cause. `heavy_blows` knocks troops down
(unit id to direction, 1 or -1), `buy` summons a Grunt (or `buy_item`) for each team
named, and `dig` removes ground tiles 2.5 s in. Both peers must draw the same number of
arrivals in the same places. With `reconnect` the client then drops out and returns, and
nobody may arrive again. `winner` ends the match, after which each peer must show
`finale_animations`. `grunt_reactions.json` uses all of these, and `brute_reactions.json`
does the same for the Brute, whose blows need no simulating.

`jobs` gives Miners work 2.5 s in, once their `move_to` is done: unit id to `{"dig": [...]}`
or `{"harvest": [...]}`. All gold on the map counts as found by then. A Miner with a full
load is listed as `loaded_walk_left` and so on, and `sack` is the one he leaves at the
Hall. With `client_auto_harvest`, the client asks for auto-harvest on its Miner with that
unit id, and `auto_harvest` is listed once a peer sees it on. `miner_reactions.json` uses this to show everything a Miner does, and `ranger_reactions.json` does the same for a Ranger.

With `type: "troop_crowd"`, every troop moves to the same `tile`. Once they settle, the
client disconnects and returns. Both peers must draw the same arrangement before and
after, with no two troops in the same spot. Use generated terrain here: a rejoining
client rebuilds the map from its seed, not from the scenario's own layout.

With `type: "army_benchmark"`, the host spawns `per_side` troops for each team (a
mix of Grunts, Brutes, Rangers and Scouts) on Advance. Each peer waits until it
sees every troop, then `warmup_sec`, then records real frame times for
`duration_sec`. The runner prints avg/p95/p99/max per peer and fails if
`max_p99_ms` or `max_avg_ms` is exceeded. `army_benchmark.json` is the #51 load:
100 per side on a 96×32 map. Run it rendered (without `--headless`) to measure
real FPS:

```sh
./tools/run_test_session.py village-assault/test_sessions/army_benchmark.json --players 2 --run-automation
```

With `type: "match_lifecycle"`, the harness plays two matches with opposite
winners. Match one damages the right Hall by `pre_disconnect_damage`, disconnects
the client, damages it by `disconnected_damage` while the client is away, verifies
both peers restore the same Hall health, then destroys it. Both peers agree to a
rematch, verify a fresh match (full Halls, starting money, no troops, no votes) and
match two ends with the left Hall destroyed. The runner checks each peer saw
Victory or Defeat from its own seat. Hall damage is applied directly so the test
stays independent of combat tuning. Gameplay automations (`grouped_mining`,
`hall_assault`) wait until the host has started the match.

## Reconnect stability session

`stability.json` is driven by `tools/run_stability_harness.py`. The harness runs
combat and worker jobs, freezes a checkpoint, rejects unrelated reconnects, and
compares authoritative and replicated state over repeated recovery cycles.

Custom test-mode processes accept a local JSON command array at
`<artifacts>/<run_id>_<role>.commands.json`. Commands have an increasing `id` and
an `action` of `snapshot`, `prepare`, `run`, `freeze`, `pause`, `resume`,
`disconnect`, `reconnect`, or `network_stats`. The Python harness writes these
files atomically. This control channel exists only when `--test-mode` is active.
