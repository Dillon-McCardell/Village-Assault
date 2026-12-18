import tempfile
import unittest
from pathlib import Path

from runtime_logs import unexpected_runtime_errors


class RuntimeLogTests(unittest.TestCase):
    def test_script_shader_and_engine_errors_are_reported(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "run_host.stderr.log").write_text(
                "SCRIPT ERROR: invalid call\nSHADER ERROR: compilation failed\nERROR: engine failure\n"
            )
            self.assertEqual(len(unexpected_runtime_errors(root, "run")), 3)

    def test_expected_disconnect_warning_and_other_runs_are_ignored(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "run_host.stderr.log").write_text("WARNING: simulate_disconnect: forcing ENet peer disconnect\n")
            (root / "old_host.stderr.log").write_text("ERROR: old failure\n")
            self.assertEqual(unexpected_runtime_errors(root, "run"), [])


if __name__ == "__main__":
    unittest.main()
