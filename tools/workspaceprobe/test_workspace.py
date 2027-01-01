"""Round-trip S51–54 through the production editor, player and package reader."""
from pathlib import Path
import math
import os
import shlex
import struct
import subprocess
import sys
import tempfile

EDITOR, PLAYER = (Path(arg).resolve() for arg in sys.argv[1:3])
SCENE = """AKSCENE 6
name "Kit"
entity 1 1 "Eye" 0 1 -4 0 0 0 1 1 1
camera 1 1 55 0.05 150 1
entity 2 1 "Root" 0 0 0 0 0 0 1 1 1
mesh 2 1 "builtin:cube" "builtin:default"
entity 3 1 "Child" 0 -0.75 0 0 0 0 3 1 3
mesh 3 1 "builtin:cube" "builtin:default"
"""


def run(*args, reject=False, cwd=None):
    result = subprocess.run([*args, "--headless"], capture_output=True, timeout=60, cwd=cwd)
    if (reject and result.returncode not in (1, 2)) or (not reject and result.returncode):
        raise AssertionError((args, result.returncode, result.stdout, result.stderr))
    return result.stdout + result.stderr


def edit(scene, *commands, save=None, render=None, reject=False):
    args = [EDITOR, *scene]
    for command in commands:
        args.extend(("--edit", command))
    if save:
        args.extend(("--save", save))
    if render:
        args.extend(("--render", render))
    return run(*args, reject=reject)


def rows(path, name):
    return [shlex.split(line) for line in path.read_text(encoding="utf-8").splitlines() if line.startswith(name + " ")]


def safe_start(work):
    work.mkdir()
    run(EDITOR, "--safe", "--render", "clean.bmp", cwd=work)
    profiles = {
        ".akcache/editor.graphics": b"AKSETTINGS 1\ngraphics.atmosphere=2\ngraphics.water=2\ngraphics.hdr=2\ngraphics.voxelGI=2\n",
        "project.aksettings": b"AKSETTINGS 1\ngraphics.rtgi=1\n",
        "assets/example.akscene": SCENE.encode(),
        "projects/Sandbox/scene.akscene": b"invalid",
    }
    for name, data in profiles.items():
        path = work / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    run(EDITOR, "--safe", "--render", "recovered.bmp", cwd=work)
    clean = (work / "clean.bmp").read_bytes()
    assert clean[:2] == b"BM" and clean == (work / "recovered.bmp").read_bytes()
    for conflict in (["--viewport", "vulkan"], ["--project", "."], ["--new-2d"], ["--workers", "4"], ["--safe"]):
        run(EDITOR, "--safe", *conflict, cwd=work, reject=True)
    for name, data in profiles.items():
        assert (work / name).read_bytes() == data


