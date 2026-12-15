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
for path, text in modules.items():
    if not path.exists() or path.read_text() != text:
        path.write_text(text, encoding="utf-8", newline="\n")
