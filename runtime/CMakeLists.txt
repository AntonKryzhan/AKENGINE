set(dlm_player "${CMAKE_CURRENT_SOURCE_DIR}/dlm/player.dlm")
set(player_binary "${dlm_binary_directory}/ak_player${dlm_suffix}")

add_custom_command(
    OUTPUT "${player_binary}"
    BYPRODUCTS "${player_binary}.c" "${player_binary}.h"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${dlm_binary_directory}"
    COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
        --target executable "${dlm_player}" -o "${player_binary}"
    DEPENDS "${AK_DLM_EXECUTABLE}" ${dlm_compiler_dep} "${AK_DLM_LIBRARY}/std/native_os.dlm" "${AK_DLM_LIBRARY}/std/native_library.dlm"
        "${dlm_player}" "${dlm_modules}/ak/vk_ui.dlm" "${dlm_modules}/ak/vk_ui_shaders.dlm"
        "${dlm_modules}/ak/asset_render.dlm"
        "${dlm_modules}/ak/clock.dlm" "${dlm_modules}/ak/ecs.dlm" "${dlm_modules}/ak/geometry.dlm"
        "${dlm_modules}/ak/afe.dlm" "${dlm_modules}/ak/canvas.dlm" "${dlm_modules}/ak/mesh.dlm" "${dlm_modules}/ak/mesh_opt.dlm" "${dlm_modules}/ak/numerics.dlm" "${dlm_modules}/ak/raster.dlm"
        "${dlm_modules}/ak/scene.dlm" "${dlm_modules}/ak/text.dlm" "${dlm_modules}/ak/transform.dlm"
        "${dlm_modules}/ak/visibility.dlm" "${dlm_modules}/ak/world.dlm"
        "${dlm_modules}/ak/memory.dlm" "${dlm_modules}/ak/resources.dlm" "${dlm_modules}/ak/world_partition.dlm"
        "${dlm_modules}/ak/mesh_lod.dlm" "${dlm_modules}/ak/stream_io.dlm" "${dlm_modules}/ak/streaming.dlm" "${dlm_modules}/ak/residency.dlm"
        "${dlm_modules}/ak/asset_path.dlm" "${dlm_modules}/ak/pak.dlm"
        "${dlm_modules}/ak/input.dlm" "${dlm_modules}/ak/settings.dlm" "${dlm_modules}/ak/vk_graphics.dlm"
        "${dlm_modules}/ak/physics.dlm" "${dlm_modules}/ak/physics_collision.dlm"
        "${dlm_modules}/ak/animation.dlm" "${dlm_modules}/ak/motion.dlm" "${dlm_modules}/ak/effects.dlm" "${dlm_modules}/ak/shader_graph.dlm" "${dlm_modules}/ak/terrain.dlm" "${dlm_modules}/ak/atmosphere.dlm" "${dlm_modules}/ak/post.dlm"
        "${dlm_modules}/ak/film.dlm" "${dlm_modules}/ak/akari.dlm" "${dlm_modules}/ak/akari_weights.dlm" "${dlm_modules}/ak/akari_world.dlm" "${AK_DLM_LIBRARY}/std/json.dlm"
        "${dlm_modules}/ak/gltf.dlm" "${dlm_modules}/ak/gltf_data.dlm" "${dlm_modules}/ak/gltf_access.dlm"
        "${dlm_modules}/ak/gltf_rig.dlm" "${dlm_modules}/ak/gltf_morph.dlm" "${dlm_modules}/ak/gltf_material.dlm"
        "${dlm_modules}/ak/character.dlm" "${dlm_modules}/ak/simulation.dlm" ${dlm_game_modules}
        "${dlm_modules}/ak/level_runtime.dlm"
        "${dlm_modules}/ak/asset_source.dlm" "${dlm_modules}/ak/asset_render.dlm"
        "${dlm_modules}/ak/import_text.dlm" "${dlm_modules}/ak/obj.dlm" "${dlm_modules}/ak/material.dlm"
        "${dlm_modules}/ak/image.dlm" "${dlm_modules}/ak/image_deflate.dlm" "${dlm_modules}/ak/image_png.dlm"
        "${dlm_modules}/ak/texture.dlm"
        "${dlm_modules}/ak/vk_abi.dlm" "${dlm_modules}/ak/vk_device.dlm" "${dlm_modules}/ak/vk_memory.dlm"
        "${dlm_modules}/ak/vk_pipeline.dlm" "${dlm_modules}/ak/vk_shaders.dlm" "${dlm_modules}/ak/vk_scene.dlm"
        "${dlm_modules}/ak/vk_render.dlm" "${dlm_modules}/ak/vk_graph.dlm"
        "${dlm_modules}/ak/vk_instances.dlm" "${dlm_modules}/ak/vk_clusters.dlm" "${dlm_modules}/ak/vk_compute.dlm" "${dlm_modules}/ak/vk_compute_shaders.dlm"
        "${dlm_modules}/ak/vk_vfx_shaders.dlm"
        "${dlm_modules}/ak/vk_shadow_shaders.dlm" "${dlm_modules}/ak/vk_sun.dlm" "${dlm_modules}/ak/vk_lights.dlm" "${dlm_modules}/ak/vk_volume_shader.dlm"
        "${dlm_modules}/ak/vk_rt_abi.dlm" "${dlm_modules}/ak/vk_rt_scene.dlm" "${dlm_modules}/ak/vk_rt.dlm"
        "${dlm_modules}/ak/vk_rt_wind_shader.dlm"
        "${dlm_modules}/ak/vk_rt_surface_shaders.dlm" "${dlm_modules}/ak/vk_rt_resolve_shaders.dlm" "${dlm_modules}/ak/vk_rt_blend_shaders.dlm"
        "${dlm_modules}/ak/vk_rtgi.dlm" "${dlm_modules}/ak/vk_rtgi_shaders.dlm" "${dlm_modules}/ak/vk_rtgi_resolve_shaders.dlm"
        "${dlm_modules}/ak/vk_probes.dlm" "${dlm_modules}/ak/vk_probe_shader.dlm"
        "${dlm_modules}/ak/vk_akari.dlm" "${dlm_modules}/ak/vk_akari_shaders.dlm"
        "${dlm_modules}/ak/vk_post.dlm" "${dlm_modules}/ak/vk_post_shaders.dlm" "${dlm_modules}/ak/vk_film_shaders.dlm"
        "${dlm_modules}/ak/vk_deferred.dlm" "${dlm_modules}/ak/vk_deferred_pipeline.dlm" "${dlm_modules}/ak/vk_deferred_shaders.dlm"
        "${dlm_modules}/ak/vk_transparency.dlm" "${dlm_modules}/ak/vk_transparent_shaders.dlm"
        "${dlm_modules}/ak/vk_tiles.dlm" "${dlm_modules}/ak/vk_vt_shaders.dlm"
        "${dlm_modules}/ak/vk_profile.dlm"
        "${dlm_modules}/ak/vk_wsi_abi.dlm" "${dlm_modules}/ak/vk_swapchain.dlm" "${dlm_modules}/ak/vk_window.dlm"
        "${dlm_modules}/ak/vk_present_shaders.dlm" "${dlm_modules}/ak/vk_sprite_shaders.dlm"
    VERBATIM
)

