"""Compile and validate the four Vulkan stages for Alderwater."""
from compile_akari import emit,modules
emit('ak_surface.vert','surface_vertex','vk_deferred','vk_deferred_shaders')
emit('ak_visibility.comp','visibility','vk_compute','vk_compute_shaders')
emit('ak_gbuffer.frag','gbuffer_fragment','vk_deferred','vk_deferred_shaders')
emit('ak_deferred.frag','deferred_fragment','vk_deferred','vk_deferred_shaders','AK_DEFERRED')
for path,text in modules.items():
    path.write_text(text,encoding='utf-8',newline='\n')
