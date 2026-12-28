"""Cross-check navigation, behavior and scene persistence through both DLM hosts."""
import json
import math
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile

EDITOR, PLAYER = (Path(arg).resolve() for arg in sys.argv[1:3])
SCENE = """AKSCENE 6
name "Routing"
entity 1 1 "Floor" 0 0 0 0 0 0 1 1 1
entity 2 1 "Wall" 0 0 0 0 0 0 1 1 1
entity 3 1 "Walker" -8 0 0 0 0 0 1 1 1
entity 4 1 "Destination" 8 0 0 0 0 0 1 1 1
entity 5 1 "Eye" 0 1 -10 0 0 0 1 1 1
camera 5 1 60 0.05 500 1
"""

PHYSICS = """AKSCENE 6
name "Controllers"
entity 1 1 "Floor" 0 -0.5 0 0 0 0 20 1 12
mesh 1 1 "builtin:cube" "builtin:default"
entity 2 1 "Wall" 0 1.5 0 0 0 0 2 3 6
mesh 2 1 "builtin:cube" "builtin:default"
entity 3 1 "Walker" -8 0.92 0 0 0 0 0.6 1.8 0.6
mesh 3 1 "builtin:cube" "builtin:default"
entity 4 1 "Destination" 8 0 0 0 0 0 1 1 1
"""


def run(*cmd, reject=False):
    p = subprocess.run([*cmd, "--headless"], capture_output=True, timeout=60)
    if p.returncode not in ((1, 2) if reject else (0,)) or b"DLM native error" in p.stderr:
        raise AssertionError((cmd, p.returncode, p.stdout, p.stderr))
    return p.stdout.decode("utf-8", "replace")


def edit(src, *lines, save=None, export=None, render=None, reject=False):
    args = [EDITOR, src, "--assets", src.parent / "Assets"]
    for line in lines:
        args.extend(("--edit", line))
    for flag, value in (("--save", save), ("--export", export), ("--render", render)):
        if value:
            args.extend((flag, value))
    run(*args, reject=reject)


