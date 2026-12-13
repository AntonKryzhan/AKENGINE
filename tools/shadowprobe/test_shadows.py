"""S99-S102 virtual shadow residency, PCSS and contact regressions."""
import argparse
import json
from pathlib import Path
import struct
import subprocess
import tempfile


def scene(root, *, pins=False, sun=True):
    path = root / "level.akscene"
    lines = ["AKSCENE 6", 'name "Shadows"', 'entity 1 1 "Eye" 0 2 -2 14 0 0 1 1 1',
             "camera 1 1 56 0.05 500 1", f'entity 2 1 "Sun" 0 10 0 {"41 96" if pins else "53 45"} 0 1 1 1',
             'entity 3 1 "Floor" 0 -0.15 6 0 0 0 21 0.3 20', 'mesh 3 1 "builtin:cube" "builtin:default"']
    if sun:
        lines.append("light 2 1 directional 5 1 0.96 0.88 10 20 35")
    if pins:
        for i in range(32):
            x, z = (i%8-3.5)*.45, 2+(i//8)*.9
            lines += [f'entity {i+4} 1 "Pin{i}" {x} 0.075 {z} 0 0 0 0.028 0.15 0.028',
                      f'mesh {i+4} 1 "builtin:cube" "builtin:default"']
    else:
        lines += ['entity 4 1 "Cube" 0 1 4 0 15 0 1.5 2 1.5', 'mesh 4 1 "builtin:cube" "builtin:default"',
                  'entity 5 1 "Ball" -2 1 6 0 0 0 1.2 1.2 1.2', 'mesh 5 1 "builtin:sphere" "builtin:default"',
                  'entity 6 1 "Tip" 2 0.45 3.8 0 0 0 0.1 0.9 0.1', 'mesh 6 1 "builtin:cube" "builtin:default"']
    path.write_text("\n".join(lines)+"\n", encoding="utf-8")
    return path


def run(host, level, *args, reject=False):
    cmd = [host, level, "--headless", "--assets", level.parent, *args]
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=180)
    log = p.stdout.decode("utf-8", "replace")
    if p.returncode not in ((1, 2) if reject else (0,)) or any(
        tag in log for tag in ("VUID-", "SYNC-HAZARD", "Validation Error", "DLM native error")
    ):
        raise AssertionError((cmd, p.returncode, log))
    return log


def capture(host, level, *args, editor=False, renderer="vulkan-hybrid", frames=4):
    trace, bmp = level.with_suffix(".json"), level.with_suffix(".bmp")
    trace.unlink(missing_ok=True)
    bmp.unlink(missing_ok=True)
    params = ["--edit", f"profile.vulkan {frames}"] if editor else [
        "--renderer", renderer, "--profile-frames", str(frames), "--stream-stats"]
    log = run(host, level, *params, *args, "--render", bmp, "--profile", trace)
    if not editor:
        assert " shadowCacheHits=" in log and " shadowRedrawn=" in log, log
    rows = [r for r in json.loads(trace.read_bytes())["akProfile"]["samples"] if r["shadowBytes"]]
    assert len(rows) == frames
    for r in rows:
        assert r["shadowResident"] == min(r["shadowRequested"], r["shadowCapacity"])
        assert r["shadowRedrawn"] + r["shadowCacheHits"] == r["shadowResident"]
        assert bool(r["shadowDraws"]) == bool(r["shadowRedrawn"])
        assert r["shadowInstances"] >= r["shadowDraws"]
    image = bmp.read_bytes()
    assert image[:2] == b"BM" and len(image) > 1024
    return rows, image[struct.unpack_from("<I", image, 10)[0]:]


def gpu(root, level, editor, player):
    warm, reference = capture(player, level)
    assert warm[0]["shadowRequested"] > 256 and warm[0]["shadowRedrawn"] == 256
    assert warm[1]["shadowFeedback"] > 0 and warm[1]["shadowCacheHits"] > 0
    assert warm[-1]["shadowCacheHits"] == 256 and warm[-1]["shadowFlags"] == 3
    cold, full = capture(player, level, "--no-shadow-cache")
    assert all(r["shadowRedrawn"] == 256 for r in cold) and reference == full
    print("GPU feedback, 256 pages reused, cached and full redraws identical")
    disabled, direct = capture(player, level, "--no-shadows", frames=1)
    assert disabled[-1]["shadowCapacity"] == 0
    assert sum(a < b for a, b in zip(reference, direct)) > 1000
    pcf, sharp = capture(player, level, "--no-pcss")
    assert pcf[-1]["shadowFlags"] == 2 and sharp != reference
    edit, _ = capture(editor, level, "--shadow-pages", "96", editor=True)
    assert edit[-1]["shadowResident"] == 96 and edit[-1]["shadowCacheHits"] > 0
    print("Sun occlusion, PCSS and editor page limit OK")
    pins = scene(root, pins=True)
    tight, contact = capture(player, pins, "--shadow-pages", "64", renderer="vulkan-deferred")
    plain, no_contact = capture(player, pins, "--shadow-pages", "64", "--no-contact-shadows", renderer="vulkan-deferred")
    assert tight[-1]["shadowBytes"] < warm[-1]["shadowBytes"] and tight[-1]["shadowResident"] == 64
    assert plain[-1]["shadowFlags"] == 1 and sum(a < b for a, b in zip(contact, no_contact)) > 10
    dark, _ = capture(player, scene(root, sun=False), frames=2)
    assert all(r["shadowRequested"] == r["shadowDraws"] == 0 for r in dark)
    print("Screen-space contacts, coarse fallback and empty light list OK")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("editor", type=Path)
    parser.add_argument("player", type=Path)
    parser.add_argument("--vulkan", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        level = scene(root)
        for host in (args.editor, args.player):
            for bad in (("--shadow-pages",), ("--shadow-pages", "63"), ("--shadow-pages", "257"),
                        ("--shadow-pages", "96.5"), ("--shadow-pages", "64", "--shadow-pages", "80"),
                        ("--no-shadows", "--no-shadows"), ("--no-contact-shadows", "--no-contact-shadows")):
                run(host, level, *bad, reject=True)
            run(host, level, "--shadow-pages", "256", "--no-pcss", "--no-contact-shadows", "--no-shadow-cache")
        print("Shadow arguments OK")
        if args.vulkan:
            gpu(root, level, args.editor, args.player)


if __name__ == "__main__":
    main()