def hierarchy(work):
    assets = work / "Assets"
    original = work / "v6.akscene"
    original.write_text(SCENE, encoding="utf-8")
    prefab = "Kit/Parts/Pair.akprefab"
    tree = work / "tree.akscene"
    source = [original, "--assets", assets]
    edit(source, "select Child", "parent.id 2", "select Root", "set position.x 1.5", "set rotation.z 90",
         "set scale.y 2", "set body.type static", "set body.shape box", "script.add Motor", "script.target 3",
         f"prefab.save {prefab}", save=tree, render=work / "tree.bmp")
    assert rows(tree, "AKSCENE") == [["AKSCENE", "37"]]
    linked, = rows(tree, "prefab")
    assert linked[1:4] == ["2", "1", prefab] and int(linked[4]) | int(linked[5])
    child = rows(tree, "entity")[2]
    assert math.isclose(float(child[4]), 3.0, abs_tol=0.0001)
    assert math.isclose(float(child[9]), 90.0, abs_tol=0.001)
    assert rows(tree, "parent") == [["parent", "3", "1", "2", "1"]]
    assert rows(assets / prefab, "parent") == [["parent", "2", "1", "1", "1"]]
    src = [tree, "--assets", assets]
    copy = work / "copy.akscene"
    edit(src, "select Root", "edit.duplicate_selection", "set position.y 4", "prefab.revert",
         f"prefab.spawn {prefab}", "scene.delete_selection", "edit.undo", save=copy)
    assert [r[1:5:2] for r in rows(copy, "parent")] == [["3", "2"], ["5", "4"], ["7", "6"]]
    assert [(r[1], r[6]) for r in rows(copy, "behaviour")] == [("2", "3"), ("4", "5"), ("6", "7")]
    assert len(rows(copy, "body")) == len(rows(copy, "collider")) == len(rows(copy, "prefab")) == 3
    assert float(rows(copy, "entity")[4][5]) == 4.0
    before = (assets / prefab).read_bytes()
    for actions in (("select Root", "parent Child"), ("select Root", f"prefab.save {prefab}"),
                    ("select Root", "prefab.save ../escape.akprefab"), ("select Root", "parent.id 2"),
                    ("select Child", "script.add Motor", "script.target 1", "prefab.save Bad.akprefab")):
        edit(src, *actions, reject=True)
    assert (assets / prefab).read_bytes() == before and not (work / "escape.akprefab").exists()
    edit(src, "select Child", "set scale.x 7", "select Root", "prefab.apply")
    edit(src, "select Root", "prefab.revert", "prefab.unpack", save=copy)
    assert not rows(copy, "prefab") and float(rows(copy, "entity")[2][10]) == 7.0
    edit(source, "select Child", "parent Root", "unparent", save=copy)
    assert rows(copy, "AKSCENE") == [["AKSCENE", "6"]]
    for bad in ("parent 2 1 3 1", "parent 3 1 1 1", "parent 1 1 4 1", "parent 1 1 2 2",
                'prefab 1 1 "../Bad.akprefab"', 'prefab 2 1 "Bad.akprefab"'):
        broken = work / "invalid.akscene"
        broken.write_bytes(tree.read_bytes() + bad.encode() + b"\n")
        edit([broken], reject=True)
    modular = work / "modules.akscene"
    data = SCENE.replace("AKSCENE 6", "AKSCENE 36") + "modules 2 1 4\nmodules 3 1 6144\n"
    modular.write_text(data, encoding="utf-8")
    edit([modular, "--assets", assets], "select Child", "parent.id 2", "select Root",
         "prefab.save Kit/Modules.akprefab", save=copy)
    assert sorted(row[-1] for row in rows(assets / "Kit/Modules.akprefab", "modules")) == ["4", "6144"]
    edit([copy, "--assets", assets], "prefab.spawn Kit/Modules.akprefab", "prefab.revert", "prefab.unpack",
         save=work / "instances.akscene")
    assert sorted(row[-1] for row in rows(work / "instances.akscene", "modules")) == ["4", "4", "6144", "6144"]
    for bad in ("modules 2 1 4", "modules 3 1 18", "modules 1 1 2147483648", "modules 500 1 8"):
        modular.write_text(data + bad + "\n", encoding="utf-8")
        edit([modular, "--assets", assets], reject=True)
    falling = work / "fall.akscene"
    edit(source, "select Child", "parent Root", "select Root", "set body.type dynamic", "set body.shape box", save=falling)
    edit([falling], "simulate 60", save=copy)
    run(PLAYER, falling, "--ticks", "60", "--save", work / "player.akscene")
    assert copy.read_bytes() == (work / "player.akscene").read_bytes()
    entities = rows(copy, "entity")
    assert float(entities[1][5]) < -4 and abs(float(entities[1][5]) - float(entities[2][5]) - 0.75) < 0.0001
    edit(src, "view.assets", "assets.type prefab", "assets.sort Size", "assets.folder Kit",
         "assets.search Pair", f"assets.select {prefab}", render=work / "assets.bmp")
    assert (work / "assets.bmp").read_bytes() != (work / "tree.bmp").read_bytes()


def depth_and_order(work):
    path = work / "deep.akscene"
    saved = work / "moved.akscene"
    for count, chain in ((257, True), (258, True), (4096, False)):
        data = ["AKSCENE 22", 'name "Group"']
        data += [f'entity {i} 1 "N{i}" 0 0 0 0 0 0 1 1 1' for i in range(1, count + 1)]
        data += [f"parent {i} 1 {i + 1 if chain else count} 1" for i in range(1, count)]
        path.write_text("\n".join(data) + "\n", encoding="utf-8")
        if chain and count > 257:
            edit([path], reject=True)
            continue
        edit([path], f"select.id {count}", "set position.x 2.5", save=saved)
        assert len(rows(saved, "parent")) == count - 1
        assert all(float(item[4]) == 2.5 for item in rows(saved, "entity"))
        run(PLAYER, saved)


