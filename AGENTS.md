# Working on Village Assault

## Project Orientation

- The repository root contains tooling and Git hooks. The Godot project root is
  `village-assault/`; `res://` paths and direct GdUnit commands resolve from there.
- Run repository launchers such as `tools/run_all_tests.sh`,
  `tools/run_test_session.py`, and `tools/run_local_multiplayer.sh` from the repository
  root.
- Before editing, inspect `git status`. This checkout is often used for iterative
  gameplay validation, so preserve unrelated worktree changes and build on relevant
  changes rather than reverting them.

## Godot CLI

- Preferred Godot binary:
  `/Applications/Godot.app/Contents/MacOS/Godot`
- Verified on 2026-07-16 with `--version`:
  `4.5.1.stable.official.f62fdbde1`
- Set the binary explicitly before using repository tools:

  ```sh
  export GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot
  ```

- Run a focused GdUnit suite from `village-assault/`:

  ```sh
  ./addons/gdUnit4/runtest.sh \
    --godot_binary "$GODOT_BIN" \
    --add res://tests/test_unit_spawning.gd
  ```

- `tools/run_all_tests.sh` runs suites side by side and is safe to use as it is. Don't
  start other Godot tests beside it, or two at once by hand: unit suites use fixed ENet
  ports and would give misleading failures. Use `--only NAME` for part of it. Give a new
  suite ports that no other suite uses.

## Release Builds

- `tools/build_release.py` exports from a filtered copy of the project. Player builds
  leave out tests, GdUnit and `scripts/testing/`, and use `test_harness_stub.gd` as the
  `TestHarness` autoload. Add any new `TestHarness` call to the stub; a test checks it.
- `BuildInfo` holds the version and `is_release()`. Gate developer-only features with
  it. The checkout's version stays `0.0.0-dev`, because the release tag sets the real one.
- `UpdateChecker` only ever opens its own fixed download page. Never open or run
  anything named by the response.
- Anything new we bundle needs its license in `credits_text.gd`.

## Runtime and Multiplayer

- The server is authoritative for terrain mutations, tactical orders, worker jobs,
  combat, and resource rewards. Clients should present replicated state rather than
  independently deciding gameplay transitions.
- Troop art is drawn in Aseprite and exported by `tools/build_troop_art.sh`; see
  `village-assault/assets/troops/README.md`. `TroopSprite` animates from replicated
  state (`attack_count`, `hit_count`, `hit_push`, `facing`, status, position) and never
  affects gameplay. Getting hit must not delay a troop's own attacks.
  Real positions cut diagonally through a block's corner on a step, so the sprite is
  drawn around it. `climb_sec` and `drop_sec` set how long a step takes. On a ladder
  the frame comes from height alone, and two troops fighting there are drawn 24 px
  apart although they really stand within attack range of each other. The
  hidden `Body` polygon still defines footprint, hitbox and click target. Deaths play
  in `TroopRemains`, because the troop itself is freed at once.
- `MinerSprite` adds digging, ladders, carrying and calling for attention. All of it comes
  from the replicated runtime snapshot (`strike`, `cargo_full`, `ladders_built`,
  `waits_to_build`) and `attack_count`, which each mining hit raises like an attack. On a
  job he moves straight up and then across (or across and then down), not diagonally, so
  it tracks those steps itself.
- A dig job that only gold keeps from finishing puts a Miner in `NEEDS_ATTENTION`: gold he
  was told to dig, or gold in the way of the rest. It must be gold his team has found, or
  the mark would give hidden gold away. With `auto_harvest` on, which
  is a setting of the Miner and not of the job, he harvests that gold instead.
- `DigEffects` draws loose pieces in front of the troops and above the fog, so it only
  makes and draws them where this player can see. Otherwise they show how deep a dark
  cave is.
- `RangerSprite` adds a shot for every angle, on the ground (`attack*`) and from a ladder
  (`ladder_shot*`). It picks one from the replicated `aim_degrees`, which the host sets with
  each shot. The table of angles in the script has to match the art; a test checks it. She
  is drawn one and a half blocks tall but counts as two, so her size, hits and tunnels are
  unchanged.
