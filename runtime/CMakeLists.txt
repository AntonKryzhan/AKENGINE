find_program(AK_DLM_EXECUTABLE NAMES dlm
    HINTS "${PROJECT_SOURCE_DIR}/../DLM/target/release" "${PROJECT_SOURCE_DIR}/../DLM/DLM-OUT/bin"
    REQUIRED
)

get_filename_component(dlm_bin_dir "${AK_DLM_EXECUTABLE}" DIRECTORY)
find_path(AK_DLM_LIBRARY NAMES std/native_os.dlm
    HINTS "${dlm_bin_dir}/../lib" "${dlm_bin_dir}/../../lib" "${PROJECT_SOURCE_DIR}/../DLM/lib"
    REQUIRED
)
set(AK_DLM_CC "" CACHE FILEPATH "C compiler for DLM native executables")
set(dlm_command "${AK_DLM_EXECUTABLE}")
set(dlm_compiler_dep "")
if(AK_DLM_CC)
    set(dlm_command "${CMAKE_COMMAND}" -E env "CC=${AK_DLM_CC}" "${AK_DLM_EXECUTABLE}")
    set(dlm_compiler_dep "${AK_DLM_CC}")
endif()

set(dlm_modules "${PROJECT_SOURCE_DIR}/engine/dlm")
set(dlm_player "${CMAKE_CURRENT_SOURCE_DIR}/dlm/player.dlm")
set(player_directory "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}")
if(CMAKE_CONFIGURATION_TYPES)
    string(APPEND player_directory "/$<CONFIG>")
endif()
set(player_name ak_player)
if(WIN32)
    string(APPEND player_name ".exe")
endif()
set(player_binary "${player_directory}/${player_name}")
set(sandbox_scene "${PROJECT_SOURCE_DIR}/projects/Sandbox/scene.akscene")
set(runtime_scene "${player_directory}/projects/Sandbox/scene.akscene")

add_custom_command(
    OUTPUT "${player_binary}" "${runtime_scene}"
    BYPRODUCTS "${player_binary}.c" "${player_binary}.h"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${player_directory}/projects/Sandbox"
    COMMAND ${dlm_command} build --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
        --target executable "${dlm_player}" -o "${player_binary}"
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${sandbox_scene}" "${runtime_scene}"
    DEPENDS "${AK_DLM_EXECUTABLE}" ${dlm_compiler_dep} "${AK_DLM_LIBRARY}/std/native_os.dlm"
        "${dlm_player}" "${sandbox_scene}"
        "${dlm_modules}/ak/clock.dlm" "${dlm_modules}/ak/ecs.dlm" "${dlm_modules}/ak/geometry.dlm"
        "${dlm_modules}/ak/mesh.dlm" "${dlm_modules}/ak/numerics.dlm" "${dlm_modules}/ak/raster.dlm"
        "${dlm_modules}/ak/scene.dlm" "${dlm_modules}/ak/text.dlm" "${dlm_modules}/ak/transform.dlm"
        "${dlm_modules}/ak/visibility.dlm" "${dlm_modules}/ak/world.dlm"
    VERBATIM
)

add_custom_target(ak_player ALL DEPENDS "${player_binary}" "${runtime_scene}")

set_target_properties(ak_player PROPERTIES FOLDER "Applications")
