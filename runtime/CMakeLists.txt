set(dlm_player "${CMAKE_CURRENT_SOURCE_DIR}/dlm/player.dlm")
set(player_binary "${dlm_binary_directory}/ak_player${dlm_suffix}")
set(sandbox_scene "${PROJECT_SOURCE_DIR}/projects/Sandbox/scene.akscene")
set(runtime_scene "${dlm_binary_directory}/projects/Sandbox/scene.akscene")

add_custom_command(
    OUTPUT "${player_binary}" "${runtime_scene}"
    BYPRODUCTS "${player_binary}.c" "${player_binary}.h"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${dlm_binary_directory}/projects/Sandbox"
    COMMAND ${dlm_command} build --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
        --target executable "${dlm_player}" -o "${player_binary}"
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${sandbox_scene}" "${runtime_scene}"
    DEPENDS "${AK_DLM_EXECUTABLE}" ${dlm_compiler_dep} "${AK_DLM_LIBRARY}/std/native_os.dlm"
        "${dlm_player}" "${sandbox_scene}"
        "${dlm_modules}/ak/clock.dlm" "${dlm_modules}/ak/ecs.dlm" "${dlm_modules}/ak/geometry.dlm"
        "${dlm_modules}/ak/mesh.dlm" "${dlm_modules}/ak/numerics.dlm" "${dlm_modules}/ak/raster.dlm"
        "${dlm_modules}/ak/scene.dlm" "${dlm_modules}/ak/text.dlm" "${dlm_modules}/ak/transform.dlm"
        "${dlm_modules}/ak/visibility.dlm" "${dlm_modules}/ak/world.dlm"
        "${dlm_modules}/ak/asset_path.dlm" "${dlm_modules}/ak/pak.dlm"
        "${dlm_modules}/ak/input.dlm"
    VERBATIM
)

add_custom_target(ak_player ALL DEPENDS "${player_binary}" "${runtime_scene}")

set_target_properties(ak_player PROPERTIES FOLDER "Applications")
