"""Unit tests of timing and parity checks. End-to-end test: s10.py --smoke."""
from pathlib import Path
import tempfile
import unittest
import zipfile

import s10
import run_s10


def fixture():
    rows = []
    for i, stamp in enumerate([80, 100, 110, 9000], 1):
        row = dict.fromkeys(s10.COUNTERS, 0)
        row.update(kind="frame", id=i, endNs=stamp, gpuStatus="measured", gpuNs=10,
                   cpuNs=7, cpu={"Scene preparation": 5, "GPU wait": 2}, gpu={"Cull + VFX": 10},
                   qualityStep=0, qualityTargetNs=0, vkAllocated=21, vkDeviceLocal=20, visibilityPath=3,
                   vkVendorId=8, vkDeviceType=2, vkDeviceId=1, vkDriverVersion=42, fenceWaitNs=0,
                   workers=4, renderJobs=3, renderItems=4,
                   gpuInstances=1, lod0=1, nonemptyDraws=1, indirectCommands=1, visibleTriangles=12,
                   readbackBytes=104 if i == 4 else 0, upload=20)
        rows.append(row)
    return {"version": 1, "samples": rows, "summary": {
        "frames": 4, "gpuSamples": 4, "gpuMissed": 0, "failures": 0, "vkPeak": 22,
    }}


class Comparison(unittest.TestCase):
    def test_clock_excludes_warmup_and_final_download(self):
        row = s10.analyze(fixture(), "subgroup", 1, 2)
        self.assertEqual(row["warm"]["frameNs"], {"p50": 10, "p95": 20, "p99": 20})
        self.assertEqual(row["warm"]["scenePreparationNs"]["p50"], 5)
        self.assertEqual(row["warm"]["readbackBytes"]["p99"], 0)
        self.assertEqual(row["capturedReadbackBytes"], 104)

    def test_reject_bad_measurements_before_comparison(self):
        for key, value in (("gpuStatus", "missing"), ("gpuNs", None), ("endNs", 79),
                           ("visibilityPath", 2), ("qualityStep", 1), ("vkDeviceId", 2)):
            with self.subTest(key=key), self.assertRaises(ValueError):
                profile = fixture()
                profile["samples"][1][key] = value
                s10.analyze(profile, "subgroup", 1, 2)
        with self.assertRaises(ValueError):
            s10.analyze(fixture(), "subgroup", 1, 3)

    def test_work_and_camera_parity(self):
        ref = s10.analyze(fixture(), "subgroup", 1, 2)
        ref.update(mode="reference", sceneSha256="a", settingsSha256="b", imageSha256="c")
        for field in ("sceneSha256", "settingsSha256", "imageSha256", "qualityStep"):
            with self.subTest(field=field), self.assertRaises(ValueError):
                s10.same_work(ref, {**ref, field: "changed"})
        with self.assertRaisesRegex(ValueError, "lod0"):
            s10.same_work(ref, {**ref, "counters": {**ref["counters"], "lod0": 0}})

    def test_grove_camera_only(self):
        with tempfile.TemporaryDirectory() as root:
            game = Path(root)
            (game / "Scenes").mkdir()
            path = game / "Scenes/Alderwater.akscene"
            data = 'AKSCENE 36\npost 0 1 2\nentity 1 1 "View" 0 5 0 0 0 0 1 1 1\ncamera 1 1 40 0.045 2700 1\n'
            path.write_text(data)
            scene, camera = s10.fixed_view(game, "Grove", game)
            self.assertEqual(path.read_text(), data)
            self.assertIn("-8 12 74 -6", camera[0])
            self.assertEqual(scene.read_text(), data.replace("0 5 0 0", "-8 12 74 -6"))

    def test_fast_median_alone_cannot_pass(self):
        def run(mode, median, tail):
            return {"mode": mode, "warm": {"frameNs": {"p50": median, "p95": tail, "p99": tail}}}
        runs = [run("reference", 10, 12), run("cpu", 6, 13), run("shared", 8, 11)]
        modes = ["reference", "cpu", "shared"]
        self.assertFalse(s10.compare(runs, modes)["shared"]["consistentWin"])
        report = s10.compare(runs * 3, modes)
        self.assertFalse(report["cpu"]["consistentWin"])
        self.assertTrue(report["shared"]["consistentWin"])

    def test_counted_draws_and_upload_telemetry(self):
        profile = fixture()
        for r in profile["samples"]:
            r.update(waveVisibility=1, indirectCalls=1, countedSlots=1, countedCalls=1, packetSavedBytes=100)
        result = s10.analyze(profile, "subgroup", 1, 2)
        self.assertEqual(result["fx"]["countedSlots"], 1)
        self.assertEqual(result["warm"]["packetSavedBytes"]["p95"], 100)
        for key, value in (("countedSlots", 0), ("countedCalls", 2), ("waveVisibility", 3)):
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, "accounting"):
                profile["samples"][0][key] = value
                try:
                    s10.analyze(profile, "subgroup", 1, 2)
                finally:
                    profile["samples"][0][key] = 1

    def test_selected_adapter_and_discrete_gpu_gate(self):
        adapter = dict(vkDeviceType=2, vkDeviceId=0xABCD, vkVendorId=0x10de)
        info = run_s10.identify(adapter, "0x111110DE, RTX 3090, 578.0, 24576\n"
                                        "0xABCD10DE, NVIDIA GeForce RTX 4060, 590.0, 8192\n")
        self.assertEqual(info["memoryMiB"], "8192")
        run_s10.validate_device(adapter, info)
        for device, name in ((2, "RTX 3090"), (4, "RTX 4060")):
            with self.assertRaises(ValueError):
                run_s10.validate_device({**adapter, "vkDeviceType": device}, {"name": name})

    def test_diagnostic_archive_is_scoped_and_keeps_mismatching_images(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp) / "S10"
            for mode, bmp in (("stock", b"A"), ("cpu", b"A"), ("shared", b"B")):
                run = folder / "Full" / "Oak" / ("01-" + mode)
                (run / "user").mkdir(parents=True)
                (run / "user/save.txt").write_text("Private")
                (run / "view.bmp").write_bytes(bmp)
                (run / "log.txt").write_text(mode)
            with zipfile.ZipFile(run_s10.archive(folder)) as z:
                self.assertIsNone(z.testzip())
                self.assertEqual(len(z.namelist()), 5)
                self.assertEqual({z.read(k) for k in z.namelist() if k.endswith(".bmp")}, {b"A", b"B"})
                self.assertFalse(any("user" in k for k in z.namelist()))

    def test_missing_player_produces_failure_report(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            folder = root / "S10"
            folder.mkdir()
            self.assertEqual(run_s10.run_pack(root, folder, True, root), 1)
            with zipfile.ZipFile(root / "S10.zip") as z:
                self.assertIn("ak_player.exe", z.read("summary.txt").decode())


if __name__ == "__main__":
    unittest.main()
