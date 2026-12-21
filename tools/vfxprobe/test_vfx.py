"""Render through the shipping hosts. Pass --vulkan for compute and framebuffer comparisons."""
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile

EDITOR, PLAYER = (Path(arg).resolve() for arg in sys.argv[1:3])
VULKAN = "--vulkan" in sys.argv[3:]
BASE = """AKSCENE 11
name "Vfx"
entity 1 1 "Eye" 0 0 -6 0 0 0 1 1 1
camera 1 1 60 0.05 500 1
"""
FX = """entity 2 1 "FX" 0 -1 0 0 0 0 1 1 1
mesh 2 1 "builtin:plane" "builtin:default"
emitter 2 1 1 41 160 1.8 0 3 28 0.4 0 -1 0 0.46 0.12 90 2 0.92 0.1 1 0.05 0.02 0.97
"""
PROJECTION = """entity 2 1 "Model" 0 0 0 0 0 0 4 4 1
mesh 2 1 "builtin:cube" "builtin:default"
entity 3 1 "Mark" 0 0 -0.5 -90 0 0 3 0.25 3
"""
TRAIL = """entity 2 1 "Floor" 0 0 0 0 0 0 1 1 1
entity 3 1 "Walker" -2 0 0 0 0 0 1 1 1
"""


def run(*cmd, reject=False):
    p = subprocess.run([*cmd, "--headless"], capture_output=True, timeout=90)
    report = (p.stdout + p.stderr).decode("utf-8", "replace")
    if p.returncode not in ((1, 2) if reject else (0,)) or any(
        flag in report for flag in ("DLM native error", "Validation Error", "VUID-", "SYNC-HAZARD")
    ):
        raise AssertionError((cmd, p.returncode, report))
    return report


def edit(path, *commands, save=None, render=None, export=None, reject=False):
    args = [EDITOR, path, "--assets", assets]
    for command in commands:
        args.extend(("--edit", command))
    for flag, value in (("--save", save), ("--render", render), ("--export", export)):
        if value is not None:
            args.extend((flag, value))
    run(*args, reject=reject)


