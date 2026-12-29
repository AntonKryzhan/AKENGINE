"""R01 regression tests. All destructive operations run in private temporary directories."""
import argparse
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

import ak_sdk
import asset_codecs
import build_scripts
import build_win64

ROOT = ak_sdk.ROOT


class SdkTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="AK тест ")
        self.addCleanup(temp.cleanup)
        self.temp = Path(temp.name)
        self.lib = self.temp / "lib"
        shutil.copytree(sdk, self.lib)
        self.output = self.temp / "Out"
        self.output.mkdir()
        self.previous = {name: ("keep " + name).encode() for name in (
            "ak_editor.exe", "ak_player.exe", "test.akdlm", "build.json")}
        for name, value in self.previous.items():
            (self.output / name).write_bytes(value)

    def intact(self):
        for name, value in self.previous.items():
            self.assertEqual(value, (self.output / name).read_bytes(), name)

    def rejected(self, *args, env=None):
        report = self.temp / "failed.json"
        report.unlink(missing_ok=True)
        cmd = [sys.executable, ROOT / "scripts/build_win64.py", "--dlm", dlm, "--lib", self.lib,
               "--output", self.output, "--cc", cc, "--report", report, *args]
        proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=90,
                              env={**os.environ, "PYTHONUTF8": "1", **(env or {})})
        self.assertNotEqual(proc.returncode, 0)
        self.assertTrue(report.is_file(), proc.stdout[-2000:])
        data = json.loads(report.read_text(encoding="utf-8"))
        self.assertEqual(data["status"], "failed")
        self.assertFalse(any("--c-only" in command["argv"] for command in data["commands"]))
        self.intact()
        return data["error"]

    def test_incomplete_sdk_explicit_lib_wins(self):
        files = ("native_os", "native_font", "native_library")
        for group in [*[(x,) for x in files], files]:
            with self.subTest(missing=group):
                for name in group:
                    (self.lib / "std" / (name + ".dlm")).unlink()
                log = self.rejected(env={"DLM_HOME": str(sdk.parent), "DLM_PATH": str(sdk)})
                for name in files:
                    self.assertEqual(f"std/{name}.dlm" in log, name in group)
                self.assertIn("imported by", log)
                for name in group:
                    shutil.copyfile(sdk / "std" / (name + ".dlm"), self.lib / "std" / (name + ".dlm"))

    def test_transitive_imports_cycles_and_comments(self):
        project = self.temp / "Project"
        (project / "game").mkdir(parents=True)
        entry = project / "game/start.dlm"
        entry.write_text('module game.start\nimport game.part\n// import std.comment\n'
                         '/* import std.hidden */\n"import std.string"\n', encoding="utf-8")
        part = project / "game/part.dlm"
        part.write_text("module game.part\nimport game.start\nimport std.json\n", encoding="utf-8")
        graph = ak_sdk.dependencies([entry], self.lib, project)
        self.assertEqual(set(graph), {"game.start", "game.part", "std.json", "std.native_binary"})
        (self.lib / "std/native_binary.dlm").unlink()
        with self.assertRaisesRegex(ValueError, r"std\.native_binary .*json.dlm:2"):
            ak_sdk.dependencies([entry], self.lib, project)

    def test_target_isolation(self):
        (self.lib / "std/native_font.dlm").unlink()
        graph = ak_sdk.dependencies([ROOT / "tools/assetc/dlm/assetc.dlm"], self.lib)
        self.assertNotIn("std.native_font", graph)

    def test_module_builder_rejects_broken_import(self):
        project = self.temp / "Scripts"
        project.mkdir()
        shutil.copytree(ROOT / "tools/scriptprobe/game", project / "game")
        path = project / "game/logic.dlm"
        path.write_text(path.read_text(encoding="utf-8") + "\nimport game.missing\n", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "game.missing"):
            build_scripts.build(project, self.output / "test.akdlm", dlm, self.lib, windows_cc=cc)
        self.intact()

    def test_missing_tools(self):
        for flag in ("--windres", "--objdump"):
            with self.subTest(flag=flag):
                name = str(self.temp / ("absent" + flag + ".exe"))
                self.assertIn(name, self.rejected(flag, name))

    def test_wrong_crt(self):
        (self.temp / "_mingw.h").write_text("#undef _UCRT\n", encoding="ascii")
        log = self.rejected(env={"C_INCLUDE_PATH": str(self.temp)})
        self.assertIn("Use an x86_64 MinGW-w64 UCRT compiler", log)

    def test_lib_content_changed(self):
        with (self.lib / "std/native_font.dlm").open("a", encoding="utf-8") as f:
            f.write("// unpinned change\n")
        self.assertIn("lib_sha256", self.rejected("--locked"))

    def test_abi_mismatch(self):
        records = ak_sdk.abi_digests()
        ak_sdk.compare_abi(records, "records")
        with patch.object(ak_sdk, "MODULES", self.temp):
            (self.temp / "ak").mkdir()
            text = (ROOT / "engine/dlm/ak/script_api.dlm").read_text(encoding="utf-8")
            (self.temp / "ak/script_api.dlm").write_text(text.replace("version=1", "version=3"), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "Incompatible script ABI .*AkScriptContext"):
                ak_sdk.compare_abi(ak_sdk.abi_digests(), "records")
        layout = json.loads(ak_sdk.LOCK.read_text(encoding="utf-8"))["layouts"]
        del layout["AkScriptWorld"]
        with self.assertRaisesRegex(ValueError, "AkScriptWorld"):
            ak_sdk.compare_abi(layout, "layouts")

    def test_script_manifest_integrity(self):
        path = self.output / "test.akdlm"
        path.write_bytes(b"AKDLM 1 ../bad-path\n")
        with self.assertRaisesRegex(ValueError, "Invalid script manifest"):
            build_win64.verify_script(self.output, "objdump", "ak_script_v1")
        path.write_bytes(b"AKDLM 1 1234567890abcdef\n")
        (self.output / "test.akdlm.1234567890abcdef.dll").write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "digest mismatch"):
            build_win64.verify_script(self.output, "objdump", "ak_script_v1")

    def test_codec_retry_limit_and_permanent_errors(self):
        def error(code):
            return asset_codecs.HTTPError("https://example.invalid", code, "test", {}, None)
        with patch.object(asset_codecs.time, "sleep") as pause, patch.object(asset_codecs, "urlopen") as fetch:
            fetch.side_effect = [error(503), error(429), io.BytesIO(b"ok")]
            self.assertEqual(asset_codecs.download("test"), b"ok")
            self.assertEqual(pause.call_count, 2)
            fetch.side_effect = error(404)
            with self.assertRaises(asset_codecs.HTTPError):
                asset_codecs.download("test")
            self.assertEqual(pause.call_count, 2)
            fetch.side_effect = error(503)
            with self.assertRaises(asset_codecs.HTTPError):
                asset_codecs.download("test")
            self.assertEqual(pause.call_count, 5)

    def test_corrupt_codec_in_offline_cache(self):
        cache = self.temp / "offline"
        cache.mkdir()
        (cache / "ufbx.c").write_bytes(b"bad")
        with patch.dict(os.environ, {"AK_CODEC_DIR": str(cache)}):
            with self.assertRaisesRegex(ValueError, "Unexpected asset codec source"):
                asset_codecs.sources(self.temp)

    def test_unicode_pe_paths_use_working_directory(self):
        folder = self.temp / "Проверка с пробелами"
        folder.mkdir()
        target = folder / "ak_player.exe"
        target.write_bytes(b"test")
        with patch.object(subprocess, "check_output",
                          return_value="file format pei-x86-64\nDLL Name: ucrtbase.dll\n") as dump:
            build_win64.verify(target, "objdump")
        self.assertEqual(dump.call_args.args[0], ["objdump", "-p", "ak_player.exe"])
        self.assertEqual(dump.call_args.kwargs["cwd"], folder)

    def test_fidelityfx_stage_and_verify(self):
        staged = build_win64.fidelityfx_files(self.output, stage=True)
        self.assertEqual(set(staged), {"amd_fidelityfx_vk.dll", "AMD-FidelityFX-LICENSE.txt"})
        self.assertEqual(staged, build_win64.fidelityfx_files(self.output))
        for name in staged:
            target = self.output / name
            data = target.read_bytes()
            target.write_bytes(data[:-1] + bytes([data[-1] ^ 1]))
            with self.assertRaisesRegex(ValueError, "FidelityFX"):
                build_win64.fidelityfx_files(self.output)
            target.write_bytes(data)
        self.intact()

    def test_interrupted_publish(self):
        staging = self.output / "staging"
        staging.mkdir()
        names = ["new.dll", "ak_editor.exe", "ak_player.exe", "test.akdlm"]
        for name in names:
            (staging / name).write_bytes(b"next release")
        real = os.replace

        def interrupted(src, dst):
            if src == staging / "ak_player.exe":
                raise PermissionError("locked player")
            return real(src, dst)
        with patch.object(os, "replace", interrupted):
            with self.assertRaisesRegex(PermissionError, "locked player"):
                build_win64.publish(staging, self.output, names)
        self.intact()
        self.assertFalse((self.output / "new.dll").exists())

    def test_reproduction_rejects_changed_pe(self):
        report = self.temp / "reference.json"
        data = {"status": "passed", "mode": "build", "sdk": {}, "tools": {},
                "artifacts": {"ak_editor.exe": {"sha256": "a"}}}
        ak_sdk.save(report, data)
        data["artifacts"]["ak_editor.exe"]["sha256"] = "b"
        with self.assertRaisesRegex(ValueError, "ak_editor.exe"):
            build_win64.compare(report, data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--lib", type=Path)
    parser.add_argument("--dlm", default="dlm")
    parser.add_argument("--cc", default="gcc" if os.name == "nt" else "x86_64-w64-mingw32ucrt-gcc")
    opts = parser.parse_args()
    dlm = ak_sdk.executable(opts.dlm)
    sdk = ak_sdk.library(dlm, opts.lib)
    cc = ak_sdk.executable(opts.cc)
    unittest.main(argv=[sys.argv[0]], verbosity=2)
