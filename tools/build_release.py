#!/usr/bin/env python3
"""Builds the installers players download: a Windows setup .exe and a Mac .dmg.

    tools/build_release.py --version 0.1.0

It works on a copy of the project, so the checkout never changes. The copy leaves
out tests, GdUnit and the test harness, and gets the version. Both installers can
be built on a Mac. A .dmg can't be built anywhere else.

Needs Godot with its export templates, and `makensis` for Windows.
"""

from __future__ import annotations

import argparse
import hashlib
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
PROJECT_NAME = "village-assault"
APP_NAME = "Village Assault"
HARNESS = 'TestHarness="*res://scripts/testing/test_harness.gd"'
HARNESS_STUB = 'TestHarness="*res://scripts/testing/test_harness_stub.gd"'
DEV_VERSION = 'config/version="0.0.0-dev"'
STUB_FILES = {"scripts/testing/test_harness_stub.gd", "scripts/testing/test_harness_stub.gd.uid"}
VERSION_FORMAT = r"\d{1,4}\.\d{1,4}\.\d{1,4}(-(alpha|beta)(\.\d{1,4})?)?"
LEFT_OUT = ("addons/gdUnit4/", "tests/", "test_sessions/", "scripts/tools/", "scripts/testing/runtime_benchmark")
LEFT_OUT_SUFFIXES = (".aseprite", ".md", "terrain_tiles_source.png", "terrain_tiles_source.png.import")


class BuildError(RuntimeError):
    pass


def run(command: list[str], **options) -> str:
    result = subprocess.run(command, capture_output=True, text=True, **options)
    output = result.stdout + result.stderr
    if result.returncode != 0:
        raise BuildError(f"{command[0]} failed with code {result.returncode}:\n{output[-4000:]}")
    return output


def is_shipped(path: str, with_harness: bool) -> bool:
    if path in STUB_FILES:
        return True
    if path.startswith(LEFT_OUT) or path.endswith(LEFT_OUT_SUFFIXES):
        return False
    return with_harness or not path.startswith("scripts/testing/")


def numeric_version(version: str) -> str:
    return version.split("-")[0]


def replace_once(text: str, old: str, new: str) -> str:
    if text.count(old) != 1:
        raise BuildError(f"Expected exactly one {old!r} in the project settings")
    return text.replace(old, new)


def stage_project(target: Path, version: str, with_harness: bool) -> None:
    listed = run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", PROJECT_NAME], cwd=ROOT_DIR)
    for name in filter(None, listed.split("\0")):
        source = ROOT_DIR / name
        relative = Path(name).relative_to(PROJECT_NAME)
        if source.is_file() and is_shipped(relative.as_posix(), with_harness):
            copy = target / relative
            copy.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, copy)
    settings = target / "project.godot"
    text = replace_once(settings.read_text(encoding="utf-8"), DEV_VERSION, f'config/version="{version}"')
    if not with_harness:
        text = replace_once(text, HARNESS, HARNESS_STUB)
    text = re.sub(r"\[editor_plugins\]\n.*?(?=\n\[)", "", text, flags=re.DOTALL)
    settings.write_text(text, encoding="utf-8")
    # Windows and macOS only accept numbers in a file's own version.
    presets = target / "export_presets.cfg"
    text = presets.read_text(encoding="utf-8")
    for name in ("file_version", "product_version", "short_version", "version"):
        numbers = numeric_version(version) + (".0" if name in ("file_version", "product_version") else "")
        text = replace_once(text, f'application/{name}=""', f'application/{name}="{numbers}"')
    presets.write_text(text, encoding="utf-8")


def godot(binary: str, project: Path, *arguments: str, strict: bool = True) -> None:
    output = run([binary, "--headless", "--path", str(project), *arguments])
    if not strict:
        return
    problems = [line for line in output.splitlines() if re.search(r"\bERROR:|Parse Error", line)]
    if problems:
        raise BuildError("Godot reported errors:\n" + "\n".join(problems[:20]))


