#!/usr/bin/env bash
# Copies the style fixture, changes one thing in each copy, and checks what configuring
# it says.
#
# usage: test/test_style.sh [<part of a case's name>]
#
# Runs every case with Ninja and with Makefiles, several at the same time.
set -uo pipefail

test_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
suite=style
fixture=$test_dir/fixtures/style
only=${1:-}
. "$test_dir/harness.sh"

run_steps() {
    [[ -e cmake ]] || ln -s "${test_dir%/*}" cmake
    eval "cmake -G '$generator' -S . -B build $args" || result=configure
}
policies() { printf '%s\n' "$@" > style_policies.cmake; }
# policy <name> <expected> <policies> <patterns...>
policy() {
    local name=$1 expected=$2 text=$3
    shift 3
    check "$name" "$expected" "" "policies $text" "$@"
}
# rejected <name> <policies> <patterns...>
rejected() {
    local name=$1 text=$2
    shift 2
    policy "$name" configure "$text" "$@"
}
accepted() {
    local name=$1 text=$2
    shift 2
    policy "$name" pass "$text" "$@"
}

# ---- The policies ------------------------------------------------------------

check "the fixture" pass "" "true"

accepted "everything there is" \
    "'style_preset(recommended)' \
     'style_policy(GLOBAL NOUN_NAME FAIL)' \
     'style_policy(LANGUAGE C CASE_STYLE OFF BECAUSE \"c\")' \
     'style_policy(LANGUAGE CXX VERB_FIRST FAIL INSTEAD \"v\" FINAL)' \
     'style_policy(PATHS test/* MISSING_COMMENT OFF BECAUSE \"tests say it themselves\")'"
rejected "an unknown rule" "'style_policy(GLOBAL NICE_NAME FAIL)'" \
    "style_policy(GLOBAL NICE_NAME): there is no such rule. There are: BOOL_NAME"
rejected "no rule" "'style_policy(GLOBAL)'" "style_policy(GLOBAL) needs a rule and a level"
rejected "no level" "'style_policy(GLOBAL FORMAT)'" \
    "style_policy(GLOBAL FORMAT) has to end in FAIL, WARN or OFF, before BECAUSE, INSTEAD and FINAL"
rejected "an unknown level" "'style_policy(GLOBAL FORMAT ERROR)'" \
    "style_policy(GLOBAL FORMAT) has to end in FAIL, WARN or OFF"
rejected "the level INFO" "'style_policy(GLOBAL FORMAT INFO)'" \
    "style_policy(GLOBAL FORMAT) has to end in FAIL, WARN or OFF"
rejected "an argument too many" "'style_policy(GLOBAL FORMAT 5 FAIL)'" \
    "style_policy(GLOBAL FORMAT): unknown arguments: 5"
rejected "no reason" "'style_policy(GLOBAL FORMAT OFF BECAUSE)'" \
    "style_policy(GLOBAL FORMAT): BECAUSE needs a value"
rejected "an unknown scope" "'style_policy(FILE a.c FORMAT FAIL)'" \
    "style_policy(FILE): the scope has to be GLOBAL, or LANGUAGE, GROUP, SUBSYSTEM or PATHS with a name"
rejected "an unknown language" "'style_policy(LANGUAGE Rust FORMAT FAIL)'" \
    "style_policy(LANGUAGE Rust FORMAT): there is no language Rust. There are: C and CXX"
rejected "the same policy twice" \
    "'style_policy(LANGUAGE C FORMAT WARN)' 'style_policy(LANGUAGE C FORMAT FAIL)'" \
    "style_policy(LANGUAGE C FORMAT) has already been set"
rejected "an unknown preset" "'style_preset(strict)'" \
    "style_preset(strict): there is no such preset. There are: recommended"
rejected "a line of a preset" "'style_preset_rule(FORMAT WARN)'" \
    "style_preset_rule(FORMAT): this is only for preset files. Use style_policy()"
rejected "two presets" "'style_preset(recommended)' 'style_preset(recommended)'" \
    "there already is style_preset(recommended)"

# ---- Looser ------------------------------------------------------------------

rejected "looser than the preset" \
    "'style_preset(recommended)' 'style_policy(GLOBAL FORMAT WARN)'" \
    "style_policy(GLOBAL FORMAT) is looser than style_preset(recommended), so it needs BECAUSE"
accepted "looser with a reason" \
    "'style_preset(recommended)' 'style_policy(GLOBAL FORMAT WARN BECAUSE \"w\")'"
