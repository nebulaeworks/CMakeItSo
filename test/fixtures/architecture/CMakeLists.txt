# A small project that keeps to its policies. test/test_architecture.sh copies
# it and breaks one thing at a time.
cmake_minimum_required(VERSION 3.24)
project(architecture LANGUAGES C CXX)

set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
list(APPEND CMAKE_MODULE_PATH "${CMAKEITSO_DIR}")
include(architecture)
include("${CMAKE_CURRENT_SOURCE_DIR}/architecture_policies.cmake")

add_library(vendor INTERFACE)
target_include_directories(vendor INTERFACE
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/vendor>")

# Before the subsystems that it depends on, as the order shouldn't matter.
add_subsystem(card
    LIBRARY kit
    PURPOSE "Sets up one card"
    SOURCES card/src/card.c card/src/driver.c
    PUBLIC_HEADERS card/include/kit/card.h
    DEPENDS audio
    PRIVATE_DEPENDS rates vendor)
add_subsystem(audio
    LIBRARY kit
    PURPOSE "Mixes sound"
    SOURCES audio/src/audio.c
    PUBLIC_HEADERS audio/include/kit/audio.h
    DEPENDS wire)
add_subsystem(wire
    LIBRARY kit
    PURPOSE "Turns numbers into bytes"
    SOURCES wire/src/wire.c
    PUBLIC_HEADERS wire/include/kit/wire.h
    SHARED_HEADERS wire/src/frame.h
    INCLUDE_DIRS wire/include wire/src)
add_subsystem(rates
    LIBRARY kit
    PURPOSE "Lists the sample rates"
    PUBLIC_HEADERS rates/include/kit/rates.h)
target_compile_options(kit PRIVATE -Wall -Wextra)
target_compile_definitions(kit PUBLIC KIT_CHANNELS=2)

add_subsystem(panel
    PURPOSE "Shows a card to the user"
    SOURCES panel/src/panel.cpp
    PUBLIC_HEADERS panel/include/panel/panel.hpp
    DEPENDS kit)

add_executable(app app/main.cpp)
target_link_libraries(app PRIVATE panel kit)
