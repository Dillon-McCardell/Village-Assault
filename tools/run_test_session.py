#!/usr/bin/env python3

from __future__ import annotations

import argparse
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

from runtime_logs import unexpected_runtime_errors


ROOT_DIR = Path(__file__).resolve().parent.parent
PROJECT_DIR = ROOT_DIR / "village-assault"
DEFAULT_ADDRESS = "127.0.0.1"
DEFAULT_TIMEOUT_SEC = 25.0


class SessionError(RuntimeError):
    pass


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Launch a deterministic Village Assault map and troop test session."
    )
    parser.add_argument("scenario", help="Path to a custom test-session JSON file.")
    parser.add_argument("--players", type=int, choices=[1, 2], default=1)
    parser.add_argument("--godot-bin", help="Path to the Godot executable.")
    parser.add_argument(
        "--app",
        help="Run a built game instead of the project: the executable from "
        "tools/build_release.py --with-test-harness.",
    )
    parser.add_argument("--artifacts-dir", help="Directory for event and process logs.")
    parser.add_argument("--port", type=int, help="Port for the host. Default: any free one.")
    parser.add_argument("--timeout-sec", type=float, default=DEFAULT_TIMEOUT_SEC)
    parser.add_argument("--headless", action="store_true")
    parser.add_argument(
        "--exit-after-ready",
        action="store_true",
        help="Exit after every process reports that the scenario is ready.",
    )
    parser.add_argument(
        "--run-automation",
        action="store_true",
        help="Wait for and verify the scenario's automated multiplayer acceptance flow.",
    )
    parser.add_argument(
        "--screenshot",
        action="store_true",
        help=(
            "Save per-peer viewport screenshots into the artifacts directory when the "
            "scenario is ready and when automation completes. Requires a rendered window, "
            "so it cannot be combined with --headless."
        ),
    )
    return parser.parse_args()


def resolve_godot_binary(explicit_path: str | None) -> str:
    candidates = [
        explicit_path,
        os.environ.get("GODOT_BIN"),
        "/Applications/Godot.app/Contents/MacOS/Godot",
        str(Path.home() / "Downloads/Godot.app/Contents/MacOS/Godot"),
        shutil.which("godot4"),
        shutil.which("godot"),
    ]
    for candidate in candidates:
        if candidate and Path(candidate).exists():
            return candidate
    raise SessionError("Godot binary not found. Pass --godot-bin or set GODOT_BIN.")


def load_scenario(path_value: str) -> tuple[Path, dict[str, Any]]:
    path = Path(path_value).expanduser().resolve()
    if not path.is_file():
        raise SessionError(f"Scenario does not exist: {path}")
    try:
        scenario = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as error:
        raise SessionError(f"Invalid scenario JSON at line {error.lineno}: {error.msg}") from error
    if not isinstance(scenario, dict):
        raise SessionError("Scenario root must be a JSON object.")
    return path, scenario


def choose_free_ports(count: int) -> list[int]:
    """Different free ports. They are held until all are chosen, so none repeats."""
    sockets = [socket.socket(socket.AF_INET, socket.SOCK_DGRAM) for _ in range(count)]
    try:
        for sock in sockets:
            sock.bind((DEFAULT_ADDRESS, 0))
        return [int(sock.getsockname()[1]) for sock in sockets]
    finally:
        for sock in sockets:
            sock.close()


def choose_free_port() -> int:
    return choose_free_ports(1)[0]


def make_artifacts_dir(explicit_dir: str | None) -> Path:
    if explicit_dir:
        path = Path(explicit_dir).expanduser().resolve()
        path.mkdir(parents=True, exist_ok=True)
        return path
    return Path(tempfile.mkdtemp(prefix="village-assault-session-")).resolve()


def launch_process(
    *,
    role: str,
    launch_command: list[str],
    scenario_path: Path,
    player_count: int,
    artifacts_dir: Path,
    run_id: str,
    port: int,
    headless: bool,
    screenshot: bool = False,
) -> subprocess.Popen[Any]:
    stdout_path = artifacts_dir / f"{run_id}_{role}.stdout.log"
    stderr_path = artifacts_dir / f"{run_id}_{role}.stderr.log"
    command = list(launch_command)
    if headless:
        command.append("--headless")
    else:
        x_position = 30 if role == "host" else 760
        command.extend(["--position", f"{x_position},60"])
    command.extend(
        [
            "--",
            "--test-mode",
            "--test-role",
            role,
            "--test-address",
            DEFAULT_ADDRESS,
            "--test-port",
            str(port),
            "--test-artifacts-dir",
            str(artifacts_dir),
            "--test-run-id",
            run_id,
            "--test-scenario",
            "custom_session",
            "--test-session-config",
            str(scenario_path),
            "--test-session-players",
            str(player_count),
        ]
    )
    if screenshot:
        command.append("--test-screenshot")
    with stdout_path.open("w", encoding="utf-8") as stdout_handle, stderr_path.open(
        "w", encoding="utf-8"
    ) as stderr_handle:
        return subprocess.Popen(
            command,
            cwd=str(ROOT_DIR),
            stdout=stdout_handle,
            stderr=stderr_handle,
            text=True,
        )


