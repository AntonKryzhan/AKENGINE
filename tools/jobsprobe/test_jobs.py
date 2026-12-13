"""S87-S90 serial/parallel equivalence and frame ownership checks."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def run(binary, scene, *args, reject=False, assets=ROOT / "assets"):
    cmd = [binary, scene, "--assets", assets, "--headless", *args]
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
    log = p.stdout.decode("utf-8", "replace")
    if p.returncode not in ((1, 2) if reject else (0,)) or any(
        flag in log for flag in ("DLM native error", "Validation Error", "VUID-", "SYNC-HAZARD")
    ):
        raise AssertionError((cmd, p.returncode, log))


def populate(path):
    lines = ['AKSCENE 22', 'name "Hierarchy"', 'entity 1 1 "Eye" 0 0 -12 0 0 0 1 1 1',
             'camera 1 1 60 0.05 500 1', 'entity 2 1 "Root" 0 0 0 0 0 0 1 1 1',
             'script 2 1 spin 0 1 0 30 1 0 0 0 0']
    for i in range(1024):
        x, y = (i % 32 - 16) / 3, (i // 32 - 16) / 3
        lines += [f'entity {i+3} 1 "Box{i}" {x} {y} 0 0 0 0 0.12 0.12 0.12',
                  f'mesh {i+3} 1 "builtin:cube" "builtin:default"',
                  f'parent {i+3} 1 {2 if i < 512 else i-509} 1']
    path.write_text("\n".join(lines)+"\n", encoding="utf-8")


def compare(binary, scene, directory, mode):
    trace, bmp, saved = (directory / name for name in ("jobs.json", "jobs.bmp", "after.akscene"))
    baseline = None
    for workers in (0, 1, 4):
        opts = ["--workers", str(workers), "--profile", trace, "--render", bmp]
        if mode == "editor":
            opts += ["--edit", "script.run 3"]
        else:
            opts += ["--ticks", "3", "--renderer", mode, "--profile-frames", "3", "--save", saved]
        run(binary, scene, *opts)
        snapshot = (bmp.read_bytes(), saved.read_bytes() if mode != "editor" else b"")
        assert snapshot[0][:2] == b"BM"
        if baseline is None:
            baseline = snapshot
        assert snapshot == baseline, (mode, workers, "image or scene changed")
        profile = json.loads(trace.read_bytes())["akProfile"]
        rows = profile["samples"]
        frames = [r for r in rows if r["kind"] in ("editor", "frame")]
        ticks = [r for r in rows if r["kind"] == "tick"]
        assert len(ticks) == 3 and len(frames) == (1 if mode == "editor" else 3)
        if workers == 0:
            assert all(not r["workers"] and not r["ecsJobs"] and not r["renderJobs"] for r in rows)
        else:
            assert all(r["workers"] == workers and r["ecsItems"] == r["ecsChanges"] == 1024
                       and r["ecsWaves"] == 2 and r["ecsJobs"] >= 2 for r in ticks), ticks[-1]
            assert all(r["workers"] == workers and r["renderItems"] >= 1024
                       and r["renderJobs"] >= 2 for r in frames), frames[-1]
        if mode in ("vulkan-deferred", "vulkan-hybrid"):
            assert profile["summary"]["gpuSamples"] == 3 and profile["summary"]["gpuMissed"] == 0
            assert not frames[0]["prepareAheadNs"] and all(r["prepareAheadNs"] for r in frames[1:])
            assert all(r["framesInFlight"] == 1 for r in frames)
            assert all(not r["gpu"]["Readback"] for r in frames[:-1]) and frames[-1]["gpu"]["Readback"]
    print(mode, "1024 render objects, 2 ECS levels, workers 0/1/4 identical")


def compare_vertices(player, root, canvas):
    scene, trace, bmp = (root / name for name in ("vertices.akscene", "vertices.json", "vertices.bmp"))
    lines = ['AKSCENE 8', 'name "Vertices"', 'entity 1 1 "Eye" 0 0 -12 0 0 0 1 1 1', 'camera 1 1 60 0.05 500 1']
    if canvas:
        lines[2] = 'entity 1 1 "Eye" 0 0 0 0 0 0 1 1 1'
        lines.append('camera2d 1 1 15')
        for i in range(1089):
            x, z = (i % 33 - 16) / 3, (i // 33 - 16) / 3
            lines += [f'entity {i+2} 1 "Sprite{i}" {x} 0 {z} 0 {i%180} 0 0.24 1 0.24',
                      f'mesh {i+2} 1 "builtin:plane" "builtin:default"',
                      f'sprite {i+2} 1 {i%5} 0.5 0.5 1 0.5 0.2 0.8 1 1 0 1 0 {i%8} 0']
    else:
        lines += ['entity 2 1 "Grid" 0 0 0 0 0 0 1 1 1', 'mesh 2 1 "grid.obj" "builtin:default"']
        obj = []
        for i in range(1024):
            x, y = (i % 32 - 16) / 4, (i // 32 - 16) / 4
            k = 3*i+1
            obj += [f'v {x} {y} 0', f'v {x} {y+.2} 0', f'v {x+.2} {y} 0', f'f {k} {k+1} {k+2}']
        (root / "grid.obj").write_text("\n".join(obj)+"\n", encoding="utf-8")
    scene.write_text("\n".join(lines)+"\n", encoding="utf-8")
    mode = "vulkan-deferred" if canvas else "software"
    for workers in (0, 4):
        run(player, scene, "--renderer", mode, "--workers", str(workers), "--profile", trace,
            "--render", bmp, assets=root)
        row = json.loads(trace.read_bytes())["akProfile"]["samples"][-1]
        if workers == 0:
            baseline = bmp.read_bytes()
            assert not row["renderJobs"]
        else:
            assert row["renderItems"] == (4356 if canvas else 3072) and row["renderJobs"] > 1, row
            assert baseline == bmp.read_bytes()
    print(mode, row["renderItems"], "serial/parallel vertices identical")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("editor", type=Path)
    parser.add_argument("player", type=Path)
    parser.add_argument("--vulkan", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="ak-jobs-") as directory:
        root = Path(directory)
        scene = root / "jobs.akscene"
        populate(scene)
        for binary in (args.player, args.editor):
            for bad in (("17",), ("-1",), ("four",), ("0", "--workers", "2"), ()):
                run(binary, scene, "--workers", *bad, reject=True)
        compare(args.player, scene, root, "software")
        compare(args.editor, scene, root, "editor")
        compare_vertices(args.player, root, False)
        if args.vulkan:
            compare_vertices(args.player, root, True)
            for mode in ("vulkan", "vulkan-deferred", "vulkan-hybrid"):
                compare(args.player, scene, root, mode)


if __name__ == "__main__":
    main()
