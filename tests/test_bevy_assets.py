"""Verify Bevy asset inventory and on-disk content observations."""

from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest

SCRIPTS = Path(__file__).resolve().parents[1] / ".claude/scripts"


class BevyAssetsTest(unittest.TestCase):
    def test_scene_asset_is_counted_as_level_without_inferring_references(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "project.yaml").write_text("engine:\n  name: Bevy\n")
            levels = root / "assets/levels"
            levels.mkdir(parents=True)
            (levels / "first.scn.ron").write_text("(name: \"first\")\n")
            (root / "assets/menu.scn.ron").write_text("(name: \"menu\")\n")
            scan = subprocess.check_output(
                ["bash", SCRIPTS / "asset-scan.sh", "--root", root], text=True,
            )
            content = subprocess.check_output(
                ["bash", SCRIPTS / "content-count.sh", "--root", root, "found", "--files"], text=True,
            )
        self.assertIn("scanned\t2", scan)
        self.assertIn("check\torphans\tnot_run", scan)
        self.assertIn("found\tlevels\t1", content)
        self.assertIn("FILE\tlevels\tassets/levels/first.scn.ron", content)
        self.assertNotIn("menu.scn.ron", content)
