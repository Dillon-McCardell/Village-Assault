# Implementation audit and stabilization plan

Reviewed checkout: `ff69035`. Audit date: 2026-12-18.
Engine: Godot 4.5.1 stable, macOS Apple Silicon.

This is an initial runtime and code review, not an exhaustive certification.
No gameplay fixes were made. Temporary diagnostic suites were removed after use.

## Executed verification

| Check | Result |
|---|---|
| Canonical `tools/run_all_tests.sh` | Failed in GdUnit: 164 cases, two assertion failures in one case; zero reported errors or orphans |
| Focused `test_troop_selection.gd` repeat | Same Move case failed again |
| Game reconnect, two actual ENet processes | Passed |
| Lobby reconnect, two actual ENet processes | Passed |
| Grouped mining automation, host/client | Passed on both peers |
| Fog cavern, two visible processes, exit after ready | Both reached ready; startup smoke test only |
| Isolated unreachable-ore runtime probe | Confirmed ore damage despite an empty path |
| Seeded Move diagnostic, seeds 1–15 | Rejected on seeds 1 and 7; other seeds accepted |

The canonical runner stops on a GdUnit failure, so the multiplayer checks were run
separately and sequentially. The latest commit message's historical claim of 168
passing tests does not describe this run: the current runner discovered 164 cases.
No test deletion is inferred from that discrepancy.

Logs are available locally at `/tmp/village-assault-audit-tests.log`,
`/tmp/village-assault-audit-selection.log`, `/tmp/village-assault-audit-probe.log`,
`/tmp/village-assault-audit-seeds.log`, `/tmp/village-assault-audit-reconnect.log`,
`/tmp/village-assault-audit-lobby.log`, `/tmp/village-assault-audit-mining.log`, and
`/tmp/village-assault-audit-visible.log`. These are temporary artifacts.
GdUnit reports 258–262 are under `village-assault/reports/`.

## Findings

### 1. High: unreachable ore can be harvested remotely

**Runtime confirmed.** In `scripts/troops/troop_miner.gd:216`, harvesting finds a
path to an ore attack position. `_follow_or_prepare_path()` returns false both
when navigation is finished and when the path is empty. The caller treats both
outcomes as permission to damage the ore.

The diagnostic enclosed an ore tile, left one valid adjacent stand tile, and put
the miner at base. `find_miner_path()` returned an empty array. Calling the live
harvest branch reduced ore health from 100 to 99 while the miner stayed at
stand tile `(5, 7)` and the ore was at `(5, 16)`.

**Repair:** distinguish blocked, moving, and arrived navigation results. Require
the miner's actual position to match a valid attack stand position before damage.
Use an explicit blocked state/retry policy, invalidated by relevant terrain changes.

**Regression coverage:** enclosed ore on an unreachable island; reachable ore;
path removed during travel; route reopened; verify health, cargo, money, and
host/client state. Exercise the full physics path as well as navigation semantics.

### 2. High: defense and turret purchases consume money without providing an object

**Confirmed in source and existing executed coverage.**
`scripts/ui/shop_menu.gd:223` deducts money for all categories, but only Troops
enqueue a spawn. There is no connected consumer of `item_purchased` elsewhere in
the scripts. The existing test
`test_non_troop_purchase_deducts_money_without_enqueuing_spawn` explicitly expects
this behavior and passed.

**Repair within stabilization scope:** disable unavailable purchases or reject
them before charging. Completing buildings/turrets would be feature work and can
remain deferred. Replace the test with a no-charge expectation for unavailable
items. Also inspect queued troop failures: spawn requests can be discarded after
payment without a refund (`scripts/game.gd:285`).

### 3. Medium: Move coverage is seed-dependent and the baseline gate is failing

**Runtime confirmed test failure; live gameplay impact not yet isolated.**
`test_right_click_move_routes_target_to_active_selection` expected Move and its
target but observed Defend and `(-1, -1)`. Both the complete suite and focused
repeat failed. A diagnostic with explicit map seeds reproduced rejection on seeds
1 and 7 out of 1–15, with no hovered UI control.

The fixture uses a new random host seed and manually repositions troops from the
surface height after normal spawn setup. That placement can disagree with
footprint-aware standability on generated terrain. Treating this immediately as
an input-routing defect would be premature.

**Repair:** make the input test use a deterministic, valid footprint fixture;
preserve seeds 1 and 7 as terrain/spawn regression scenarios. Log the exact
validation reason, and compare normal spawning against forced fixture placement.
Fix production placement or validation only if the normal path reproduces it.

### 4. High: player admission and reconnect identity are insufficiently constrained

**Source-confirmed behavior; adversarial multi-process reproduction pending.**
`NetworkManager.DEFAULT_MAX_CLIENTS` is 32, while the game is documented and
presented as two-player. `GameState._assign_team_to_peer()` keeps assigning teams
without a two-player capacity check. Lobby readiness accepts any count of at
least two.

`GameState.try_restore_peer()` assigns the first inactive record to the next
connection, without a reconnect credential or identity check. A different joining
player can receive the disconnected player's team and money, and trigger resume.
The happy-path reconnect harness cannot distinguish these identities.

**Repair:** enforce one remote player slot and explicit session admission;
associate reserved state with a reconnect token. Reject unrelated joins while a
slot is reserved. Define intentional leave, reservation expiry, and new-session
cleanup. Test a third connection and a replacement client arriving before the
original client returns.

### 5. Medium: pause ownership is enforced by UI rather than the server

