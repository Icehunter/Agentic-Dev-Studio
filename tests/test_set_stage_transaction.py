import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / ".claude" / "scripts" / "set-stage.sh"
OLD_YAML = b"project:\n  stage: 'Concept' # keep this\n"


class StageTransactionTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.config = self.root / "project.yaml"
        self.config.write_bytes(OLD_YAML)
        self.mirror = self.root / "production" / "stage.txt"
        self.mirror.parent.mkdir()
        self.mirror.write_bytes(b"Concept")

    def write_stage(self, env=None):
        return subprocess.run(
            ["bash", SCRIPT, "Production", "--root", self.root],
            capture_output=True, text=True, env=env,
        )

    def assert_clean(self):
        self.assertEqual(list(self.root.rglob(".ccgs-stage-*")), [])

    def test_success_preserves_yaml_style_and_stage_symlink(self):
        referent = self.root / "legacy-stage"
        self.mirror.rename(referent)
        self.mirror.symlink_to(referent)
        result = self.write_stage()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.config.read_bytes(), OLD_YAML.replace(b"Concept", b"Production"))
        self.assertEqual(referent.read_bytes(), b"Production")
        self.assertTrue(self.mirror.is_symlink())
        self.assertEqual(
            result.stdout.splitlines(),
            ["project.yaml\treplaced\t2", "stage.txt\twritten\t-",
             "stage_yaml\tProduction\tproject.yaml",
             "stage_txt\tProduction\tproduction/stage.txt"],
        )
        self.assert_clean()

    def test_success_creates_dangling_mirror_referent(self):
        self.mirror.unlink()
        self.mirror.symlink_to("../legacy-stage")
        result = self.write_stage()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.mirror.is_symlink())
        self.assertEqual((self.root / "legacy-stage").read_bytes(), b"Production")
        self.assert_clean()

    def test_mirror_directory_leaves_yaml_unchanged(self):
        self.mirror.unlink()
        self.mirror.mkdir()
        result = self.write_stage()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.config.read_bytes(), OLD_YAML)
        self.assertTrue(self.mirror.is_dir())
        self.assert_clean()

    def test_partial_yaml_write_restores_both_files(self):
        self.assert_rollback_with_partial_yaml_write(mirror_exists=True)

    def test_partial_yaml_write_removes_new_mirror(self):
        self.assert_rollback_with_partial_yaml_write(mirror_exists=False)

    def test_partial_yaml_write_restores_dangling_mirror_link(self):
        self.assert_rollback_with_partial_yaml_write(mirror_exists=False, dangling=True)

    def assert_rollback_with_partial_yaml_write(self, *, mirror_exists, dangling=False):
        if not mirror_exists:
            self.mirror.unlink()
        if dangling:
            self.mirror.symlink_to("../legacy-stage")
        shim = self.root / "cat"
        shim.write_text(
            '#!/usr/bin/env bash\n'
            'if [ "$#" = 1 ] && [[ "$1" == ./.ccgs-stage-* ]] && '
            '"$STAGE_REAL_CAT" "$1" | grep -q "Production"; then\n'
            '  if [ "$(cat production/stage.txt)" = Production ]; then\n'
            '    printf "partial write"\n'
            '    exit 1\n'
            '  fi\n'
            'fi\n'
            'exec "$STAGE_REAL_CAT" "$@"\n'
        )
        shim.chmod(0o755)
        result = self.write_stage({
            **os.environ,
            "PATH": f"{self.root}{os.pathsep}{os.environ['PATH']}",
            "STAGE_REAL_CAT": shutil.which("cat"),
        })
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("could not write project.yaml", result.stderr)
        self.assertEqual(self.config.read_bytes(), OLD_YAML)
        if mirror_exists:
            self.assertEqual(self.mirror.read_bytes(), b"Concept")
        else:
            self.assertFalse(self.mirror.exists())
        if dangling:
            self.assertTrue(self.mirror.is_symlink())
            self.assertFalse((self.root / "legacy-stage").exists())
        self.assert_clean()
