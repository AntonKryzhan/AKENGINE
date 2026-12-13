"""S71-S74 host integration. Add --vulkan to verify the pause layer on both Vulkan paths."""
import argparse
import math
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import wave

BASE = """AKSCENE 9
name "Controls"
entity 1 1 "Eye" 0 1 -6 0 0 0 1 1 1
camera 1 1 60 0.05 500 1
entity 2 1 "Hero" 0 0 0 0 0 0 1 1 1
mesh 2 1 "builtin:cube" "builtin:default"
entity 3 1 "Gem" 0 0 0.4 0 0 0 1 1 1
entity 4 1 "Flag" 0 0 1 0 0 0 1 1 1
script 2 1 player 0 0 1 6 1 0 0 0 0
script 3 1 pickup 0 0 1 0 0.2 0 17 0 0
script 4 1 checkpoint 0 0 1 0 0.2 0 0 0 0
"""
TRAIL = """AKSCENE 26
name "Trail"
entity 1 1 "Eye" 0 0 -6 0 0 0 1 1 1
entity 2 1 "Floor" 0 0 0 0 0 0 1 1 1
entity 3 1 "Walker" -2 0 0 0 0 0 1 1 1
camera 1 1 60 0.05000000074505806 500 1
navsource 2 1 1 20 12 2 1
trail 3 1 2 0.25 1.5 3 0.44999998807907104 0.029999999329447746 1 0.80000001192092896 0.0099999997764825821 3 0.05000000074505806 8 0.94999998807907104
agent 3 1 1 0 0 0 3.5 15 0.15000000596046448 20 120 360 0.25 0
task 3 1 1 0 0 0 0 0 0 24 24
task 3 1 10 1 0 0 8 0 0 211 24
"""
SCRIPT = """module game.logic
import ak.script_api

native {
    fn Keeper_start(c: &mut AkScriptContext) -> Unit {
        c.state[0] = 8.0;
        ak_timer(c,0,2,3,200,7.0);
    }
    fn Keeper_event(c: &mut AkScriptContext) -> Unit {
        if c.event.kind == 2 { c.state[0] = c.state[0]+c.event.value; }
        if c.event.kind == 1 { c.state[1] = c.state[1]+1.0; }
    }
    fn Keeper_fixed(c: &mut AkScriptContext) -> Unit {
        if ak_action_pressed(&*c,31) { c.state[2] = c.state[2]+1.0; }
        if ak_action_held(&*c,31) && c.tick == 3 { ak_save_slot(c,4); }
        if ak_action_pressed(&*c,37) { ak_load_slot(c,4); }
        let v: F32 = cast<F32>(c.state[0]+c.state[1]+c.state[2]);
        ak_move(c,AkVec3(v*0.001,0.0,0.0));
    }
    fn Keeper_after(c: &mut AkScriptContext) -> Unit {
        ak_broadcast(c,0,42,1.0);
    }
}
"""


def run(*cmd, fail=False):
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
    log = p.stdout.decode("utf-8", "replace")
    if p.returncode not in ((1, 2) if fail else (0,)) or "DLM native error" in log:
        raise AssertionError((cmd, p.returncode, log))
    return log


def require(value, note):
    if not value:
        raise AssertionError(note)


def pcm(path):
    with wave.open(str(path), "rb") as wav:
        return wav.readframes(wav.getnframes())


