"""Run required AKENGINE tests, collecting independent logs, frames and input hashes."""
import argparse
import os
from pathlib import Path
import platform
import re
import struct
import subprocess
import sys
import tempfile
import time

import ak_sdk

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools"
DEFAULT_SCENE = TOOLS / "scriptprobe/Smoke.akscene"


def frame_info(path):
    data = path.read_bytes()
    if len(data) < 54 or data[:2] != b"BM":
        raise ValueError(f"{path.name}: missing BMP header")
    size, offset, dib, width, height, planes, bits, compression = struct.unpack_from("<I4xIIiiHHI", data, 2)
    if (size != len(data) or offset < 14 + dib or dib < 40 or width <= 0 or height == 0 or
            planes != 1 or bits != 32 or compression or offset + width * abs(height) * 4 > size):
        raise ValueError(f"{path.name}: invalid frame size or format")
    pixels = memoryview(data)[offset:offset + width * abs(height) * 4].cast("I")
    if all(pixel & 0xffffff == pixels[0] & 0xffffff for pixel in pixels):
        raise ValueError(f"{path.name}: frame is a single color")
    return {"width": width, "height": abs(height), "sha256": ak_sdk.file_hash(path)}


def plan(profile, folder, scene, compiler, lib):
    def exe(name):
        return folder / ("ak_" + name + (".exe" if os.name == "nt" else ""))

    editor, player, workspace = exe("editor"), exe("player"), exe("workspaceprobe")
    py = [sys.executable, "-B"]
    renderers = {name: [*py, TOOLS / f"{directory}probe/test_{name}.py", editor, player]
                 for name, directory in (("gpu", "gpu"), ("jobs", "jobs"), ("profile", "profile"),
                                         ("shadows", "shadow"), ("vt", "vt"), ("ui", "ui"),
                                         ("vfx", "vfx"), ("coast", "workspace"))}
    if profile == "hardware":
        cases = {"adapter": [workspace, "--hardware"]}
        for mode in ("vulkan", "studio-next-vulkan", "gizmos-vulkan", "land-vulkan", "texgen-vulkan"):
            cases[mode] = [workspace, "--" + mode]
        cases["player-vulkan"] = [player, scene, "--headless", "--renderer", "vulkan-deferred",
                                  "--ticks", "2", "--render", "frame.bmp"]
        cases.update({name: [*command, "--vulkan"] for name, command in renderers.items()})
        return cases
    sdk = ["--dlm", compiler, "--lib", lib]
    cases = {
        "editor": [editor, scene, "--headless", "--render", "frame.bmp"],
        "player": [player, scene, "--headless", "--ticks", "2", "--render", "frame.bmp", "--save", "state.akscene"],
        "asset-cards": [workspace, "--asset-cards"],
        "scripts": [*py, TOOLS / "scriptprobe/test_scripts.py", "--editor", editor, "--player", player,
                    "--probe", exe("scriptprobe"), "--prebuilt", folder / "test.akdlm", *sdk],
    }
    if os.name == "nt":
        cases["scripts"].extend(["--windows-cc", "gcc"])
    if profile == "full":
        cases.update({
            "workspace": [workspace],
            "workspace-hosts": [*py, TOOLS / "workspaceprobe/test_workspace.py", editor, player, workspace],
            "play": [*py, TOOLS / "playprobe/test_play.py", editor, player, "--probe", exe("playprobe"), *sdk],
            "publish": [*py, TOOLS / "publishprobe/test_publish.py", editor, player, *sdk],
            "flow": [*py, TOOLS / "flowprobe/test_flow.py", editor, player, *sdk],
            "ai": [*py, TOOLS / "aiprobe/test_ai.py", editor, player],
            "media": [*py, TOOLS / "mediaprobe/test_media.py", editor, player],
            "s10": [*py, "-X", "utf8", TOOLS / "s10probe/test_s10.py"],
            "texgen": [*py, TOOLS / "workspaceprobe/test_texgen.py", editor, player, "--import"],
            **renderers,
        })
    return cases


