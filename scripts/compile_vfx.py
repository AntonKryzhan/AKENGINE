"""Rebuild VFX compute, billboard, ribbon and projector SPIR-V modules."""
from compile_akari import akari, dlm, emit, modules

emit("ak_vfx.comp", "vfx", "vk_compute")
emit("ak_sprite.vert", "sprite_vertex", "vk_deferred", "vk_sprite_shaders")
emit("ak_sprite.frag", "sprite_fragment", "vk_deferred", "vk_sprite_shaders")
emit("ak_surface.vert", "forward_vertex", "vk_deferred", "vk_transparent_shaders", "AK_FORWARD")
emit("ak_forward_transparent.frag", "forward_fragment", "vk_deferred", "vk_transparent_shaders")
emit("ak_gbuffer.frag", "gbuffer_fragment", "vk_deferred", "vk_deferred_shaders")
modules[dlm / "vk_vfx_shaders.dlm"] = "module ak.vk_vfx_shaders\n\nnative {\n" + akari[0] + "\n}\n"
for path, text in modules.items():
    if not path.exists() or path.read_text() != text:
        path.write_text(text, encoding="utf-8", newline="\n")
