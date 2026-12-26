"""Sample-level checks of the editor, loose scenes and packaged game."""
import array
import math
from pathlib import Path
import shlex
import struct
import subprocess
import sys
import tempfile
import wave

EDITOR, PLAYER = (Path(arg).resolve() for arg in sys.argv[1:3])


def run(*cmd, reject=False):
    p = subprocess.run([*cmd, "--headless"], capture_output=True, timeout=90)
    if p.returncode not in ((1, 2) if reject else (0,)) or b"DLM native error" in p.stderr:
        raise AssertionError((cmd, p.returncode, p.stdout, p.stderr))
    return p.stdout.decode("utf-8", "replace")


def write_clip(path, bits=16, rate=48000, floating=False, stereo=False, extended=False):
    channels = 2 if stereo else 1
    stride = bits // 8 * channels
    codec = 3 if floating else 1
    fmt = struct.pack("<HHIIHH", 65534 if extended else codec, channels, rate, rate * stride, stride, bits)
    if extended:
        fmt += struct.pack("<HHII", 22, bits, 3 if stereo else 4, codec) + bytes.fromhex("00001000800000aa00389b71")
    samples = bytearray()
    for i in range(rate // 4):
        x = math.cos(2 * math.pi * 400 * i / rate) * 0.5
        for v in ([x, -x] if stereo else [x]):
            if floating:
                samples.extend(struct.pack("<f", v))
            else:
                n = round(v * (1 << (bits - 1))) + (128 if bits == 8 else 0)
                samples.extend(n.to_bytes(bits // 8, "little", signed=bits != 8))
    riff = (b"WAVEJUNK\x03\0\0\0abc\0fmt " + struct.pack("<I", len(fmt)) + fmt +
            b"data" + struct.pack("<I", len(samples)) + samples)
    path.write_bytes(b"RIFF" + struct.pack("<I", len(riff)) + riff)


def pcm(path):
    with wave.open(str(path), "rb") as w:
        assert (w.getframerate(), w.getnchannels(), w.getsampwidth()) == (48000, 2, 2)
        samples = array.array("h", w.readframes(w.getnframes()))
        if sys.byteorder == "big":
            samples.byteswap()
        assert len(samples) == 2 * w.getnframes()
        return samples


def check(work):
    assets = work / "Assets"
    assets.mkdir()
    scene, copy, out = (work / f"{i}.akscene" for i in range(3))
    mix = work / "mix.wav"
    pak = work / "game.akpak"
    clip = assets / "tone.wav"

    def edit(*commands, path=None, save=scene, export=None, render=None, reject=False):
        cmd = [EDITOR, path or "--new-3d", "--assets", assets]
        for c in commands:
            cmd.extend(["--edit", c])
        if save:
            cmd.extend(["--save", save])
        if export:
            cmd.extend(["--export", export])
        if render:
            cmd.extend(["--render", render])
        run(*cmd, reject=reject)

    def play(path=scene, ticks=60, save=None):
        cmd = [PLAYER, path, "--ticks", str(ticks), "--stream-stats", "--audio-out", mix]
        if path != pak:
            cmd.extend(["--assets", assets])
        if save:
            cmd.extend(["--save", save])
        stats = run(*cmd)
        data = pcm(mix)
        assert len(data) == ticks * 1600
        return stats, data

    base = ("ui.button Start", "audio.add tone.wav", "audio.set loop on")
    for bits, rate, floating, stereo, ext in [(8, 8000, False, False, False), (16, 24000, False, False, False),
                                             (24, 44100, False, True, True), (32, 96000, False, False, False),
                                             (32, 48000, True, True, True)]:
        write_clip(clip, bits, rate, floating, stereo, ext)
        edit(*base)
        stats, data = play(ticks=30)
        assert "clips=1" in stats and "starts=1" in stats
        assert 16000 <= data[2400] <= 16400 and abs(data[2401] - (-data[2400] if stereo else data[2400])) <= 1
        assert abs(data[24000] - 16384) < 20 and min(data) < -15000
    valid = clip.read_bytes()
    for corrupt in (valid[:48], valid[:16] + b"\xff" * 4 + valid[20:], valid[:-4] + struct.pack("<f", math.nan)):
        clip.write_bytes(corrupt)
        edit(*base, reject=True, save=None)
        run(PLAYER, scene, "--assets", assets, reject=True)
    write_clip(clip, 16, 24000)
    for command in ("audio.set start 0.25", "audio.set gain -1", "audio.set far 1", "audio.set pitch nan",
                    "audio.set priority 256", "audio.set bus Master", "mixer.set UI ratio 41", "mixer.set Master solo on",
                    "timeline.length 0", "timeline.key pitch 0 0", "timeline.key event 0 3.5",
                    "timeline.key opacity 0 1.1", "timeline.key X -1 1", "timeline.key pan 0 0 unknown"):
        edit(*base, command, reject=True, save=None)
    edit(*base, "audio.set auto off", "audio.set bus Music", "mixer.set Music gain 0.5",
         "timeline.length 1", "timeline.key opacity 1 1", "timeline.key opacity 0 0 smooth",
         "timeline.key play 0.100125", "timeline.key stop 0.900125", "timeline.key event 0.55 87",
         "timeline.seek 0.25", "view.timeline", "prefab.save Audio.akprefab", export=pak, render=work / "track.bmp")
    original = scene.read_bytes()
    assert original.startswith(b"AKSCENE 37\n")
    link = next(line for line in original.splitlines() if line.startswith(b"prefab "))
    assert link.startswith(b'prefab 4 1 "Audio.akprefab" ') and any(map(int, link.split()[-2:]))
    edit("select Start", "view.mixer", path=scene, save=copy, render=work / "mixer.bmp")
    assert original == copy.read_bytes() and (work / "track.bmp").read_bytes() != (work / "mixer.bmp").read_bytes()
    edit("select Start", "timeline.length 0.5", path=scene, save=None, reject=True)
    edit("select Start", "audio.remove", "edit.undo", path=scene, save=copy)
    assert original == copy.read_bytes()
    edit("select Start", "edit.duplicate_selection", "prefab.spawn Audio.akprefab", path=scene, save=copy)
    assert copy.read_bytes().count(b"sound ") == 3 and copy.read_bytes().count(b"key ") == 15
    stats, data = play(copy)
    assert "clips=1" in stats and "starts=3" in stats
    stats, data = play()
    assert "markers=3" in stats and "voices=0" in stats and "timeline=48000" in stats
    assert not any(data[:4806 * 2]) and data[4806 * 2] > 0 and not any(data[43206 * 2:])
    assert 8180 <= max(data) <= 8193 and data[::2] == data[1::2]
    reference = mix.read_bytes()
    clip.unlink()
    play(pak)
    assert mix.read_bytes() == reference
    run(PLAYER, scene, "--assets", assets, reject=True)
    edit(path=scene, export=work / "bad.akpak", save=None, reject=True)
    write_clip(clip, 16, 24000)
    edit("simulate 15", path=scene, save=copy)
    play(ticks=15, save=out)
    assert copy.read_bytes() == out.read_bytes()
    widget = next(shlex.split(line) for line in out.read_text().splitlines() if line.startswith("widget 4 "))
    assert abs(float(widget[-6]) - 0.15625) < 1e-5
    edit("script.run 15", "script.stop", path=scene, save=copy)
    assert copy.read_bytes() == original
    edit("select Start", "prefab.unpack", path=scene, save=copy)
    unlinked = copy.read_bytes()
    assert unlinked.startswith(b"AKSCENE 24\n") and b"\nprefab " not in unlinked
    run(PLAYER, copy, "--assets", assets)
    copy.write_bytes(unlinked.replace(b"AKSCENE 24", b"AKSCENE 23"))
    edit(path=copy, save=None, reject=True)
    for bad in (original.replace(b"tone.wav", b"../tone.wav"),
                original + b"timeline 4000 3\n", original + b"key 4 1 16 26400 0 87\n",
                original.replace(b"timeline 48000", b"timeline 100"), original.replace(b" 0.5 0 22000", b" -1 0 22000")):
        assert bad != original
        copy.write_bytes(bad)
        run(PLAYER, copy, "--assets", assets, reject=True)
    edit(*base, "mixer.set SFX mute on")
    assert not any(play(ticks=3)[1])
    edit(*base, "mixer.set Voice solo on")
    assert not any(play(ticks=3)[1])
    edit(*base, "audio.set pan -1", "audio.set pitch 2")
    data = play(ticks=3)[1]
    assert not any(data[1::2]) and max(data) > 20000 and data[300] < -20000
    spatial = ("select DirectionalLight", "set position.y 0", "set position.z -6", "assets.use tone.wav",
               "audio.set spatial 1", "audio.set far 10")
    edit(*spatial, "set position.x 1")
    right = play(ticks=2)[1]
    assert not any(right[::2]) and max(right[1::2]) > 22000
    edit(*spatial, "set position.x -4")
    left = play(ticks=2)[1]
    assert 3000 < max(left[::2]) < 6000 and not any(left[1::2])
    edit(*spatial, "set position.x 10")
    assert not any(play(ticks=2)[1])
    edit(*base, "mixer.set SFX threshold 0.1", "mixer.set SFX ratio 8")
    compressed = play(ticks=6)[1]
    assert 3000 < max(compressed[-1600:]) < 7000
    edit(*base, "mixer.set SFX cutoff 40")
    assert max(play(ticks=6)[1][-1600:]) < 2500
    edit(*base, "mixer.set SFX send 1", "timeline.key Stop 0.025")
    echo = play(ticks=9)[1]
    assert not any(echo[2400:8054]) and any(echo[8054:])
    edit(*base, "audio.set bus Music", "mixer.set Music duck 1", "select DirectionalLight",
         "audio.add tone.wav", "audio.set bus Voice", "audio.set pan -1")
    ducked = play(ticks=6)[1]
    assert max(ducked[-1600::2]) > 20000 and 1000 < max(ducked[-1599::2]) < 5000
    edit(*base, "audio.set gain 8")
    stats, data = play(ticks=4)
    assert "limited=0 " not in stats and max(data) <= 32735 and min(data) >= -32735
    edit(*base, "audio.set auto off", "timeline.length 0.02", "timeline.loop on",
         "timeline.key play 0", "timeline.key stop 0.01", "timeline.key pan 0 -1 step", "timeline.key pan 0.01 1")
    stats, data = play(ticks=6)
    assert "starts=6" in stats and "markers=11" in stats
    for i in range(5):
        assert max(data[i * 1920:i * 1920 + 960:2]) > 20000 and not any(data[i * 1920 + 960:(i + 1) * 1920])
    edit("ui.text Title", "timeline.key opacity 0 0", "timeline.key opacity 1 1")
    assert not any(play(ticks=2)[1])
    run(PLAYER, scene, "--audio-out", mix, reject=True)


with tempfile.TemporaryDirectory() as temp:
    check(Path(temp))
print("PCM, float, resampling, cue offsets, buses, pan, limiter, loop, UI, prefabs and AKPAK passed")