def asset_cards(work):
    base = work / "Asset cards"
    base.mkdir()
    valid = b"v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n"
    (base / "part.obj").write_bytes(valid)
    (base / "empty.obj").write_bytes(b"")
    (base / "edge.xyz").write_bytes(b"1e12 1e12 1e12\n-1e12 -1e12 -1e12\n")
    (base / "bad.pts").write_bytes(b"NaN\n")
    (base / "sample.obj").write_bytes(valid)
    (base / "sample.obj.akimport").write_bytes(b"bad")
    with (base / "large.obj").open("wb") as stream:
        stream.truncate(67108865)
    ignored = base / ".akrefs"
    ignored.mkdir()
    (ignored / "private.obj").write_bytes(valid)
    scene = ["--new-3d", "--assets", base]
    for name in ("part.obj", "empty.obj", "edge.xyz", "sample.obj", "large.obj"):
        edit(scene, "assets.check", "assets.sort Status", f"assets.info {name}", render=work / (name + ".bmp"))
    for name in (".akrefs/private.obj", "sample.obj.akimport", "missing.obj"):
        edit(scene, f"assets.info {name}", reject=True)
    for command in ("assets.type UnknownKind", "assets.state Invalid", "assets.check file.obj"):
        edit(scene, command, reject=True)
    edit(scene, "assets.check", "assets.type Cloud", "assets.state Issues", render=work / "issues.bmp")
    edit(scene, "assets.check", "assets.type Cloud", "assets.state All states", render=work / "all.bmp")
    assert (work / "issues.bmp").read_bytes() != (work / "all.bmp").read_bytes()
    assert (base / "sample.obj.akimport").read_bytes() == b"bad"
    assert (work / "part.obj.bmp").read_bytes() != (work / "empty.obj.bmp").read_bytes()


