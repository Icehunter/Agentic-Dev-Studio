from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / ".claude/scripts/flaky-stats.sh"


class LibtestFlakinessTest(unittest.TestCase):
    def test_tracks_stable_harness_identity_across_build_hashes(self):
        with tempfile.TemporaryDirectory() as scratch:
            for index, digest, status in [(1, "abcd", "ok"), (2, "dcba", "FAILED")]:
                path = Path(scratch) / f"run{index}.log"
                passed = int(status == "ok")
                path.write_text(
                    f"     Running unittests src/lib.rs (target/debug/deps/game-{digest})\n"
                    "running 2 tests\n"
                    f"test state::loads ... {status}\n"
                    "test state::skipped ... ignored, needs a display\n"
                    f"test result: {status}. {passed} passed; {1-passed} failed; 1 ignored; 0 measured; 0 filtered out\n"
                    "test echoed_fixture ... FAILED\n"
                )
            args = ["bash", SCRIPT, "--root", scratch, "--runs", "run1.log", "run2.log"]
            automatic = subprocess.check_output(args, text=True)
            explicit = subprocess.check_output([*args, "--format", "libtest"], text=True)
            self.assertEqual(automatic, explicit)
            self.assertIn("game:src/lib.rs:state::loads", automatic)
            self.assertIn("\t50.0\tPF\tyes\tsuspected\t", automatic)
            self.assertNotIn("echoed_fixture", automatic)
