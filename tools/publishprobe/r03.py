"""Verify the shipped two-scene project through editor input, CLI and an isolated release."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import wave
import zipfile

ROOT = Path(__file__).resolve().parents[2]
WIN = os.name == "nt"
EXT = ".exe" if WIN else ""
FIRST, SECOND = "Scenes/Dive.akscene", "Scenes/Furnace.akscene"


def check(ok, what):
    if not ok:
        raise AssertionError(what)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def inventory(folder):
    return {f.name: digest(f) for f in sorted(folder.iterdir()) if f.is_file()}


def trace(output, count, level, mode, loads):
    check(f'Flow state={mode} level="{level}" ticks={count} loads={loads} activated={loads}' in output
          and "failed=0" in output, output)
    found = re.findall(r"Replay samples=(\d+) trajectory=(\d+)", output)
    check(len(found) == 1 and int(found[0][0]) == count, output)
    return found[0][1]


def verify(args, work, report):
    exe = args.bin.resolve()
    editor, player, probe = [exe / ("ak_" + value + EXT) for value in ("editor", "player", "workspaceprobe")]
    out = args.out.resolve()
    project = work / "Survey copy" / "Sounder"
    shutil.copytree(ROOT / "projects/Sounder", project,
                    ignore=shutil.ignore_patterns("Build", ".akcache", "*.akdlm*", "*.log", "*.tmp"))
    replay = work / "Survey actions.akreplay"
    shutil.copyfile(project / "Replays/Survey.akreplay", replay)
    shutil.copyfile(replay, out / "Survey.akreplay")
    furnace = work / "Second leg.akreplay"
    shutil.copyfile(project / "Replays/Furnace.akreplay", furnace)
    legs = [(project / f"Replays/{name}.akreplay").read_text().splitlines()[1:] for name in ("Dive", "Furnace")]
    check(replay.read_text().splitlines()[1:] == legs[0] + legs[1], "Different input in the two legs")
    report["input"] = digest(replay)
    report["before"] = {p: digest(project / p) for p in (FIRST, SECOND, "project.akproject", "project.aksettings")}
    sdk = ["--lib", args.lib.resolve(), "--dlm", args.dlm]
    env = dict(os.environ, XDG_DATA_HOME=str(work / "Data"), LOCALAPPDATA=str(work / "Data"))
    clean = {k: v for k, v in env.items() if k.upper() in
             {"WINDIR", "SYSTEMROOT", "TEMP", "TMP", "HOME", "USERPROFILE", "LOCALAPPDATA", "XDG_DATA_HOME", "LANG"}}
    clean["PATH"] = str(Path(env["SYSTEMROOT"]) / "System32") if WIN else ""
    moved = work / "Перенос игры"
    unrelated = work / "empty cwd"
    unrelated.mkdir()

    def run(label, *cmd, expected=0, isolated=False, require=""):
        result = subprocess.run(cmd, env=clean if isolated else env, cwd=unrelated if isolated else work,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=360)
        output = result.stdout.decode("utf-8", "replace")
        report["cases"].append({"case": label, "code": result.returncode, "isolated": isolated,
                                "events": output.replace(str(work), "<temp>")[-2400:]})
        check(result.returncode == expected and require in output, f"{label} exited {result.returncode}\n{output}")
        print("PASS", label, flush=True)
        return output

    # Start with a blank 3D document in an unrelated directory and reopen its saved content.
    new = work / "Fresh 3D"
    run("new project", editor, "--new-project", new, "--headless", "--edit", "scene.new_mesh builtin:cube",
        "--edit", "set name Buoy", "--edit", "project.save")
    copy = work / "copy.akscene"
    run("reopen", editor, "--project", new, "--headless", "--save", copy)
    check(digest(copy) == digest(new / "Scenes/Main.akscene") and b'"Buoy"' in copy.read_bytes(), "Save/reopen drift")
    module = work / "Sounder.akdlm"
    run("build behaviours", sys.executable, ROOT / "scripts/build_scripts.py", project, "-o", module, *sdk)
    commands = [editor, "--project", project, "--scripts", module, "--headless"]
    run("missing module", editor, "--project", project, "--headless", "--edit", "script.play",
        expected=1, require="trusted")
    run("Apply across levels", *commands, "--edit", "play.next", "--edit", "script.run 1", "--edit",
        "script.apply", expected=1, require="Cannot apply")
    play = run("Play from current scene", *commands, "--edit", f"project.scene {SECOND}", "--edit",
               f"play.replay {project / 'Replays/Furnace.akreplay'}", "--edit", "play.status", "--edit", "script.stop")
    second = trace(play, 403, SECOND, "won", 0)
    ui = run("toolbar, F5/F6/F7, Apply, Stop and Publish", probe, "--publish-loop", project, module, replay,
             require="Publish from second scene passed")
    path_hash = trace(ui, 774, SECOND, "won", 1)
    gui = project / "Build" / ("Windows" if WIN else "Linux")
    run("UI manifest", editor, "--verify-build", gui)
    release = work / "CLI"
    archive = out / ("Sounder_Win64.zip" if WIN else "Sounder_Linux.zip")
    run("command line Publish", sys.executable, ROOT / "scripts/build_game.py", project, "--editor", editor,
        "--runtime", player, "--scripts", module, "--output", release, "--zip", archive, *sdk)
    report["files"] = inventory(gui)
    check(report["files"] == inventory(release), "UI and command line Publish differ")
    for tag, folder in (("UI", gui), ("CLI", release)):
        shutil.copyfile(folder / "game.akgame", out / f"{tag}.akgame")
    report["after"] = {p: digest(project / p) for p in report["before"]}
    check(report["before"] == report["after"], "Source project changed")
    user = work / "User"
    common = [player, "--project", project, "--scripts", module, "--flow-stats", "--user-dir", user]
    direct = run("Player project", *common, "--replay", replay)
    check(trace(direct, 774, SECOND, "won", 1) == path_hash, "Project Player diverged from Play")
    bad = work / "invalid.akreplay"
    for i, body in enumerate(("0 right", "1 right+", "1 right+right", "1 foo", "10000000 idle 1 left", "1")):
        bad.write_text("AKREPLAY 1\n" + body + "\n")
        run(f"reject malformed replay {i}", *common, "--replay", bad, expected=2, require="Invalid AKREPLAY")
    run("reject competing input", *common, "--replay", replay, "--hold", "d", expected=2)
    run("reject conflicting route", *common, "--resume-slot", "0", "--level", SECOND, expected=2)
    run("reject missing route", *common, "--headless", "--resume-slot", "5", expected=1, require="resume index")
    run("explicit slots stay level-local", *common, "--headless", "--load-slot", "0", require=f'playing level="{FIRST}"')
    run("save a second slot", *common, "--level", SECOND, "--save-slot", "4", "--ticks", "0")
    run("reject slot on wrong level", *common, "--headless", "--load-slot", "4", expected=1, require="Game load")
    run("resume a second slot", *common, "--resume-slot", "4", "--headless", require=f'level="{SECOND}"')
    with (project / SECOND).open("ab") as f:
        f.write(b"\n")
    run("reject changed level", *common, "--resume-slot", "4", "--headless", expected=1, require="level has changed")
    shutil.rmtree(project)
    shutil.rmtree(release)
    module.unlink()
    for path in work.glob("Sounder.akdlm.*"):
        path.unlink()
    with zipfile.ZipFile(archive) as z:
        check(z.testzip() is None and sorted(z.namelist()) == sorted(report["files"]), "Bad game ZIP")
        z.extractall(moved)
    game = moved / ("Sounder" + EXT)
    if not WIN:
        game.chmod(0o755)
    check(inventory(moved) == report["files"], "Changed files on extraction")
    expected = 5
    fsr = ("amd_fidelityfx_vk.dll", "AMD-FidelityFX-LICENSE.txt")
    if WIN and any((exe / name).is_file() for name in fsr):
        for name in fsr:
            check((exe / name).is_file() and report["files"].get(name) == digest(exe / name),
                  f"Missing or changed FidelityFX dependency: {name}")
        expected += len(fsr)
    check(len(report["files"]) == expected and not list(moved.glob("*.dlm")), "Unexpected release dependencies")
    report["zip"] = digest(archive)
    profile = work / "Clean user"

    def standalone(label, *extra, **options):
        return run(label, game, "--user-dir", profile, "--headless", "--flow-stats", *extra, isolated=True, **options)

    standalone("manifest on clean path", "--list-levels", "--verify-game", require="* " + FIRST)
    standalone("startup scene", "--ticks", "0", "--render", out / "Dive.bmp", "--renderer", "software",
               require=f'playing level="{FIRST}" ticks=0')
    impact = work / "impact.akreplay"
    impact.write_text("AKREPLAY 1\n28 forward\n72 right\n4 idle\n")
    state = work / "impact.akscene"
    standalone("moving mine", "--replay", impact, "--save", state)
    check(b"HULL   /   2" in state.read_bytes(), "Mine failed to damage the skiff")
    audio = work / "first.wav"
    result = standalone("first completion", "--replay", replay, "--audio-out", audio)
    check(trace(result, 774, SECOND, "won", 1) == path_hash, "Published Player diverged")
    with wave.open(str(audio), "rb") as sound:
        check(sound.getnframes() == 774 * 800 and sound.getframerate() == 48000, "Incomplete audio")
        pcm = sound.readframes(sound.getnframes())
        check(any(pcm[:371*3200]) and any(pcm[371*3200:]), "Silent level")
        report["pcm_bytes"] = len(pcm)
    last = out / "Lock.akreplay"
    last.write_text("AKREPLAY 1\n" + "\n".join(legs[1][-3:]) + "\n")
    standalone("resume after restart", "--resume-slot", "0", "--ticks", "0", "--render",
               out / "Furnace.bmp", "--renderer", "software", require=f'playing level="{SECOND}"')
    index, = (profile / "Saves").glob("*.akroute")
    index.write_bytes(b"bad")
    recovered = standalone("recover route and finish", "--resume-slot", "0", "--replay", last,
                           require="Resume index recovered")
    trace(recovered, 89, SECOND, "won", 0)
    restarted = standalone("Play and explicit Player level", "--level", SECOND, "--replay", furnace)
    check(trace(restarted, 403, SECOND, "won", 0) == second, "Non-start level diverged")
    standalone("fresh start after win", "--ticks", "1", require=f'playing level="{FIRST}" ticks=1')
    check(digest(out / "Dive.bmp") != digest(out / "Furnace.bmp"), "Same rendered scenes")
    check(inventory(moved) == report["files"], "Player modified its installation")
    report.update(trajectory=path_hash, second_scene_trajectory=second, ticks=774, passed=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", type=Path, required=True)
    parser.add_argument("--dlm", default="dlm")
    parser.add_argument("--lib", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    report = {"passed": False, "cases": [], "platform": sys.platform}
    try:
        with tempfile.TemporaryDirectory(prefix="AK R03 ") as folder:
            verify(args, Path(folder), report)
    finally:
        (args.out / "report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
