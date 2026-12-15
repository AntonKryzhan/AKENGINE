"""Round-trip MapMagic 2 demo graphs supplied separately from the engine."""
from pathlib import Path
import subprocess
import sys
import tempfile


def run(*cmd):
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=90)
    log = p.stdout.decode("utf-8", "replace")
    if p.returncode or "DLM native error" in log:
        raise AssertionError((cmd, p.returncode, log))


def check_brushes(editor, player, brush):
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        first, next_scene, restored = (root / f"{n}.akscene" for n in ("before", "after", "undo"))
        start = [editor, "--new-3d", "--headless", "--edit", "scene.new_terrain 32 32 8 42"]
        def edit(*actions, out):
            run(*start, *(part for action in actions for part in ("--edit", action)), "--save", out)
        def read(path):
            lines = path.read_text().splitlines()
            result = {}
            for i, line in enumerate(lines):
                if not line.startswith("terrain "):
                    continue
                entity = int(line.split()[1])
                heights = " ".join(lines[i+1:i+34]).split()
                paint = [0]*1089
                if lines[i+34].strip() == "1089":
                    paint = list(map(int, " ".join(lines[i+35:i+68]).split()[:1089]))
                assert len(heights) == len(paint) == 1089
                result[entity] = heights, paint
            return result
        edit(out=first)
        base, _ = read(first)[3]
        for name in ("Texture", "Slope", "Cavity", "SlopeCavity"):
            load = f"terrain.graph.open {brush / (name + '.asset')}"
            edit(load, "terrain.graph.stamp 0 0 5 1", out=next_scene)
            heights, weights = read(next_scene)[3]
            assert heights == base and any(weights), name
            for i, rgb in enumerate(weights):
                if (i%33-16)**2 + (i//33-16)**2 >= 25:
                    assert not rgb, (name, i)
                assert sum((rgb >> sh) & 255 for sh in (0, 8, 16)) <= 255
            if name == "Texture":
                assert weights[544] == 191
        edit(f"terrain.graph.open {brush / 'Constant.asset'}", "terrain.graph apply", out=next_scene)
        heights, _ = read(next_scene)[3]
        assert heights[0] != base[0] and heights[1:] == base[1:]
        grid = "terrain.graph expand"
        load = f"terrain.graph.open {brush / 'Texture.asset'}"
        stamp = "terrain.graph.stamp 16 0 6 1"
        edit(grid, out=first)
        edit(grid, load, stamp, out=next_scene)
        edit(grid, load, stamp, "edit.undo", out=restored)
        assert restored.read_bytes() == first.read_bytes()
        edit(grid, load, stamp, "edit.undo", stamp, out=restored)
        assert restored.read_bytes() == next_scene.read_bytes()
        old, new = read(first), read(next_scene)
        assert len(new) == 9 and [i for i in new if old[i] != new[i]] == [3, 8]
        assert all(new[i][0] == old[i][0] for i in new)
        assert new[3][1][32::33] == new[8][1][::33] and new[8][1][16*33] == 191
        run(player, next_scene, "--headless", "--ticks", "2")
        for args in ("0 0 0 1", "0 0 2 -1", "4096 0 2 1", "0 0 2 1 4"):
            rejected = subprocess.run([*start, "--edit", load, "--edit", "terrain.graph.stamp " + args],
                                      capture_output=True, timeout=30)
            assert rejected.returncode > 0 and b"DLM native error" not in rejected.stderr + rejected.stdout
        print("Four layer brushes, transparent height range, cross-tile stamp and one-step undo OK")


def check(editor, player, folder):
    assets = sorted(folder.glob("*.asset"))
    if not assets:
        raise ValueError(f"No .asset files in {folder}")
    brush = folder.parent.parent / "Brush" / "Graphs"
    if folder.name == "Graphs" and folder.parent.name == "Demo":
        extra = sorted(brush.glob("*.asset")) + sorted((folder.parent / "Compatibility").rglob("*.asset"))
        assets.extend(p for p in extra if b"GraphSerializer200Beta+SerializedDataProt" in p.read_bytes())
    for asset in assets:
        with tempfile.TemporaryDirectory() as tmp:
            graph = Path(tmp) / "terrain.akgraph"
            scene = Path(tmp) / "first.akscene"
            again = Path(tmp) / "second.akscene"
            cmd = [editor, "--new-3d", "--headless", "--edit", "scene.new_terrain 32 32 8 42",
                   "--edit", f"terrain.graph.open {asset}"]
            save = ["--edit", f"terrain.graph.save {graph}"]
            run(*cmd, *save)
            header, *nodes = graph.read_text().splitlines()
            magic, version, seed, count = header.split()
            assert (magic, version) == ("AKGRAPH", "1") and 0 < int(count) == len(nodes) <= 192
            kinds = [int(n.split()[0]) for n in nodes]
            if not set(kinds).intersection((12, 13, 14, 53, 54)):
                assert asset.parent == brush and asset.stem in ("MoveHeight", "Grass", "ForestObjects", "ForestTrees")
                copy = Path(tmp) / "copy.akgraph"
                run(*cmd[:-1], f"terrain.graph.open {graph}", "--edit", f"terrain.graph.save {copy}")
                assert copy.read_bytes() == graph.read_bytes()
                print(asset.stem, len(nodes), "editable branches only")
                continue
            action = "terrain.graph apply" if 12 in kinds or 13 in kinds else "terrain.graph populate"
            run(*cmd, "--edit", action, "--save", scene)
            run(*cmd[:-1], f"terrain.graph.open {graph}", "--edit", action, "--save", again)
            assert scene.read_bytes() == again.read_bytes(), asset
            run(player, scene, "--headless", "--ticks", "1")
            if 12 not in kinds and set(kinds).intersection((14, 53, 54)):
                run(*cmd, "--edit", "terrain.graph populate", "--save", scene)
                run(player, scene, "--headless", "--ticks", "1")
            print(asset.stem, len(nodes), action, "OK")

    if all((brush / f"{name}.asset").is_file() for name in ("Texture", "Slope", "Cavity", "SlopeCavity", "Constant")):
        check_brushes(editor, player, brush)
    if (brush / "Function.asset").is_file():
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for name in ("Function", "Noise", "SlopeCavity"):
                for suffix in (".asset", ".asset.meta"):
                    src = brush / (name + suffix)
                    (root / src.name).write_bytes(src.read_bytes())
            source = root / "Function.asset"
            export = root / "terrain.akgraph"
            scene = root / "function.akscene"
            copy = root / "copy.akscene"
            cmd = [editor, "--new-3d", "--headless", "--edit", "scene.new_terrain 32 32 8 42",
                   "--edit", f"terrain.graph.open {source}"]
            run(*cmd, "--edit", f"terrain.graph.save {export}", "--edit", "terrain.graph apply", "--save", scene)
            kinds = [int(n.split()[0]) for n in export.read_text().splitlines()[1:]]
            assert kinds.count(69) == 1 and kinds.count(70) == 3 and kinds.count(13) == 3
            assert kinds.count(12) == 1 and 9 in kinds and 19 in kinds and 1 in kinds
            run(*cmd[:-1], f"terrain.graph.open {export}", "--edit", "terrain.graph apply", "--save", copy)
            assert scene.read_bytes() == copy.read_bytes()
            run(player, scene, "--headless", "--ticks", "5")
            print("Function", len(kinds), "two sibling calls and native round-trip OK")
            raw = source.read_bytes()
            def guid(name):
                return (root / (name + ".asset.meta")).read_bytes().split(b"guid: ")[1][:32]
            for bad in (raw.replace(guid("Noise"), b"0"*32), raw.replace(guid("Noise"), guid("Function")),
                        raw.replace(b"special: Maps Set", b"special: Missing")):
                assert bad != raw
                source.write_bytes(bad)
                rejected = subprocess.run(cmd, capture_output=True, timeout=30)
                assert rejected.returncode > 0 and b"DLM native error" not in rejected.stderr + rejected.stdout
            source.write_bytes(raw)
            (root / "alias.asset").write_bytes((root / "Noise.asset").read_bytes())
            (root / "alias.asset.meta").write_bytes((root / "Noise.asset.meta").read_bytes())
            rejected = subprocess.run(cmd, capture_output=True, timeout=30)
            assert rejected.returncode > 0 and b"DLM native error" not in rejected.stderr + rejected.stdout
            print("Missing, recursive, renamed and duplicate function references rejected")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit("usage: test_mapmagic.py ak_editor ak_player MapMagic/Demo/Graphs")
    check(*(Path(p).resolve() for p in sys.argv[1:]))
