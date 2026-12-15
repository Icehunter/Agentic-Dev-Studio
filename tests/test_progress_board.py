"""Exercise the offline progress board through its normal shell entry point."""

from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / ".claude/scripts/progress-board.sh"
SYSTEMS = """# Systems Index

| # | System Name | Category | Priority | Status | Design Doc | Depends On |
|---|-------------|----------|----------|--------|------------|------------|
| 1 | Input & UI | Core | MVP | Implemented | — | — |
| 2 | Inventory | Core | MVP | Not Started | — | Input & UI |
| 3 | Combat | Core | MVP | In Review | — | Input & UI |
| 4 | Save / Load | Gameplay | Vertical Slice | Not Started | — | Combat, Inventory |
| 5 | Achievements | Gameplay | Vertical Slice | Not Started | — | Save / Load |

## Categories

| Category | Status |
| -------- | ------ |
| Core | Placeholder |
"""


class ProgressBoardTest(unittest.TestCase):
    def setUp(self):
        self.temp = TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / "game with spaces"
        self.index = self.root / "design/gdd/systems-index.md"
        self.index.parent.mkdir(parents=True)
        self.index.write_text(SYSTEMS, encoding="utf-8")
        (self.root / "project.yaml").write_text("project:\n  stage: Systems Design\n")
        adr = self.root / "docs/architecture/adr-0001-input.md"
        adr.parent.mkdir(parents=True)
        adr.write_text("# Input\n\n## Status\nAccepted\n")
        self.board = self.root / "PROGRESS.md"

    def run_board(self, *options):
        return subprocess.run(
            ["bash", str(SCRIPT), "--root", str(self.root), *options],
            capture_output=True,
            text=True,
        )

    def test_stdout_reports_readiness_and_adr_counts(self):
        result = self.run_board()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("1 / 5 approved or implemented (20%)", result.stdout)
        self.assertIn("| Input &amp; UI | Implemented |", result.stdout)
        self.assertIn("| Inventory | Not Started | Ready |", result.stdout)
        self.assertIn("Waits for Combat (In Review), Inventory (Not Started)", result.stdout)
        self.assertIn("| Combat | 2 · Save / Load, Achievements |", result.stdout)
        self.assertIn("1 written, 1 Accepted", result.stdout)
        self.assertEqual(self.run_board().stdout, result.stdout)
        self.assertFalse(self.board.exists())

    def test_check_reports_stale_and_write_refreshes(self):
        self.assertEqual(self.run_board("--check").returncode, 1)
        self.assertEqual(self.run_board("--write").returncode, 0)
        self.assertEqual(self.board.read_text(), self.run_board().stdout)
        self.assertEqual(self.run_board("--check").returncode, 0)
        self.index.write_text(SYSTEMS.replace("In Review", "Approved"))
        self.assertEqual(self.run_board("--check").returncode, 1)
        self.assertEqual(self.run_board("--write").returncode, 0)
        self.assertEqual(self.run_board("--check").returncode, 0)

    def test_unknown_dependency_names_the_system_and_does_not_write(self):
        self.index.write_text(SYSTEMS.replace("Combat, Inventory", "Combat, Unknown"))
        result = self.run_board("--write")
        self.assertEqual(result.returncode, 1)
        self.assertIn("systems-index.md:8: Save / Load: unknown dependency: Unknown", result.stderr)
        self.assertFalse(self.board.exists())
        self.assertEqual(self.run_board().stdout, "")

    def test_missing_column_fails(self):
        self.index.write_text(SYSTEMS.replace("Depends On |", "Missing |"))
        result = self.run_board()
        self.assertEqual(result.returncode, 1)
        self.assertIn("requires System Name, Priority, Status, and Depends On", result.stderr)

    def test_handwritten_file_and_symlink_are_preserved(self):
        self.board.write_text("# My notes\n")
        result = self.run_board("--write")
        self.assertEqual(result.returncode, 1)
        self.assertIn("manually maintained", result.stderr)
        self.assertEqual(self.board.read_text(), "# My notes\n")

        self.board.unlink()
        self.board.symlink_to(self.index)
        result = self.run_board("--write")
        self.assertEqual(result.returncode, 1)
        self.assertTrue(self.board.is_symlink())
        self.assertEqual(self.index.read_text(), SYSTEMS)

    def test_current_workflow_statuses_are_reported_as_unfinished(self):
        for status in ("Needs Revision", "Designed"):
            with self.subTest(status=status):
                self.index.write_text(SYSTEMS.replace("In Review", status), encoding="utf-8")
                result = self.run_board()
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(f"| Combat | {status} |", result.stdout)
                self.assertIn(f"Waits for Combat ({status})", result.stdout)

    def test_cycles_cannot_count_a_system_as_its_own_descendant(self):
        self.index.write_text(SYSTEMS.replace("— | Combat, Inventory", "— | Achievements"))
        result = self.run_board()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("| Save / Load | 1 · Achievements |", result.stdout)
        self.assertIn("| Achievements | 1 · Save / Load |", result.stdout)


if __name__ == "__main__":
    unittest.main()
