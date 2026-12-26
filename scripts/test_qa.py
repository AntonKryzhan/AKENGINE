"""Negative integration checks for the DLM release gate. Run against a built QA bundle."""
import argparse
import contextlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import qa_dlm as qa


class Checks(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory(prefix="AK QA ")
        self.addCleanup(work.cleanup)
        self.work = Path(work.name)

    def invoke(self, *extra, folder=None):
        output = self.work / "logs"
        args = [str(Path(qa.__file__)), "--bin", str(folder or settings.bin), "--dlm", settings.dlm,
                "--lib", str(settings.lib), "--report-dir", str(output), *map(str, extra)]
        with patch.object(sys, "argv", args), contextlib.redirect_stdout(io.StringIO()), \
                contextlib.redirect_stderr(io.StringIO()):
            code = qa.main()
        path, = list(output.glob("*/*/report.json"))
        report = json.loads(path.read_text(encoding="utf-8"))
        self.assertNotEqual(code, 0)
        self.assertNotEqual(report["status"], "passed")
        self.assertEqual(len(report["tests"]), report["counts"]["planned"])
        return code, report

    def test_missing_required_probe(self):
        # Never rename or delete anything in the operator's installation.
        copy = self.work / "partial"
        copy.mkdir()
        ext = ".exe" if os.name == "nt" else ""
        for name in ("ak_editor", "ak_player", "ak_scriptprobe"):
            shutil.copy2(settings.bin / (name + ext), copy)
        for file in settings.bin.glob("test.akdlm*"):
            shutil.copy2(file, copy)
        code, report = self.invoke(folder=copy)
        self.assertEqual(code, 1)
        self.assertIn("ak_workspaceprobe", report["error"])
        self.assertEqual(report["counts"]["executed"], 0)

    def test_invalid_scene_reaches_both_hosts(self):
        scene = self.work / "broken.akscene"
        scene.write_bytes(b'AKSCENE 9999\nname "Broken"\n')
        code, report = self.invoke("--scene", scene)
        self.assertEqual(code, 1)
        for key in ("editor", "player"):
            row, = [r for r in report["tests"] if r["name"] == key]
            self.assertEqual(row["status"], "failed")
            self.assertNotEqual(row["exit"], 0)
            # Windows TEMP can spell the same directory as RUNNER~1 or
            # runneradmin. The first argument must identify this exact file.
            self.assertTrue(scene.samefile(row["command"][1]), row["command"])

    def test_failing_child_is_not_skipped(self):
        case = [sys.executable, "-c", "import sys; print('negative-test'); sys.exit(9)"]
        with patch.object(qa, "plan", return_value={"failure": case}):
            code, report = self.invoke()
        self.assertEqual(code, 1)
        self.assertEqual(report["counts"]["executed"], 1)
        self.assertEqual(report["counts"]["failed"], 1)
        self.assertEqual(report["tests"][0]["exit"], 9)
        self.assertIn("negative-test", report["tests"][0]["reason"])

    def test_cpu_vulkan_cannot_pass_hardware(self):
        denied = [sys.executable, "-c", "import sys; print('CPU Vulkan adapter'); sys.exit(77)"]
        with patch.object(qa, "plan", return_value={"adapter": denied, "vulkan": denied}):
            code, report = self.invoke("--profile", "hardware")
        self.assertEqual(code, 2)
        self.assertEqual(report["counts"]["blocked"], 1)
        self.assertEqual(report["counts"]["skipped"], 1)

    def test_timeout(self):
        result = qa.execute("timeout", [sys.executable, "-c", "import time; time.sleep(20)"], self.work, 1)
        self.assertEqual(result["status"], "failed")
        self.assertIn("timed out", result["reason"])

    def test_quick_is_subset_of_full(self):
        def commands(profile):
            return qa.plan(profile, settings.bin, qa.DEFAULT_SCENE, settings.dlm, settings.lib)
        quick, full = commands("quick"), commands("full")
        self.assertTrue(quick and len(quick) < len(full))
        self.assertEqual(quick, {name: full[name] for name in quick})
        self.assertIn("--asset-cards", quick["asset-cards"])
        self.assertIn("--hardware", commands("hardware")["adapter"])
        suites = {path for cmd in full.values() for path in cmd if isinstance(path, Path)}
        external = qa.TOOLS / "workspaceprobe/test_mapmagic.py"
        self.assertFalse(set(qa.TOOLS.glob("*probe/test_*.py")) - {external} - suites)

    def test_documented_commands_in_ci(self):
        readme = (qa.ROOT / "README.md").read_text(encoding="utf-8")
        workflow = (qa.ROOT / ".github/workflows/ak-win64.yml").read_text(encoding="utf-8")
        for profile in ("quick", "full"):
            cmd = f'python scripts/qa_dlm.py --profile {profile} --bin build/cmake/Win64 --lib "$env:DLM_HOME\\lib"'
            self.assertIn(cmd, readme)
            self.assertIn(cmd, workflow)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", type=Path, default=qa.ROOT / "build/Win64")
    parser.add_argument("--dlm", default="dlm")
    parser.add_argument("--lib", type=Path, required=True)
    settings = parser.parse_args()
    unittest.main(argv=[sys.argv[0]], verbosity=2)