rejected "looser than a language" \
    "'style_policy(LANGUAGE C NOUN_NAME FAIL)' 'style_policy(PATHS src/* NOUN_NAME WARN)'" \
    "style_policy(PATHS src/* NOUN_NAME) is looser than style_policy(LANGUAGE C NOUN_NAME), so it needs BECAUSE"
rejected "looser in C than what is looser in C++" \
    "'style_policy(GLOBAL NOUN_NAME FAIL)' \
     'style_policy(LANGUAGE CXX NOUN_NAME OFF BECAUSE \"x\")' \
     'style_policy(PATHS src/* NOUN_NAME WARN)'" \
    "style_policy(PATHS src/* NOUN_NAME) is looser than style_policy(GLOBAL NOUN_NAME), so it needs BECAUSE"
rejected "looser in C++ than what is looser in C" \
    "'style_policy(GLOBAL NOUN_NAME FAIL)' \
     'style_policy(LANGUAGE C NOUN_NAME OFF BECAUSE \"c\")' \
     'style_policy(PATHS src/* NOUN_NAME WARN)'" \
    "style_policy(PATHS src/* NOUN_NAME) is looser than style_policy(GLOBAL NOUN_NAME), so it needs BECAUSE"
rejected "looser than what is final for one language" \
    "'style_policy(LANGUAGE C NOUN_NAME FAIL FINAL)' \
     'style_policy(PATHS src/* NOUN_NAME WARN BECAUSE \"s\")'" \
    "style_policy(PATHS src/* NOUN_NAME) is looser than what applies there, which is FINAL with style_policy(LANGUAGE C NOUN_NAME)"

# ---- Where the policies are --------------------------------------------------

after='replace CMakeLists.txt "include(style_policies.cmake)" "" &&
    last CMakeLists.txt "include(style_policies.cmake)"'
check "a policy after the checks" configure "" \
    "$after && policies 'style_policy(GLOBAL FORMAT FAIL)'" \
    "style_policy(GLOBAL FORMAT) has to come before add_static_analysis()"
check "a preset after the checks" configure "" "$after" \
    "style_preset(recommended) has to come before add_static_analysis()"

without_analysis='replace CMakeLists.txt "add_static_analysis(
    SOURCE_DIRS include src
    FULL_SOURCE_DIRS test)" ""'
check "no add_static_analysis()" configure "" "$without_analysis" \
    "There are style policies, but add_static_analysis() is never called, so nothing would check them"

check "turned off" pass "-DSTYLE_ENFORCE=OFF" \
    "$without_analysis && policies 'style_policy(GLOBAL FORMAT FAIL)' \
        'style_policy(PATHS src/* FORMAT OFF)' 'style_policy(GROUP silent FORMAT FAIL)'"

dependency='mkdir other && printf "%s\n" "cmake_minimum_required(VERSION 3.24)" \
    "project(other NONE)" "include(style)" "style_policy(NOWHERE)" > other/CMakeLists.txt &&
    replace CMakeLists.txt "include(style_policies.cmake)" "include(style_policies.cmake)
add_subdirectory(other)"'
check "the policies of a dependency" pass "" "$dependency"

# ---- Groups and subsystems ---------------------------------------------------

# Two subsystems, of which wire is in two groups.
subsystems='mkdir -p wire/src audio/src &&
    echo "int getWireId(void) { return 1; }" > wire/src/wire.c &&
    echo "int getAudioId(void) { return 2; }" > audio/src/audio.c &&
    replace CMakeLists.txt "include(staticAnalysis)" "include(staticAnalysis)
