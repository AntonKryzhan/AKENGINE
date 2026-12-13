"""Rebuild virtual texture variants for coverage, shadow and material passes."""
from compile_akari import dlm, emit, modules

stages = []
for name, source in (("shadow", "ak_shadow.frag"), ("depth", "ak_depth.frag"),
                     ("gbuffer", "ak_gbuffer.frag"), ("transparent", "ak_forward_transparent.frag")):
    emit(source, "vt_" + name, "vk_deferred", define="AK_VIRTUAL", collection=stages)
modules[dlm / "vk_vt_shaders.dlm"] = ("module ak.vk_vt_shaders\n\nnative {\n"
                                     + "\n\n".join(stages) + "\n}\n")
for path, text in modules.items():
    if not path.exists() or path.read_text() != text:
        path.write_text(text, encoding="utf-8", newline="\n")
