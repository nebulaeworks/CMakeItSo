# With no system package installed, find_or_fetch() fetches.
cmake_minimum_required(VERSION 3.24)
project(baseline LANGUAGES NONE)

list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_LIST_DIR}/../../..")
include(findOrFetch)

find_or_fetch(TinyDep
    GIT_REPOSITORY "${FIXTURE_GIT_REPOSITORY}"
    GIT_TAG v1.0.0
    RESULT result
)

if(NOT result STREQUAL "FETCHED")
    message(FATAL_ERROR "expected RESULT FETCHED, got '${result}'")
endif()
