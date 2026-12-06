set(dlm_player "${CMAKE_CURRENT_SOURCE_DIR}/dlm/player.dlm")
set(player_binary "${dlm_binary_directory}/ak_player${dlm_suffix}")
set(sandbox_scene "${PROJECT_SOURCE_DIR}/projects/Sandbox/scene.akscene")
set(sandbox_settings "${PROJECT_SOURCE_DIR}/projects/Sandbox/project.aksettings")
set(runtime_scene "${dlm_binary_directory}/projects/Sandbox/scene.akscene")
set(runtime_settings "${dlm_binary_directory}/projects/Sandbox/project.aksettings")

add_custom_command(
    OUTPUT "${player_binary}" "${runtime_scene}" "${runtime_settings}"
    BYPRODUCTS "${player_binary}.c" "${player_binary}.h"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${dlm_binary_directory}/projects/Sandbox"
    COMMAND ${dlm_command} build --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
        --target executable "${dlm_player}" -o "${player_binary}"
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${sandbox_scene}" "${runtime_scene}"
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${sandbox_settings}" "${runtime_settings}"
    DEPENDS "${AK_DLM_EXECUTABLE}" ${dlm_compiler_dep} "${AK_DLM_LIBRARY}/std/native_os.dlm" "${AK_DLM_LIBRARY}/std/native_library.dlm"
        "${dlm_player}" "${sandbox_scene}" "${sandbox_settings}"
        "${dlm_modules}/ak/clock.dlm" "${dlm_modules}/ak/ecs.dlm" "${dlm_modules}/ak/geometry.dlm"
        "${dlm_modules}/ak/mesh.dlm" "${dlm_modules}/ak/numerics.dlm" "${dlm_modules}/ak/raster.dlm"
        "${dlm_modules}/ak/scene.dlm" "${dlm_modules}/ak/text.dlm" "${dlm_modules}/ak/transform.dlm"
        "${dlm_modules}/ak/visibility.dlm" "${dlm_modules}/ak/world.dlm"
        "${dlm_modules}/ak/asset_path.dlm" "${dlm_modules}/ak/pak.dlm"
        "${dlm_modules}/ak/input.dlm" "${dlm_modules}/ak/settings.dlm"
        "${dlm_modules}/ak/physics.dlm" "${dlm_modules}/ak/physics_collision.dlm"
        "${dlm_modules}/ak/character.dlm"
        "${dlm_modules}/ak/asset_source.dlm" "${dlm_modules}/ak/asset_render.dlm"
        "${dlm_modules}/ak/import_text.dlm" "${dlm_modules}/ak/obj.dlm" "${dlm_modules}/ak/material.dlm"
        "${dlm_modules}/ak/image.dlm" "${dlm_modules}/ak/image_deflate.dlm" "${dlm_modules}/ak/image_png.dlm"
        "${dlm_modules}/ak/texture.dlm"
        "${dlm_modules}/ak/vk_abi.dlm" "${dlm_modules}/ak/vk_device.dlm" "${dlm_modules}/ak/vk_memory.dlm"
        "${dlm_modules}/ak/vk_pipeline.dlm" "${dlm_modules}/ak/vk_shaders.dlm" "${dlm_modules}/ak/vk_scene.dlm"
        "${dlm_modules}/ak/vk_render.dlm" "${dlm_modules}/ak/vk_graph.dlm"
        "${dlm_modules}/ak/vk_deferred.dlm" "${dlm_modules}/ak/vk_deferred_pipeline.dlm" "${dlm_modules}/ak/vk_deferred_shaders.dlm"
        "${dlm_modules}/ak/vk_transparency.dlm" "${dlm_modules}/ak/vk_transparent_shaders.dlm"
        "${dlm_modules}/ak/vk_wsi_abi.dlm" "${dlm_modules}/ak/vk_swapchain.dlm" "${dlm_modules}/ak/vk_window.dlm"
        "${dlm_modules}/ak/vk_present_shaders.dlm"
    VERBATIM
)

add_custom_target(ak_player ALL DEPENDS "${player_binary}" "${runtime_scene}" "${runtime_settings}")

set_target_properties(ak_player PROPERTIES FOLDER "Applications")