def inputs(cases, lib, profile):
    files = {arg for cmd in cases.values() for arg in cmd if isinstance(arg, Path) and arg != lib}
    missing = [str(path) for path in sorted(files) if not path.is_file()]
    if missing:
        raise ValueError("Missing required files: " + ", ".join(missing))
    hashes = {str(path): ak_sdk.file_hash(path) for path in sorted(files)}
    if profile != "hardware":
        if not (lib / "std").is_dir():
            raise ValueError(f"Missing DLM standard library: {lib}")
        hashes[str(lib)] = ak_sdk.tree_hash(lib)
        for manifest in (p for p in files if p.suffix == ".akdlm"):
            match = re.fullmatch(rb"AKDLM 1 ([0-9a-f]{16})\r?\n", manifest.read_bytes())
            if not match:
                raise ValueError(f"Invalid manifest: {manifest}")
            tag = match[1].decode("ascii")
            module = Path(str(manifest) + "." + tag + (".dll" if os.name == "nt" else ".so"))
            hashes[str(module)] = ak_sdk.file_hash(module)
            if hashes[str(module)][:16] != tag:
                raise ValueError(f"Wrong module digest: {module}")
    return hashes


def execute(name, command, folder, timeout):
    work = folder / name
    work.mkdir()
    log = work / "run.log"
    case = {"name": name, "command": list(map(str, command)), "log": str(log.relative_to(folder)),
            "status": "failed", "executed": False}
    started = time.monotonic()
    try:
        # Keep each probe's relative paths and per-user settings in its own workspace.
        home = work / "user"
        home.mkdir()
        env = {**os.environ, "PYTHONUTF8": "1", "PYTHONDONTWRITEBYTECODE": "1",
               "LOCALAPPDATA": str(home), "APPDATA": str(home), "XDG_DATA_HOME": str(home),
               "XDG_CONFIG_HOME": str(home)}
        env.pop("PYTHONOPTIMIZE", None)
        if os.name == "nt" and name == "texgen":
            # The isolated graph worker writes its own AKEditor log in %TEMP%.
            diagnostics = work / "temp"
            diagnostics.mkdir()
            env.update(TEMP=str(diagnostics), TMP=str(diagnostics))
        with log.open("wb") as stream:
            proc = subprocess.Popen(command, cwd=work, stdout=stream, stderr=subprocess.STDOUT,
                                    env=env, start_new_session=os.name != "nt")
            case["executed"] = True
            try:
                code = proc.wait(timeout)
            except subprocess.TimeoutExpired:
                if os.name == "nt":
                    subprocess.run(["taskkill", "/T", "/F", "/PID", str(proc.pid)],
                                   stdout=stream, stderr=subprocess.STDOUT, timeout=30)
                else:
                    import signal
                    os.killpg(proc.pid, signal.SIGKILL)
                proc.kill()
                proc.wait()
                raise
        case["exit"] = code
        if code:
            detail = log.read_bytes()[-900:].decode("utf-8", "replace").strip()
            if os.name == "nt" and name == "texgen":
                journals = sorted(diagnostics.glob("AKEditor-*.log"), key=lambda f: f.stat().st_mtime_ns)
                for journal in journals[-2:]:
                    detail += "\n" + journal.name + "\n" + journal.read_bytes()[-1200:].decode("utf-8", "replace")
            if name == "adapter" and code == 77:
                case.update(status="blocked", reason=detail or "No usable hardware Vulkan device")
                return case
            raise ValueError(f"exit {code}: {detail or command[0]}")
        if name == "adapter":
            adapter = log.read_text(encoding="utf-8", errors="replace").strip()
            if not adapter.startswith("Vulkan hardware: "):
                raise ValueError("Workspace probe did not identify a hardware adapter")
            case["adapter"] = adapter
        if "--render" in command:
            case["frame"] = frame_info(work / "frame.bmp")
        if "--save" in command:
            state = work / "state.akscene"
            if not state.read_bytes().startswith(b"AKSCENE "):
                raise ValueError("Player did not serialize a scene")
            case["state_sha256"] = ak_sdk.file_hash(state)
        case["status"] = "passed"
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        case["reason"] = str(error)
    finally:
        case["seconds"] = round(time.monotonic() - started, 3)
    return case