- An arrow really starts at `_muzzle()`, whatever the angle. `ArrowVolley` only draws it
  leaving the bow, and moves it onto its real path within `LEAVE_BOW_SEC`. Hits, sight and
  `arrow_launched` use the real path. Don't move the muzzle to fit the art: that changes
  which shots are blocked.
- `take_heavy_blow()` knocks a troop back two blocks and down for 1.5 s. The host runs it
  in `_process_knockdown()`, before anything else a troop does, and only `knock_phase`
  and the position are replicated. A kind of troop with work of its own drops it in
  `_on_knocked_down()`, and one with its own `_physics_process` must call
  `_process_knockdown()` first.
- A troop with a `blow_windup` (the Brute) strikes heavy blows instead of single hits.
  `attack_count` goes up when the windup starts, so both peers animate it, and
  `_land_heavy_blow()` picks victims when it lands: the nearest `max_blow_victims` in
  reach and in front, never through ground. The limit of 3 keeps him about as strong as
  before; with none, 60 Grunts couldn't beat him. He stands still until he has recovered.
  Nobody is knocked off a ladder, because he would fall past the troop blocking his way.
- Attack ranges are measured from a troop's middle, plus the target's `body_reach`, so a
  wide troop can be hit from beside it. Give a wide attacker a longer `attack_range`.
- For sprites, a wide troop's art is drawn with a ladder under its left half and flipped
  for the other. Next to a drop `_get_footing()` draws it back over solid ground, though
  it really stands half over the edge. Steps of two blocks (`climb_two`, `roll_two`) are
  told apart from one block by how far across he has moved.
- Purchases arrive behind their Hall at any pixel (`get_arrival_position()`) and stay
  there until they have a reason to move. `arrival_age` is sent only when a troop first
  appears on a peer, so `SummonSmoke` never replays old arrivals. Troops spawned any
  other way use `get_next_spawn_position_for_team()` and appear at once.
- The simulation stops when a match ends, so `TroopSprite` finishes falls and knockdowns
  by itself before anyone cheers or sulks.
- `TroopCrowd` (`Crowd` in `game.tscn`) decides where troops sharing a spot are drawn:
  about 6 px apart, or bunched behind the front one within `fight_width` when an enemy
  is near. Only pictures move (`crowd_offset`), so everyone in reach still attacks.
  Both peers derive it from positions and unit ids. Clicks, health bars and remains
  follow the picture; combat and arrows use the real position. Walkers really are
  spaced out, through `march_pace` on the host, so they take steps and ladders in
  turn. Crowd depth and health bars use z 30-59, below arrows. Tests that need exact
  attack timing set `first_swing_delay` to 0.
- `TroopCatalog` lists every troop once. Read ids, names, icons, shop items and scenes
  from it instead of writing another list of troops.
- For multiplayer-spawned troops, prefer scene-owned visual nodes over dynamically
  created runtime children. Both peers then instantiate the same node tree before
  replicated state begins updating.
- Replicated exported-property updates do not always behave like ordinary local setter
  calls. Client-visible presentation derived from replicated values should have a
  lightweight refresh path that reconciles visuals with current state.
- `GameState.local_state_updated` also fires for money and state refreshes. Gate camera
  anchoring and similar one-time setup on initial team assignment or an actual team
  change.
- `GameState.match_phase` is host-owned: PREPARING until every seated peer's game
  scene reports ready, then ACTIVE, then FINISHED once a Hall falls. Troop and
  worker simulation, Hall damage, income, purchases, spawns and order/job requests
  all require `GameState.is_match_active()`. A host-only test scene starts ACTIVE;
  a test that seats a fake peer must call `game._mark_peer_match_ready(peer_id)`.
- Hall deaths resolve at the start of the next game physics tick, so both Halls
  falling in one tick is a draw. Rematches reload the host scene first, which then
  tells clients to reload; never have clients report readiness to the old scene.