def projects(work):
    root = work / "Игровой проект"
    main = "Scenes/Main.akscene"
    second = "Scenes/Side Level.akscene"
    edit(["--new-project", root], "project.name Round Trip", "project.hz 90", "project.profile Shipping",
         "scene.new_mesh builtin:cube", "set name MainMesh", "project.save", f"project.new2d {second}")
    project = ["--project", root]
    manifest = root / "project.akproject"
    original = manifest.read_bytes()
    settings = (root / "project.aksettings").read_text(encoding="utf-8")
    assert "projectName=Round Trip" in settings and "buildProfile=Shipping" in settings
    assert math.isclose(float(settings.split("fixedDeltaSeconds=")[1].splitlines()[0]), 1 / 90)
    edit(["--new-project", root], reject=True)
    for command in ("project.new3d ../Outside.akscene", "project.new3d Scenes/.akscene", "project.new3d Scenes/main.akscene",
                    "project.remove " + main, "project.start Missing.akscene", "project.hz 0", "project.profile bogus"):
        edit(project, command, reject=True)
    edit(project, "scene.new_sprite", "project.scene " + second, reject=True)
    assert manifest.read_bytes() == original and not (work / "Outside.akscene").exists()
    texture = work / "tile.bmp"
    texture.write_bytes(struct.pack("<2sIHHI IiiHHIIiiII", b"BM", 58, 0, 0, 54, 40, 1, 1, 1, 24, 0, 4, 0, 0, 0, 0)
                        + bytes([40, 100, 220, 0]))
    edit(project, "project.scene " + second, "assets.folder Art/Tile", f"assets.import {texture}",
         "assets.select Art/Tile/tile.bmp", "assets.use Art/Tile/tile.bmp", "project.save", "project.build",
         "view.project", render=work / "project.bmp")
    # Identical dependencies can be shared. A different file at the same
    # logical path must still be rejected without overwriting the first one.
    edit(project, "assets.folder Art/Tile", f"assets.import {texture}")
    imported = texture.read_bytes()
    texture.write_bytes(imported[:-4] + bytes([41, 100, 220, 0]))
    edit(project, "assets.folder Art/Tile", f"assets.import {texture}", reject=True)
    texture.write_bytes(imported)
    assert (root / "Assets/Art/Tile/tile.bmp").read_bytes() == texture.read_bytes()
    # Explorer, Ctrl+O and the project browser must agree on the asset root
    # even when the working directory is outside this nested scene.
    initial = (root / main).read_bytes()
    edit([root / second], "project.scene " + main, save=work / "direct.akscene")
    assert (work / "direct.akscene").read_bytes() == initial
    edit(["--new-3d"], f"scene.open {root / second}", "selection.rename Dock", "edit.undo", "edit.redo", "scene.save")
    assert b'"Dock"' in (root / second).read_bytes()
    edit([manifest], "project.scene " + second, save=work / "reopen.akscene")
    assert (work / "reopen.akscene").read_bytes() == (root / second).read_bytes()
    assert manifest.read_bytes() == original and (root / main).read_bytes() == initial
    edit([root / second, "--assets", work / "Missing"], reject=True)
    edit(project, "project.build")
    package = root / "Build/game.akpak"
    assert b'"Main"' in run(PLAYER, "--project", manifest)
    assert b'"Main"' in run(PLAYER, package)
    assert b'"Side Level"' in run(PLAYER, "--project", root, second)
    run(PLAYER, "--project", root, second, "--renderer", "software", "--render", work / "loose.bmp")
    (root / "Assets/Art/Tile/tile.bmp").unlink()
    assert b'"Side Level"' in run(PLAYER, "--pak", package, second)
    run(PLAYER, "--pak", package, second, "--renderer", "software", "--render", work / "pak.bmp")
    assert (work / "loose.bmp").read_bytes() == (work / "pak.bmp").read_bytes()
    previous = package.read_bytes()
    edit(project, "project.build", reject=True)
    assert package.read_bytes() == previous
    (root / "Assets/Art/Tile/tile.bmp").write_bytes(texture.read_bytes())
    edit(project, "project.start " + second, "project.build")
    assert b'"Side Level"' in run(PLAYER, "--project", manifest)
    assert b'"Side Level"' in run(PLAYER, package)
    edit(project, "project.remove " + main)
    assert (root / main).exists()
    run(PLAYER, "--project", root, main, reject=True)
    edit(project, "project.add " + main)
    manifest.write_bytes(original + b'scene "../Outside.akscene"\n')
    run(PLAYER, "--project", root, reject=True)


def texture_import(work):
    folder = work / "Streamed"
    folder.mkdir()
    level, package = folder / "test.akscene", folder / "test.akpak"
    level.write_text(SCENE.replace('"builtin:default"', '"Stone.mtl"', 1), encoding="utf-8")
    (folder / "Stone.mtl").write_text("newmtl Stone\nKd 1 1 1\nmap_Kd sample.bmp\n", encoding="utf-8")
    data = bytes((x * (k + 3) + y * (11 - k) + (x ^ y) * 7) & 255
                 for y in range(95) for x in range(128) for k in range(3))
    (folder / "sample.bmp").write_bytes(struct.pack("<2sIHHI IiiHHIIiiII", b"BM", 54 + len(data), 0, 0,
                                                    54, 40, 128, 95, 1, 24, 0, len(data), 0, 0, 0, 0) + data)
    side = folder / "sample.bmp.akimport"
    output = work / "streamed.bmp"

    def frame(*args, backend="software"):
        output.unlink(missing_ok=True)
        run(PLAYER, *args, "--render", output, "--renderer", backend, "--no-shadows")
        image = output.read_bytes()
        assert image[:2] == b"BM" and len(image) > 1024
        return image

    loose = [level, "--assets", folder]
    original = frame(*loose)
    side.write_bytes(b"AKTX" + bytes([1, 1, 1, 2]))
    custom = frame(*loose)
    assert custom != original
    run(EDITOR, *loose, "--export", package)
    assert b"sample.bmp.akimport" in package.read_bytes()
    side.unlink()
    assert frame(package) == custom and frame(*loose) == original
    if os.getenv("AK_TEST_TEXTURE_BC") == "1":
        frames = set()
        for codec in range(1, 8):
            side.write_bytes(b"AKTX" + bytes([1, codec, 0, 0]))
            frames.add(frame(*loose, backend="vulkan-deferred"))
        # BC1 and opaque BC3 can have identical RGB blocks.
        assert len(frames) >= 6


