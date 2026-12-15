include_guard(GLOBAL)

option(MECHAT_VCPKG_AUTO_BOOTSTRAP "Allow downloading and bootstrapping project-local vcpkg" ON)

function(mechat_configure_vcpkg)
    if(DEFINED MECHAT_CONFIGURED_VCPKG AND
       ((MECHAT_CONFIGURED_VCPKG AND NOT MECHAT_USE_VCPKG) OR
        (NOT MECHAT_CONFIGURED_VCPKG AND MECHAT_USE_VCPKG)))
        message(FATAL_ERROR "Switch dependency modes in a new build directory.")
    endif()
    set(MECHAT_CONFIGURED_VCPKG "${MECHAT_USE_VCPKG}" CACHE INTERNAL "Configured dependency mode")
    if(NOT MECHAT_USE_VCPKG)
        set(VCPKG_MANIFEST_INSTALL OFF CACHE BOOL "Disable automatic vcpkg install in system mode")
        return()
    endif()
    if(NOT DEFINED VCPKG_MANIFEST_DIR)
        set(VCPKG_MANIFEST_DIR "${CMAKE_SOURCE_DIR}" CACHE PATH "meChat vcpkg manifest")
    endif()

    if(NOT DEFINED ENV{VCPKG_BINARY_SOURCES})
        set(cache_dir "${CMAKE_SOURCE_DIR}/.deps/binary-cache")
        file(MAKE_DIRECTORY "${cache_dir}")
        set(ENV{VCPKG_BINARY_SOURCES} "clear;files,${cache_dir},readwrite")
    endif()

    # Keep the dependency compiler in the same Visual Studio installation as
    # the active developer environment, even if an older shell set a different VS.
    if(CMAKE_HOST_WIN32 AND NOT "$ENV{VSINSTALLDIR}" STREQUAL "")
        file(TO_CMAKE_PATH "$ENV{VSINSTALLDIR}" visual_studio)
        cmake_path(NORMAL_PATH visual_studio)
        string(REGEX REPLACE "/$" "" visual_studio "${visual_studio}")
        set(ENV{VCPKG_VISUAL_STUDIO_PATH} "${visual_studio}")
    endif()

    if(NOT CMAKE_HOST_WIN32 AND (CMAKE_TOOLCHAIN_FILE OR NOT "$ENV{CMAKE_TOOLCHAIN_FILE}" STREQUAL ""))
        return()
    endif()

    set(local_root "${CMAKE_SOURCE_DIR}/.deps/vcpkg")
    if(VCPKG_ROOT)
        file(TO_CMAKE_PATH "${VCPKG_ROOT}" vcpkg_root)
    elseif(NOT CMAKE_HOST_WIN32 AND NOT "$ENV{VCPKG_ROOT}" STREQUAL "")
        set(vcpkg_root "$ENV{VCPKG_ROOT}")
    else()
        set(vcpkg_root "${local_root}")
    endif()
    cmake_path(ABSOLUTE_PATH vcpkg_root BASE_DIRECTORY "${CMAKE_SOURCE_DIR}" NORMALIZE)
    set(toolchain "${vcpkg_root}/scripts/buildsystems/vcpkg.cmake")
    if(CMAKE_HOST_WIN32)
        # vcvars injects the VS bundle even on a new machine.
        if((CMAKE_TOOLCHAIN_FILE AND NOT CMAKE_TOOLCHAIN_FILE STREQUAL toolchain) OR
           (Z_VCPKG_ROOT_DIR AND NOT Z_VCPKG_ROOT_DIR STREQUAL vcpkg_root))
            message(FATAL_ERROR "Expected ${toolchain}. Clear toolchain overrides and reset the CMake cache.")
        endif()
        set(ENV{VCPKG_ROOT} "${vcpkg_root}")
        set(vcpkg_executable "${vcpkg_root}/vcpkg.exe")
    else()
        set(vcpkg_executable "${vcpkg_root}/vcpkg")
    endif()

    if(CMAKE_HOST_WIN32 OR NOT EXISTS "${toolchain}")
        find_package(Git REQUIRED)
        file(READ "${CMAKE_SOURCE_DIR}/vcpkg.json" manifest)
        string(JSON baseline GET "${manifest}" builtin-baseline)
    endif()

    if(NOT EXISTS "${toolchain}" OR NOT EXISTS "${vcpkg_executable}")
        if(NOT vcpkg_root STREQUAL local_root OR NOT MECHAT_VCPKG_AUTO_BOOTSTRAP)
            message(FATAL_ERROR
                "vcpkg is not bootstrapped in ${vcpkg_root}. Bootstrap that checkout, point "
                "VCPKG_ROOT to the pinned checkout. To enable automatic setup, unset VCPKG_ROOT and set "
                "MECHAT_VCPKG_AUTO_BOOTSTRAP=ON.")
        endif()

        file(LOCK "${CMAKE_SOURCE_DIR}/.deps/vcpkg-bootstrap.lock" GUARD FUNCTION TIMEOUT 180)
        if(NOT EXISTS "${toolchain}")
            set(staging "${local_root}-bootstrap")
            if(EXISTS "${staging}" OR EXISTS "${local_root}")
                message(FATAL_ERROR
                    "Incomplete checkout at ${staging} or ${local_root}. Move it aside, "
                    "then reconfigure, or provide an existing VCPKG_ROOT.")
            endif()
            message(STATUS "Fetching vcpkg ${baseline} into ${local_root}")
            execute_process(COMMAND "${GIT_EXECUTABLE}" init "${staging}" RESULT_VARIABLE result)
            if(result STREQUAL "0")
                execute_process(
                    COMMAND "${GIT_EXECUTABLE}" -C "${staging}" fetch --depth=1
                            https://github.com/microsoft/vcpkg.git "${baseline}"
                    RESULT_VARIABLE result
                )
            endif()
            if(result STREQUAL "0")
                execute_process(
                    COMMAND "${GIT_EXECUTABLE}" -C "${staging}" checkout --detach "${baseline}"
                    RESULT_VARIABLE result
                )
            endif()
            if(NOT result STREQUAL "0")
                message(FATAL_ERROR "vcpkg checkout failed. Check GitHub access, move aside ${staging} and retry, or set VCPKG_ROOT to a bootstrapped checkout.")
            endif()
            file(RENAME "${staging}" "${local_root}")
        endif()
        if(NOT EXISTS "${vcpkg_executable}")
            if(CMAKE_HOST_WIN32)
                set(bootstrap cmd.exe /d /c bootstrap-vcpkg.bat)
            else()
                set(bootstrap bash ./bootstrap-vcpkg.sh)
            endif()
            execute_process(COMMAND ${bootstrap} -disableMetrics WORKING_DIRECTORY "${vcpkg_root}"
                            RESULT_VARIABLE result)
            if(NOT result STREQUAL "0" OR NOT EXISTS "${vcpkg_executable}")
                message(FATAL_ERROR "vcpkg bootstrap failed in ${vcpkg_root}. Check the output above and access to GitHub release assets, or set VCPKG_ROOT to a bootstrapped checkout.")
            endif()
        endif()
    endif()

    if(CMAKE_HOST_WIN32)
        execute_process(COMMAND "${GIT_EXECUTABLE}" -C "${vcpkg_root}" rev-parse HEAD
                        OUTPUT_VARIABLE revision OUTPUT_STRIP_TRAILING_WHITESPACE
                        RESULT_VARIABLE result ERROR_QUIET)
        if(NOT result STREQUAL "0" OR NOT revision STREQUAL baseline)
            message(FATAL_ERROR "Expected vcpkg ${baseline} in ${vcpkg_root}. Clear VCPKG_ROOT overrides or move the mismatched checkout aside and reload.")
        endif()
        execute_process(COMMAND "${vcpkg_executable}" version OUTPUT_VARIABLE tool_version
                        COMMAND_ERROR_IS_FATAL ANY)
        string(REGEX MATCH "[0-9]+-[0-9]+-[0-9]+" tool_version "${tool_version}")
        file(STRINGS "${vcpkg_root}/scripts/vcpkg-tool-metadata.txt" release REGEX "^VCPKG_TOOL_RELEASE_TAG=")
        if(NOT release STREQUAL "VCPKG_TOOL_RELEASE_TAG=${tool_version}" OR NOT tool_version)
            message(FATAL_ERROR "Unexpected vcpkg.exe version ${tool_version}. Re-run bootstrap-vcpkg.bat in ${vcpkg_root}.")
        endif()
        message(STATUS "meChat vcpkg ${tool_version}: ${vcpkg_executable} (baseline ${revision})")
    endif()
    set(CMAKE_TOOLCHAIN_FILE "${toolchain}" CACHE FILEPATH "vcpkg toolchain" FORCE)
endfunction()