- The host admits one other player. The client makes a random token, and only that token
  gets a disconnected player's team and money back. A lobby seat is held for 60 seconds,
  and a match seat until the host leaves. A returning client gets the full world
  snapshot before the match resumes.
- The host checks who may unpause: never the other player, and never while someone is
  disconnected.
- Free test spawns require `TestHarness.is_active()` or `game.test_spawns_enabled`.
- Code that can run in offline tests must check
  `multiplayer.multiplayer_peer != null` before calling `multiplayer.is_server()`,
  `multiplayer.get_unique_id()`, or `multiplayer.get_peers()`.

## UI and Input

- `CanvasLayer/UI` in `res://scenes/game.tscn` is a full-screen `Control`. Gameplay mouse
  input belongs in `_input()` when it must run before controls consume the event.
- World clicks that coexist with UI need explicit pointer-over-blocking-UI checks. Do
  not rely on `_unhandled_input()` alone.
- All UI uses the generated pixel art theme (`assets/ui/ui_theme.tres`, set as
  `gui/theme/custom`). Don't add `StyleBoxFlat` overrides; use theme types, icons
  from `scripts/ui/ui_art.gd`, and `ui_frame.gd` to frame a column without
  reparenting it. Regenerate art with `scripts/tools/generate_ui_art.gd` (see
  `assets/ui/README.md`).
- Bottom-corner HUD controls should follow `shop_menu.gd` and derive placement from the
  configured viewport dimensions. Control-local viewport sizing can place controls
  off-screen.
- Camera-drag tests must send explicit mouse-button release events so drag state cannot
  leak into later assertions.
- The window uses `canvas_items` stretch with `expand` aspect. Input positions and
  `get_viewport().get_visible_rect()` are in base viewport units (the 1152-wide base),
  so convert with the canvas transform as `game._screen_to_world_position()` does.
  Never use OS window pixels for game coordinates.
- Camera zoom follows Godot 4 (above 1 magnifies). `camera_controller.gd` clamps the
  view center to the map plus `bounds_margin`, never the view edges, so every tile can
  be centered at any zoom. Wheel zoom keeps the world point under the cursor. Pans
  divide screen deltas by zoom so they track the pointer 1:1.
- `UserSettings` owns full screen (F11 or Settings). `can_change_window_mode()`
  blocks window changes in headless, harness and GdUnit runs.

## Movement and Footprints

- Grounded movement is tile-based. `TerritoryManager` owns standability, footprint,
  climb/drop, pathfinding, and tile/world conversion rules; troop scripts should call
  its narrow APIs rather than duplicate terrain logic.
- A stand tile is the bottom air tile occupied by a troop, not its support block.
  Convert it with `troop_stand_tile_to_world_position()` and pass the troop width so
  wide units remain centered correctly.
- `TestUnit.set_body_polygon()` derives occupancy width and height by rounding the body
  polygon's bounds up to whole terrain tiles. Changing a troop polygon is therefore a
  gameplay/pathfinding change, not just a visual change.
- Keep every troop's scene-owned `Body` polygon synchronized with the runtime fallback
  polygon in its script. Test both dimensions whenever either definition changes.
- Miners intentionally occupy exactly one 16 x 16 tile. Miner jobs, Move and Retreat
  use the one-tile `is_standable_tile()` and `find_miner_path()` contract, while
  other troops use footprint-aware troop pathing. If miners become taller than one
  tile, migrate job navigation to footprint-aware APIs in the same change or Dig and
  Move will disagree about tunnel clearance.
- Tactical Move should compute one path with
  `find_troop_path_to_nearest_reachable()` and retain it while the order is active.
  Avoid reachability searches during command validation or every physics frame. Use an
  indexed queue for breadth-first search rather than `Array.pop_front()`.
- Ladders are terrain state (`place_ladder()`, `has_ladder()`), separate from the tile
  they sit in, which is still air for fog, vision and arrows. A troop can stand in a
  ladder or on top of it. Miners' ladders run flush from floor to ledge, so a miner
  never hops onto or off one. Only miners build them, one per second, on reaching the step
  that needs one (`get_ladder_needed_for_step()`). Other troops only climb.
