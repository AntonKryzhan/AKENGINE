"""S95-S98 virtual texture sampling, transfer limits and adaptive quality."""
import argparse
import json
from pathlib import Path
import struct
import subprocess
import tempfile


def run(binary, scene, *args, reject=False):
    cmd = [binary, scene, "--headless", "--assets", scene.parent, *args]
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=150)
    log = p.stdout.decode("utf-8", "replace")
    if p.returncode not in ((1, 2) if reject else (0,)) or any(
        tag in log for tag in ("VUID-", "SYNC-HAZARD", "Validation Error", "DLM native error")
    ):
        raise AssertionError((cmd, p.returncode, log))
    return log


def world(root):
    path = root / "paging.akscene"
    path.write_text('AKSCENE 6\nname "Paging"\nentity 1 1 "Eye" 0 0 0 0 0 0 1 1 1\n'
                    'camera 1 1 60 0.05 500 1\nentity 2 1 "Box" 0 0 6 0 0 0 5 5 0.2\n'
                    'mesh 2 1 "builtin:cube" "wall.mtl"\n', encoding="utf-8")
    return path


def pattern(root, width, height):
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, width, height, 32, 40)
    with (root / "wall.tga").open("wb") as stream:
        stream.write(header)
        for y in range(height):
            stream.write(b"".join(bytes((x % 256, y % 256, 32 if (x//7+y//5) % 2 else 224, 255))
                                  for x in range(width)))


def material(root, uv="", opacity=1):
    (root / "wall.mtl").write_text(f"newmtl Wall\nKd 1 1 1\nd {opacity}\nmap_Kd {uv} wall.tga\n", encoding="ascii")


def capture(binary, scene, count, *args, editor=False, renderer="vulkan-deferred"):
    trace, bmp = scene.with_suffix(".json"), scene.with_suffix(".bmp")
    trace.unlink(missing_ok=True)
    bmp.unlink(missing_ok=True)
    options = ["--edit", f"profile.vulkan {count}"] if editor else [
        "--renderer", renderer, "--profile-frames", str(count), "--stream-stats"]
    log = run(binary, scene, "--profile", trace, "--render", bmp, *options, *args)
    if not editor:
        assert " textureBytes=" in log and " pageUploads=" in log, log
    profile = json.loads(trace.read_bytes())["akProfile"]
    samples = [r for r in profile["samples"] if r["textureBudget"]]
    assert len(samples) == count
    for row in samples:
        assert 0 < row["textureBytes"] <= row["textureBudget"]
        assert row["pageHits"] + row["pageMisses"] == row["pageRequests"]
        assert row["pageUploads"] + row["pageBacklog"] == row["pageMisses"]
        assert row["residentPages"] <= row["pageCapacity"] and row["qualityStep"] <= 4
    image = bmp.read_bytes()
    assert image[:2] == b"BM" and len(image) > 1024
    return samples, image[struct.unpack_from("<I", image, 10)[0]:]


def compare(actual, reference):
    assert len(actual) == len(reference)
    delta = [abs(a-b) for a, b in zip(actual, reference) if a != b]
    assert max(delta, default=0) <= 5 and sum(delta) < len(actual)*.08, (max(delta, default=0), sum(delta))
    assert len(set(reference)) > 32


def bc3(root, scene, player):
    pattern(root, 259, 137)
    material(root)
    defaults = root / "defaults.aksettings"
    run(player, scene, "--save-settings", defaults)
    settings = root / "test.aksettings"
    for enabled in (0, 1):
        settings.write_bytes(defaults.read_bytes()+f"graphics.textureBC3={enabled}\n".encode())
        rows, pixels = capture(player, scene, 2, "--no-vt", "--settings", settings)
        size = rows[-1]["textureBytes"]
        if not enabled:
            reference, raw = pixels, size
            continue
        if size == raw:
            compare(pixels, reference)
            print("BC3 unavailable, uncompressed fallback OK")
            return
        assert 0 < size < raw and len(reference) == len(pixels)
        error = sum(abs(a-b) for a, b in zip(pixels, reference))/len(pixels)
        assert error < 3, error
        print("BC3 odd extents OK, bytes", raw, "to", size, "mean delta", error)


def gpu(root, scene, player, editor):
    bc3(root, scene, player)
    pattern(root, 1025, 769)
    material(root)
    direct, expected = capture(player, scene, 1, "--no-vt")
    assert not direct[0]["virtualTextures"] and not direct[0]["texturePageBytes"]
    rows, image = capture(player, scene, 5, "--vt")
    assert rows[0]["virtualPages"] == 80 and rows[0]["texturePageBytes"] == 67600
    assert rows[1]["pageUploads"] > 0 and rows[-1]["pageRequests"] > 0
    assert not rows[-1]["pageMisses"] and not rows[-1]["texturePageBytes"]
    compare(image, expected)
    _, image = capture(player, scene, 1, "--vt", "--texture-upload-kb", "8192")
    compare(image, expected)
    print("Odd extents and mip filtering OK, warm pages", rows[-1]["residentPages"], "of", rows[-1]["virtualPages"])
    limited, _ = capture(player, scene, 5, "--vt", "--texture-upload-kb", "133")
    assert all(0 < r["texturePageBytes"] <= 133*1024 and r["pageUploads"] <= 2 for r in limited[1:])
    assert limited[-1]["residentPages"] == 8 and limited[-1]["pageBacklog"] > 0
    tight, _ = capture(player, scene, 12, "--vram-mb", "1")
    assert all(r["textureBudget"] == 1048576 and r["textureBytes"] < r["textureSourceBytes"] for r in tight)
    assert any(r["pageBacklog"] for r in tight) and tight[-1]["mipBiasHalfSteps"] >= 2
    assert not tight[-1]["pageBacklog"] and not tight[-1]["pageUploads"]
    print("Budget, transfer limit and pressure recovery OK,", tight[-1]["textureBytes"], "bytes")
    material(root, "-s 0.2 0.2 -o 0.12 0.34 -clamp on")
    sparse, image = capture(player, scene, 4, "--vt", "--target-fps", "60")
    _, expected = capture(player, scene, 1, "--no-vt")
    assert 0 < sparse[-1]["residentPages"] < rows[-1]["residentPages"]//2
    assert sparse[-1]["qualityTargetNs"] == 1000000000//60
    compare(image, expected)
    edit, _ = capture(editor, scene, 4, "--vt", "--vram-mb", "4", editor=True)
    assert edit[-1]["virtualTextures"] == 1 and edit[-1]["pageHits"] > 0
    material(root, "-s 1.75 1.25 -o -0.15 -0.1", .8)
    translucent, image = capture(player, scene, 4, "--vt", renderer="vulkan-hybrid")
    _, expected = capture(player, scene, 1, "--no-vt", renderer="vulkan-hybrid")
    assert translucent[-1]["pageHits"] > 0
    compare(image, expected)
    print("Partial UVs, clamp, repeat, transparent Hybrid and editor OK")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("editor", type=Path)
    parser.add_argument("player", type=Path)
    parser.add_argument("--vulkan", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        scene = world(root)
        pattern(root, 17, 13)
        material(root)
        for binary in (args.player, args.editor):
            for bad in (("--vt", "--no-vt"), ("--vram-mb", "0"), ("--vram-mb", "8193"), ("--vram-mb",),
                        ("--texture-upload-kb", "66"), ("--texture-upload-kb", "1.5"), ("--target-fps", "361"),
                        ("--target-fps", "14"), ("--auto-quality", "--target-fps", "120")):
                run(binary, scene, *bad, reject=True)
            run(binary, scene, "--vt", "--vram-mb", "16", "--texture-upload-kb", "256", "--auto-quality")
        print("Texture and quality arguments OK")
        if args.vulkan:
            gpu(root, scene, args.player, args.editor)


if __name__ == "__main__":
    main()
