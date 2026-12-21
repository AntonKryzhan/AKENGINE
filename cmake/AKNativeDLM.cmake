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
set(AK_DLM_CPU "auto" CACHE STRING "DLM CPU profile")
set_property(CACHE AK_DLM_CPU PROPERTY STRINGS auto scalar sse2 avx2 avx512)
option(AK_DLM_LTO "Enable link-time optimization in native DLM builds" OFF)
set(dlm_build_flags --cpu "${AK_DLM_CPU}")
if(AK_DLM_LTO)
    list(APPEND dlm_build_flags --lto)
endif()
set(dlm_command "${AK_DLM_EXECUTABLE}")
set(dlm_compiler_dep "")
if(AK_DLM_CC)
    set(dlm_command "${CMAKE_COMMAND}" -E env "CC=${AK_DLM_CC}" "${AK_DLM_EXECUTABLE}")
    set(dlm_compiler_dep "${AK_DLM_CC}")
endif()

set(dlm_modules "${PROJECT_SOURCE_DIR}/engine/dlm")
set(AK_GAME_DLM "" CACHE PATH "Project DLM root containing game/scripts.dlm")
set(dlm_game_modules
    "${dlm_modules}/ak/jobs.dlm"
    "${dlm_modules}/ak/profile.dlm" "${dlm_modules}/ak/profile_export.dlm" "${dlm_modules}/ak/profile_view.dlm"
    "${dlm_modules}/ak/controls.dlm" "${dlm_modules}/ak/gamepad.dlm" "${dlm_modules}/ak/archive.dlm"
    "${dlm_modules}/ak/vfx.dlm" "${dlm_modules}/ak/vfx_render.dlm"
    "${dlm_modules}/ak/ai_types.dlm" "${dlm_modules}/ak/navmesh.dlm" "${dlm_modules}/ak/pathfinding.dlm"
    "${dlm_modules}/ak/ai_state.dlm" "${dlm_modules}/ak/behavior.dlm" "${dlm_modules}/ak/agents.dlm"
    "${dlm_modules}/ak/media.dlm" "${dlm_modules}/ak/wave.dlm" "${dlm_modules}/ak/sound_device.dlm"
    "${dlm_modules}/ak/mixer.dlm" "${dlm_modules}/ak/timeline.dlm"
    "${dlm_modules}/ak/level_io.dlm" "${dlm_modules}/ak/flow.dlm" "${dlm_modules}/ak/level_overlay.dlm"
    "${dlm_modules}/ak/savegame.dlm" "${dlm_modules}/ak/pause.dlm"
    "${dlm_modules}/ak/widget.dlm" "${dlm_modules}/ak/typing.dlm" "${dlm_modules}/ak/painter.dlm"
    "${dlm_modules}/ak/ui_layout.dlm" "${dlm_modules}/ak/ui_paint.dlm" "${dlm_modules}/ak/ui_events.dlm"
    "${AK_DLM_LIBRARY}/std/native_font.dlm" "${AK_DLM_LIBRARY}/std/native_binary.dlm"
    "${dlm_modules}/ak/hierarchy.dlm" "${dlm_modules}/ak/project.dlm"
    "${dlm_modules}/ak/distribution.dlm" "${dlm_modules}/ak/install_os.dlm" "${dlm_modules}/ak/assets.dlm"
    "${AK_DLM_LIBRARY}/std/native_library.dlm"
    "${dlm_modules}/ak/script_api.dlm" "${dlm_modules}/ak/script_library.dlm"
    "${dlm_modules}/ak/pool.dlm" "${dlm_modules}/ak/body_actions.dlm" "${dlm_modules}/ak/damage.dlm"
    "${dlm_modules}/ak/armory.dlm" "${dlm_modules}/ak/fracture.dlm" "${dlm_modules}/ak/ballistics.dlm"
    "${dlm_modules}/ak/script_host.dlm" "${dlm_modules}/ak/script_runtime.dlm"
    "${dlm_modules}/ak/gameplay.dlm" "${dlm_modules}/game/bindings.dlm" "${dlm_modules}/game/scripts.dlm")
if(AK_GAME_DLM)
    if(NOT EXISTS "${AK_GAME_DLM}/game/scripts.dlm")
        message(FATAL_ERROR "AK_GAME_DLM must contain game/scripts.dlm")
    endif()
    file(GLOB_RECURSE project_scripts CONFIGURE_DEPENDS "${AK_GAME_DLM}/*.dlm")
    list(APPEND dlm_build_flags --lib "${AK_GAME_DLM}")
    list(APPEND dlm_game_modules ${project_scripts})
endif()
set(dlm_binary_directory "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}")
if(CMAKE_CONFIGURATION_TYPES)
    string(APPEND dlm_binary_directory "/$<CONFIG>")
endif()
set(dlm_suffix "")
if(WIN32)
    set(dlm_suffix ".exe")
endif()

if(AK_BUILD_PLAYER OR (AK_BUILD_EDITOR AND NOT AK_USE_LEGACY_EDITOR))
    set(sandbox_dir "${dlm_binary_directory}/projects/Sandbox")
    add_custom_target(ak_sandbox_files
        COMMAND "${CMAKE_COMMAND}" "-Dsource=${PROJECT_SOURCE_DIR}/projects/Sandbox"
            "-Ddestination=${sandbox_dir}" -P "${PROJECT_SOURCE_DIR}/cmake/AKSeedSandbox.cmake"
        VERBATIM
    )
endif()
