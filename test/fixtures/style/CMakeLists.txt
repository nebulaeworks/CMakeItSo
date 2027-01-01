# A small project in the recommended style. test/test_style.sh copies it, changes one
# thing at a time and configures it. CMakeItSo is in the directory cmake of each copy, as
# in most projects.
cmake_minimum_required(VERSION 3.24)
project(style LANGUAGES C CXX)

set(CMAKE_C_STANDARD 17)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")
include(sanitizers)
include(staticAnalysis)
add_sanitized_build_type()
include(style)
include(style_policies.cmake)

file(GLOB SOURCES CONFIGURE_DEPENDS src/*.c src/*.cpp)
add_library(kit ${SOURCES})
target_include_directories(kit PUBLIC include PRIVATE src)

enable_testing()
file(GLOB TEST_SOURCES CONFIGURE_DEPENDS test/*.c test/*.cpp)
add_executable(kit_test ${TEST_SOURCES})
target_link_libraries(kit_test PRIVATE kit)
add_test(NAME kit_test COMMAND kit_test)

add_static_analysis(
    SOURCE_DIRS include src
    FULL_SOURCE_DIRS test)