- `MinerNavigator` plans miner routes: fewest new ladders, then fewest steps. It keeps
  its own flat copy of the map and answers "no route" from connected air without
  searching. Code or tests that edit TileMap cells directly must call
  `territory._invalidate_miner_navigation()`.
- `LadderUpkeep` drops ladders that lead nowhere once they have been empty for two
  seconds. A ladder stays if it joins two levels of ground, bridges a gap, reaches
  known ore, has a troop on it, or stands on the ground with terrain beside any part
  above its lowest tile. It only rechecks ladders near changed tiles, so
  report any new kind of terrain change with `note_change()`.
- Clear committed and transient path state whenever an order or miner job changes.
  Rebuild only when a new order begins or a terrain mutation invalidates the next path
  tile.
- Paths across climbs and drops must contain each intermediate stand tile. Advance path
  progress after reaching that tile's exact world position; deriving progress only from
  the current grid tile can cause freezing and visual vibration near transitions.
- Target acquisition goes through `game.enemies.find_in_range()`, a per-frame spatial
  index of enemies bucketed by x. Troops keep it current through
  `NOTIFICATION_LOCAL_TRANSFORM_CHANGED`, so mid-frame moves and teleports in
  tests stay exact. Avoid per-troop scans over every enemy: they are O(n²) and
  dominated frame time at 200 troops.
- Rangers shoot through `ArrowVolley` (`Arrows` in `game.tscn`), one node that owns,
  simulates and draws every arrow. The host resolves hits and sends only launch
  parameters and landings; clients replay the arc with `Ballistics`. Don't add a node
  or synchronizer per arrow. Range, arrow speed and gravity are set in
  `troop_ranger.tscn`; level reach is speed² / gravity and must exceed the range.
- `troop_ranger.gd` repeats its sight and arc searches only every
  `target_scan_interval`. Use `_get_enemy_target()` in tests for an immediate answer.
- Rangers only shoot troops their player can see. The host asks
  `game.team_vision.can_see()`, which works for both teams, unlike
  `get_current_fog_visibility_at_world_position()`, whose sources the host only
  refreshes for its own team. Vision is cached per physics frame; tests that move
  troops within one frame must call `game._invalidate_combat_cache()`.
- Retreat ignores enemy acquisition and routes to
  `TerritoryManager.get_base_troop_stand_tile()` for the troop's actual footprint. Do
  not use the camera-oriented base anchor directly as a movement destination.

## Terrain, Fog, and Worker Jobs

- `docs/architecture.md` says which file holds each rule, who owns its state, and how to
  add a kind of terrain change. Read it before adding to `game.gd` or
  `territory_manager.gd`: those two connect the parts, and rules go in the parts.
- Every terrain change goes out through `TerritoryManager.changed` and comes in through
  `apply_changes()`. Don't add a network call per kind of change.
- `MapGenerator` must depend only on the map's size and seed, because each peer builds the
  map itself. If `test_known_seeds_still_make_the_same_maps` fails, players on different
  versions would get different maps.
- The host owns what each team has explored. Each peer works out current vision and draws
  its own fog mask (`FogOfWar`).
- Nothing may tell a player what is in ground they haven't explored. Any answer to an
  order (marks, red tiles, refusals, who gets which tile, the debug log) must treat
  hidden soil, gold and caves alike. Ask `is_dig_selectable_tile()`,
  `is_ore_revealed_to_team()` and `fog.is_hidden_from_team()`, not the terrain itself.
  `test_hidden_ground.gd` compares every answer; add new kinds of orders to `_probe()`.
- Gold counts as found once its team has explored it or dug next to it.
- Keep excavation state separate from harvesting state: terrain health, underground
  air, ore health, ore reveal state, and overlays have distinct lifecycles.
- Add TileMap gameplay layers with explicit TileMap and layer z-index/modulate settings.
  Defaults can place terrain over troops or selection overlays.
