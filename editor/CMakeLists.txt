if(NOT AK_USE_LEGACY_EDITOR)
    set(dlm_editor "${CMAKE_CURRENT_SOURCE_DIR}/dlm/editor.dlm")
    set(editor_binary "${dlm_binary_directory}/ak_editor${dlm_suffix}")
    file(GLOB editor_modules CONFIGURE_DEPENDS "${dlm_modules}/ak/editor/*.dlm")
    file(GLOB profiler_vulkan_modules CONFIGURE_DEPENDS "${dlm_modules}/ak/vk_*.dlm")
    add_custom_command(
        OUTPUT "${editor_binary}"
        BYPRODUCTS "${editor_binary}.c" "${editor_binary}.h"
        COMMAND "${CMAKE_COMMAND}" -E make_directory "${dlm_binary_directory}"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${PROJECT_SOURCE_DIR}/assets/TexGen.aktlib" "${dlm_binary_directory}/TexGen.aktlib"
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${dlm_editor}" -o "${editor_binary}"
        DEPENDS "${PROJECT_SOURCE_DIR}/assets/TexGen.aktlib" "${AK_DLM_EXECUTABLE}" ${dlm_compiler_dep} "${dlm_editor}" ${editor_modules} ${profiler_vulkan_modules}
            "${AK_DLM_LIBRARY}/std/native_os.dlm" "${AK_DLM_LIBRARY}/std/native_font.dlm"
            "${AK_DLM_LIBRARY}/std/native_binary.dlm"
            "${dlm_modules}/ak/asset_package.dlm" "${dlm_modules}/ak/assets.dlm" "${dlm_modules}/ak/ecs.dlm" "${dlm_modules}/ak/geometry.dlm"
            "${dlm_modules}/ak/afe.dlm" "${dlm_modules}/ak/canvas.dlm" "${dlm_modules}/ak/mesh.dlm" "${dlm_modules}/ak/mesh_opt.dlm" "${dlm_modules}/ak/numerics.dlm" "${dlm_modules}/ak/raster.dlm"
            "${dlm_modules}/ak/scene.dlm" "${dlm_modules}/ak/text.dlm" "${dlm_modules}/ak/transform.dlm"
            "${dlm_modules}/ak/visibility.dlm" "${dlm_modules}/ak/world.dlm"
            "${dlm_modules}/ak/asset_path.dlm" "${dlm_modules}/ak/pak.dlm"
            "${dlm_modules}/ak/input.dlm" "${dlm_modules}/ak/clock.dlm" "${dlm_modules}/ak/settings.dlm"
            "${dlm_modules}/ak/physics.dlm" "${dlm_modules}/ak/physics_collision.dlm"
            "${dlm_modules}/ak/animation.dlm" "${dlm_modules}/ak/motion.dlm" "${dlm_modules}/ak/effects.dlm" "${dlm_modules}/ak/shader_graph.dlm" "${dlm_modules}/ak/terrain.dlm" "${dlm_modules}/ak/atmosphere.dlm" "${dlm_modules}/ak/post.dlm"
            "${dlm_modules}/ak/film.dlm" "${dlm_modules}/ak/akari.dlm" "${dlm_modules}/ak/akari_weights.dlm" "${dlm_modules}/ak/akari_world.dlm" "${AK_DLM_LIBRARY}/std/json.dlm"
            "${dlm_modules}/ak/gltf.dlm" "${dlm_modules}/ak/gltf_data.dlm" "${dlm_modules}/ak/gltf_access.dlm"
            "${dlm_modules}/ak/gltf_rig.dlm" "${dlm_modules}/ak/gltf_morph.dlm" "${dlm_modules}/ak/gltf_material.dlm"
            "${dlm_modules}/ak/character.dlm" "${dlm_modules}/ak/simulation.dlm" ${dlm_game_modules}
            "${dlm_modules}/ak/memory.dlm" "${dlm_modules}/ak/resources.dlm"
            "${dlm_modules}/ak/level_runtime.dlm" "${dlm_modules}/ak/mesh_lod.dlm" "${dlm_modules}/ak/stream_io.dlm"
            "${dlm_modules}/ak/streaming.dlm" "${dlm_modules}/ak/residency.dlm" "${dlm_modules}/ak/world_partition.dlm"
            "${dlm_modules}/ak/asset_source.dlm" "${dlm_modules}/ak/asset_render.dlm"
            "${dlm_modules}/ak/import_text.dlm" "${dlm_modules}/ak/obj.dlm" "${dlm_modules}/ak/material.dlm"
            "${dlm_modules}/ak/image.dlm" "${dlm_modules}/ak/image_deflate.dlm" "${dlm_modules}/ak/image_png.dlm"
            "${dlm_modules}/ak/texture.dlm"
        VERBATIM
    )
    add_custom_target(ak_editor ALL DEPENDS "${editor_binary}")
    add_dependencies(ak_editor ak_sandbox_files)
    set_target_properties(ak_editor PROPERTIES FOLDER "Applications")
    return()
endif()

add_executable(ak_editor
    src/main.cpp
)

target_link_libraries(ak_editor
    PRIVATE
        AK::Core
        AK::Filesystem
        AK::Settings
        AK::Serialization
        AK::Platform
        AK::ECS
        AK::Scene
        AK::Math
        AK::Assets
        AK::Package
        AK::VFS
        AK::Streaming
        AK::Resources
        AK::Memory
        AK::Diagnostics
        AK::Jobs
        AK::Render
        AK::Visibility
        AK::WorldPartition
        AK::WorldTopology
        AK::Gravity
        AK::Terrain
        AK::Spline
        AK::CSG
        AK::Texture
        AK::NTC
        AK::Input
        AK::Commands
        AK::EditorUI
)

set_target_properties(ak_editor PROPERTIES FOLDER "Applications")
