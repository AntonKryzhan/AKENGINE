"""Validate and embed the EXT mesh programs for scene and editor."""
import argparse
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def program(binary, name, flags):
    subprocess.run(["glslangValidator", "-V", "--target-env", "vulkan1.2", "-Os", "-g0",
                    *flags, "ak_meadow.mesh", "-o", binary], cwd=ROOT / "assets/shaders", check=True)
    subprocess.run(["spirv-val", "--target-env", "vulkan1.2", binary], check=True)
    data = binary.read_bytes()
    size = len(data) // 4
    words = struct.unpack(f"<{size}I", data)
    rows = [",".join(f"0x{v:08x}" for v in words[i:i+7]) for i in range(0, size, 7)]
    values = ",\n            ".join(rows)
    return f"""    unsafe fn ak_vk_meadow_{name}(api: &AkVkApi, logical: OpaqueHandle, shader: &mut OpaqueHandle) -> AkVkStatus {{
        let code: Array<U32,{size}> = array<Array<U32,{size}>>(
            {values});
        return ak_vk_shader_module(api,logical,slice(&code,0,len(&code)),shader);
    }}"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        binary = Path(tmp) / "meadow.spv"
        sources = [program(binary, "scene", []), program(binary, "pick", ["-DAK_OBJECT_ID"])]
    code = "module ak.vk_meadow_shader\nimport ak.vk_pipeline\n\nnative {\n" + "\n\n".join(sources) + "\n}\n"
    path = ROOT / "engine/dlm/ak/vk_meadow_shader.dlm"
    if path.exists() and path.read_bytes() == code.encode():
        return
    if args.check:
        raise SystemExit(f"Outdated shader: {path}")
    path.write_bytes(code.encode())


if __name__ == "__main__":
    main()