- Fog transition work runs at a bounded interval and updates the existing mask texture
  in place. Avoid rebuilding the complete fog image/texture every rendered frame;
  troop movement can otherwise cause severe frame-rate drops.
- Exploration stamps, revealed-fog deltas, digs and ore depletion rewrite only the
  mask pixels they changed (`_refresh_fog_mask_region`). The texture uploads once
  per frame. Full `_rebuild_fog_mask()` calls are for terrain rebuilds, team
  changes, snapshots and toggling fog only. `fog_mask_full_rebuild_count` lets
  tests assert that, and `test_fog_performance.gd` checks the in-place mask
  matches a full rebuild pixel for pixel.
- Fog circles cache the underground air they reach, and exploration skips stamps
  it already applied. Call `fog.forget_terrain()` from any new path
  that changes terrain connectivity.
- Model long-running worker behavior with separate assigned-job and runtime-state
  payloads. Runtime branches such as Dig becoming Harvest must be explicit
  authority-side state transitions.
- Gameplay choices that may be evaluated on multiple peers need deterministic
  tie-breakers. Prefer shortest path, then stable tile-coordinate ordering.

## Debug Overlay and Settings

- `UserSettings` (autoload) persists player preferences in `user://settings.cfg`.
  Tests must call `UserSettings.set_debug_overlay_enabled(value, false)` so they
  never write the player's file, and restore the previous value afterward.
- The debug overlay (off by default) shows FPS, connection status, team and troop
  count, plus the console. The normal HUD shows only money. `DebugConsole` keeps
  a capped buffer and only touches its `TextEdit` while the overlay is on.

## Testing and Visual QA

- Git hooks are enabled through `core.hooksPath=.githooks`. A failed commit can come
  from either the pre-commit test run or the commit-message hook.
- Final verification from the repository root is:

  ```sh
  GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot \
    ./tools/run_all_tests.sh
  ```

  This runs the complete GdUnit suite, game and lobby reconnect harnesses, and the
  two-peer scenarios side by side in about 45 seconds. `army_benchmark` runs last and
  alone: 100 troops per side in battle, failing if either peer's p99 frame time exceeds
  its budget.
- Use `./tools/run_test_session.py <scenario.json>` for deterministic map-dependent
  visual or multiplayer QA. Pass `--players 2` for host/client windows or
  `--headless --exit-after-ready` for setup smoke tests. Scenario documentation lives
  in `village-assault/test_sessions/README.md`.
- Use `./tools/run_local_multiplayer.sh` when manual validation should start two
  independent windows at the main menu and exercise the complete Host/Join flow.
- Scene tests for mouse behavior must call the same path as the live game. If runtime
  handling is in `_input()`, driving `_unhandled_input()` in a test can hide routing
  bugs.
- New terrain or movement rules need a direct `TerritoryManager` test plus a scene or
  runtime test. The direct test locks down grid semantics; the scene test verifies body
  footprints, spawning, input, and multiplayer-facing initialization together.
- For clearance regressions, build an enclosed tunnel with explicit air, support, and
  ceiling tiles. Assert both the computed occupancy size and the final tactical order
  position.
- The in-game debug console is useful for temporary instrumentation. Log order
  acceptance, blocked-by-UI events, screen/world/tile conversions, path goals, and
  selection changes while reproducing input or movement failures.
- Rendering issues (fog, tile layers, overlays) should be verified from actual
  pixels, not inferred from state. Pass `--screenshot` to
  `tools/run_test_session.py` to capture each peer at ready/complete, or call
  `scripts/testing/screenshot_probe.gd` (`ScreenshotProbe.capture_world_position`)
  from a GdUnit scene test run without `--headless`, then inspect the saved PNG.

## Godot File Hygiene

- Opening the editor can rewrite `project.godot`. Keep such changes only when they are
  required by the feature; discard incidental editor churn after reviewing the diff.
- Godot `.uid` files preserve script/resource identity. Commit newly generated UID
  files that correspond to tracked resources, even when the editor produced them
  separately from the gameplay change.