def play(src, ticks, save):
    stats = run(PLAYER, src, "--ticks", str(ticks), "--stream-stats", "--save", save)
    return {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", stats)}


def rows(path, key):
    return [shlex.split(line) for line in path.read_text(encoding="utf-8").splitlines() if line.startswith(key + " ")]


def walker(path):
    row = next(r for r in rows(path, "entity") if r[3] == "Walker")
    return tuple(map(float, row[4:7]))


def routing(work, tiled):
    route, bundle = work / "routed.akscene", work / "routed.akpak"
    game = work / "end.akscene"
    for method, code in (("hpa", 2), ("flow", 3)):
        edit(tiled, "select Floor", "nav.surface 60 60", "select Wall", "nav.block 2 28 3",
             "select Walker", "nav.tiles on 16 1 96 4", f"nav.routing {method} 8", "nav.path",
             save=route, export=bundle)
        assert rows(route, "AKSCENE") == [["AKSCENE", "41"]]
        assert rows(route, "navrouting") == [["navrouting", str(code), "8"]]
        assert rows(route, "navtiles") == [["navtiles", "1", "16", "1", "96", "4"]]
        expected = None
        for src, workers in ((route, "0"), (bundle, "4")):
            output = run(PLAYER, src, "--ticks", "850", "--workers", workers, "--stream-stats", "--save", game)
            stats = {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", output)}
            assert stats["navRouting"] == code and stats["navBridges"] > 0
            assert stats["navFallback"] == stats["unreachable"] == 0
            assert stats["navResident"] <= 96 and stats["btEvents"] and math.dist(walker(game), (8, 0, 0)) <= 0.151
            if method == "hpa":
                assert stats["hpaSearches"] > 0 and stats["hpaRefined"] >= 6 and not stats["flowBuilds"]
            else:
                assert stats["flowBuilds"] > 0 and stats["flowSamples"] > 100 and not stats["hpaSearches"]
            if expected is not None:
                assert game.read_bytes() == expected
            expected = game.read_bytes()
    # Flow also works on legacy, untiled meshes. Zero workers disables the pool.
    edit(tiled, "nav.tiles off", "nav.routing flow", save=route)
    stats = play(route, 360, game)
    assert stats["flowBuilds"] == 1 and stats["flowSamples"] > 0 and stats["btEvents"] == 1
    assert "navSide" not in stats and not stats["unreachable"]
    bad = work / "bad-route.akscene"
    for row in ("navrouting 4 4", "navrouting 2 4", "navrouting 1 257", "navrouting 0 0", "navrouting 1",
                "navrouting 1 16\nnavrouting 1 16"):
        bad.write_text(route.read_text(encoding="utf-8").replace("navrouting 3 4", row), encoding="utf-8")
        edit(bad, "nav.bake", reject=True)


def test_sim_lod(work):
    base, scene, bundle = work / "lanes.akscene", work / "sim.akscene", work / "sim.akpak"
    game, copy, checkpoint = work / "sim-end.akscene", work / "sim-copy.akscene", work / "sim.aksave"
    entities = ['AKSCENE 25', 'name "Simulation"', 'entity 1 1 "Floor" 0 0 0 0 0 0 1 1 1',
                'entity 2 1 "Eye" 0 1 -10 0 0 0 1 1 1']
    records = ["navsource 1 1 1 20 12 1 1", "camera 2 1 60 0.05 500 1"]
    lanes = (-3, -1, 1, 3)
    for k, z in enumerate(lanes, 3):
        entities.append(f'entity {k} 1 "Lane{k}" -8 0 {z} 0 0 0 1 1 1')
        records.extend((f"agent {k} 1 1 0 0 0 3.5 15 0.15 20 120 360 0.25 0",
                        f"task {k} 1 1 0 0 0 0 0 0 0 0", f"task {k} 1 10 1 0 0 16 0 0 0 0",
                        f"task {k} 1 19 1 0 1 0 0 0 0 0", f"task {k} 1 8 1 0 30 0 0 0 0 0"))
    base.write_text("\n".join(entities + records) + "\n", encoding="utf-8")

    def sample(src, ticks, *options):
        output = run(PLAYER, src, "--ticks", str(ticks), "--stream-stats", "--save", game, *options)
        return {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", output)}

    def arrived(stats):
        assert stats["simLodTick"] == stats["ticks"] == 420 and stats["unreachable"] == 0
        assert stats["btEvents"] == stats["simLodBackground"] == len(lanes)
        actors = {r[3]: tuple(map(float, r[4:7])) for r in rows(game, "entity")}
        for k, z in enumerate(lanes, 3):
            assert math.dist(actors[f"Lane{k}"], (8, 0, z)) <= 0.151

    edit(base, save=copy)
    edit(base, "sim.lod ai", "sim.lod off", save=scene)
    assert scene.read_bytes() == copy.read_bytes() and rows(scene, "AKSCENE") == [["AKSCENE", "25"]]
    legacy = sample(scene, 420, "--save-game", checkpoint)
    assert legacy["btEvents"] == 4 and "simLodMode" not in legacy and b"SLD1" not in checkpoint.read_bytes()
    copy.write_text(SCENE, encoding="utf-8")
    edit(copy, "sim.lod ai", save=scene)
    idle = sample(scene, 5)
    assert idle["simLodTick"] == 5 and idle["simLodExecuted"] == idle["simLodDue"] == 0
    edit(base, "sim.lod all 1 2 3 0.25 1 1 1 1 1 2", save=scene)
    trace = work / "sim.json"
    debt = sample(scene, 40, "--profile", trace)
    assert debt["simLodMode"] == 2 and debt["simLodBudget"] == 1 and debt["simLodDelay"] == 2
    assert debt["simLodPostponed"] > 0 and debt["simLodOverruns"] > 0 and debt["simLodExecuted"] >= 40
    samples = [r for r in json.loads(trace.read_bytes())["akProfile"]["samples"] if r["kind"] == "tick"]
    assert [r["simLodTick"] for r in samples] == list(range(1, 41))
    metrics = {k: v for k, v in debt.items() if k.startswith("simLod")}
    assert len(metrics) == 25 and metrics == {k: v for k, v in samples[-1].items() if k.startswith("simLod")}

    # All four actors need routes at once. Path pressure must not cause a failed
    # search, and steering must continue between eight-tick decisions.
    params = "1 2 3 0.25 2 4 8 64 1 4"
    record = "simlod 1 " + params
    edit(base, "sim.lod ai " + params, save=scene)
    full, split = work / "sim-full.aksave", work / "sim-split.aksave"
    first = sample(scene, 1, "--workers", "0", "--save-game", checkpoint)
    assert first["simLodPaths"] == 1 and first["simLodWaiting"] == 3 and not first["unreachable"]
    arrived(sample(scene, 420, "--workers", "0", "--save-game", full))
    arrived(sample(scene, 419, "--workers", "4", "--load-game", checkpoint, "--save-game", split))
    assert full.read_bytes() == split.read_bytes()

    for method, code in (("hpa", 2), ("flow", 3)):
        edit(base, "sim.lod ai " + params, "nav.tiles on 16 2 64 4", f"nav.routing {method} 4",
             save=scene, export=bundle)
        assert rows(scene, "AKSCENE") == [["AKSCENE", "42"]] and rows(scene, "simlod") == [record.split()]
        edit(scene, save=copy)
        assert copy.read_bytes() == scene.read_bytes()
        expected = None
        for src, workers in ((scene, "0"), (bundle, "4")):
            stats = sample(src, 420, "--workers", workers)
            arrived(stats)
            assert stats["navSide"] == 16 and stats["navRouting"] == code and stats["navWaits"] > 0
            assert stats["hpaSearches" if method == "hpa" else "flowSamples"] > 0
            assert stats["simLodMode"] == 1 and stats["simLodPathBudget"] == 1
            assert stats["simLodStalls"] > 0 and stats["simLodSearches"] >= len(lanes)
            assert stats["btVisits"] < legacy["btVisits"] // 2 and (stats["navParallel"] > 0) == (workers == "4")
            result = game.read_bytes(), {k: v for k, v in stats.items() if k.startswith("simLod")}
            if expected is not None:
                assert result == expected
            expected = result
        saved = sample(scene, 95, "--save-game", checkpoint)
        assert b"SLD1" in checkpoint.read_bytes() and saved["simLodTick"] == 95 and not saved["btEvents"]
        resumed = sample(scene, 325, "--load-game", checkpoint)
        arrived(resumed)
        assert resumed["simLodExecuted"] > saved["simLodExecuted"] and resumed["simLodStalls"] >= saved["simLodStalls"]

    data = scene.read_text(encoding="utf-8")
    copy.write_text(data.replace("AKSCENE 42", "AKSCENE 41"), encoding="utf-8")
    edit(copy, reject=True)
    assert "simLodMode" not in sample(copy, 1)
    for bad in ("sim.lod invalid", "sim.lod ai 1", "sim.lod all " + params + " 1", "sim.lod ai 1 2 3 0 2 4 8 0 1 4"):
        edit(base, bad, reject=True)
    for bad in (record + "\n" + record, "simlod 3 " + params, "simlod 1 2",
                "simlod 1 1 1 3 0 2 4 8 64 1 4", "simlod 1 1 2 3 1 2 4 8 64 1 4",
                "simlod 1 1 2 3 0 4 2 8 64 1 4", "simlod 1 1 2 3 0 2 4 3601 64 1 4",
                "simlod 1 1 2 3 0 2 4 8 64 65537 4", "simlod 1 1 2 3 0 2 4 8 64 1 0"):
        copy.write_text(data.replace(record, bad), encoding="utf-8")
        edit(copy, reject=True)
        run(PLAYER, copy, "--ticks", "1", reject=True)


def test(work):
    base = work / "v6.akscene"
    base.write_text(SCENE, encoding="utf-8")
    (work / "Assets").mkdir()
    scene, pak = work / "ai.akscene", work / "ai.akpak"
    game, edited, temp = work / "game.akscene", work / "editor.akscene", work / "temp.akscene"
    edit(base, "select Floor", "nav.surface 20 12", "select Wall", "nav.block 2 6 3",
         "nav.profile 0.25 0.3 1.8 0.35 45 1.5", "select Walker", "ai.add Destination",
         "ai.set Speed 3.5", "ai.set Channel 5", "bt.add 1 Emit 74", "bt.add 1 Wait 3", "bt.layout",
         "bt.move 4 230 190", "nav.bake", "nav.path", "view.nav", save=scene, export=pak, render=work / "nav.bmp")
    assert rows(scene, "AKSCENE") == [["AKSCENE", "25"]] and rows(scene, "task")[-1][-2:] == ["230", "190"]
    edit(scene, "select Walker", "view.behavior", render=work / "tree.bmp")
    edit(scene, "select Walker", "script.run 150", "view.behavior", render=work / "running.bmp")
    images = [(work / f"{n}.bmp").read_bytes() for n in ("nav", "tree", "running")]
    assert len(set(images)) == 3 and all(i[:2] == b"BM" and len(i) > 500000 for i in images)
    edit(scene, "select Walker", "script.run 150", "script.stop", save=edited)
    assert edited.read_bytes() == scene.read_bytes()
    edit(scene, "simulate 360", save=edited)
    for src in (scene, pak):
        stats = play(src, 150, game)
        x, y, z = walker(game)
        assert abs(z) >= 3.3 and abs(x) < 1.5 and y == 0 and not stats["btEvents"]
        stats = play(src, 360, game)
        x, y, z = walker(game)
        assert math.isclose(math.hypot(x - 8, z), 0.15, abs_tol=0.001) and y == 0
        assert stats["agents"] == stats["bakes"] == stats["paths"] == stats["navRegions"] == stats["btEvents"] == 1
        assert stats["navPolys"] > 1 and stats["expanded"] > 0 and stats["unreachable"] == 0
        assert game.read_bytes() == edited.read_bytes()
    tiled, bundle = work / "tiles.akscene", work / "tiles.akpak"
    edit(scene, "select Walker", "nav.tiles on 16 2 64 4", "nav.bake", "nav.path", save=tiled, export=bundle)
    assert rows(tiled, "AKSCENE") == [["AKSCENE", "40"]]
    assert rows(tiled, "navtiles") == [["navtiles", "1", "16", "2", "64", "4"]]
    edit(tiled, "simulate 360", save=edited)
    for src, workers in ((tiled, "0"), (bundle, "4")):
        stats = play(src, 1, game)
        assert stats["navBuilt"] == 4 and stats["navQueued"] > 0 and stats["navWaits"] == 1
        output = run(PLAYER, src, "--ticks", "360", "--workers", workers, "--stream-stats", "--save", game)
        stats = {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", output)}
        assert stats["navSide"] == 16 and 0 < stats["navResident"] <= 64
        assert stats["navSeams"] > 0 and stats["navQueued"] == stats["unreachable"] == 0
        assert stats["navEvicted"] > 0 and stats["navReused"] > stats["navBuilt"] > 0
        assert (stats["navParallel"] > 0) == (workers == "4")
        assert stats["btEvents"] == 1 and math.dist(walker(game), (8, 0, 0)) <= 0.151
        assert game.read_bytes() == edited.read_bytes()
    routing(work, tiled)
    record = "navtiles 1 16 2 64 4"
    for invalid in ("navtiles 1 17 2 64 4", "navtiles 1 16 2 64 0", "navtiles 1 16 2 257 4",
                    record + "\n" + record, "navtiles 1 16 2 -1 4", "navtiles 1 16 2 64"):
        temp.write_text(tiled.read_text(encoding="utf-8").replace(record, invalid), encoding="utf-8")
        edit(temp, "nav.bake", reject=True)
    edit(scene, "select Wall", "nav.block 2 14 3", "select Walker", "bt.root Selector", save=temp)
    stats = play(temp, 3, game)
    assert stats["unreachable"] == 1 and stats["btEvents"] == 3 and walker(game) == (-8, 0, 0)
    edit(temp, "select Walker", "nav.path", reject=True)
    edit(scene, "select Walker", "ai.set Enabled off", save=temp)
    stats = play(temp, 120, game)
    assert stats["btVisits"] == stats["paths"] == 0 and walker(game) == (-8, 0, 0)
    edit(scene, "select Walker", "ai.remove", "ai.add", "ai.target Destination", "ai.set FOV 360",
         "bt.add 1 HasTarget", "bt.add 1 CanSee", "bt.add 1 Emit 5", save=temp)
    assert play(temp, 1, game)["btEvents"] == 0
    edit(temp, "select Wall", "nav.ignore", save=edited)
    assert play(edited, 1, game)["btEvents"] == 1
    edit(base, "select Walker", "ai.add", "bt.add 1 Set 3 0", "bt.add 1 Repeat 4", "bt.add 3 Add 3 2",
         "bt.add 1 AtLeast 3 8", "bt.add 1 Invert", "bt.add 6 Fail", "bt.add 1 Emit 64",
         "bt.add 1 Wait 1", save=temp)
    assert play(temp, 3, game)["btEvents"] == 0 and play(temp, 4, game)["btEvents"] == 1
    assert play(temp, 61, game)["btEvents"] == 1
    edit(base, "select Walker", "ai.add", "bt.root Priority", "bt.add 1 Timeout 0.1",
         "bt.add 2 Wait 2", "bt.add 1 Cooldown 0.5", "bt.add 4 Emit 6", save=temp)
    assert play(temp, 5, game)["btEvents"] == 0 and play(temp, 30, game)["btEvents"] == 1
    edit(base, "select Floor", "nav.surface 24 16", "select Walker", "ai.add", "bt.add 1 MoveBy 3 0 1",
         "bt.add 1 Home", "bt.add 1 Emit 42", "bt.add 1 Wait 2", save=temp)
    assert play(temp, 150, game)["btEvents"] == 1 and math.dist(walker(game), (-8, 0, 0)) <= 0.151
    edit(base, "select Floor", "nav.surface 30 20", "select Walker", "ai.add", "bt.add 1 Wander 4", save=temp)
    edit(temp, "simulate 120", save=edited)
    assert play(temp, 120, game)["paths"] > 0 and edited.read_bytes() == game.read_bytes() and walker(game) != (-8, 0, 0)
    edit(scene, "select Destination", "parent Walker", "select Walker", "prefab.save Trio.akprefab",
         "prefab.spawn Trio.akprefab", save=temp)
    agents = rows(temp, "agent")
    assert len(agents) == 2 and agents[0][5] != agents[1][5] and len(rows(temp, "task")) == 8
    assert play(temp, 5, game)["agents"] == 2
    edit(scene, "select Destination", "scene.delete_selection", save=temp)
    assert rows(temp, "agent")[0][5:7] == ["0", "0"]
    physical = work / "physical.akscene"
    physical.write_text(PHYSICS, encoding="utf-8")
    edit(physical, "select Floor", "set body.type static", "set body.shape box", "select Wall",
         "set body.type static", "set body.shape box", "select Walker", "set body.type kinematic",
         "set character npc", "ai.add Destination", "ai.set Offset 0.92", "bt.add 1 Emit 1",
         "bt.add 1 Wait 5", "nav.path", save=temp)
    assert not rows(temp, "navsource") and len(rows(temp, "collider")) == 3
    assert play(temp, 140, game)["navRegions"] == 2 and abs(walker(game)[2]) >= 3.3
    assert play(temp, 360, game)["btEvents"] == 1 and math.dist(walker(game), (8, 0.92, 0)) <= 0.16
    edit(temp, "simulate 360", save=edited)
    assert edited.read_bytes() == game.read_bytes()
    for bad in ("nav.profile 0 0 2 1 50 1", "nav.block 0 0 0", "ai.target Missing", "ai.set Speed -1",
                "bt.parent 2 2", "bt.parent 1 2", "bt.add 2 Fail", "bt.remove 1", "bt.add 1 Add 16 1",
                "bt.add 1 Repeat 1.5", "bt.set 4 Value -1", "bt.set 1 Type Success"):
        edit(scene, "select Walker", bad, reject=True)
    data = scene.read_text(encoding="utf-8")
    temp.write_text(data.replace("AKSCENE 25", "AKSCENE 24"), encoding="utf-8")
    edit(temp, reject=True)
    assert "agents" not in play(temp, 1, game)
    agent = next(line for line in data.splitlines() if line.startswith("agent "))
    task = next(line for line in data.splitlines() if line.startswith("task "))
    for invalid in (data + agent + "\n", data + task + "\n",
                    data.replace(agent, agent.replace(" 4 1 ", " 4 9 ")), data + "navigation 1 0 2 1 45 1\n",
                    data + "task 3 1 2 6 0 0 0 0 0 0 0\ntask 3 1 2 5 0 0 0 0 0 0 0\n"):
        assert invalid != data
        temp.write_text(invalid, encoding="utf-8")
        run(PLAYER, temp, "--ticks", "1", reject=True)
        edit(temp, reject=True)


def test_ai_batches(work):
    base, scene = work / "batch-base.akscene", work / "batch.akscene"
    edited, played = work / "batch-editor.akscene", work / "batch-player.akscene"
    checkpoint, restored, profile = work / "batch.aksave", work / "restored.aksave", work / "batch.json"
    # Interleave shared routes, private RNG and resumable board writes. The
    # odd population exercises partial final ranges in the job pool.
    count, ticks = 257, 64
    entities = SCENE.replace("AKSCENE 6", "AKSCENE 25").splitlines()
    records = ["navsource 1 1 1 40 40 1 1"]
    for i in range(count):
        k = i + 6
        x, z = (i // 2) % 8 - 12, (i // 16) - 8
        if i % 2:
            x += 16
        entities.append(f'entity {k} 1 "Batch{i}" {x} 0 {z} 0 0 0 1 1 1')
        records.append(f"agent {k} 1 1 5 4 1 3.5 15 0.15 40 360 360 0.25 0")
        nodes = [(1, 0, 0), (14, 1, 0)]
        if i % 2:
            nodes.extend(((15, 1, 0), (16, 1, 0), (6, 1, 3), (17, 5, 2), (18, 1, 6)))
        else:
            nodes.append((20, 1, 3) if i % 16 == 0 else (9, 1, 0))
        nodes.extend(((19, 1, k), (8, 1, 0.125)))
        records.extend(f"task {k} 1 {kind} {parent} 2 {value} 0 0 0 0 0" for kind, parent, value in nodes)
    base.write_text("\n".join(entities + records) + "\n", encoding="utf-8")
    for method, policy in (("hpa", "off"), ("flow", "ai 4 8 12 1 2 4 8 96 8 12")):
        edit(base, "nav.tiles on 32 2 96 16", f"nav.routing {method} 4", f"sim.lod {policy}", save=scene)
        edit(scene, f"simulate {ticks}", save=edited)
        expected = None
        for workers in (0, 1, 4, 4):
            output = run(PLAYER, scene, "--ticks", str(ticks), "--workers", str(workers), "--stream-stats",
                         "--profile", profile, "--save", played, "--save-game", checkpoint)
            stats = {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", output)}
            assert stats["agents"] == count and stats["btEvents"] > 0 and not stats["unreachable"]
            if method == "flow":
                assert stats["flowSamples"] and stats["simLodStalls"] and stats["simLodPostponed"]
            else:
                assert stats["hpaSearches"] and "simLodMode" not in stats
            state = played.read_bytes()
            assert edited.read_bytes() == state
            # Compare the complete state, including RNG, BT resume indices,
            # route points and SIM1 deadlines, against serial execution.
            actual = (state, checkpoint.read_bytes(),
                      {k: v for k, v in stats.items() if k.startswith(("bt", "simLod", "flow", "hpa"))})
            if expected is not None:
                assert actual == expected, (method, workers)
            expected = actual
            samples = [r for r in json.loads(profile.read_bytes())["akProfile"]["samples"] if r["kind"] == "tick"]
            assert len(samples) == ticks
            fields = {k: v for k, v in stats.items() if k.startswith("ai")}
            assert fields["aiActive"] == count and fields == {k: samples[-1][k] for k in fields}
            for name in ("Waves", "Decisions", "Motion", "Ordered"):
                assert fields["aiTotal" + name] == sum(s["ai" + name] for s in samples)
            if workers <= 1:
                assert not any(fields["aiTotal" + name] for name in ("Waves", "Decisions", "Motion"))
            if workers == 4:
                assert fields["aiTotalWaves"] and fields["aiTotalDecisions"] and fields["aiTotalMotion"]
                assert any(s["aiLanes"] == workers and s["aiRanges"] > s["aiWaves"] for s in samples)
                assert fields["aiTotalOrdered"]
                if policy != "off":
                    assert any(s["aiFollows"] for s in samples)
        # Tiled routes are rebuilt after load. Each worker configuration
        # must consume the same saved decisions while warming its own cache.
        resumed = None
        for workers in (0, 4):
            run(PLAYER, scene, "--ticks", "24", "--workers", str(workers), "--load-game", checkpoint,
                "--save", played, "--save-game", restored)
            actual = played.read_bytes(), restored.read_bytes()
            assert actual[0] != state and actual[1] != expected[1]
            if resumed is not None:
                assert actual == resumed
            resumed = actual


def test_visibility(work):
    scene, played, trace = work / "sight.akscene", work / "sight-play.akscene", work / "sight.json"
    checkpoint, saved = work / "sight-mid.aksave", work / "sight-end.aksave"
    fields = ("queryNodes", "queryBuilds", "queryRefits", "sightNodes", "sightBuilds", "sightChecks",
              "sightHits", "sightInvalid", "sightRays", "sightCandidates", "sightVolumes", "sightLinear")
    # Solid collider, nav obstacle, trigger with collidable target, and crossing lane.
    groups = (19, 23, 31, 37)
    entities, records = [], []

    def add(name, x, y, z, angle=0):
        k = len(entities) + 1
        entities.append(f'entity {k} 1 "{name}{k}" {x} {y} {z} 0 {angle} 0 1 1 1')
        return k

    def box(k, flags=1, speed=0):
        records.extend((f"body {k} 1 {int(speed != 0)} 1 1 0 0 0.5 0 0 0 {speed} 0 0 0 0 0",
                        f"collider {k} 1 1 {flags} 1 4294967295 4294967295 0 0 0 0 0 0 1 "
                        "0.4 2 0.9 1 0 0 0 0.6 0.5 0 0 1000 1 0 0",
                        f"navsource {k} 1 5 1 1 1 1"))

    records.append(f"navsource {add('Floor', 0, 0, 0)} 1 1 32 32 1 1")
    records.append(f"camera {add('Camera', 0, 1, -12)} 1 60 0.05 500 1")
    for z, count in zip((-9, -3, 3, 9), groups):
        target = add("Goal", 8, 0, z)
        if z == 3:
            box(target)
        for j in range(count):
            k = add("Guard", -8-j/8, 0, z, 90)
            records.extend((f"agent {k} 1 1 0 {target} 1 3.5 15 0.15 25 120 360 0.25 0",
                            f"task {k} 1 1 0 0 0 0 0 0 0 0", f"task {k} 1 13 1 0 0 0 0 0 0 0",
                            f"task {k} 1 19 1 0 1 0 0 0 0 0"))
    moving_target = target

    # Place most obstacles away from the rays to exercise pruning.
    for i in range(40):
        box(add("Far", 30+i, 1.4, 0, i*3))
        records.append(f"navsource {add('Remote', -30-i, 1.4, 0, i*2)} 1 2 1 2 2 1")
    box(add("Solid", 0, 1.4, -9, 37))
    records.append(f"navsource {add('Block', 0, 1.4, -3, 51)} 1 2 1 2 2 1")
    box(add("Trigger", 0, 1.4, 3), flags=3)

    def write(tiled=False):
        data = ["AKSCENE 40" if tiled else "AKSCENE 25", 'name "Sight"'] + entities + records
        if tiled:
            data.append("navtiles 1 16 1 96 4")
        scene.write_text("\n".join(data) + "\n", encoding="utf-8")

    def sample(workers, ticks, events, output, *args):
        report = run(PLAYER, scene, "--workers", str(workers), "--ticks", str(ticks), "--stream-stats",
                     "--profile", trace, "--save", played, "--save-game", output, *args)
        stats = {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", report)}
        assert stats["btEvents"] == events, (workers, ticks, stats["btEvents"], events)
        assert stats["btVisits"] == 2 * sum(groups) * stats["ticks"] + events
        samples = [s for s in json.loads(trace.read_bytes())["akProfile"]["samples"] if s["kind"] == "tick"]
        assert len(samples) == ticks
        assert max(s["aiLanes"] for s in samples) == workers
        for key in fields:
            assert stats[key] == samples[-1][key], (key, stats[key], samples[-1][key])
            if not key.endswith("Nodes"):
                assert all(a[key] <= b[key] for a, b in zip(samples, samples[1:])), key
        assert stats["queryNodes"] and stats["sightNodes"] and stats["queryBuilds"] and stats["sightBuilds"]
        assert [s["sightChecks"] for s in samples] == [sum(groups)*i for i in range(1, ticks+1)]
        assert samples[0]["sightHits"] == 0
        return (played.read_bytes(), output.read_bytes()), stats

    visible = sum(groups[2:])
    write()
    expected = None
    for workers in (0, 4):
        state, stats = sample(workers, 16, 16*visible, saved)
        assert stats["sightHits"] == 15*sum(groups) and stats["sightRays"] == sum(groups)-groups[1]
        assert stats["sightLinear"] == 0 and not stats["sightInvalid"]
        assert 0 < stats["sightVolumes"] < 8*sum(groups) and 0 < stats["sightCandidates"] < 8*sum(groups)
        if expected is not None:
            assert state == expected
        expected = state

    # Target motion alone must invalidate a ray. The goal crosses the stationary
    # box at t=16 and is in front of its near face from tick 17 onwards.
    fixed = len(records)
    box(add("Door", 0, 1.4, 9))
    records.append(f"body {moving_target} 1 1 1 1 0 0 0.5 0 -30 0 0 0 0 0 0 0")
    write()
    _, stats = sample(4, 24, 24*groups[2] + 7*groups[3], saved)
    assert stats["sightInvalid"] == 23*groups[3]
    entities.pop()
    del records[fixed:]

    # The moving nav volume is refreshed every eight ticks on a legacy bake
    # and every tick on a streaming mesh, including while tiles are loading.
    door = add("Barrier", 0, 1.4, 7)
    records.extend((f"body {door} 1 1 1 1 0 0 0.5 0 0 0 15 0 0 0 0 0", f"navsource {door} 1 2 0.8 1.8 2 1"))
    # Recheck lane four at each overlapping update and once on exit.
    # A change in this volume must leave the other three lanes cached.
    for tiled, blocked, changed in ((False, 8, 2), (True, 7, 8)):
        write(tiled)
        _, stats = sample(4, 24, 24*visible - blocked*groups[3], saved)
        assert stats["bakes"] > 1 and stats["sightInvalid"] == changed*groups[3]
        assert stats["sightHits"] == 23*sum(groups) - changed*groups[3]
    entities.pop()
    del records[fixed:]

    # At 60 Hz the door advances 0.25 m per tick, crossing lane four
    # on ticks 9..15 (zero-based). Resume mid-crossing with a different pool.
    box(add("Door", 0, 1.4, 6), speed=15)
    write()
    events = 32*visible - 7*groups[3]
    full, stats = sample(0, 32, events, saved)
    # Only lane four is invalidated, including the first tick after the
    # previous closest collider has left the ray.
    assert stats["sightInvalid"] == 8*groups[3] and stats["queryRefits"] == 31
    parallel, batch = sample(4, 32, events, saved)
    assert parallel == full
    assert all(batch[key] == stats[key] for key in fields)
    edit(scene, "simulate 32", save=played)
    assert played.read_bytes() == full[0]
    sample(0, 12, 12*visible - 3*groups[3], checkpoint)
    resumed, _ = sample(4, 20, events, saved, "--load-game", checkpoint)
    assert resumed == full


def test_crowd(work):
    scene, a, b = work / "crowd.akscene", work / "a.akscene", work / "b.akscene"
    entities = ['AKSCENE 25', 'name "Crowd"', 'entity 1 1 "Floor" 0 0 0 0 0 0 1 1 1']
    records = ["navsource 1 1 1 128 128 1 1"]
    for i in range(256):
        k = i + 2
        x, z = (i % 16 - 7.5) * 7.5, (i // 16 - 7.5) * 7.5
        entities.append(f'entity {k} 1 "NPC{i}" {x} 0 {z} 0 0 0 1 1 1')
        records.extend((f"agent {k} 1 1 0 0 0 3.5 15 0.15 20 120 360 0.25 0",
                        f"task {k} 1 1 0 0 0 0 0 0 0 0", f"task {k} 1 20 1 0 8 0 0 0 0 0",
                        f"task {k} 1 19 1 0 3 0 0 0 0 0", f"task {k} 1 8 1 0 0.2 0 0 0 0 0"))
    for i in range(49):
        k = i + 258
        x, z = (i % 7 - 3) * 15, (i // 7 - 3) * 15
        entities.append(f'entity {k} 1 "Block{i}" {x} 0 {z} 0 {i * 21 % 90} 0 1 1 1')
        records.append(f"navsource {k} 1 2 3 4 3 1")
    scene.write_text("\n".join(entities + records) + "\n", encoding="utf-8")
    first = play(scene, 600, a)
    second = play(scene, 600, b)
    assert a.read_bytes() == b.read_bytes() and first["agents"] == 256 and first["bakes"] == 1
    assert first["btEvents"] > 500 and first["unreachable"] == 0
    for name in ("paths", "navPolys", "expanded", "btEvents", "btVisits"):
        assert first[name] == second[name]


with tempfile.TemporaryDirectory() as folder:
    test(Path(folder))
    test_sim_lod(Path(folder))
    test_ai_batches(Path(folder))
    test_visibility(Path(folder))
    test_crowd(Path(folder))
print("S63-S66 editor, Behavior Tree, NavMesh, player and AKPAK passed")
