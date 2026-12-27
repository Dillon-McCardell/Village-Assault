# Village Assault

Village Assault is a two-player, side-view strategy game built with Godot 4 and
GDScript. Each player develops one side of a procedurally generated battlefield,
commands troop formations, excavates underground routes, harvests gold, and pushes
toward the opposing village.

![Troop shop and command toolbar](./docs/images/troop-shop-and-commands.jpeg)

## Gameplay Highlights

- Host-authoritative two-player multiplayer over ENet.
- Seeded, block-based terrain with configurable map dimensions.
- Five troop types: Grunt, Ranger, Brute, Scout, and Miner.
- Click and drag troop selection with type filters and per-unit rosters.
- Move, Advance, Defend, and Retreat tactical orders.
- Footprint-aware movement across tunnels, climbs, and drops.
- Miner jobs for excavating terrain and harvesting discovered gold.
- Team-specific fog of war driven by troop vision and underground connectivity.
- Shop categories for troops, defenses, and turrets.
- Damageable Village Halls with shared health indicators for both teams.
- Combat using each troop's health, damage, defense, attack interval, and range.
- Mid-game disconnect handling with automatic reconnection and state restoration.

## Play

Download the Windows installer or Mac disk image from
[Releases](https://github.com/Dillon-McCardell/Village-Assault/releases/latest). The
release page explains the warning shown on first launch.

The rest of this page is for working on the game.

## Requirements

- [Godot 4.5 or newer](https://godotengine.org/download)
- Standard Godot build; .NET is not required.
- Python 3 for the multiplayer test harnesses.

## Run the Game

### Godot Editor

1. Import `./village-assault/project.godot` in Godot.
2. Run the project. The startup scene is
   `res://scenes/boot_menu.tscn`.

### Command Line

From the repository root:

```sh
godot --path ./village-assault
```

Set `GODOT_BIN` when Godot is not available on `PATH`:

```sh
GODOT_BIN=/path/to/Godot ./tools/run_local_multiplayer.sh
```

The local multiplayer launcher opens two independent windows at the main menu. Use the
normal Host and Join controls to exercise the complete flow manually.

## Start a Match

![Village Assault Host and Join menu](./docs/images/main-menu.jpeg)

1. Player one selects **Host**, chooses the map size, and starts hosting.
2. Player two selects **Join** and enters the host address. Local sessions default to
   `127.0.0.1`.
3. Both players enter the lobby. The host selects **Start Game** when both sides are
   connected.
4. Purchase troops from the in-game shop. New troops begin in Defend mode until they
   receive another order.

## Controls

| Input | Action |
|---|---|
| Left click a troop | Select the nearest friendly troop |
| Left drag | Box-select friendly troops |
| Shift + left click/drag | Add or remove troops from the current selection |
| Right click | Move active troops when Move is the selected tactical order |
| Right drag | Pan the camera |
| WASD or arrow keys | Pan the camera |
| Mouse wheel, Q/E, + or - | Zoom the camera |
| Command toolbar | Select Move, Advance, Defend, or Retreat |
| Type filter / disclosure | Activate a troop type or open its per-unit roster |
| Role menu | Assign troop-specific jobs such as Dig or Harvest |
| Escape | Pause or resume the match |
| F9 | Simulate a disconnect or reconnect in development builds |

### Tactical Orders

- **Move** sends the active selection toward a right-clicked tile. Click open space or
  the floor beneath it. Tunnels must be explored first. A green check means the host
  accepted the order. Troops stop at the nearest reachable stand tile if they cannot
  reach the exact point. A red X means the previous order stays in effect. The debug
  console records the reason for a rejected order.
- **Advance** pushes troops toward the enemy side and allows them to engage targets.
- **Defend** holds the current position while retaining combat behavior.
- **Retreat** disengages troops and routes them toward a valid stand tile at their base.

### Assault a Village Hall

Each team starts with a 1,000 HP Hall on its flat starting pad. The upper-right
panel shows both teams' Hall health. The three surface blocks beneath each Hall
are protected and show a red X in a Dig selection. Troops can cross the building,
return home and deposit gold there.

Send combat troops forward with **Advance**. They fight enemy troops in range
first, then attack the opposing Hall from supported ground with a clear shot.
Miners do not attack buildings. A destroyed Hall becomes rubble. Matches currently
continue after destruction while victory and rematches await issue #34.

### Mining and Fog of War

![Selected miner exploring a cavern](./docs/images/miner-command-cavern.jpeg)

Select one or more miners, open **Role**, and choose **Dig** or **Harvest**. Click or drag
over target tiles, then confirm the job. Dig targets must connect to exposed underground
air. Harvest targets must be discovered ore. Miners can partition grouped work, reveal
terrain around themselves, return harvested gold to their base, and resume their queued
job when appropriate.

Fog is tracked separately for each team. Current troop vision reveals nearby connected
space, while previously explored terrain remains partially visible after troops leave.

## Combat and Economy

Players earn passive income and additional money from mined gold. Shop purchases use the
item's configured cost and spawn troops on the authoritative host. Opposing troops stop
when in range, exchange attacks using their configured stats, and resume their tactical
behavior after combat ends.

The development-only **Spawn Test Unit** button creates a free local grunt without
deducting money. It is intended for debugging combat and replication, not normal play.

## Disconnect and Pause Behavior

- If the client disconnects during a match, the host pauses and waits for reconnection.
  The client can rejoin from the main menu and recover its team, money, scene, terrain,
  and troop visibility.
- If the host disconnects, the client displays a notification and retries the last host
  address every five seconds.
- **Escape** pauses the match for both players. The pausing player receives the pause
  controls; the remote player sees a read-only paused state.

## Project Layout

```text
village-assault/
  scenes/
    boot_menu.tscn       Host/Join menu
    lobby.tscn           Pre-game lobby
    game.tscn            Main game scene
    troops/              Troop scenes and scene-owned visuals
    ui/                   Reusable game UI scenes
  scripts/
    game_state.gd         Teams, money, spawn queue, and reconnect state
    game.gd               Selection, commands, spawning, and game orchestration
    network/              ENet hosting, joining, and reconnection
    structures/           Structure health, ownership and Village Hall visuals
    troops/               Combat, tactical movement, and miner behavior
    ui/                   Shop, command, mining, pause, and disconnect UI
    world/                Terrain, ore, fog, and pathfinding
    testing/              Deterministic multiplayer test-session support
  test_sessions/          Reusable JSON gameplay scenarios
  tests/                  GdUnit4 unit, scene, and integration coverage
tools/
  run_all_tests.sh        Complete automated verification
  run_local_multiplayer.sh
                          Two main-menu windows for manual testing
  run_reconnect_harness.py
                          Host/client reconnect acceptance harness
  run_test_session.py     Deterministic visual and multiplayer scenarios
```

Four autoloads are registered in `project.godot`:

| Autoload | Purpose |
|---|---|
| `NetworkManager` | ENet peer creation, host/join, disconnect, and reconnection |
| `GameState` | Authoritative teams, money, world settings, spawn queue, and reconnect state |
| `DebugConsole` | In-game development logging below the gameplay viewport |
| `TestHarness` | Deterministic scene and multiplayer orchestration for automated sessions |

## Testing

Run the canonical verification command from the repository root:

```sh
GODOT_BIN=/path/to/Godot ./tools/run_all_tests.sh
```

It runs the complete GdUnit4 suite, game and lobby reconnect harnesses, two-peer
mining and Hall assault scenarios, and repeated reconnect checks sequentially. Focused test commands and harness
details are documented in [TESTING.md](./TESTING.md), while deterministic scenario
authoring is documented in
[village-assault/test_sessions/README.md](./village-assault/test_sessions/README.md).

## Releases

`./tools/build_release.py --version 0.1.0` builds both installers into `dist/` on a
Mac. It needs Godot's export templates and `brew install makensis`.

To release, push a version tag such as `v0.1.0` or `v0.1.0-alpha`. GitHub Actions builds the
installers, installs and plays them on Windows and Mac machines, and drafts a
release. Check the draft, then publish it. Players then see a Download button in the
main menu.

## Current Limitations

- Matches currently support exactly two players.
- Troops use multiplayer scene replication for spawn, despawn, and reconnect visibility;
  unavailable defense and turret purchases are disabled without charging money.
- Joining needs the host's IP address. Finding games by name is planned in #57.
- The F9 network toggle works only when running from source.
