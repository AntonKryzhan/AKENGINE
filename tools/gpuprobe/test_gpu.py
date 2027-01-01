"""S91-S94 visibility, LOD and indirect draw regression tests."""
import argparse
import base64
import json
from pathlib import Path
import struct
import subprocess
import tempfile
import zlib

CUBE, SPHERE = "builtin:cube", "builtin:sphere"
WALL = (CUBE, 0, 0, 5, 6, 3, 0.2)


def scene(root, name, objects):
    lines = ["AKSCENE 6", 'name "Visibility"', 'entity 1 1 "Eye" 0 0 0 0 0 0 1 1 1', "camera 1 1 60 0.05 500 1"]
    for i, (mesh, x, y, z, sx, sy, sz) in enumerate(objects, 2):
        lines += [f'entity {i} 1 "M{i}" {x} {y} {z} 0 0 0 {sx} {sy} {sz}',
                  f'mesh {i} 1 "{mesh}" "builtin:default"']
    path = root / (name + ".akscene")
    path.write_text("\n".join(lines)+"\n", encoding="utf-8")
    return path


def run(binary, path, *args, reject=False):
    cmd = [binary, path, "--headless", "--assets", path.parent, *args]
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
    log = p.stdout.decode("utf-8", "replace")
    if p.returncode not in ((1, 2) if reject else (0,)) or any(
        flag in log for flag in ("DLM native error", "Validation Error", "VUID-", "SYNC-HAZARD")
    ):
        raise AssertionError((cmd, p.returncode, log))
    return log


def capture(binary, path, *args, editor=False, frames=1, mode="vulkan-deferred"):
    trace, bmp = path.with_suffix(".json"), path.with_suffix(".bmp")
    trace.unlink(missing_ok=True)
    bmp.unlink(missing_ok=True)
    options = ["--edit", f"profile.vulkan {frames}"] if editor else [
        "--renderer", mode, "--profile-frames", str(frames), "--stream-stats"]
    log = run(binary, path, "--profile", trace, "--render", bmp, *options, *args)
    if not editor:
        assert "GPU lod0=" in log, log
    profile = json.loads(trace.read_bytes())["akProfile"]
    samples = [r for r in profile["samples"] if r["gpuInstances"]]
    assert len(samples) == frames and all(r["indirectCommands"] >= r["indirectCalls"] > 0 for r in samples)
    row = samples[-1]
    assert sum(row[k] for k in ("lod0", "lod1", "lod2", "frustumRejected", "occluded")) == row["gpuInstances"]
    assert row["meshletsRejected"] <= row["meshletsTested"] and row["nonemptyDraws"] <= row["indirectCommands"]
    if not editor and row["terrainPatches"]:
        gpu = next(line for line in log.splitlines() if line.startswith("GPU "))
        stats = dict(field.split("=", 1) for field in gpu.split()[1:] if "=" in field)
        for key in ("terrainCulled", "terrainTriangles", *(f"terrainLod{i}" for i in range(6))):
            assert int(stats[key]) == row[key], (key, stats[key], row[key])
    image = bmp.read_bytes()
    assert image[:2] == b"BM" and len(image) > 1024
    return row, image


