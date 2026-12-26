"""Canvas authoring, prefab references, runtime clicks and packaged pixels."""
from pathlib import Path
import shlex
import struct
import subprocess
import sys
import tempfile

EDITOR, PLAYER = (Path(arg).resolve() for arg in sys.argv[1:3])


def run(*args, reject=False):
    p = subprocess.run([*args, "--headless"], capture_output=True, timeout=90)
    if p.returncode not in ((1, 2) if reject else (0,)):
        raise AssertionError((args, p.returncode, p.stdout, p.stderr))


def edit(args, *commands, save=None, render=None, reject=False):
    cmd = [EDITOR, *args]
    for command in commands:
        cmd.extend(["--edit", command])
    if save:
        cmd.extend(["--save", save])
    if render:
        cmd.extend(["--render", render])
    run(*cmd, reject=reject)


def widgets(path):
    return [shlex.split(line) for line in path.read_text(encoding="utf-8").splitlines() if line.startswith("widget ")]


def pixel(bmp, x, y):
    offset, = struct.unpack_from("<I", bmp, 10)
    w, h = struct.unpack_from("<ii", bmp, 18)
    bpp, = struct.unpack_from("<H", bmp, 28)
    assert w == 1280 and abs(h) == 720 and bpp == 32
    row = y if h < 0 else h - 1 - y
    b, g, r, _ = struct.unpack_from("4B", bmp, offset + 4*(row*w+x))
    return r, g, b


def check_scene(work):
    original, copy = work / "canvas.akscene", work / "copy.akscene"
    assets = work / "Assets"
    assets.mkdir()
    kit = "Menus/Panel.akprefab"
    edit(["--new-3d", "--assets", assets], "ui.panel Menu", "ui.set flow column", "ui.text Label",
         'ui.set text Меню "Пауза"', "ui.button Go", "ui.set receiver Label", "ui.set fill ff114477",
         "ui.toggle Pause", "select Menu", f"prefab.save {kit}", save=original, render=work / "ed.bmp")
    assert original.read_bytes().startswith(b"AKSCENE 37\n")
    link = next(line for line in original.read_bytes().splitlines() if line.startswith(b"prefab "))
    assert link.startswith(b'prefab 4 1 "Menus/Panel.akprefab" ') and any(map(int, link.split()[-2:]))
    assert widgets(original)[3][3:5] == ["5", "1"] and widgets(assets / kit)[2][3:5] == ["2", "1"]
    source = [original, "--assets", assets]
    edit(source, "select Menu", "edit.duplicate_selection", f"prefab.spawn {kit}", save=copy)
    assert [(r[1], r[3]) for r in widgets(copy) if r[5] == "4"] == [("6", "5"), ("10", "9"), ("14", "13")]
    edit(source, "ui.preview 2", render=work / "portrait.bmp")
    assert (work / "ed.bmp").read_bytes() != (work / "portrait.bmp").read_bytes()
    run(PLAYER, original, "--ui-click", "Pause", "--save", copy)
    assert float(widgets(copy)[-1][-5]) == 1 and widgets(copy)[2][-1] == 'Меню "Пауза"'
    edit(source, "ui.click Pause", "script.step", "script.stop", save=copy)
    assert float(widgets(copy)[-1][-5]) == 0
    edit(source, "ui.click Pause", "script.step", "script.apply", save=copy)
    assert float(widgets(copy)[-1][-5]) == 1
    for cmd in ("ui.set rect 1 2 3", "ui.set opacity 2", "ui.set channel 256", "ui.set anchors 1 0 0 0",
                "ui.set receiver Missing", "ui.set range 1 1 1 0", "ui.set font nan", "ui.set fill zzzz"):
        edit(source, "select Go", cmd, reject=True)
    for cmd in ("ui.set visible off", "ui.set enabled off"):
        edit(source, "select Menu", cmd, save=copy)
        run(PLAYER, copy, "--ui-click", "Go", reject=True)
    edit(source, "select Menu", "prefab.unpack", save=copy)
    data = copy.read_text(encoding="utf-8")
    assert data.startswith("AKSCENE 23\n") and "\nprefab " not in data
    run(PLAYER, copy)
    row = next(line for line in data.splitlines() if line.startswith("widget 6 "))
    copy.write_text(data.replace("AKSCENE 23", "AKSCENE 27"), encoding="utf-8")
    run(PLAYER, copy)
    for bad in (data + row + "\n", data.replace("widget 6 1 5 1 ", "widget 6 1 5 2 "),
                data.replace("widget 6 1 5 1 4 ", "widget 6 1 5 1 20 "), data.replace("AKSCENE 23", "AKSCENE 9999")):
        assert bad != data
        copy.write_text(bad, encoding="utf-8")
        run(PLAYER, copy, reject=True)
    edit(["--new-2d"], "ui.text Label", "ui.set text Первая\nВторая", save=original)
    run(PLAYER, original, "--save", copy)
    assert copy.read_bytes() == original.read_bytes()


