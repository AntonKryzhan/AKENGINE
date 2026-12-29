"""Exercise the actual exporter, packaged player, script compiler and shipping ZIP."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile
import wave
import zipfile

ROOT = Path(__file__).resolve().parents[2]
BUILDER = ROOT / "scripts/build_game.py"


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def digest(directory):
    return {p.name: hashlib.sha256(p.read_bytes()).digest() for p in directory.iterdir() if p.is_file()}


def verify(args, work):
    editor, player = args.editor.resolve(), args.player.resolve()
    name = "Порт Марс"
    project = work / name
    output = work / "Shipping"
    archive = work / "Release.zip"
    title = name + (".exe" if os.name == "nt" else "")
    profile = work / "Profile"
    child = work / "Other Working Directory"
    child.mkdir()
    (child / "game.akpak").write_bytes(b"wrong package")
    (child / "game.akgame").write_bytes(b"wrong manifest")
    env = dict(os.environ, XDG_DATA_HOME=str(profile), LOCALAPPDATA=str(profile), PYTHONDONTWRITEBYTECODE="1")

    def run(*cmd, reject=None):
        proc = subprocess.run(cmd, cwd=child, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=180)
        text = proc.stdout.decode("utf-8", "replace")
        if reject is None:
            ok = proc.returncode == 0
        else:
            ok = proc.returncode in (1, 2) and reject in text
        require(ok, f"{cmd} returned {proc.returncode}\n{text}")
        return text

    run(editor, "--new-project", project, "--headless", "--edit", "project.new3d Scenes/Launch.akscene",
        "--edit", "project.start Scenes/Launch.akscene")
    cmd = [editor, "--project", project]
    run(*cmd, "--headless", "--edit", "project.publish")
    gui = project / "Build" / ("Windows" if os.name == "nt" else "Linux")
    run(editor, "--verify-build", gui)
    run(*cmd, "--edit", "project.build", "--publish", output, "--runtime", player)
    require((output / "game.akpak").read_bytes() == (project / "Build/game.akpak").read_bytes(), "Package drift")
    require((output / title).read_bytes() == player.read_bytes(), "Player image changed")
    require(not (output / "game.akpak.akdlm").exists(), "Unneeded scripts")
    initial = digest(output)
    run(*cmd, "--publish", output)
    require(digest(output) == initial, "Non-deterministic export")
    run(*cmd, "--publish", output, "--runtime", editor, reject="ak_player")
    run(*cmd, "--edit", "select DirectionalLight", "--edit", "script.add Motor", "--publish", output,
        reject="Save the scene")
    foreign = output / "notes.txt"
    foreign.write_bytes(b"unmanaged")
    run(*cmd, "--publish", output, reject="overwrite")
    require(foreign.read_bytes() == b"unmanaged", "Unmanaged file overwritten")
    foreign.unlink()
    require(digest(output) == initial, "Failed export replaced previous game")
    package = output / "game.akpak"
    pristine = package.read_bytes()
    package.write_bytes(pristine[:-1] + bytes([pristine[-1] ^ 1]))
    modified = digest(output)
    run(*cmd, "--publish", output, reject="game.akpak")
    require(digest(output) == modified and not list(work.glob("Shipping.*")), "Rollback lost modified files")
    package.write_bytes(pristine)
    compiler = [sys.executable, BUILDER, project, "--editor", editor, "--dlm", args.dlm, "--lib", args.lib.resolve()]
    run(*compiler, "-o", output, "--zip", output / "bad.zip", reject="outside")
    code = project / "game/logic.dlm"
    shutil.copyfile(ROOT / "tools/scriptprobe/game/logic.dlm", code)
    wavefile = project / "Assets/ping.wav"
    with wave.open(str(wavefile), "wb") as w:
        w.setparams((1, 2, 48000, 0, "NONE", ""))
        w.writeframes(b"\x00\x20" * 8000)
    run(*cmd, "--headless", "--edit", "select DirectionalLight", "--edit", "script.add Motor",
        "--edit", "script.param 0 6", "--edit", "audio.add ping.wav", "--edit", "project.save")
    run(*cmd, "--publish", output, reject="script")
    require(digest(output) == initial, "Missing script replaced previous game")
    run(*compiler, "-o", output, "--zip", archive)
    run(editor, "--verify-build", output)
    complete = digest(output)
    revision = (output / "game.akpak.akdlm").read_text().split()[2]
    module = "game.akpak.akdlm." + revision + (".dll" if os.name == "nt" else ".so")
    require(module in complete, "No versioned behaviour image")
    require(hashlib.sha256((output / module).read_bytes()).hexdigest()[:16] == revision, "Revision mismatch")
    broken = code.read_bytes()
    code.write_bytes(broken + b"\nnative { fn Broken_fixed( }")
    run(*compiler, "-o", output, reject="CompileError")
    code.write_bytes(broken)
    wavefile.rename(wavefile.with_suffix(".missing"))
    run(*compiler, "-o", output, reject="ping.wav")
    wavefile.with_suffix(".missing").rename(wavefile)
    require(digest(output) == complete and not list(work.glob("Shipping.*")), "Incomplete build left behind")
    if args.windows_runtime or os.name == "nt":
        win = work / "Windows"
        runtime = args.windows_runtime.resolve() if args.windows_runtime else player
        cross = [*compiler, "-o", win, "--windows", "--runtime", runtime]
        if args.windows_cc:
            cross.extend(["--windows-cc", args.windows_cc])
        run(*cross, "--zip", work / "Windows.zip")
        run(editor, "--verify-build", win)
        pe = win / (name + ".exe")
        require(pe.read_bytes() == runtime.read_bytes() and pe.read_bytes()[:2] == b"MZ", "Wrong PE player")
        require(len(list(win.glob("*.akdlm.*.dll"))) == 1 and not list(win.glob("*.so")), "Wrong script target")
        if (runtime.parent / "amd_fidelityfx_vk.dll").is_file():
            with zipfile.ZipFile(work / "Windows.zip") as z:
                for item in ("amd_fidelityfx_vk.dll", "AMD-FidelityFX-LICENSE.txt"):
                    original = (runtime.parent / item).read_bytes()
                    require(z.read(item) == original == (win / item).read_bytes(), f"Changed {item}")
            notice = win / "AMD-FidelityFX-LICENSE.txt"
            data = notice.read_bytes()
            notice.write_bytes(data[:-1] + bytes([data[-1] ^ 1]))
            run(editor, "--verify-build", win, reject=notice.name)
            notice.write_bytes(data)
        run(*cross, "--include-dll", "AbsentDependency.dll", reject="AbsentDependency.dll")
        run(*cross, "--include-dll", "../foreign.dll", reject="private DLL")
        run(editor, "--verify-build", win)

    moved = work / "Перенос игры"
    shutil.rmtree(project)
    shutil.rmtree(output)
    with zipfile.ZipFile(archive) as z:
        require(z.testzip() is None and z.namelist() == sorted(complete), "Unexpected ZIP inventory")
        z.extractall(moved)
        executable = moved / title
        if os.name != "nt":
            require(z.getinfo(title).external_attr >> 16 & stat.S_IXUSR, "Missing execute bit in ZIP")
            executable.chmod(0o755)
    require(digest(moved) == complete, "ZIP bytes changed")
    listing = run(executable, "--list-levels", "--verify-game")
    require("* Scenes/Launch.akscene" in listing and "  Scenes/Main.akscene" in listing and
            "AKSCENE " not in listing, listing)
    manifest = moved / "game.akgame"
    manifest.rename(moved / "manifest.bak")
    run(executable, "--headless", reject="game.akgame")
    (moved / "manifest.bak").rename(manifest)
    text = run(executable, "--level", "Scenes/Main.akscene", "--headless")
    require('AKSCENE "Main"' in text, text)
    run(executable, "--level", "../Main.akscene", "--headless", reject="Unknown game level")
    audio = work / "mix.wav"
    stats = run(executable, "--ticks", "8", "--stream-stats", "--save-slot", "3", "--audio-out", audio)
    require("components=1" in stats and "traces=8" in stats and 'AKSCENE "Launch"' in stats, stats)
    require(audio.stat().st_size > 44 and len(list((profile / "AKENGINE" / name).rglob("slot3.aksave"))) == 1,
            "Missing audio or per-game save")
    run(executable, "--load-slot", "3", "--ticks", "1", "--render", work / "screen.bmp")
    require((work / "screen.bmp").read_bytes()[:2] == b"BM", "No frame after restore")
    run(executable, "--portable", "--save-slot", "4", "--ticks", "3")
    require(len(list((moved / "UserData").rglob("slot4.aksave"))) == 1, "Portable slot missing")
    run(executable, "--user-dir", work / "Custom", "--save-slot", "2")
    require(len(list((work / "Custom").rglob("slot2.aksave"))) == 1, "Custom save directory ignored")
    for filename in ("game.akgame", "game.akpak", "game.akpak.akdlm", module):
        file = moved / filename
        source = file.read_bytes()
        file.write_bytes(source[:-1] + bytes([source[-1] ^ 1]))
        run(executable, "--verify-game", reject=filename)
        run(editor, "--verify-build", moved, reject=filename)
        file.write_bytes(source)
    (moved / module).unlink()
    run(executable, "--headless", reject=module)
    require((child / "game.akpak").read_bytes() == b"wrong package", "Read or wrote relative to CWD")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("editor", type=Path)
    parser.add_argument("player", type=Path)
    parser.add_argument("--dlm", required=True)
    parser.add_argument("--lib", required=True, type=Path)
    parser.add_argument("--windows-runtime", type=Path)
    parser.add_argument("--windows-cc")
    with tempfile.TemporaryDirectory(prefix="ak-publish-") as directory:
        verify(parser.parse_args(), Path(directory))
    print("Standalone game, scripts, dependencies, ZIP, relocation, slots and rollback passed")
