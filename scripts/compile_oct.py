"""Generate and validate the Vulkan octahedral atlas baker."""
from compile_akari import dlm, emit, modules

stages = []
emit("ak_oct.comp", "oct", "vk_impostor", collection=stages)
modules[dlm / "vk_oct_shader.dlm"] = "module ak.vk_oct_shader\n\nnative {\n" + stages[0] + "\n}\n"
for path, text in modules.items():
    if not path.exists() or path.read_text() != text:
        path.write_text(text)