add_custom_target(ak_player ALL DEPENDS "${player_binary}")

add_dependencies(ak_player ak_sandbox_files)
set_target_properties(ak_player PROPERTIES FOLDER "Applications")

set(akari_probe "${dlm_binary_directory}/ak_akariprobe${dlm_suffix}")
add_custom_target(ak_akariprobe
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${dlm_binary_directory}"
    COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
        --target executable "${PROJECT_SOURCE_DIR}/tools/akariprobe/dlm/akariprobe.dlm" -o "${akari_probe}"
    COMMAND "${akari_probe}"
    BYPRODUCTS "${akari_probe}" "${akari_probe}.c" "${akari_probe}.h"
    VERBATIM
)
set_target_properties(ak_akariprobe PROPERTIES FOLDER "Tools")

if(TARGET ak_editor AND NOT AK_USE_LEGACY_EDITOR)
    add_dependencies(ak_editor ak_player)
endif()

find_program(AK_SCRIPT_PYTHON NAMES python3 python)
if(AK_SCRIPT_PYTHON AND TARGET ak_editor AND NOT AK_USE_LEGACY_EDITOR)
    set(script_python "${AK_SCRIPT_PYTHON}")
    if(AK_DLM_CC)
        set(script_python "${CMAKE_COMMAND}" -E env "CC=${AK_DLM_CC}" "${AK_SCRIPT_PYTHON}")
    endif()
    set(script_probe "${dlm_binary_directory}/ak_scriptprobe${dlm_suffix}")
    add_custom_target(ak_scriptprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/scriptprobe/dlm/scriptprobe.dlm" -o "${script_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/scriptprobe/test_scripts.py"
            --dlm "${AK_DLM_EXECUTABLE}" --lib "${AK_DLM_LIBRARY}" --probe "${script_probe}"
            --editor "${dlm_binary_directory}/ak_editor${dlm_suffix}" --player "${dlm_binary_directory}/ak_player${dlm_suffix}"
        BYPRODUCTS "${script_probe}" "${script_probe}.c" "${script_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_scriptprobe PROPERTIES FOLDER "Tools")

    set(workspace_probe "${dlm_binary_directory}/ak_workspaceprobe${dlm_suffix}")
    add_custom_target(ak_workspaceprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/workspaceprobe/dlm/workspaceprobe.dlm" -o "${workspace_probe}"
        COMMAND "${workspace_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/workspaceprobe/test_workspace.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${dlm_binary_directory}/ak_player${dlm_suffix}" "${workspace_probe}"
        BYPRODUCTS "${workspace_probe}" "${workspace_probe}.c" "${workspace_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_workspaceprobe PROPERTIES FOLDER "Tools")

    set(ui_probe "${dlm_binary_directory}/ak_uiprobe${dlm_suffix}")
    add_custom_target(ak_uiprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/uiprobe/dlm/uiprobe.dlm" -o "${ui_probe}"
        COMMAND "${ui_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/uiprobe/test_ui.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${dlm_binary_directory}/ak_player${dlm_suffix}"
        BYPRODUCTS "${ui_probe}" "${ui_probe}.c" "${ui_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_uiprobe PROPERTIES FOLDER "Tools")

    set(media_probe "${dlm_binary_directory}/ak_mediaprobe${dlm_suffix}")
    add_custom_target(ak_mediaprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/mediaprobe/dlm/mediaprobe.dlm" -o "${media_probe}"
        COMMAND "${media_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/mediaprobe/test_media.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${dlm_binary_directory}/ak_player${dlm_suffix}"
        BYPRODUCTS "${media_probe}" "${media_probe}.c" "${media_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_mediaprobe PROPERTIES FOLDER "Tools")

    set(ai_probe "${dlm_binary_directory}/ak_aiprobe${dlm_suffix}")
    add_custom_target(ak_aiprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/aiprobe/dlm/aiprobe.dlm" -o "${ai_probe}"
        COMMAND "${ai_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/aiprobe/test_ai.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${dlm_binary_directory}/ak_player${dlm_suffix}"
        BYPRODUCTS "${ai_probe}" "${ai_probe}.c" "${ai_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_aiprobe PROPERTIES FOLDER "Tools")

    set(vfx_probe "${dlm_binary_directory}/ak_vfxprobe${dlm_suffix}")
    add_custom_target(ak_vfxprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/vfxprobe/dlm/vfxprobe.dlm" -o "${vfx_probe}"
        COMMAND "${vfx_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/vfxprobe/test_vfx.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${dlm_binary_directory}/ak_player${dlm_suffix}"
        BYPRODUCTS "${vfx_probe}" "${vfx_probe}.c" "${vfx_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_vfxprobe PROPERTIES FOLDER "Tools")

    set(play_probe "${dlm_binary_directory}/ak_playprobe${dlm_suffix}")
    add_custom_target(ak_playprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/playprobe/dlm/playprobe.dlm" -o "${play_probe}"
        COMMAND "${play_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/playprobe/test_play.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${dlm_binary_directory}/ak_player${dlm_suffix}"
            --dlm "${AK_DLM_EXECUTABLE}" --lib "${AK_DLM_LIBRARY}" --probe "${play_probe}"
        BYPRODUCTS "${play_probe}" "${play_probe}.c" "${play_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_playprobe PROPERTIES FOLDER "Tools")

    set(publish_probe "${dlm_binary_directory}/ak_publishprobe${dlm_suffix}")
    add_custom_target(ak_publishprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/publishprobe/dlm/publishprobe.dlm" -o "${publish_probe}"
        COMMAND "${publish_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/publishprobe/test_publish.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${player_binary}"
            --dlm "${AK_DLM_EXECUTABLE}" --lib "${AK_DLM_LIBRARY}"
        BYPRODUCTS "${publish_probe}" "${publish_probe}.c" "${publish_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_publishprobe PROPERTIES FOLDER "Tools")

    set(flow_probe "${dlm_binary_directory}/ak_flowprobe${dlm_suffix}")
    add_custom_target(ak_flowprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/flowprobe/dlm/flowprobe.dlm" -o "${flow_probe}"
        COMMAND "${flow_probe}" "${PROJECT_SOURCE_DIR}/projects/Sandbox/scene.akscene"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/flowprobe/test_flow.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${player_binary}"
            --dlm "${AK_DLM_EXECUTABLE}" --lib "${AK_DLM_LIBRARY}"
        BYPRODUCTS "${flow_probe}" "${flow_probe}.c" "${flow_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_flowprobe PROPERTIES FOLDER "Tools")

    set(profile_probe "${dlm_binary_directory}/ak_profileprobe${dlm_suffix}")
    add_custom_target(ak_profileprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/profileprobe/dlm/profileprobe.dlm" -o "${profile_probe}"
        COMMAND "${profile_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/profileprobe/test_profile.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${player_binary}"
        BYPRODUCTS "${profile_probe}" "${profile_probe}.c" "${profile_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_profileprobe PROPERTIES FOLDER "Tools")

    set(jobs_probe "${dlm_binary_directory}/ak_jobsprobe${dlm_suffix}")
    add_custom_target(ak_jobsprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/jobsprobe/dlm/jobsprobe.dlm" -o "${jobs_probe}"
        COMMAND "${jobs_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/jobsprobe/test_jobs.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${player_binary}"
        BYPRODUCTS "${jobs_probe}" "${jobs_probe}.c" "${jobs_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_jobsprobe PROPERTIES FOLDER "Tools")

    set(gpu_probe "${dlm_binary_directory}/ak_gpuprobe${dlm_suffix}")
    add_custom_target(ak_gpuprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/gpuprobe/dlm/gpuprobe.dlm" -o "${gpu_probe}"
        COMMAND "${gpu_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/gpuprobe/test_gpu.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${player_binary}"
        BYPRODUCTS "${gpu_probe}" "${gpu_probe}.c" "${gpu_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_gpuprobe PROPERTIES FOLDER "Tools")

    set(vt_probe "${dlm_binary_directory}/ak_vtprobe${dlm_suffix}")
    add_custom_target(ak_vtprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/vtprobe/dlm/vtprobe.dlm" -o "${vt_probe}"
        COMMAND "${vt_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/vtprobe/test_vt.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${player_binary}"
        BYPRODUCTS "${vt_probe}" "${vt_probe}.c" "${vt_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_vtprobe PROPERTIES FOLDER "Tools")

    set(shadow_probe "${dlm_binary_directory}/ak_shadowprobe${dlm_suffix}")
    add_custom_target(ak_shadowprobe
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${PROJECT_SOURCE_DIR}/tools/shadowprobe/dlm/shadowprobe.dlm" -o "${shadow_probe}"
        COMMAND "${shadow_probe}"
        COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/tools/shadowprobe/test_shadows.py"
            "${dlm_binary_directory}/ak_editor${dlm_suffix}" "${player_binary}"
        BYPRODUCTS "${shadow_probe}" "${shadow_probe}.c" "${shadow_probe}.h"
        DEPENDS ak_editor ak_player
        VERBATIM
    )
    set_target_properties(ak_shadowprobe PROPERTIES FOLDER "Tools")

    set(AK_GAME_PROJECT "" CACHE PATH "AKPROJECT directory for the standalone ak_game target")
    if(AK_GAME_PROJECT)
        set(AK_GAME_DLL_DIR "" CACHE PATH "Additional private DLLs for ak_game")
        set(game_args --editor "${dlm_binary_directory}/ak_editor${dlm_suffix}" --runtime "${player_binary}"
            --dlm "${AK_DLM_EXECUTABLE}" --lib "${AK_DLM_LIBRARY}")
        if(AK_GAME_DLL_DIR)
            list(APPEND game_args --dll-dir "${AK_GAME_DLL_DIR}")
        endif()
        add_custom_target(ak_game
            COMMAND ${script_python} "${PROJECT_SOURCE_DIR}/scripts/build_game.py" "${AK_GAME_PROJECT}"
                ${game_args} --zip "${AK_GAME_PROJECT}/Build/${CMAKE_SYSTEM_NAME}.zip"
            DEPENDS ak_editor ak_player
            VERBATIM
        )
        set_target_properties(ak_game PROPERTIES FOLDER "Applications")
    endif()
endif()
