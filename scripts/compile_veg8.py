"""Validate and embed all passes which read TreeGen optics, including editor picking."""
from compile_akari import dlm, emit, modules

def stage(name, source, group, define=None, ray=False, pick=False):
    emit("ak_"+source,name,"vk_deferred","vk_"+group+"_shaders",define=define,
         ray=ray,extra_defines=("AK_OBJECT_ID",) if pick else ())

emit("ak_oct.comp","oct","vk_impostor","vk_oct_shader")
emit("ak_visibility.comp","visibility","vk_compute","vk_compute_shaders")
emit("ak_shadow.vert","shadow_vertex","vk_deferred","vk_shadow_shaders")
emit("ak_editor_pick.vert","pick_vertex","editor/gpu_view","editor/pick_shaders")
stage("surface_vertex","surface.vert","deferred")
stage("id_vertex","surface.vert","id",pick=True)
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
for path, text in modules.items():
    if path.read_text() != text:
        path.write_text(text, encoding="utf-8", newline="\n")