def read_events(path: Path) -> list[dict[str, Any]]:
    if not path.exists():
        return []
    events = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.strip():
            events.append(json.loads(line))
    return events


def wait_for_event(
    *,
    role: str,
    event_name: str,
    process: subprocess.Popen[Any],
    event_path: Path,
    timeout_sec: float,
) -> dict[str, Any]:
    deadline = time.monotonic() + timeout_sec
    while time.monotonic() < deadline:
        for event in read_events(event_path):
            if event.get("role") == role and event.get("event") == event_name:
                return event
            if event.get("event") == "failure":
                raise SessionError(f"{role} reported failure: {event.get('message', event)}")
        if process.poll() is not None:
            raise SessionError(f"{role} exited with code {process.returncode} before {event_name}.")
        time.sleep(0.1)
    raise SessionError(f"Timed out waiting for {role} {event_name}.")


def terminate_processes(processes: list[subprocess.Popen[Any]]) -> None:
    for process in processes:
        if process.poll() is None:
            process.terminate()
    deadline = time.monotonic() + 5.0
    while time.monotonic() < deadline and any(process.poll() is None for process in processes):
        time.sleep(0.1)
    for process in processes:
        if process.poll() is None:
            process.kill()


def verify_automation_states(
    events: dict[str, dict[str, Any]], automation: dict[str, Any]
) -> None:
    states = {role: event.get("state", {}) for role, event in events.items()}
    if automation.get("type") == "match_lifecycle":
        verify_match_lifecycle_states(states, automation)
        return
    if automation.get("type") == "army_benchmark":
        verify_army_benchmark_states(states, automation)
        return
    if automation.get("type") == "troop_animation":
        needed = set(automation["animations"])
        for role, state in states.items():
            missing = needed - set(state.get("animations", []))
            if missing:
                raise SessionError(f"{role} never showed {sorted(missing)}")
            finale = set(state.get("finale_animations", []))
            missing = set(automation.get("finale_animations", [])) - finale
            if missing:
                raise SessionError(f"{role} never showed {sorted(missing)} after the result")
            replayed = [name for name in finale if name.startswith("arrive")]
            if replayed or state.get("finale_smoke"):
                raise SessionError(f"{role} saw old troops arrive again: {state}")
        smoke = {role: sorted(state.get("smoke", [])) for role, state in states.items()}
        if any(len(spots) != len(automation.get("buy", [])) for spots in smoke.values()) or len(
            {json.dumps(spots) for spots in smoke.values()}
        ) != 1:
            raise SessionError(f"Troops did not arrive alike for everyone: {smoke}")
        return
    if automation.get("type") == "troop_crowd":
        host, client = states.get("host"), states.get("client")
        if not host or host != client:
            raise SessionError(f"Peers drew different crowds: {json.dumps(states, sort_keys=True)}")
        before = host["before_reconnect"]
        if before != host["after_reconnect"]:
            raise SessionError(f"The crowd changed after a reconnect: {json.dumps(host)}")
        if len({tuple(spot[:2]) for spot in before.values()}) != len(before):
            raise SessionError(f"Troops share a spot: {json.dumps(before)}")
        return
    if automation.get("type") == "miner_ladders":
        for role, state in states.items():
            for key in ("ladder_log", "ladders"):
                if state.get(key) != automation[f"expected_{key}"]:
                    raise SessionError(f"{role} saw unexpected {key}: {state.get(key)}")
        if set(states) != {"host", "client"}:
            raise SessionError(f"Miner ladders needs both peers: {sorted(states)}")
        return
    if automation.get("type") == "hall_assault":
        if set(states) != {"host", "client"} or not all(
            state.get("hall_health") == automation["expected_health"] for state in states.values()
        ):
            raise SessionError(f"Unexpected Hall health after both attacks: {states}")
        if "expected_arrows" in automation:
            for role, state in states.items():
                landed = [entry for entry in state.get("arrows", []) if entry.startswith("land ")]
                if len(landed) != automation["expected_arrows"]:
                    raise SessionError(f"{role} saw {len(landed)} arrows land: {state}")
    elif not all(state.get("target_tiles_destroyed") is True for state in states.values()):
        raise SessionError(f"Automation did not destroy every target tile: {states}")
    reference_role = next(iter(states))
    reference_state = states[reference_role]
    for role, state in states.items():
        if state != reference_state:
            raise SessionError(
                "Automation state mismatch between "
                f"{reference_role} and {role}: "
                f"{json.dumps(states, sort_keys=True)}"
            )


