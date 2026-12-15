function(mechat_check_compiler)
    if(WIN32)
        string(TOLOWER "${CMAKE_CXX_COMPILER_ARCHITECTURE_ID}" architecture)
        if(NOT CMAKE_HOST_WIN32 OR NOT CMAKE_CXX_COMPILER_ID STREQUAL "MSVC" OR
           MSVC_VERSION LESS 1930 OR MSVC_VERSION GREATER_EQUAL 1950 OR NOT architecture STREQUAL "x64")
            message(FATAL_ERROR "Windows requires MSVC 2022 (v143) x64. Select the Visual Studio 2022 x64 toolchain and a fresh windows-* preset.")
        endif()
        if(NOT CMAKE_GENERATOR STREQUAL "Ninja" OR NOT CMAKE_BUILD_TYPE MATCHES "^(Debug|Release)$")
            message(FATAL_ERROR "Windows requires Ninja and a Debug or Release build. Use a windows-* preset.")
        endif()
        if(NOT CMAKE_MSVC_RUNTIME_LIBRARY STREQUAL "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
            message(FATAL_ERROR "Windows builds must use /MDd (Debug) and /MD (Release) to match vcpkg x64-windows.")
        endif()
        if(NOT "$ENV{VCToolsInstallDir}" STREQUAL "")
            mechat_check_prefix("MSVC cl.exe" "$ENV{VCToolsInstallDir}" "${CMAKE_CXX_COMPILER}")
        endif()
    elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND NOT CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
        message(FATAL_ERROR "The supported Linux compiler is GCC.")
    endif()
endfunction()

function(mechat_cxx_target target)
    target_compile_features(${target} PRIVATE cxx_std_17)
    set_target_properties(${target} PROPERTIES CXX_EXTENSIONS OFF)
    target_compile_options(${target} PRIVATE "$<$<CXX_COMPILER_ID:MSVC>:/utf-8;/Zc:__cplusplus;/permissive-;/FS>")
endfunction()

# Check the Qt SDK's selected import library and PE machine type before linking.
function(mechat_check_qt_abi)
    if("Qt6::Core" IN_LIST ARGN)
        message(STATUS "meChat Qt6 ${Qt6_VERSION}: ${Qt6_DIR}")
    else()
        message(STATUS "meChat Qt5 ${Qt5_VERSION}: ${Qt5_DIR}")
    endif()
    if(NOT WIN32)
        return()
    endif()
    string(TOUPPER "${CMAKE_BUILD_TYPE}" config)
    get_filename_component(compiler_bin "${CMAKE_CXX_COMPILER}" DIRECTORY)
    find_program(dumpbin NAMES dumpbin HINTS "${compiler_bin}" REQUIRED NO_CACHE)
    foreach(target IN LISTS ARGN)
        get_target_property(library ${target} "IMPORTED_IMPLIB_${config}")
        get_target_property(dll ${target} "IMPORTED_LOCATION_${config}")
        if(NOT library MATCHES "\\.[Ll][Ii][Bb]$" OR NOT EXISTS "${library}" OR NOT EXISTS "${dll}")
            message(FATAL_ERROR "${target} requires a shared MSVC x64 Qt SDK with ${CMAKE_BUILD_TYPE} binaries.")
        endif()
        get_filename_component(bin "${dll}" DIRECTORY)
        get_filename_component(sdk "${bin}" DIRECTORY)
        mechat_check_prefix("${target} import library" "${sdk}/lib" "${library}")
        file(REAL_PATH "${bin}" bin)
        string(TOLOWER "${bin}" bin)
        if(DEFINED sdk_bin AND NOT bin STREQUAL sdk_bin)
            message(FATAL_ERROR "${target} is outside the Qt SDK bin directory ${sdk_bin}. Select a single Qt SDK.")
        endif()
        set(sdk_bin "${bin}")
        execute_process(COMMAND "${dumpbin}" /headers "${dll}" RESULT_VARIABLE result OUTPUT_VARIABLE headers)
        if(NOT result STREQUAL "0" OR NOT headers MATCHES "8664 machine")
            message(FATAL_ERROR "${dll} is not an x64 Qt DLL.")
        endif()
    endforeach()
endfunction()

# Stage the SDK runtime used by IDE launches. Release packaging also resolves
# the native imports of the EXE and its plugins.
function(mechat_stage_windows_qt target qt_core)
    if(NOT WIN32)
        return()
    endif()
    set(bin "$<TARGET_FILE_DIR:${target}>")
    set(sdk_plugins "$<TARGET_FILE_DIR:${qt_core}>/../plugins")
    set(suffix "$<$<CONFIG:Debug>:d>")
    add_custom_command(TARGET ${target} POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different $<TARGET_RUNTIME_DLLS:${target}> "${bin}"
        COMMAND ${CMAKE_COMMAND} -E make_directory "${bin}/sqldrivers"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${sdk_plugins}/sqldrivers/qsqlite${suffix}.dll" "${bin}/sqldrivers/"
        COMMAND_EXPAND_LISTS VERBATIM
    )
    if(target STREQUAL "meChatClient")
        add_custom_command(TARGET ${target} POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E make_directory "${bin}/platforms"
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                    "${sdk_plugins}/platforms/qwindows${suffix}.dll" "${bin}/platforms/"
            VERBATIM
        )
    endif()
endfunction()