def terrain_import(work):
    level, moved, package = work / "walk.akscene", work / "move.akscene", work / "walk.akpak"
    create = "scene.new_terrain 32 32 0 42"
    edit(["--new-3d"], create, "terrain player 3 2", save=level)
    edit([level], "select Terrain_2", "terrain player 4 5", save=moved)
    assert len(rows(moved, "character")) == 1 and len(rows(moved, "entity")) == 5
    assert [r[-1] for r in rows(moved, "camera")] == ["0", "1"]
    assert rows(moved, "parent") == [["parent", "5", "1", "4", "1"]]
    assert [float(row[4]) for row in rows(moved, "entity")[3:]] == [4.0, 4.0]
    run(EDITOR, moved, "--export", package)
    run(PLAYER, package, "--ticks", "90")
    edit(["--new-3d"], create, "terrain player 99 0", reject=True)

    graph = work / "Карта 01.asset"
    output = work / "Море 02.akgraph"
    scene = work / "Уровень 03.akscene"
    records = [
        ("GraphSerializer200Beta+SerializedDataProt", ["generators", "linkInlets", "linkOutlets"], [(255, 1), (255, 2), (255, 3)]),
        ("Generator[]", [], [(255, 4), (255, 5), (255, 6)]),
        ("IInlet[]", [], [(255, 5), (255, 6)]),
        ("IOutlet[]", [], [(255, 4), (255, 4)]),
        ("Constant200", ["enabled", "value"], [(3, 1), (2, 1065353216)]),
        ("HeightOutput200", ["enabled"], [(3, 1)]),
        ("GrassOutput200", ["enabled", "density"], [(3, 1), (2, 1031798784)]),
    ]
    doc = ["%YAML 1.1", "MonoBehaviour:", "  serializer200beta:", "    serializedData:"]
    for i, (kind, fields, values) in enumerate(records):
        doc.extend((f"    - refId: {i}", f"      type: MapMagic.Nodes.{kind}, MapMagic", "      fields:"))
        doc.extend("      - " + name for name in fields)
        doc.append("      values:")
        doc.extend(f"      - t: {tag}\n        v: {value}" for tag, value in values)
        doc.append("      special: ")
    data = "\n".join(doc) + "\n"
    graph.write_bytes(data.replace("\n", "\r\n").encode())
    source = ["--new-3d"]
    create = "scene.new_terrain 32 16 6 42"
    load = f"terrain.graph.open {graph}"
    edit(source, create, load, f"terrain.graph.save {output}", "terrain.graph apply", save=scene)
    assert graph.read_text(encoding="utf-8") == data and output.read_bytes().startswith(b"AKGRAPH 1 ")
    assert rows(scene, "AKSCENE") == [["AKSCENE", "29"]]
    plants = rows(scene, "plant")
    assert len(plants) == 16 and all(r[3:] == ["3", "1", "2"] for r in plants)
    run(PLAYER, scene, "--ticks", "1")
    edit(source, create, f"terrain.graph.open {output}", "terrain.graph apply", "terrain.graph expand", save=scene)
    assert len(rows(scene, "terrain")) == 9 and len(rows(scene, "plant")) == 9 * 16
    guid = "b405617d733e4bc4b902274082522fd5"
    graph.with_suffix(".asset.meta").write_text(f"fileFormatVersion: 2\nguid: {guid}\n")
    parent = work / "biomes.asset"
    child = data.split("    - refId: 1\n")[0]
    child += f"""    - refId: 1
      type: MapMagic.Nodes.Generator[], MapMagic
      values:
      - t: 255
        v: 4
    - refId: 2
      type: MapMagic.Nodes.IInlet[], MapMagic
      values: []
    - refId: 3
      type: MapMagic.Nodes.IOutlet[], MapMagic
      values: []
    - refId: 4
      type: MapMagic.Nodes.BiomesSet200, MapMagic
      fields:
      - enabled
      - layers
      values:
      - t: 3
        v: 1
      - t: 255
        v: 5
    - refId: 5
      type: MapMagic.Nodes.BiomeLayer[], MapMagic
      values:
      - t: 255
        v: 6
    - refId: 6
      type: MapMagic.Nodes.BiomeLayer, MapMagic
      fields:
      - graph
      values:
      - t: 255
        v: 7
    - refId: 7
      type: MapMagic.Nodes.Graph, MapMagic
      uniObj: {{fileID: 11400000, guid: {guid}, type: 2}}
"""
    parent.write_text(child)
    edit(source, create, f"terrain.graph.open {parent}", "terrain.graph apply", save=scene)
    assert len(rows(scene, "plant")) == 16
    graph.write_text(child)
    edit(source, create, f"terrain.graph.open {parent}", reject=True)
    for bad in (data.replace("v: 1065353216", "v: 2143289344"), data.replace("v: 4\n", "v: 9000\n"),
                data.replace("refId: 5", "refId: 2"), data.replace("v: 4\n", "v: 5\n")):
        graph.write_bytes(bad.encode())
        edit(source, create, load, reject=True)