def check_project(work):
    root, tile = work / "Project", work / "tile.bmp"
    tile.write_bytes(struct.pack("<2sIHHI IiiHHIIiiII", b"BM", 58, 0, 0, 54, 40, 1, 1, 1, 24, 0, 4, 0, 0, 0, 0)
                     + bytes([40, 100, 220, 0]))
    edit(["--new-project", root], "ui.canvas HUD", "ui.button Button", "ui.set rect 0 0 200 60",
         "ui.set fill ff114477", "ui.set text Играть", "project.save", "project.new2d Scenes/Side.akscene",
         "project.scene Scenes/Side.akscene", "assets.folder Art", f"assets.import {tile}", "ui.image Logo", "ui.set image Art/tile.bmp",
         "ui.set rect 0 0 80 80", "project.save", "project.build")
    pak = root / "Build/game.akpak"
    lo, hi = work / "loose.bmp", work / "package.bmp"
    run(PLAYER, "--project", root, "Scenes/Side.akscene", "--renderer", "software", "--render", lo)
    (root / "Assets/Art/tile.bmp").unlink()
    run(PLAYER, "--pak", pak, "Scenes/Side.akscene", "--renderer", "software", "--render", hi)
    assert hi.read_bytes() == lo.read_bytes() and pixel(hi.read_bytes(), 640, 360) == (220, 100, 40)
    modes = ["software"]
    if "--vulkan" in sys.argv:
        modes += ["vulkan", "vulkan-deferred", "vulkan-hybrid"]
    alpha = work / "alpha.akscene"
    edit(["--new-3d"], "ui.canvas Screen", "ui.set fill ff0000ff", "ui.panel Mask", "ui.set fill 80ff0000", save=alpha)
    for mode in modes:
        run(PLAYER, alpha, "--renderer", mode, "--render", hi)
        assert pixel(hi.read_bytes(), 640, 360) == (128, 0, 127) and pixel(hi.read_bytes(), 10, 10) == (0, 0, 255), mode
        run(PLAYER, pak, "--renderer", mode, "--render", hi)
        bmp = hi.read_bytes()
        assert pixel(bmp, 565, 360) == (17, 68, 119), (mode, pixel(bmp, 565, 360))
        assert any(pixel(bmp, x, y)[0] > 170 for y in range(348, 373) for x in range(590, 690)), mode
        run(PLAYER, "--pak", pak, "Scenes/Side.akscene", "--renderer", mode, "--render", hi)
        assert pixel(hi.read_bytes(), 640, 360) == (220, 100, 40), mode


with tempfile.TemporaryDirectory() as directory:
    check_scene(Path(directory))
    check_project(Path(directory))
print("AKSCENE 23, prefab links, UI clicks, UTF-8, packaged images and rendering passed")
