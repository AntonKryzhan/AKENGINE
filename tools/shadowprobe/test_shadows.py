"""S99-S118 shadows, clustered lights, scattering, probes, ray queries and RTGI."""
import argparse
import json
from pathlib import Path
import struct
import subprocess
import tempfile


def scene(root, *, pins=False, sun=True):
    path = root / "level.akscene"
    lines = ["AKSCENE 6", 'name "Shadows"', 'entity 1 1 "Eye" 0 2 -2 14 0 0 1 1 1',
             "camera 1 1 56 0.05 500 1", f'entity 2 1 "Sun" 0 10 0 {"41 96" if pins else "53 45"} 0 1 1 1',
             'entity 3 1 "Floor" 0 -0.15 6 0 0 0 21 0.3 20', 'mesh 3 1 "builtin:cube" "builtin:default"']
    if sun:
        lines.append("light 2 1 directional 5 1 0.96 0.88 10 20 35")
    if pins:
        for i in range(32):
            x, z = (i%8-3.5)*.45, 2+(i//8)*.9
            lines += [f'entity {i+4} 1 "Pin{i}" {x} 0.075 {z} 0 0 0 0.028 0.15 0.028',
                      f'mesh {i+4} 1 "builtin:cube" "builtin:default"']
    else:
        lines += ['entity 4 1 "Cube" 0 1 4 0 15 0 1.5 2 1.5', 'mesh 4 1 "builtin:cube" "builtin:default"',
                  'entity 5 1 "Ball" -2 1 6 0 0 0 1.2 1.2 1.2', 'mesh 5 1 "builtin:sphere" "builtin:default"',
                  'entity 6 1 "Tip" 2 0.45 3.8 0 0 0 0.1 0.9 0.1', 'mesh 6 1 "builtin:cube" "builtin:default"']
    path.write_text("\n".join(lines)+"\n", encoding="utf-8")
    return path


def run(host, level, *args, reject=False):
    cmd = [host, level, "--headless", "--assets", level.parent, *args]
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=180)
    log = p.stdout.decode("utf-8", "replace")
    if p.returncode not in ((1, 2) if reject else (0,)) or any(
        tag in log for tag in ("VUID-", "SYNC-HAZARD", "Validation Error", "DLM native error")
    ):
        raise AssertionError((cmd, p.returncode, log))
    return log


def capture(host, level, *args, editor=False, renderer="vulkan-hybrid", frames=4):
    trace, bmp = level.with_suffix(".json"), level.with_suffix(".bmp")
    trace.unlink(missing_ok=True)
    bmp.unlink(missing_ok=True)
    params = ["--edit", f"profile.vulkan {frames}"] if editor else [
        "--renderer", renderer, "--profile-frames", str(frames), "--stream-stats"]
    log = run(host, level, *params, *args, "--render", bmp, "--profile", trace)
    if not editor:
        assert " shadowCacheHits=" in log and " shadowRedrawn=" in log, log
    rows = [r for r in json.loads(trace.read_bytes())["akProfile"]["samples"] if r["shadowBytes"]]
    assert len(rows) == frames
    for r in rows:
        assert r["shadowResident"] == min(r["shadowRequested"], r["shadowCapacity"])
        assert r["shadowRedrawn"] + r["shadowCacheHits"] == r["shadowResident"]
        assert bool(r["shadowDraws"]) == bool(r["shadowRedrawn"])
        assert r["shadowInstances"] >= r["shadowDraws"]
    image = bmp.read_bytes()
    assert image[:2] == b"BM" and len(image) > 1024
    return rows, image[struct.unpack_from("<I", image, 10)[0]:]


def vt_shadows(root, player):
    # A virtual map triggers paging. The other meshes must still sample the
    # white fallback texel, even when a shadow table is inserted before it.
    level = scene(root)
    mesh = 'mesh 6 1 "builtin:cube" '
    level.write_text(level.read_text(encoding="utf-8").replace(mesh+'"builtin:default"', mesh+'"white.mtl"'), encoding="utf-8")
    (root / "white.mtl").write_text("newmtl White\nKd 1 1 1\nmap_Kd white.tga\n", encoding="ascii")
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, 512, 512, 32, 40)
    (root / "white.tga").write_bytes(header + b"\xff" * (512*512*4))
    direct, reference = capture(player, level, "--no-vt", frames=1)
    virtual, actual = capture(player, level, "--vt", frames=1)
    assert not direct[0]["virtualTextures"] and virtual[0]["virtualTextures"]
    assert virtual[0]["shadowRedrawn"] and virtual[0]["pageUploads"] and reference == actual
    print("Raster shadows preserve the fallback material on first VT upload")


