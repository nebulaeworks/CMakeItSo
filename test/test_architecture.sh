#!/usr/bin/env bash
# Copies the architecture fixture, breaks one thing in each copy, and checks
# whether configuring and building it fails and with which messages.
#
# usage: test/test_architecture.sh [<part of a case's name>]
#
# Runs every case with Ninja and with Makefiles, several at the same time.
set -uo pipefail

test_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
suite=architecture
fixture=$test_dir/fixtures/architecture
only=${1:-}
closing="DO NOT IGNORE WARNINGS: Either fix or suppress them but YOU MUST JUSTIFY YOUR CHOICE"
. "$test_dir/harness.sh"

# For the changes that the cases make.
policy() { last architecture_policies.cmake "$1"; }
build() { cmake --build build --parallel 2; }
configure() {
    eval "cmake -G '$generator' -S . -B build -DCMAKEITSO_DIR='${test_dir%/*}' $args"
}
run_steps() {
    if ! configure; then
        result=configure
    elif ! build; then
        result=build
    fi
}

# ---- Projects that keep to their policies ------------------------------------

check "keeps to the policies" pass "" "true" \
    "!warning" "!error:" "!$closing"
check "runs" pass "" \
    'configure && build && ./build/app | grep -qx 4' "!error:"
check "Clang" pass "$clang_args" "true" "!error:"
check "shared library" pass "-DBUILD_SHARED_LIBS=ON" "true" "!error:"
check "another launcher" pass "-DCMAKE_C_COMPILER_LAUNCHER='env;-u;NOTHING'" \
    "true" "!error:"
check "odd compiler arguments" pass "" \
    'printf "%s\n" "target_compile_definitions(kit PRIVATE \"ODD=\\\"a b [ \\\\\\\$ \\\"\")" >> CMakeLists.txt' \
    "!error:"
check "a stricter policy needs no reason" pass "" \
    'policy "arch_policy(SUBSYSTEM audio MAX_DEPENDENCIES 1 FAIL)"' "!error:"

check "a program that uses one subsystem" pass "" \
    'printf "%s\n" "int audio_mix(int, int);" "int main(void) { return audio_mix(0, 1); }" > one.c &&
     printf "%s\n" "add_executable(one one.c)" "target_link_libraries(one PRIVATE audio)" >> CMakeLists.txt' \
    "!error:"
check "installing the library" pass "" \
    'printf "%s\n" "install(TARGETS kit vendor EXPORT kit FILE_SET HEADERS)" \
        "install(EXPORT kit DESTINATION lib/cmake/kit)" >> CMakeLists.txt &&
     configure && build && cmake --install build --prefix installed &&
     test -f installed/include/kit/wire.h && test ! -e installed/include/frame.h' \
    "!error:"
check "a header that the build makes" pass "" \
    "echo 'add_custom_command(OUTPUT \${CMAKE_BINARY_DIR}/made/kit/made.h
    COMMAND \${CMAKE_COMMAND} -E sleep 1
    COMMAND \${CMAKE_COMMAND} -E make_directory \${CMAKE_BINARY_DIR}/made/kit
    COMMAND \${CMAKE_COMMAND} -E touch \${CMAKE_BINARY_DIR}/made/kit/made.h)
add_subsystem(made LIBRARY kit PURPOSE \"Is generated\" SOURCES made/made.c
    PUBLIC_HEADERS \${CMAKE_BINARY_DIR}/made/kit/made.h INCLUDE_DIRS \${CMAKE_BINARY_DIR}/made)
target_sources(made PRIVATE \${CMAKE_BINARY_DIR}/made/kit/made.h)' >> CMakeLists.txt &&
     mkdir made && echo 'int made;' > made/made.c && first audio/src/audio.c '#include \"kit/made.h\"' &&
     replace CMakeLists.txt 'DEPENDS wire)' 'DEPENDS wire made)'" \
    "!error:"
check "a fuzz test of the library" pass \
    "$clang_args -DCMAKE_C_FLAGS=-fsanitize=address -DCMAKE_CXX_FLAGS=-fsanitize=address" \
    'printf "%s\n" "#include <stddef.h>" "#include <stdint.h>" "#include \"kit/audio.h\"" \
        "int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size);" \
        "int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) {" \
        "    return size > 1 && audio_mix(data[0], data[1]) < 0;" "}" > fuzz.c &&
     printf "%s\n" "include(fuzz)" "enable_testing()" \
        "add_fuzz_test(mix SOURCES fuzz.c LIBRARIES kit MEMORY SECONDS 1)" >> CMakeLists.txt &&
     configure && cmake --build build --target mix-address mix-memory &&
     ctest --test-dir build --output-on-failure' \
    "100% tests passed" "!error:"
subdirectory='mkdir meter && printf "%s\n" "include(architecture)" \
    "add_subsystem(meter PURPOSE Measures SOURCES meter.c DEPENDS kit)" > meter/CMakeLists.txt &&
    echo "add_subdirectory(meter)" >> CMakeLists.txt &&
    printf "%s\n" "#include \"kit/audio.h\"" "int meter(void) { return audio_mix(1, 1); }" > meter/meter.c'
check "a subsystem in a subdirectory" pass "" "$subdirectory" "!error:"
check "an undeclared use in a subdirectory" build "" \
    "$subdirectory && replace meter/CMakeLists.txt 'DEPENDS kit' 'DEPENDS card' &&
     replace CMakeLists.txt 'add_subdirectory(meter)' 'add_subdirectory(meter)
target_link_libraries(meter PRIVATE audio)'" \
    "meter/meter.c:1: error: meter uses audio, which is not in its DEPENDS" \
    "Get what it needs from card, which meter already depends on"
check "only in a subdirectory" pass "" \
    "$subdirectory && replace meter/CMakeLists.txt 'DEPENDS kit' '' && echo 'int meter;' > meter/meter.c &&
     printf '%s\n' 'cmake_minimum_required(VERSION 3.24)' 'project(small C CXX)' \
        'list(APPEND CMAKE_MODULE_PATH \"\${CMAKEITSO_DIR}\")' 'add_subdirectory(meter)' > CMakeLists.txt" \
    "!error:"

# ---- What a file may include -------------------------------------------------

check "undeclared, but reached through another" build "" \
    "first card/src/card.c '#include \"kit/wire.h\"'" \
    "card/src/card.c:1: error: card uses wire, which is not in its DEPENDS [undeclared-dependency]" \
    "Get what it needs from audio, which card already depends on"
check "undeclared, with Clang" build "$clang_args" \
    "first card/src/card.c '#include \"kit/wire.h\"'" \
    "card/src/card.c:1: error: card uses wire, which is not in its DEPENDS"
check "undeclared, and it would make a loop" build "" \
    "first wire/src/wire.c '#include \"../../card/include/kit/card.h\"' &&
     policy 'arch_policy(GLOBAL PARENT_INCLUDE OFF BECAUSE test)'" \
    "wire/src/wire.c:1: error: wire uses card, which is not in its DEPENDS" \
    "1. Have the caller pass in what wire needs. card already depends on wire, so adding it to the DEPENDS would make a loop." \
    "!Add card to the DEPENDS"
check "undeclared, so not found" build "" \
    "first audio/src/audio.c '#include \"kit/rates.h\"'" \
    "audio/src/audio.c:1: error: audio uses rates, which is not in its DEPENDS"
check "undeclared, in a unity build" build "-DCMAKE_UNITY_BUILD=ON" \
    "first card/src/card.c '#include \"kit/wire.h\"'" \
    "card/src/card.c:1: error: card uses wire, which is not in its DEPENDS"
check "undeclared, in C++" build "" \
    "replace CMakeLists.txt 'DEPENDS kit)' 'DEPENDS card audio)' &&
     first panel/src/panel.cpp '#include \"kit/wire.h\"'" \
    "panel/src/panel.cpp:1: error: panel uses wire, which is not in its DEPENDS"
check "undeclared, in a private header" build "" \
    "first card/src/driver.h '#include \"kit/wire.h\"'" \
    "card/src/driver.h:1: error: card uses wire, which is not in its DEPENDS"
check "left out by a comment" pass "" \
    "first card/src/card.c '/*
#include \"kit/wire.h\"
*/'" "!error:"
check "a private header" build "" \
    "first audio/src/audio.c '#include \"../../wire/src/detail.h\"'" \
    "audio uses ../../wire/src/detail.h, which is private to wire [private-header]"
check "a shared header from outside the library" build "" \
    "first panel/src/panel.cpp '#include \"../../wire/src/frame.h\"'" \
    "panel uses ../../wire/src/frame.h, which wire only shares within kit [private-header]"
check "a public header that leads to a private one" build "" \
    "first wire/include/kit/wire.h '#include \"../../src/detail.h\"'" \
    "wire/include/kit/wire.h:1: error: wire.h is public, but includes ../../src/detail.h, which is private"
check "a public header that leads to a shared one" build "" \
    "first audio/include/kit/audio.h '#include \"frame.h\"'" \
    "audio.h is public, but includes frame.h, which wire only shares within kit"
check "a public header with a private dependency" build "" \
    "first card/include/kit/card.h '#include \"kit/rates.h\"'" \
    "card.h is public, but uses rates, which is only in the PRIVATE_DEPENDS of card"
check "a header that needs another" build "" \
    "replace audio/include/kit/audio.h 'int left,' 'size_t left,' &&
     replace audio/src/audio.c 'int left,' 'size_t left,' &&
     first audio/src/audio.c '#include <stddef.h>' &&
     first card/src/card.c '#include <stddef.h>'" \
    "audio/include/kit/audio.h:6: error: audio.h doesn't compile on its own: " \
    "[self-contained-headers]"
check "a header that isn't C++" build "" \
    "replace wire/include/kit/wire.h 'int value' 'int class'" \
    "wire/include/kit/wire.h:5: error: " ".h doesn't compile as C++: " \
    "[headers-compile-as-cxx]" "!on its own"
check "a header that nobody owns" pass "" \
    "cp wire/src/detail.h wire/src/other.h &&
     cp audio/src/audio.c wire/src/audio.c &&
     replace CMakeLists.txt audio/src/audio.c wire/src/audio.c &&
     first wire/src/audio.c '#include \"other.h\"'" \
    "wire/src/audio.c:1: warning: other.h belongs to no subsystem [unowned-header]" LAST
stray='mkdir common && echo "#pragma once" > common/types.h'
check "a header outside of every subsystem" build "" \
    "$stray && first audio/src/audio.c '#include \"../../common/types.h\"'" \
    "audio/src/audio.c:1: error: audio.c includes ../../common/types.h, which goes around the include directories [parent-include]" \
    "1. Move it to the subsystem that it belongs to"
check "a header outside of every subsystem, in C++" build "" \
    "$stray && first panel/include/panel/panel.hpp '#include \"../../../common/types.h\"'" \
    "panel.hpp:1: error: panel.hpp includes ../../../common/types.h, which goes around"
check "a path with .. through an include directory" build "" \
    "$stray && first card/src/card.c '#include <../common/types.h>'" \
    "card/src/card.c:1: error: card.c includes ../common/types.h, which goes around"
check "a whole path" build "" \
    "$stray && first card/src/card.c \"#include \\\"\$PWD/common/types.h\\\"\"" \
    "card/src/card.c:1: error: card.c includes /" "common/types.h, which goes around"
inside='mkdir card/src/more && echo "#pragma once" > card/src/more/small.h'
check "a path with .. inside a subsystem" build "" \
    "$inside && first card/src/more/small.h '#include \"../driver.h\"' &&
     first card/src/card.c '#include \"more/small.h\"'" \
    "card/src/more/small.h:1: error: small.h includes ../driver.h" \
    "Instead: Include it by its path from an include directory of card." "!card.c includes"
check "a path that only goes down" pass "" \
    "$inside && first card/src/card.c '#include \"more/small.h\"'" "!error:"
check "paths with .. that a subsystem may use" pass "" \
    "$stray && first audio/src/audio.c '#include \"../../common/types.h\"' &&
     policy 'arch_policy(SUBSYSTEM audio PARENT_INCLUDE OFF BECAUSE \"it is only for now\")'" \
    "!error:" "!parent-include"
check "a path with .. that is left out" pass "" \
    "first audio/src/audio.c '#ifdef NOT_THIS
#include \"../../common/types.h\"
#endif'" "!error:"
check "paths with .. in someone else's headers" pass "" \
    "mkdir vendor/in && echo '#include \"../stm32_hal.h\"' > vendor/in/one.h &&
     first card/src/driver.c '#include \"in/one.h\"'" "!parent-include"
check "a path with .. in a source that the build makes" pass "" \
    "last CMakeLists.txt 'file(WRITE \"\${CMAKE_BINARY_DIR}/made.c\" \"#include \\\"\${CMAKE_SOURCE_DIR}/card/src/driver.h\\\"\\n\")
