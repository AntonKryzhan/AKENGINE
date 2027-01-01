"""Regenerate the direct opaque terrain programs and their DLM lengths."""
from compile_akari import dlm, emit, modules

if __name__ == "__main__":
    stages = []
    emit("ak_gbuffer.frag", "land", "vk_deferred", collection=stages,
         extra_defines=("AK_LAND_OPAQUE",))
    emit("ak_gbuffer.frag", "land_id", "vk_deferred", collection=stages,
         extra_defines=("AK_LAND_OPAQUE", "AK_OBJECT_ID"))
    modules[dlm / "vk_land_shaders.dlm"] = ("module ak.vk_land_shaders\n\nnative {\n"
        + "\n\n".join(stages) + "\n}\n")
    for path, text in modules.items():
        path.write_text(text, encoding="utf-8", newline="\n")
