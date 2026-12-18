# The same find_or_fetch() call with and without conan.
# test/test_find_or_fetch_conan.sh drives the cases.
cmake_minimum_required(VERSION 3.24)
project(find_or_fetch_conan LANGUAGES NONE)

list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_LIST_DIR}/../../..")
include(findOrFetch)

if(NOT DEFINED EXPECT)
    set(EXPECT FETCHED)
endif()
set(extra_args)
if(CONAN_NAME)
    list(APPEND extra_args CONAN_NAME ${CONAN_NAME})
endif()
if(FETCH_FIRST)
    fetchDependency(TinyDep GIT_REPOSITORY "${FIXTURE_GIT_REPOSITORY}" GIT_TAG v1.0.0)
endif()

set(module_path_before "${CMAKE_MODULE_PATH}")

if(NOT FETCH_ONLY)
    find_or_fetch(TinyDep
        GIT_REPOSITORY "${FIXTURE_GIT_REPOSITORY}"
        GIT_TAG v1.0.0
        FOUND_VAR TINYDEP_IS_FOUND
        RESULT result
        ${extra_args}
    )

    if(NOT result STREQUAL EXPECT)
        message(FATAL_ERROR "expected RESULT ${EXPECT}, got '${result}'")
    endif()
    if(result STREQUAL "CONAN")
        if(NOT TINYDEP_IS_FOUND)
            message(FATAL_ERROR "FOUND_VAR not set")
        endif()
        if(EXISTS "${CMAKE_BINARY_DIR}/_deps/tinydep-src")
            message(FATAL_ERROR "TinyDep was downloaded despite conan")
        endif()
    elseif(result STREQUAL "FETCHED" AND NOT tinydep_SOURCE_DIR)
        message(FATAL_ERROR "tinydep_SOURCE_DIR not re-exported")
    endif()
endif()
if(NOT CMAKE_MODULE_PATH STREQUAL module_path_before AND NOT result STREQUAL "CONAN")
    message(FATAL_ERROR "CMAKE_MODULE_PATH changed: ${CMAKE_MODULE_PATH}")
endif()
