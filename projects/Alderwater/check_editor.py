"""Run with Python 3, the matching ak_editor binary, and a pristine Detail game directory."""
import argparse
import shutil
import subprocess
import tempfile
from pathlib import Path


def read_map(path):
    lines = path.read_text(encoding="utf-8-sig").splitlines()
    for key, count in [("entity", 2099), ("mesh", 2092), ("terrain", 9), ("collider", 2945)]:
        assert sum(line.startswith(key + " ") for line in lines) == count, (path, key)
    x = float(next(line for line in lines if line.startswith('entity 12 1 "WaterOak" ')).split()[4])
    i = next(i for i, line in enumerate(lines) if line.startswith("terrain 3 1 256 "))
    heights = [float(v) for row in lines[i+1:i+258] for v in row.split()]
    assert len(heights) == 257 ** 2
    return x, heights


def exercise(exe, project, folder):
    p = folder / "Луг с озером"
    for sub in ("Assets", "Scenes"):
        shutil.copytree(project / sub, p / sub)
    for name in ("project.akproject", "project.aksettings"):
        shutil.copy2(project / name, p / name)

    def edit(*args, render=None, gpu=False):
        cmd = [exe, "--headless", "--no-vt", "--viewport", "vulkan" if gpu else "cpu",
               "--workers", "4" if gpu else "0", *args]
        if render:
            frame = folder / (render + ".bmp")
            cmd += ["--render", frame]
        subprocess.run(cmd, cwd=p, check=True, timeout=360)
        if render:
            with frame.open("rb") as f:
                assert f.read(2) == b"BM" and frame.stat().st_size > 1280 * 800 * 3
        print("OK", render or str(args[-1]), flush=True)

    main = "Scenes/Alderwater.akscene"
    x, initial = read_map(p / main)
    assert x == 10.5
    edit("--project", p, main, "--edit", "select Grassland", "--edit", "terrain raise -8 -55 4 0.35",
         "--edit", "edit.undo", "--edit", "edit.redo", "--edit", "select WaterOak",
         "--edit", "set position.x 11.75", "--edit", "scene.save")
    x, saved = read_map(p / main)
    changed = sum(abs(a-b) > 0.001 for a, b in zip(initial, saved))
    assert x == 11.75 and 3 < changed < 60 and max(b-a for a, b in zip(initial, saved)) > 0.2
    print("Edited vertices", changed, flush=True)
    copy = folder / "reopened.akscene"
    edit("--project", p, main, "--save", copy, render="reopened")
    assert read_map(copy) == (x, saved)
    edit("--project", p, "Scenes/Dawn.akscene", "--edit", "select View", render="camera")
    edit("--project", p, "Scenes/Oak.akscene", "--edit", "view.land", render="landscape")
    edit(p / "project.akproject", "--edit", "project.scene Scenes/Dawn.akscene",
         "--edit", "project.scene Scenes/Oak.akscene", "--save", folder / "oak.akscene")
    read_map(folder / "oak.akscene")
    edit("--new-3d", render="untagged")
    if args.vulkan:
        edit("--project", p, main, "--edit", "select WaterOak", render="vulkan", gpu=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("editor", type=Path)
    parser.add_argument("game", type=Path)
    parser.add_argument("--vulkan", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as d:
        exercise(args.editor.resolve(), args.game.resolve(), Path(d).resolve())
