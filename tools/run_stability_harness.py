#!/usr/bin/env python3
"""Exercise real ENet admission, pause ownership, and repeated state restoration."""

import argparse
import json
import os
import time
from pathlib import Path

from run_test_session import (
    PROJECT_DIR, ROOT_DIR, SessionError, choose_free_port, launch_process, make_artifacts_dir,
    read_events, resolve_godot_binary, terminate_processes, wait_for_event,
)
from runtime_logs import unexpected_runtime_errors


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot-bin")
    parser.add_argument("--artifacts-dir")
    parser.add_argument("--port", type=int)
    parser.add_argument("--cycles", type=int, default=4)
    parser.add_argument("--seed", type=int, default=424242)
    args = parser.parse_args()
    godot = resolve_godot_binary(args.godot_bin)
    artifacts = make_artifacts_dir(args.artifacts_dir)
    scenario = json.loads((ROOT_DIR / "village-assault/test_sessions/stability.json").read_text())
    scenario["map"]["seed"] = args.seed
    scenario_path = artifacts / "scenario.json"
    scenario_path.write_text(json.dumps(scenario))
    port = args.port or choose_free_port()
    run_id = "stability"
    processes = []
    commands = {"host": [], "client": []}
    network_samples = []

    def launch(role: str, identifier: str = run_id):
        process = launch_process(role=role, launch_command=[godot, "--path", str(PROJECT_DIR)],
                                 scenario_path=scenario_path,
                                 player_count=2, artifacts_dir=artifacts,
                                 run_id=identifier, port=port, headless=True)
        processes.append(process)
        return process

    def wait(role: str, event: str, process, identifier: str = run_id):
        return wait_for_event(role=role, event_name=event, process=process,
                              event_path=artifacts / f"{identifier}_{role}.events.jsonl",
                              timeout_sec=20)

    def command(role: str, action: str):
        entries = commands[role]
        identifier = len(entries) + 1
        entries.append({"id": identifier, "action": action})
        path = artifacts / f"{run_id}_{role}.commands.json"
        temporary = path.with_suffix(".tmp")
        temporary.write_text(json.dumps(entries))
        os.replace(temporary, path)
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            for event in read_events(artifacts / f"{run_id}_{role}.events.jsonl"):
                if event.get("event") == "control_complete" and event.get("command_id") == identifier:
                    return event["snapshot"]
            time.sleep(0.05)
        raise SessionError(f"Timed out on {role} {action}")

    def require(condition, message):
        if not condition:
            raise SessionError(message)

    def converged():
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            host_state = command("host", "snapshot")
            client_state = command("client", "snapshot")
            fields = ["hall_health", "unit_states", "destroyed_terrain_tiles", "depleted_ore_tiles", "revealed_ore_snapshot"]
            mismatch = [field for field in fields if host_state[field] != client_state[field]]
            team = str(client_state["local_team"])
            if host_state["revealed_fog_snapshot"].get(team) != client_state["revealed_fog_snapshot"].get(team):
                mismatch.append("team fog")
            if not mismatch:
                return host_state, client_state
            time.sleep(0.1)
        raise SessionError(f"Peers did not converge: {mismatch}")

    def intruder(identifier, transport_full=False):
        process = launch("client", identifier)
        if transport_full:
            time.sleep(2.0)
        else:
            wait("client", "connection_rejected", process, identifier)
        events = read_events(artifacts / f"{identifier}_client.events.jsonl")
        require(not any(event.get("event") == "connected" for event in events), "Unrelated client was admitted")
        terminate_processes([process])

    try:
        host = launch("host")
        wait("host", "lobby_ready", host)
        client = launch("client")
        wait("host", "custom_session_ready", host)
        wait("client", "custom_session_ready", client)
        command("host", "prepare")
        intruder("third_player", transport_full=True)
        command("host", "pause")
        command("client", "resume")
        time.sleep(0.2)
        require(command("host", "snapshot")["paused"], "Remote player resumed another player's pause")
        command("host", "resume")

        for cycle in range(args.cycles):
            command("host", "network_stats")
            command("client", "network_stats")
            command("host", "run")
            time.sleep(1.2)
            command("host", "freeze")
            before_host, before_client = converged()
            network_samples.append({"cycle": cycle + 1, "host": command("host", "network_stats")["network_stats"], "client": command("client", "network_stats")["network_stats"]})
            if cycle == 0:
                require(before_host["hall_health"] == [988, 973], "Hall damage never applied")
                require(any(unit["health"] < 100 for unit in before_host["unit_states"] if unit["id"] in [101, 102]), "Combat never progressed")
                require(before_host["destroyed_terrain_tiles"], "Terrain mutation was not exercised")
                require(before_host["depleted_ore_tiles"], "Ore depletion was not exercised")
            manual_pause = cycle % 2 == 1
            pauser = "client" if cycle % 4 == 3 else "host"
            if manual_pause:
                command(pauser, "pause")
            command("client", "disconnect")
            deadline = time.monotonic() + 10
            while not command("host", "snapshot")["disconnect_overlay_visible"]:
                require(time.monotonic() < deadline, "Host did not suspend after disconnect")
            command("host", "resume")
            require(command("host", "snapshot")["paused"], "Resume bypassed disconnect suspension")
            intruder(f"replacement_{cycle}")
            command("client", "reconnect")
            deadline = time.monotonic() + 15
            while command("host", "snapshot")["disconnect_overlay_visible"]:
                require(time.monotonic() < deadline, "Restore ACK never completed")
            after_host, after_client = converged()
            require(after_client["local_team"] == before_client["local_team"], "Team changed")
            require(after_client["local_money"] == before_client["local_money"], "Money changed while suspended")
            require(after_host["hall_health"] == before_host["hall_health"], "Hall HP changed on reconnect")
            require(after_host["unit_states"] == before_host["unit_states"], "Troop/job/cargo state changed while suspended")
            require(after_host["paused"] == manual_pause, "Manual pause was not preserved")
            if manual_pause:
                command(pauser, "resume")
            print(f"Cycle {cycle + 1}/{args.cycles}: admission, state, fog, money, pause verified", flush=True)
        errors = unexpected_runtime_errors(artifacts, "*")
        require(not errors, "Unexpected runtime errors:\n" + "\n".join(errors))
        (artifacts / "network_samples.json").write_text(json.dumps(network_samples, indent=2))
        print(f"Stability harness passed. Artifacts: {artifacts}")
        return 0
    except SessionError as error:
        print(f"Stability harness failed: {error}\nArtifacts: {artifacts}")
        return 1
    finally:
        terminate_processes(processes)


if __name__ == "__main__":
    raise SystemExit(main())
