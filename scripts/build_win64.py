"""Build the standalone DLM editor and player with a single MinGW-w64 UCRT toolchain."""
import argparse
import asset_codecs
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PROGRAMS = {"ak_editor": "editor/dlm/editor.dlm", "ak_player": "runtime/dlm/player.dlm"}
LIBS = "user32 gdi32 shell32 ole32 ws2_32 bcrypt winmm uuid comdlg32 advapi32".split()


def verify(exe, objdump):
    pe = subprocess.check_output([objdump, "-p", exe], env={**os.environ, "LC_ALL": "C"},
                                 text=True, errors="replace")
    imports = {dll.lower() for dll in re.findall(r"DLL Name:\s+(\S+)", pe)}
    invalid = sorted(dll for dll in imports if dll.startswith(("msvcr", "libgcc_s", "libwinpthread", "libstdc++")))
    if "file format pei-x86-64" not in pe or invalid or not any(
            dll == "ucrtbase.dll" or dll.startswith("api-ms-win-crt-") for dll in imports):
        raise ValueError(f"{exe.name} requires standalone Win64 UCRT, got {sorted(imports)}")
    print(f"{exe.name} verified Win64 UCRT", flush=True)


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
    subprocess.run([windres, "-i", "texgen.rc", "-O", "coff", "-o", "texgen.o"], cwd=folder, check=True)
    return folder / "texgen.o"


def build(args, folder, name):
    base = folder / name
    subprocess.run([args.dlm, "build", "--c-only", "--allow-unsafe", "--lib", ROOT / "engine/dlm",
                    "--lib", args.lib, "--target", "executable", ROOT / PROGRAMS[name], "-o", base], check=True)
    resources = [texgen_resources(args, folder)] if name == "ak_editor" else []
    if name == "ak_editor":
        resources.append(ROOT / "engine/dlm/native/editor_log.c")
    subprocess.run([args.cc, "-std=gnu11", "-O2", "-ffp-contract=off", "-fno-fast-math",
                    "-Wno-discarded-qualifiers", "-ffunction-sections", "-fdata-sections", "-static", "-s",
                    "-Wl,--gc-sections,--no-insert-timestamp,--stack,67108864", base.with_suffix(".c"), *asset_codecs.sources(folder), *resources,
                    "-o", base.with_suffix(".exe"), *["-l" + lib for lib in LIBS]], check=True)
    verify(base.with_suffix(".exe"), args.objdump)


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
    args = parser.parse_args()
    if not args.objdump:
        args.objdump = subprocess.check_output([args.cc, "-print-prog-name=objdump"], text=True).strip()
    if args.verify_only:
        for name in PROGRAMS:
            verify(args.output / (name + ".exe"), args.objdump)
        return
    if not args.lib:
        compiler = Path(shutil.which(args.dlm) or args.dlm).resolve()
        args.lib = next((p / "lib" for p in compiler.parents if (p / "lib/std/native_os.dlm").is_file()), None)
    if not args.lib or not (args.lib / "std/native_os.dlm").is_file():
        parser.error("Pass --lib pointing to DLM's lib directory")
    # Adding -lucrt to an MSVCRT compiler can put locale allocation and formatting in different CRTs.
    subprocess.run([args.cc, "-E", "-x", "c", "-"], input=b"""#include <_mingw.h>
#if !defined(_UCRT) || !defined(_WIN64) || !defined(__x86_64__)
#error Use an x86_64 MinGW-w64 UCRT compiler
#endif
""", stdout=subprocess.DEVNULL, check=True)
    args.output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.output) as directory:
        folder = Path(directory).resolve()
        with ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(lambda name: build(args, folder, name), PROGRAMS))
        for path in (ROOT / "assets/TexGen.aktlib", ROOT / "scripts/Start-Editor-Safe.cmd"):
            shutil.copyfile(path, folder / path.name)
        for filename in ("ak_editor.exe", "ak_player.exe", "TexGen.aktlib", "Start-Editor-Safe.cmd"):
            os.replace(folder / filename, args.output / filename)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error))