def visibility(root, player, editor):
    objects = [(CUBE, (i % 24-12)*.28, (i//24-6)*.28, 12, .18, .18, .18) for i in range(288)]
    path = scene(root, "blocked", [WALL, *objects, (CUBE, 7, 0, 9, .5, .5, .5), (CUBE, 22, 0, 3, .25, .25, .25)])
    row, image = capture(player, path, frames=3)
    ref, raw = capture(player, path, "--no-hiz")
    assert raw == image and row["hiZOccluders"] == 1 and row["frustumRejected"] == 1
    assert row["occluded"] == 288 and row["visibleTriangles"] == 24
    assert not ref["hiZOccluders"] and not ref["occluded"] and ref["visibleTriangles"] == 3480
    edit, _ = capture(editor, path, editor=True, frames=2)
    assert edit["occluded"] == 288 and edit["hiZOccluders"] == 1
    edit, _ = capture(editor, path, "--no-hiz", editor=True)
    assert edit["occluded"] == edit["hiZOccluders"] == 0
    # A thin opening straddles the center tile. Large depth bounds must not seal it.
    gap = [(CUBE, x, 0, 5, 2.98, 3, .2) for x in (-1.51, 1.51)]
    path = scene(root, "slit", [*gap, (CUBE, 0, 0, 10, .3, .3, .3), (CUBE, 2, 0, 10, .3, .3, .3)])
    row, image = capture(player, path, mode="vulkan-hybrid")
    ref, raw = capture(player, path, "--no-hiz", mode="vulkan-hybrid")
    assert image == raw and row["occluded"] == 1 and row["lod0"] == 3 and ref["lod0"] == 4
    path = scene(root, "alpha", [WALL, (CUBE, 0, 0, 10, .5, .5, .5), (CUBE, 3, 0, 10, .4, .4, .4)])
    path.write_text(path.read_text(encoding="utf-8").replace("builtin:default", "fence.mtl", 1), encoding="utf-8")
    (root / "fence.mtl").write_text("newmtl Cutout\nKd 1 1 1\nmap_Kd holes.tga\n", encoding="ascii")
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, 32, 32, 32, 40)
    stripe = b"".join(bytes([255, 255, 255, 0 if 12 <= x < 20 else 255]) for x in range(32))
    (root / "holes.tga").write_bytes(header + stripe*32)
    row, image = capture(player, path)
    ref, raw = capture(player, path, "--no-hiz")
    assert image == raw and row["hiZOccluders"] == 1 and row["occluded"] == 1 and ref["lod0"] == 3
    print("Hi-Z, slit, alpha cutout, editor and player OK, 3480 -> 24 GBuffer triangles")


def hiz_boundary(root, player):
    # A column of small cubes straddles the occluder's right edge. Coarse
    # tests alone reject 62. Refinement must leave the exposed strip intact.
    objects = [(CUBE, 0, 0, 5, 6.09, 3, .2)]
    objects.extend((CUBE, 7.22+j*.033, (i-15)*.14, 12, .036, .056, .036)
                   for i in range(31) for j in range(10))
    for reverse in (0, 1):
        path = scene(root, f"boundary{reverse}", objects)
        path.write_text(path.read_text(encoding="utf-8").replace(
            "0.05 500 1", f"0.05 500 {reverse}"), encoding="utf-8")
        row, image = capture(player, path)
        ref, raw = capture(player, path, "--no-hiz")
        assert image == raw and 62 < row["occluded"] < len(objects)-1
        assert row["visibleTriangles"] == ref["visibleTriangles"] - 12*row["occluded"]
        print("Hi-Z boundary OK, reverse", reverse, "occluded", row["occluded"])


def detail(root, player, editor):
    path = scene(root, "detail", [(SPHERE, x, y, z, 1, 1, 1) for x, y, z in
                                 ((0, 1.1, 5), (2, 0, 20), (-2, -1, 50), (-8, 3, 200))])
    row, image = capture(player, path)
    assert (row["lod0"], row["lod1"], row["lod2"]) == (1, 1, 2)
    assert row["meshletCommands"] == row["meshletsTested"] > 1
    split, raw = capture(player, path, "--no-mdi")
    assert split["indirectCalls"] == row["indirectCommands"] == split["indirectCommands"] and image == raw
    whole, raw = capture(player, path, "--no-meshlets")
    assert whole["indirectCommands"] == 3 and not whole["meshletsTested"] and raw == image
    full, _ = capture(player, path, "--lod-error-px", "0")
    cheap, _ = capture(player, path, "--lod-error-px", "8")
    assert full["lod0"] == 4 and cheap["visibleTriangles"] < row["visibleTriangles"] < full["visibleTriangles"]
    edit, _ = capture(editor, path, "--lod-error-px", "0", "--no-meshlets", "--no-mdi", editor=True)
    assert edit["lod0"] == 4 and not edit["meshletCommands"] and edit["indirectCalls"] == 3
    print("Projected LOD 1/1/2 and fallback OK, commands", row["indirectCommands"], "calls", row["indirectCalls"])


def terrain_lods(root, player):
    path = root / "terrain.akscene"
    grid = [["0"]*129 for _ in range(129)]

    def draw(levels, triangles, *args, eye="0 128 0", frames=1):
        lines = ["AKSCENE 16", 'name "Terrain LOD"',
                 f'entity 1 1 "Eye" {eye} 90 0 0 1 1 1', "camera 1 1 60 0.05 500 1",
                 'entity 2 1 "Surface" 0 0 0 0 0 0 1 1 1', 'mesh 2 1 "builtin:plane" "builtin:default"',
                 'entity 3 1 "Sun" 2 4 -2 40 30 0 1 1 1', "light 3 1 directional 2.5 1 0.96 0.86 10 20 35",
                 "bounds 2 1 -64 0 -64 64 24 64", "terrain 2 1 128 128 17"]
        lines.extend(" ".join(row) for row in grid)
        path.write_text("\n".join(lines)+"\n", encoding="ascii")
        row, image = capture(player, path, "--no-shadows", *args, frames=frames)
        assert tuple(row[f"terrainLod{i}"] for i in range(6)) == levels, row
        assert row["nonemptyDraws"] == sum(levels) == row["terrainPatches"] - row["terrainCulled"]
        assert row["terrainPatches"] == 4 and row["visibleTriangles"] == row["terrainTriangles"] == triangles
        return image

    def coverage(image):
        pixels = memoryview(image)[54:].cast("I")
        sky = pixels[0]
        return bytes(p != sky for p in pixels)

    flat = draw((0, 0, 0, 0, 0, 4), 1056)
    full = draw((4, 0, 0, 0, 0, 0), 32768, "--lod-error-px", "0")
    mask = coverage(full)
    height = abs(struct.unpack_from("<i", full, 22)[0])
    assert .7*height**2 < sum(mask) < .8*height**2 and coverage(flat) == mask

    # A single sharp peak forces L0 next to L5. No holes along either shared edge.
    grid[15][13] = "24"
    peak = draw((1, 0, 0, 0, 0, 3), 8984, frames=2)
    assert peak != flat and coverage(peak) == mask
    assert peak == draw((1, 0, 0, 0, 0, 3), 8984, "--no-mdi", "--no-hiz")
    draw((1, 0, 0, 0, 0, 0), 8192, eye="-46 32 -39")

    # Each tent is exactly representable up to its own grid stride.
    grid[15][13] = "0"
    for i, radius in enumerate((2, 4, 8, 16)):
        cx, cz = 32 + 64*(i%2), 32 + 64*(i//2)
        for dz in range(1-radius, radius):
            for dx in range(1-radius, radius):
                grid[cz+dz][cx+dx] = str(max(0, radius-max(abs(dx), abs(dz), abs(dx+dz))))
    mixed = draw((0, 1, 1, 1, 1, 0), 3952)
    assert mixed != flat and coverage(mixed) == mask
    print("Terrain L0-L5, seams, frustum and fallback OK, 32768 -> 1056 flat triangles")


def clusters(root, player):
    triangles = []
    for i in range(1024):
        x, y, k = (i % 32-16)/4, (i//32-16)/4, 3*i+1
        triangles += [f"v {x} {y} 0", f"v {x} {y+.2} 0", f"v {x+.2} {y} 0", f"f {k} {k+1} {k+2}"]
    (root / "grid.obj").write_text("\n".join(triangles)+"\n", encoding="ascii")
    for name, items in (("partial", [WALL, ("grid.obj", 1, 0, 9, 1, 1, 1)]),
                        ("boundary", [("grid.obj", -7, 0, 10, 3, 1, 1)])):
        path = scene(root, name, items)
        row, image = capture(player, path)
        ref, raw = capture(player, path, "--no-hiz", "--no-meshlets", "--no-mdi")
        assert image == raw and row["visibleTriangles"] < ref["visibleTriangles"]
        assert row["meshletsTested"] == 49 and 0 < row["meshletsRejected"] < 49 and not row["occluded"]
        if name == "partial":
            unclipped, raw = capture(player, path, "--no-hiz")
            assert raw == image and unclipped["meshletsRejected"] == 0
        print(name, row["meshletsRejected"], "of 49 meshlets rejected, identical pixels")

    # Cross the 64-command scan boundary with empty and partially filled
    # meshlets. The reference bypasses compaction and uses one draw per slot.
    triangles = []
    for i in range(2048):
        x, y, k = (i % 64-32)/4, (i//64-16)/4, 3*i+1
        triangles += [f"v {x} {y} 0", f"v {x} {y+.2} 0", f"v {x+.2} {y} 0", f"f {k} {k+1} {k+2}"]
    (root / "tiles.obj").write_text("\n".join(triangles)+"\n", encoding="ascii")
    path = scene(root, "tiles", [("tiles.obj", x, 0, 10, 2, 1, 1) for x in (-22, -18, -13)])
    row, image = capture(player, path, frames=2)
    ref, raw = capture(player, path, "--no-mdi")
    assert image == raw and 0 < row["nonemptyDraws"] < row["indirectCommands"] and row["indirectCommands"] > 64
    assert ref["indirectCalls"] == ref["indirectCommands"] and ref["countedCalls"] == ref["countedSlots"] == 0
    for field in ("meshletsTested", "meshletsRejected", "nonemptyDraws", "visibleTriangles"):
        assert row[field] == ref[field], field
    if row["countedCalls"]:
        assert row["waveVisibility"] == 1 and row["countedCalls"] == row["indirectCalls"] == 1
        assert row["countedSlots"] == row["indirectCommands"]
    print("Ordered sparse commands", row["nonemptyDraws"], "of", row["indirectCommands"], "identical pixels")


def sparse_scene(root):
    # Cross 32-, 64- and 2048-instance boundaries with holes in every visibility mask.
    objects = []
    for i in range(2117):
        z = (5, 20, 70, 5)[i % 4]
        x = 20 if i % 4 == 3 else (i//4 % 23-11)*z*.06
        y = (i//92-11)*z*.038
        objects.append((SPHERE, x, y, z, 1, 1, 1))
    return scene(root, "sparse", objects)


def instances(root, player):
    path = scene(root, "instances", [(CUBE, (i % 64-32)*.11, (i//64 % 32-16)*.11, 7+i//2048, .085, .085, .085)
                                     for i in range(8193)])
    row, image = capture(player, path, "--workers", "4")
    ref, raw = capture(player, path, "--workers", "0", "--no-mdi")
    assert raw == image and row["lod0"] == ref["lod0"] == 8193 and row["visibleTriangles"] == 8193*12
    assert row["indirectCalls"] == row["indirectCommands"] == row["nonemptyDraws"] == 5
    print("8193 instances, 5 draws, serial and parallel identical")
    path = sparse_scene(root)
    row, image = capture(player, path)
    ref, raw = capture(player, path, "--no-mdi", "--no-meshlets", "--workers", "0")
    assert raw == image and row["frustumRejected"] == 529 and row["meshletsTested"] > 2048
    for field in ("lod0", "lod1", "lod2"):
        assert row[field] == ref[field] > 0
    print("Sparse 2117-instance LOD lists match whole-mesh fallback")


def pine_impostors(root, player):
    pines = [("builtin:pine", x, -2, 39, 1, 1, 1) for x in range(-24, 25, 6)]
    path = scene(root, "pines", pines)
    lines = path.read_text().splitlines()
    for i in range(len(pines)):
        lines[4+i*2] = lines[4+i*2].replace("39 0 0 0", f"39 0 {31*i} 0")
    path.write_text("\n".join(lines)+"\n")
    full, near = capture(player, path, "--lod-error-px", "0")
    far, atlas = capture(player, path, "--lod-error-px", "8")
    _, single = capture(player, path, "--lod-error-px", "8", "--no-mdi")
    assert full["lod0"] == far["lod2"] == len(pines)
    assert full["visibleTriangles"] == 700*len(pines) and far["visibleTriangles"] == 2*len(pines)
    assert far["batches"] == far["nonemptyDraws"] == 1 and single == atlas
    def area(bmp):
        blank = bmp[54:57]
        return sum(bmp[p:p+3] != blank for p in range(54+1280*270*4, 54+1280*440*4, 4))
    assert 4000 < area(near) and .7 < area(atlas)/area(near) < 1.3
    path = scene(root, "stretched", [("builtin:pine", 0, -2, 39, 1, 1, .7)])
    fallback, _ = capture(player, path, "--lod-error-px", "8")
    assert fallback["lod2"] == 0 and fallback["visibleTriangles"] > 2
    print("Nine pines, 6300 -> 18 GBuffer triangles, one draw, coverage and mesh fallback OK")


def shared_maps(root, player, editor):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag+data))

    def inline(kind, data):
        return "data:" + kind + ";base64," + base64.b64encode(data).decode("ascii")

    png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 2, 2, 8, 6, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress((b"\0" + bytes((40, 150, 240, 128))*2)*2)) + chunk(b"IEND", b""))
    points = struct.pack("<9f", -1, -1, 0, 0, 1, 0, 1, -1, 0)
    doc = {
        "asset": {"version": "2.0"},
        "buffers": [{"uri": inline("application/octet-stream", points), "byteLength": len(points)}],
        "bufferViews": [{"buffer": 0, "byteLength": len(points)}],
        "accessors": [{"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3",
                       "min": [-1, -1, 0], "max": [1, 1, 0]}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "material": 0}]}],
        "nodes": [{"mesh": 0}], "scenes": [{"nodes": [0]}], "scene": 0,
        "images": [{"uri": "leaf%20a.png"}, {"uri": inline("image/png", png)}],
        "textures": [{"source": 0}, {"source": 1}],
        "materials": [{"pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 0}},
                       "normalTexture": {"index": 0}, "occlusionTexture": {"index": 0}, "emissiveTexture": {"index": 1}}],
    }
    for mode, cutoff, alpha in (("MASK", .25, 1), ("MASK", .75, 1), ("MASK", .75, .5), ("BLEND", .5, 1)):
        doc["materials"].append({"alphaMode": mode, "alphaCutoff": cutoff,
                                 "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "baseColorFactor": [1, 1, 1, alpha]}})
    first, second = root / "a.gltf", root / "b.glb"
    first.write_bytes(json.dumps(doc).encode("ascii"))
    (root / "leaf a.png").write_bytes(png)
    (root / "leaf b.png").write_bytes(png)
    doc["samplers"] = [{"wrapS": 33071, "wrapT": 33071}]
    doc["textures"][0]["sampler"] = 0
    path = scene(root, "shared", [(first.name, -1, 0, 5, 1, 1, 1), (second.name, 1, 0, 5, 1, 1, 1)])
    reference = {}
    for name in ("b", "a"):
        doc["images"][0]["uri"] = f"./leaf%20{name}.png"
        data = json.dumps(doc).encode("ascii")
        data += b" "*(-len(data) % 4)
        second.write_bytes(struct.pack("<5I", 0x46546C67, 2, 20+len(data), len(data), 0x4E4F534A) + data)
        # Opaque, raw, normal, blend and three distinct cutout variants.
        # Embedded images remain owned by their respective models.
        maps = 14 if name == "b" else 7
        for binary in (player, editor):
            output = root / f"{binary.stem}-{name}.bmp"
            args = ["--renderer", "software", "--stream-stats"] if binary == player else []
            log = run(binary, path, *args, "--render", output)
            if binary == player:
                total = first.stat().st_size + second.stat().st_size + maps*len(png)
                for metric in (f"readBytes={total}", f"loaded={maps+2}", f"shared={14-maps}", "failed=0"):
                    assert metric in log.split(), log
            image = output.read_bytes()
            assert image[:2] == b"BM" and image == reference.setdefault(binary, image)
            if binary == player:
                # Both triangles must be visible, not two identical empty frames.
                width, height = struct.unpack_from("<II", image, 18)
                for x in (2*width//5, 3*width//5):
                    offset = 54 + 4*(width*(height//2)+x)
                    assert image[offset:offset+3] != image[54:57]
    (root / "leaf a.png").unlink()
    run(player, path, "--stream-stats", "--render", root / "missing.bmp", reject=True)
    print("Shared glTF/GLB maps, embedded image, sampler and alpha variants OK")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("editor", type=Path)
    parser.add_argument("player", type=Path)
    parser.add_argument("--vulkan", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        path = scene(root, "controls", [WALL])
        for binary in (args.player, args.editor):
            for bad in ((), ("",), ("-1",), ("9",), ("NaN",), ("0.1x",), ("2", "--lod-error-px", "1")):
                run(binary, path, "--lod-error-px", *bad, reject=True)
            run(binary, path, "--lod-error-px", "0.75", "--no-hiz", "--no-mdi", "--no-meshlets")
        print("GPU argument checks OK")
        shared_maps(root, args.player, args.editor)
        if args.vulkan:
            visibility(root, args.player, args.editor)
            hiz_boundary(root, args.player)
            detail(root, args.player, args.editor)
            terrain_lods(root, args.player)
            pine_impostors(root, args.player)
            clusters(root, args.player)
            instances(root, args.player)


if __name__ == "__main__":
    main()
