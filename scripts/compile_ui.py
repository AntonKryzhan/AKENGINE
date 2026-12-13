"""Regenerate the two embedded UI stages from assets/shaders."""
from pathlib import Path
import re
import struct
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
dlm = root / "engine/dlm/ak"
caller = dlm / "vk_ui.dlm"
source = caller.read_text(encoding="utf-8")
shaders = []
with tempfile.TemporaryDirectory() as work:
    for stage in ("vert", "frag"):
        binary = Path(work) / (stage + ".spv")
        subprocess.run(["glslangValidator", "-V", "-g0", "-Os", f"ak_ui.{stage}", "-o", str(binary)],
                       cwd=root / "assets/shaders", check=True)
        subprocess.run(["spirv-val", str(binary)], check=True)
        data = binary.read_bytes()
        count = len(data) // 4
        words = struct.unpack(f"<{count}I", data)
        lines = [",".join(f"0x{v:08x}" for v in words[i:i+7]) for i in range(0, count, 7)]
        kind = f"Array<U32,{count}>"
        name = f"ak_vk_ui_{stage}"
        shaders.append(f"    fn {name}() -> {kind} {{\n        return array<{kind}>(\n            "
                       + ",\n            ".join(lines) + ");\n    }")
        source, n = re.subn(r"Array<U32,\d+>(?= = " + name + r"\(\))", kind, source)
        assert n == 1
module = "module ak.vk_ui_shaders\n\nnative {\n" + "\n\n".join(shaders) + "\n}\n"
for path, text in ((dlm / "vk_ui_shaders.dlm", module), (caller, source)):
    if not path.exists() or path.read_text(encoding="utf-8") != text:
        path.write_text(text, encoding="utf-8", newline="\n")
