# A small project without any findings. test/test_behaviour.sh copies it, breaks one
# thing at a time and runs the checks. CMakeItSo is in the directory cmake of each copy,
# as in most projects.
cmake_minimum_required(VERSION 3.24)
project(behaviour LANGUAGES C CXX)

set(CMAKE_C_STANDARD 17)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")
include(sanitizers)
include(staticAnalysis)
add_sanitized_build_type()

file(GLOB SOURCES CONFIGURE_DEPENDS src/*.c src/*.cpp)
add_library(kit ${SOURCES})
target_include_directories(kit PUBLIC include PRIVATE src)
target_compile_options(kit PRIVATE -Wall -Wextra)

enable_testing()
file(GLOB TEST_SOURCES CONFIGURE_DEPENDS test/*.c test/*.cpp)
add_executable(kit_test ${TEST_SOURCES})
target_link_libraries(kit_test PRIVATE kit)
target_compile_options(kit_test PRIVATE -Wall -Wextra)
add_test(NAME kit_test COMMAND kit_test)

add_static_analysis(
    SOURCE_DIRS include src
    FULL_SOURCE_DIRS test
    FLAWFINDER_DIRS include src)