def gpu(root, level, editor, player):
    warm, reference = capture(player, level)
    assert warm[0]["shadowRequested"] > 256 and warm[0]["shadowRedrawn"] == 256
    assert warm[1]["shadowFeedback"] > 0 and warm[1]["shadowCacheHits"] > 0
    assert warm[-1]["shadowCacheHits"] == 256 and warm[-1]["shadowFlags"] == 3
    cold, full = capture(player, level, "--no-shadow-cache")
    assert all(r["shadowRedrawn"] == 256 for r in cold) and reference == full
    print("GPU feedback, 256 pages reused, cached and full redraws identical")
    disabled, direct = capture(player, level, "--no-shadows", frames=1)
    assert disabled[-1]["shadowCapacity"] == 0
    assert sum(a < b for a, b in zip(reference, direct)) > 1000
    pcf, sharp = capture(player, level, "--no-pcss")
    assert pcf[-1]["shadowFlags"] == 2 and sharp != reference
    edit, _ = capture(editor, level, "--shadow-pages", "96", editor=True)
    assert edit[-1]["shadowResident"] == 96 and edit[-1]["shadowCacheHits"] > 0
    print("Sun occlusion, PCSS and editor page limit OK")
    pins = scene(root, pins=True)
    tight, contact = capture(player, pins, "--shadow-pages", "64", renderer="vulkan-deferred")
    plain, no_contact = capture(player, pins, "--shadow-pages", "64", "--no-contact-shadows", renderer="vulkan-deferred")
    assert tight[-1]["shadowBytes"] < warm[-1]["shadowBytes"] and tight[-1]["shadowResident"] == 64
    assert plain[-1]["shadowFlags"] == 1 and sum(a < b for a, b in zip(contact, no_contact)) > 10
    dark, _ = capture(player, scene(root, sun=False), frames=2)
    assert all(r["shadowRequested"] == r["shadowDraws"] == 0 for r in dark)
    print("Screen-space contacts, coarse fallback and empty light list OK")


def volumetric(root, player):
    level = scene(root)
    base = level.read_text(encoding="utf-8").replace("AKSCENE 6", "AKSCENE 38")
    fog = "environment 0 15 0 1.2 0.45 0 0.14 0.06 0 -0.5 0.05 0.36\n"
    lamp = 'entity 8 1 "Lamp" 2.5 3.5 2 0 0 0 1 1 1\nlight 8 1 point 140 1 0.96 0.88 15 20 35\n'
    base = base.replace("entity 1 1", fog+"entity 1 1")+lamp
    settings = "volumetric 1 1.5 2 1 0.48 0.2 0.8 1 0.4 0.25 0.1 35 0.5 0.5 24\n"

    def render(record, *args, slices=24, renderer="vulkan-deferred"):
        level.write_text(base+record, encoding="utf-8")
        rows, pixels = capture(player, level, *args, renderer=renderer, frames=1)
        assert rows[0]["volumeSlices"] == slices
        return rows[0]["lightingBufferBytes"], pixels

    size, lit = render(settings)
    legacy = render("", slices=48)
    defaults = "volumetric 1 0.62 1 1 0.63 0.36 1 1 1 1 0 600 0 0 48\n"
    assert size < legacy[0] and legacy == render(defaults, slices=48)
    off = render(settings.replace("volumetric 1", "volumetric 0"), slices=0)
    assert off == render(settings, "--no-volumetrics", slices=0) and off[0] < size
    assert off[0] < render(settings, "--volume-slices", "16", slices=16)[0] < size
    for changed in ("1.5 0 1", "1.5 2 0"):
        _, image = render(settings.replace("1.5 2 1", changed))
        assert sum(a > b for a, b in zip(lit, image)) > 1000
    assert lit != render(settings.replace("0.1 35", "32 35"))[1]
    assert lit != render(settings.replace("0.8 1", "0 1"))[1]
    for mode in ("vulkan-forward-plus", "vulkan-hybrid"):
        _, image = render(settings, renderer=mode)
        assert sum(abs(a-b) for a, b in zip(lit, image)) < len(lit)
    base = base.replace("1.2 0.45 0 0.14", "1.2 0.80 0 0.14")
    assert render(settings)[1] != render(settings.replace("0.5 24", "0 24"))[1]
    print("Sky volumetrics, directional and local gain, range, cloud shadows and slice budgets OK")