def landscape(work):
    root = work / "Landscape"
    edit(["--new-project", root], "scene.new_terrain 32 16 0 42", "set position.y -1", "project.save")
    scene = root / "Scenes/Main.akscene"
    project = ["--project", root]
    original = scene.read_text(encoding="utf-8").splitlines()
    assert original[0] != "AKSCENE 27"
    line = next(i for i, row in enumerate(original) if row.startswith("terrain "))
    at = line + 18
    assert len(" ".join(original[line+1:at]).split()) == 289
    original[0] = "AKSCENE 27"
    mask = "289 " + "255 " * 289
    graph = "2 1 0 0 4 5 0 0 12 1 0 8 0 156 0 "
    layer = "1 1 " + "5538527 " * 16384
    def write(extra):
        scene.write_text("\n".join([*original[:at], extra, *original[at:]]) + "\n", encoding="utf-8")
    for bad in ("288", "289 65535", mask + "33", mask + "1 7 1 0 2 0 0 0 0",
                mask + graph + "1 4", mask + graph + "1 0 16777216"):
        write(bad)
        edit(project, reject=True)
    write(mask + graph + layer)
    edit(project, "project.save", "project.build")
    assert scene.read_bytes().startswith(b"AKSCENE 27")
    for name in ("loose", "packed", "plain"):
        if name == "plain":
            write("0 0 0")
        src = [root / "Build/game.akpak"] if name == "packed" else project
        run(PLAYER, *src, "--renderer", "software", "--render", work / (name + "-land.bmp"))
    painted = (work / "loose-land.bmp").read_bytes()
    assert painted == (work / "packed-land.bmp").read_bytes()
    assert painted != (work / "plain-land.bmp").read_bytes()


def loose_graphics(work):
    root = work / "Loose game"
    (root / "Scenes").mkdir(parents=True)
    (root / "Assets").mkdir()
    level = Path("Scenes/Field.akscene")
    (root / level).write_text(SCENE, encoding="utf-8")
    game = root / "project.aksettings"
    legacy = root / "Scenes/project.aksettings"
    old = b"AKSETTINGS 1\ngraphics.irradianceProbes=0\n"
    legacy.write_bytes(old)
    game.write_bytes(old + b"# game profile\ngraphics.probeBudget=8\n")
    run(EDITOR, level, "--assets", "./Assets/", "--edit", "graphics.game irradianceProbes 1",
        "--edit", "graphics.save", cwd=root)
    assert legacy.read_bytes() == old and b"# game profile\n" in game.read_bytes()
    assert b"graphics.irradianceProbes=1\n" in game.read_bytes() and b"graphics.probeBudget=8\n" in game.read_bytes()

    def check(assets, enabled, *opts):
        out = work / "loose.aksettings"
        out.unlink(missing_ok=True)
        run(PLAYER, root / level, "--assets", assets, "--renderer", "software", *opts, "--save-settings", out)
        assert f"graphics.irradianceProbes={enabled}\n".encode() in out.read_bytes()

    check(root / "Assets", 1)
    check(root / "Assets", 0, "--settings", legacy)
    (work / "Other/Assets").mkdir(parents=True)
    check(work / "Other/Assets", 0)
    game.unlink()
    check(root / "Assets", 0)


