"""Run on a cooked project: python tools/s10probe/s10.py --player ak_player.exe --game Alderwater --out s10"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import statistics
import struct
import subprocess
import sys

VIEWS = ("Alderwater", "Field", "Grove", "Oak")
PATHS = {"reference": 0, "cpu": 1, "shared": 2, "subgroup": 3}
ADAPTER = ("vkDeviceType", "vkVendorId", "vkDeviceId", "vkDriverVersion")
COUNTERS = (
    "gpuInstances", "hiZOccluders", "indirectCommands", "indirectCalls", "nonemptyDraws",
    "meshletCommands", "meshletsTested", "meshletsRejected", "lod0", "lod1", "lod2",
    "frustumRejected", "occluded", "visibleTriangles", "terrainPatches", "terrainCulled",
    "terrainTriangles", *(f"terrainLod{i}" for i in range(6)),
)


def require(condition, detail):
    if not condition:
        raise ValueError(detail)


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def fixed_view(game, name, out):
    src = game / "Scenes" / ("Alderwater.akscene" if name == "Grove" else f"{name}.akscene")
    lines = src.read_text(encoding="utf-8-sig").splitlines()
    cameras = [i for i, line in enumerate(lines) if line.startswith('entity 1 1 "View" ')]
    projection = [line for line in lines if line.startswith("camera 1 1 ")]
    require(len(cameras) == len(projection) == 1, f"{src}: missing or ambiguous View camera")
    if name == "Grove":
        # Match the existing Grove viewpoint. An authoritative worldpos would override its translation.
        require(not any(s.startswith("worldpos 1 1 ") for s in lines), "Unexpected camera worldpos")
        lines[cameras[0]] = 'entity 1 1 "View" -8 12 74 -6 0 0 1 1 1'
    path = out / f"{name}.akscene"
    path.write_bytes(("\n".join(lines) + "\n").encode())
    return path, [lines[cameras[0]], projection[0]]


def percentiles(values):
    ordered = sorted(values)
    require(ordered and all(type(v) is int and v >= 0 for v in ordered), "Invalid counters")
    return {f"p{p}": ordered[(len(ordered) * p - 1) // 100] for p in (50, 95, 99)}


def analyze(profile, mode, warmup, frames):
    # ak_vk_render_series overlaps next-frame preparation with GPU work.
    # Use consecutive completion timestamps, not the sum of CPU and GPU zones.
    # The final render captures pixels + counters. Exclude it from warm samples.
    count = warmup + frames + 1
    s = profile["summary"]
    rows = [r for r in profile["samples"] if r["kind"] == "frame"]
    require(profile["version"] == 1 and count == s["frames"] == len(rows), "Truncated frame history")
    require(s["failures"] == s["gpuMissed"] == 0 and s["gpuSamples"] == count, "Profile lost GPU frames")
    require(warmup >= 1 and frames > 0, "Need a preceding frame and measured frames")
    require(all(a["id"] + 1 == b["id"] and a["endNs"] < b["endNs"]
                for a, b in zip(rows, rows[1:])), "Inconsistent frame timeline")
    for r in rows:
        require(r["gpuStatus"] == "measured" and r["gpuNs"] == sum(r["gpu"].values()) > 0,
                f"Missing GPU time on frame {r['id']}")
        require(r["cpuNs"] == sum(r["cpu"].values()) and r["cpu"]["Scene preparation"] > 0,
                f"Invalid CPU timings on frame {r['id']}")
        require(r["qualityStep"] == 0 and r["qualityTargetNs"] == 0, "Dynamic quality enabled")
        require(r["vkAllocated"] >= r["vkDeviceLocal"] > 0, "Device allocation counters missing")
        if mode in PATHS:
            require(r["visibilityPath"] == PATHS[mode], f"{mode} fell back on frame {r['id']}")
        if mode != "stock":
            require(r["visibilityPath"] in PATHS.values(), "Unknown visibility path")
    last = rows[-1]
    counters = {k: last[k] for k in COUNTERS}
    require(sum(last[k] for k in ("lod0", "lod1", "lod2", "frustumRejected", "occluded"))
            == last["gpuInstances"] > 0, "Visibility accounting mismatch")
    require(sum(last[f"terrainLod{i}"] for i in range(6)) + last["terrainCulled"] == last["terrainPatches"],
            "Terrain accounting mismatch")
    require(last["meshletsRejected"] <= last["meshletsTested"]
            and 0 < last["nonemptyDraws"] <= last["indirectCommands"]
            and last["visibleTriangles"] > last["terrainTriangles"], "Missing indirect work")
    warm = rows[warmup:-1]
    measures = {
        "frameNs": [rows[i]["endNs"] - rows[i-1]["endNs"] for i in range(warmup, count-1)],
        "scenePreparationNs": [r["cpu"]["Scene preparation"] for r in warm],
        "gpuNs": [r["gpuNs"] for r in warm],
        "gpuCullNs": [r["gpu"]["Cull + VFX"] for r in warm],
        "gpuWaitNs": [r["cpu"]["GPU wait"] for r in warm],
        "fenceWaitNs": [r["fenceWaitNs"] for r in warm],
        "uploadBytes": [r["upload"] for r in warm],
    }
    adapter = None
    if mode != "stock" or all(key in last for key in ADAPTER):
        adapter = {key: last[key] for key in ADAPTER}
        require(all(all(r[k] == v for k, v in adapter.items()) for r in rows), "Changing adapter")
        require(any(adapter.values()), "Missing Vulkan adapter ID")
    if mode != "stock" or "readbackBytes" in last:
        require(last["readbackBytes"] > 0, "Missing captured frame readback counter")
        measures["readbackBytes"] = [r["readbackBytes"] for r in warm]
    fx = {}
    if "waveVisibility" in last:
        for r in rows:
            require(r["waveVisibility"] in (0, 1) and
                    0 <= r["countedCalls"] <= r["indirectCalls"] and
                    r["countedCalls"] <= r["countedSlots"] <= r["indirectCommands"] and
                    bool(r["countedCalls"]) == bool(r["countedSlots"]),
                    f"Invalid indirect draw accounting on frame {r['id']}")
        fx = {k: last[k] for k in ("waveVisibility", "countedCalls", "countedSlots")}
        measures["packetSavedBytes"] = [r["packetSavedBytes"] for r in warm]
    return {
        "warm": {key: percentiles(values) for key, values in measures.items()},
        "gpuPassNs": {key: percentiles([r["gpu"][key] for r in warm]) for key in last["gpu"]
                      if any(r["gpu"][key] for r in warm)},
        "capturedReadbackBytes": last.get("readbackBytes"),
        "initialUploadBytes": rows[0]["upload"],
        "workerLanes": max(r["workers"] for r in warm),
        "renderJobs": percentiles([r["renderJobs"] for r in warm]),
        "renderItems": percentiles([r["renderItems"] for r in warm]),
        "trackedDeviceLocalPeakBytes": max(r["vkDeviceLocal"] for r in rows),
        "vkPeakAllocatedBytes": s["vkPeak"],
        "paths": sorted({r["visibilityPath"] for r in rows}) if mode != "stock" else None,
        "measuredPaths": sorted({r["visibilityPath"] for r in warm}) if mode != "stock" else None,
        "qualityStep": last["qualityStep"], "adapter": adapter,
        "counters": counters, "fx": fx,
    }


def capture(executable, scene, assets, settings, out, mode, args):
    out.mkdir()
    (out / "user").mkdir()
    command = [str(executable), str(scene), "--assets", str(assets), "--user-dir", "user",
               "--renderer", "vulkan-deferred", "--headless", "--workers", str(args.workers), "--no-vt",
               "--stream-stats", "--render", "view.bmp", "--profile", "trace.json",
               "--profile-frames", str(args.warmup + args.frames + 1)]
    if settings:
        command.extend(["--settings", str(settings)])
    if args.smoke:
        command.append("--no-shadows")
    if mode != "stock":
        command.extend(["--visibility", mode])
    with (out / "log.txt").open("wb") as log:
        proc = subprocess.run(command, cwd=out, stdout=log, stderr=subprocess.STDOUT, timeout=args.timeout)
    output = (out / "log.txt").read_bytes()
    require(not proc.returncode and not any(s in output for s in
            (b"Validation Error", b"DLM native error", b"VUID-", b"SYNC-HAZARD")),
            f"Failed {mode} ({proc.returncode}), see {out}/log.txt")
    streaming = re.search(rb"(?m)^Streaming updates=.*", output)
    require(streaming and re.search(rb"\bfailed=0\b", streaming[0]) and
            re.search(rb"\bblocked=0\b", streaming[0]), f"Missing or failed asset streaming in {out}/log.txt")
    row = analyze(json.loads((out / "trace.json").read_bytes())["akProfile"], mode, args.warmup, args.frames)
    image = out / "view.bmp"
    with image.open("rb") as stream:
        header = stream.read(34)
        require(len(header) == 34, f"Truncated {image}")
        magic, offset, width, height, planes, bits, compression = struct.unpack("<2s8xI4xiiHHI", header)
        require((magic, planes, bits, compression) == (b"BM", 1, 32, 0) and width > 0 and height != 0
                and offset >= 54 and image.stat().st_size == offset + width * abs(height) * 4,
                f"Invalid {image}")
        row["resolution"] = [width, abs(height)]
    row.update(mode=mode, command=command, imageSha256=digest(image), sceneSha256=digest(scene),
               settingsSha256=digest(settings) if settings else None)
    return row


def same_work(reference, row):
    for field in ("sceneSha256", "settingsSha256", "qualityStep", "counters", "imageSha256"):
        if reference[field] != row[field]:
            detail = field
            if field == "counters":
                detail = ", ".join(k for k in COUNTERS if reference[field][k] != row[field][k])
            raise ValueError(f"{row['mode']} differs from {reference['mode']} in {detail}")
    for field in ("countedCalls", "countedSlots"):
        if field in reference["fx"] and field in row["fx"]:
            require(reference["fx"][field] == row["fx"][field], f"{row['mode']} changed {field}")


def compare(runs, modes):
    # Repeated runs are the statistical unit. A single fast pass never qualifies a default.
    result = {}
    for mode in modes:
        samples = [r["warm"]["frameNs"] for r in runs if r["mode"] == mode]
        stats = {key: [r[key] for r in samples] for key in ("p50", "p95", "p99")}
        median = {key: statistics.median(v) for key, v in stats.items()}
        if mode == modes[0]:
            baseline = stats
            base = median
        stable = len(samples) >= 3 and max(stats["p50"]) < min(baseline["p50"])
        tails = all(max(stats[k]) <= max(baseline[k]) for k in ("p95", "p99"))
        result[mode] = {"medianFrameNs": median, "frameP50Ratio": median["p50"] / base["p50"],
                        "consistentWin": stable and tails}
    return result


def run(args, progress=None):
    out = args.out.resolve()
    require(not out.exists(), f"Output directory already exists: {out}")
    modes = list(args.modes)
    if args.baseline:
        modes.insert(0, "stock")
    require(len(modes) == len(set(modes)), "Duplicate mode")
    require(1 <= args.warmup and 1 <= args.frames and args.warmup + args.frames + 1 <= 240,
            "Require warmup and frames > 0 and a spare capture slot in the 240-sample profiler ring")
    require(args.repeat > 0 and 1 <= args.workers <= 16 and args.timeout > 0, "Invalid run settings")
    player = args.player.resolve()
    require(player.is_file(), f"Missing player {player}")
    if args.smoke:
        views = ["Sparse2117"]
        settings = None
        assets = out / "Assets"
    else:
        views = args.views
        require(len(set(views)) == len(views), "Duplicate view")
        game = args.game.resolve()
        settings, assets = game / "project.aksettings", game / "Assets"
        require(settings.is_file() and assets.is_dir(), f"Expected cooked game in {game}")
    out.mkdir(parents=True)
    if args.smoke:
        assets.mkdir()
    manifest = {
        "schema": "AK-S10-v1", "playerSha256": digest(player),
        "baselineSha256": digest(args.baseline) if args.baseline else None,
        "platform": platform.platform(), "warmup": args.warmup, "measuredFrames": args.frames,
        "softwareDriverOptions": {key: os.environ[key] for key in
                                  ("GALLIVM_PERF", "LP_NUM_THREADS", "LP_NATIVE_VECTOR_WIDTH") if key in os.environ},
        "workers": args.workers, "repeat": args.repeat, "modes": modes,
        "workload": "synthetic" if args.smoke else "Alderwater", "views": {},
    }
    if args.baseline:
        require(manifest["playerSha256"] != manifest["baselineSha256"], "Baseline and current Player are identical")
    adapter = None
    for view in views:
        folder = out / view
        folder.mkdir()
        if args.smoke:
            sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "gpuprobe"))
            from test_gpu import sparse_scene
            scene, camera = sparse_scene(folder), ["Eye", "camera 1 1 60 0.05 500 1"]
        else:
            scene, camera = fixed_view(game, view, folder)
        runs = []
        for i in range(args.repeat):
            for mode in modes if i % 2 == 0 else reversed(modes):
                exe = args.baseline.resolve() if mode == "stock" else player
                target = folder / f"{i+1:02d}-{mode}"
                if progress:
                    progress(view, i + 1, mode)
                else:
                    print(target, flush=True)
                row = capture(exe, scene, assets, settings, target, mode, args)
                if mode == "auto" and not args.smoke:
                    require(len(row["measuredPaths"]) == 1, f"{target}: adaptive visibility still sampling")
                if row["adapter"] is not None:
                    adapter = adapter or row["adapter"]
                    require(adapter == row["adapter"], f"{target}: changed GPU or driver")
                if runs:
                    same_work(runs[0], row)
                if args.smoke:
                    c = row["counters"]
                    require(c["gpuInstances"] == 2117 and c["frustumRejected"] == 529 and
                            c["meshletsTested"] > 2048 and min(c[f"lod{i}"] for i in range(3)) > 0,
                            f"{target}: incomplete sparse visibility workload")
                runs.append(row)
        manifest["views"][view] = {"camera": camera, "runs": runs, "comparison": compare(runs, modes)}
    manifest["measuredHardware"] = adapter is not None and adapter["vkDeviceType"] in (1, 2)
    manifest["completeMatrix"] = (not args.smoke and set(views) == set(VIEWS) and
                                  {"stock", *PATHS}.issubset(modes) and args.repeat >= 3 and args.frames >= 100)
    result = out / "report.json"
    result.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(result)
    return manifest


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description="Fixed-camera Vulkan visibility comparisons")
    parser.add_argument("--player", type=Path, required=True)
    parser.add_argument("--baseline", type=Path, help="Unmodified pre-S10 Player, run without --visibility")
    parser.add_argument("--out", type=Path, required=True, help="New directory containing traces, images and report.json")
    parser.add_argument("--game", type=Path, default=Path("projects/Alderwater"))
    parser.add_argument("--smoke", action="store_true", help="Use the asset-free sparse 2117-instance test instead")
    parser.add_argument("--views", nargs="+", choices=VIEWS, default=VIEWS)
    parser.add_argument("--modes", nargs="*", choices=(*PATHS, "auto"), default=[*PATHS, "auto"])
    parser.add_argument("--frames", type=int)
    parser.add_argument("--warmup", type=int)
    parser.add_argument("--repeat", type=int)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--timeout", type=int, default=900)
    args = parser.parse_args(argv)
    if args.frames is None:
        args.frames = 2 if args.smoke else 120
    if args.warmup is None:
        # Auto needs one warm dispatch and 20 timestamped frames per path.
        args.warmup = 1 if args.smoke else (72 if "auto" in args.modes else 12)
    if args.repeat is None:
        args.repeat = 1 if args.smoke else 3
    if not args.modes and not args.baseline:
        parser.error("Provide at least one mode or a stock baseline")
    if args.modes and args.modes[0] != "reference":
        parser.error("Begin --modes with reference")
    return args


def main():
    args = parse_args()
    try:
        run(args)
    except (KeyError, OSError, ValueError, subprocess.TimeoutExpired) as error:
        parser.exit(1, f"S10 failed: {error}\n")


if __name__ == "__main__":
    main()
