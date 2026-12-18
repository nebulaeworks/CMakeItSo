# Calls _find_or_fetch_try_conan() directly. test/test_conan_helper.sh drives
# the cases; with no arguments CMAKE_BUILD_TYPE is empty, so conan is skipped.
cmake_minimum_required(VERSION 3.24)
project(conan_helper LANGUAGES NONE)

list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_LIST_DIR}/../../..")
include(findOrFetch)

if(NOT DEFINED EXPECT)
    set(EXPECT FALSE)
endif()
if(NOT DEFINED TAG)
    set(TAG v1.0.0)
endif()
if(FAKE_GNU)
    set(CMAKE_CXX_COMPILER_ID GNU)
    set(CMAKE_CXX_COMPILER_VERSION 13.2.1)
endif()
# As left behind by an earlier configure that did use conan.
if(STALE_DIR)
    set(TinyDep_DIR "${CMAKE_BINARY_DIR}/_conan/tinydep" CACHE PATH "")
endif()

set(extra_args)
if(CONAN_NAME)
    list(APPEND extra_args CONAN_NAME ${CONAN_NAME})
endif()
if(VERSION)
    list(APPEND extra_args FIND_PACKAGE_VERSION ${VERSION})
endif()

_find_or_fetch_try_conan(TinyDep GIT_TAG ${TAG} RESULT result ${extra_args})

if(NOT result STREQUAL EXPECT)
    message(FATAL_ERROR "expected result ${EXPECT}, got '${result}'")
endif()
if(result AND NOT TinyDep_FOUND)
    message(FATAL_ERROR "TinyDep_FOUND not set in the caller's scope")
endif()
if(STALE_DIR AND DEFINED CACHE{TinyDep_DIR})
    message(FATAL_ERROR "stale TinyDep_DIR left in the cache")
endif()