def local_lights(root, editor, player):
    level = scene(root, sun=False)
    base = level.read_text(encoding="utf-8")
    point = 'entity 8 1 "Lamp" 2.5 3.5 2 0 0 0 1 1 1\nlight 8 1 point 140 1 0.96 0.88 15 20 35\n'
    spot = 'entity 7 1 "Spot" -3 4 2 44 45 0 1 1 1\nlight 7 1 spot 220 0.5 0.6 1 16 24 40\n'
    for light, faces in ((point, 6), (spot, 1), (spot.replace("24 40", "24 115"), 6)):
        level.write_text(base+light, encoding="utf-8")
        rows, shaded = capture(player, level, frames=2, renderer="vulkan-deferred")
        on = rows[-1]
        assert rows[0]["localShadowDraws"] > 0 and not on["localShadowDraws"]
        assert on["localFaces"] == on["localFaceHits"] == faces
        off, direct = capture(player, level, "--no-local-shadows", frames=1, renderer="vulkan-deferred")
        assert off[0]["localFaces"] == 0 and off[0]["shadowBytes"] < on["shadowBytes"]
        assert sum(a < b for a, b in zip(shaded, direct)) > 1000
    print("Point, spot and wide cone shadows cast and reuse depth")

    fog = "environment 0 20 0 1.2 0.1 0 0.14 0.06 0 -0.5 0.05 0.36\n"
    weather = base.replace("AKSCENE 6", "AKSCENE 17").replace("entity 1 1", fog+"entity 1 1")
    level.write_text(weather+point+spot, encoding="utf-8")
    warm, pixels = capture(player, level, frames=3)
    ref, exact = capture(player, level, "--no-clustered", "--no-shadow-cache", frames=3)
    assert pixels == exact and ref[-1]["lightClusters"] == ref[-1]["localFaceHits"] == 0
    assert warm[-1]["localFaceHits"] == 7 and warm[-1]["volumeSlices"] == 48
    dry, flat = capture(player, level, "--no-volumetrics", frames=3)
    assert not dry[-1]["volumeSlices"] and dry[-1]["lightingBufferBytes"] < warm[-1]["lightingBufferBytes"]
    assert sum(a > b for a, b in zip(pixels, flat)) > 1000
    plus, lit = capture(player, level, frames=3, renderer="vulkan-forward-plus")
    _, brute = capture(player, level, "--no-clustered", "--no-shadow-cache", frames=3, renderer="vulkan-forward-plus")
    assert plus[-1]["forwardPlus"] == 1 and not warm[-1]["forwardPlus"] and lit == brute
    assert sum(abs(a-b) for a, b in zip(lit, pixels)) < len(lit)
    limit, _ = capture(editor, level, "--local-shadow-faces", "6", "--volume-slices", "16", "--forward-plus",
                       frames=2, editor=True)
    assert limit[-1]["forwardPlus"] == 1
    assert limit[-1]["localShadowLights"] == 1 and limit[-1]["localLights"] == 2 and limit[-1]["volumeSlices"] == 16
    print("Fog, cluster reference, full redraw and editor limits OK")

    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, 257, 257, 32, 40)
    (root / "glass.tga").write_bytes(header + bytes((200, 190, 130, 255))*257*257)
    (root / "glass.mtl").write_text("newmtl Glass\nKd 1 1 1\nd 0.62\nmap_Kd glass.tga\n", encoding="ascii")
    glass = weather.replace('mesh 4 1 "builtin:cube" "builtin:default"', 'mesh 4 1 "builtin:cube" "glass.mtl"')
    level.write_text(glass+point+spot, encoding="utf-8")
    rows, mapped = capture(player, level, "--vt", frames=4, renderer="vulkan-forward-plus")
    _, full = capture(player, level, "--vt", "--no-clustered", frames=4, renderer="vulkan-forward-plus")
    assert rows[-1]["virtualTextures"] and full == mapped and mapped != lit
    print("Forward+ opaque and transparent materials with virtual textures OK")

    post = ("post 1 1 0.12 1 0.5 1 1 0.12 1 1.2 1 1 32 0.9 8 4\n"
            "film 0.75 0.9 -4 4 2.5 1 0.625 0.5 0 0.18 0.8 2 12 0 0.18 0.08\n"
            "akari 3 0.9 1 1 0.35 3.8 0.4 0 0.056 0.65 0.11 0.39 1 0 0.5 0.95 1.73 1.46 2.1 0\n")
    temporal = weather.replace("AKSCENE 17", "AKSCENE 20").replace("environment ", post+"environment ")
    level.write_text(temporal+point+spot, encoding="utf-8")
    history, stable = capture(player, level, renderer="vulkan-forward-plus")
    _, uncached = capture(player, level, "--no-shadow-cache", "--no-clustered", renderer="vulkan-forward-plus")
    assert history[-1]["localFaceHits"] == 7 and stable == uncached
    print("Forward+ and AKARI with TAA reuse world-aligned local faces")

    rows, combined = capture(player, level, "--ddgi", "--probe-budget", "9", renderer="vulkan-forward-plus")
    assert rows[-1]["probeHistory"] == 9 and combined != stable
    level.write_text(glass+point+spot, encoding="utf-8")
    rows, layered = capture(player, level, "--ddgi", "--vt", renderer="vulkan-forward-plus")
    assert rows[-1]["virtualTextures"] and layered != mapped
    print("Probe lighting with AKARI, Film, VT and transparent Forward+ OK")

    # Exercise multiple bitmask blocks, culling, the final partial word and
    # a light beyond bit 1023. Keep the affected area small on software Vulkan.
    lamps = []
    for i in range(1025):
        z = 10+i*.01
        lamps.append(f'entity {i+15} 1 "Z{i}" 0 0 {z:.2f} 0 0 0 1 1 1\n'
                     f'light {i+15} 1 point 0.01 1 1 1 0.35 18 42\n')
    outside = 'entity 10 1 "Far" 120 0 0 0 0 0 1 1 1\nlight 10 1 point 5 1 1 1 2 15 20\n'
    level.write_text(base+outside+"".join(lamps)+point+spot, encoding="utf-8")
    grid, clustered = capture(player, level, "--no-local-shadows", frames=1)
    brute, full = capture(player, level, "--no-local-shadows", "--no-clustered", frames=1)
    row = grid[0]
    assert clustered == full and row["localLights"] == 1027 and brute[0]["localLights"] == 1028
    assert row["localCulled"] == 1 and row["clusterMeasured"] == 1 and row["lightClusters"] == 18432
    assert 0 < row["clusterLinks"] < row["lightClusters"]*row["localLights"]//10
    assert 0 < row["clusterPeak"] < row["localLights"]
    print("1028 lights, depth slices and sparse masks match brute force", row["clusterLinks"], "links")