def check(a, work):
    base = work / "controls.akscene"
    base.write_bytes(BASE.encode())
    user = work / "Local profile"
    saved, full, resumed = (work / f"{n}.aksave" for n in ("prefix", "full", "resumed"))
    result = work / "result.akscene"

    def play(scene, ticks, *options, directory=user, fail=False):
        return run(a.player, scene, "--headless", "--user-dir", directory, "--ticks", str(ticks),
                   "--stream-stats", *options, fail=fail)

    movement = ("--hold", "w")
    stats = play(base, 15, *movement, "--save-game", saved, "--save", result)
    require("ticks=15 score=17 pickups=1" in stats and b'1.5000' in result.read_bytes(), stats)
    checkpoint, = user.glob("Saves/*/auto.aksave")
    stamp = checkpoint.read_bytes()
    tick = struct.unpack_from("<Q", stamp, 32)[0]
    require(1 < tick < 15, "Checkpoint timing")
    play(base, 15-tick, *movement, "--load-slot", "0", "--save-game", resumed)
    require(saved.read_bytes() == resumed.read_bytes() and stamp == checkpoint.read_bytes(), "Checkpoint replay")
    play(base, 19, *movement, "--load-game", saved, "--save-game", resumed)
    play(base, 34, *movement, "--save-game", full)
    require(resumed.read_bytes() == full.read_bytes(), "Game state lost across resume")
    play(base, 2, "--save-slot", "2")
    play(base, 5, "--save-slot", "2")
    slot, = user.glob("Saves/*/slot2.aksave")
    backup = Path(str(slot) + ".bak")
    first = backup.read_bytes()
    broken = bytearray(slot.read_bytes())
    broken[-3] ^= 128
    slot.write_bytes(broken)
    recovery = play(base, 0, "--load-slot", "2")
    require("recovered" in recovery and "ticks=2" in recovery, recovery)
    play(base, 9, "--save-slot", "2")
    require(backup.read_bytes() == first, "A damaged primary displaced the valid backup")
    invalid = work / "invalid.aksave"
    for payload in (b"", first[:-1], bytes(broken), first + b"bad", first[:8]+b"\x02"+first[9:]):
        invalid.write_bytes(payload)
        play(base, 0, "--load-game", invalid, fail=True)
    for bad in ("-1", "7", "999", "xyz"):
        play(base, 0, "--save-slot", bad, fail=True)
    other = work / "other.akscene"
    other.write_bytes(BASE.replace("Controls", "Other").encode())
    play(other, 0, "--load-game", saved, fail=True)
    require(base.read_bytes() == BASE.encode(), "The source scene was overwritten")

    custom = work / "Rebound"
    run(a.probe, "--storage", custom)
    restored = play(base, 15, "--hold", "t", "--save-game", resumed, directory=custom)
    require("profile recovered" in restored and saved.read_bytes() == resumed.read_bytes(), restored)
    require("score=0" in play(base, 15, *movement, directory=custom), "Old binding still active")

    script = work / "Scripts/game/logic.dlm"
    script.parent.mkdir(parents=True)
    script.write_text(SCRIPT, encoding="utf-8")
    module = work / "game.akdlm"
    run(sys.executable, Path(__file__).resolve().parents[2] / "scripts/build_scripts.py", script.parents[1],
        "-o", module, "--dlm", a.dlm, "--lib", a.lib)
    scripted = work / "script.akscene"
    code = ("--scripts", module)
    run(a.editor, base, *code, "--headless", "--edit", "select Flag", "--edit", "script.add Keeper",
        "--save", scripted)
    play(scripted, 25, *code, "--hold", "f", "--save-game", full)
    play(scripted, 21, *code, "--load-slot", "4", "--save-game", resumed)
    require(full.read_bytes() == resumed.read_bytes(), "DLM state, timer or queued event diverged")
    play(scripted, 22, *code, "--hold", "m", "--save-game", resumed)
    require(full.read_bytes() == resumed.read_bytes(), "Script load request did not restore at the tick boundary")

    trail = work / "trail.akscene"
    trail.write_bytes(TRAIL.encode())
    play(trail, 100, "--save-game", full)
    play(trail, 44, "--save-game", saved)
    play(trail, 56, "--load-game", saved, "--save-game", resumed)
    require(full.read_bytes() == resumed.read_bytes(), "AI route or dynamic trail diverged")

    physical = work / "physics.akscene"
    shapes = work / "shapes.akscene"
    shapes.write_bytes(BASE.split("script 2")[0].replace('"Gem" 0 0 0.4', '"Gem" 0 -0.75 0').encode())
    run(a.editor, shapes, "--headless", "--edit", "select Hero", "--edit", "set body.type dynamic",
        "--edit", "set body.shape box", "--edit", "select Gem", "--edit", "set body.type static",
        "--edit", "set body.shape box", "--save", physical)
    play(physical, 60, "--save-game", full)
    play(physical, 8, "--save-game", saved)
    play(physical, 52, "--load-game", saved, "--save-game", resumed)
    require(full.read_bytes() == resumed.read_bytes(), "Physics replay diverged")

    assets = work / "Assets"
    assets.mkdir()
    with wave.open(str(assets / "loop.wav"), "wb") as w:
        w.setparams((1, 2, 48000, 0, "NONE", ""))
        w.writeframes(b"".join(struct.pack("<h", int(15500 * math.sin(0.13*i))) for i in range(12000)))
    package = work / "game.akpak"
    track = work / "audio.akscene"
    run(a.editor, "--new-3d", "--headless", "--assets", assets, "--edit", "ui.button Start",
        "--edit", "audio.add loop.wav", "--edit", "audio.set loop on", "--edit", "mixer.set SFX send 0.6",
        "--edit", "timeline.length 1", "--edit", "timeline.key opacity 0 0.5", "--edit", "timeline.key opacity 1 1",
        "--edit", "timeline.key pitch 0 0.9", "--edit", "timeline.key pitch 1 1.3", "--save", track, "--export", package)
    mix, part1, part2 = (work / f"{n}.wav" for n in ("full", "begin", "end"))
    for source, flags in ((track, ("--assets", assets)), (package, ())):
        play(source, 54, *flags, "--audio-out", mix, "--save-game", full)
        play(source, 23, *flags, "--audio-out", part1, "--save-game", saved)
        play(source, 31, *flags, "--audio-out", part2, "--load-game", saved, "--save-game", resumed)
        require(full.read_bytes() == resumed.read_bytes(), "Timeline diverged")
        require(any(pcm(mix)) and pcm(mix) == pcm(part1)+pcm(part2), "PCM discontinuity")
    bmp = work / "menu.bmp"
    profile = custom / "player.akuser"
    config = bytearray(Path(str(profile) + ".bak").read_bytes())
    require(config[:8] == b"AKUSER01" and len(config) == 372, "Profile layout changed")
    struct.pack_into("<I", config, 32, 1)
    struct.pack_into("<I", config, 32 + 7 * 4, 0)
    checksum = 14695981039346656037
    for byte in config[:24] + config[32:]:
        checksum = ((checksum ^ byte) * 1099511628211) & ((1 << 64) - 1)
    struct.pack_into("<Q", config, 24, checksum)
    profile.write_bytes(config)
    play(package, 10, "--audio-out", mix, "--menu", "Audio", "--render", bmp, directory=custom)
    require(not any(pcm(mix)), "Master mute was ignored")
    require(struct.unpack_from("<I", bmp.read_bytes(), 18)[0] == 960, "Window profile not applied")
    frames = set()
    for tab in ("Main", "Video", "Audio", "Controls", "Gamepad", "Saves"):
        play(base, 0, "--menu", tab, "--render", bmp)
        frame = bmp.read_bytes()
        require(frame[:2] == b"BM" and frame.count(b"\xc4\xe5\x69") > 1000, tab)
        frames.add(frame)
    require(len(frames) == 6, "Identical menu screens")
    if a.vulkan:
        for mode in ("vulkan-deferred", "vulkan-hybrid"):
            play(package, 3, "--menu", "Controls", "--renderer", mode, "--render", bmp)
            require(bmp.read_bytes().count(b"\xc4\xe5\x69") > 1000, mode)
    print("S71-S74 controls, saves, recovery, physics, DLM, packages, mixer, timeline and menus OK")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("editor", type=Path)
    parser.add_argument("player", type=Path)
    parser.add_argument("--probe", required=True, type=Path)
    parser.add_argument("--lib", required=True, type=Path)
    parser.add_argument("--dlm", required=True, type=Path)
    parser.add_argument("--vulkan", action="store_true")
    with tempfile.TemporaryDirectory(prefix="ak-play-") as root:
        check(parser.parse_args(), Path(root))
