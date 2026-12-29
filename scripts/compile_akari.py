"""Rebuild AKARI and its G-buffer interface with the Vulkan SDK glslangValidator."""
from pathlib import Path
import re
import struct
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
dlm = root / "engine/dlm/ak"
modules = {}
akari = []


def emit(source, name, caller, module=None, define=None, collection=None, ray=False, extra_defines=()):
    with tempfile.TemporaryDirectory() as work:
        binary = Path(work) / "shader.spv"
        flags = ["-D" + define, "-g0"] if define else ["-Os"]
        if define == "AK_VIS_WAVE":
            flags = ["--target-env", "vulkan1.1", "-Os", "-D" + define]
        if ray:
            variant = "-DAK_RAY_COMPOSITE" if source == "ak_film.frag" else "-DAK_RAY"
            flags = ["--target-env", "vulkan1.2", "--glsl-version", "460", variant, "-g0"]
            if define:
                flags.append("-D" + define)
        flags.extend("-D" + flag for flag in extra_defines)
        subprocess.run(["glslangValidator", "-V", *flags, source, "-o", str(binary)],
                       cwd=root / "assets/shaders", check=True)
        target = "vulkan1.2" if ray else "vulkan1.1" if define == "AK_VIS_WAVE" else "vulkan1.0"
        subprocess.run(["spirv-val", "--target-env", target, str(binary)], check=True)
        data = binary.read_bytes()
    size = len(data) // 4
    words = struct.unpack(f"<{size}I", data)
    assert words[0] == 0x07230203
    lines = [",".join(f"0x{v:08x}" for v in words[i:i+7]) for i in range(0, size, 7)]
    kind = f"Array<U32,{size}>"
    function = f"ak_vk_{name}_shader"
    code = (f"    fn {function}() -> {kind} {{\n        return array<{kind}>(\n            "
            + ",\n            ".join(lines) + ");\n    }")
    if collection is not None:
        collection.append(code)
    elif module:
        path = dlm / (module + ".dlm")
        text = modules.get(path, path.read_text())
        modules[path], count = re.subn(r"    fn " + function + r"\(\).*?\n    }", code, text, flags=re.S)
        assert count == 1
    else:
        akari.append(code)
    path = dlm / (caller + ".dlm")
    text = modules.get(path, path.read_text())
    modules[path], count = re.subn(r"Array<U32,\d+>(?= = " + function + r"\(\))", kind, text)
    assert count == 1
    print(name, size)
    if name == "visibility":
        emit(source, "visibility_wave", caller, module, define="AK_VIS_WAVE", collection=collection)


def visibility():
    shaders = []
    emit("ak_visibility.comp", "visibility", "vk_compute", collection=shaders)
    emit("ak_hiz.comp", "hiz", "vk_compute", collection=shaders)
    emit("ak_depth.frag", "depth", "vk_deferred", define="AK_DEPTH", collection=shaders)
    modules[dlm / "vk_compute_shaders.dlm"] = ("module ak.vk_compute_shaders\n\nnative {\n"
                                                + "\n\n".join(shaders) + "\n}\n")


if __name__ == "__main__":
    for stage in ("prepare", "atlas", "trace", "denoise", "temporal"):
        emit("ak_akari.comp", "akari_" + stage, "vk_akari", define="AKARI_" + stage.upper())
    emit("ak_deferred.frag", "akari_resolve", "vk_deferred", define="AK_AKARI")
    visibility()
    emit("ak_surface.vert", "surface_vertex", "vk_deferred", "vk_deferred_shaders")
    emit("ak_gbuffer.frag", "gbuffer_fragment", "vk_deferred", "vk_deferred_shaders")
    modules[dlm / "vk_akari_shaders.dlm"] = "module ak.vk_akari_shaders\n\nnative {\n" + "\n\n".join(akari) + "\n}\n"
    for path, text in modules.items():
        if not path.exists() or path.read_text() != text:
            path.write_text(text, encoding="utf-8", newline="\n")
