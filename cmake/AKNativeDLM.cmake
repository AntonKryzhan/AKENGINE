find_program(AK_DLM_EXECUTABLE NAMES dlm
    HINTS ENV DLM_HOME "$ENV{DLM_HOME}/bin" "${PROJECT_SOURCE_DIR}/../DLM/target/release" "${PROJECT_SOURCE_DIR}/../DLM/DLM-OUT/bin"
    REQUIRED
)

get_filename_component(dlm_bin_dir "${AK_DLM_EXECUTABLE}" DIRECTORY)
find_path(AK_DLM_LIBRARY NAMES std/native_os.dlm std/native_binary.dlm std/json.dlm
    HINTS "$ENV{DLM_HOME}/lib" "${dlm_bin_dir}/../lib" "${dlm_bin_dir}/../../lib" "${PROJECT_SOURCE_DIR}/../DLM/lib"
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
find_package(Python3 3.9 REQUIRED COMPONENTS Interpreter)
option(AK_DLM_SDK_LOCKED "Require the DLM checkout and standard library in scripts/dlm_sdk.json" OFF)
set(dlm_sdk_flags --dlm "${AK_DLM_EXECUTABLE}" --lib "${AK_DLM_LIBRARY}")
if(AK_DLM_SDK_LOCKED)
    list(APPEND dlm_sdk_flags --locked)
endif()
set(dlm_scan_flags "")
if(AK_GAME_DLM)
    if(NOT EXISTS "${AK_GAME_DLM}/game/scripts.dlm")
        message(FATAL_ERROR "AK_GAME_DLM must contain game/scripts.dlm")
    endif()
    file(GLOB_RECURSE project_scripts CONFIGURE_DEPENDS "${AK_GAME_DLM}/*.dlm")
    list(APPEND dlm_build_flags --lib "${AK_GAME_DLM}")
    list(APPEND dlm_scan_flags --project "${AK_GAME_DLM}")
endif()
# Keep the per-target dependency graph in sync with the standalone builder.
function(ak_dlm_dependencies name entry)
    set(checker "${PROJECT_SOURCE_DIR}/scripts/ak_sdk.py")
    set(lock "${PROJECT_SOURCE_DIR}/scripts/dlm_sdk.json")
    set(depfile "${CMAKE_BINARY_DIR}/ak_${name}_dependencies.txt")
    execute_process(
        COMMAND "${Python3_EXECUTABLE}" "${checker}" ${dlm_sdk_flags} ${dlm_scan_flags}
                --entry "${PROJECT_SOURCE_DIR}/${entry}" --dependencies "${depfile}"
        RESULT_VARIABLE status ERROR_VARIABLE reason
    )
    if(NOT status EQUAL 0)
        message(FATAL_ERROR "DLM SDK check failed for ${name}. ${reason}")
    endif()
    file(STRINGS "${depfile}" inputs ENCODING UTF-8)
    list(APPEND inputs "${checker}" "${lock}")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${inputs})
    set(dlm_${name}_inputs ${inputs} PARENT_SCOPE)
endfunction()

if(AK_BUILD_EDITOR AND NOT AK_USE_LEGACY_EDITOR)
    ak_dlm_dependencies(editor editor/dlm/editor.dlm)
endif()
if(AK_BUILD_PLAYER)
    ak_dlm_dependencies(player runtime/dlm/player.dlm)
endif()
if(AK_BUILD_ASSETC)
    ak_dlm_dependencies(assetc tools/assetc/dlm/assetc.dlm)
endif()

if(AK_BUILD_EDITOR AND NOT AK_USE_LEGACY_EDITOR AND AK_BUILD_PLAYER)
    set(AK_WIN64_CC "" CACHE FILEPATH "MinGW-w64 UCRT compiler for the standalone bundle")
    option(AK_WIN64_QA "Include the Play and Workspace probes in the Win64 bundle" OFF)
    set(bundle_flags ${dlm_sdk_flags} --script-project "${PROJECT_SOURCE_DIR}/tools/scriptprobe" --script-probe)
    if(AK_WIN64_QA)
        list(APPEND bundle_flags --qa)
    endif()
    if(AK_WIN64_CC)
        list(APPEND bundle_flags --cc "${AK_WIN64_CC}")
    endif()
    add_custom_target(ak_win64_bundle
        COMMAND "${Python3_EXECUTABLE}" "${PROJECT_SOURCE_DIR}/scripts/build_win64.py"
                ${bundle_flags} --output "${CMAKE_BINARY_DIR}/Win64"
        WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}"
        USES_TERMINAL VERBATIM
    )
    set_target_properties(ak_win64_bundle PROPERTIES FOLDER "Applications")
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
