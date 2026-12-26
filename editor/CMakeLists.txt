if(NOT AK_USE_LEGACY_EDITOR)
    set(dlm_editor "${CMAKE_CURRENT_SOURCE_DIR}/dlm/editor.dlm")
    set(editor_binary "${dlm_binary_directory}/ak_editor${dlm_suffix}")
    add_custom_command(
        OUTPUT "${editor_binary}"
        BYPRODUCTS "${editor_binary}.c" "${editor_binary}.h"
        COMMAND "${CMAKE_COMMAND}" -E make_directory "${dlm_binary_directory}"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${PROJECT_SOURCE_DIR}/assets/TexGen.aktlib" "${dlm_binary_directory}/TexGen.aktlib"
        COMMAND ${dlm_command} build ${dlm_build_flags} --allow-unsafe --lib "${dlm_modules}" --lib "${AK_DLM_LIBRARY}"
            --target executable "${dlm_editor}" -o "${editor_binary}"
        DEPENDS "${AK_DLM_EXECUTABLE}" ${dlm_compiler_dep} ${dlm_editor_inputs} ${project_scripts}
            "${PROJECT_SOURCE_DIR}/assets/TexGen.aktlib"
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