def write_ico(png_dir: Path, source: Path, target: Path) -> None:
    """Packs PNG sizes into one .ico. Windows has read PNG entries since Vista."""
    sizes = [16, 32, 48, 64, 256]
    images = []
    for size in sizes:
        png = png_dir / f"icon_{size}.png"
        run(["sips", "-z", str(size), str(size), str(source), "--out", str(png)])
        images.append(png.read_bytes())
    offset = 6 + 16 * len(sizes)
    data = struct.pack("<HHH", 0, 1, len(sizes))
    for size, image in zip(sizes, images):
        data += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(image), offset)
        offset += len(image)
    target.write_bytes(data + b"".join(images))


def build_mac(binary: str, project: Path, work: Path, output: Path) -> None:
    contents = work / "dmg"
    contents.mkdir()
    app = contents / f"{APP_NAME}.app"
    godot(binary, project, "--export-release", "macOS", str(app))
    run(["codesign", "--verify", "--deep", "--strict", str(app)])
    (contents / "Applications").symlink_to("/Applications")
    output.unlink(missing_ok=True)
    run(["hdiutil", "create", "-volname", APP_NAME, "-srcfolder", str(contents),
         "-format", "UDZO", "-ov", str(output)])


def build_windows(binary: str, project: Path, work: Path, output: Path, version: str) -> None:
    contents = work / "windows"
    contents.mkdir()
    godot(binary, project, "--export-release", "Windows", str(contents / "VillageAssault.exe"))
    icon = work / "icon.ico"
    write_ico(work, project / "assets/app_icon.png", icon)
    run(["makensis", "-V2", "-WX", f"-DVERSION={version}", f"-DNUMERIC_VERSION={numeric_version(version)}", f"-DSOURCE_DIR={contents}",
         f"-DOUTPUT={output}", f"-DICON={icon}", str(ROOT_DIR / "tools/release/windows_installer.nsi")])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--version", required=True, help="Like 0.1.0 or 0.1.0-alpha. A leading v is ignored.")
    parser.add_argument("--platform", choices=["all", "mac", "windows"], default="all")
    parser.add_argument("--output-dir", type=Path, default=ROOT_DIR / "dist")
    parser.add_argument("--godot-bin", default=os.environ.get("GODOT_BIN", "/Applications/Godot.app/Contents/MacOS/Godot"))
    parser.add_argument("--with-test-harness", action="store_true",
                        help="Keep the automation, to run tools/run_test_session.py against the build. Never share it.")
    args = parser.parse_args()
    version = args.version.removeprefix("v")
    try:
        if not re.fullmatch(VERSION_FORMAT, version):
            raise BuildError(f"Version must look like 0.1.0, 0.1.0-alpha or 0.1.0-beta.2, not {args.version!r}")
        args.output_dir.mkdir(parents=True, exist_ok=True)
        output_dir = args.output_dir.resolve()
        suffix = "-test-harness" if args.with_test_harness else ""
        built = []
        with tempfile.TemporaryDirectory(prefix="village-assault-release-") as temporary:
            work = Path(temporary)
            project = work / "project"
            print(f"==> Preparing {APP_NAME} {version}")
            stage_project(project, version, args.with_test_harness)
            # A fresh copy's first import complains about files it is about to make.
            godot(args.godot_bin, project, "--import", strict=False)
            godot(args.godot_bin, project, "--import")
            if args.platform in ("all", "mac"):
                print("==> Building the Mac disk image")
                built.append(output_dir / f"VillageAssault-{version}{suffix}.dmg")
                build_mac(args.godot_bin, project, work, built[-1])
            if args.platform in ("all", "windows"):
                print("==> Building the Windows installer")
                built.append(output_dir / f"VillageAssault-Setup-{version}{suffix}.exe")
                build_windows(args.godot_bin, project, work, built[-1], version)
        for path in built:
            print(f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.name}  ({path.stat().st_size / 1e6:.0f} MB)")
    except BuildError as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