def graphics(work):
    root = work / "Graphics"
    project = ["--project", root]
    edit(["--new-project", root], "scene.new_mesh builtin:cube", "project.save")
    scene = root / "Scenes/Main.akscene"
    original = scene.read_bytes()
    game = root / "project.aksettings"
    editor = root / ".akcache/editor.graphics"
    extra = b"# retain custom fields\r\ngraphics.future=7\r\n"
    game.write_bytes(game.read_bytes() + extra)
    baseline = game.read_bytes()
    edit(project, render=work / "before.bmp")
    edit(project, "graphics.editor water 2", "graphics.revert", "graphics.save", "graphics.close",
         render=work / "reverted.bmp")
    assert not editor.exists() and (work / "reverted.bmp").read_bytes() == (work / "before.bmp").read_bytes()
    edit(project, "graphics.editor atmosphere 2", "graphics.editor water 2", "graphics.save", "graphics.close")
    edit(project, render=work / "after.bmp")
    assert (work / "after.bmp").read_bytes() != (work / "before.bmp").read_bytes()
    assert game.read_bytes() == baseline and b"graphics.water=2\n" in editor.read_bytes()
    local = editor.read_bytes()
    edit(project, "graphics.game preset high", "graphics.game rtShadows 1", "graphics.game rtgi 1",
         "graphics.game rtgiRays 3", "graphics.game textureBC3 1", "graphics.save", "graphics.close", "project.build")
    assert extra in game.read_bytes() and editor.read_bytes() == local and scene.read_bytes() == original
    package = root / "Build/game.akpak"
    exported = work / "export.aksettings"
    run(PLAYER, package, "--renderer", "software", "--save-settings", exported)
    data = exported.read_bytes()
    assert b"graphics.rtShadows=1\n" in data and b"graphics.rtgiRays=3\n" in data
    assert b"graphics.water=0\n" in data and data.count(b"graphics.") == 53
    assert b"graphics.textureBC3=1\n" in data
    saved = game.read_bytes()
    for bad in ("rtgiRays 0", "rtgiRays 9", "rtgi yes", "probeSpacing 3", "targetFPS 7",
                "scalePercent 101", "water 3", "textureBC3 2", "preset unknown", "foo 1"):
        edit(project, "graphics.game " + bad, "graphics.save", reject=True)
    assert game.read_bytes() == saved and editor.read_bytes() == local
    edit(project, "graphics.game preset default", "graphics.save")
    assert game.read_bytes() == baseline and editor.read_bytes() == local
    game.write_bytes(saved + b"graphics.rtgi=0\n")
    edit(project, "graphics.game preset low", "graphics.save", reject=True)
    assert game.read_bytes() == saved + b"graphics.rtgi=0\n"


with tempfile.TemporaryDirectory(prefix="ak-workspace-") as directory:
    if len(sys.argv) > 3:
        subprocess.run([Path(sys.argv[3]).resolve(), "--gizmos", "--layout", "gizmos/scene.akscene"], cwd=directory, check=True)
        plants = Path(directory) / "Plants"
        plants.mkdir()
        for i in range(1, 22):
            (plants / f"Plant{i}.obj").write_text("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n", encoding="ascii")
        for mode in ("--palette", "--asset-cards", "--editor-seven", "--scene-volume", "--studio-next", "--studio-modules", "--nav-tiles", "--live", "--graphs", "--land", "--texgen", "--node-ui", "--weapons"):
            subprocess.run([Path(sys.argv[3]).resolve(), mode], cwd=directory, check=True)
    asset_cards(Path(directory))
    safe_start(Path(directory) / "Safe")
    hierarchy(Path(directory))
    depth_and_order(Path(directory))
    projects(Path(directory))
    landscape(Path(directory))
    texture_import(Path(directory))
    terrain_import(Path(directory))
    loose_graphics(Path(directory))
    graphics(Path(directory))
print("Hierarchy, prefabs, rollback, import, streamed textures, graphics profiles, painted terrain, AKPROJECT and multi-scene package passed")