target_sources(card PRIVATE \"\${CMAKE_BINARY_DIR}/made.c\")'" "!parent-include"
check "an error of the compiler" build "" \
    "first card/src/card.c 'int broken'" "error:" "![undeclared-dependency]"

# ---- Which subsystems may depend on which ------------------------------------

check "a loop" configure "" \
    "replace CMakeLists.txt 'SOURCES wire/src/wire.c' 'DEPENDS card SOURCES wire/src/wire.c'" \
    "subsystems depend on each other in a loop: card -> audio -> wire -> card [no-loops]"
no_layers="replace architecture_policies.cmake 'bottom FAIL' 'bottom OFF'"
check "loops that share a subsystem" configure "" \
    "$no_layers && replace CMakeLists.txt 'SOURCES wire/src/wire.c' 'DEPENDS card audio SOURCES wire/src/wire.c'" \
    "in a loop: card -> audio -> wire -> card [no-loops]" "listed above: 1."
check "separate loops" configure "" \
    "$no_layers && replace CMakeLists.txt 'SOURCES wire/src/wire.c' 'DEPENDS audio SOURCES wire/src/wire.c' &&
     replace CMakeLists.txt 'DEPENDS kit)' 'DEPENDS kit dial)
add_subsystem(dial PURPOSE \"Turns\" PUBLIC_HEADERS vendor/dial.h DEPENDS panel)' && touch vendor/dial.h" \
    "in a loop: audio -> wire -> audio [no-loops]" "in a loop: panel -> dial -> panel [no-loops]" \
    "listed above: 2."
check "a loop between libraries" configure "" \
    "replace CMakeLists.txt 'add_subsystem(panel' 'add_subsystem(theme LIBRARY look PURPOSE Colours PUBLIC_HEADERS vendor/theme.h)
add_subsystem(panel LIBRARY look' &&
     replace CMakeLists.txt 'add_subsystem(card' 'add_library(look STATIC)
add_subsystem(card' &&
     replace CMakeLists.txt 'DEPENDS wire)' 'DEPENDS wire theme)' && touch vendor/theme.h" \
    "libraries depend on each other in a loop: kit -> look -> kit"
check "a lower layer that uses a higher one" configure "" \
    "replace CMakeLists.txt 'PUBLIC_HEADERS rates/include/kit/rates.h' 'PUBLIC_HEADERS rates/include/kit/rates.h DEPENDS audio'" \
    "rates depends on audio, but the layer bottom may not use the ones above it: top, middle [layers]"
check "MAY_NOT_USE" configure "" \
    'policy "arch_policy(GROUP middle MAY_NOT_USE wire FAIL)"' \
    "CMakeLists.txt:23: error: audio depends on wire, but middle may not use wire [may-not-use]"
check "MAY_NOT_USE with an exception" pass "" \
    'policy "arch_policy(GROUP middle MAY_NOT_USE wire FAIL)
arch_policy(SUBSYSTEM audio MAY_USE wire BECAUSE \"it is only for now\")"' "!error:"
check "an exception to a FINAL policy" configure "" \
    'policy "arch_policy(GROUP middle MAY_NOT_USE wire FAIL FINAL)
arch_policy(SUBSYSTEM audio MAY_USE wire BECAUSE \"it is only for now\")"' \
    "audio depends on wire, but middle may not use wire"
check "an exception without a reason" configure "" \
    'policy "arch_policy(SUBSYSTEM audio MAY_USE wire)"' "needs BECAUSE"
check "MAY_NOT_USE about files" build "" \
    'policy "arch_group(starting FILES card/src/card.c)
arch_group(settings HEADERS kit/rates.h)
arch_policy(GROUP starting MAY_NOT_USE settings FAIL)"' \
    "card/src/card.c:4: error: card.c uses kit/rates.h, but starting may not use settings [may-not-use]"
check "MAY_ONLY_USE" configure "" \
    'policy "arch_policy(SUBSYSTEM card MAY_ONLY_USE audio outside FAIL)"' \
    "card depends on rates, but card may only use audio, outside [may-only-use]"
check "ONLY_USED_BY" build "" \
    "first card/src/card.c '#include <stm32_hal.h>'" \
    "card/src/card.c:1: error: card.c uses stm32_hal.h, but only drivers may use outside [only-used-by]" \
    "Why: the rest has to run on a computer" "Instead: Add a function to driver.c"
check "ONLY_USED_BY between subsystems" configure "" \
    'policy "arch_policy(SUBSYSTEM rates ONLY_USED_BY audio FAIL)"' \
    "card depends on rates, but only audio may use rates [only-used-by]"
check "MAX_DEPENDENCIES" configure "" \
    'policy "arch_policy(SUBSYSTEM card MAX_DEPENDENCIES 1 FAIL)"' \
    "card depends on 2 others, and the limit is 1 [max-dependencies]"

# ---- Levels ------------------------------------------------------------------

warn_undeclared='policy "arch_policy(GLOBAL UNDECLARED_DEPENDENCY WARN BECAUSE test)" &&
    first card/src/card.c "#include \"kit/wire.h\""'
check "a warning" pass "" "$warn_undeclared" \
    "card/src/card.c:1: warning: card uses wire" "Architecture warnings: 1, notes: 0." LAST
check "a warning when nothing is built" pass "" \
    "$warn_undeclared && configure && build && echo AGAIN" \
    "card/src/card.c:1: warning: card uses wire" LAST
check "a build with nothing to do" pass "" \
    "$warn_undeclared && { configure && build && build; } > /dev/null 2>&1 &&
     build > again && ! grep -E 'Configuring|Measuring|Checking' again" "Architecture warnings: 1"
check "a warning that has been fixed" pass "" \
    "$warn_undeclared && { configure && build; } > /dev/null 2>&1 &&
     replace card/src/card.c '#include \"kit/wire.h\"
#include \"kit/card.h\"' '#include \"kit/card.h\"'" "!warning" "!$closing"
check "a warning while configuring" pass "" \
    'policy "arch_policy(SUBSYSTEM card MAX_DEPENDENCIES 1 WARN)"' \
    "warning: card depends on 2 others" LAST
check "a header warning" pass "" \
    "policy 'arch_policy(GLOBAL SELF_CONTAINED_HEADERS WARN BECAUSE test)' &&
     first rates/include/kit/rates.h 'extern size_t rate_count;' &&
     first card/src/card.c '#include <stddef.h>'" \
    "rates/include/kit/rates.h:1: warning: rates.h doesn't compile on its own" LAST
check "warnings as errors in the build" build "-DARCHITECTURE_WARNINGS_AS_ERRORS=ON" \
    "$warn_undeclared" "card uses wire, which is not in its DEPENDS"
check "warnings as errors while configuring" configure "-DARCHITECTURE_WARNINGS_AS_ERRORS=ON" \
    'policy "arch_policy(SUBSYSTEM card MAX_DEPENDENCIES 1 WARN)"' "card depends on 2 others"
check "a note" pass "" \
    'policy "arch_policy(SUBSYSTEM card MAX_DEPENDENCIES 1 INFO BECAUSE \"it may grow\")"' \
    "Architecture warnings: 0, notes: 1." "!$closing"
check "a rule that is off" pass "" \
    "policy 'arch_policy(GLOBAL UNDECLARED_DEPENDENCY OFF BECAUSE test)' &&
     first card/src/card.c '#include \"kit/wire.h\"'" "!card uses wire"
check "a rule that is off everywhere without a reason" configure "" \
    'policy "arch_policy(GLOBAL MAX_FUNCTION_LINES OFF)"' \
    "arch_policy(GLOBAL MAX_FUNCTION_LINES) is looser than what holds without it, so it needs BECAUSE"
check "a higher limit everywhere without a reason" configure "" \
    'policy "arch_policy(GLOBAL MAX_FUNCTION_PARAMETERS 5000 FAIL)"' \
    "is looser than what holds without it, so it needs BECAUSE"
check "a lower level everywhere without a reason" configure "" \
    'policy "arch_policy(GLOBAL PRIVATE_HEADER WARN)"' \
    "is looser than what holds without it, so it needs BECAUSE"
check "a looser policy without a reason" configure "" \
    'policy "arch_policy(SUBSYSTEM card MAX_DEPENDENCIES 9 WARN)"' \
    "arch_policy(SUBSYSTEM card MAX_DEPENDENCIES) is looser than what applies more widely" "needs BECAUSE"
check "a looser policy with a reason" pass "" \
    'policy "arch_policy(SUBSYSTEM card MAX_DEPENDENCIES 9 WARN BECAUSE \"it brings them together\")"' \
    "!error:"
check "a looser policy than a FINAL one" configure "" \
    'policy "arch_policy(GLOBAL PRIVATE_HEADER FAIL FINAL)
arch_policy(SUBSYSTEM card PRIVATE_HEADER WARN BECAUSE \"no\")"' "which is FINAL"
# card is in the groups middle and cards. FINAL holds whichever of the two wins.
two_groups='arch_group(cards SUBSYSTEMS card)'
check "FINAL in one of two groups that agree" configure "" \
    "policy '$two_groups
arch_policy(GROUP middle PRIVATE_HEADER FAIL FINAL)
arch_policy(GROUP cards PRIVATE_HEADER FAIL)
arch_policy(SUBSYSTEM card PRIVATE_HEADER WARN BECAUSE \"no\")'" \
    "arch_policy(SUBSYSTEM card PRIVATE_HEADER) is looser than what applies to card, which is FINAL with arch_policy(GROUP middle PRIVATE_HEADER)"
check "FINAL in the looser of two groups" configure "" \
    "policy '$two_groups
arch_policy(GROUP middle PRIVATE_HEADER WARN BECAUSE \"w\" FINAL)
arch_policy(GROUP cards PRIVATE_HEADER FAIL)
arch_policy(SUBSYSTEM card PRIVATE_HEADER INFO BECAUSE \"no\")'" \
    "which is FINAL with arch_policy(GROUP middle PRIVATE_HEADER)"
check "a looser group beside a FINAL one" pass "" \
    "policy '$two_groups
arch_policy(GROUP middle PRIVATE_HEADER FAIL FINAL)
arch_policy(GROUP cards PRIVATE_HEADER WARN BECAUSE \"the other one holds\")'" "!error:"

# ---- Building again after a change -------------------------------------------

built='{ configure && build; } > /dev/null 2>&1'
check "a dependency that is taken away" build "" \
    "replace CMakeLists.txt 'DEPENDS wire)' 'DEPENDS wire rates)' &&
     first audio/src/audio.c '#include \"kit/rates.h\"' && $built &&
     replace CMakeLists.txt 'DEPENDS wire rates)' 'DEPENDS wire)'" \
    "audio uses rates, which is not in its DEPENDS"
check "a header that becomes private" build "" \
    "$built && replace CMakeLists.txt 'SOURCES wire/src/wire.c' 'SOURCES wire/src/wire.c wire/src/frame.h' &&
     replace CMakeLists.txt '    SHARED_HEADERS wire/src/frame.h
' ''" \
    "audio uses frame.h, which is private to wire"
check "an error that is still there" build "" \
    "first card/src/card.c '#include \"kit/wire.h\"' && configure > /dev/null &&
     ! build > /dev/null 2>&1" \
    "card uses wire, which is not in its DEPENDS"
check "nothing to compile again" pass "" \
    "$built && configure > /dev/null && build" "!Building"

# ---- When policies don't apply -----------------------------------------------

check "not in a Git repository" configure "" "rm -rf .git" \
    "need the project to be in a Git repository" "-DARCHITECTURE_ENFORCE=OFF"
check "turned off" pass "-DARCHITECTURE_ENFORCE=OFF" \
    "rm -rf .git && first card/src/card.c '#include \"kit/wire.h\"'" \
    "Architecture policies are not enforced" "!card uses wire"
check "in a project that uses this one" pass "" \
    "first card/src/card.c '#include \"kit/wire.h\"' && mkdir ../user && mv ./* ../user && mv ../user . &&
     printf '%s\n' 'cmake_minimum_required(VERSION 3.24)' 'project(user C CXX)' 'add_subdirectory(user)' > CMakeLists.txt" \
    "!card uses wire" "!error:"

# ---- Functions and variables of others ---------------------------------------

by_hand='last wire/src/wire.c "int wire_secret(void) { return 1; }" &&
    last card/src/card.c "int card_sneak(void) { return wire_secret(); }"'
check "a function declared by hand" build "" \
    "$by_hand && first card/src/card.c 'int wire_secret(void);'" \
    "card/src/card.c:1: error: card uses wire_secret from wire, but declares it itself [call-without-header]" \
    "nothing shows that card depends on wire/src/wire.c"
check "a function declared by hand in a source that another target compiles too" build "" \
    "$by_hand && first card/src/card.c 'int wire_secret(void);' &&
     echo 'int copy_own(void); int copy_own(void) { return 0; }' > own.c &&
     printf '%s\n' 'add_library(zcopy STATIC own.c card/src/card.c)' \
         'target_include_directories(zcopy PRIVATE card/include audio/include wire/include' \
         '    rates/include vendor)' \
         'target_compile_definitions(zcopy PRIVATE KIT_CHANNELS=2)' \
         'add_dependencies(card zcopy)' >> CMakeLists.txt" \
    "card uses wire_secret from wire, but declares it itself"
check "a function declared by hand in a private header" build "" \
    "$by_hand && last card/src/driver.h 'int wire_secret(void);'" \
    "card uses wire_secret from wire, but declares it itself"
check "a variable declared by hand" build "$clang_args" \
    "last wire/src/wire.c 'int wire_level;' &&
     last card/src/card.c 'extern int wire_level; int card_sneak(void) { return wire_level; }'" \
    "card uses wire_level from wire, but declares it itself"
check "a C++ function declared by hand" build "" \
    "mkdir gauge && echo 'namespace gauge { int level(int a) { return a; } }' > gauge/gauge.cpp &&
     last CMakeLists.txt 'add_subsystem(gauge PURPOSE Measures SOURCES gauge/gauge.cpp)
target_link_libraries(panel PRIVATE gauge)' &&
     last panel/src/panel.cpp 'namespace gauge { int level(int); } int sneak() { return gauge::level(1); }'" \
    "panel uses level from gauge, but declares it itself"
check "a declaration by hand that is allowed" pass "" \
    "$by_hand && first card/src/card.c 'int wire_secret(void);' &&
     policy 'arch_policy(SUBSYSTEM card CALL_WITHOUT_HEADER OFF BECAUSE \"wire is being replaced\")'" \
    "!error:"
check "a function that another subsystem provides" pass "" \
    "replace card/include/kit/card.h 'int card_start(void);' 'int card_start(void); int card_ask(void);' &&
     last card/src/card.c 'int card_twice(void) { return 2 * card_ask(); }' &&
     last panel/src/panel.cpp 'int card_ask() { return 1; }'" \
    "!error:"
check "a declaration in a macro" pass "" \
    "replace wire/include/kit/wire.h 'int wire_put(int value);' 'int wire_put(int value);
#define WIRE_READER(name) int wire_##name(void)
WIRE_READER(extra);' &&
     last wire/src/wire.c 'WIRE_READER(extra) { return 1; }' &&
     last audio/src/audio.c 'int audio_extra(void) { return wire_extra(); }'" \
    "!error:"

allocates='first audio/src/audio.c "#include <stdlib.h>" &&
    last audio/src/audio.c "void* audio_make(void) { return malloc(3); }"'
check "the heap" build "" \
    "$allocates && policy 'arch_policy(GROUP middle MAY_NOT_USE std_heap FAIL BECAUSE \"memory runs out\")'" \
    "audio/src/audio.c:6: error: audio.c uses malloc, but middle may not use std_heap [may-not-use]" \
    "Why: memory runs out"
check "the heap in C++" build "$clang_args" \
    "last panel/src/panel.cpp 'int* make() { return new int(3); }' &&
     policy 'arch_policy(SUBSYSTEM panel MAY_NOT_USE std_heap FAIL)'" \
    "panel/src/panel.cpp:5: error: panel.cpp uses operator new, but panel may not use std_heap" \
    "!No line here names it"
check "the heap through a type" build "" \
    "first panel/include/panel/panel.hpp '/* Makes a new text. */' &&
     last panel/src/panel.cpp 'std::string line(int n) { return std::string(static_cast<unsigned>(n), 45); }' &&
     policy 'arch_policy(SUBSYSTEM panel MAY_NOT_USE std_time std_heap FAIL)'" \
    "panel/src/panel.cpp:1: error: panel.cpp uses operator new, but panel may not use std_heap" \
    "No line here names it"
check "the console" build "" \
    "first audio/src/audio.c '#include <stdio.h>' &&
     last audio/src/audio.c 'void audio_log(void) { printf(\"mixed\\n\"); }' &&
     policy 'arch_policy(GLOBAL MAY_NOT_USE std_io FAIL)'" \
    "but nothing may use std_io"
check "exceptions" build "" \
    "last panel/src/panel.cpp 'void stop(int code) { throw code; }' &&
     policy 'arch_policy(GLOBAL MAY_NOT_USE std_exceptions FAIL)'" \
    "panel/src/panel.cpp:5: error: panel.cpp uses __cxa_throw, but nothing may use std_exceptions"
check "none of the standard groups" pass "" \
    "policy 'arch_policy(GROUP middle MAY_NOT_USE std_heap std_io std_exceptions std_threads std_time FAIL)'" \
    "!error:"
check "an exception for a function" pass "" \
    "$allocates && policy 'arch_policy(GROUP middle MAY_NOT_USE std_heap FAIL)
arch_policy(SUBSYSTEM audio MAY_USE std_heap BECAUSE \"it only allocates once\")'" \
    "!error:"
clock='arch_group(clock FUNCTIONS time clock_*)
arch_policy(GROUP clock ONLY_USED_BY drivers FAIL)'
check "functions that only some may use" build "" \
    "policy '$clock' && first card/src/card.c '#include <time.h>' &&
     last card/src/card.c 'long card_now(void) { return (long)time(0); }'" \
    "card.c uses time, but only drivers may use clock [only-used-by]"
check "functions used by those who may" pass "" \
    "policy '$clock' && first card/src/driver.c '#include <time.h>' &&
     last card/src/driver.c 'long driver_now(void) { return (long)time(0); }'" \
    "!error:"

check "reaching the heap" build "" \
    "$allocates && policy 'arch_policy(SUBSYSTEM card MAY_NOT_REACH std_heap FAIL)'" \
    "card/src/card.c:9: error: card leads to malloc, but card may not reach std_heap: card.c -> audio_mix in audio.c -> malloc [may-not-reach]"
check "using what may not be reached" build "" \
    "$allocates && policy 'arch_policy(SUBSYSTEM audio MAY_NOT_REACH std_heap FAIL)'" \
    "audio/src/audio.c:6: error: audio leads to malloc, but audio may not reach std_heap: audio.c -> malloc"
check "reaching a subsystem" build "" \
    "policy 'arch_policy(SUBSYSTEM card MAY_NOT_REACH wire FAIL)'" \
    "card leads to wire, but card may not reach wire: card.c -> audio_mix in audio.c -> wire_put in wire.c"
check "not reaching the heap" pass "" \
    "$allocates && policy 'arch_policy(SUBSYSTEM wire MAY_NOT_REACH std_heap FAIL)
arch_policy(SUBSYSTEM card MAY_NOT_USE std_heap FAIL)'" \
    "!error:"
check "an exception for what is reached" pass "" \
    "$allocates && policy 'arch_policy(GROUP middle MAY_NOT_REACH std_heap FAIL)
arch_policy(SUBSYSTEM audio MAY_USE std_heap BECAUSE \"it only allocates once\")
arch_policy(SUBSYSTEM card MAY_USE std_heap BECAUSE \"it needs audio\")'" \
    "!error:"

# ---- State -------------------------------------------------------------------

no_state='policy "arch_policy(GLOBAL WRITABLE_GLOBAL FAIL)
arch_policy(GLOBAL HIDDEN_STATE FAIL)"'
check "a writable global" build "" \
    "$no_state && last audio/src/audio.c 'int audio_level = 3;'" \
    "audio/src/audio.c:5: error: audio_level can be changed from anywhere [writable-global]"
check "a writable global for each thread" build "$clang_args" \
    "$no_state && last audio/src/audio.c '_Thread_local int audio_level;'" \
    "audio_level can be changed from anywhere"
check "a writable global in a section of its own" build "" \
    "$no_state && last audio/src/audio.c '__attribute__((section(\".fast\"))) int audio_level = 3;'" \
    "audio_level can be changed from anywhere"
check "an inline variable" build "" \
    "$no_state && last panel/src/panel.cpp 'inline int shown = 0; int* where() { return &shown; }'" \
    "shown can be changed from anywhere"
counts='last audio/src/audio.c "int audio_count(void) { static int calls; return ++calls; }"'
check "a variable in a function" pass "" \
    "$counts && policy 'arch_policy(GLOBAL HIDDEN_STATE WARN)'" \
    "audio/src/audio.c:5: warning: audio keeps calls between calls, so there can only be one of it [hidden-state]" \
    "hidden-state | audio | calls | <why it is right here>" LAST
check "a variable in a function, with Clang" pass "$clang_args" \
    "$counts && policy 'arch_policy(GLOBAL HIDDEN_STATE WARN)'" \
    "hidden-state | audio | calls | <why it is right here>"
check "a variable in a C++ function" pass "" \
    "last panel/src/panel.cpp 'std::string& last() { static std::string text; return text; }' &&
     policy 'arch_policy(GLOBAL HIDDEN_STATE WARN)'" \
    "panel keeps text between calls"
check "a variable in a C++ function on the same line as a const" pass "" \
    "last panel/src/panel.cpp 'const int* last(const int* x) { static int kept; kept = *x; return &kept; }
int next(const int x) { static const int first = x; return first; }' &&
     policy 'arch_policy(GLOBAL HIDDEN_STATE WARN)'" \
    "panel keeps kept between calls" "!panel keeps first"
check "advice about a writable global" build "" \
    "$no_state && last audio/src/audio.c 'int audio_level = 3;'" \
    "if there really is only one, such as a device. HIDDEN_STATE still reports that"
check "a variable in someone else's header" pass "" \
    "last vendor/stm32_hal.h 'static int hal_ticks; static inline int hal_tick(void) { static int hal_calls; return ++hal_ticks + ++hal_calls; }' &&
     last card/src/driver.c 'int driver_tick(void) { return hal_tick(); }' &&
     $no_state" \
    "!error:"
check "a variable in its own header" build "" \
    "last card/src/driver.h 'static int driver_ticks;' &&
     last card/src/driver.c 'int driver_tick(void) { return ++driver_ticks; }' &&
     $no_state" \
    "card/src/driver.h:3: error: card keeps driver_ticks between calls"
check "constants in a header" pass "$clang_args" \
    "last panel/include/panel/panel.hpp 'inline const std::string separator = std::to_string(1);' && $no_state" \
    "!error:"
check "a pointer to a constant" build "" \
    "$no_state && last panel/src/panel.cpp 'const char* title = \"a\";'" \
    "title can be changed from anywhere"
constants="$no_state"' && last audio/src/audio.c "const int audio_table[] = {1, 2};
const char* const audio_names[] = {\"a\", \"b\"};
static const char* const inside[] = {\"c\", \"d\"};
__attribute__((section(\".vectors\"))) const int audio_vector = 1;
const char* audio_name(int i) { return i > 1 ? inside[i - 2] : audio_names[i]; }" &&
    last panel/src/panel.cpp "const std::string title = std::to_string(3);
struct Base { virtual ~Base() = default; virtual int f() = 0; };
struct Derived : Base { int f() override { return 1; } };
template <typename T> T same(T t) { return t; }
Base* make() { static const std::string once = title; return once.empty() ? nullptr : new Derived; }
int two() { return same(2); }"'
check "constants" pass "" "$constants" "!error:"
check "constants in position-independent code" pass "-DCMAKE_POSITION_INDEPENDENT_CODE=ON" "$constants" "!error:"
check "constants, with Clang" pass "$clang_args -DCMAKE_POSITION_INDEPENDENT_CODE=ON" "$constants" "!error:"
check "constants, with sections" pass "-DCMAKE_C_FLAGS=-fdata-sections -DCMAKE_CXX_FLAGS=-fdata-sections" \
    "$constants" "!error:"
check "constants, with coverage" pass \
    "-DCMAKE_C_FLAGS=--coverage -DCMAKE_CXX_FLAGS=--coverage -DCMAKE_EXE_LINKER_FLAGS=--coverage" \
    "$constants" "!error:"
check "constants, with Clang and coverage" pass \
    "$clang_args -DCMAKE_C_FLAGS=--coverage -DCMAKE_CXX_FLAGS=--coverage -DCMAKE_EXE_LINKER_FLAGS=--coverage" \
    "$constants" "!error:"

if llvm_objdump=$(command -v llvm-objdump); then
    check "constants, with LLVM's objdump" pass \
        "$clang_args -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DCMAKE_OBJDUMP=$llvm_objdump" \
        "$constants" "!error:" "!unchecked"
    check "a writable global, with LLVM's objdump" build \
        "$clang_args -DCMAKE_OBJDUMP=$llvm_objdump" \
        "$no_state && last audio/src/audio.c 'int audio_level = 3;'" \
        "audio/src/audio.c:5: error: audio_level can be changed from anywhere [writable-global]"
    check "a function declared by hand, with LLVM's objdump" build \
        "$clang_args -DCMAKE_OBJDUMP=$llvm_objdump" \
        "$by_hand && first card/src/card.c 'int wire_secret(void);'" \
        "card uses wire_secret from wire, but declares it itself"
else
    echo "Skipped the cases with LLVM's objdump, which isn't installed"
fi

# ---- What the headers offer --------------------------------------------------

check "too many functions" pass "" \
    "replace audio/include/kit/audio.h 'int audio_mix(int left, int right);' 'int audio_mix(int left, int right);
/* int not_this_one(void); */
#define AUDIO_LIMIT 3
#define AUDIO_HALF(x) ((x) / 2)
static inline int audio_twice(int x) { return 2 * x; }' &&
     policy 'arch_policy(SUBSYSTEM audio MAX_PUBLIC_FUNCTIONS 2 WARN)'" \
    "CMakeLists.txt:23: warning: audio offers 3 functions, and the limit is 2 [max-public-functions]" LAST
check "just enough functions" pass "" \
    "policy 'arch_policy(GLOBAL MAX_PUBLIC_FUNCTIONS 1 FAIL)'" "!error:"
methods='last panel/include/panel/panel.hpp "class Dial {
public:
    Dial(); explicit Dial(int); ~Dial();
    int read() const; int read(int scale) const; void set(int);
private:
    void redraw(); int value_ = 0;
};
namespace detail { int help(); }"'
check "public methods" build "" \
    "$methods && policy 'arch_policy(SUBSYSTEM panel MAX_PUBLIC_FUNCTIONS 2 FAIL)'" \
    "error: panel offers 3 functions, and the limit is 2"
check "public methods with two limits" build "" \
    "$methods && policy 'arch_policy(SUBSYSTEM panel MAX_PUBLIC_FUNCTIONS 1 WARN 2 FAIL)'" \
    "error: panel offers 3 functions, and the limit is 2"
check "a thin subsystem with two limits" build "" \
    "policy 'arch_policy(GLOBAL MAX_API_DENSITY 5 WARN 9 FAIL)'" \
    "error: panel offers 1 functions for its 8 lines, which is 12 for every 100, and the limit is 9"
check "a thin subsystem" pass "" \
    "policy 'arch_policy(GLOBAL MAX_API_DENSITY 9 WARN)'" \
    "panel offers 1 functions for its 8 lines, which is 12 for every 100, and the limit is 9 [max-api-density]" \
    "!warning: rates offers" "!warning: card offers"
check "functions that nothing uses" pass "" \
    "replace wire/include/kit/wire.h 'int wire_put(int value);' 'int wire_put(int value); int wire_get(void);
struct wire_unused { int x; }; struct wire_used { int x; }; struct wire_used wire_state(void);' &&
     last app/main.cpp '#include \"kit/wire.h\"
int more() { return wire_state().x; }' &&
     last wire/src/wire.c 'int wire_get(void) { return 1; } struct wire_used wire_state(void) { struct wire_used u = {1}; return u; }' &&
     policy 'arch_policy(GLOBAL UNUSED_API WARN)'" \
    "wire/include/kit/wire.h:5: warning: nothing in the project uses wire_get outside wire [unused-api]" \
    "nothing in the project uses wire_unused outside wire" \
    "!uses wire_state" "!uses wire_used" "!uses wire_put" "!uses show"

# ---- Linking alone -----------------------------------------------------------

check "every subsystem links alone" pass "" \
    'policy "arch_policy(GLOBAL LINKS_ALONE FAIL)"' "!error:"
check "every subsystem links alone, with Clang" pass "$clang_args" \
    'policy "arch_policy(GLOBAL LINKS_ALONE FAIL)"' "!error:"
# The project has one language, and something that it depends on needs another.
other_language() {
    printf '%s' "mkdir other && printf '%s\n' 'enable_language($2)' 'add_library(other other.$3)' > other/CMakeLists.txt &&
        echo 'int other_$2(void);' > other/other.$3 && mv one.$4 one/one.$4 &&
        printf '%s\n' 'cmake_minimum_required(VERSION 3.24)' 'project(single LANGUAGES $1)' \
            'list(APPEND CMAKE_MODULE_PATH \"\${CMAKEITSO_DIR}\")' 'add_subdirectory(other)' \
            'include(architecture)' 'arch_policy(GLOBAL LINKS_ALONE FAIL)' \
            'arch_policy(GLOBAL HEADERS_COMPILE_AS_CXX FAIL)' \
            'add_subsystem(one PURPOSE Counts SOURCES one/one.$4 PUBLIC_HEADERS one/one.h)' > CMakeLists.txt"
}
one='mkdir one && echo "int one(void);" > one/one.h && echo "#include \"one.h\"
int one(void) { return 1; }" >'
check "C++ with a dependency in C" pass "" \
    "$one one.cpp && $(other_language CXX C c cpp)" "!error:"
check "C with a dependency in C++" pass "" \
    "$one one.c && $(other_language C CXX cpp c)" "!error:"
needs_app='first audio/src/audio.c "int app_tick(void);" &&
    last audio/src/audio.c "int audio_tick(void) { return app_tick(); }" &&
    last app/main.cpp "extern \"C\" int app_tick() { return 1; }"'
check "a subsystem that needs the program" pass "" \
    "$needs_app && policy 'arch_policy(GLOBAL LINKS_ALONE WARN)'" \
    "warning: audio doesn't link on its own: nothing in its DEPENDS has app_tick [links-alone]" LAST
check "a subsystem that has to link alone" build "" \
    "$needs_app && policy 'arch_policy(SUBSYSTEM audio LINKS_ALONE FAIL)'" \
    "error: audio doesn't link on its own"

# ---- Tools that are missing --------------------------------------------------

check "no objdump" pass "-DCMAKE_OBJDUMP=" "true" \
    "warning: these rules can't be checked, as objdump wasn't found: CALL_WITHOUT_HEADER [unchecked]" \
    "unchecked | objdump | | <why it is right here>" LAST
check "no ctags" pass "-DCTAGS_EXECUTABLE=/bin/true" \
    'policy "arch_policy(GLOBAL MAX_PUBLIC_FUNCTIONS 9 WARN)"' \
    "as ctags wasn't found: MAX_PUBLIC_FUNCTIONS, MAX_CLASS_LINES, MAX_CLASS_METHODS, MAX_CLASS_FIELDS, MAX_INHERITANCE_DEPTH [unchecked]" \
    LAST
no_type_limits='policy "arch_policy(GLOBAL MAX_CLASS_LINES OFF BECAUSE test)
arch_policy(GLOBAL MAX_CLASS_METHODS OFF BECAUSE test)
arch_policy(GLOBAL MAX_CLASS_FIELDS OFF BECAUSE test)
arch_policy(GLOBAL MAX_INHERITANCE_DEPTH OFF BECAUSE test)"'
check "no ctags, and no need for it" pass "-DCTAGS_EXECUTABLE=/bin/true" \
    "$no_type_limits" "!warning"
check "link-time optimization" pass "-DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON" "true" \
    "what this and other files use and define can't be checked" LAST

# ---- How big functions are ---------------------------------------------------

# Prints a function that is <lines> long, or a type with <count> of something.
long_function() {
    echo "int $1(int x);
int $1(int x) {"
    for ((i = 0; i < $2 - 2; i++)); do echo "    x += $i;"; done
    echo "    return x;
}"
}
repeat() { for ((i = 0; i < $1; i++)); do echo "${2//#/$i}"; done; }

add_long='long_function audio_long 61 >> audio/src/audio.c'
nested='int audio_deep(int x);
int audio_deep(int x) {
    for (int i = 0; i < x; i++) {
        while (x > 9) {
            if (x > i) {
                if (x > 1) {
                    if (x > 2) { x--; }
                }
            }
        }
    }
    return x;
}'
check "a long function" build "" "$add_long" \
    "audio/src/audio.c:6: error: audio_long is 61 lines long, and the limit is 60 [max-function-lines]" \
    "Cutting it at an arbitrary line only lowers the number"
check "a long function, with Clang" build "$clang_args" "$add_long" \
    "audio_long is 61 lines long, and the limit is 60"
check "a function that is just short enough" pass "" \
    'long_function audio_long 50 >> audio/src/audio.c' "!error:" "!warning"
check "a long function in C++" build "" \
    'long_function meter 61 >> panel/src/panel.cpp' "panel.cpp:6: error: meter is 61 lines long"
check "a nested function" build "" 'last audio/src/audio.c "$nested"' \
    "audio/src/audio.c:6: error: audio_deep has 5 conditions and loops inside each other, and the limit is 4 [max-function-nesting]" \
    "!max-function-complexity"
check "a chain of conditions is not nested" pass "" \
    'last audio/src/audio.c "int audio_flat(int x);
int audio_flat(int x) {
    if (x > 6) { return 1; } else if (x > 5) { return 2; } else if (x > 4) { return 3; }
    else if (x > 3) { return 4; } else if (x > 2) { return 5; } else { return 6; }
}"' "!error:"
check "a lambda" build "" \
    'last panel/src/panel.cpp "auto deep = [](int x) { if (x) { while (x) { if (x) { for (;;) { if (x) { return 1; } } } } } return 0; };
int panel_after(int x);
int panel_after(int x) { auto go = [&] { if (x) { while (x) { if (x) { for (;;) { if (x) { return 1; } } } } } return 0; }; return go(); }"' \
    "panel.cpp:7: error: panel_after has 6 conditions and loops inside each other"
check "a complicated function" build "" \
    'last audio/src/audio.c "$nested" &&
     policy "arch_policy(GLOBAL MAX_FUNCTION_NESTING OFF BECAUSE test)
arch_policy(GLOBAL MAX_FUNCTION_COMPLEXITY 14 FAIL)"' \
    "audio_deep has a cognitive complexity of 15, and the limit is 14 [max-function-complexity]"
check "what a macro hides" pass "" \
    'last audio/src/audio.c "#define CHECK(x) do { if (x) { if (x > 1) { if (x > 2) { if (x > 3) { x = 0; } } } } } while (0)
int audio_checked(int x);
int audio_checked(int x) {
    CHECK(x);
    CHECK(x);
    CHECK(x);
    return x;
}" && policy "arch_policy(GLOBAL MAX_FUNCTION_NESTING OFF BECAUSE test)
arch_policy(GLOBAL MAX_FUNCTION_COMPLEXITY 1 FAIL)"' "!error:"
check "many parameters" build "" \
    'last audio/src/audio.c "int audio_all(int a, int b, int c, int d, int e, int f);
int audio_all(int a, int b, int c, int d, int e, int f) { return a + b + c + d + e + f; }"' \
    "audio.c:6: error: audio_all has 6 parameters, and the limit is 5 [max-function-parameters]" \
    "A struct that is only there to hold the parameters just hides them"
check "a long function in a header that several files include" build "" \
    'printf "%s\n" "#pragma once" "static inline $(long_function wire_long 61 | tail -n +2)" >> wire/src/frame.h' \
    "wire/src/frame.h:4: error: wire_long is 61 lines long"
check "a long function in a subsystem without sources" build "" \
    'printf "%s\n" "static inline $(long_function rates_long 61 | tail -n +2)" >> rates/include/kit/rates.h' \
    "rates/include/kit/rates.h:3: error: rates_long is 61 lines long"
check "limits as warnings" pass "" "$add_long && policy 'arch_policy(GLOBAL MAX_FUNCTION_LINES 60 WARN BECAUSE test)'" \
    "audio_long is 61 lines long" "max-function-lines | audio:audio_long | 61 | <why it is right here>" LAST
check "a function between the two limits" pass "" \
    'long_function audio_less 51 >> audio/src/audio.c' \
    "warning: audio_less is 51 lines long, and the limit is 50 [max-function-lines]" LAST
check "a function over both limits" build "" "long_function audio_less 50 >> audio/src/audio.c && $add_long" \
    "error: audio_long is 61 lines long, and the limit is 60 [max-function-lines]" "!audio_less"
check "a second limit without a reason" configure "" \
    "policy 'arch_policy(GLOBAL MAX_FUNCTION_LINES 60 FAIL)'" "is looser than what holds without it"
check "a higher second limit without a reason" configure "" \
    "policy 'arch_policy(GLOBAL MAX_FUNCTION_LINES 50 WARN 61 FAIL)'" "is looser than what holds without it"
check "a lower first limit" pass "" \
    "policy 'arch_policy(GLOBAL MAX_FUNCTION_LINES 40 WARN 60 FAIL)'" "!error"
check "two limits that are both lower" pass "" \
    "policy 'arch_policy(GLOBAL MAX_FUNCTION_LINES 40 WARN 45 FAIL)'" "!error"
check "one limit in place of two" pass "" \
    "policy 'arch_policy(GLOBAL MAX_FUNCTION_LINES 50 FAIL)'" "!error"
check "two limits for dependencies" configure "" \
    "policy 'arch_policy(SUBSYSTEM audio MAX_DEPENDENCIES 0 WARN 2 FAIL)
arch_policy(SUBSYSTEM card MAX_DEPENDENCIES 0 WARN 1 FAIL)'" \
    "warning: audio depends on 1 others, and the limit is 0" \
    "error: card depends on 2 others, and the limit is 1"
check "two limits for one function" build "" \
    "$add_long && policy 'arch_policy(FUNCTION audio_long MAX_FUNCTION_LINES 30 WARN 40 FAIL)'" \
    "error: audio_long is 61 lines long, and the limit is 40"
check "a function that was too long" pass "" \
    "$add_long && configure > /dev/null 2>&1 && ! build > /dev/null 2>&1 &&
     long_function audio_long 20 > audio/src/audio.c &&
     printf '%s\n' 'int audio_mix(int left, int right) { return left + right; }' >> audio/src/audio.c &&
     first audio/src/audio.c '#include \"kit/audio.h\"'" "!is 61 lines long"
check "a limit that has changed" pass "" \
    "$add_long && configure > /dev/null 2>&1 && ! build > /dev/null 2>&1 &&
     policy 'arch_policy(GLOBAL MAX_FUNCTION_LINES 70 FAIL BECAUSE test)'" "!is 61 lines long"

# ---- Limits for one function or type -----------------------------------------

check "a function with its own limit" pass "" \
    "$add_long && policy 'arch_policy(FUNCTION audio_long MAX_FUNCTION_LINES 70 FAIL BECAUSE \"it is one table\")'" \
    "!error:" "!warning"
check "a function that is over its own limit" build "" \
    "$add_long && policy 'arch_policy(FUNCTION audio_long MAX_FUNCTION_LINES 50 FAIL)'" \
    "audio_long is 61 lines long, and the limit is 50"
check "a function with its own limit without a reason" build "" \
    "$add_long && policy 'arch_policy(FUNCTION audio_long MAX_FUNCTION_LINES 70 FAIL)'" \
    "architecture_policies.cmake:13: error: arch_policy(FUNCTION audio_long MAX_FUNCTION_LINES) is looser than what applies to audio, so it needs BECAUSE [policy]"
check "a function with its own limit against a FINAL one" build "" \
    "$add_long && policy 'arch_policy(GLOBAL MAX_FUNCTION_LINES 50 WARN 60 FAIL FINAL)
arch_policy(FUNCTION audio_long MAX_FUNCTION_LINES 70 FAIL BECAUSE \"it is one table\")'" \
    "is looser than what applies to audio, which is FINAL [policy]"
check "a function against a limit that is FINAL in one of two groups" build "" \
    "$add_long && policy 'arch_group(sounds SUBSYSTEMS audio)
arch_policy(GROUP middle MAX_FUNCTION_LINES 50 WARN 60 FAIL FINAL)
arch_policy(GROUP sounds MAX_FUNCTION_LINES 50 WARN 60 FAIL)
arch_policy(FUNCTION audio_long MAX_FUNCTION_LINES 70 FAIL BECAUSE \"it is one table\")'" \
    "is looser than what applies to audio, which is FINAL [policy]"
check "a limit for a function that is not there" pass "" \
    "policy 'arch_policy(FUNCTION audio_lnog MAX_FUNCTION_LINES 70 FAIL BECAUSE \"it is one table\")'" \
    "architecture_policies.cmake:13: warning: there is no function called audio_lnog, so arch_policy(FUNCTION audio_lnog MAX_FUNCTION_LINES) does nothing [policy]" \
    LAST
check "a function with a rule about types" configure "" \
    "policy 'arch_policy(FUNCTION audio_mix MAX_CLASS_LINES 70 FAIL)'" \
    "MAX_CLASS_LINES can't be for a FUNCTION. These can: MAX_FUNCTION_LINES"
check "a class with a rule about subsystems" configure "" \
    "policy 'arch_policy(CLASS Mixer MAX_DEPENDENCIES 7 FAIL)'" "MAX_DEPENDENCIES can't be for a CLASS"
two_readers='printf "%s\n" "struct Reader { int read(int x); };" "namespace low { struct Writer { int read(int x); }; }" \
        "$(long_function Reader::read 61 | tail -n +2)" \
        "$(long_function low::Writer::read 61 | tail -n +2)" >> panel/src/panel.cpp'
check "methods with the same name" build "" "$two_readers" \
    "error: Reader::read is 61 lines long" "error: low::Writer::read is 61 lines long"
check "a limit for one of the methods with the same name" build "" \
    "$two_readers && policy 'arch_policy(FUNCTION Writer::read MAX_FUNCTION_LINES 70 FAIL BECAUSE \"it is one table\")'" \
    "error: Reader::read is 61 lines long" "!Writer::read is 61 lines long"
check "a limit for all methods of a class" build "" \
    "$two_readers && policy 'arch_policy(CLASS Reader MAX_FUNCTION_LINES 70 FAIL BECAUSE \"it is one table\")'" \
    "error: low::Writer::read is 61 lines long" "!error: Reader::read is"
check "a limit for functions that all have the same name" pass "" \
    "$two_readers && policy 'arch_policy(FUNCTION read MAX_FUNCTION_LINES 70 FAIL BECAUSE \"it is one table\")'" \
    "!error:" "!warning"

# ---- How big types are -------------------------------------------------------

check "a struct with many fields" build "" \
    '{ echo "typedef struct {"; repeat 16 "    int field#;"; echo "} audio_state;"; } >> audio/src/audio.c' \
    "audio/src/audio.c:5: error: audio_state has 16 fields, and the limit is 15 [max-class-fields]"
check "a struct with enough fields" pass "" \
    '{ echo "struct audio_state {"; repeat 15 "    int field#;"; echo "};"; } >> audio/src/audio.c' "!error:"
check "fields of a struct inside another" build "" \
    '{ echo "struct audio_state {"; repeat 12 "    int field#;"
       echo "    union { int a; struct { int b, c; }; };" ; echo "    struct { int d; } last;"; echo "};"; } >> audio/src/audio.c' \
    "audio_state has 17 fields, and the limit is 15"
check "static fields and methods" pass "" \
    '{ echo "struct Meter {"; repeat 20 "    static int field#;"; echo "    int x = 0; };"; } >> panel/src/panel.cpp' "!error:"
check "a class with many methods" build "" \
    '{ echo "class Meter { public: Meter(); ~Meter(); bool operator==(const Meter&) const;"
       repeat 20 "    void read#();"; echo "    void read1(int); void more(); };"; } >> panel/src/panel.cpp' \
    "panel/src/panel.cpp:5: error: Meter has 21 methods, and the limit is 20 [max-class-methods]"
check "a class with enough methods" pass "" \
    '{ echo "class Meter { public: Meter(); ~Meter(); bool operator==(const Meter&) const;"
       repeat 20 "    void read#();"; echo "    void read1(int); };"; } >> panel/src/panel.cpp' "!error:"
check "a long class" build "" \
    '{ echo "class Meter {"; repeat 299 "    // line #"; echo "};"; } >> panel/src/panel.cpp' \
    "Meter is 301 lines long, and the limit is 300 [max-class-lines]"
check "a deep hierarchy" build "" \
    'last panel/src/panel.cpp "namespace a { template <class T, class U> class A {}; }
class B : public a::A<int, int> {};
class C : private B {};
class D : public C {};
class E : public std::string, D {};"' \
    "panel.cpp:9: error: E has 4 classes above it, and the limit is 3 [max-inheritance-depth]" "!error: D has"
check "a class with its own limit" pass "" \
    'last panel/src/panel.cpp "class A {}; class B : A {}; class C : B {}; class D : C {}; class E : D {};" &&
     policy "arch_policy(CLASS E MAX_INHERITANCE_DEPTH 4 FAIL BECAUSE \"the framework wants it\")"' "!error:"
check "a limit for a class that is not there" pass "" \
    'policy "arch_policy(CLASS Mxier MAX_CLASS_FIELDS 2 FAIL)"' "there is no class called Mxier" LAST
check "a class in a private header" build "" \
    '{ echo "struct driver {"; repeat 16 "    int field#;"; echo "};"; } >> card/src/driver.h' \
    "card/src/driver.h:3: error: driver has 16 fields"

# ---- How types are used ------------------------------------------------------

check "a bool that says what to do" pass "" \
    'policy "arch_policy(GLOBAL BOOLEAN_PARAMETER WARN)" &&
     last panel/include/panel/panel.hpp "void turn(int by, bool quickly = false);
void on(bool value);
void ask(int x, bool* answer);
void call(bool (*what)(int, int), int x);"' \
    "panel.hpp:6: warning: turn takes a bool besides other parameters [boolean-parameter]" \
    "Architecture warnings: 1, notes: 0" LAST
shared_struct='replace audio/include/kit/audio.h "int audio_mix" "struct audio_state { int volume; int levels[2]; };
int audio_set(struct audio_state* state);
int audio_mix" && last audio/src/audio.c "int audio_set(struct audio_state* state) { state->volume = 1; return 0; }"'
check "public fields" pass "" \
    "$shared_struct && policy 'arch_policy(GLOBAL PUBLIC_FIELDS WARN)' &&
     last panel/include/panel/panel.hpp 'class Meter { public: int read() const; private: int x; };
struct Hidden;' && last audio/src/audio.c 'struct inside { int x; };'" \
    "audio/include/kit/audio.h:6: warning: everyone who uses audio can change the fields of audio_state, as they are public (2 in all) [public-fields]" \
    "Architecture warnings: 1, notes: 0" LAST
use_struct() { last card/src/card.c "int card_use(struct audio_state* state);
int card_use(struct audio_state* state) { $1 }"; }
check "changing the fields of someone else" pass "" \
    "$shared_struct && policy 'arch_policy(GLOBAL FOREIGN_WRITE WARN)' && use_struct 'state->levels[1]++; return 0;'" \
    "card/src/card.c:11: warning: card changes fields of audio_state, which belongs to audio [foreign-write]" \
    "foreign-write | card | audio_state |" LAST
check "changing the fields of its own variable" pass "" \
    "$shared_struct && policy 'arch_policy(GLOBAL FOREIGN_WRITE WARN)' &&
     use_struct 'struct audio_state mine = {0}; mine.volume = state->volume; mine.levels[0] = 2; return audio_set(&mine);'" \
    "!warning"
check "a type that others may change" pass "" \
    "$shared_struct && policy 'arch_policy(GLOBAL FOREIGN_WRITE WARN)
arch_policy(CLASS audio_state FOREIGN_WRITE OFF BECAUSE \"it is a message\")' &&
     use_struct 'state->volume = 0; return 0;'" "!warning"
check "changing the fields of someone else in C++" pass "" \
    "$shared_struct && policy 'arch_policy(GLOBAL FOREIGN_WRITE WARN)' &&
     replace CMakeLists.txt 'DEPENDS kit)' 'DEPENDS kit audio)' &&
     last panel/src/panel.cpp '#include \"kit/audio.h\"
void reset(audio_state& state) { state.volume = 0; }
void fill() { audio_state mine{}; mine.volume = 1; audio_set(&mine); }'" \
    "panel/src/panel.cpp:6: warning: panel changes fields of audio_state, which belongs to audio"
check "a type that many use" pass "" \
    "$shared_struct && policy 'arch_policy(GLOBAL MAX_FIELD_USERS 0 WARN)' && use_struct 'return state->volume;'" \
    "audio.h:6: warning: 1 other subsystems use the fields of audio_state directly, and the limit is 0: card [max-field-users]" \
    LAST
interface='last panel/include/panel/panel.hpp "class Source { public: virtual ~Source() = default; virtual int next() = 0; };" &&
    last panel/src/panel.cpp "class File : public Source { int next() override { return 1; } };" &&
    policy "arch_policy(GLOBAL SINGLE_IMPLEMENTATION WARN)"'
check "an interface for one class" pass "" "$interface && git add ." \
    "panel.hpp:6: warning: only File implements Source [single-implementation]" LAST
check "an interface for a test" pass "" \
    "$interface && printf '%s\n' '#include \"panel/panel.hpp\"' 'class Fake final : public ::Source {};' > app/fake.cpp" \
    "!warning"
check "a library that everyone gets" pass "" \
    'policy "arch_policy(GLOBAL EXPOSED_LIBRARY WARN)" &&
     replace CMakeLists.txt "DEPENDS audio
    PRIVATE_DEPENDS rates vendor" "DEPENDS audio vendor
    PRIVATE_DEPENDS rates"' \
    "CMakeLists.txt:16: warning: card has vendor in its DEPENDS, which is from outside the project [exposed-library]" LAST
check "a library that only the sources use" pass "" \
    'policy "arch_policy(GLOBAL EXPOSED_LIBRARY WARN)"' "!warning"

# ---- Who calls what ----------------------------------------------------------

# Prints audio_route, which has <conditions> and calls <helpers> functions of its own.
routing_function() {
    repeat "$1" "static int step#(int x) { return x - 1; }"
    printf '%s\n' "int audio_route(int x);" "int audio_route(int x) {"
    repeat "$2" "    if (x > #) { x--; }"
    repeat "$1" "    x = step#(x);"
    printf '%s\n' "    return x;" "}"
}
# add_route <helpers> <conditions>
add_route() { routing_function "$@" >> audio/src/audio.c; }
routing="arch_policy(GLOBAL MAX_ROUTING_COMPLEXITY 50% WARN)"
check "a routing function with one helper" pass "" \
    "add_route 1 14 && policy '$routing'" \
    "audio/src/audio.c:7: warning: audio_route has a cognitive complexity of 14, and the limit is 13 for one with a function that only it calls: step0 [max-routing-complexity]" \
    "max-routing-complexity | audio:audio_route | 14 |" LAST
check "a routing function with four helpers" pass "" \
    "add_route 4 9 && policy '$routing'" \
    "audio_route has a cognitive complexity of 9, and the limit is 8 for one with 4 functions that only it calls: step0, step1, step2, step3 [" LAST
check "a routing function with many helpers" pass "" \
    "add_route 7 9 && policy '$routing'" \
    "the limit is 8 for one with 7 functions that only it calls: step0, step1, step2, step3 and 3 more ["
check "a simple routing function" pass "" "add_route 4 8 && policy '$routing'" "!warning"
check "a routing function where the limit is higher" pass "" \
    "add_route 3 14 && policy '$routing
arch_policy(SUBSYSTEM audio MAX_FUNCTION_COMPLEXITY 20 WARN 25 FAIL BECAUSE test)'" \
    "the limit is 13 for one with 3 functions that only it calls: step0, step1, step2 ["
check "a routing function where nothing limits the others" pass "" \
    "add_route 4 14 && policy '$routing
arch_policy(SUBSYSTEM audio MAX_FUNCTION_COMPLEXITY OFF BECAUSE test)'" "!warning"
check "a routing function that may be complicated" pass "" \
    "add_route 4 16 && policy '$routing
arch_policy(FUNCTION audio_route MAX_FUNCTION_COMPLEXITY 20 FAIL BECAUSE test)'" "!warning"
check "a routing function with its own limit" pass "" \
    "add_route 4 11 && policy '$routing
arch_policy(FUNCTION audio_route MAX_ROUTING_COMPLEXITY 80% WARN BECAUSE test)'" "!warning"
check "its own limit for a function without helpers" pass "" \
    "add_route 0 11 && policy '$routing
arch_policy(FUNCTION audio_route MAX_ROUTING_COMPLEXITY 80% WARN BECAUSE test)'" "!warning"
check "a routing function with two limits" build "" \
    "add_route 4 10 && policy 'arch_policy(GLOBAL MAX_ROUTING_COMPLEXITY 50% WARN 60% FAIL)'" \
    "error: audio_route has a cognitive complexity of 10, and the limit is 9 for one with 4 functions"
check "a limit that goes down faster" pass "" \
    "add_route 2 9 && policy 'arch_policy(GLOBAL MAX_ROUTING_COMPLEXITY 50% WARN HELPERS 2)'" \
    "the limit is 8 for one with 2 functions"
check "a limit that goes down more slowly" configure "" \
    "policy '$routing
arch_policy(SUBSYSTEM audio MAX_ROUTING_COMPLEXITY 50% WARN HELPERS 5)'" "is looser than what applies more widely, so it needs BECAUSE"
check "helpers that others use" pass "" \
    "add_route 2 14 && replace audio/src/audio.c 'int audio_route(int x);' 'int audio_route(int x);
int audio_other(int x);
int (*audio_what(void))(int);
int audio_other(int x) { return step0(x); }
int (*audio_what(void))(int) { return step1; }' && policy '$routing'" "!warning"
check "a method with helpers" pass "" \
    "last panel/src/panel.cpp 'namespace low {
class Meter {
public:
    int read(int x);
private:
    int
    first(int x);
    int second(int x) const { return x; }
};
int
Meter::first(int x) { return x; }
int Meter::read(int x) {
$(repeat 12 "    if (x > #) { x--; }")
    auto go = [&] { return first(x); };
    return go() + second(x);
}
}' && policy '$routing'" \
    "warning: low::Meter::read has a cognitive complexity of 12, and the limit is 11 for one with 2 functions that only it calls: low::Meter::"
check "a routing limit that isn't a percentage" configure "" \
    "policy 'arch_policy(GLOBAL MAX_ROUTING_COMPLEXITY 8 WARN)'" \
    "needs a percentage of MAX_FUNCTION_COMPLEXITY, such as 50%"
check "no number of helpers" configure "" \
    "policy 'arch_policy(GLOBAL MAX_ROUTING_COMPLEXITY 50% WARN HELPERS 0)'" "HELPERS needs a number above 0"
check "helpers for another rule" configure "" \
    "policy 'arch_policy(GLOBAL MAX_FUNCTION_LINES 40 WARN HELPERS 2)'" \
    "HELPERS is only for MAX_ROUTING_COMPLEXITY"

# add_spare <what the header next to driver.c says>
add_spare() {
    last card/src/driver.h "$1" && printf '%s\n' "int driver_spare(int x) { return x; }" \
        "int driver_twice(void);" "int driver_twice(void) { return 2 * driver_spare(1); }" >> card/src/driver.c
}
check "a function that only its own file uses" pass "" \
    "add_spare 'int driver_spare(int x);' && policy 'arch_policy(GLOBAL COULD_BE_PRIVATE WARN)'" \
    "card/src/driver.c:5: warning: other files can call driver_spare, but only its own does [could-be-private]" \
    "could-be-private | card | driver_spare |" "!driver_twice, but" "!driver_start, but" LAST
check "a function that a test uses" pass "" \
    "add_spare 'int driver_spare(int x);' && policy 'arch_policy(GLOBAL COULD_BE_PRIVATE WARN)' &&
     printf '%s\n' '#include \"../card/src/driver.h\"' 'int main(void) { return driver_spare(0); }' > app/test.c" \
    "!warning"
check "a function that is passed on" pass "" \
    "add_spare 'int driver_spare(int x);' && policy 'arch_policy(GLOBAL COULD_BE_PRIVATE WARN)' &&
     last card/src/driver.c 'int (*const driver_table[])(int) = {driver_spare};'" "!warning"
check "a function that an inline one in a header uses" pass "" \
    "add_spare 'int driver_spare(int x);
static inline int driver_least(void) { return driver_spare(0); }' &&
     policy 'arch_policy(GLOBAL COULD_BE_PRIVATE WARN)'" "!warning"
check "a public function that only its own file uses" pass "" \
    "add_spare '' && last card/include/kit/card.h 'int driver_spare(int x);' && first card/src/driver.c '#include \"kit/card.h\"' &&
     policy 'arch_policy(GLOBAL COULD_BE_PRIVATE WARN)'" "!warning"

# add_scale <more of panel.cpp>
add_scale() {
    printf '%s\n' '#pragma once' 'namespace panel { int scale(int x); }' > panel/src/scale.hpp &&
        printf '%s\n' '#include "scale.hpp"' 'int panel::scale(int x) { return 2 * x; }' > panel/src/scale.cpp &&
        replace CMakeLists.txt 'panel/src/panel.cpp' 'panel/src/panel.cpp panel/src/scale.cpp' &&
        printf '%s\n' '#include "scale.hpp"' 'namespace panel {' \
            'struct Meter { int read(int x) const; int show(int x) const { return scale(x); } };' \
            'int Meter::read(int x) const { return scale(x); }' "$1" '}' >> panel/src/panel.cpp
}
check "a function that only one class uses" pass "" \
    "add_scale '' && policy 'arch_policy(GLOBAL ONLY_USED_BY_ONE_CLASS WARN)'" \
    "panel/src/scale.cpp:2: warning: only panel::Meter calls panel::scale, but any file can [only-used-by-one-class]" LAST
check "a function that a class and others use" pass "" \
    "add_scale 'int least() { return scale(0); }' && policy 'arch_policy(GLOBAL ONLY_USED_BY_ONE_CLASS WARN)'" \
    "!warning"
check "a function that only another subsystem uses" pass "" \
    "policy 'arch_policy(SUBSYSTEM audio BELONGS_ELSEWHERE WARN)'" \
    "audio/src/audio.c:4: warning: of all the subsystems, only card calls audio_mix, not even audio itself [belongs-elsewhere]" LAST
check "a function that several subsystems use" pass "" \
    "policy 'arch_policy(GLOBAL BELONGS_ELSEWHERE WARN)' && first panel/src/panel.cpp '#include \"kit/audio.h\"' &&
     replace CMakeLists.txt 'DEPENDS kit)' 'DEPENDS card audio)' &&
     last panel/src/panel.cpp 'int hum() { return audio_mix(1, 1); }'" "!calls audio_mix"
check "no clang-query for calls" pass "-DCLANG_QUERY_EXECUTABLE=" \
    "add_route 4 14 && policy '$routing'" "as clang-query wasn't found: MAX_ROUTING_COMPLEXITY [unchecked]" LAST
check "calls that clang can't see" pass "" \
    "add_route 4 14 && policy '$routing' && last wire/src/wire.c 'int wire_outer(int x);
int wire_outer(int x) {
    int inner(int y) { return x + y; }
    return inner(1);
}'" "as clang can't compile them" "!max-routing-complexity"

check "calls inside a library that was fetched" pass "" \
    "policy '$routing' && mkdir -p build/_deps/big && echo 'struct big { int size; };
static inline int big_inner(struct big* one) { return one->size; }
static inline int big_outer(struct big* one) { return big_inner(one); }' > build/_deps/big/big.h &&
     last CMakeLists.txt 'target_include_directories(audio PRIVATE \${CMAKE_BINARY_DIR}/_deps/big)' &&
     last audio/src/audio.c '#include \"big.h\"
int audio_big(void);
int audio_big(void) { struct big one = { 1 }; return big_outer(&one); }' && configure && build &&
     grep -rq audio_big build/architecture/functions --include=*.cmake &&
     ! grep -r big_inner build/architecture/functions --include=*.cmake" "!error:"

# ---- What is easy to get wrong when calling ----------------------------------

ignorable="arch_policy(GLOBAL IGNORABLE_RESULT WARN)"
check "a result that callers can ignore" pass "" \
    "policy '$ignorable' && last audio/include/kit/audio.h '#include <stdbool.h>
enum audio_status { AUDIO_FINE };
bool audio_open(int device);
__attribute__((warn_unused_result)) bool audio_close(int device);
enum audio_status audio_flush(void);
const char* audio_error(void);' && last audio/src/audio.c 'bool audio_loose(void);
bool audio_loose(void) { return true; }'" \
    "audio/include/kit/audio.h:12: warning: audio_open returns bool, and nothing tells a caller who ignores it [ignorable-result]" \
    "audio.h:14: warning: audio_flush returns audio_status," "2. Mark audio_status itself instead" \
    "ignorable-result | audio:audio_open | |" "Architecture warnings: 2, notes: 0" LAST
check "a result that callers can ignore in C++" pass "" \
    "policy '$ignorable' && last panel/include/panel/panel.hpp 'namespace panel {
using Ok = bool;
struct LoadResult { bool operator==(const LoadResult&) const = default; };
struct [[nodiscard]] Status {};
class Store {
public:
    static LoadResult
    load(int from);
    Ok save();
    Status check();
    explicit operator bool() const;
private:
    bool secret();
};
template <class T> LoadResult parse(T from);
[[nodiscard]] bool good();
namespace detail { bool hidden(); }
}'" \
    "panel.hpp:13: warning: panel::Store::load returns LoadResult," \
    "panel.hpp:14: warning: panel::Store::save returns Ok," "panel.hpp:20: warning: panel::parse returns LoadResult," \
    "!Mark Ok itself" "Architecture warnings: 3, notes: 0" LAST
check "results of the project's own types" pass "" \
    "policy 'arch_policy(GLOBAL IGNORABLE_RESULT \"*_stage\" WARN)' && last audio/include/kit/audio.h '#include <stdbool.h>
typedef enum { AUDIO_DONE } audio_stage;
typedef audio_stage audio_step;
bool audio_open(void);
audio_step audio_next(void);'" \
    "warning: audio_next returns audio_step," "Architecture warnings: 1, notes: 0" LAST
check "results that may be ignored" pass "" \
    "policy '$ignorable
arch_policy(FUNCTION show_all IGNORABLE_RESULT OFF BECAUSE \"nobody can do anything about it\")
arch_policy(CLASS Dial IGNORABLE_RESULT OFF BECAUSE test)' &&
     last panel/include/panel/panel.hpp 'namespace panel { bool show_all(); struct Dial { bool turn(); }; }'" "!warning"
check "no clang-query for results" pass "-DCLANG_QUERY_EXECUTABLE=" "policy '$ignorable'" \
    "as clang-query wasn't found: IGNORABLE_RESULT [unchecked]" LAST
swappable="arch_policy(GLOBAL SWAPPABLE_PARAMETERS WARN)"
check "parameters that are easy to swap" pass "" \
    "policy '$swappable' && last audio/include/kit/audio.h 'void audio_resize(int width, int height);
void audio_name(int device, const char* name);' &&
     last audio/src/audio.c 'static void private_one(int width, int height) { (void)width; (void)height; }
void audio_resize(int width, int height) { private_one(width, 1); (void)height; }
void audio_name(int device, const char* name) { (void)device; (void)name; }' &&
     last panel/include/panel/panel.hpp 'namespace panel { struct Box { Box(int from,
    int to, long step); int size; private: void set(int from, int to); }; }' &&
     last panel/src/panel.cpp 'panel::Box::Box(int from,
    int to, long step) : size(to) { (void)from; (void)step; }
void panel::Box::set(int from, int to) { (void)from; (void)to; }'" \
    "audio/src/audio.c:6: warning: audio_resize takes width and height next to each other, and the compiler accepts them in any order [swappable-parameters]" \
    "panel/src/panel.cpp:5: warning: panel::Box::Box takes the 3 parameters from from to step next to each other" \
    "swappable-parameters | audio:audio_resize | width height |" "Architecture warnings: 2, notes: 0" LAST
check "parameters that everybody knows" pass "" \
    "policy '$swappable
arch_policy(FUNCTION audio_resize SWAPPABLE_PARAMETERS OFF BECAUSE test)' &&
     last audio/include/kit/audio.h 'void audio_resize(int width, int height);' &&
     last audio/src/audio.c 'void audio_resize(int width, int height) { (void)width; (void)height; }'" "!warning"

# ---- How failure is reported -------------------------------------------------

check "errors that are returned in another way" pass "" \
    "policy 'arch_policy(GLOBAL ERROR_STYLE RETURNS \"*_stage\" WARN)
arch_policy(SUBSYSTEM panel ERROR_STYLE RETURNS std::expected Verdict WARN BECAUSE test)' &&
     last audio/include/kit/audio.h '#include <stdbool.h>
enum audio_stage { AUDIO_DONE };
enum audio_error { AUDIO_BAD };
typedef enum audio_stage audio_step;
enum audio_stage audio_one(void);
audio_step audio_two(void);
bool audio_three(void);
enum audio_error audio_four(void);
const enum audio_error* audio_five(void);' && last audio/src/audio.c 'enum audio_error audio_six(void);
enum audio_error audio_six(void) { return AUDIO_BAD; }' &&
     last panel/include/panel/panel.hpp 'namespace panel {
struct Verdict {};
struct LoadResult {};
Verdict judge();
const LoadResult& last();
class Store { public: LoadResult load(int x); LoadResult load(char x); private: LoadResult secret(); };
}' && last card/src/driver.h 'struct Verdict { int x; }; struct Verdict card_judge(void);'" \
    "audio/include/kit/audio.h:17: warning: audio_four returns audio_error, but audio should return *_stage for errors [error-style]" \
    "panel.hpp:11: warning: panel::Store::load returns LoadResult, but panel should return std::expected or Verdict for errors [" \
    "1. Return std::expected or Verdict instead." "error-style | audio:audio_four | returns audio_error |" \
    "Architecture warnings: 2, notes: 0" LAST
throws='#include <new>
#include <stdexcept>
namespace panel {
struct Own : std::invalid_argument { using std::invalid_argument::invalid_argument; };
struct Other {};
enum class Code { BAD };'
check "throwing something else" pass "" \
    "policy 'arch_policy(GLOBAL ERROR_STYLE THROWS std::invalid_argument WARN)' && last panel/src/panel.cpp '$throws
void fine(int x) { if (x > 1) { throw std::invalid_argument(\"x\"); } throw Own(\"x\"); }
void bad_one() { throw std::runtime_error(\"x\"); }
void bad_two() { throw Code::BAD; }
void bad_three() { throw 3; }
void bad_four() { Other other; throw other; }
void bad_five() { try { fine(1); } catch (const std::bad_alloc& e) { throw; } }
void bad_six() { try { auto f = [] { throw Other(); }; f(); } catch (...) {} }
void bad_seven() { try { throw std::runtime_error(\"x\"); } catch (const std::logic_error& e) {} }
template <class T> void bad_eight(T t) { throw t; }
void use() { bad_eight(Other()); bad_eight(Own(\"x\")); }
}' && last panel/include/panel/panel.hpp '#include <stdexcept>
inline void in_header() { throw std::out_of_range(\"x\"); }'" \
    "panel/src/panel.cpp:12: warning: panel::bad_one throws std::runtime_error, but panel should only throw std::invalid_argument [error-style]" \
    "panel::bad_two throws Code," "panel::bad_three throws something that isn't a class," \
    "panel::bad_four throws Other," "panel.cpp:16: warning: panel::bad_five passes on std::bad_alloc," \
    "1. Catch it here, and add what the caller needs to know. Throw std::invalid_argument instead, or a type that derives from it." \
    "panel::bad_six throws Other," "panel::bad_seven throws std::runtime_error," "panel::bad_eight throws Other," \
    "panel.hpp:7: warning: in_header throws std::out_of_range," "!panel::fine throws" \
    "error-style | panel:panel::bad_one | throws std::runtime_error |" \
    "Architecture warnings: 9, notes: 0" LAST
check "throwing what is agreed" pass "" \
    "policy 'arch_policy(GLOBAL ERROR_STYLE THROWS \"std::*_argument\" Code WARN)' && last panel/src/panel.cpp '$throws
void one() { throw Own(\"x\"); }
void two() { throw Code::BAD; }
void three() { try { one(); } catch (...) { throw; } }
void four() { try { one(); } catch (const Own& e) { throw; } }
void five() { try { throw Other(); } catch (...) {} }
void six() { try { throw std::runtime_error(\"x\"); } catch (const Other& o) {} catch (const std::exception& e) {} }
void seven() { try { try { one(); } catch (const std::bad_alloc& e) { throw; } } catch (const std::exception& e) {} }
void eight() { throw; }
}'" "!warning"
check "throwing where nothing may" build "" \
    "policy 'arch_policy(GLOBAL ERROR_STYLE RETURNS \"{Subsystem}Status\" THROWS NOTHING FAIL)' &&
     last panel/src/panel.cpp 'void one() { throw 1; }
void two() { try { one(); } catch (...) { throw; } }'" \
    "error: one throws something that isn't a class, but panel should throw nothing [error-style]" \
    "1. Return PanelStatus instead." "!two throws" "!two passes"
check "throwing in subsystems that differ" pass "" \
    "policy 'arch_policy(GLOBAL ERROR_STYLE THROWS NOTHING WARN)
arch_policy(SUBSYSTEM panel ERROR_STYLE THROWS int* std::exception WARN BECAUSE test)' &&
     last panel/src/panel.cpp '#include <stdexcept>
void one() { throw std::runtime_error(\"x\"); }' && last rates/include/kit/rates.h '#ifdef __cplusplus
inline void two() { throw 1; }
#endif'" \
    "warning: two throws something that isn't a class, but rates should throw nothing [" \
    "Architecture warnings: 1, notes: 0" LAST
check "an error that is returned where they are thrown" pass "" \
    "policy 'arch_policy(GLOBAL ERROR_STYLE RETURNS NOTHING THROWS std::exception WARN)' &&
     last panel/include/panel/panel.hpp 'struct LoadResult {}; LoadResult load(); bool good();'" \
    "warning: load returns LoadResult, but panel should return no errors [" "1. Throw std::exception instead." \
    "Architecture warnings: 1, notes: 0" LAST
check "results of the types for errors" pass "" \
    "policy '$ignorable
arch_policy(GLOBAL ERROR_STYLE RETURNS \"*_stage\" WARN)' && last audio/include/kit/audio.h 'enum audio_stage { AUDIO_DONE };
enum audio_stage audio_next(void);'" \
    "audio_next returns audio_stage, and nothing tells" "Architecture warnings: 1, notes: 0" LAST
check "no clang-query for errors" pass "-DCLANG_QUERY_EXECUTABLE=" \
    "policy 'arch_policy(GLOBAL ERROR_STYLE RETURNS bool THROWS NOTHING WARN)' &&
     last audio/include/kit/audio.h 'enum audio_error { AUDIO_BAD }; enum audio_error audio_fail(void);'" \
    "as clang-query wasn't found: ERROR_STYLE [unchecked]" "audio_fail returns audio_error," LAST
check "no clang-query, and errors are only returned" pass "-DCLANG_QUERY_EXECUTABLE=" \
    "policy 'arch_policy(GLOBAL ERROR_STYLE RETURNS bool WARN)'" "!warning"
check "an accepted error" pass "" \
    "policy 'arch_policy(GLOBAL ERROR_STYLE THROWS NOTHING WARN)' && mkdir -p conf &&
     echo 'error-style | panel:one | throws int_error | its caller catches it' > conf/architecture_accepted.txt &&
     last panel/src/panel.cpp 'struct int_error {}; struct other_error {};
void one(int x) { if (x > 1) { throw int_error(); } throw other_error(); }'" \
    "one throws other_error," "!one throws int_error" "Architecture warnings: 1, notes: 0" LAST

# ---- Who owns what -----------------------------------------------------------

owns='#include <memory>
#include <new>
struct Base { virtual ~Base() = default; };
struct Part : Base { Part() {} };'
check "new and delete" pass "" \
    "policy 'arch_policy(GLOBAL RAW_OWNERSHIP WARN)' && last panel/src/panel.cpp '$owns
Part* bad_one() { return new Part; }
int* bad_two(int n) { return new int[n]; }
void bad_three(Part* p) { delete p; }
void bad_four(int* p) { delete[] p; }
int* bad_five() { return new (std::nothrow) int; }
template <class T> T* bad_six() { return new T; }
void bad_seven() { delete bad_six<int>(); }
void bad_eight() { auto f = [] { return new int; }; auto g = [] { return new int; }; g(); f(); }
int* made = [] { return new int; }();
struct Holder { int* p = new int; };
struct Owner {
    Owner() : p(new int) {}
    ~Owner() { delete p; }
    int* p;
};' && last panel/include/panel/panel.hpp 'inline int* in_header() { return new int; }'" \
    "panel/src/panel.cpp:9: warning: bad_one makes something with new, so somebody has to remember to delete it [raw-ownership]" \
    "1. Make it with std::make_unique, or std::make_shared if several own it, and pass that on." \
    "raw-ownership | panel:bad_one | new |" "bad_two makes" \
    "panel/src/panel.cpp:11: warning: bad_three deletes something itself, so" \
    "1. Have a std::unique_ptr own it from where it is made" \
    "bad_four deletes" "bad_five makes" "bad_six makes" "bad_seven deletes" "bad_eight makes" \
    "panel.cpp:17: warning: panel/src/panel.cpp makes" "panel.cpp:18: warning: Holder makes" \
    "panel.cpp:20: warning: Owner::Owner makes" "panel.cpp:21: warning: Owner::~Owner deletes" \
    "panel.hpp:6: warning: in_header makes" "Architecture warnings: 13, notes: 0" LAST
check "what a smart pointer owns" pass "" \
    "policy 'arch_policy(GLOBAL RAW_OWNERSHIP WARN)' && last panel/src/panel.cpp '$owns
struct Arena {};
void* operator new(std::size_t, Arena&);
std::unique_ptr<Part> one() { return std::unique_ptr<Part>(new Part); }
std::unique_ptr<Base> two() { std::unique_ptr<Base> p{new Part}; p.reset(new Part); return p; }
std::shared_ptr<Base> three() { std::shared_ptr<Base> p(new Part); p.reset(new Part); return p; }
void four(std::unique_ptr<Part>* p) { p->reset(new Part); }
auto five() { return std::unique_ptr<int, void (*)(int*)>(new int, nullptr); }
int* six(void* place) { return new (place) int; }
template <class T> void seven() { std::unique_ptr<T> a(new T); std::unique_ptr<T> b{new T}; a.reset(new T); }
template <class T> struct Many { std::unique_ptr<T> p; Many() : p(new T) {} void again() { p.reset(new T); } };
void eight() { seven<Part>(); Many<Part> many; many.again(); }
struct Plain { void operator delete(void* p) { ::operator delete(p); } };'" "!raw-ownership"
check "a class and a function that may own" pass "" \
    "policy 'arch_policy(GLOBAL RAW_OWNERSHIP FAIL)
arch_policy(CLASS Pool RAW_OWNERSHIP OFF BECAUSE \"it is what the others use\")
arch_policy(FUNCTION handed_over RAW_OWNERSHIP WARN BECAUSE \"a library deletes it\")' &&
     last panel/src/panel.cpp 'struct Pool {
    Pool() : p(new int) {}
    ~Pool() { delete p; }
    int* p;
    int* spare = new int;
};
int* handed_over() { return new int; }'" \
    "warning: handed_over makes something with new" "!Pool" "!error:" "Architecture warnings: 1, notes: 0" LAST
check "new that stops the build" build "" \
    "policy 'arch_policy(GLOBAL RAW_OWNERSHIP FAIL)' && last panel/src/panel.cpp 'int* one() { return new int; }'" \
    "panel.cpp:5: error: one makes something with new"
check "an accepted delete" pass "" \
    "policy 'arch_policy(GLOBAL RAW_OWNERSHIP WARN)' && mkdir -p conf &&
     echo 'raw-ownership | panel:one | delete | a library made it' > conf/architecture_accepted.txt &&
     last panel/src/panel.cpp 'int* one(int* p) { delete p; return new int; }'" \
    "one makes something" "!one deletes" "Architecture warnings: 1, notes: 0" LAST
check "C has no new" pass "" \
    "policy 'arch_policy(GLOBAL RAW_OWNERSHIP WARN)' && last audio/src/audio.c '#include <stdlib.h>
void audio_one(void) { int *new = malloc(4); int *delete = new; free(delete); }'" "!raw-ownership"
check "no clang-query for new" pass "-DCLANG_QUERY_EXECUTABLE=" \
    "policy 'arch_policy(GLOBAL RAW_OWNERSHIP WARN)'" "as clang-query wasn't found: RAW_OWNERSHIP [unchecked]" LAST

pointers="arch_policy(GLOBAL UNDOCUMENTED_POINTER WARN)"
check "pointers without a comment in C" pass "" \
    "policy '$pointers' && last audio/include/kit/audio.h '/** A buffer. */
struct audio_buffer {
    int count;
    /** Until audio_stop(). */
    const char *fine_one;
    char *fine_two;
    int size; // how many
    char *bad_one;
    char *fine_three; /* the caller has it */
    char *bad_two;

    /*
     * Both belong to the caller.
     */
    char *fine_four, *fine_five;
    // ----
    int gap;
    // ----
    char *bad_three;
    char *bad_four[3];
    void (*fine_six)(void *);
    struct audio_buffer
        *bad_five;
};
typedef char *audio_text;
typedef struct { audio_text bad_six; int number; } audio_plain;' &&
     last audio/src/audio.c 'struct audio_private { char *unseen; };'" \
    "audio.h:17: warning: audio_buffer::bad_one is a pointer, and no comment says who owns what it refers to [undocumented-pointer]" \
    "2. Hold the value itself, if it belongs to the audio_buffer." "undocumented-pointer | audio:audio_buffer::bad_one | |" \
    "::bad_two is" "::bad_three is" "::bad_four is" "::bad_five is" "audio_plain::bad_six is a pointer" \
    "!fine_" "!unseen" "Architecture warnings: 6, notes: 0" LAST
check "pointers without a comment in C++" pass "" \
    "policy '$pointers
arch_policy(CLASS Handle UNDOCUMENTED_POINTER OFF BECAUSE \"it only refers to things\")' &&
     last panel/include/panel/panel.hpp '#include <functional>
#include <memory>
#include <string_view>
#include <vector>
namespace panel {
class Shown {
public:
    explicit Shown(int& number);
    std::vector<int*> fine_one;
    std::unique_ptr<int> fine_two;
    std::function<int*(int)> fine_three;
    static constexpr std::string_view fine_four = \"x\";
    static int* fine_five;
    int Shown::*fine_six;

private:
    int& bad_one;
    std::string_view bad_two;
    std::reference_wrapper<int> bad_three;
    using Text = const std::string_view;
    Text bad_four;
    int* bad_five = nullptr;
    int* fine_seven{nullptr}; // as long as this
};
struct Handle { int* fine_eight; };
namespace detail { struct Hidden { int* fine_nine; }; }
}'" \
    "Shown::bad_one is a reference," "Shown::bad_two is a string_view," "Shown::bad_three is a reference_wrapper," \
    "Shown::bad_four is a string_view," "Shown::bad_five is a pointer," \
    "2. Hold the value itself, or a std::unique_ptr to it, if it belongs to the panel::Shown." \
    "!fine_" "Architecture warnings: 5, notes: 0" LAST
check "an accepted pointer" pass "" \
    "policy '$pointers' && mkdir -p conf &&
     echo 'undocumented-pointer | audio:audio_name::text |  | it is always a literal' > conf/architecture_accepted.txt &&
     last audio/include/kit/audio.h 'struct audio_name { const char *text; };'" "!warning"
check "no ctags for pointers" pass "-DCTAGS_EXECUTABLE=" \
    "policy '$pointers'" "UNDOCUMENTED_POINTER" "[unchecked]" LAST
check "the preset and ownership" pass "" \
    "policy 'arch_preset(recommended)' && last panel/src/panel.cpp 'static int* one() { return new int; }
int panel_two(); int panel_two() { return *one(); }' &&
     last audio/include/kit/audio.h '// A name.
struct audio_name {
    const char *text;
};'" \
    "warning: one makes something with new" "Architecture warnings: 6, notes: 4" LAST

# ---- Namespaces --------------------------------------------------------------

own_space="arch_policy(GLOBAL OWN_NAMESPACE WARN)"
check "C++ outside its namespace" pass "" \
    "policy '$own_space' && last panel/include/panel/panel.hpp '#include <chrono>
using namespace std;
struct Loose { void run(); int x; };
enum Kind { FIRST };
namespace kit { namespace audio { int spy(); int spy2(); int spy3(); int spy4(); int spy5(); } }
namespace other { int one(); }' &&
     last panel/src/panel.cpp 'int leak() { return 1; }'" \
    "panel/src/panel.cpp:5: warning: leak, Loose and Kind of panel are in no namespace, and not in panel [own-namespace]" \
    "panel.hpp:10: warning: spy, spy2, spy3 and 2 more of panel are in the namespace kit::audio, which is that of audio, and not in panel [" \
    "code in there can use all of audio without naming it" "Move it to audio, if that is where it belongs." \
    "panel.hpp:11: warning: one of panel is in the namespace other, and not in panel [" \
    "panel.hpp:7: warning: a header of panel has using namespace std [" \
    "own-namespace | panel:global | 3 |" "own-namespace | panel:kit::audio | 5 |" \
    "Architecture warnings: 4, notes: 0" LAST
check "C++ in its namespace" pass "" \
    "policy '$own_space' && last panel/include/panel/panel.hpp '#include <chrono>
namespace panel { using namespace std::chrono_literals; namespace inner { struct Part {}; } using namespace inner; }
template <> struct std::hash<panel::Part> {};
namespace std { template <> struct hash<char**> {}; }
extern \"C\" { int c_one(int);
#define TWICE(x) ((x) + (x))
struct c_two { int y; };
}
extern \"C\" int c_three();' &&
     last panel/src/panel.cpp 'namespace { int hidden() { return 1; } }
static int mine() { return hidden(); }
constexpr int kMost = 3;
using namespace std;
namespace panel::detail { int fine() { struct Local {}; return mine() + kMost; } }
int c_three() { return TWICE(1); }' && replace panel/src/panel.cpp 'int c_three' 'extern \"C\" int c_three'" "!warning"
check "the namespace of a library" pass "" \
    "policy '$own_space' && replace CMakeLists.txt 'add_subsystem(panel' 'add_subsystem(panel
    LIBRARY desk'  && last panel/include/panel/panel.hpp 'namespace desk::panel { void fine(); }
namespace desk { void not_fine(); }'" \
    "show of panel is in the namespace panel, and not in desk::panel [" \
    "not_fine of panel is in the namespace desk, and not in desk::panel [" "Architecture warnings: 2, notes: 0" LAST
check "another namespace" pass "" \
    "policy 'arch_policy(GLOBAL OWN_NAMESPACE \"ui::{Subsystem}\" \"{subsystem}\" FAIL)' &&
     last panel/include/panel/panel.hpp 'namespace ui::Panel::more { void fine(); }'" "!error:"
check "more outside a namespace than was accepted" pass "" \
    "policy '$own_space' && mkdir -p conf && echo 'own-namespace | panel:global | 1 | it was there before' > conf/architecture_accepted.txt &&
     last panel/include/panel/panel.hpp 'void one();' && configure && build > first 2>&1 && ! grep 'warning:' first &&
     last panel/include/panel/panel.hpp 'void two();'" \
    "one and two of panel are in no namespace" "own-namespace | panel:global | 2 |" LAST

# ---- What can't be measured --------------------------------------------------

check "no clang-tidy" pass "-DCLANG_TIDY_EXECUTABLE=/bin/true" "true" \
    "these rules can't be checked, as clang-tidy wasn't found: MAX_FUNCTION_LINES, MAX_FUNCTION_COMPLEXITY, MAX_FUNCTION_NESTING, MAX_FUNCTION_PARAMETERS [unchecked]" \
    "!Measuring" LAST
check "types without clang-tidy" build "-DCLANG_TIDY_EXECUTABLE=/bin/true" \
    '{ echo "struct audio_state {"; repeat 16 "    int field#;"; echo "};"; } >> audio/src/audio.c' \
    "audio_state has 16 fields"
check "functions without ctags" build "-DCTAGS_EXECUTABLE=/bin/true" "$add_long" "audio_long is 61 lines long"
check "neither of them" pass "-DCTAGS_EXECUTABLE=/bin/true -DCLANG_TIDY_EXECUTABLE=/bin/true" \
    "$add_long" "as ctags wasn't found" "as clang-tidy wasn't found" "!is 61 lines long" LAST
check "no clang-query" pass "-DCLANG_QUERY_EXECUTABLE=" \
    'policy "arch_policy(GLOBAL FOREIGN_WRITE WARN)"' \
    "as clang-query wasn't found: FOREIGN_WRITE [unchecked]" LAST
check "no clang-query, and no need for it" pass "-DCLANG_QUERY_EXECUTABLE=" "true" "!warning"
check "code that only GCC compiles" pass "" \
    'last audio/src/audio.c "int audio_outer(int x);
int audio_outer(int x) {
    int inner(int y) { return x + y; }
    return inner(1);
}"' \
    "audio/src/audio.c:1: warning: the functions in this and other files can't all be checked (1 in all), as clang can't compile them: audio/src/audio.c:7: " \
    "[unchecked]" LAST
check "options that only GCC has" pass "" \
    'last CMakeLists.txt "target_compile_options(kit PRIVATE -fanalyzer -fno-tree-vectorize)"' "!error:" "!warning"
check "a unity build" pass "-DCMAKE_UNITY_BUILD=ON" "true" \
    "compile_commands.json doesn't have it, which is so for unity builds" LAST

# ---- What is offered: names and comments -------------------------------------

check "a public name without its subsystem" pass "" \
    'policy "arch_policy(GLOBAL PUBLIC_NAMES \"{subsystem}_{lower_case}\" \"{subsystem}::*\" WARN)" &&
     replace audio/include/kit/audio.h "int audio_mix" "typedef struct audio_state audio_state;
struct mixer { int volume; };
enum audio_mode { AUDIO_ON };
extern int audio_Level;
int start(int volume);
int audio_mix" && last panel/include/panel/panel.hpp "namespace panel { struct Meter { int read(); }; namespace detail { int helper(); } }
int loose();
template <> struct std::hash<panel::Meter> {};"' \
    "audio/include/kit/audio.h:7: warning: mixer doesn't fit how the public functions, types and variables of audio are called: {subsystem}_{lower_case} or {subsystem}::* [public-names]" \
    "warning: audio_Level doesn't fit" "warning: start doesn't fit" \
    "panel.hpp:7: warning: loose doesn't fit" "public-names | audio | mixer |" \
    "Architecture warnings: 4, notes: 0" LAST
check "public constants" build "" \
    'policy "arch_policy(GLOBAL PUBLIC_CONSTANT_NAMES \"{LIBRARY}_*\" \"{library}::*\" \"k{CamelCase}\" FAIL)" &&
     replace audio/include/kit/audio.h "#include" "#ifndef AUDIO_H
#define AUDIO_H
#endif
#define KIT_ONE 1
#define AUDIO_TWO 2
#define AUDIO_CALL(x) (x)
enum audio_mode { AUDIO_ON, KIT_OFF };
static const int kMost = 4;
static const int most = 5;
#include" && last panel/include/panel/panel.hpp "namespace panel { enum class Mode { On }; enum Old { Off }; struct S { enum { In }; }; }"' \
    "audio.h:6: error: AUDIO_TWO doesn't fit how the public constants and macros of audio are called: {LIBRARY}_* or {library}::* or k{CamelCase} [public-constant-names]" \
    "error: AUDIO_CALL doesn't fit" "error: AUDIO_ON doesn't fit" "error: most doesn't fit" \
    "!AUDIO_H doesn't" "!KIT_O" "!kMost doesn't" "!On doesn't" "!Off doesn't" "!In doesn't"
check "a public function without a comment" pass "" \
    'policy "arch_policy(SUBSYSTEM audio UNDOCUMENTED_API WARN)" &&
     replace audio/include/kit/audio.h "int audio_mix(int left, int right);" "/** Adds the sides. */
int audio_mix(int left, int right);

int audio_bare(int x);

/**
 *
 */
int audio_empty(int x);

// These two stop it.
int audio_stop(int x);
int
audio_halt(int x);

/*
   A comment without stars.

   And a blank line.
*/
struct audio_state { int volume; };

int audio_wait(int x);  ///< Waits for x.
#define AUDIO_TWICE(x) (2 * (x))"' \
    "audio/include/kit/audio.h:9: warning: audio_bare is public, but no comment says what it is for [undocumented-api]" \
    "audio.h:14: warning: audio_empty is public" "!audio_mix is" "!audio_stop is" "!audio_halt is" \
    "!audio_state is" "!audio_wait is" "audio.h:29: warning: AUDIO_TWICE is public" \
    "Architecture warnings: 3, notes: 0" LAST
check "methods without a comment" pass "" \
    'policy "arch_policy(SUBSYSTEM panel UNDOCUMENTED_API WARN)" &&
     last CMakeLists.txt "target_compile_features(panel PUBLIC cxx_std_20)" &&
     replace panel/include/panel/panel.hpp "std::string show();" "std::string show();  // Says how the card is.
// Something that can be read.
struct Reader {
    virtual ~Reader();
    // Reads it.
    virtual int read() = 0;

    int peek();
};

// A dial.
struct Dial : Reader {
    int read() override;

    int turn();
private:
    int inside();
};
// What can be read.
template <typename T> concept Readable = requires(T value) {
    value.look();
};"' \
    "panel.hpp:11: warning: panel::Reader::peek is public" "panel.hpp:18: warning: panel::Dial::turn is public" \
    "Architecture warnings: 2, notes: 0" LAST

# ---- What files are called and where they are --------------------------------

# The program has to fit as well.
check "names and places that fit" pass "" \
    'mkdir app/src && mv app/main.cpp app/src/app.cpp && replace CMakeLists.txt app/main.cpp app/src/app.cpp &&
     policy "arch_policy(GLOBAL FILE_NAMES \"{lower_case}.c\" \"{lower_case}.h\" \"{subsystem}.*pp\" FAIL)
arch_policy(GLOBAL SOURCE_PATHS \"{subsystem}/src/*\" FAIL)
arch_policy(GLOBAL PUBLIC_HEADER_PATHS \"{subsystem}/include/{library}/*\" FAIL)
arch_policy(GLOBAL PRIVATE_HEADER_PATHS \"*/src/*.h\" FAIL)"' "!error:" "!warning"
check "names and places that don't fit" build "" \
    'policy "arch_policy(GLOBAL FILE_NAMES \"{subsystem}*\" WARN)
arch_policy(GLOBAL SOURCE_PATHS \"*/source/*\" FAIL)
arch_policy(GLOBAL PUBLIC_HEADER_PATHS \"*/public/*\" WARN)
arch_policy(GLOBAL PRIVATE_HEADER_PATHS \"{subsystem}/*/driver.h\" INFO)" &&
     cp card/src/driver.h app/unowned.h' \
    "audio/src/audio.c:1: error: this isn't where the source files of audio are: */source/* [source-paths]"
check "names and places that only warn" pass "" \
    'policy "arch_policy(GLOBAL FILE_NAMES \"{subsystem}*\" WARN)
arch_policy(GLOBAL PUBLIC_HEADER_PATHS \"*/include/*\" WARN)
arch_policy(SUBSYSTEM audio PUBLIC_HEADER_PATHS \"*/public/*\" WARN BECAUSE \"it is new\")
arch_policy(GLOBAL PRIVATE_HEADER_PATHS \"{subsystem}/*/d*.h\" INFO)" &&
     mkdir spare && cp card/src/driver.h spare/unowned.h && cp card/src/driver.h card/src/extra.h' \
    "card/src/driver.c:1: warning: driver.c doesn't fit how the files of card are called: {subsystem}* [file-names]" \
    "card/src/driver.h:1: warning: driver.h doesn't fit" "wire/src/detail.h:1: warning" \
    "audio.h:1: warning: this isn't where the public headers of audio are: */public/* [public-header-paths]" \
    "app/main.cpp:1: warning: main.cpp doesn't fit how the files of app are called: {subsystem}*" \
    "file-names | card | card/src/driver.c |" "!unowned" "Architecture warnings: 7, notes: 2" LAST
check "a new private header" pass "" \
    'policy "arch_policy(SUBSYSTEM card FILE_NAMES \"card*\" \"driver*\" WARN)" && configure && build &&
     sleep 1 && echo "#pragma once" > card/src/other.h && first card/src/card.c "#include \"other.h\""' \
    "card/src/other.h:1: warning: other.h doesn't fit" LAST

# ---- What is there twice -----------------------------------------------------

# Prints a function called <name> that goes through <data>.
counting_function() {
    echo "int $1(const int* $2, int size);

/* Has nothing to do with /* what is \"counted\". */
int $1(const int* $2, int size) {
    int found = 0;
    for (int i = 0; i < size; i++) {
        if ($2[i] == ';' || $2[i] == '\"') {
            found += $3;  // a comment, $1
        }
        if ($2[i] == '[') {

            found -= 2;
        }
    }
    int rest = size - found;
    return rest > 0 ? rest * found : -1;
}"
}
copies='counting_function audio_count data 1 >> audio/src/audio.c &&
    counting_function card_count values 7 >> card/src/card.c &&
    replace card/src/card.c "        if (values[i] == '"'['"') {" "
        // Another one.
        if (values[ i ]=='"'['"')
        {"'
check "a copy with other names" pass "" \
    "$copies && policy 'arch_policy(GLOBAL MAX_COPIED_LINES 9 WARN)'" \
    "card/src/card.c:10: warning: 10 lines from here are the same, except for some names, as those from audio/src/audio.c:5, and the limit is 9 [max-copied-lines]" \
    "max-copied-lines | card/src/card.c audio/src/audio.c | 10 |" "Architecture warnings: 1, notes: 0" LAST
check "a copy with two limits" build "" \
    "$copies && policy 'arch_policy(GLOBAL MAX_COPIED_LINES 5 WARN 9 FAIL)'" \
    "error: 10 lines from here" "and the limit is 9"
check "a copy between two limits" pass "" \
    "$copies && policy 'arch_policy(GLOBAL MAX_COPIED_LINES 5 WARN 10 FAIL)'" \
    "warning: 10 lines from here" "and the limit is 5"
check "a copy that is short enough" pass "" \
    "$copies && policy 'arch_policy(GLOBAL MAX_COPIED_LINES 10 FAIL)'" "!error:"
check "a copy in a subsystem with another limit" build "" \
    "$copies && policy 'arch_policy(GLOBAL MAX_COPIED_LINES 10 FAIL)
arch_policy(SUBSYSTEM audio MAX_COPIED_LINES 5 FAIL)'" "error: 10 lines from here" "and the limit is 5"
check "a copy in a subsystem without a limit" pass "" \
    "$copies && policy 'arch_policy(GLOBAL MAX_COPIED_LINES 5 FAIL)
arch_policy(SUBSYSTEM audio MAX_COPIED_LINES OFF BECAUSE \"it comes from somewhere else\")'" "!error:"
check "several copies in one file" pass "" \
    'for n in one two three; do counting_function audio_$n data 1; done >> audio/src/audio.c &&
     policy "arch_policy(GLOBAL MAX_COPIED_LINES 9 WARN)"' \
    "audio/src/audio.c:22: warning: 10 lines from here are the same, except for some names, as those from audio/src/audio.c:5, and the limit is 9. There are 2 such pieces, with 20 lines in all" \
    "max-copied-lines | audio/src/audio.c | 20 |" "Architecture warnings: 1, notes: 0" LAST
check "code that is only shaped the same" pass "" \
    'policy "arch_policy(GLOBAL MAX_COPIED_LINES 3 FAIL)" &&
     repeat 30 "%define AUDIO_A# #" | tr % "#" >> audio/src/audio.c && repeat 30 "%define CARD_B# (#)" | tr % "#" >> card/src/card.c &&
     { echo "enum audio_all {"; repeat 30 "    AUDIO_E# = #,"; echo "};"; } >> audio/src/audio.c &&
     { echo "enum card_all {"; repeat 30 "    CARD_F# = 1#,"; echo "};"; } >> card/src/card.c &&
     { echo "struct audio_all_of {"; repeat 9 "    int left#;"; echo "};"; } >> audio/src/audio.c &&
     { echo "struct card_all_of {"; repeat 9 "    long right#;"; echo "};"; } >> card/src/card.c' "!error:"
check "a constant that is defined twice" pass "" \
    'policy "arch_policy(GLOBAL REPEATED_DEFINITION WARN)" &&
     last audio/src/audio.c "#define TRIES 4
#define PLACE 1
#define EMPTY
static const int most = 9;
static const char* const names[] = {
    0};" &&
     last card/src/card.c "#define TRIES   4 // times
#define PLACE 2
#define EMPTY
static const char* const names[] = {
    0};" && last panel/src/panel.cpp "namespace { constexpr int most{9}; }" &&
     last card/src/driver.c "#define FRAME_SIZE 9"' \
    "card/src/card.c:10: warning: TRIES is defined here and at audio/src/audio.c:5, with the same value [repeated-definition]" \
    "wire/src/frame.h:2: warning: FRAME_SIZE is defined here and at card/src/driver.c:5, with different values" \
    "panel/src/panel.cpp:5: warning: most is defined here and at audio/src/audio.c:8, with the same value" \
    "!PLACE is" "!EMPTY is" "!names is" "Architecture warnings: 3, notes: 0" LAST
check "a type that is defined twice" pass "" \
    'policy "arch_policy(GLOBAL REPEATED_DEFINITION WARN)" &&
     last audio/src/audio.c "struct point { int x; int y; };
struct other { int a; };
typedef struct { int hour; int minute; int second; } moment;
enum colour { RED, GREEN };" &&
     last card/src/card.c "struct point { int x; int y; };
struct other { long b; };
typedef struct { int hour; int minute; } moment;
struct point;
enum colour { RED, GREEN };"' \
    "card/src/card.c:10: warning: point is defined here and at audio/src/audio.c:5, with the same contents [repeated-definition]" \
    "card/src/card.c:12: warning: moment is defined here and at audio/src/audio.c:7, and they have 2 of 3 parts in common" \
    "card/src/card.c:14: warning: colour is defined here" "!other is" "Architecture warnings: 3, notes: 0" LAST
check "definitions without ctags" pass "-DCTAGS_EXECUTABLE=/bin/true" \
    "$copies && policy 'arch_policy(GLOBAL REPEATED_DEFINITION WARN)
arch_policy(GLOBAL MAX_COPIED_LINES 9 WARN)' && $no_type_limits" \
    "as ctags wasn't found: REPEATED_DEFINITION [unchecked]" "warning: 10 lines from here" LAST
check "files with nothing to do" pass "" \
    "policy 'arch_policy(GLOBAL MAX_COPIED_LINES 9 WARN)
arch_policy(GLOBAL REPEATED_DEFINITION WARN)' && configure && build && build > again &&
     ! grep -E 'Configuring|Checking' again && sleep 1 && last card/src/driver.h '#define FRAME_SIZE 8'" \
    "wire/src/frame.h:2: warning: FRAME_SIZE is defined here and at card/src/driver.h:3, with the same value" LAST

# ---- The preset --------------------------------------------------------------

check "the preset" pass "" \
    "$copies && last audio/src/audio.c 'static int calls;
int audio_twice(int x);
int audio_twice(int x) { return x * ++calls; }' &&
     last panel/src/panel.cpp 'namespace { constexpr int kMost = 9; }' && last card/src/driver.c 'static const int kMost = 9;' &&
     policy 'arch_preset(recommended)'" \
    "warning: audio_mix is public, but no comment says what it is for [undocumented-api]" \
    "[hidden-state]" "Architecture warnings: 5, notes: 3" LAST
check "the preset has limits" pass "" \
    "long_function audio_long 20 >> audio/src/audio.c && long_function card_long 20 >> card/src/card.c &&
     { echo '// These do things.'; repeat 15 'int audio_do#(void);'; } > audio/include/kit/more.h &&
     replace CMakeLists.txt 'PUBLIC_HEADERS audio/include/kit/audio.h' 'PUBLIC_HEADERS audio/include/kit/audio.h audio/include/kit/more.h' &&
     policy 'arch_preset(recommended)'" \
    "warning: audio offers 16 functions, and the limit is 15 [max-public-functions]" \
    "and the limit is 10 [max-copied-lines]"
check "the preset has a second limit" build "" \
    "{ echo '// These do things.'; repeat 25 'int audio_do#(void);'; } > audio/include/kit/more.h &&
     replace CMakeLists.txt 'PUBLIC_HEADERS audio/include/kit/audio.h' 'PUBLIC_HEADERS audio/include/kit/audio.h audio/include/kit/more.h' &&
     policy 'arch_preset(recommended)'" \
    "error: audio offers 26 functions, and the limit is 25 [max-public-functions]"
check "the preset stops the build" build "" \
    'last audio/src/audio.c "int audio_state;" && policy "arch_preset(recommended)"' \
    "[writable-global]" "error:"
check "a policy instead of the preset" pass "" \
    'policy "arch_policy(GLOBAL UNDOCUMENTED_API OFF BECAUSE \"it is only an example\")
arch_policy(GLOBAL MAX_PUBLIC_FUNCTIONS 1 WARN 25 FAIL)
arch_preset(recommended)"' "!error:" "!warning:"
check "a looser policy than the preset" configure "" \
    'policy "arch_preset(recommended)
arch_policy(GLOBAL UNDOCUMENTED_API INFO)"' \
    "arch_policy(GLOBAL UNDOCUMENTED_API) is looser than arch_preset(recommended), so it needs BECAUSE"
check "a higher limit than the preset" configure "" \
    'policy "arch_policy(GLOBAL MAX_COPIED_LINES 11 WARN)
arch_preset(recommended)"' "MAX_COPIED_LINES) is looser than arch_preset(recommended)"
check "a looser policy than the preset for one subsystem" configure "" \
    'policy "arch_preset(recommended)
arch_policy(SUBSYSTEM audio UNDOCUMENTED_API OFF)"' \
    "is looser than what applies more widely, so it needs BECAUSE"
check "a FINAL policy with the preset" configure "" \
    'policy "arch_preset(recommended)
arch_policy(GLOBAL LINKS_ALONE FAIL FINAL)
arch_policy(SUBSYSTEM audio LINKS_ALONE WARN BECAUSE \"no\")"' "which is FINAL"
check "a rule that isn't in the preset" pass "" \
    'policy "arch_preset(recommended)
arch_policy(GLOBAL MAX_FUNCTION_LINES 90 FAIL BECAUSE test)"' "!error:"
check "other patterns than those of the preset" pass "" \
    'policy "arch_preset(recommended)
arch_policy(GLOBAL OWN_NAMESPACE \"{subsystem}\" FAIL)
arch_policy(GLOBAL IGNORABLE_RESULT bool WARN)"' "!error:"
check "other patterns than those that a rule has" configure "" \
    'policy "arch_preset(recommended)
arch_policy(SUBSYSTEM panel OWN_NAMESPACE \"ui::{subsystem}\" WARN)"' \
    "OWN_NAMESPACE) isn't the same as what applies more widely, so it needs BECAUSE"
check "a preset that isn't there" configure "" \
    'policy "arch_preset(strict)"' "there is no such preset. There are: recommended"
check "a preset that is a path" configure "" \
    'policy "arch_preset(../architecture/recommended)"' "there is no such preset"
check "a line of a preset in the policies" configure "" \
    'policy "arch_preset_rule(WRITABLE_GLOBAL WARN)"' \
    "arch_preset_rule(WRITABLE_GLOBAL): this is only for preset files. Use arch_policy()"
check "two presets" configure "" \
    'policy "arch_preset(recommended)
arch_preset(recommended)"' "there already is arch_preset(recommended)"
check "the preset in a project that uses this one" pass "" \
    "policy 'arch_preset(recommended)' && mkdir ../user && mv ./* ../user && mv ../user . &&
     printf '%s\n' 'cmake_minimum_required(VERSION 3.24)' 'project(user C CXX)' 'add_subdirectory(user)' > CMakeLists.txt" \
    "!undocumented" "!error:"

# ---- The page about the subsystems -------------------------------------------

show_page='configure && cmake --build build --target architecture-page && cat build/architecture/architecture.md'
check "the page" pass "" \
    "last panel/include/panel/panel.hpp 'namespace panel { struct Dial { void turn(int by); }; }' && $show_page" \
    'subgraph n1["kit"] n2["card"]' 'n7(["vendor"]) n2 -.-> n7' "n6 --> n1" \
    '## audio Mixes sound. - Part of: `kit` - Uses: `wire` - Used by: `card`, `panel` (through `kit`)' \
    '- Uses only inside: `rates`, `vendor`' '- `audio/include/kit/audio.h`: `audio_mix()`' \
    '- `wire/src/frame.h` (only for `kit`)' '- Used by: no other subsystem' \
    '`panel::Dial`, `panel::Dial::turn()`' "!wasn't found"
check "the page without ctags" pass "-DCTAGS_EXECUTABLE=/bin/true" \
    "$no_type_limits && $show_page" "## audio" "as Universal Ctags wasn't found" "!audio_mix"
check "the page after a change" pass "" \
    "$show_page > first && replace CMakeLists.txt 'Mixes sound' 'Blends sound' &&
     replace audio/include/kit/audio.h 'int audio_mix' 'int audio_fade(int by);
int audio_mix' && $show_page" 'Blends sound.' '`audio_fade()`' "!Mixes sound"

# ---- Code outside subsystems -------------------------------------------------

check "outside: a long function in a program" build "" 'long_function helper 92 >> app/main.cpp' \
    "app/main.cpp:6: error: helper is 92 lines long, and the limit is 60 [max-function-lines]" \
    "Cutting it at an arbitrary line only lowers the number"
library='echo "add_library(extra extra.c)" >> CMakeLists.txt && long_function extra_long 92 > extra.c'
check "outside: a long function in another library" build "" "$library" \
    "extra.c:2: error: extra_long is 92 lines long, and the limit is 60"
test_program='mkdir test && echo "add_executable(wire_test test/wire_test.c)" >> CMakeLists.txt &&
    { long_function helper 92 && echo "int main(void) { return helper(0); }"; } > test/wire_test.c'
check "outside: a long function in a test program" build "" "$test_program" \
    "test/wire_test.c:2: error: helper is 92 lines long"
check "outside: a header next to a program" build "" \
    'mkdir tool && printf "%s\n" "#pragma once" "static inline $(long_function tool_long 92 | tail -n +2)" > tool/tool.h &&
     printf "%s\n" "#include \"tool.h\"" "int main(void) { return tool_long(0); }" > tool/main.c &&
     echo "add_executable(tool tool/main.c)" >> CMakeLists.txt' \
    "tool/tool.h:2: error: tool_long is 92 lines long"
check "outside: a header in an include directory of a library" build "" \
    'mkdir -p extra/include/extra && echo "#include \"extra/extra.h\"" > extra/extra.c &&
     printf "%s\n" "#pragma once" "static inline $(long_function extra_long 92 | tail -n +2)" > extra/include/extra/extra.h &&
     printf "%s\n" "add_library(extra extra/extra.c)" "target_include_directories(extra PUBLIC extra/include)" >> CMakeLists.txt' \
    "extra/include/extra/extra.h:2: error: extra_long is 92 lines long"
check "outside: the headers of a header-only library" build "" \
    'mkdir -p only/include/only && printf "%s\n" "#pragma once" "static inline $(long_function only_long 92 | tail -n +2)" > only/include/only/only.h &&
     printf "%s\n" "add_library(only INTERFACE)" \
         "target_sources(only INTERFACE FILE_SET HEADERS BASE_DIRS only/include FILES only/include/only/only.h)" \
         "target_link_libraries(app PRIVATE only)" >> CMakeLists.txt &&
     first app/main.cpp "#include \"only/only.h\""' \
    "only/include/only/only.h:2: error: only_long is 92 lines long"
check "outside: a SUBSYSTEM policy replaces the global one only there" build "" \
    'long_function audio_long 92 >> audio/src/audio.c && long_function helper 92 >> app/main.cpp &&
     policy "arch_policy(SUBSYSTEM audio MAX_FUNCTION_LINES 100 FAIL BECAUSE test)"' \
    "helper is 92 lines long" "!audio_long is"
check "outside: so does a GROUP policy" build "" \
    'long_function audio_long 92 >> audio/src/audio.c && long_function helper 92 >> app/main.cpp &&
     policy "arch_policy(GROUP middle MAX_FUNCTION_LINES 100 FAIL BECAUSE test)"' \
    "helper is 92 lines long" "!audio_long is"
check "outside: a policy for one function" pass "" \
    'long_function helper 92 >> app/main.cpp &&
     policy "arch_policy(FUNCTION helper MAX_FUNCTION_LINES 100 FAIL BECAUSE test)"' \
    "!error:" "!warning"
check "outside: boundaries aren't checked" pass "" \
    'first app/main.cpp "#include \"frame.h\"
#include \"kit/rates.h\"" && echo "target_include_directories(app PRIVATE wire/src)" >> CMakeLists.txt &&
     policy "arch_policy(GLOBAL MAY_NOT_USE std_io FAIL)
arch_policy(GLOBAL OWN_NAMESPACE WARN)
arch_policy(GLOBAL UNDOCUMENTED_API WARN)"
     echo "int loose(int x); int loose(int x) { return x; }" >> app/main.cpp' \
    "!main.cpp:" "!main.cpp uses" "!app uses"
check "outside: a path that goes around the include directories" build "" \
    "first app/main.cpp '#include \"../wire/src/frame.h\"'" \
    "app/main.cpp:1: error: main.cpp includes ../wire/src/frame.h, which goes around the include directories [parent-include]" \
    "!private-header" "!which is not in its DEPENDS"
check "outside: a variable that anyone can change" build "" \
    'echo "int shared_count;" >> app/main.cpp && policy "arch_policy(GLOBAL WRITABLE_GLOBAL FAIL)"' \
    "app/main.cpp:5: error: shared_count can be changed from anywhere [writable-global]"
check "outside: a long class" build "" \
    'echo "struct Wide { int a; int b; int c; };" >> app/main.cpp &&
     policy "arch_policy(GLOBAL MAX_CLASS_FIELDS 2 FAIL)"' \
    "app/main.cpp:5: error: Wide has 3 fields, and the limit is 2 [max-class-fields]"
check "outside: the name of a file" build "" \
    'policy "arch_policy(GLOBAL FILE_NAMES {subsystem} {subsystem}_* detail.h frame.h driver.* FAIL)"' \
    "app/main.cpp:1: error: main.cpp" "[file-names]"

# Not the project's own: what another target only offers, what is in a submodule, and
# what the build makes.
theirs='mkdir -p vendor/inner sub build/_deps &&
    printf "%s\n" "#pragma once" "static inline $(long_function vendor_long 92 | tail -n +2)" > vendor/inner/theirs.h &&
    first app/main.cpp "#include \"inner/theirs.h\"" && echo "target_link_libraries(app PRIVATE vendor)" >> CMakeLists.txt &&
    git init -q sub && long_function sub_long 92 > sub/sub.c && echo "add_library(sub sub.c)" > sub/CMakeLists.txt &&
    echo "add_subdirectory(sub)" >> CMakeLists.txt &&
    long_function fetched_long 92 > build/_deps/fetched.c && echo "add_library(fetched build/_deps/fetched.c)" >> CMakeLists.txt &&
    long_function made_long 92 > made.c.in &&
    echo "configure_file(made.c.in made.c COPYONLY)
add_library(made \${CMAKE_CURRENT_BINARY_DIR}/made.c)" >> CMakeLists.txt'
check "outside: what isn't the project's own" pass "" "$theirs" "!is 92 lines long" "!error:"

check "outside: a source that two programs compile" pass "" \
    'long_function twice 55 > twice.c && printf "%s\n" "int twice(int x);" "int main(void) { return twice(0); }" > one.c && cp one.c two.c &&
     printf "%s\n" "add_executable(one one.c twice.c)" "add_executable(two two.c twice.c)" >> CMakeLists.txt &&
     configure && build && { "${test_dir%/*}/check" architecture -B build > said || true; } &&
     echo "reported $(grep -c "twice is 55 lines long" said) times"' \
    "reported 1 times"
check "outside: a program that isn't built by default" build "" \
    'long_function helper 92 > extra.c && echo "int main(void) { return helper(0); }" >> extra.c &&
     echo "add_executable(extra EXCLUDE_FROM_ALL extra.c)" >> CMakeLists.txt' \
    "helper is 92 lines long" "!Linking C executable extra"

# Macros that nobody in the project has written, as test frameworks have them.
macros='mkdir ../theirs && printf "%s\n" "#define THEIR_TEST(name) static int *name##_made = new int(0); static void name()" \
    "#define THEIR_CHECK(x) do { if (x) { while (x) { if (x) { for (;;) { if (x) { break; } } } } } } while (false)" > ../theirs/theirs.h &&
    echo "target_include_directories(app SYSTEM PRIVATE \${CMAKE_SOURCE_DIR}/../theirs)" >> CMakeLists.txt &&
    first app/main.cpp "#include <theirs.h>" && policy "arch_policy(GLOBAL RAW_OWNERSHIP WARN)"'
check "outside: what a macro from outside hides" pass "" \
    "$macros"' && echo "THEIR_TEST(mine) { THEIR_CHECK(true); }" >> app/main.cpp' \
    "!raw-ownership" "!max-function-nesting" "!error:"
# As the test frameworks do, the macro writes the name of the function itself.
check "outside: a long function that a macro from outside names" build "" \
    "$macros"' && echo "#define THEIR_CASE(name) struct name { void body(); }; void name::body()" >> ../theirs/theirs.h &&
     { echo "THEIR_CASE(mine) {"; echo "    int x = 0;"; repeat 90 "    x += #;"; echo "    (void)x;
}"; } >> app/main.cpp' \
    "THEIR_CASE(mine) is 93 lines long, and the limit is 60 [max-function-lines]" "!raw-ownership"
# The frameworks give all their cases the same name, so each goes by what is written.
check "outside: accepting one of the cases of a test framework" pass "" \
    "$macros"' && echo "#define THEIR_CASE(name) struct name { void body(); }; void name::body()" > ../theirs/case.h &&
     first app/main.cpp "#include <case.h>" &&
     for name in one two; do echo "THEIR_CASE($name) {"; echo "    int x = 0;"; repeat 52 "    x += #;"; echo "    (void)x;
}"; done >> app/main.cpp && mkdir conf &&
     echo "max-function-lines | app:THEIR_CASE(one) | 55 | it is one table" > conf/architecture_accepted.txt &&
     policy "arch_policy(GLOBAL MAX_COPIED_LINES OFF BECAUSE test)"' \
    "THEIR_CASE(two) is 55 lines long" "!THEIR_CASE(one) is" "accepted: 1"
check "outside: new and delete that the project writes" pass "" \
    "$macros"' && echo "#define OUR_NEW() new int(1)
void ours(); void ours() { delete OUR_NEW(); }
void more(); void more() { THEIR_CHECK(new int(2)); }" >> app/main.cpp' \
    "ours makes something with new" "ours deletes something itself" "more makes something with new"

# A project without subsystems: a library, and a program that uses it.
plain='rm -rf app audio card panel rates vendor wire && mkdir -p include/plain src tool &&
    printf "%s\n" "#pragma once" "int plain_twice(int x);" > include/plain/plain.h &&
    printf "%s\n" "#include \"plain/plain.h\"" "int plain_twice(int x) { return 2 * x; }" > src/plain.c &&
    printf "%s\n" "#include \"plain/plain.h\"" "int main(void) { return plain_twice(0); }" > tool/main.c &&
    printf "%s\n" "cmake_minimum_required(VERSION 3.24)" "project(plain LANGUAGES C CXX)" \
        "list(APPEND CMAKE_MODULE_PATH \"\${CMAKEITSO_DIR}\")" "include(architecture)" \
        "include(\${CMAKE_CURRENT_SOURCE_DIR}/architecture_policies.cmake)" \
        "add_library(plain src/plain.c)" "target_include_directories(plain PUBLIC include)" \
        "add_executable(tool tool/main.c)" "target_link_libraries(tool PRIVATE plain)" > CMakeLists.txt &&
    echo "arch_preset(recommended)" > architecture_policies.cmake'
check "no subsystems: keeps to the policies" pass "" \
    "$plain"' && configure && build && "${test_dir%/*}/check" architecture -B build' \
    "Architecture warnings: 0" "!error:" "!Not checked"
check "no subsystems: a long function" build "" "$plain && long_function helper 92 >> tool/main.c" \
    "tool/main.c:4: error: helper is 92 lines long, and the limit is 60 [max-function-lines]"
check "no subsystems: a long function in a library" build "" "$plain && long_function helper 92 >> src/plain.c" \
    "src/plain.c:4: error: helper is 92 lines long"
check "no subsystems: a header of a library" build "" \
    "$plain"' && printf "%s\n" "static inline $(long_function helper 92 | tail -n +2)" >> include/plain/plain.h' \
    "include/plain/plain.h:3: error: helper is 92 lines long"
check "no subsystems: nothing is checked without a policy" pass "" \
    "$plain"' && : > architecture_policies.cmake && long_function helper 92 >> tool/main.c &&
     configure && build && test ! -e build/architecture/state.txt' \
    "!error:" "!warning"
check "no subsystems: one policy is enough" build "" \
    "$plain"' && echo "arch_policy(GLOBAL MAX_FUNCTION_LINES 10 FAIL)" > architecture_policies.cmake &&
     long_function helper 11 >> tool/main.c' \
    "helper is 11 lines long, and the limit is 10"
check "no subsystems: a looser policy needs a reason" configure "" \
    "$plain"' && echo "arch_policy(GLOBAL MAX_FUNCTION_LINES 99 FAIL)" > architecture_policies.cmake' \
    "is looser than what holds without it, so it needs BECAUSE"
check "no subsystems: a pointer in a header without a comment" pass "" \
    "$plain"' && echo "struct plain_view { const int *values; };" >> include/plain/plain.h &&
     echo "arch_policy(GLOBAL UNDOCUMENTED_POINTER WARN)" > architecture_policies.cmake' \
    "include/plain/plain.h:3: warning: plain_view::values is a pointer" "[undocumented-pointer]"

# ---- Loops of files ----------------------------------------------------------

no_loops='policy "arch_policy(GLOBAL NO_FILE_LOOPS WARN)"'
# Gives audio a second source, which uses audio.c and is used by it.
add_loop='printf "%s\n" "int audio_mix(int, int);" "int mix_twice(int x);" \
        "int mix_twice(int x) { return audio_mix(x, x); }" > audio/src/mix.c &&
    printf "%s\n" "int mix_twice(int x);" "int audio_again(int x);" \
        "int audio_again(int x) { return mix_twice(x); }" >> audio/src/audio.c &&
    replace CMakeLists.txt "SOURCES audio/src/audio.c" "SOURCES audio/src/audio.c audio/src/mix.c"'
# The same in C++, where only the #include lines say who uses whom.
add_cpp_loop='for pair in "one two" "two one"; do
        read -r name other <<< "$pair"
        printf "%s\n" "#pragma once" "int panel_$name(int x);" > panel/src/$name.hpp
        printf "%s\n" "#include \"$name.hpp\"" "#include \"$other.hpp\"" \
            "int panel_$name(int x) { return x > 0 ? panel_$other(x - 1) : 0; }" > panel/src/$name.cpp
    done &&
    replace CMakeLists.txt "SOURCES panel/src/panel.cpp" \
        "SOURCES panel/src/panel.cpp panel/src/one.cpp panel/src/two.cpp"'
audio_loop="audio has 2 files that use each other in a loop: audio.c uses mix.c, mix.c uses audio.c"
# Prints how often the report has a loop of files.
loops='configure && build &&
    echo "loops: $(grep -c "\[no-file-loops\]" build/architecture/report.txt)"'

check "file loops: in C, once" pass "" \
    "$no_loops && $add_loop && $loops" \
    "audio/src/audio.c:5: warning: $audio_loop [no-file-loops]" "loops: 1"
check "file loops: in C++, once" pass "" \
    "$no_loops && $add_cpp_loop && $loops" \
    "panel has 2 files that use each other in a loop: one.cpp uses two.cpp, two.cpp uses one.cpp" \
    "loops: 1"
check "file loops: in C with Clang" pass "$clang_args" "$no_loops && $add_loop" "$audio_loop"
check "file loops: none" pass "" \
    'policy "arch_policy(GLOBAL NO_FILE_LOOPS FAIL)"' "!no-file-loops" "!error:"
check "file loops: off without a policy" pass "" "$add_loop && $add_cpp_loop" "!no-file-loops"
check "file loops: the preset" pass "" \
    "policy 'arch_preset(recommended)' && $add_loop" "$audio_loop"
check "file loops: at FAIL" build "" \
    'policy "arch_policy(GLOBAL NO_FILE_LOOPS FAIL)" && '"$add_loop" "error: $audio_loop"
accept_loop='mkdir -p conf &&
    echo "no-file-loops | audio | audio.c, mix.c | they are one thing" > conf/architecture_accepted.txt'
check "file loops: an accepted one" pass "" \
    "$no_loops && $add_loop && $accept_loop" "!files that use each other"
check "file loops: one that has grown since it was accepted" pass "" \
    "$no_loops && $add_loop && $accept_loop"' &&
     printf "%s\n" "int audio_mix(int, int);" "int mix_more(int x);" \
         "int mix_more(int x) { return audio_mix(x, x); }" > audio/src/more.c &&
     printf "%s\n" "int mix_more(int x);" "int mix_most(int x);" \
         "int mix_most(int x) { return mix_more(x); }" >> audio/src/mix.c &&
     replace CMakeLists.txt "audio/src/mix.c" "audio/src/mix.c audio/src/more.c"' \
    "audio has 3 files that use each other in a loop"
check "file loops: one of each subsystem" pass "" \
    "$no_loops && $add_loop && $add_cpp_loop && $loops" \
    "$audio_loop" "panel has 2 files" "loops: 2"
# NO_LOOPS reports this one, so NO_FILE_LOOPS doesn't.
check "file loops: between two subsystems" pass "" \
    'policy "arch_policy(GLOBAL NO_FILE_LOOPS WARN)
arch_policy(GLOBAL NO_LOOPS WARN BECAUSE x)" &&
     replace CMakeLists.txt "DEPENDS wire)" "DEPENDS wire card)" &&
     printf "%s\n" "#include \"kit/card.h\"" "int audio_back(void);" \
         "int audio_back(void) { return card_start(); }" >> audio/src/audio.c' \
    "depend on each other in a loop" "!no-file-loops"
# Gives the project a program of two files that use each other.
tool_loop='mkdir tool &&
    printf "%s\n" "int other(int x);" "int again(int x) { return x; }" \
        "int main(void) { return other(1); }" > tool/main.c &&
    printf "%s\n" "int again(int x);" "int other(int x) { return again(x); }" > tool/other.c &&
    echo "add_executable(tool tool/main.c tool/other.c)" >> CMakeLists.txt'
tool_has="tool has 2 files that use each other in a loop: main.c uses other.c, other.c uses main.c"
check "file loops: outside the subsystems" pass "" "$no_loops && $tool_loop && $loops" \
    "$tool_has" "loops: 1"
check "file loops: between two libraries outside the subsystems" pass "" \
    "$no_loops"' && mkdir first second &&
     printf "%s\n" "int second_one(void);" "int first_one(void) { return second_one(); }" \
         "int first_two(void) { return 1; }" > first/a.c &&
     printf "%s\n" "int first_two(void);" "int second_one(void) { return first_two(); }" > second/b.c &&
     printf "%s\n" "add_library(first first/a.c)" "add_library(second second/b.c)" \
         "target_link_libraries(first PRIVATE second)" \
         "target_link_libraries(second PRIVATE first)" >> CMakeLists.txt' \
    "first has 2 files that use each other in a loop: a.c uses b.c, b.c uses a.c"
check "file loops: without any subsystem" pass "" \
    'rm -rf app audio card panel rates vendor wire &&
     printf "%s\n" "cmake_minimum_required(VERSION 3.24)" "project(loops LANGUAGES C)" \
         "list(APPEND CMAKE_MODULE_PATH \"\${CMAKEITSO_DIR}\")" "include(architecture)" \
         "arch_policy(GLOBAL NO_FILE_LOOPS WARN)" > CMakeLists.txt && '"$tool_loop" "$tool_has"
# Another target that compiles a source of a subsystem doesn't stand in for the subsystem.
check "file loops: a source that another target compiles as well" pass "" \
    "$no_loops && $add_loop"' &&
     echo "int copy_own(void); int copy_own(void) { return 0; }" > own.c &&
     printf "%s\n" "add_library(zcopy STATIC own.c audio/src/audio.c audio/src/mix.c)" \
         "target_include_directories(zcopy PRIVATE audio/include wire/include wire/src)" \
         "add_dependencies(audio zcopy)" >> CMakeLists.txt &&
     '"$loops" "$audio_loop" "loops: 1"

# ---- Policies for paths ------------------------------------------------------

# Writes a library in a directory that breaks every rule that PATHS can have. The names
# differ from those of any other one.
offences() {
    mkdir -p "$1"
    sed "s/NS/$1/g" > "$1/bad_$1.h" <<'EOF'
#pragma once
namespace NS {
struct Shape_NS { virtual ~Shape_NS() = default; virtual int area() = 0; };
struct Circle_NS : Shape_NS { int area() override; };
struct Base_NS { int a; };
struct Middle_NS : Base_NS { int b; };
struct Low_NS : Middle_NS { int c; };
struct View_NS { const int *values; };
struct Big_NS {
    int one;
    int two;
    int get_one() const;
    int get_two() const;
};
void flag_NS(int count, bool loud);
int swapped_NS(int width, int height);
int many_NS(int a, long b, char c);
int for_circle_NS(int x);
}
EOF
    sed "s/NS/$1/g" > "$1/bad_$1.cpp" <<'EOF'
#include "../NS/bad_NS.h"
#include "use_NS.h"
namespace NS {
int shared_NS;
int calls_NS() {
    static int count;
    return ++count;
}
int own_NS(int x) { return x; }
int swapped_NS(int width, int height) {
    int area = width;
    area *= 2;
    int rest = height;
    return area + rest;
}
int many_NS(int a, long b, char c) { return a + static_cast<int>(b) + c; }
int for_circle_NS(int x) { return own_NS(x); }
void raw_NS() {
    int *made = new int(1);
    delete made;
}
int nested_NS(int x) {
    if (x > 0) {
        if (x > 1) {
            return 1;
        }
    }
    return 0;
}
static int step_NS(int x) { return x + 1; }
int router_NS(int x) {
    if (x > 0) {
        if (x > 1) {
            return step_NS(x);
        }
    }
    return 0;
}
void fail_NS() { throw 1; }
struct Twice_NS { int first; int second; };
int sum_NS(const int *values, int count) {
    int total = 0;
    for (int i = 0; i < count; i++) {
        total += values[i] * 3;
        total ^= values[i] >> 2;
        total -= values[i] % 7;
    }
    return total + calls_NS();
}
}
EOF
    sed "s/NS/$1/g" > "$1/use_$1.cpp" <<'EOF'
#include "bad_NS.h"
namespace NS {
int Circle_NS::area() { return for_circle_NS(2); }
struct Twice_NS { int first; int second; };
int add_NS(const int *values, int count) {
    int total = 0;
    for (int i = 0; i < count; i++) {
        total += values[i] * 3;
        total ^= values[i] >> 2;
        total -= values[i] % 7;
    }
    return total;
}
}
EOF
    # With the #include in the source above, the two use each other.
    echo "#pragma once" > "$1/use_$1.h"
    echo "add_library($1 $1/bad_$1.cpp $1/use_$1.cpp)" >> CMakeLists.txt
}
# <rule>, and what it is with: a number, patterns or nothing.
every_rule=(
    "MAX_FUNCTION_LINES 5" "MAX_FUNCTION_COMPLEXITY 2" "MAX_ROUTING_COMPLEXITY 10%"
    "MAX_FUNCTION_NESTING 1" "MAX_FUNCTION_PARAMETERS 2" "MAX_CLASS_LINES 4"
    "MAX_CLASS_METHODS 1" "MAX_CLASS_FIELDS 1" "MAX_INHERITANCE_DEPTH 1" "WRITABLE_GLOBAL"
    "HIDDEN_STATE" "RAW_OWNERSHIP" "UNDOCUMENTED_POINTER" "COULD_BE_PRIVATE"
    "ONLY_USED_BY_ONE_CLASS" "BOOLEAN_PARAMETER" "SWAPPABLE_PARAMETERS"
    "SINGLE_IMPLEMENTATION" "ERROR_STYLE THROWS NOTHING" "MAX_COPIED_LINES 3"
    "REPEATED_DEFINITION" "FILE_NAMES good_*" "SOURCE_PATHS src/*" "PARENT_INCLUDE"
    "NO_FILE_LOOPS")
# Writes the policies for here/ and there/: each rule at the first level for all of the
# project, and at the second for there/.
both_policies() {
    local rule name
    for rule in "${every_rule[@]}"; do
        name=${rule%% *}
        if [[ $1 == OFF ]]; then
            echo "arch_policy(GLOBAL $name OFF BECAUSE \"not for all of it\")"
            echo "arch_policy(PATHS there/* $rule $2)"
        else
            echo "arch_policy(GLOBAL $rule $1 BECAUSE \"for most of it\")"
            echo "arch_policy(PATHS there/* $name OFF BECAUSE \"not there\")"
        fi
    done > architecture_policies.cmake
}
# Prints "found: <directory> <rule>" for each rule that reports something there.
found() {
    configure && build
    "${test_dir%/*}/check" architecture -B build > /dev/null
    # What it prints leaves some out, if there are many.
    sed -nE 's,^ *(here|there)/[^:]*:[0-9]+: warning: .*\[([a-z-]+)\]$,found: \1 \2,p' \
        build/architecture/report.txt | sort -u
}
# <directory>, as the patterns for every rule.
all_found() {
    local rule name
    for rule in "${every_rule[@]}"; do
        name=${rule%% *}
        name=${name,,}
        printf '%s\n' "found: $1 ${name//_/-}"
    done
}
two='rm -rf app audio card panel rates vendor wire &&
    printf "%s\n" "cmake_minimum_required(VERSION 3.24)" "project(two LANGUAGES C CXX)" \
        "list(APPEND CMAKE_MODULE_PATH \"\${CMAKEITSO_DIR}\")" "include(architecture)" \
        "include(\${CMAKE_CURRENT_SOURCE_DIR}/architecture_policies.cmake)" > CMakeLists.txt &&
    offences here && offences there'
mapfile -t found_there < <(all_found there)
mapfile -t found_here < <(all_found here)
check "paths: a rule that only a PATHS policy turns on" pass "" \
    "$two && both_policies OFF WARN && found" "${found_there[@]}" "!found: here"
check "paths: a PATHS policy that turns a rule off" pass "" \
    "$two && both_policies WARN OFF && found" "${found_here[@]}" "!found: there"

check "paths: a long function that is left out there and nowhere else" build "" \
    "$test_program"' && long_function other 92 >> app/main.cpp &&
     policy "arch_policy(PATHS test/* MAX_FUNCTION_LINES OFF BECAUSE \"a test is one long scenario\")"' \
    "app/main.cpp:6: error: other is 92 lines long" "!helper is"
check "paths: PATHS goes before SUBSYSTEM, and the longest pattern wins" pass "" \
    "$add_long"' && policy "arch_policy(SUBSYSTEM audio MAX_FUNCTION_LINES 10 FAIL)
arch_policy(PATHS audio/* MAX_FUNCTION_LINES 20 FAIL BECAUSE a)
arch_policy(PATHS ./audio/src/* MAX_FUNCTION_LINES 100 FAIL BECAUSE b)"' "!error:" "!warning"
check "paths: a whole path goes before a pattern" build "" \
    "$add_long"' && policy "arch_policy(PATHS audio/src/audio.c MAX_FUNCTION_LINES 30 FAIL)
arch_policy(PATHS audio/src/audio.c* MAX_FUNCTION_LINES 100 FAIL BECAUSE b)"' \
    "audio_long is 61 lines long, and the limit is 30"
check "paths: a function with its own limit goes before PATHS" build "" \
    "$add_long"' && policy "arch_policy(PATHS audio/* MAX_FUNCTION_LINES 100 FAIL BECAUSE a)
arch_policy(FUNCTION audio_long MAX_FUNCTION_LINES 30 FAIL)"' \
    "audio_long is 61 lines long, and the limit is 30"
check "paths: a function that is looser than its path" build "" \
    "$add_long"' && policy "arch_policy(PATHS audio/* MAX_FUNCTION_LINES 30 FAIL)
arch_policy(FUNCTION audio_long MAX_FUNCTION_LINES 45 FAIL)"' \
    "arch_policy(FUNCTION audio_long MAX_FUNCTION_LINES) is looser than what applies to audio, so it needs BECAUSE"
check "paths: a function that is looser than a FINAL path" build "" \
    "$add_long"' && policy "arch_policy(PATHS audio/* MAX_FUNCTION_LINES 30 FAIL FINAL)
arch_policy(FUNCTION audio_long MAX_FUNCTION_LINES 45 FAIL BECAUSE b)"' \
    "arch_policy(FUNCTION audio_long MAX_FUNCTION_LINES) is looser than what applies to audio, which is FINAL"
check "paths: a variable in one subsystem" build "" \
    'last audio/src/audio.c "int audio_count;" && last wire/src/wire.c "int wire_count;" &&
     policy "arch_policy(PATHS audio/* WRITABLE_GLOBAL FAIL)"' \
    "audio_count can be changed from anywhere" "!wire_count can"

returns='last audio/include/kit/audio.h "typedef enum { AUDIO_DONE } audio_stage;
typedef enum { AUDIO_BAD } audio_error;
audio_stage audio_one(void);
audio_error audio_four(void);" && last wire/include/kit/wire.h "typedef enum { WIRE_BAD } wire_error;
wire_error wire_one(void);"'
check "paths: errors that are returned in a way of their own" pass "" \
    "$returns"' && policy "arch_policy(GLOBAL ERROR_STYLE RETURNS *_stage WARN)
arch_policy(PATHS audio/* ERROR_STYLE RETURNS audio_error WARN BECAUSE b)"' \
    "audio_one returns audio_stage, but audio should return audio_error for errors" \
    "wire_one returns wire_error, but wire should return *_stage for errors" \
    "!audio_four returns" LAST
check "paths: an error style that only a PATHS policy has" pass "" \
    "$returns"' && policy "arch_policy(PATHS audio/* ERROR_STYLE RETURNS *_stage WARN)"' \
    "audio_four returns audio_error, but audio should return *_stage for errors" \
    "!wire_one returns" LAST
check "paths: an error style that a PATHS policy turns off" pass "" \
    "$returns"' && policy "arch_policy(GLOBAL ERROR_STYLE RETURNS *_stage WARN)
arch_policy(PATHS audio/* ERROR_STYLE OFF BECAUSE b)"' \
    "wire_one returns wire_error, but wire should return *_stage for errors" \
    "!audio_four returns" LAST

check "paths: looser without a reason" configure "" \
    'policy "arch_policy(PATHS audio/* MAX_FUNCTION_LINES 99 FAIL)"' \
    "arch_policy(PATHS audio/* MAX_FUNCTION_LINES) is looser than what applies to audio, so it needs BECAUSE"
check "paths: looser than what is FINAL" configure "" \
    'policy "arch_policy(GLOBAL MAX_FUNCTION_LINES 50 FAIL FINAL)
arch_policy(PATHS app/* MAX_FUNCTION_LINES 99 FAIL BECAUSE b)"' \
    "arch_policy(PATHS app/* MAX_FUNCTION_LINES) is looser than what applies to app, which is FINAL with arch_policy(GLOBAL MAX_FUNCTION_LINES)"
check "paths: looser than what a FINAL policy was tightened to" configure "" \
    'policy "arch_policy(GLOBAL MAX_FUNCTION_LINES 50 FAIL FINAL)
arch_policy(SUBSYSTEM audio MAX_FUNCTION_LINES 30 FAIL)
arch_policy(PATHS audio/src/* MAX_FUNCTION_LINES 40 FAIL BECAUSE b)"' \
    "which is FINAL with arch_policy(GLOBAL MAX_FUNCTION_LINES)"
check "paths: looser than a wider pattern" configure "" \
    'policy "arch_policy(PATHS audio/* MAX_FUNCTION_LINES 30 FAIL)
arch_policy(PATHS audio/src/* MAX_FUNCTION_LINES 40 FAIL)"' \
    "arch_policy(PATHS audio/src/* MAX_FUNCTION_LINES) is looser than what applies to audio, so it needs BECAUSE"
check "paths: looser than a FINAL wider pattern" configure "" \
    'policy "arch_policy(PATHS audio/* MAX_FUNCTION_LINES 30 FAIL FINAL)
arch_policy(PATHS audio/src/* MAX_FUNCTION_LINES 40 FAIL BECAUSE b)"' \
    "which is FINAL with arch_policy(PATHS audio/* MAX_FUNCTION_LINES)"
check "paths: looser where nothing is" configure "" \
    'policy "arch_policy(PATHS nothing/* MAX_FUNCTION_LINES OFF)"' \
    "arch_policy(PATHS nothing/* MAX_FUNCTION_LINES) is looser than what applies more widely, so it needs BECAUSE"
check "paths: other patterns without a reason" configure "" \
    'policy "arch_policy(GLOBAL FILE_NAMES * WARN)
arch_policy(PATHS audio/* FILE_NAMES audio* WARN)"' \
    "FILE_NAMES) isn't the same as what applies to audio, so it needs BECAUSE"
check "paths: looser than the global one but stricter than its subsystem" pass "" \
    'policy "arch_policy(SUBSYSTEM audio MAX_FUNCTION_LINES 100 FAIL BECAUSE a)
arch_policy(PATHS audio/* MAX_FUNCTION_LINES 80 FAIL)"' "!error:"

check "paths: a rule about a whole subsystem" configure "" \
    'policy "arch_policy(PATHS audio/* MAX_PUBLIC_FUNCTIONS 9 WARN)"' \
    "arch_policy(PATHS audio/* MAX_PUBLIC_FUNCTIONS): MAX_PUBLIC_FUNCTIONS is about a subsystem as a whole, so it can't be for PATHS. These can: MAX_FUNCTION_LINES"
check "paths: a rule about who may use what" configure "" \
    'policy "arch_policy(PATHS audio/* MAY_NOT_USE std_io FAIL)"' \
    "MAY_NOT_USE is about who may use what, so it can't be for PATHS"
check "paths: the same policy twice" configure "" \
    'policy "arch_policy(PATHS audio/* MAX_FUNCTION_LINES 9 FAIL)
arch_policy(PATHS ./audio/* MAX_FUNCTION_LINES 8 FAIL)"' \
    "arch_policy(PATHS audio/* MAX_FUNCTION_LINES) has already been set"
check "paths: two patterns" configure "" \
    'policy "arch_policy(PATHS audio/* wire/* HIDDEN_STATE FAIL)"' "PATHS takes one pattern"
check "paths: a star in the middle" configure "" \
    'policy "arch_policy(PATHS audio/*.c HIDDEN_STATE FAIL)"' "a pattern can only have * at its end"
check "paths: a pattern outside the project" configure "" \
    'policy "arch_policy(PATHS ../* HIDDEN_STATE FAIL)"' "a pattern is relative to the project"
check "paths: a directory as a pattern" configure "" \
    'policy "arch_policy(PATHS audio/ HIDDEN_STATE FAIL)"' "write audio/* for what is in it"

# ---- Mistakes in the declarations --------------------------------------------

check "names without a pattern" configure "" \
    'policy "arch_policy(GLOBAL PUBLIC_NAMES WARN)"' "PUBLIC_NAMES) needs at least one pattern"
check "a style for errors without anything" configure "" \
    'policy "arch_policy(GLOBAL ERROR_STYLE WARN)"' "ERROR_STYLE) needs RETURNS or THROWS, or both"
check "a style for errors without RETURNS" configure "" \
    'policy "arch_policy(GLOBAL ERROR_STYLE bool THROWS NOTHING WARN)"' \
    "ERROR_STYLE): types have to come after RETURNS or THROWS: bool"
check "a style for errors without types" configure "" \
    'policy "arch_policy(GLOBAL ERROR_STYLE RETURNS THROWS NOTHING WARN)"' "ERROR_STYLE): RETURNS needs types, or NOTHING"
check "a style for errors with nothing and something" configure "" \
    'policy "arch_policy(GLOBAL ERROR_STYLE THROWS NOTHING int WARN)"' "THROWS has NOTHING, so it can't have types as well"
check "another style for errors without a reason" configure "" \
    'policy "arch_policy(GLOBAL ERROR_STYLE THROWS NOTHING WARN)
arch_policy(SUBSYSTEM panel ERROR_STYLE THROWS std::exception WARN)"' \
    "ERROR_STYLE) isn't the same as what applies more widely, so it needs BECAUSE"
check "the same style for errors" pass "" \
    'policy "arch_policy(GLOBAL ERROR_STYLE THROWS NOTHING RETURNS bool WARN)
arch_policy(SUBSYSTEM panel ERROR_STYLE RETURNS bool THROWS NOTHING FAIL)"' "!warning" "!error:"
check "no style for errors" pass "" \
    'policy "arch_policy(GLOBAL ERROR_STYLE THROWS NOTHING FAIL)
arch_policy(SUBSYSTEM panel ERROR_STYLE OFF BECAUSE test)" && last panel/src/panel.cpp "void one() { throw 1; }"' "!error:"
check "a style for errors for one function" configure "" \
    'policy "arch_policy(FUNCTION one ERROR_STYLE THROWS NOTHING WARN)"' "ERROR_STYLE can't be for a FUNCTION"
check "a pattern with an unknown part" configure "" \
    'policy "arch_policy(GLOBAL FILE_NAMES \"{snake_case}.c\" WARN)"' \
    "FILE_NAMES): there is no {snake_case}. There are {subsystem}, {library}"
check "other patterns without a reason" configure "" \
    'policy "arch_policy(GLOBAL FILE_NAMES * WARN)
arch_policy(SUBSYSTEM audio FILE_NAMES audio* WARN)"' \
    "FILE_NAMES) isn't the same as what applies more widely, so it needs BECAUSE"
check "groups with different patterns" configure "" \
    'policy "arch_group(sound SUBSYSTEMS audio)
arch_policy(GROUP sound FILE_NAMES audio* WARN)
arch_policy(GROUP middle FILE_NAMES * WARN)"' "have different patterns for audio, which is in both groups"
check "a group with a name that is taken" configure "" \
    'policy "arch_group(std_heap FUNCTIONS malloc)"' "has a group called std_heap already"
check "a limit without a number" configure "" \
    'policy "arch_policy(GLOBAL MAX_PUBLIC_FUNCTIONS WARN)"' "needs one number"
check "two limits the wrong way round" configure "" \
    'policy "arch_policy(GLOBAL MAX_PUBLIC_FUNCTIONS 9 WARN 5 FAIL)"' \
    "MAX_PUBLIC_FUNCTIONS): the number for FAIL has to be higher than the one for WARN"
check "two limits with the levels the wrong way round" configure "" \
    'policy "arch_policy(GLOBAL MAX_PUBLIC_FUNCTIONS 5 FAIL 9 WARN)"' \
    "needs one number, or two with a level each, the lower one first, such as 50 WARN 60 FAIL"

check "no purpose" configure "" \
    "replace CMakeLists.txt '    PURPOSE \"Mixes sound\"
' ''" "add_subsystem(audio) needs a PURPOSE"
check "an unknown dependency" configure "" \
    "replace CMakeLists.txt 'DEPENDS wire)' 'DEPENDS wier)'" \
    "add_subsystem(audio) depends on wier, which is not a subsystem or any other target"
check "a file listed twice" configure "" \
    "replace CMakeLists.txt 'SOURCES audio/src/audio.c' 'SOURCES audio/src/audio.c wire/src/wire.c'" \
    "is already listed by"
check "an unknown rule" configure "" \
    'policy "arch_policy(GLOBAL NO_BUGS FAIL)"' "there is no such rule"
check "an unknown name in a policy" configure "" \
    'policy "arch_policy(GLOBAL MAY_NOT_USE wier FAIL)"' "wier is not a group, subsystem or library"
check "no level" configure "" \
    'policy "arch_policy(GLOBAL MAY_NOT_USE rates)"' "has to end in FAIL, WARN, INFO or OFF"
check "a policy that is set twice" configure "" \
    'policy "arch_policy(GLOBAL MAX_DEPENDENCIES 4 WARN)"' "has already been set"
check "a subsystem in two layers" configure "" \
    "replace architecture_policies.cmake 'SUBSYSTEMS wire rates' 'SUBSYSTEMS wire rates card'" \
    "card is in two layers, middle and bottom"
check "layers that are the other way round elsewhere" configure "" \
    'policy "arch_policy(GLOBAL LAYERS audio card WARN)
arch_policy(GLOBAL LAYERS card audio WARN)"' \
    "arch_policy(GLOBAL LAYERS card audio) has card above audio, but arch_policy(GLOBAL LAYERS audio card) has them the other way round"

# The reference isn't a case, but has to keep up with the rules.
if [[ "the reference" == *"$only"* ]]; then
    count=$((count + 1))
    mkdir "$work/$count"
    echo "the reference" > "$work/$count/name"
    cmake -P "$test_dir/check_architecture_docs.cmake" > "$work/$count/output" 2>&1 &&
        touch "$work/$count/passed"
    : > "$work/$count/problem"
fi

finish