def probes(root, editor, player):
    level = scene(root, sun=False)
    stage = level.read_text(encoding="utf-8").split("entity 5 ")[0]
    stage = stage.replace("0 1 4 0 15 0 1.5 2 1.5", "0 1.4 3 0 0 0 3 2.8 1.5")
    # Both emitter and blocker are behind the camera and outside the G-buffer.
    stage += 'entity 9 1 "Emitter" 0 2 -4 0 0 0 8 5 0.15\nmesh 9 1 "builtin:cube" "red.mtl"\n'
    wall = 'entity 10 1 "Wall" 0 2 -3 0 0 0 15 9 0.2\nmesh 10 1 "builtin:cube" "black.mtl"\n'
    chrome = stage.replace('mesh 4 1 "builtin:cube" "builtin:default"', 'mesh 4 1 "builtin:cube" "metal.mtl"')
    for name, props in (("red", "Kd 0 0 0\nKe 8 0 0"), ("black", "Kd 0 0 0"),
                        ("metal", "Kd 0.9 0.9 0.9\nPm 1\nPr 0.1")):
        (root / (name+".mtl")).write_text("newmtl "+name+"\n"+props+"\n", encoding="ascii")

    def render(text, *flags, frames=4):
        level.write_text(text, encoding="utf-8")
        return capture(player, level, *flags, frames=frames)

    def check_resident(samples, budget):
        # vk_probes uploads two vec4 bounds and one uint32 tag per update.
        expected = 2 * 16 + 4 * budget
        assert len(samples) > 1
        for frame, row in enumerate(samples[1:], 1):
            assert row["probeUpdates"] == row["probeHistory"] == budget
            assert not row["probeRelight"], ("unexpected relight", frame)
            assert row["probeUploadBytes"] == expected, (frame, row["probeUploadBytes"], expected)

    disabled, direct = render(stage, frames=1)
    assert not disabled[0]["probeBytes"] and not disabled[0]["probeRays"]
    assert direct == render(stage.replace("red.mtl", "black.mtl"), frames=1)[1]
    for mode, flag, text in ((1, "--irradiance-probes", stage), (2, "--reflection-probes", chrome)):
        rows, lit = render(text, flag)
        _, dark = render(text.replace("red.mtl", "black.mtl"), flag)
        assert rows[0]["probeMode"] == mode and rows[0]["probeCount"] == rows[0]["probeUpdates"] == 256
        assert rows[0]["probeRays"] == 65536 and rows[0]["probeRelight"] and rows[0]["probeVoxels"] > 0
        check_resident(rows, 64)
        assert sum(a > b+20 for a, b in zip(lit[2::4], dark[2::4])) > 30000
    _, sealed = render(stage+wall, "--irradiance-probes")
    _, dark = render(stage.replace("red.mtl", "black.mtl")+wall, "--irradiance-probes")
    assert sum(abs(a-b) for a,b in zip(sealed, dark)) < len(dark)//100
    print("Off-screen emissive bounce, wall occlusion and metal reflections OK")

    def delta(*flags):
        a, b = [render(chrome, "--ddgi", "--probe-budget", "256", *flags, frames=n) for n in (5, 6)]
        if not flags:
            check_resident(b[0], 256)
        assert b[0][-1]["probeDenoise"] == int(not flags)
        assert b[0][-1]["probeHistory"] == (0 if flags else 256)
        return sum(abs(x-y) for x, y in zip(a[1], b[1]))

    filtered, noisy = delta(), delta("--no-probe-denoise")
    assert 0 < filtered < noisy
    print("Probe frame delta before and after denoising", noisy, filtered)
    lamp = 'entity 12 1 "Point" 0 3 1 0 0 0 1 1 1\nlight 12 1 point 55 0.5 0.6 1 9 15 20\n'
    unused = ''.join(f'entity {20+i} 1 "Rear{i}" 6 8 -8 0 0 0 1 1 1\n'
                     f'light {20+i} 1 point 3 1 0 0 0.3 18 42\n' for i in range(63))
    _, direct = render(stage+lamp, "--ddgi")
    rows, binned = render(stage+lamp+unused, "--ddgi")
    assert rows[0]["probeLights"] == 64 and rows[0]["localLights"] == 1 and binned == direct
    edit, _ = capture(editor, level, "--ddgi", "--probe-spacing", "4", "--probe-budget", "17", editor=True)
    assert edit[-1]["probeMode"] == 3
    check_resident(edit, 17)
    print("Light bins match full traversal and Editor honors the probe budget")


