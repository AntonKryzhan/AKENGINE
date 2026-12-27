"""Cross-check navigation, behavior and scene persistence through both DLM hosts."""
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
    test_crowd(Path(folder))
print("S63-S66 editor, Behavior Tree, NavMesh, player and AKPAK passed")