def frame(path, renderer="software", ticks=60, hold=None):
    out = root / "frame.bmp"
    args = [PLAYER, path, "--stream-stats", "--ticks", str(ticks), "--renderer", renderer, "--render", out]
    if hold is not None:
        args.extend(("--hold", str(hold)))
    if path.suffix != ".akpak":
        args.extend(("--assets", assets))
    stats = run(*args)
    bmp = out.read_bytes()
    assert bmp[:2] == b"BM" and struct.unpack_from("<iiHH", bmp, 18) == (1280, -720, 1, 32)
    return bmp[54:], {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", stats)}


def rgb(b, x, y):
    at = (1280*y+x)*4
    return tuple(b[at:at+3][::-1])


def coverage(b):
    return sum(rgb(b, x, y) != rgb(b, 0, 0) for y in range(0, 720, 8) for x in range(0, 1280, 8))


def compare(a, b):
    # Compare sampled RGB only over the union of foreground pixels.
    n = error = 0
    for y in range(0, 720, 3):
        for x in range(0, 1280, 3):
            c, d = rgb(a, x, y), rgb(b, x, y)
            if c != rgb(a, 0, 0) or d != rgb(b, 0, 0):
                n += 3
                error += sum(abs(u-v) for u, v in zip(c, d))
    assert n > 300 and error < 1.5*n, (n, error)


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    assets = root / "Assets"
    assets.mkdir()
    original, scene, copy, invalid = [root / (name + ".akscene") for name in ("source", "scene", "copy", "invalid")]
    package = root / "game.akpak"
    panel = root / "panel.bmp"
    original.write_text(BASE + FX)
    edit(original, "select FX", "view.vfx", "vfx.set Shape Disk", "vfx.set WindX 0.1", "vfx.set Noise 0.15",
         "vfx.curve Size 0.8 1.5 0.5 0", "vfx.curve Alpha 1 1 0.5 0", "preview 1", save=scene, render=panel, export=package)
    assert panel.read_bytes()[:2] == b"BM"
    data = scene.read_text()
    assert data.startswith("AKSCENE 26\n") and "vfx 2 1 5 0 0 " in data
    edit(scene, "select FX", "script.run 12", "script.stop", save=copy)
    assert copy.read_bytes() == scene.read_bytes()
    cpu, _ = frame(scene)
    assert coverage(cpu) > 250 and cpu == frame(package)[0]
    edit(scene, "select FX", "vfx.remove", save=copy)
    assert copy.read_text().startswith("AKSCENE 11\n") and frame(copy)[0] == frame(original)[0]
    for bad in ("vfx.curve Glow 0 1 1", "vfx.curve Glow 1 17 1 1", "vfx.set Noise -1", "vfx.set Backend ZIP",
                "vfx.set ExtentX -1", "decal.image missing.bmp", "trail.add Unknown"):
        edit(scene, "select FX", bad, reject=True)
    invalid.write_text(data.replace("AKSCENE 26", "AKSCENE 25"))
    edit(invalid, reject=True)
    assert frame(invalid)[0] == frame(original)[0]  # Older versions skip unknown records in the player.
    for malformed in (data.replace("vfx 2 1", "vfx 2 2"),
                      data.replace("vfx 2 1 5", "vfx 2 1 6"), data + data[data.index("vfx "):],
                      data.replace("vfx 2 1 5 0 0", "vfx 2 1 5 0 2")):
        invalid.write_text(malformed)
        edit(invalid, reject=True)
        run(PLAYER, invalid, "--ticks", "1", reject=True)
    modes = ["software"]
    if VULKAN:
        modes += ["vulkan-deferred", "vulkan-hybrid"]
        edit(scene, "select FX", "vfx.set Backend CPU", save=copy)
        gpu, stats = frame(scene, modes[1])
        fallback, forced = frame(copy, modes[1])
        assert stats["fxGPU"] == 161 and stats["fxJobs"] == 1 and stats["vertices"] == 4
        assert forced["fxGPU"] == 0 and forced["vertices"] == 644
        compare(gpu, fallback)
        compare(gpu, frame(package, modes[2])[0])
        for preset in ("Fire", "Smoke", "Sparks", "Magic"):
            edit(scene, "select FX", "vfx.preset " + preset, save=copy)
            if preset == "Fire":
                flame = copy.read_text()
                assert flame.startswith("AKSCENE 28\n") and "vfx 2 1 6 " in flame
                invalid.write_text(flame.replace("AKSCENE 28", "AKSCENE 27"))
                edit(invalid, reject=True)
                run(PLAYER, invalid, "--ticks", "1", reject=True)
            edit(copy, "select FX", "vfx.set Backend CPU", save=invalid)
            captured = frame(copy, modes[1], 40)[0]
            compare(captured, frame(invalid, modes[1], 40)[0])
            if preset == "Fire":
                hot = sum(captured[i] > 155 and captured[i + 1] > 222 and captured[i + 2] > 235
                          for i in range(0, len(captured), 4))
                assert hot > 40, ("missing yellow-white flame core", hot)
        edit(scene, "select FX", "vfx.preset Sparks", "set fx.rate 4096", "vfx.set Blend Alpha", save=copy)
        image, stats = frame(copy, modes[1], 35)
        assert stats["fxGPU"] == 4096 and stats["vertices"] == 4 and coverage(image) > 400
        edit(copy, "select FX", "vfx.set Backend CPU", save=invalid)
        compare(image, frame(invalid, modes[1], 35)[0])
        # Sixteen workgroups fill the frame budget. The seventeenth must not overflow the SSBO.
        burst = copy.read_text().splitlines()
        records = [line for line in burst if line.startswith(("entity 2 ", "mesh 2 ", "emitter 2 ", "vfx 2 "))]
        groups = [line.replace(" 2 1 ", f" {i} 1 ", 1).replace('"FX"', f'"FX{i}"') for i in range(2, 19) for line in records]
        invalid.write_text(BASE.replace("AKSCENE 11", "AKSCENE 26") + "\n".join(groups) + "\n")
        cloud, stats = frame(invalid, modes[2], 35)
        assert stats["fxGPU"] == 65536 and stats["fxJobs"] == 16 and stats["vertices"] == 64 and coverage(cloud) > 400
    original.write_text(BASE.replace("0 0 -6", "0 0 0") + "camera2d 1 1 6\n")
    edit(original, "scene.new_particles2d", "vfx.preset Fire", "view.vfx", "preview 0.75", save=scene, render=panel)
    name = next(line.split('"')[1] for line in scene.read_text().splitlines() if line.startswith("entity 2 "))
    edit(scene, "select " + name, "vfx.set Blend Alpha", save=copy)
    for mode in modes:
        fire, _ = frame(scene, mode, 57)
        alpha, _ = frame(copy, mode, 57)
        assert coverage(fire) > 40 and fire != alpha
    original.write_text(BASE + PROJECTION)
    edit(original, "select Mark", "decal.add Ring", "decal.set Glow 2", "decal.set Red 1", "decal.set Opacity 1",
         "view.vfx", save=scene, render=panel)
    edit(scene, "select Mark", "decal.set Cutoff 2", reject=True)
    edit(scene, "select Mark", "decal.set Kind Disc", save=copy)
    for mode in modes:
        ring, _ = frame(scene, mode)
        blank, _ = frame(original, mode)
        disc, _ = frame(copy, mode)
        assert rgb(ring, 640, 360) == rgb(blank, 640, 360) != rgb(disc, 640, 360)
        assert rgb(ring, 775, 360)[0] > 170 and rgb(ring, 820, 360) == rgb(blank, 820, 360)
    # BMP bottom row green, top row red. Test orientation and package texture dependencies.
    pixels = bytes((0, 255, 0))*32 + bytes((0, 0, 255))*32
    (assets / "paint.bmp").write_bytes(struct.pack("<2sIHHIIiiHHIIiiII", b"BM", 54+len(pixels), 0, 0, 54, 40,
                                             8, 8, 1, 24, 0, len(pixels), 0, 0, 0, 0) + pixels)
    edit(scene, "select Mark", "decal.image paint.bmp", save=copy, export=package)
    for mode in modes:
        image, _ = frame(copy, mode)
        assert rgb(image, 640, 270)[0] > 170 and rgb(image, 640, 450)[1] > 170
        assert image == frame(package, mode)[0]
    if VULKAN:
        # A projector, a particle job, AKARI and Film share the same device storage.
        post = """post 1 1 0.12 1 0.5 1 1 0.12 1 1.2 1 1 32 0.9 8 4
film 0.75 0.9 -4 4 2.5 1 0.625 0.5 0 0.18 0.8 2 12 0 0.18 0.08
akari 3 0.9 1 1 0.35 3.8 0.4 0 0.056 0.65 0.11 0.39 1 0 0.5 0.95 1.73 1.46 2.1 0
"""
        source = copy.read_text().replace('name "Vfx"\n', 'name "Vfx"\n' + post)
        effect = FX.replace(" 2 1 ", " 4 1 ").replace('0 -1 0 0 0 0 1 1 1', '0 -1 -2 0 0 0 1 1 1')
        invalid.write_text(source + effect)
        edit(invalid, "select FX", "vfx.preset Magic", save=scene)
        mixed, stats = frame(scene, modes[2], 57)
        assert stats["fxGPU"] == 191 and stats["fxJobs"] == 1 and coverage(mixed) > 1200
        edit(scene, "select FX", "vfx.set Backend CPU", save=invalid)
        compare(mixed, frame(invalid, modes[2], 57)[0])
    edit(copy, "select Mark", "decal.remove", save=invalid)
    assert "mesh 3 " not in invalid.read_text() and frame(invalid)[0] == frame(original)[0]
    original.write_text(BASE + TRAIL)
    edit(original, "select Floor", "nav.surface 20 12", "select Walker", "ai.add", "bt.add 1 MoveBy 8 0 0",
         "trail.add Add", "trail.set Width 0.8", "trail.set Life 3", "view.vfx", save=scene, render=panel)
    edit(scene, "select Walker", "script.run 70", "script.stop", save=copy)
    assert scene.read_bytes() == copy.read_bytes()
    for mode in modes:
        strip, _ = frame(scene, mode, 80)
        assert rgb(strip, 640, 360)[2] > 100 and coverage(strip) > 160
        assert coverage(frame(scene, mode, 420)[0]) == 0
    original.write_text(BASE + 'entity 2 1 "Emitter" -2 0 0 0 90 0 1 1 1\n')
    edit(original, "select Emitter", "weapon.add auto", "weapon.input 1", "weapon.tracer_mm 64",
         "weapon.range 4", save=scene)
    for mode in modes:
        beam, stats = frame(scene, mode, 1, 0x30001)
        assert stats["shots"] == 1 and stats["inFlight"] == 0 and coverage(beam) > 20, (mode, coverage(beam))
        assert coverage(frame(scene, mode, 6, 0x30001)[0]) == 0
    print("VFX scene, editor, packages, projection, tracer expiry and renderer tests passed", *modes)
