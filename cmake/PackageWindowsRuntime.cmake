cmake_minimum_required(VERSION 3.24)
set(CMAKE_GET_RUNTIME_DEPENDENCIES_PLATFORM windows+pe)
set(CMAKE_GET_RUNTIME_DEPENDENCIES_TOOL dumpbin)
set(CMAKE_GET_RUNTIME_DEPENDENCIES_COMMAND "${MECHAT_DUMPBIN}")

file(GET_RUNTIME_DEPENDENCIES
    EXECUTABLES "${MECHAT_EXECUTABLE}"
    MODULES ${MECHAT_PLUGINS}
    DIRECTORIES "${MECHAT_DESTINATION}" "${MECHAT_BUILD_BIN}" "${MECHAT_QT_BIN}"
    PRE_EXCLUDE_REGEXES "^api-ms-" "^ext-ms-"
    POST_EXCLUDE_REGEXES "[/\\\\][Ww][Ii][Nn][Dd][Oo][Ww][Ss][/\\\\]([Ss][Yy][Ss][Tt][Ee][Mm]32|[Ss][Yy][Ss][Ww][Oo][Ww]64)[/\\\\]"
    RESOLVED_DEPENDENCIES_VAR resolved
    UNRESOLVED_DEPENDENCIES_VAR unresolved
    CONFLICTING_DEPENDENCIES_PREFIX conflicts
)

if(unresolved)
    message(FATAL_ERROR "Unresolved dependencies: ${unresolved}")
endif()

# The build tree already holds a staged copy of every Qt DLL the target links
# (see mechat_stage_windows_qt), so a Qt library is normally found in both the
# build bin directory and the SDK bin directory. Identical copies are expected
# and safe to package once; only copies that differ in content are an error.
foreach(name IN LISTS conflicts_FILENAMES)
    set(candidates ${conflicts_${name}})
    list(GET candidates 0 reference)
    file(SHA256 "${reference}" reference_hash)
    foreach(candidate IN LISTS candidates)
        file(SHA256 "${candidate}" candidate_hash)
        if(NOT candidate_hash STREQUAL reference_hash)
            message(FATAL_ERROR "Conflicting copies of ${name} differ in content: ${candidates}")
        endif()
    endforeach()
    set(chosen "${reference}")
    foreach(candidate IN LISTS candidates)
        string(FIND "${candidate}" "${MECHAT_QT_BIN}/" sdk_prefix)
        if(sdk_prefix EQUAL 0)
            set(chosen "${candidate}")
        endif()
    endforeach()
    list(APPEND resolved "${chosen}")
endforeach()

foreach(dll IN LISTS resolved)
    get_filename_component(name "${dll}" NAME)
    string(TOLOWER "${name}" lower)
    if(lower MATCHES "^(ucrtbased|msvcp[0-9]+d|vcruntime[0-9]+(_[0-9]+)?d)\\.dll$")
        message(FATAL_ERROR "Unexpected debug CRT in the release package: ${dll}")
    endif()
    if(NOT EXISTS "${MECHAT_DESTINATION}/${name}")
        file(COPY "${dll}" DESTINATION "${MECHAT_DESTINATION}")
    endif()
endforeach()