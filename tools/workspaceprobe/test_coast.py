"""Coastal terrain, spectral water and cloud regressions in Editor and Player."""
import argparse
from pathlib import Path
import re
import struct
import subprocess
import tempfile


def run(*cmd, reject=False):
    p = subprocess.run([*cmd, "--headless"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=180)
    log = p.stdout.decode("utf-8", "replace")
    if p.returncode not in ((1, 2) if reject else (0,)) or any(
        flag in log for flag in ("DLM native error", "Validation Error", "VUID-", "SYNC-HAZARD")
    ):
        raise AssertionError((cmd, p.returncode, log))
    return log


def check(root, editor, player, vulkan):
    assets = root / "Assets"
    assets.mkdir()
    eye = root / "eye.akscene"
    eye.write_text('AKSCENE 6\nname "Lagoon"\nentity 1 1 "Eye" 0 3 -8 8 0 0 1 1 1\ncamera 1 1 60 0.05 500 1\n')
    package = root / "coast.akpak"

    def edit(name, *commands, export=False):
        scene = root / (name + ".akscene")
        options = [opt for command in commands for opt in ("--edit", command)]
        if export:
            options.extend(("--export", package))
        run(editor, eye, "--assets", assets, *options, "--save", scene)
        return scene

    def capture(path, gpu, ticks=60):
        out = root / "frame.bmp"
        out.unlink(missing_ok=True)
        options = [] if path.suffix == ".akpak" else ["--assets", assets]
        if gpu:
            options.extend(("--no-volumetrics", "--renderer", "vulkan-deferred"))
        else:
            options.extend(("--renderer", "software"))
        log = run(player, path, *options, "--render", out, "--stream-stats", "--ticks", str(ticks))
        data = out.read_bytes()
        assert data[:2] == b"BM" and struct.unpack_from("<iiHH", data, 18) == (1280, -720, 1, 32)
        size = re.search(r"lightingBufferBytes=(\d+)", log) if gpu else None
        return data[54:], int(size[1]) if size else 0

    land = ("scene.new_terrain 48 64 0 42", "set position.y -0.5", "set position.z 21")
    swell = ("environment sea swell", "environment cycle 0", "environment hour 11")
    coast = edit("coast", *land, "terrain.graph coast", *swell, export=True)
    alpine = edit("alpine", *land, "terrain.graph alpine", *swell)
    for path in (coast, alpine):
        text = path.read_text()
        assert text.startswith("AKSCENE 28\n") and "terrain 2 1 64 48 42" in text
        invalid = root / "legacy.akscene"
        invalid.write_text(text.replace("AKSCENE 28", "AKSCENE 27"))
        run(editor, invalid, "--assets", assets, reject=True)
        run(player, invalid, "--assets", assets, "--ticks", "1", reject=True)
    water = edit("swell", *swell)
    flat = edit("flat", *swell, "environment waves 0")
    clear = edit("clear", *swell, "environment clouds 0")
    still = edit("still", *swell, "environment waves 0", "environment clouds 0")
    for preset in ("calm", "gale"):
        path = edit(preset, "environment sea " + preset)
        assert path.read_text().startswith("AKSCENE 17\n")
    for gpu in ([False, True] if vulkan else [False]):
        island, _ = capture(coast, gpu)
        assert island == capture(package, gpu)[0] and island != capture(alpine, gpu)[0]
        ocean, both = capture(water, gpu)
        clouds, sky = capture(flat, gpu)
        waves, sea = capture(clear, gpu)
        calm, base = capture(still, gpu)
        assert ocean[:1280*100*4] != waves[:1280*100*4] and ocean[-1280*120*4:] != clouds[-1280*120*4:]
        assert ocean != capture(water, gpu, 120)[0] and calm == capture(still, gpu, 120)[0]
        if gpu:
            assert both > max(sky, sea) and min(sky, sea) > base and both + base == sky + sea
            eye.write_text(eye.read_text().replace("0 3 -8 8", "0 2 -3 42"))
            pool = edit("pool", "scene.new_terrain 48 32 0 42", "set position.y -1.6", *swell,
                        "environment clouds 0", "environment hour 12")
            projected, _ = capture(pool, True, 50)
            assert projected == capture(pool, True, 50)[0]
            # Contrast at a two-pixel separation on submerged ground, away from the sky.
            offsets = ((y*1280+x)*4+1 for y in range(260, 620) for x in range(160, 1120))
            contrast = sum(abs(projected[i+8]-projected[i]) for i in offsets) / (360*960)
            assert 2.5 < contrast < 24, ("caustic contrast", contrast)
        print("Coast, Alpine, package parity, wave motion and cloud toggles OK", "Vulkan" if gpu else "CPU")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("editor", type=Path)
    parser.add_argument("player", type=Path)
    parser.add_argument("--vulkan", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(tmp), args.editor, args.player, args.vulkan)
