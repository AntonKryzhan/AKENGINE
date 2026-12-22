"""Compile and validate editor-only picking and window composition."""
from compile_akari import dlm, emit, modules

stages = []
emit("ak_editor_pick.vert", "pick_vertex", "editor/gpu_view", collection=stages)
emit("ak_editor_pick.frag", "pick_fragment", "editor/gpu_view", collection=stages)
emit("ak_editor_pick.frag", "pick_virtual", "editor/gpu_view", define="AK_VIRTUAL", collection=stages)
emit("ak_editor_present.vert", "editor_vertex", "editor/present", collection=stages)
emit("ak_editor_present.frag", "editor_present", "editor/present", collection=stages)
emit("ak_editor_paint.vert", "paint_vertex", "editor/present", collection=stages)
emit("ak_editor_paint.frag", "paint_fragment", "editor/present", collection=stages)
modules[dlm / "editor/pick_shaders.dlm"] = ("module ak.editor.pick_shaders\n\nnative {\n"
                                            + "\n\n".join(stages) + "\n}\n")
ids = []
emit("ak_surface.vert", "id_vertex", "vk_deferred", collection=ids, extra_defines=("AK_OBJECT_ID",))
for name, virtual, ray in (("opaque", False, False), ("tiles", True, False),
                           ("rays", False, True), ("ray_tiles", True, True)):
    emit("ak_gbuffer.frag", "id_" + name, "vk_deferred", define="AK_VIRTUAL" if virtual else None,
         collection=ids, ray=ray, extra_defines=("AK_OBJECT_ID",))
modules[dlm / "vk_id_shaders.dlm"] = ("module ak.vk_id_shaders\n\nnative {\n"
                                     + "\n\n".join(ids) + "\n}\n")
for path, text in modules.items():
    if not path.exists() or path.read_text() != text:
        path.write_text(text, encoding="utf-8", newline="\n")

scopes = []
emit("ak_editor_scopes.comp", "editor_scopes", "editor/studio", collection=scopes)
(dlm / "editor/scope_shader.dlm").write_text(
    "module ak.editor.scope_shader\n\nnative {\n" + scopes[0] + "\n}\n", encoding="utf-8", newline="\n")
(dlm / "editor/studio.dlm").write_text(modules[dlm / "editor/studio.dlm"], encoding="utf-8", newline="\n")
