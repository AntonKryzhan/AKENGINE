"""Profile real player and editor workloads. Add --vulkan for queue and image tests."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BASE = ROOT / "projects/Sandbox/scene.akscene"
POST = """post 1 1 0.12 1 0.5 1 1 0.12 1 1.2 1 1 32 0.9 8 4
film 0.75 0.9 -4 4 2.5 1 0.625 0.5 0 0.18 0.8 2 12 0 0.18 0.08
akari 3 0.9 1 1 0.35 3.8 0.4 0 0.056 0.65 0.11 0.39 1 0 0.5 0.95 1.73 1.46 2.1 0
"""


def run(binary, scene, *args, reject=False):
    cmd = [binary, scene, "--assets", ROOT / "assets", "--headless", *args]
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
    log = p.stdout.decode("utf-8", "replace")
    if p.returncode not in ((1, 2) if reject else (0,)) or any(
        flag in log for flag in ("DLM native error", "Validation Error", "VUID-", "SYNC-HAZARD")
    ):
        raise AssertionError((cmd, p.returncode, log))
    return log


def check_trace(path, ticks, frames, gpu=False):
    raw = json.loads(path.read_bytes())
    profile = raw["akProfile"]
    s, rows = profile["summary"], profile["samples"]
    assert profile["version"] == 1 and s["frames"] == frames and s["ticks"] == ticks, s
    assert len(rows) == min(s["samples"], 240)
    assert [r["id"] for r in rows] == list(range(s["samples"] - len(rows) + 1, s["samples"] + 1))
    assert all(0 <= a["endNs"] <= b["endNs"] for a, b in zip(rows, rows[1:]))
    assert s["cpuP50Ns"] <= s["cpuP95Ns"] <= s["cpuP99Ns"] <= s["cpuMaxNs"]
    if sys.platform in ("win32", "linux"):
        assert s["rssPeak"] > 0 and any(row["rss"] > 0 for row in rows)
    events = raw["traceEvents"]
    assert sum(e["ph"] == "C" for e in events) == len(rows)
    durations = [e for e in events if e["ph"] == "X"]
    assert durations and all(e["ts"] >= 0 and e["dur"] > 0 and e["args"]["sample"] <= s["samples"] for e in durations)
    assert any(e["cat"] == "CPU" for e in durations)
    assert any(e["cat"] == "GPU" for e in durations) == gpu
    for row in rows:
        assert sum(row["cpu"].values()) == row["cpuNs"]
        assert row["vkAllocated"] == row["vkImages"] + row["vkBuffers"]
        assert row["vkAllocated"] >= max(row["vkHostVisible"], row["vkDeviceLocal"])
        if gpu and row["kind"] == "frame":
            assert row["gpuStatus"] == "measured" and row["gpuNs"] == sum(row["gpu"].values()) > 0
            assert row["vkAllocated"] > 0 and row["vkBlocks"] > 0 and row["cpu"]["Submit"] > 0
        else:
            assert row["gpuNs"] is None and not any(row["gpu"].values())
    if gpu:
        assert s["gpuSamples"] == frames and s["gpuMissed"] == 0 and s["gpuHotspot"]
        assert 0 < s["gpuP50Ns"] <= s["gpuP95Ns"] <= s["gpuP99Ns"] <= s["gpuMaxNs"]
        assert s["vkPeak"] >= max(row["vkAllocated"] for row in rows)
    else:
        assert s["gpuSamples"] == 0 and s["gpuStatus"] == "off" and "gpuHotspot" not in s
    return s, rows


def exercise(editor, player, tmp, vulkan):
    trace, bmp, reference = tmp / "cpu trace.json", tmp / "frame.bmp", tmp / "original.bmp"
    scene = tmp / "scene.akscene"
    scene.write_bytes(BASE.read_bytes())
    run(player, scene, "--ticks", "261", "--profile", trace)
    s, ticks = check_trace(trace, 261, 0)
    assert s["window"] == sum(r["kind"] == "tick" for r in ticks) == 239
    assert ticks[-1]["kind"] == "load" and any(r["cpu"]["Simulation"] > 0 for r in ticks)
    run(player, scene, "--renderer", "software", "--render", reference)
    run(player, scene, "--renderer", "software", "--render", bmp, "--profile", trace,
        "--profile-frames", "4", "--frame-budget-us", "1")
    s, rows = check_trace(trace, 0, 4)
    assert s["budgetNs"] == 1000 and s["overBudget"] == 4 and s["warmFrames"] == 3
    assert rows[-1]["cpu"]["Raster"] > 0 and bmp.read_bytes() == reference.read_bytes()
    run(player, scene, "--renderer", "software", "--render", bmp, "--profiler")
    assert bmp.read_bytes() != reference.read_bytes()
    run(editor, scene, "--render", reference)
    run(editor, scene, "--profile", trace, "--render", bmp, "--edit", "view.profiler")
    _, rows = check_trace(trace, 0, 1)
    assert rows[-1]["kind"] == "editor" and rows[-1]["cpu"]["Raster"] and rows[-1]["cpu"]["Editor"]
    assert bmp.read_bytes() != reference.read_bytes()
    run(editor, scene, "--edit", "profile.start", "--edit", "profile.budget 8333", "--edit", "script.run 5",
        "--edit", "profile.freeze", "--edit", "script.run 4", "--edit", "profile.resume", "--edit", "script.run 3",
        "--edit", "profile.memory", "--edit", f"profile.save {trace}", "--render", bmp)
    s, rows = check_trace(trace, 8, 0)
    assert s["budgetNs"] == 8333000 and rows[-1]["cpu"]["Simulation"]
    run(editor, scene, "--profile", trace, "--edit", "script.run 3", "--edit", "profile.clear",
        "--edit", "script.run 2", "--edit", "profile.gpu", "--render", bmp)
    check_trace(trace, 2, 1)
    snapshot = trace.read_bytes()
    for args in (("--profile", scene), ("--profile-frames", "2"), ("--profile", trace, "--profile", trace),
                 ("--profile", trace, "--profile-frames", "0"), ("--profile", trace, "--profile-frames", "10001"),
                 ("--profile", trace, "--frame-budget-us", "0"), ("--profile", trace, "--render", trace)):
        run(player, scene, *args, reject=True)
    for command in ("profile.budget 0", "profile.vulkan 241", "profile.save", "profile.save scene.akscene"):
        run(editor, scene, "--edit", command, reject=True)
    assert scene.read_bytes() == BASE.read_bytes() and trace.read_bytes() == snapshot
    if not vulkan:
        return
    canvas = tmp / "canvas.akscene"
    run(editor, "--new-2d", "--save", canvas)
    effect = tmp / "post.akscene"
    effect.write_text(scene.read_text().replace("AKSCENE 6", "AKSCENE 20").replace('name "Sandbox"\n', 'name "Sandbox"\n' + POST))
    for src, mode, passes in (
        (scene, "vulkan", {"Upload", "Forward", "Readback"}),
        (scene, "vulkan-deferred", {"Upload", "Shadow", "GBuffer", "Lighting", "Tone + UI", "Readback"}),
        # ak_vk_profile_pass attributes the film stages to individual queries.
        # The aggregate Film slot is reserved for unclassified post passes.
        (effect, "vulkan-hybrid", {"AKARI", "Bloom", "Reflections", "AMD FSR", "Exposure",
                                    "Lens", "DOF", "Lighting", "Tone + UI"}),
        (canvas, "vulkan-deferred", {"Upload", "Sprites + UI", "Readback"}),
    ):
        run(player, src, "--renderer", mode, "--render", reference)
        run(player, src, "--renderer", mode, "--render", bmp, "--profile", trace)
        assert reference.read_bytes() == bmp.read_bytes(), mode
        count = 1 if mode == "vulkan" else 4
        run(player, src, "--renderer", mode, "--render", bmp, "--profile", trace, "--profile-frames", str(count))
        s, rows = check_trace(trace, 0, count, True)
        frames = [r for r in rows if r["kind"] == "frame"]
        assert passes <= {k for row in frames for k, v in row["gpu"].items() if v}, frames[-1]["gpu"]
        if count > 1:
            assert s["warmFrames"] == count - 1 and s["warmGpuP95Ns"] > 0
            assert all(row["cpu"]["Vulkan setup"] == 0 for row in frames[1:])
            assert frames[-1]["vkBlocks"] == frames[0]["vkBlocks"]
    run(editor, scene, "--profile", trace, "--edit", "profile.vulkan 3", "--render", bmp)
    check_trace(trace, 0, 3, True)
    run(editor, scene, "--edit", "graphics.game rtShadows 1", "--edit", "graphics.game rtReflections 1",
        "--edit", "graphics.game rtgi 1", "--edit", "graphics.game rtgiRays 1", "--edit", "graphics.save",
        "--edit", "graphics.editor preset low", "--edit", "graphics.save")
    for view, expected in (("view.scene", 0), ("view.game", 7)):
        run(editor, scene, "--edit", view, "--edit", "profile.vulkan 2", "--edit", f"profile.save {trace}")
        frame = json.loads(trace.read_bytes())["akProfile"]["samples"][-1]
        assert frame["rtRequested"] == expected and frame["rtMode"] in (0, expected)
        if frame["rtMode"]:
            assert frame["rtGiRays"] == 1 and frame["rtGiHistory"] == 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("editor", type=Path)
    parser.add_argument("player", type=Path)
    parser.add_argument("--vulkan", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="ak-profile-") as directory:
        exercise(args.editor.resolve(), args.player.resolve(), Path(directory), args.vulkan)
    print("Player, editor, trace, HUD, budgets, atomic export and ring rollover passed" +
          (", including Vulkan forward, deferred, hybrid, Canvas, AKARI and Film" if args.vulkan else ""))