def save_report(directory, report):
    cases = report["tests"]
    counts = {key: sum(test["status"] == key for test in cases)
              for key in ("passed", "failed", "blocked", "skipped")}
    counts.update(planned=len(cases), executed=sum(test["executed"] for test in cases))
    report["counts"] = counts
    ak_sdk.save(directory / "report.json", report)
    return counts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", choices=["quick", "full", "hardware"], default="quick")
    parser.add_argument("--bin", default=ROOT / "build/Win64", type=Path)
    parser.add_argument("--report-dir", default=ROOT / "build/qa", type=Path)
    parser.add_argument("--scene", type=Path, default=DEFAULT_SCENE)
    parser.add_argument("--dlm", default="dlm")
    parser.add_argument("--lib", type=Path)
    parser.add_argument("--timeout", type=int, default=600)
    parser.add_argument("--build", action="store_true", help="Build a fresh locked Win64 QA bundle first")
    args = parser.parse_args()
    if args.timeout <= 0:
        parser.error("--timeout must be positive")
    revision = ak_sdk.git_revision(ROOT)
    base = args.report_dir.resolve() / (revision or "unversioned")
    base.mkdir(parents=True, exist_ok=True)
    directory = Path(tempfile.mkdtemp(prefix=args.profile + "-", dir=base))
    print("QA report", directory / "report.json", flush=True)
    report = {"revision": revision, "profile": args.profile, "host": platform.platform(),
              "python": platform.python_version(), "timeout": args.timeout, "status": "running",
              "options": sys.argv[1:], "tests": []}
    binaries, scene = args.bin.resolve(), args.scene.resolve()
    cases = plan(args.profile, binaries, scene, args.dlm, args.lib)
    report["tests"] = [{"name": name, "executed": False, "status": "skipped"} for name in cases]
    save_report(directory, report)
    try:
        if os.name != "nt":
            import resource
            soft, hard = resource.getrlimit(resource.RLIMIT_STACK)
            if 0 <= soft < 67108864:
                resource.setrlimit(resource.RLIMIT_STACK, (67108864, hard))
        compiler, lib = None, None
        if args.build or args.profile != "hardware":
            compiler = ak_sdk.executable(args.dlm)
            lib = ak_sdk.library(compiler, args.lib)
        if args.build:
            if os.name != "nt":
                raise ValueError("--build runs Win64 executables and needs a Windows host")
            build = [sys.executable, ROOT / "scripts/build_win64.py", "--locked", "--qa",
                     "--dlm", compiler, "--lib", lib, "--output", binaries, "--report", directory / "build.json"]
            report["build"] = execute("build", build, directory, max(3600, args.timeout))
            if report["build"]["status"] != "passed":
                raise ValueError("Win64 build failed: " + report["build"]["reason"])
        cases = plan(args.profile, binaries, scene, compiler, lib)
        report["sha256"] = inputs(cases, lib, args.profile)
        for i, (name, command) in enumerate(cases.items()):
            result = execute(name, command, directory, args.timeout)
            report["tests"][i] = result
            print(name, result["status"], result.get("reason", ""), flush=True)
            save_report(directory, report)
            if name == "adapter" and result["status"] != "passed":
                break
        if report["sha256"] != inputs(cases, lib, args.profile):
            raise ValueError("One or more test inputs changed during execution")
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        report["error"] = str(error)
        print(report["error"], file=sys.stderr)
    counts = save_report(directory, report)
    failed = "error" in report or counts["failed"] or not cases
    report["status"] = ("failed" if failed else "blocked" if counts["blocked"] else
                        "failed" if counts["skipped"] else "passed")
    save_report(directory, report)
    print(report["status"], counts, flush=True)
    return {"passed": 0, "failed": 1, "blocked": 2}[report["status"]]


if __name__ == "__main__":
    sys.exit(main())