def verify_army_benchmark_states(
    states: dict[str, dict[str, Any]], automation: dict[str, Any]
) -> None:
    expected = int(automation.get("per_side", 100)) * 2
    failures = []
    for role, state in sorted(states.items()):
        bench = state.get("benchmark", {})
        print(
            f"Army benchmark {role}: troops={bench.get('troops_seen')} "
            f"frames={bench.get('frames')} avg={bench.get('avg_ms', 0):.2f} ms "
            f"p95={bench.get('p95_ms', 0):.2f} ms p99={bench.get('p99_ms', 0):.2f} ms "
            f"max={bench.get('max_ms', 0):.2f} ms"
            + (" (headless)" if bench.get("headless") else "")
        )
        if int(bench.get("troops_seen", 0)) < expected:
            failures.append(f"{role} saw {bench.get('troops_seen')} of {expected} troops")
        for key, limit_key in (("p99_ms", "max_p99_ms"), ("avg_ms", "max_avg_ms")):
            if limit_key in automation and float(bench.get(key, 0)) > float(automation[limit_key]):
                failures.append(
                    f"{role} {key} {bench.get(key):.2f} exceeds {automation[limit_key]}"
                )
    if failures:
        raise SessionError("Army benchmark over budget: " + "; ".join(failures))


MATCH_HALL_HP = 1000
MATCH_STARTING_MONEY = 100
LEFT_TEAM, RIGHT_TEAM = 0, 1
EXPECTED_OUTCOMES = {"host": ["victory", "defeat"], "client": ["defeat", "victory"]}
EXPECTED_TITLES = {"victory": "Victory", "defeat": "Defeat"}


def verify_match_lifecycle_states(
    states: dict[str, dict[str, Any]], automation: dict[str, Any]
) -> None:
    """Both peers must agree on each winner and see it from their own seat.

    The host plays Left and the client plays Right, so outcomes are mirrored
    while winners, Hall health and the fresh rematch state must be identical.
    """
    if set(states) != {"host", "client"}:
        raise SessionError(f"Match lifecycle needs both peers: {sorted(states)}")
    damaged = (
        MATCH_HALL_HP
        - int(automation.get("pre_disconnect_damage", 400))
        - int(automation.get("disconnected_damage", 150))
    )
    expected_restored = [MATCH_HALL_HP, damaged]
    expected_winners = [LEFT_TEAM, RIGHT_TEAM]
    expected_final_health = [[MATCH_HALL_HP, 0], [0, MATCH_HALL_HP]]
    expected_fresh = {
        "hall_health": [MATCH_HALL_HP, MATCH_HALL_HP],
        "money": MATCH_STARTING_MONEY,
        "unit_count": 0,
        "result_visible": False,
        "rematch_votes": [],
    }
    problems = []
    for role, state in states.items():
        results = state.get("results", [])
        if [result.get("winner") for result in results] != expected_winners:
            problems.append(f"{role} winners {[r.get('winner') for r in results]}")
        if [result.get("outcome") for result in results] != EXPECTED_OUTCOMES[role]:
            problems.append(f"{role} outcomes {[r.get('outcome') for r in results]}")
        titles = [EXPECTED_TITLES[outcome] for outcome in EXPECTED_OUTCOMES[role]]
        if [result.get("title") for result in results] != titles:
            problems.append(f"{role} titles {[r.get('title') for r in results]}")
        if [result.get("hall_health") for result in results] != expected_final_health:
            problems.append(f"{role} final Hall health {[r.get('hall_health') for r in results]}")
        if state.get("restored_hall_health") != expected_restored:
            problems.append(f"{role} restored Hall health {state.get('restored_hall_health')}")
        if state.get("fresh_rematch") != expected_fresh:
            problems.append(f"{role} fresh rematch state {state.get('fresh_rematch')}")
    if problems:
        raise SessionError(
            "Match lifecycle mismatch: " + "; ".join(problems)
            + f" | states={json.dumps(states, sort_keys=True)}"
        )


