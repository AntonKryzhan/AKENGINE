"""Build the fracture solver and all forward particle variants. Validate before writing."""
from compile_akari import akari, dlm, emit, modules

emit("ak_grains.comp", "grains", "vk_compute")
emit("ak_rubble.comp", "rubble", "vk_compute")
emit("ak_flight.comp", "flight", "vk_flight")
emit("ak_rebuild.comp", "rebuild", "vk_structure")
emit("ak_structure.comp", "structure", "vk_structure")
modules[dlm / "vk_grain_shader.dlm"] = "module ak.vk_grain_shader\n\nnative {\n" + "\n\n".join(akari) + "\n}\n"
emit("ak_surface.vert", "surface_vertex", "vk_deferred", "vk_deferred_shaders")
emit("ak_surface.vert", "id_vertex", "vk_deferred", "vk_id_shaders", extra_defines=("AK_OBJECT_ID",))
emit("ak_vfx.comp", "vfx", "vk_compute", "vk_vfx_shaders")
emit("ak_surface.vert", "forward_vertex", "vk_deferred", "vk_transparent_shaders", "AK_FORWARD")
emit("ak_forward_transparent.frag", "forward_fragment", "vk_deferred", "vk_transparent_shaders")
emit("ak_forward_transparent.frag", "vt_transparent", "vk_deferred", "vk_vt_shaders", "AK_VIRTUAL")
emit("ak_forward_transparent.frag", "ray_glass", "vk_deferred", "vk_rt_blend_shaders", ray=True)
emit("ak_forward_transparent.frag", "ray_virtual", "vk_deferred", "vk_rt_blend_shaders", "AK_VIRTUAL", ray=True)
for path, text in modules.items():
    if not path.exists() or path.read_text() != text:
        path.write_text(text, encoding="utf-8", newline="\n")