**Source-confirmed missing validation; remote reproduction pending.**
`scripts/game.gd:1278` accepts an unpause RPC from any peer without verifying
which player paused or whether a disconnect pause is active. Pause requests
likewise have no explicit state-transition restrictions. Hidden buttons do not
enforce the server's rules.

**Repair:** represent manual pause and disconnect suspension explicitly, retain
the pausing player, and validate pause/resume requests against that state. Ensure
a manual resume cannot bypass a disconnect suspension. Add two-peer checks.

### 6. Medium: miner navigation repeats expensive work every physics tick

**Source-confirmed repeated computation; frame-time impact not measured yet.**
Dig calls `_choose_reachable_dig_target()` each tick and searches separately for
each target. Harvest and cargo return also find a fresh path each tick before
passing it to a helper that retains a path. Group partitioning does a search for
each miner/target pair. `find_miner_path()` uses `Array.pop_front()` for BFS.

This can scale poorly with map size, job area, and worker count. Do not attach an
FPS improvement claim without profiling it.

**Repair:** retain target/path until job changes, target completion, or relevant
terrain invalidation; use indexed BFS queues; use one distance field where many
targets share a start. Retry unreachable jobs at a bounded interval. First record
path-search counts and physics-frame p50/p95 under representative loads.

### 7. Medium: fog shader emits compiler errors in headless acceptance runs

**Runtime confirmed, backend-specific so far.** Both reconnect and grouped mining
logs contain `!actions.custom_samplers.has(...)` at shader compiler line 1291,
originating from `fog_of_war_overlay.gd:103`. The two visible fog-cavern startup
logs did not contain this error. Visual fog breakage is therefore not established.

**Repair:** isolate the shader's nested sampler/TEXTURE parameter use on the
headless backend; verify a compatible implementation on headless and Metal.
Have acceptance tooling flag unexpected script/render errors even when its
scenario assertions pass, with narrow allowances for intentional disconnect logs.

## Additional risks to investigate

- **Reconnect scene ordering:** NetworkManager clears `_is_reconnecting` before
  emitting `connected_to_server`; BootMenu checks that flag to decide whether to
  navigate to the lobby. Its intended reconnect guard can therefore miss that
  case. Existing reconnect scenarios passed, so reproduce return-to-menu and
  retry ordering before changing it.
- **Transport startup failure:** `host()`/`join()` only log immediate ENet setup
  errors; callers receive no success result. BootMenu still enters the lobby
  after a failed host attempt. Exercise an occupied port and invalid addresses;
  keep the menu usable and clear stale peers/timers on failure.
- **Combat scaling:** every troop scans the entire troop group every physics
  tick, approaching quadratic work. Profile before introducing a spatial index.
  Lock down deterministic targeting and terrain/visibility expectations first.
- **Miner snapshot overhead:** paths and dictionaries are duplicated and
  serialized every physics tick, including idle client refreshes. Measure CPU
  and replication bytes before changing the payload or refresh frequency.
- **UI pointer tests:** world-event routing reads the viewport's hovered control
  rather than deriving blockers from the supplied event position. Add real
  pointer motion and frame settling to UI overlap/drag tests.

## Proposed repair passes

### Pass 1 — gameplay correctness and a trustworthy test gate

1. Add a failing regression for unreachable ore; fix navigation arrival semantics.
2. Reject unavailable shop purchases before charging; cover failed queued spawns.
3. Stabilize Move test fixtures and preserve failing map seeds as separate cases.
4. Resolve or narrowly classify the headless shader error; surface unexpected
   runtime errors in acceptance results.

**Exit:** canonical test command passes; unreachable ore causes no damage or
cargo; unavailable purchases cost nothing; Move failures have a documented cause;
acceptance logs contain no unexplained errors.

### Pass 2 — session and multiplayer state integrity

1. Enforce two-player capacity and reconnect ownership.
2. Make pause/disconnect/resume transitions authoritative and explicit.
3. Handle failed host/join, repeated reconnects, intentional leave, and scene
   readiness before replaying state.
4. Extend acceptance scenarios to compare terrain, ore, money, troop health,
   orders, miner cargo/jobs, and fog after reconnect during active work/combat.

**Exit:** third/unrelated clients cannot acquire a slot or reserved state; only
valid resume transitions succeed; repeated reconnect cycles restore equivalent
gameplay state without duplicated rewards, troops, or stale overlays.

### Pass 3 — measured performance and longer gameplay validation

1. Establish repeatable small/default/maximum-map benchmarks with moving armies,
   grouped excavation, blocked jobs, harvesting, and fog on/off.
2. Record frame-time distributions, path searches, serialization time, and
   replication traffic; fix miner path churn and BFS queues first.
3. Optimize combat lookup and snapshot payloads only where measurements justify it.
4. Run longer two-peer sessions across fixed seeds, including terrain removal
   under troops, order cancellation, support loss, and reconnect under load.

**Exit:** correctness checks remain green; before/after measurements demonstrate
improvement without increased desynchronization, navigation stalls, or frame spikes.
Choose numeric performance budgets from the baseline and target hardware.

Use focused checks while iterating and the full sequential runner at each pass's
exit. Keep fixes small and independently reviewable; avoid broad rewrites and new
gameplay features during these passes.

## Scope limits

The visible run verified startup, not an extended manual playthrough. This pass
did not measure FPS/network bandwidth, test internet latency or packet loss,
authenticate a replacement client experimentally, or validate every map seed.
The findings above label those limits explicitly rather than treating passing
happy-path tests as evidence of complete correctness.
