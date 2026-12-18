"""Reject engine/script errors even when scenario assertions pass."""

import re
from pathlib import Path


def unexpected_runtime_errors(directory: Path, run_id: str) -> list[str]:
    errors = []
    for path in sorted(directory.glob(f"{run_id}_*.log")):
        for line_number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
            if re.search(r"(?:SCRIPT ERROR:|SHADER ERROR:|USER ERROR:|\bERROR:)", line):
                errors.append(f"{path.name}:{line_number}: {line}")
    return errors
