"""Build the standalone DLM editor and player with a single MinGW-w64 UCRT toolchain."""
import argparse
import ak_sdk
import asset_codecs
import build_scripts
import json
import platform
import sys
import time
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PROGRAMS = {"ak_editor": "editor/dlm/editor.dlm", "ak_player": "runtime/dlm/player.dlm"}
QA_PROGRAMS = {"ak_workspaceprobe": "tools/workspaceprobe/dlm/workspaceprobe.dlm",
               "ak_grainprobe": "tools/grainprobe/dlm/grainprobe.dlm",
               "ak_playprobe": "tools/playprobe/dlm/playprobe.dlm"}
LIBS = "user32 gdi32 shell32 ole32 ws2_32 bcrypt winmm uuid comdlg32 advapi32".split()


def verify(exe, objdump, abi=None):
    pe = subprocess.check_output([objdump, "-p", exe.name], cwd=exe.parent,
                                 env={**os.environ, "LC_ALL": "C"},
                                 text=True, errors="replace")
    imports = {dll.lower() for dll in re.findall(r"DLL Name:\s+(\S+)", pe)}
    invalid = sorted(dll for dll in imports if dll.startswith(("msvcr", "libgcc_s", "libwinpthread", "libstdc++")))
    if "file format pei-x86-64" not in pe or invalid or not any(
            dll == "ucrtbase.dll" or dll.startswith("api-ms-win-crt-") for dll in imports):
        raise ValueError(f"{exe.name} requires standalone Win64 UCRT, got {sorted(imports)}")
    dll = bool(re.search(r"^\s*DLL\s*$", pe, re.M))
    if dll != (abi is not None):
        raise ValueError(f"{exe.name}: expected {'a DLL' if abi else 'an executable'}")
    exports = sorted(set(re.findall(r"^\s*\[\s*\d+\].*?\b(ak_script_\w+)\s*$", pe, re.M)))
    if abi and exports != sorted([abi, "ak_script_debug_v1"]):
        raise ValueError(f"{exe.name}: expected script ABI {abi} and debug_v1, got {exports}")
    print(f"{exe.name} verified Win64 UCRT", flush=True)
    return {"sha256": ak_sdk.file_hash(exe), "bytes": exe.stat().st_size,
            "imports": sorted(imports), "exports": exports, "kind": "dll" if dll else "exe"}


def verify_script(folder, objdump, abi):
    manifest = folder / "test.akdlm"
    entry = re.fullmatch(rb"AKDLM 1 ([0-9a-f]{16})\r?\n", manifest.read_bytes())
    if not entry:
        raise ValueError(f"Invalid script manifest: {manifest}")
    tag = entry[1].decode("ascii")
    dll = folder / f"{manifest.name}.{tag}.dll"
    if ak_sdk.file_hash(dll)[:16] != tag:
        raise ValueError(f"Script digest mismatch: {dll}")
    return dll.name, verify(dll, objdump, abi)