def ray_queries(root, editor, player):
    level = scene(root)
    rows, sun = capture(player, level, "--rt-shadows", frames=2)
    assert rows[0]["rtMode"] == 1, "The --rt suite needs Vulkan 1.2 with VK_KHR_ray_query"
    assert rows[0]["rtBlas"] == rows[0]["rtBuilds"] == 2 and rows[0]["rtInstances"] == 4
    assert rows[0]["rtTriangles"] > 700 and rows[0]["rtTlas"] == 1 and rows[0]["rtBytes"] > 0
    assert not any(rows[1][k] for k in ("rtTlas", "rtBuilds", "rtRefits", "rtUploadBytes"))
    off, direct = capture(player, level, "--no-shadows", frames=1)
    assert not off[0]["rtBytes"] and sum(a+20 < b for a, b in zip(sun[2::4], direct[2::4])) > 1000
    assert capture(player, level, "--rt-shadows", "--no-shadows", frames=1)[1] == direct
    assert sun != capture(player, level, frames=1)[1]
    level = scene(root, sun=False)
    base = level.read_text(encoding="utf-8")
    point = 'entity 8 1 "Lamp" 2.5 3.5 2 0 0 0 1 1 1\nlight 8 1 point 140 1 0.96 0.88 15 20 35\n'
    spot = 'entity 7 1 "Spot" -3 4 2 44 45 0 1 1 1\nlight 7 1 spot 220 0.5 0.6 1 16 24 40\n'
    for mode, light in (("vulkan-deferred", point), ("vulkan-forward-plus", spot)):
        level.write_text(base+light, encoding="utf-8")
        _, lit = capture(player, level, "--rt-shadows", frames=1, renderer=mode)
        _, free = capture(player, level, "--rt-shadows", "--no-local-shadows", frames=1, renderer=mode)
        assert sum(a+20 < b for a, b in zip(lit[2::4], free[2::4])) > 1000
        assert lit == capture(player, level, "--rt-shadows", "--no-clustered", frames=1, renderer=mode)[1]
    print("Ray shadows, clustered parity and static BLAS/TLAS reuse OK")

    stage = base.split("entity 5 ")[0].replace("0 1 4 0 15 0 1.5 2 1.5", "0 1.4 3 0 0 0 3 2.8 1.5")
    stage = stage.replace('mesh 4 1 "builtin:cube" "builtin:default"', 'mesh 4 1 "builtin:cube" "metal.mtl"')
    stage += 'entity 9 1 "Emitter" 0 2 -4 0 0 0 8 5 0.15\nmesh 9 1 "builtin:cube" "red.mtl"\n'
    wall = 'entity 10 1 "Wall" 0 2 -3 0 0 0 15 9 0.2\nmesh 10 1 "builtin:cube" "black.mtl"\n'
    for name, props in (("red", "Kd 0 0 0\nKe 8 0 0"), ("black", "Kd 0 0 0"),
                        ("metal", "Kd 0.9 0.9 0.9\nPm 1\nPr 0.1"), ("mask", "Kd 0 0 0\nmap_Kd mask.tga")):
        (root / (name+".mtl")).write_text("newmtl "+name+"\n"+props+"\n", encoding="ascii")

    def render(text, *flags):
        level.write_text(text, encoding="utf-8")
        return capture(player, level, "--rt-reflections", *flags, frames=1)[1]

    dark = stage.replace("red.mtl", "black.mtl")
    reflected, black = render(stage), render(dark)
    assert sum(a > b+20 for a, b in zip(reflected[2::4], black[2::4])) > 50000
    assert render(stage, "--rt-distance", "1") == render(dark, "--rt-distance", "1")
    sealed = render(stage+wall)
    assert sealed == render(dark+wall)
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, 32, 32, 32, 40)
    for alpha, ref in ((0, reflected), (255, sealed)):
        (root / "mask.tga").write_bytes(header + bytes((0, 0, 0, alpha))*1024)
        assert render(stage+wall.replace("black.mtl", "mask.mtl")) == ref
    print("Behind-camera mirror, cutout acceptance, blocker and range OK")

    post = ("post 1 1 0.12 1 0.5 1 1 0.12 1 1.2 1 1 32 0.9 8 4\n"
            "film 0.75 0.9 -4 4 2.5 1 0.625 0.5 0 0.18 0.8 2 12 0 0.18 0.08\n"
            "akari 3 0.9 1 1 0.35 3.8 0.4 0 0.056 0.65 0.11 0.39 1 0 0.5 0.95 1.73 1.46 2.1 0\n")
    film = stage.replace("AKSCENE 6", "AKSCENE 20").replace("entity 1 1", post+"entity 1 1")
    assert render(film) != render(film.replace("red.mtl", "black.mtl"))
    level.write_text(film+point+spot, encoding="utf-8")
    rows, lit = capture(player, level, "--rt", "--ddgi", "--vt", frames=3, renderer="vulkan-forward-plus")
    assert rows[-1]["rtMode"] == 3 and rows[-1]["probeHistory"] > 0 and not rows[-1]["rtBuilds"]
    check, _ = capture(editor, level, "--rt-shadows", "--rt-reflections", "--rt-distance", "128", frames=2, editor=True)
    assert check[-1]["rtMode"] == 3 and check[-1]["rtInstances"] == 3
    level.write_text(stage.split("entity 3 ")[0], encoding="utf-8")
    empty, _ = capture(player, level, "--rt", frames=2)
    assert empty[0]["rtBlas"] == empty[0]["rtInstances"] == empty[1]["rtTlas"] == 0
    print("Film, AKARI, probes, Editor and empty TLAS OK")

    # Adjacent pixels alternate between hits and misses in the same shader wave.
    lines = ["AKSCENE 6", 'name "Instances"', 'entity 1 1 "Eye" 0 0 0 0 0 0 1 1 1', "camera 1 1 60 0.05 500 1"]
    for i in range(8193):
        x, y, z = (i%64-32)*.11, (i//64%32-16)*.11, 7+i//2048
        lines += [f'entity {i+2} 1 "M{i}" {x} {y} {z} 0 0 0 0.085 0.085 0.085',
                  f'mesh {i+2} 1 "builtin:cube" "builtin:default"']
    lines += ['entity 8200 1 "Sun" 0 10 0 53 45 0 1 1 1', "light 8200 1 directional 5 1 0.96 0.88 10 20 35"]
    level.write_text("\n".join(lines)+"\n", encoding="utf-8")
    rows, parallel = capture(player, level, "--rt", "--workers", "4", frames=2)
    assert rows[0]["rtBlas"] == rows[0]["rtBuilds"] == 1 and rows[0]["rtInstances"] == 8193
    assert rows[0]["rtTriangles"] == 12 and rows[1]["rtUploadBytes"] == rows[1]["rtTlas"] == 0
    assert parallel == capture(player, level, "--rt", "--workers", "0", "--no-mdi", frames=1)[1]
    print("8193 ray instances, one BLAS, serial and parallel pixels match")


def ray_gi(root, editor, player):
    level = scene(root, sun=False)
    stage = level.read_text(encoding="utf-8").split("entity 5 ")[0]
    stage = stage.replace("0 1 4 0 15 0 1.5 2 1.5", "0 1.4 3 0 0 0 3 2.8 1.5")
    stage += 'entity 9 1 "Emitter" 0 2 -4 0 0 0 8 5 0.15\nmesh 9 1 "builtin:cube" "red.mtl"\n'
    wall = 'entity 10 1 "Wall" 0 2 -3 0 0 0 15 9 0.2\nmesh 10 1 "builtin:cube" "black.mtl"\n'
    dark = stage.replace("red.mtl", "black.mtl")
    for name, props in (("red", "Ke 8 0 0"), ("black", ""), ("mask", "map_Kd mask.tga")):
        (root / (name+".mtl")).write_text(f"newmtl {name}\nKd 0 0 0\n{props}\n", encoding="ascii")

    def render(text, *flags, frames=3):
        level.write_text(text, encoding="utf-8")
        rows, pixels = capture(player, level, "--rtgi", *flags, frames=frames)
        assert [r["rtGiReset"] for r in rows] == [1]+[0]*(frames-1)
        for i, row in enumerate(rows):
            assert row["rtMode"] == 4, "The --rtgi suite needs VK_KHR_ray_query"
            assert 224 <= row["rtGiBytes"] == 16+208*row["rtGiWidth"]*row["rtGiHeight"] <= 128*1024**2
            assert row["rtGiHistory"] == min(row["rtGiLimit"]-1, i)
            assert row["rtGiRays"] == (1 if "--rtgi-rays" in flags else 2)
            assert row["restir"] == int("--no-restir" not in flags)
            assert row["svgfPasses"] == (0 if "--no-svgf" in flags else 3)
        return pixels

    level.write_text(stage, encoding="utf-8")
    off, plain = capture(player, level, frames=1)
    assert not off[0]["rtGiBytes"] and not off[0]["rtGiHistory"]
    level.write_text(dark, encoding="utf-8")
    assert plain == capture(player, level, frames=1)[1]
    lit, black = render(stage), render(dark)
    changed = sum(a > b+20 for a, b in zip(lit[2::4], black[2::4]))
    assert changed > 50000
    sealed = render(stage+wall)
    assert sealed == render(dark+wall)
    assert render(stage, "--rt-distance", "1", frames=1) == render(dark, "--rt-distance", "1", frames=1)
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, 32, 32, 32, 40)
    for alpha, ref in ((0, lit), (255, sealed)):
        (root / "mask.tga").write_bytes(header + bytes((0, 0, 0, alpha))*1024)
        assert render(stage+wall.replace("black.mtl", "mask.mtl")) == ref
    print("Diffuse off-screen emitter, occlusion, cutouts, range OK", changed, "pixels")

    def delta(*flags):
        a, b = [render(stage, "--rtgi-rays", "1", *flags, frames=i) for i in (4, 5)]
        return sum(abs(x-y) for x, y in zip(a, b)), sum(b[2::4])

    raw, _ = delta("--no-restir", "--no-svgf", "--rtgi-history", "1")
    temporal, _ = delta("--no-restir", "--no-svgf")
    reservoir, _ = delta("--no-svgf")
    wavelet, _ = delta("--no-restir")
    filtered, red = delta()
    assert 0 < temporal < raw*.6 and 0 < reservoir < temporal
    assert 0 < wavelet < temporal*.5 and 0 < filtered < min(wavelet, reservoir*.5)
    assert abs(red-sum(lit[2::4])) < .1*sum(lit[2::4])
    print("Frame 4/5 RGB delta, raw, temporal, ReSTIR, SVGF, combined", raw, temporal, reservoir, wavelet, filtered)

    post = ("post 1 1 0.12 1 0.5 1 1 0.12 1 1.2 1 1 32 0.9 8 4\n"
            "film 0.75 0.9 -4 4 2.5 1 0.625 0.5 0 0.18 0.8 2 12 0 0.18 0.08\n"
            "akari 3 0.9 1 1 0.35 3.8 0.4 0 0.056 0.65 0.11 0.39 1 0 0.5 0.95 1.73 1.46 2.1 0\n")
    film = stage.replace("AKSCENE 6", "AKSCENE 20").replace("entity 1 1", post+"entity 1 1")
    film += 'entity 8 1 "Lamp" 2.5 3.5 2 0 0 0 1 1 1\nlight 8 1 point 140 1 0.96 0.88 15 20 35\n'
    level.write_text(film, encoding="utf-8")
    for host in (editor, player):
        rows, _ = capture(host, level, "--rtgi", "--rt", "--ddgi", "--vt", "--rtgi-rays", "3",
                          "--rtgi-history", "2", frames=3, editor=host == editor, renderer="vulkan-forward-plus")
        assert [r["rtGiHistory"] for r in rows] == [0, 1, 1]
        assert rows[-1]["rtMode"] == 7 and rows[-1]["rtGiRays"] == 3 and rows[-1]["probeHistory"] > 0
    level.write_text(stage.split("entity 3 ")[0], encoding="utf-8")
    rows, _ = capture(player, level, "--rtgi", "--rt-shadows", "--no-shadows", frames=2, renderer="vulkan-deferred")
    assert rows[-1]["rtMode"] == 4 and rows[-1]["rtInstances"] == 0 and rows[-1]["rtGiHistory"] == 1
    print("RTGI with Film, AKARI, probes, Editor, Forward+ and empty TLAS OK")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("editor", type=Path)
    parser.add_argument("player", type=Path)
    parser.add_argument("--vulkan", action="store_true")
    parser.add_argument("--rt", action="store_true")
    parser.add_argument("--rtgi", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        level = scene(root)
        for host in (args.editor, args.player):
            for bad in (("--shadow-pages",), ("--shadow-pages", "63"), ("--shadow-pages", "257"),
                        ("--shadow-pages", "96.5"), ("--shadow-pages", "64", "--shadow-pages", "80"),
                        ("--no-shadows", "--no-shadows"), ("--no-contact-shadows", "--no-contact-shadows"),
                        ("--local-shadow-faces", "5"), ("--local-shadow-faces", "65"), ("--volume-slices", "15"),
                        ("--volume-slices", "65"), ("--volume-slices", "16", "--volume-slices", "32"),
                        ("--no-clustered", "--no-clustered"), ("--no-local-shadows", "--no-local-shadows"),
                        ("--probe-budget", "0"), ("--probe-budget", "257"), ("--probe-spacing", "3"),
                        ("--probe-budget", "1.5"), ("--probe-spacing",), ("--ddgi", "--reflection-probes"),
                        ("--probe-budget", "30", "--probe-budget", "90"), ("--irradiance-probes", "--ddgi"),
                        ("--no-probe-denoise", "--no-probe-denoise"), ("--ddgi", "--ddgi"),
                        ("--rt-distance", "0"), ("--rt-distance", "8193"), ("--rt-distance", "7.5"),
                        ("--rt", "--rt-shadows"), ("--rt-reflections", "--rt"), ("--rt-shadows", "--rt-shadows"),
                        ("--rt-distance", "1", "--rt-distance", "2"), ("--rt-distance",),
                        ("--rtgi", "--rtgi"), ("--no-svgf", "--no-svgf"), ("--no-restir", "--no-restir"),
                        ("--rtgi-rays",), ("--rtgi-rays", "0"), ("--rtgi-rays", "9"), ("--rtgi-rays", "1.5"),
                        ("--rtgi-history",), ("--rtgi-history", "0"), ("--rtgi-history", "65"), ("--rtgi-history", "-1"),
                        ("--rtgi-history", "24", "--rtgi-history", "2"), ("--rtgi-rays", "2", "--rtgi-rays", "3"),
                        ("--no-volumetrics", "--no-volumetrics"), ("--forward-plus", "--forward-plus")):
                run(host, level, *bad, reject=True)
            run(host, level, "--shadow-pages", "256", "--no-pcss", "--no-contact-shadows", "--no-shadow-cache")
        print("Shadow arguments OK")
        if args.vulkan:
            gpu(root, level, args.editor, args.player)
            vt_shadows(root, args.player)
            local_lights(root, args.editor, args.player)
            volumetric(root, args.player)
            probes(root, args.editor, args.player)
        if args.rt:
            ray_queries(root, args.editor, args.player)
        if args.rtgi:
            ray_gi(root, args.editor, args.player)


if __name__ == "__main__":
    main()
