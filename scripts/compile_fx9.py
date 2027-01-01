"""Embed and validate FX9 passes for regular, virtual, pick and ray layouts."""
from compile_akari import dlm, emit, modules

owners = []
emit("ak_ownership.frag", "ownership", "vk_deferred", collection=owners)
emit("ak_ownership.frag", "ownership_vt", "vk_deferred", define="AK_VIRTUAL", collection=owners)
modules[dlm / "vk_ownership_shaders.dlm"] = ("module ak.vk_ownership_shaders\n\nnative {\n"
                                            + "\n\n".join(owners) + "\n}\n")

for name in ("prepare", "atlas", "trace", "denoise", "temporal"):
    emit("ak_akari.comp", "akari_"+name, "vk_akari", "vk_akari_shaders", "AKARI_"+name.upper())
for name in ("trace", "resample", "temporal", "filter"):
    emit("ak_rtgi.comp", "gi_"+name, "vk_rtgi", "vk_rtgi_shaders", "AK_GI_"+name.upper(), ray=True)
emit("ak_forward_transparent.frag", "ray_glass", "vk_deferred", "vk_rt_blend_shaders", ray=True)
emit("ak_forward_transparent.frag", "ray_virtual", "vk_deferred", "vk_rt_blend_shaders", "AK_VIRTUAL", ray=True)
emit("ak_film.frag", "film_ssr", "vk_deferred", "vk_film_shaders", "AK_SSR")
emit("ak_film.frag", "ray_film", "vk_deferred", "vk_rt_surface_shaders", "AK_SSR", ray=True)

def stage(name, source, group, define=None, ray=False, pick=False):
    emit("ak_"+source,name,"vk_deferred","vk_"+group+"_shaders",define=define,
         ray=ray,extra_defines=("AK_OBJECT_ID",) if pick else ())

for virtual in (False, True):
    flag = "AK_VIRTUAL" if virtual else None
    stage("vt_gbuffer" if virtual else "gbuffer_fragment","gbuffer.frag","vt" if virtual else "deferred",flag)
    stage("ray_tiles" if virtual else "ray_gbuffer","gbuffer.frag","rt_surface",flag,True)
    stage("id_tiles" if virtual else "id_opaque","gbuffer.frag","id",flag,False,True)
    stage("id_ray_tiles" if virtual else "id_rays","gbuffer.frag","id",flag,True,True)
stage("deferred_fragment","deferred.frag","deferred","AK_DEFERRED")
stage("akari_resolve","deferred.frag","akari","AK_AKARI")
for name, flag in (("resolve",None), ("akari","AK_AKARI")):
    stage("ray_"+name,"deferred.frag","rt_resolve",flag,True)
    stage("gi_"+name,"deferred.frag","rtgi_resolve","AK_RTGI_AKARI" if flag else "AK_RTGI",True)
stage("surface_vertex","surface.vert","deferred")
stage("id_vertex","surface.vert","id",pick=True)
stage("forward_vertex","surface.vert","transparent","AK_FORWARD")
for path, text in modules.items():
    if not path.exists() or path.read_text() != text:
        path.write_text(text, encoding="utf-8", newline="\n")