def run(args, command, **options):
    before = time.monotonic()
    record = {"argv": [str(c) for c in command]}
    if options.get("cwd") is not None:
        record["cwd"] = str(options["cwd"])
    if hasattr(args, "report_data"):
        args.report_data["commands"].append(record)
    try:
        proc = subprocess.run(command, **options, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        record["exit"] = proc.returncode
        data = proc.stdout.decode("utf-8", "replace")
        if data:
            record["output"] = data[-32768:]
            print(data, end="", flush=True)
        if proc.returncode:
            raise ValueError(f"{command[0]} failed with exit code {proc.returncode}: {data[-1600:]}")
    except OSError as exc:
        record["error"] = str(exc)
        raise
    finally:
        record["seconds"] = round(time.monotonic() - before, 3)


def texgen_resources(args, folder):
    windres = args.windres or re.sub(r"gcc(\.exe)?$", r"windres\1", args.cc)
    shutil.copyfile(ROOT / "assets/TexGen.aktlib", folder / "catalog.bin")
    lines = ['461 RCDATA "catalog.bin"']
    if args.texgen_previews:
        shutil.copyfile(args.texgen_previews, folder / "previews.bin")
        lines.append('462 RCDATA "previews.bin"')
    first = getattr(args, "texgen_first", None)
    if first:
        shutil.copyfile(first, folder / "first.bin")
        lines.append('463 RCDATA "first.bin"')
    (folder / "texgen.rc").write_text("\n".join(lines) + "\n", encoding="ascii")
    run(args, [windres, "-i", "texgen.rc", "-O", "coff", "-o", "texgen.o"], cwd=folder)
    return "texgen.o"


def stage_native_sources(folder):
    # MinGW tools may decode argv in a legacy code page. Use the Unicode
    # working directory supplied by Python and only ASCII filenames in argv.
    # A stable spelling also keeps __FILE__ independent of the codec cache.
    _, cache, adapter, reader = asset_codecs.sources(folder)
    for path in (adapter, reader, cache / "ufbx.h", cache / "stb_image.h",
                 ROOT / "engine/dlm/native/editor_log.c"):
        shutil.copyfile(path, folder / path.name)
    for name, digest in asset_codecs.pinned_hashes().items():
        if ak_sdk.file_hash(folder / name) != digest:
            raise ValueError(f"Staged codec digest mismatch: {name}")
    return ["-I", ".", adapter.name, reader.name]


def build(args, folder, name):
    base = folder / name
    run(args, [args.dlm, "build", "--c-only", "--allow-unsafe", "--lib", ROOT / "engine/dlm",
                    "--lib", args.lib, "--target", "executable", ROOT / PROGRAMS[name], "-o", base])
    # DLM 0.152.1 keeps the innermost checked call in thread-local storage.
    # Only instrument the temporary C translation, retaining the normal unwind.
    diagnostic_flags = []
    if name == "ak_player":
        diagnostic_flags.append("-DAK_PLAYER_LOG")
    if name in ("ak_editor", "ak_workflows", "ak_player", "ak_scriptprobe"):
        translation = base.with_suffix(".c")
        source = translation.read_bytes()
        ak_sdk.compare_abi(ak_sdk.layout_digests(source), "layouts")
        marker = b"static _Noreturn void dn_fail(const char *s){dn_error_site=dn_current?dn_current->site:NULL;dn_error=s;dn_raise();}"
        if source.count(marker) == 1:
            hooks = (b"extern void ak_editor_dlm_failure(const char *,const char *);\n"
                     b"const char *ak_editor_dlm_site(void){return dn_current?dn_current->site:dn_error_site;}\n")
            translation.write_bytes(source.replace(marker, hooks + marker.replace(
                b"dn_raise();", b"ak_editor_dlm_failure(dn_error_site,s);dn_raise();")))
            diagnostic_flags.append("-DAK_DLM_SITES")
    resources = [texgen_resources(args, folder)] if name in ("ak_editor", "ak_workflows") else []
    if name in QA_PROGRAMS or name in ("ak_editor", "ak_workflows", "ak_worldprobe", "ak_player", "ak_scriptprobe"):
        resources.append("editor_log.c")
    optimization = "-O0" if name in QA_PROGRAMS else "-O2"
    run(args, [args.cc, "-std=gnu11", optimization, *diagnostic_flags, "-ffp-contract=off", "-fno-fast-math",
                    "-Wa,-mbig-obj", "-Wno-discarded-qualifiers", "-ffunction-sections", "-fdata-sections", "-static", "-s",
                    "-Wl,--gc-sections,--no-insert-timestamp,--stack,67108864", base.with_suffix(".c").name,
                    *args.codecs, *resources, "-o", base.with_suffix(".exe").name,
                    *["-l" + lib for lib in LIBS]], cwd=folder)
    return verify(base.with_suffix(".exe"), args.objdump)


def tool_info(path):
    version = subprocess.check_output([path, "--version"], env={**os.environ, "LC_ALL": "C"},
                                      encoding="utf-8", errors="replace", timeout=30)
    return {"path": str(path), "sha256": ak_sdk.file_hash(path), "version": version.splitlines()[0]}


def preflight(args, adapter):
    data = args.report_data
    args.dlm = ak_sdk.executable(args.dlm)
    args.lib = ak_sdk.library(args.dlm, args.lib)
    entries = [ROOT / f for f in PROGRAMS.values()]
    data["sdk"], paths = ak_sdk.inspect(args.dlm, args.lib, entries, args.script_project, adapter, args.locked)
    args.cc = ak_sdk.executable(args.cc)
    if not args.objdump:
        args.objdump = subprocess.check_output([args.cc, "-print-prog-name=objdump"], text=True).strip()
    if not args.windres:
        candidate = re.sub(r"gcc(?:-\d+)?(\.exe)?$", r"windres\1", str(args.cc), flags=re.I)
        args.windres = candidate if candidate != str(args.cc) and Path(candidate).is_file() else "windres"
    args.objdump = ak_sdk.executable(args.objdump)
    args.windres = ak_sdk.executable(args.windres)
    tools = data["tools"] = {name: tool_info(getattr(args, name)) for name in ("cc", "objdump", "windres")}
    target = subprocess.check_output([args.cc, "-dumpmachine"], text=True).strip()
    tools["cc"]["target"] = target
    if not re.fullmatch(r"x86_64-.*mingw32(?:ucrt)?", target):
        raise ValueError(f"Expected x86_64 MinGW-w64 UCRT, got {target}")
    run(args, [args.cc, "-E", "-x", "c", "-", "-o", os.devnull], input=b"""#include <_mingw.h>
#if !defined(_UCRT) || !defined(_WIN64) || !defined(__x86_64__)
#error Use an x86_64 MinGW-w64 UCRT compiler
#endif
""")
    tools["python"] = {"version": platform.python_version(), "sha256": ak_sdk.file_hash(sys.executable)}
    sdk = os.getenv("VULKAN_SDK")
    tools["vulkan"] = {"directory": sdk, "loader": "dynamic"}
    if sdk:
        for location in ("Include/vulkan/vulkan_core.h", "include/vulkan/vulkan_core.h"):
            header = Path(sdk) / location
            if header.is_file():
                text = header.read_text(encoding="utf-8")
                tools["vulkan"]["sha256"] = ak_sdk.file_hash(header)
                tools["vulkan"]["version_macros"] = re.findall(r"^#define VK_HEADER_VERSION.*$", text, re.M)
                break
    data["codecs"] = asset_codecs.pinned_hashes()
    for key in ("texgen_first", "texgen_previews"):
        path = getattr(args, key)
        if path:
            data[key] = ak_sdk.file_hash(path)
    data["inputs"] = {"builder": {name: ak_sdk.file_hash(ROOT / name) for name in (
                          "scripts/build_win64.py", "scripts/ak_sdk.py", "scripts/dlm_sdk.json",
                          "scripts/asset_codecs.py", "scripts/build_scripts.py", "engine/dlm/native/editor_log.c",
                          "engine/dlm/native/asset_codecs.c")},
                      "TexGen.aktlib": ak_sdk.file_hash(ROOT / "assets/TexGen.aktlib"),
                      "engine": ak_sdk.tree_hash(ROOT / "engine/dlm"),
                      "entry_points": {str(e.relative_to(ROOT).as_posix()): ak_sdk.file_hash(e) for e in entries}}
    if args.script_project:
        data["inputs"]["scripts"] = ak_sdk.tree_hash(args.script_project / "game")
    print(f"SDK ready: {len(paths)} DLM imports, {target}, UCRT", flush=True)


def publish(folder, output, names):
    # Install the manifest last. If any file is locked, restore the previous set.
    backup = folder / "previous"
    backup.mkdir()
    moved = []
    try:
        for name in names:
            dest = output / name
            for parent in dest.relative_to(output).parents:
                if parent != Path(".") and (output / parent).is_symlink():
                    raise ValueError(f"Refusing to publish through a directory symlink: {parent}")
            dest.parent.mkdir(parents=True, exist_ok=True)
            (backup / name).parent.mkdir(parents=True, exist_ok=True)
            if dest.is_symlink():
                raise ValueError(f"Refusing to overwrite an output symlink: {dest}")
            if dest.exists():
                if dest.is_file() and ak_sdk.file_hash(dest) == ak_sdk.file_hash(folder / name):
                    continue
                if not dest.is_file():
                    raise ValueError(f"Not a regular build output: {dest}")
                os.replace(dest, backup / name)
            moved.append(name)
            os.replace(folder / name, dest)
    except BaseException:
        for name in reversed(moved):
            if (backup / name).exists():
                os.replace(backup / name, output / name)
            else:
                (output / name).unlink(missing_ok=True)
        raise


def compare(reference, data):
    original = json.loads(reference.read_text(encoding="utf-8"))
    if original.get("status") != "passed" or original.get("mode") != "build":
        raise ValueError("Reference must describe a successful build")
    def stable(entry):
        return {key: value for key, value in entry.items() if key not in ("path", "directory", "lib", "executable")}
    changes = []
    for key in ("inputs", "codecs", "texgen_first", "texgen_previews"):
        if original.get(key) != data.get(key):
            changes.append(key)
    if stable(original["sdk"]) != stable(data["sdk"]):
        changes.append("DLM compiler, library or ABI")
    for name in data["tools"]:
        if stable(original["tools"][name]) != stable(data["tools"][name]):
            changes.append(name)
    for name in sorted(set(original["artifacts"]) | set(data["artifacts"])):
        if original["artifacts"].get(name) != data["artifacts"].get(name):
            changes.append(name)
    if changes:
        raise ValueError("Reproduction mismatch: " + ", ".join(changes))
    print("Reproduced inputs, toolchain, ABI, PE dependencies and artifact hashes", flush=True)


def fidelityfx_files(folder, stage=False):
    # Preserve the signed provider byte-for-byte. Its optional Vulkan loader and
    # VC++ prerequisites are installed by the host, never copied from System32.
    files = (("amd_fidelityfx_vk.dll", "amd_fidelityfx_vk.dll",
              "a1624cc4238fef046f30c4d80ce3f47be63fc5f5373f49e3ee9edb9960f54c78"),
             ("LICENSE.txt", "AMD-FidelityFX-LICENSE.txt",
              "82cf74fc23885107c7f69249ac3f1dac55898ff68320eb2c753984cae6b2d78a"))
    artifacts = {}
    for source, name, digest in files:
        path = folder / name
        if stage:
            original = ROOT / "third_party/ffx" / source
            if source == "LICENSE.txt":
                path.write_bytes(original.read_bytes().replace(b"\r\n", b"\n"))
            else:
                shutil.copyfile(original, path)
        if not path.is_file() or ak_sdk.file_hash(path) != digest:
            raise ValueError(f"Missing or modified AMD FidelityFX file: {name}")
        artifacts[name] = {"sha256": digest, "bytes": path.stat().st_size}
    return artifacts


def vegetation_files(folder):
    root = folder / "Vegetation"
    for name in ("TreeGen.html", "TreeStudio.dll", "WebView2Loader.dll", "LICENSE",
                 "WebView2-NOTICE.txt", "WebView2-LICENSE.txt", "Field-references.md",
                 "tree-prompt/NOTICE.md", "tree-prompt/LICENSE-2.0.txt"):
        path = root / name
        if not path.is_file() or path.stat().st_size == 0:
            raise ValueError(f"Missing TreeGen dependency: {name}")
        yield path


def pipeline(args):
    data = args.report_data
    artifacts = data["artifacts"]
    adapter = None
    if args.script_project:
        args.script_project = args.script_project.resolve()
        adapter, classes = build_scripts.registry(args.script_project)
        abi = "ak_script_v2" if "fn ak_script_v2(" in adapter else "ak_script_v1"
        data["script"] = {"abi": abi, "classes": classes}
    if args.verify_only:
        if not args.objdump:
            args.objdump = subprocess.check_output([args.cc, "-print-prog-name=objdump"], text=True).strip()
        args.objdump = ak_sdk.executable(args.objdump)
        for name in PROGRAMS:
            artifacts[name + ".exe"] = verify(args.output / (name + ".exe"), args.objdump)
        artifacts.update(fidelityfx_files(args.output))
        if args.vegetation:
            for path in vegetation_files(args.output):
                artifacts[path.relative_to(args.output).as_posix()] = {
                    "sha256": ak_sdk.file_hash(path), "bytes": path.stat().st_size}
        if adapter:
            key, info = verify_script(args.output, args.objdump, abi)
            artifacts[key] = info
        return
    preflight(args, adapter)
    args.output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.output) as directory:
        folder = Path(directory).resolve()
        args.codecs = stage_native_sources(folder)
        # A version string alone does not establish that windres accepts this
        # target or that objdump can inspect its objects.
        (folder / "target.rc").write_text("1 RCDATA { 1 }\n", encoding="ascii")
        run(args, [args.windres, "-i", "target.rc", "-O", "coff", "-o", "target.o"], cwd=folder)
        co = subprocess.check_output([args.objdump, "-f", "target.o"], cwd=folder,
                                     env={**os.environ, "LC_ALL": "C"}, encoding="utf-8", errors="replace")
        if "file format pe-x86-64" not in co:
            raise ValueError(f"windres and objdump must support x86-64 COFF: {co[:300]}")
        artifacts.update(fidelityfx_files(folder, stage=True))
        if args.check_only:
            return
        if adapter:
            build_scripts.build(args.script_project, folder / "test.akdlm", args.dlm, args.lib,
                                windows_cc=args.cc, runner=lambda command, **kw: run(args, command, **kw))
            key, info = verify_script(folder, args.objdump, abi)
            artifacts[key] = info
        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            jobs = {name: pool.submit(build, args, folder, name) for name in ("ak_editor", "ak_player")}
            for name, job in jobs.items():
                artifacts[name + ".exe"] = job.result()
        for name in PROGRAMS:
            if name not in jobs:
                artifacts[name + ".exe"] = build(args, folder, name)
        if args.vegetation:
            run(args, [sys.executable, ROOT / "scripts/build_vegetation.py", "--cc", args.cc,
                       "--cache", args.vegetation_cache, "--output", folder])
            for path in vegetation_files(folder):
                artifacts[path.relative_to(folder).as_posix()] = {
                    "sha256": ak_sdk.file_hash(path), "bytes": path.stat().st_size}
            for name in ("scripts/build_vegetation.py", "assets/tree_studio.js"):
                data["inputs"]["builder"][name] = ak_sdk.file_hash(ROOT / name)
        files = [ROOT / "assets/TexGen.aktlib", ROOT / "scripts/Start-Editor-Safe.cmd"]
        if args.qa:
            files.extend([ROOT / "scripts/Check-Win64.cmd", ROOT / "tools/scriptprobe/Smoke.akscene"])
        if args.world:
            files.append(ROOT / "tools/worldprobe/Check-World.cmd")
        for path in files:
            shutil.copyfile(path, folder / path.name)
        for name in [p.name for p in files] + (["test.akdlm"] if adapter else []):
            artifacts[name] = {"sha256": ak_sdk.file_hash(folder / name), "bytes": (folder / name).stat().st_size}
        if args.compare:
            compare(args.compare, data)
        publish(folder, args.output, artifacts)



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dlm", default="dlm")
    parser.add_argument("--lib", type=Path)
    parser.add_argument("--cc", default="gcc" if os.name == "nt" else "x86_64-w64-mingw32ucrt-gcc")
    parser.add_argument("--objdump")
    parser.add_argument("--windres")
    parser.add_argument("--texgen-first", type=Path, help="Exact 256px default preview from texgenpreview --first")
    parser.add_argument("--texgen-previews", type=Path, help="Embed the AKP1 file baked by texgenpreview")
    parser.add_argument("--output", type=Path, default=ROOT / "build/Win64")
    parser.add_argument("--verify-only", action="store_true")
    parser.add_argument("--workflows", action="store_true", help="Also build the editor workflow test")
    parser.add_argument("--vegetation", action="store_true", help="Stage the optional offline TreeGen Studio for Win64")
    parser.add_argument("--vegetation-cache", type=Path, default=ROOT / ".akcache/vegetation")
    parser.add_argument("--world", action="store_true", help="Also build the Landscape Graph and streaming test")
    parser.add_argument("--check-only", action="store_true", help="Validate the entire SDK and codec sources without compiling")
    parser.add_argument("--locked", action="store_true", help="Require the pinned DLM checkout and library")
    parser.add_argument("--jobs", type=int, choices=(1, 2), default=2)
    parser.add_argument("--script-project", type=Path, help="Build and verify game/*.dlm as test.akdlm and Win64 DLL")
    parser.add_argument("--qa", action="store_true", help="Build Workspace, Play, grain and script probes and the test module")
    parser.add_argument("--script-probe", action="store_true", help="Build the hot reload integration probe")
    parser.add_argument("--report", type=Path, help="Write machine-readable results even on failure")
    parser.add_argument("--compare", type=Path, help="Reject differences from a previous successful report")
    args = parser.parse_args()
    if args.check_only and args.verify_only or args.compare and (args.verify_only or args.check_only):
        parser.error("--check-only, --verify-only and --compare are mutually exclusive")
    args.output = args.output.resolve()
    report = args.report or (args.output / ("verify.json" if args.verify_only else
                                           "check.json" if args.check_only else "build.json"))
    if report.suffix.lower() != ".json":
        parser.error("--report must name a .json file")
    if args.compare and report.resolve() == args.compare.resolve():
        parser.error("Use a new report path with --compare")
    if args.world:
        PROGRAMS["ak_worldprobe"] = "tools/worldprobe/dlm/worldprobe.dlm"
    if args.workflows:
        PROGRAMS["ak_workflows"] = "tools/transitionprobe/dlm/transitionprobe.dlm"
    if args.qa:
        if args.script_project and args.script_project.resolve() != ROOT / "tools/scriptprobe":
            parser.error("--qa requires the repository scriptprobe project")
        args.script_project = ROOT / "tools/scriptprobe"
        args.script_probe = True
        PROGRAMS.update(QA_PROGRAMS)
    if args.script_probe:
        PROGRAMS["ak_scriptprobe"] = "tools/scriptprobe/dlm/scriptprobe.dlm"
    started = time.monotonic()
    data = args.report_data = {"schema": 1, "status": "failed", "revision": ak_sdk.git_revision(ROOT),
                               "mode": "verify" if args.verify_only else "check" if args.check_only else "build",
                               "commands": [], "artifacts": {}, "options": sys.argv[1:]}
    try:
        pipeline(args)
        data["status"] = "passed"
    except (OSError, ValueError, subprocess.SubprocessError, KeyError) as error:
        data["error"] = str(error)
        raise SystemExit(str(error))
    finally:
        data["seconds"] = round(time.monotonic() - started, 3)
        if args.report or not args.verify_only:
            if data["status"] == "failed" and not args.report and report.exists():
                report = report.with_suffix(".failed.json")
            ak_sdk.save(report, data)


if __name__ == "__main__":
    main()
