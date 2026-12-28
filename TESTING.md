# Testing

Village Assault has two layers of automated testing:

- Unit and scene tests with [GdUnit4](https://github.com/MikeSchulze/gdUnit4)
- Two real game processes that play, disconnect and reconnect, then compare what they saw

## Canonical Test Command

Use this repo-root command as the default verification entry point for full
coverage:

```bash
./tools/run_all_tests.sh
```

It takes about 45 seconds and runs:

- every GdUnit4 suite under `village-assault/tests/`, in five processes
- both reconnect checks: in a game and in the lobby
- two-player scenarios: grouped mining, Village Hall assault, Ranger arrows, Grunt
  fights on blocks and ladders, Grunt and Brute reactions (arriving, falling, knockdowns,
  the result), a crowd in one spot, Miner ladders, match lifecycle and a 200-troop battle
- the admission and repeated reconnect stability check (two cycles)

These run side by side, up to one job for every two CPU cores. The 200-troop battle
measures frame times, so it runs last by itself. Every job finishes even if another
fails, and the end of the output shows what failed and where its log is.

| Option | Use |
|---|---|
| `--only fog` | Only suites and scenarios with "fog" in their name |
| `--jobs 1` | One at a time, to check whether a failure comes from running together |
| `--no-headless` | Show the windows of the multiplayer checks |

A new `test_*.gd` file or a change to a suite needs nothing extra. Add a new scenario to
`SCENARIOS` in `tools/run_all_tests.py`. Unit tests run without a window, except the
suites in `WINDOW_SUITES`.

Use this for the final check of any change. Don't start other Godot tests beside it: the
unit suites use fixed network ports, so only the runner knows what can overlap. For the
same reason, give each new suite its own ports.

## Release Builds

`.github/workflows/release.yml` tests the installers on every version tag, and on
pull requests that change the release tools. To run the same checks by hand:

- Mac: `tools/release/test_mac_app.sh dist/VillageAssault-0.1.0.dmg 0.1.0`
- Windows, in PowerShell: `tools/release/test_windows_installer.ps1` with
  `-Installer` and `-Version`. It refuses to run if the game is already installed.
- Two players on a built game: build with `--with-test-harness`, then pass its
  executable to `tools/run_test_session.py --app`.

## Git Hook Enforcement

This repo's `pre-commit` hook runs the same command before a commit is allowed
to succeed:

```bash
./tools/run_all_tests.sh
```

The repository already points `core.hooksPath` at `.githooks`, so commits made
from this checkout automatically enforce the full test pass before the commit is
created.

## GdUnit4 Tests

The suites live in `village-assault/tests/`. The first comment in each file says what it
covers.

### From the CLI

The preferred full-suite entry point is:

```bash
./tools/run_all_tests.sh --godot-bin /path/to/godot
```

To run only the GdUnit layer:

```bash
export GODOT_BIN=/path/to/godot
cd village-assault
./addons/gdUnit4/runtest.sh --add res://tests/
```

To run a single test file:

```bash
./addons/gdUnit4/runtest.sh --add res://tests/test_disconnect_handling.gd
```

Or pass the binary path inline:

```bash
./addons/gdUnit4/runtest.sh --godot_binary /path/to/godot --add res://tests/
```

### From the Godot Editor

1. Open the project in Godot 4.
2. Enable the GdUnit4 plugin under **Project → Project Settings → Plugins**.
3. Open the GdUnit4 panel (bottom dock) and run tests from there.

### Test Suites

| Area | Suites (`test_*.gd`) |
|---|---|
| Maps, terrain, ore and paths | `map_generator`, `territory_manager`, `terrain_changes`, `miner_ladders` |
| Fog of war | `fog_of_war`, `fog_performance` |
| Mining orders | `mining_rules`, `mining_selection`, `mining_overlay` |
| Troops: list, spawning, arrival, selection | `troop_catalog`, `unit_spawning`, `troop_arrival`, `troop_selection` |
| Combat | `troop_combat`, `combat_spatial_index`, `ranger_arrows`, `heavy_blow`, `knockdown` |
| Troop art | `troop_sprites`, `ladder_sprites`, `brute_sprites`, `troop_crowd` |
| Halls, match flow and money | `village_halls`, `match_lifecycle`, `passive_income` |
| Joining, leaving and reconnecting | `disconnect_handling`, `reconnect_routing`, `lobby_leave`, `stabilization` |
| Screens and camera | `game_ui`, `shop_layout`, `debug_overlay`, `camera_behavior`, `camera_bounds` |
| Tools and releases | `test_session_configurator`, `release_build` |

[docs/architecture.md](docs/architecture.md) says which script holds each rule.

Tests that click or dig at chosen tiles need a fixed map seed. On a random map the tile
may turn out to be ore or a cave.

### Shared Test Helpers

`scripts/testing/terrain_test_harness.gd` sets up a `TerritoryManager` without the rest of
the game, and has checks for the ore rules. Use it for terrain, ore and fog tests.

## Reconnection Acceptance Harness

The repo also includes a local-only multi-process acceptance harness for the
client mid-game reconnect flow. It launches two fresh Godot processes, drives
the normal boot -> lobby -> game path, forces a client disconnect, waits for
reconnect, and verifies the client returns to the same game state.

Run it directly from the repo root when you only need the reconnect acceptance layer:

```bash
python3 tools/run_reconnect_harness.py --godot-bin /path/to/godot
```

Optional flags:

- `--artifacts-dir /tmp/village-assault-harness` to keep event and child log files
- `--timeout-sec 30` to increase per-step timeout
- `--headless` to run child Godot processes without windows

### What It Verifies

- The host and client follow the normal boot -> lobby -> game flow
- A client can disconnect mid-game and reconnect through the real ENet path
- The reconnected client remains in the `game` scene
- Team and money are restored instead of being reassigned
- A troop visible before disconnect is still visible after reconnect

### Artifacts

Each harness run writes artifacts for both child processes, including:

- JSONL event streams
- Child stdout logs
- Child stderr logs

The runner prints the artifact directory on success or failure so the run can
be inspected afterward.

## Stabilization and performance checks

`tools/run_all_tests.sh` also verifies player admission and two repeated
reconnect cycles while combat and worker jobs run. It compares troop health,
orders, jobs, cargo, money, destroyed terrain, depleted/revealed ore, and team fog.
It checks that unrelated clients cannot take a reserved slot and that a remote
player cannot resume another player's pause or bypass disconnect suspension.
Acceptance runners reject unexpected engine, shader, and script errors in child logs.
The occupied-port unit test intentionally produces an ENet bind error while
verifying that the menu remains usable.

For a longer deterministic soak (run Godot tools sequentially):

```sh
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot \
  python3 tools/run_stability_harness.py --cycles 12 --seed 7
```

The harness writes event logs and `network_samples.json` containing actual ENet
sent/received byte counts for each active workload window. These include protocol
traffic and are not packet-loss or internet-latency measurements.

Run the CPU benchmark separately from the correctness gate:

```sh
cd village-assault
./addons/gdUnit4/runtest.sh \
  --godot_binary /Applications/Godot.app/Contents/MacOS/Godot \
  --add res://scripts/testing/runtime_benchmark.gd
```

It reports simulation CPU p50/p95, miner path-search counts, and friendly-army
combat lookup cost. It is synchronous, uses fixed seeds, and does not measure
rendered FPS. Timings depend on the computer, so no test checks them. For real frame
times, run the `army_benchmark` scenario with rendering.

The Python log checks have their own tests:

```sh
python3 -m unittest discover -s tools -p 'test_*.py'
```
