"""Rebuild all consumers of the virtual sun atlas."""
from compile_akari import dlm, emit, modules

stages = []
for name, source, caller in (("shadow_vertex","ak_shadow.vert","vk_deferred"),
                             ("shadow_fragment","ak_shadow.frag","vk_deferred"),
                             ("shadow_feedback","ak_shadow_feedback.comp","vk_sun")):
    emit(source, name, caller, collection=stages)
modules[dlm / "vk_shadow_shaders.dlm"] = ("module ak.vk_shadow_shaders\n\nnative {\n"
                                         + "\n\n".join(stages) + "\n}\n")
emit("ak_deferred.frag", "deferred_fragment", "vk_deferred", "vk_deferred_shaders", "AK_DEFERRED")
emit("ak_forward_transparent.frag", "forward_fragment", "vk_deferred", "vk_transparent_shaders", "AK_FORWARD")
emit("ak_akari.comp", "akari_prepare", "vk_akari", "vk_akari_shaders", "AKARI_PREPARE")
emit("ak_deferred.frag", "akari_resolve", "vk_deferred", "vk_akari_shaders", "AK_AKARI")
emit("ak_shadow.frag", "vt_shadow", "vk_deferred", "vk_vt_shaders", "AK_VIRTUAL")
emit("ak_forward_transparent.frag", "vt_transparent", "vk_deferred", "vk_vt_shaders", "AK_VIRTUAL")
for path, text in modules.items():
    if not path.exists() or path.read_text() != text:
        path.write_text(text, encoding="utf-8", newline="\n")
