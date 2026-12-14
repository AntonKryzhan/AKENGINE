"""Rebuild the Vulkan TEXGEN graph interpreter with the Vulkan SDK."""
from pathlib import Path
import struct
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
shader = root / 'assets/shaders/ak_texgen.comp.hlsl'
target = root / 'engine/dlm/ak/editor/texgen_shader.dlm'
with tempfile.TemporaryDirectory() as work:
    binary = Path(work) / 'texgen.spv'
    subprocess.run(['glslangValidator', '-V', '-D', '-Od', '-g0', '-e', 'main', shader, '-o', binary], check=True)
    subprocess.run(['spirv-val', '--target-env', 'vulkan1.0', binary], check=True)
    data = binary.read_bytes()
count = len(data) // 4
words = struct.unpack(f'<{count}I', data)
lines = [','.join(f'0x{x:08x}' for x in words[i:i+7]) for i in range(0, count, 7)]
typ = f'Array<U32,{count}>'
target.write_text('module ak.editor.texgen_shader\nimport ak.vk_deferred\n\nnative {\n'
    '    unsafe fn ak_tex_program(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle) -> AkVkStatus {\n'
    f'        let code: {typ} = array<{typ}>(\n            ' + ',\n            '.join(lines) + ');\n'
    '        return ak_vk_compute_program(api,target,binding,slice(&code,0,len(&code)));\n    }\n}\n',
    encoding='utf-8', newline='\n')
