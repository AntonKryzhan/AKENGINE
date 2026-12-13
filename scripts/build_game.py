"""Compile trusted project behaviours and publish a standalone AKENGINE game."""
import argparse
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile

from build_scripts import build


def write_archive(output, target, files, windows):
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as stream:
        temp = Path(stream.name)
    try:
        with zipfile.ZipFile(temp, "w", allowZip64=True) as archive:
            for name in sorted(files):
                path = output / name
                if path.is_symlink() or not path.is_file() or path.parent != output:
                    raise ValueError(f"Invalid shipping file {path}")
                info = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))
                info.create_system = 3
                mode = 0o755 if name == files[0] and not windows else 0o644
                info.external_attr = (stat.S_IFREG | mode) << 16
                info.compress_type = zipfile.ZIP_DEFLATED
                info.file_size = path.stat().st_size
                with path.open("rb") as src, archive.open(info, "w") as dst:
                    shutil.copyfileobj(src, dst, 1024 * 1024)
        with zipfile.ZipFile(temp) as archive:
            if archive.namelist() != sorted(files) or archive.testzip() is not None:
                raise ValueError("ZIP verification failed")
        os.replace(temp, target)
        print(f"ZIP {target}")
    finally:
        temp.unlink(missing_ok=True)


def publish(args, temp):
    project = args.project.resolve()
    if project.is_file() and project.name == "project.akproject":
        project = project.parent
    if not (project / "project.akproject").is_file():
        raise ValueError(f"Missing project.akproject in {project}")
    windows = args.windows or os.name == "nt"
    cross = windows and os.name != "nt"
    if not cross and (args.windows_scripts or args.windows_cc):
        raise ValueError("Use --windows-scripts or --windows-cc only for cross builds")
    if not windows and (args.dll_dir or args.include_dll):
        raise ValueError("DLL options require a Windows build")
    output = args.output or project / "Build" / ("Windows" if windows else "Linux")
    output = Path(os.path.abspath(output))
    if args.zip:
        target = args.zip.resolve()
        if target.suffix.lower() != ".zip" or output.resolve() in target.parents or target == output.resolve():
            raise ValueError("Place the .zip file outside the game directory")
    command = [args.editor, "--project", project, "--windows" if windows else "--publish", output]
    if args.runtime:
        command.extend(["--runtime", args.runtime])
    if args.dll_dir:
        command.extend(["--dll-dir", args.dll_dir])
    for library in args.include_dll:
        command.extend(["--include-dll", library])
    host = args.scripts
    if not host:
        host = temp / "game.akdlm"
        build(project, host, args.dlm, args.lib, allow_empty=True)
        if not host.exists():
            host = None
    if host:
        command.extend(["--scripts", host])
    if cross and args.windows_scripts:
        command.extend(["--windows-scripts", args.windows_scripts])
    elif cross and host and not args.scripts:
        cc = args.windows_cc or shutil.which("x86_64-w64-mingw32-gcc") or shutil.which("zig")
        if not cc:
            raise ValueError("Specify --windows-cc (MinGW or Zig) or --windows-scripts")
        dll = temp / "windows.akdlm"
        build(project, dll, args.dlm, args.lib, windows_cc=cc)
        command.extend(["--windows-scripts", dll])
    elif args.windows_cc and args.scripts:
        raise ValueError("Use --windows-scripts with a prebuilt --scripts module")
    subprocess.run(command, check=True)
    if args.zip:
        # Use the exporter's verified inventory. Never ship unrelated files found next to the game.
        result = subprocess.run([args.editor, "--verify-build", output], check=True, stdout=subprocess.PIPE)
        files = [line[3:].decode("utf-8") for line in result.stdout.splitlines() if line.startswith(b"OK ")]
        if len(files) < 2 or files[1] != "game.akpak" or len(set(files)) != len(files):
            raise ValueError("Missing or invalid game inventory")
        write_archive(output, target, files + ["game.akgame"], windows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("project", type=Path)
    parser.add_argument("--editor", required=True, type=Path)
    parser.add_argument("-o", "--output", type=Path)
    parser.add_argument("--runtime", type=Path)
    parser.add_argument("--windows", action="store_true")
    parser.add_argument("--dll-dir", type=Path)
    parser.add_argument("--include-dll", action="append", default=[])
    parser.add_argument("--scripts", type=Path)
    parser.add_argument("--windows-scripts", type=Path)
    parser.add_argument("--windows-cc", help="x86_64-w64-mingw32-gcc or zig")
    parser.add_argument("--dlm", default=shutil.which("dlm") or "dlm")
    parser.add_argument("--lib", type=Path)
    parser.add_argument("--zip", type=Path)
    args = parser.parse_args()
    try:
        with tempfile.TemporaryDirectory(prefix="akbuild-") as directory:
            publish(args, Path(directory))
    except (OSError, ValueError, subprocess.CalledProcessError, zipfile.BadZipFile) as exc:
        print(f"Game build failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
