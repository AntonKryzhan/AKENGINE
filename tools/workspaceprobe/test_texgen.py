"""Bake, relink and reopen real TEXGEN data using the production Vulkan host."""
from pathlib import Path
import shlex
import struct
import subprocess
import sys
import tempfile


def run(*cmd, reject=False):
    p = subprocess.run([*cmd, "--headless"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=180)
    log = p.stdout.decode("utf-8", "replace")
    if p.returncode not in ((1, 2) if reject else (0,)) or any(
        flag in log for flag in ("DLM native error", "Validation Error", "VUID-", "SYNC-HAZARD")
    ):
        raise AssertionError((cmd, p.returncode, log))


def check(root, editor, player):
    assets = root / "Assets"
    assets.mkdir()
    doc = root / "материал 1.aktex"
    scene = root / "applied.akscene"
    package = root / "maps.akpak"
    base = root / "base.tga"
    other = root / "copy.tga"
    mra = root / "packed.tga"

    def edit(*commands, reject=False, save=False):
        args = [editor, "--new-3d", "--assets", assets, "--edit", "scene.new_mesh"]
        for command in commands:
            args.extend(("--edit", "texgen." + command))
        if save:
            args.extend(("--save", scene, "--export", package))
        run(*args, reject=reject)

    edit("recipe 22", "size 128", f"save {doc}", f"export {base}", "channel 7", f"export {mra}", "apply", save=True)
    data = base.read_bytes()
    assert len(data) == 18 + 4 * 128**2 and struct.unpack_from("<HHB", data, 12) == (128, 128, 32)
    assert len(set(data[18::4])) > 8
    paths = next(shlex.split(s)[5:] for s in scene.read_text().splitlines() if s.startswith("maps "))
    assert len(paths) == 5 and paths[2] == paths[3] and (assets / paths[0]).read_bytes() == data
    packed = mra.read_bytes()[18:]
    orm = (assets / paths[2]).read_bytes()[18:]
    assert packed[0::4] == orm[2::4] and packed[1::4] == orm[1::4] and packed[2::4] == orm[0::4]
    run(player, scene, "--assets", assets, "--ticks", "1")
    run(player, package, "--ticks", "1")
    edit(f"open {doc}", "size 128", f"export {other}")
    assert other.read_bytes() == data
    edit(f"open {doc}", f"merge {doc}", f"save {doc}")
    assert int(doc.read_text().split()[3]) == 53
    # Embed the source texture. No source path should be needed to re-bake it.
    one = "AKTEX 1 4 1 1 0 0 0 0 0 0 0 0 0 0.5 1\n11 3 0 0 0 " + "0 " * 68 + "0\n"
    doc.write_text(one)
    edit(f"open {doc}", f"source {base}", "size 128", f"export {other}", f"save {doc}")
    assert doc.read_bytes().endswith(b"AKTI")
    base.unlink()
    edit(f"open {doc}", "size 128", f"export {base}")
    assert base.read_bytes() == other.read_bytes()
    for bad in (one.replace("11 3 0", "11 3 1"), one.replace("11 3 0", "11 3 2049"),
                one.replace("11 3", "92 3"), one + "junk", "AKTEX 1 1 257"):
        doc.write_text(bad)
        edit(f"open {doc}", reject=True)
    for command in ("recipe 530", "channel 9", "size 0", "size 127", "size 4096"):
        edit("recipe 0", command, reject=True)


def check_import(root, editor):
    from PIL import Image
    script = Path(__file__).resolve().parents[2] / "scripts" / "import_texgen.py"
    graph = root / "outer.asset"
    child = root / "inner.asset"
    source = root / "input.png"
    doc = root / "external.aktex"
    tga = root / "external.tga"
    for path, key in [(graph, "a"), (child, "b"), (source, "c")]:
        path.with_suffix(path.suffix + ".meta").write_text("guid: " + key * 32 + "\n")

    def node(tag, kind, fields):
        return f"""  - guid: {tag}
    type: {kind}
    colorA: {{r: 1, g: 1, b: 1, a: 1}}
    colorB: {{r: 0, g: 0, b: 0, a: 1}}
    colorC: {{r: 0, g: 0, b: 0, a: 1}}
    offset: {{x: 0, y: 0}}
    scale: {{x: 1, y: 1}}
    size: {{x: 1, y: 1}}
    vectorValue: {{x: 0, y: 0, z: 0, w: 0}}
    {fields}
"""

    header = "  seed: 11\n  nodes:\n"
    child.write_text(header + node("src", 74, "interfacePortGuid: enter") + node("dst", 75, "interfacePortGuid: exit") +
                     "  connections:\n  - sourceNodeGuid: src\n    sourcePort: Out\n    targetNodeGuid: dst\n    targetPort: In\n")
    data = (header + node("sub", 52, "subgraphRecipe: {guid: " + "b" * 32 + "}") +
            node("tex", 11, "textureInput: {guid: " + "c" * 32 + "}") +
            "  connections:\n  - sourceNodeGuid: tex\n    sourcePort: Out\n    targetNodeGuid: sub\n    targetPort: SubIn:enter\n"
            "  outputBindings:\n  - output: 0\n    sourceNodeGuid: sub\n    sourcePort: SubOut:exit\n")
    graph.write_text(data)
    rgba = (30, 155, 221, 255)
    Image.new("RGBA", (8, 4), rgba).save(source)
    cmd = [sys.executable, script, graph, doc, "--assets", root]
    subprocess.run(cmd, check=True, timeout=30)
    raw = doc.read_bytes()
    assert raw.endswith(b"AKTI")
    run(editor, "--new-3d", "--edit", f"texgen.open {doc}", "--edit", "texgen.size 64", "--edit", f"texgen.export {tga}")
    with Image.open(tga) as baked:
        assert baked.getcolors() == [(4096, rgba)]
    for bad in (data.replace("b" * 32, "a" * 32), data.replace("c" * 32, "e" * 32),
                data.replace("sourceNodeGuid: tex", "sourceNodeGuid: sub")):
        graph.write_text(bad)
        assert subprocess.run(cmd, capture_output=True, timeout=30).returncode != 0
        assert doc.read_bytes() == raw

    second = root / "second.png"
    second.with_suffix(".png.meta").write_text("guid: " + "d" * 32 + "\n")
    blue = (9, 41, 207, 255)
    Image.new("RGBA", (3, 5), blue).save(second)
    graph.write_text(data.replace("  connections:", node("second", 11, "textureInput: {guid: " + "d" * 32 + "}") +
                                  "  connections:") +
                     "  - output: 5\n    sourceNodeGuid: second\n    sourcePort: Out\n"
                     "  - output: 4\n    sourceNodeGuid: tex\n    sourcePort: Out\n"
                     "  - output: 3\n    sourceNodeGuid: second\n    sourcePort: Out\n")
    subprocess.run(cmd, check=True, timeout=30)
    raw = doc.read_bytes()
    assert raw.startswith(b"AKTEX 2 ") and raw.endswith(b"AKTM")
    source.unlink()
    second.unlink()
    emission = root / "emission.tga"
    merged = root / "merge.aktex"

    def run_graph(*steps, reject=False):
        args = [editor, "--new-3d", "--headless"]
        for step in steps:
            args.extend(("--edit", "texgen." + step))
        run(*args, reject=reject)

    for _ in range(2):
        run_graph(f"open {doc}", "size 64", f"export {tga}", "channel 5", f"export {emission}", f"save {doc}")
        for path, expected in [(tga, rgba), (emission, blue)]:
            with Image.open(path) as baked:
                assert baked.getcolors() == [(4096, expected)], (path, baked.getcolors())
    # Both TextureInput images must be live in the same compute submission.
    packed = root / "both.tga"
    run_graph(f"open {doc}", "size 64", "channel 7", f"export {packed}")
    with Image.open(packed) as baked:
        def luma(color):
            return round(sum(c * w for c, w in zip(color, (0.2126, 0.7152, 0.0722))))
        assert baked.getcolors() == [(4096, (luma(rgba), luma(blue), 0, 128))], baked.getcolors()
    run_graph(f"open {doc}", f"merge {doc}", f"save {merged}")
    run_graph(f"open {merged}", "size 64", "channel 5", f"export {emission}")
    with Image.open(emission) as baked:
        assert baked.getcolors() == [(4096, blue)]
    run_graph(f"open {doc}", "select 1", f"source {emission}", "size 64", f"export {tga}")
    assert tga.read_bytes() == emission.read_bytes()
    for broken in (raw[:-8], raw[:-8]+struct.pack("<I4s", 257, b"AKTM"), raw[:-21]+raw[-20:],
                   raw.replace(b"AKTEX 2", b"AKTEX 1"), raw.replace(b"11 3 0 0 0 1 ", b"11 3 0 0 0 9 ", 1)):
        assert broken != raw
        doc.write_bytes(broken)
        run_graph(f"open {doc}", reject=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="ak-texgen-") as directory:
        check(Path(directory), *map(Path, sys.argv[1:3]))
        if "--import" in sys.argv[3:]:
            check_import(Path(directory), Path(sys.argv[1]))
    print("Vulkan TEXGEN, embedded input, channels, PBR, package and invalid graph checks passed")