def print_saved_screenshots(roles, timeout_sec: float, stages: tuple[str, ...]) -> None:
    deadline = time.time() + min(5.0, timeout_sec)
    expected = {(role, stage) for role, _process, _path in roles for stage in stages}
    printed: set[tuple[str, str]] = set()
    while True:
        for role, _process, event_path in roles:
            for event in read_events(event_path):
                if event.get("event") != "screenshot_saved":
                    continue
                key = (role, str(event.get("stage", "?")))
                if key in printed:
                    continue
                printed.add(key)
                print(f"Screenshot ({role}, {key[1]}): {event.get('path', '')}")
        if expected <= printed or time.time() >= deadline:
            break
        time.sleep(0.2)


def main() -> int:
    args = parse_args()
    processes: list[subprocess.Popen[Any]] = []
    try:
        scenario_path, scenario = load_scenario(args.scenario)
        if args.exit_after_ready and args.run_automation:
            raise SessionError("--exit-after-ready and --run-automation cannot be combined.")
        if args.run_automation and not isinstance(scenario.get("automation"), dict):
            raise SessionError("--run-automation requires an automation object in the scenario.")
        if args.screenshot and args.headless:
            raise SessionError("--screenshot requires a rendered window; drop --headless.")
        if args.app:
            app = Path(args.app).expanduser().resolve()
            if not app.is_file():
                raise SessionError(f"No built game at {app}")
            launch_command = [str(app)]
        else:
            launch_command = [resolve_godot_binary(args.godot_bin), "--path", str(PROJECT_DIR)]
        artifacts_dir = make_artifacts_dir(args.artifacts_dir)
        port = args.port or choose_free_port()
        run_id = time.strftime("session_%Y%m%d_%H%M%S")

        host = launch_process(
            role="host",
            launch_command=launch_command,
            scenario_path=scenario_path,
            player_count=args.players,
            artifacts_dir=artifacts_dir,
            run_id=run_id,
            port=port,
            headless=args.headless,
            screenshot=args.screenshot,
        )
        processes.append(host)
        host_events = artifacts_dir / f"{run_id}_host.events.jsonl"
        wait_for_event(
            role="host",
            event_name="boot_ready",
            process=host,
            event_path=host_events,
            timeout_sec=args.timeout_sec,
        )

        roles = [("host", host, host_events)]
        if args.players == 2:
            client = launch_process(
                role="client",
                launch_command=launch_command,
                scenario_path=scenario_path,
                player_count=args.players,
                artifacts_dir=artifacts_dir,
                run_id=run_id,
                port=port,
                headless=args.headless,
                screenshot=args.screenshot,
            )
            processes.append(client)
            roles.append(("client", client, artifacts_dir / f"{run_id}_client.events.jsonl"))

        for role, process, event_path in roles:
            wait_for_event(
                role=role,
                event_name="custom_session_ready",
                process=process,
                event_path=event_path,
                timeout_sec=args.timeout_sec,
            )

        session_name = scenario.get("name", scenario_path.stem)
        print(f"Test session ready: {session_name}")
        print(f"Scenario: {scenario_path}")
        print(f"Artifacts: {artifacts_dir}")
        print("Processes: " + ", ".join(f"{role}={process.pid}" for role, process, _ in roles))
        if args.exit_after_ready:
            if args.screenshot:
                print_saved_screenshots(roles, args.timeout_sec, ("ready",))
            errors = unexpected_runtime_errors(artifacts_dir, run_id)
            if errors:
                raise SessionError("Unexpected runtime errors:\n" + "\n".join(errors))
            return 0
        if args.run_automation:
            completion_events = {
                role: wait_for_event(
                    role=role,
                    event_name="custom_session_complete",
                    process=process,
                    event_path=event_path,
                    timeout_sec=args.timeout_sec,
                )
                for role, process, event_path in roles
            }
            verify_automation_states(completion_events, scenario["automation"])
            if args.screenshot:
                print_saved_screenshots(roles, args.timeout_sec, ("ready", "complete"))
            errors = unexpected_runtime_errors(artifacts_dir, run_id)
            if errors:
                raise SessionError("Unexpected runtime errors:\n" + "\n".join(errors))
            print("Custom session automation passed on every peer.")
            return 0
        if args.screenshot:
            print_saved_screenshots(roles, args.timeout_sec, ("ready",))
        print("Press Ctrl-C to stop the session.")
        while all(process.poll() is None for process in processes):
            time.sleep(0.25)
        return max((process.returncode or 0) for process in processes)
    except KeyboardInterrupt:
        return 0
    except SessionError as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 1
    finally:
        terminate_processes(processes)


if __name__ == "__main__":
    raise SystemExit(main())