include(architecture)
add_subsystem(wire PURPOSE \"w\" SOURCES wire/src/wire.c)
add_subsystem(audio PURPOSE \"a\" SOURCES audio/src/audio.c)
arch_group(portable SUBSYSTEMS wire)
arch_group(sound SUBSYSTEMS wire audio)
arch_group(vendor HEADERS stm32*.h)"'
# with_subsystems <name> <expected> <policies> <patterns...>
with_subsystems() {
    local name=$1 expected=$2 text=$3
    shift 3
    check "$name" "$expected" "" "$subsystems && policies $text" "$@"
}
with_subsystems "an unknown group" configure "'style_policy(GROUP silent FORMAT FAIL)'" \
    "style_policy(GROUP silent FORMAT): there is no group called silent"
with_subsystems "a group without subsystems" configure "'style_policy(GROUP vendor FORMAT FAIL)'" \
    "style_policy(GROUP vendor FORMAT): arch_group(vendor) has no subsystems"
with_subsystems "an unknown subsystem" configure "'style_policy(SUBSYSTEM video FORMAT FAIL)'" \
    "style_policy(SUBSYSTEM video FORMAT): there is no subsystem called video"
with_subsystems "looser than a group" configure \
    "'style_policy(GROUP sound FORMAT FAIL)' 'style_policy(SUBSYSTEM audio FORMAT WARN)'" \
    "style_policy(SUBSYSTEM audio FORMAT) is looser than style_policy(GROUP sound FORMAT), so it needs BECAUSE"
with_subsystems "a group that is looser in one language" configure \
    "'style_policy(GLOBAL NOUN_NAME FAIL)' \
     'style_policy(LANGUAGE CXX NOUN_NAME OFF BECAUSE \"x\")' \
     'style_policy(GROUP portable NOUN_NAME WARN)'" \
    "style_policy(GROUP portable NOUN_NAME) is looser than style_policy(GLOBAL NOUN_NAME), so it needs BECAUSE"

# ---- What holds where --------------------------------------------------------

# Defines print_levels(), which prints the level of each rule, language and path after it.
define_print_levels() {
    cat >> CMakeLists.txt <<'EOF'
function(print_levels)
    foreach(QUERY IN LISTS ARGN)
        string(REGEX MATCH "^([^ ]+) ([^ ]+) (.+)$" IGNORED "${QUERY}")
        _style_find_level(IS "${CMAKE_MATCH_1}" "${CMAKE_MATCH_2}" "${CMAKE_MATCH_3}")
        message(STATUS "${QUERY} is ${IS_LEVEL}, by [${IS_WHERE}] [${IS_WHY}]")
    endforeach()
endfunction()
EOF
}
# levels <name> <policies> <queries> <patterns...>
levels() {
    local name=$1 text=$2 queries=$3
    shift 3
    check "$name" pass "" "$subsystems && policies $text &&
        define_print_levels && last CMakeLists.txt 'print_levels($queries)'" "$@"
}

levels "the preset" "'style_preset(recommended)'" \
    '"FORMAT C src/scale.c" "NOUN_NAME CXX src/label.cpp" "SCENARIO_COMMENT CXX test/kit_test.cpp"' \
    "FORMAT C src/scale.c is FAIL, by [] []" \
    "NOUN_NAME CXX src/label.cpp is WARN, by [] []" \
    "SCENARIO_COMMENT CXX test/kit_test.cpp is OFF, by [] []"
levels "no preset" "'style_policy(GLOBAL FORMAT WARN)'" \
    '"FORMAT C src/scale.c" "NOUN_NAME C src/scale.c"' \
    "FORMAT C src/scale.c is WARN, by [GLOBAL] []" \
    "NOUN_NAME C src/scale.c is OFF, by [] []"
levels "each scope" \
    "'style_preset(recommended)' \
     'style_policy(GLOBAL NOUN_NAME FAIL)' \
     'style_policy(LANGUAGE C NOUN_NAME OFF BECAUSE \"c\")' \
     'style_policy(GROUP sound NOUN_NAME WARN BECAUSE \"g\")' \
     'style_policy(SUBSYSTEM audio NOUN_NAME FAIL)' \
     'style_policy(PATHS audio/* NOUN_NAME OFF BECAUSE \"p\")'" \
    '"NOUN_NAME CXX src/label.cpp" "NOUN_NAME C src/scale.c" "NOUN_NAME C wire/src/wire.c" "NOUN_NAME C audio/src/audio.c"' \
    "NOUN_NAME CXX src/label.cpp is FAIL, by [GLOBAL] []" \
    "NOUN_NAME C src/scale.c is OFF, by [LANGUAGE C] [c]" \
    "NOUN_NAME C wire/src/wire.c is WARN, by [GROUP sound] [g]" \
    "NOUN_NAME C audio/src/audio.c is OFF, by [PATHS audio/*] [p]"
levels "a subsystem over its group" \
    "'style_policy(GROUP sound NOUN_NAME WARN)' 'style_policy(SUBSYSTEM audio NOUN_NAME FAIL)'" \
    '"NOUN_NAME C audio/src/audio.c" "NOUN_NAME C wire/src/wire.c"' \
    "NOUN_NAME C audio/src/audio.c is FAIL, by [SUBSYSTEM audio] []" \
    "NOUN_NAME C wire/src/wire.c is WARN, by [GROUP sound] []"
levels "the stricter of two groups" \
    "'style_policy(GROUP portable NOUN_NAME FAIL)' \
     'style_policy(GROUP sound NOUN_NAME WARN)'" \
    '"NOUN_NAME C wire/src/wire.c"' \
    "NOUN_NAME C wire/src/wire.c is FAIL, by [GROUP portable] []"

finish
