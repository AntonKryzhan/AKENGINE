set(dlm_assetc "${CMAKE_CURRENT_SOURCE_DIR}/dlm/assetc.dlm")
set(assetc_binary "${dlm_binary_directory}/ak_assetc${dlm_suffix}")

add_custom_command(
    OUTPUT "${assetc_binary}"
    BYPRODUCTS "${assetc_binary}.c" "${assetc_binary}.h"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${dlm_binary_directory}"
    COMMAND ${dlm_command} build --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
        --target executable "${dlm_assetc}" -o "${assetc_binary}"
    DEPENDS "${AK_DLM_EXECUTABLE}" ${dlm_compiler_dep} "${AK_DLM_LIBRARY}/std/native_os.dlm"
        "${dlm_assetc}" "${dlm_modules}/ak/asset_path.dlm" "${dlm_modules}/ak/assets.dlm"
        "${dlm_modules}/ak/asset_package.dlm" "${dlm_modules}/ak/text.dlm"
    VERBATIM
)

add_custom_target(ak_assetc ALL DEPENDS "${assetc_binary}")

set_target_properties(ak_assetc PROPERTIES FOLDER "Tools")
