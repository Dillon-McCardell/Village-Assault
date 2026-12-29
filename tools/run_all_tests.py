#!/usr/bin/env python3
"""Runs every automated test, several at once. See TESTING.md.

Each job is its own process with its own log, port and report folder. Jobs marked
`alone` measure speed, so they run last with nothing beside them.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field
from pathlib import Path

from run_test_session import PROJECT_DIR, ROOT_DIR, SessionError, choose_free_ports, resolve_godot_binary

# Slow suites get a process each, and the others share these many.
SLOW_SUITES = ["test_map_generator", "test_miner_ladders"]
SHARED_UNIT_JOBS = 2
# Suites that ask the real screen for its size. Everything else runs without a window.
WINDOW_SUITES = ["test_camera_bounds"]

# Slowest first, so that none is left running by itself at the end.
SCENARIOS = [
    "miner_ladders", "grouped_mining_multiplayer", "brute_reactions", "grunt_ladder",
    "troop_crowd", "ranger_volley", "grunt_duel", "grunt_reactions", "hall_assault",
    "match_lifecycle", "miner_reactions", "ranger_reactions",
]
BENCHMARK = "army_benchmark"
JOB_TIMEOUT_SEC = 240.0


@dataclass
class Job:
    name: str
    command: list[str]
    alone: bool = False
    suites: list[str] = field(default_factory=list)
    log: Path | None = None
    process: subprocess.Popen | None = None
    started: float = 0.0
    seconds: float = 0.0
    problem: str = ""


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Runs all automated tests for Village Assault.")
    parser.add_argument("--godot-bin", help="Path to the Godot executable.")
    parser.add_argument(
        "--jobs", type=int, default=max(1, (os.cpu_count() or 2) // 2),
        help="How many jobs run at once. 1 runs them in turn. Default: half the CPU cores.",
    )
    parser.add_argument(
        "--only", metavar="TEXT",
        help="Run only the unit suites and scenarios with TEXT in their name, such as fog.",
    )
    parser.add_argument(
        "--no-headless", action="store_true", help="Show the windows of the multiplayer checks."
    )
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be at least 1")
    return args


def build_jobs(args: argparse.Namespace, godot: str, artifacts: Path) -> list[Job]:
    wanted = lambda name: not args.only or args.only.lower() in name.lower()
    suites = [path.stem for path in sorted((PROJECT_DIR / "tests").glob("test_*.gd"))]
    missing = [name for name in SLOW_SUITES + WINDOW_SUITES if name not in suites]
    if missing:
        raise SessionError(f"Suites named in run_all_tests.py don't exist: {missing}")
    listed = {*SCENARIOS, BENCHMARK}
    automated = {path.stem for path in (PROJECT_DIR / "test_sessions").glob("*.json")
                 if "automation" in json.loads(path.read_text(encoding="utf-8"))}
    if listed != automated:
        raise SessionError(f"SCENARIOS in run_all_tests.py is out of date: {sorted(listed ^ automated)}")
    suites = [name for name in suites if wanted(name)]

    def unit(name: str, members: list[str], window: bool = False) -> Job:
        command = [godot, "--path", ".", "-s", "res://addons/gdUnit4/bin/GdUnitCmdTool.gd"]
        if not window:
            command += ["--headless", "--ignoreHeadlessMode"]
        report_dir = f"res://reports/{name.replace(' ', '_')}"
        command += ["--continue", "--report-directory", report_dir, "--report-count", "2"]
        for member in members:
            command += ["--add", f"res://tests/{member}.gd"]
        return Job(name, command, suites=members)

    shared = [name for name in suites if name not in SLOW_SUITES + WINDOW_SUITES]
    unit_jobs = [unit(f"unit {name[5:]}", [name]) for name in SLOW_SUITES if name in suites]
    unit_jobs += [unit(f"unit group {i + 1}", shared[i::SHARED_UNIT_JOBS]) for i in range(SHARED_UNIT_JOBS)]
    unit_jobs += [unit("unit window", [name for name in WINDOW_SUITES if name in suites], window=True)]

    def check(name: str, script: str, *extra: str, alone: bool = False, headless: bool = True) -> Job:
        command = [sys.executable, str(ROOT_DIR / "tools" / script), *extra, "--godot-bin", godot]
        if headless and not args.no_headless:
            command.append("--headless")
        return Job(name, command, alone=alone)

    def scenario(name: str, alone: bool = False) -> Job:
        path = PROJECT_DIR / "test_sessions" / f"{name}.json"
        return check(name, "run_test_session.py", str(path), "--players", "2", "--timeout-sec", "30",
                     "--run-automation", alone=alone)

    checks = [scenario(SCENARIOS[0])]
    checks += [job for job in unit_jobs if job.suites]
    checks += [scenario(name) for name in SCENARIOS[1:]]
    # Always without a window: the stability check starts and stops many games.
    checks.insert(-4, check("stability", "run_stability_harness.py", "--cycles", "2", headless=False))
    checks += [
        check("game_reconnect", "run_reconnect_harness.py", "--timeout-sec", "30"),
        check("lobby_reconnect", "run_reconnect_harness.py", "--timeout-sec", "30",
              "--scenario", "lobby_reconnect"),
        scenario(BENCHMARK, alone=True),
    ]
    jobs = [job for job in checks if job.suites or wanted(job.name)]
    # Chosen together, so that no two jobs can be given the same port.
    needs_port = [job for job in jobs if not job.suites]
    for job, port in zip(needs_port, choose_free_ports(len(needs_port))):
        job.command += ["--port", str(port)]
    for job in jobs:
        job.log = artifacts / f"{job.name.replace(' ', '_')}.log"
    return jobs


def start(job: Job) -> None:
    job.started = time.monotonic()
    with job.log.open("w") as log:
        # Its own group, so that stopping it also stops the games it started.
        job.process = subprocess.Popen(
            job.command, cwd=PROJECT_DIR if job.suites else ROOT_DIR, stdin=subprocess.DEVNULL,
            stdout=log, stderr=subprocess.STDOUT, start_new_session=True,
        )


def stop(jobs: list[Job]) -> None:
    """Asks every job to stop at once, then ends whatever is left."""
    for signal_number, patience in ((signal.SIGINT, 6.0), (signal.SIGKILL, 2.0)):
        for job in jobs:
            try:
                os.killpg(job.process.pid, signal_number)
            except (ProcessLookupError, PermissionError):
                pass
        deadline = time.monotonic() + patience
        for job in jobs:
            try:
                job.process.wait(timeout=max(0.0, deadline - time.monotonic()))
            except subprocess.TimeoutExpired:
                pass


def finish(job: Job) -> None:
    job.seconds = time.monotonic() - job.started
    if job.process.returncode != 0:
        job.problem = job.problem or f"exit code {job.process.returncode}"
    if job.suites:
        # GdUnit leaves out a suite it can't load, so check that each one really ran.
        output = read_log(job)
        skipped = [name for name in job.suites if f"Run Test Suite: res://tests/{name}.gd" not in output]
        if skipped:
            job.problem = "; ".join(filter(None, [job.problem, f"never ran {', '.join(skipped)}"]))
    print(f"{'FAILED' if job.problem else 'passed'} {job.seconds:6.1f}s  {job.name}", flush=True)


def read_log(job: Job) -> str:
    return re.sub(r"\x1b\[[0-9;]*m", "", job.log.read_text(encoding="utf-8", errors="replace"))


def failure_lines(lines: list[str]) -> list[str]:
    """Each failed test with its messages, and each script error with where it was."""
    found, inside = [], False
    for index, line in enumerate(lines):
        if "SCRIPT ERROR" in line:
            found += lines[index:index + 2]
        elif re.search(r"> test_\w+.* FAILED", line):
            inside = True
            found.append(line)
        elif inside:
            inside = bool(line.strip()) and not re.match(r"\s*(res://|Run Test Suite|Statistics)", line)
            if inside:
                found.append(line)
    return found


def run(jobs: list[Job], limit: int) -> None:
    waiting, running = list(jobs), []
    try:
        while waiting or running:
            while waiting and len(running) < limit:
                running.append(waiting.pop(0))
                start(running[-1])
            time.sleep(0.05)
            for job in list(running):
                if job.process.poll() is None:
                    if time.monotonic() - job.started < JOB_TIMEOUT_SEC:
                        continue
                    job.problem = f"still running after {JOB_TIMEOUT_SEC:.0f} s"
                    stop([job])
                running.remove(job)
                finish(job)
    finally:
        stop(running)


def report(jobs: list[Job], artifacts: Path, seconds: float, only: str | None) -> int:
    tests = 0
    for job in jobs:
        output = read_log(job)
        for count in re.findall(r"Overall Summary: (\d+) test cases", output):
            tests += int(count)
        for line in output.splitlines():
            if line.startswith("Army benchmark"):
                print(line)
    failed = [job for job in jobs if job.problem]
    for job in failed:
        lines = read_log(job).splitlines()
        if job.suites:
            lines = failure_lines(lines) or lines
        print(f"\n==> {job.name}: {job.problem}\n" + "\n".join(lines[-60:]))
        print(f"Full log: {job.log}")
    print(f"\n{tests} unit tests and {sum(not job.suites for job in jobs)} multiplayer checks"
          f" in {seconds:.0f} s. Logs: {artifacts}")
    if failed:
        print(f"FAILED: {', '.join(job.name for job in failed)}")
        return 1
    print(f"Everything matching {only!r} passed." if only else "All automated test suites passed.")
    return 0


def main() -> int:
    args = parse_args()
    # Stop the games too when something other than Ctrl-C ends this.
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    began = time.monotonic()
    try:
        godot = resolve_godot_binary(args.godot_bin)
        artifacts = Path(tempfile.mkdtemp(prefix="village-assault-tests-")).resolve()
        jobs = build_jobs(args, godot, artifacts)
    except SessionError as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 1
    if not jobs:
        print(f"ERROR: No test matches {args.only!r}.", file=sys.stderr)
        return 1
    try:
        run([job for job in jobs if not job.alone], args.jobs)
        run([job for job in jobs if job.alone], 1)
    except KeyboardInterrupt:
        print("\nStopped.")
        return 130
    return report(jobs, artifacts, time.monotonic() - began, args.only)


if __name__ == "__main__":
    raise SystemExit(main())
