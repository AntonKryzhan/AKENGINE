"""Rebuild the shadow atlas, clustered lighting and fog consumers."""
from compile_akari import dlm, emit, modules

emit("ak_bloom.frag", "bloom", "vk_deferred", "vk_post_shaders")
emit("ak_visibility.comp", "visibility", "vk_compute", "vk_compute_shaders")
emit("ak_hiz.comp", "hiz", "vk_compute", "vk_compute_shaders")
emit("ak_gbuffer.frag", "gbuffer_fragment", "vk_deferred", "vk_deferred_shaders")
emit("ak_gbuffer.frag", "vt_gbuffer", "vk_deferred", "vk_vt_shaders", "AK_VIRTUAL")
probes = []
emit("ak_probes.comp", "probes", "vk_probes", define="AK_DDGI", collection=probes)
modules[dlm / "vk_probe_shader.dlm"] = ("module ak.vk_probe_shader\n\nnative {\n" + probes[0] + "\n}\n")
volume = []
emit("ak_volume.comp", "volume", "vk_compute", define="AK_VOLUME", collection=volume)
modules[dlm / "vk_volume_shader.dlm"] = ("module ak.vk_volume_shader\n\nnative {\n" + volume[0] + "\n}\n")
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
wind = []
emit("ak_rt_wind.comp", "rt_wind", "vk_rt", collection=wind)
modules[dlm / "vk_rt_wind_shader.dlm"] = ("module ak.vk_rt_wind_shader\n\nnative {\n" + wind[0] + "\n}\n")
for group, passes in (
    ("surface", (("gbuffer", "ak_gbuffer.frag", None), ("tiles", "ak_gbuffer.frag", "AK_VIRTUAL"),
                 ("film", "ak_film.frag", "AK_SSR"))),
    ("resolve", (("resolve", "ak_deferred.frag", None), ("akari", "ak_deferred.frag", "AK_AKARI"))),
    ("blend", (("glass", "ak_forward_transparent.frag", None), ("virtual", "ak_forward_transparent.frag", "AK_VIRTUAL"))),
):
    stages = []
    for name, source, flags in passes:
        emit(source, "ray_" + name, "vk_deferred", define=flags, collection=stages, ray=True)
    module = "vk_rt_" + group + "_shaders"
    modules[dlm / (module + ".dlm")] = ("module ak." + module + "\n\nnative {\n"
                                         + "\n\n".join(stages) + "\n}\n")
for module, caller, source, variants in (
    ("vk_rtgi_shaders", "vk_rtgi", "ak_rtgi.comp",
     (("trace", "AK_GI_TRACE"), ("resample", "AK_GI_RESAMPLE"), ("temporal", "AK_GI_TEMPORAL"), ("filter", "AK_GI_FILTER"))),
    ("vk_rtgi_resolve_shaders", "vk_deferred", "ak_deferred.frag",
     (("resolve", "AK_RTGI"), ("akari", "AK_RTGI_AKARI"))),
):
    stages = []
    for name, flag in variants:
        emit(source, "gi_" + name, caller, define=flag, collection=stages, ray=True)
    modules[dlm / (module + ".dlm")] = ("module ak." + module + "\n\nnative {\n"
                                         + "\n\n".join(stages) + "\n}\n")
for path, text in modules.items():
    if not path.exists() or path.read_text() != text:
        path.write_text(text, encoding="utf-8", newline="\n")
