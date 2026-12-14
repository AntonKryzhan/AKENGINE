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


def check(editor, player, folder):
    assets = sorted(folder.glob("*.asset"))
    if not assets:
        raise ValueError(f"No .asset files in {folder}")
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
            action = "terrain.graph apply" if 12 in kinds else "terrain.graph populate"
            run(*cmd, "--edit", action, "--save", scene)
            run(*cmd[:-1], f"terrain.graph.open {graph}", "--edit", action, "--save", again)
            assert scene.read_bytes() == again.read_bytes(), asset
            run(player, scene, "--headless", "--ticks", "1")
            print(asset.stem, len(nodes), action, "OK")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit("usage: test_mapmagic.py ak_editor ak_player MapMagic/Demo/Graphs")
    check(*(Path(p).resolve() for p in sys.argv[1:]))
