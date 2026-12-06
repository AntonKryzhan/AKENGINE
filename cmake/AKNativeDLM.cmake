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
set(dlm_binary_directory "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}")
if(CMAKE_CONFIGURATION_TYPES)
    string(APPEND dlm_binary_directory "/$<CONFIG>")
endif()
set(dlm_suffix "")
if(WIN32)
    set(dlm_suffix ".exe")
endif()
