"""Embed DLM packet compaction in the AK visibility pass. No SDK is needed at runtime."""
import argparse
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SHADERS = ROOT / "assets/shaders"
ENGINE = ROOT / "engine/dlm/ak"


def embed(work, name, subgroup):
    binary = work / (name + ".spv")
    env = "vulkan1.1" if subgroup else "vulkan1.0"
    flags = ["-DAK_DLM_BATCH=1", "-DAK_DLM_EMIT_ONLY=1"]
    if subgroup:
        flags.append("-DAK_DLM_SUBGROUP=1")
    subprocess.run(["glslangValidator", "-V", "--target-env", env, "-Os", "-g0",
                    *flags, "ak_visibility.comp", "-o", binary], cwd=work, check=True)
    subprocess.run(["spirv-val", "--target-env", env, binary], check=True)
    data = binary.read_bytes()
    count = len(data) // 4
    words = struct.unpack(f"<{count}I", data)
    rows = [",".join(f"0x{x:08x}" for x in words[i:i+7]) for i in range(0, count, 7)]
    code = ",\n            ".join(rows)
    return f"""module ak.vk_batch_{name}
import ak.vk_compute

native {{
    unsafe fn ak_vk_batch_{name}(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle) -> AkVkStatus {{
        let code: Array<U32,{count}> = array<Array<U32,{count}>>(
            {code});
        return ak_vk_compute_program(api,target,binding,slice(&code,0,len(&code)));
    }}
}}
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dlm", default="dlm")
    parser.add_argument("--lib", type=Path, required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        for src in ("ak_visibility.comp", "ak_emit_dlm.glsl"):
            (work / src).write_bytes((SHADERS / src).read_bytes())
        inc = work / "dlm_compact.glsl"
        subprocess.run([args.dlm, "build", args.lib / "std/batch.dlm", "--spirv-kernel", "batch_match_flags",
                        "--spirv-scatter", "batch_index_offset", "--spirv-mode", "compact-include", "-o", inc], check=True)
        files = {SHADERS / inc.name: inc.read_bytes().rstrip(b"\r\n") + b"\n"}
        for mode in ("shared", "subgroup"):
            files[ENGINE / f"vk_batch_{mode}.dlm"] = embed(work, mode, mode == "subgroup").encode()
        for path, data in files.items():
            if path.is_file() and data == path.read_bytes():
                continue
            if args.check:
                raise SystemExit(f"Outdated shader: {path}")
            path.write_bytes(data)


if __name__ == "__main__":
    main()
