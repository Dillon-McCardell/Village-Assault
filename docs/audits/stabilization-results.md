# Stabilization results

Implemented the three repair passes proposed in
[the initial audit](implementation-review.md), based on checkout `ff69035`.
No new buildings, victory system, or other gameplay features were added.

## Correctness

- Navigation distinguishes unfinished/blocked movement from exact arrival.
  Unreachable ore cannot take damage or generate cargo. Blocked workers retry at
  a bounded rate and resume when terrain opens a route. Worker paths are cleared
  when terrain/ore changes or an order replaces the job.
- Cargo is deposited only at the actual base stand position.
- Defense/turret buttons are disabled, and their purchase requests are rejected
  before payment. Rejected paid troop spawns are refunded exactly once.
- Move-input tests use deterministic, footprint-valid terrain. Separate normal
  spawn checks preserve the previously troublesome seeds 1 and 7.
- Fog uses an explicit mask sampler, eliminating the headless shader compiler
  error. Acceptance runners now inspect engine/script/shader errors in child logs.
- Extended testing found and fixed two further replication defects: ore depletion
  must replay before generic terrain destruction removes ore identity, and circle
  fog deltas must retain their feathered pixel strengths instead of additionally
  stamping full-strength tiles on the client.

## Session integrity

- ENet admits one remote player, and GameState independently enforces two slots.
  Authentication runs before peer admission using a 256-bit random reconnect
  credential. Unrelated clients cannot inherit a reserved player's team or money.
- Lobby reservations expire after 60 seconds. Running matches reserve the slot
  until the host ends the session. Starting a new host session clears previous
  credentials; intentional departure discards the departing client's credential.
- Host/join return setup errors to the menu. A failed bind leaves no installed
  multiplayer peer and does not navigate into a broken lobby.
- Reconnect routing retains its reconnect context through connection listeners.
  The client requests the authoritative scene, announces scene readiness, receives
  terrain/ore/fog state, then acknowledges the snapshot before the host resumes.
- Manual pause ownership is authoritative and survives reconnects, including a
  reconnecting client's changed peer ID. Unpause requests cannot bypass another
  player's pause or a disconnect suspension.

The admission implementation uses Godot's
[SceneMultiplayer authentication phase](https://docs.godotengine.org/en/4.5/classes/class_scenemultiplayer.html).

## Performance

Measurements used Godot 4.5.1 on an Apple M3 Pro. The reproducible benchmark runs
six miners with twelve dig targets for 120 synchronous simulation ticks, with fog
off/on, on small/intermediate/maximum-menu-sized maps. It measures CPU work, not
rendered FPS or internet multiplayer performance.

| Map, fog | Before p50 / p95 | After p50 / p95 |
|---|---:|---:|
| 64×20, off | 17.145 / 18.479 ms | 0.219 / 0.233 ms |
| 64×20, on | 18.176 / 113.500 ms | 0.222 / 1.712 ms |
| 96×40, off | 17.334 / 18.452 ms | 0.208 / 0.215 ms |
| 96×40, on | 21.247 / 113.692 ms | 0.214 / 2.611 ms |
| 128×60, off | 17.295 / 18.723 ms | 0.208 / 0.213 ms |
| 128×60, on | 26.076 / 113.790 ms | 0.214 / 3.820 ms |

Path searches fell from **8,640 to 6** in each workload. Workers retain their
targets and routes; dig target selection uses one BFS traversal with deterministic
tie-breaking, grouped assignment reuses one distance field per miner, and BFS
queues use indexes instead of shifting arrays.

Fog updates track only transitioning pixels, restrict wall feather searches to
the contributing radius, and skip stamps with no connected underground air.
Unchanged miner runtime snapshots are no longer serialized every physics tick,
and clients retain authoritative runtime payloads instead of overwriting them
with locally generated idle snapshots.

A separate friendly-army lookup benchmark found these median CPU costs:

| Friendly troops | Before | After |
|---|---:|---:|
| 20 | 0.205 ms | 0.011 ms |
| 100 | 5.204 ms | 0.056 ms |
| 200 | 22.105 ms | 0.112 ms |

Combat caches enemy membership per physics frame and invalidates it on spawn,
departure, and team changes. Range, position, health, and target priority remain
live checks. Dense battles between opposing armies still require work proportional
to enemy counts; the friendly-army result is not a claim about every battle.

Raw CPU measurements are in [performance-results.json](performance-results.json).
[Network samples](network-samples.json) record actual ENet byte counters over two
active workload windows, including protocol traffic. Their windows are not exact
one-second throughput samples and are not a before/after bandwidth comparison.
Counters use
[ENetConnection host statistics](https://docs.godotengine.org/en/4.5/classes/class_enetconnection.html).

## Verification and reproduction

Final verification passed: **183 GdUnit cases**, both reconnect scenarios, grouped
mining, and the canonical two-cycle stability run. Both Python log-checking tests
also passed. Additional stability runs passed **12 cycles on seed 7** and **four
cycles on seed 1**, including pauses owned by the reconnecting client.

The full sequential verification runs GdUnit, game and lobby reconnect acceptance,
grouped mining, and two admission/reconnect stability cycles. The stability harness
is part of `tools/run_all_tests.sh`, so future commits exercise it through the hook.

Additional coverage includes an extended 12-cycle seeded soak, active combat and
worker execution between checkpoints, host/client pause ownership, wrong-client
reconnect attempts, exact fog image comparison, and preservation of troop health,
orders, jobs, cargo, money, terrain, and ore across recovery.

```sh
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot ./tools/run_all_tests.sh
python3 -m unittest discover -s tools -p 'test_*.py'
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot \
  python3 tools/run_stability_harness.py --cycles 12 --seed 7
```

Benchmark instructions are in [TESTING.md](../../TESTING.md). The occupied-port
regression intentionally emits an ENet bind error; successful acceptance runs
must otherwise contain no unexplained engine, script, or shader errors.

These checks do not cover WAN packet loss, every procedural seed, every hardware
renderer, or an extended human playtest. The benchmarks use a flat surface and
do not establish a performance budget for every cavern or combat arrangement.
