#!/usr/bin/env bash
# Copies the style fixture, changes one thing in each copy, and checks what configuring
# it says, or `check quick` and `check full`. The cases about the policy language only
# configure the copy.
#
# usage: test/test_style.sh [<part of a case's name>]
#
# Runs every case with Ninja and with Makefiles, several at the same time. It needs
# clang-format, clang-tidy and Cppcheck.
set -uo pipefail

test_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
suite=style
fixture=$test_dir/fixtures/style
only=${1:-}
. "$test_dir/harness.sh"
# Many cases run at the same time.
export CMAKEITSO_JOBS=2

# A change can replace it, to run a check. It ends as the check does: pass without
# findings, findings with some, and stuck if the check couldn't finish.
run_check() { :; }
# A change can replace it, to look at more than what the check prints.
afterwards() { :; }
run_steps() {
    [[ -e cmake ]] || ln -s "${test_dir%/*}" cmake
    know_compilers build/sanitized
    if ! eval "cmake -G '$generator' -S . -B build $args"; then
        result=configure
        return
    fi
    run_check
    case $? in
    0) ;;
    1) result=findings ;;
    *) result=stuck ;;
    esac
    afterwards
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

# ---- Formatting --------------------------------------------------------------

# quick <name> <expected> <change> <patterns...>
quick() { check_with quick "$@"; }
full() { check_with full "$@"; }
check_with() {
    local kind=$1 name=$2 expected=$3 change=$4
    shift 4
    check "$kind: $name" "$expected" "" "run_check() { cmake/check $kind --all; } && $change" "$@"
}
# Each puts a space too many in a file.
unformat_c() { replace src/scale.c "int whole = 100" "int  whole = 100"; }
unformat_cpp() { replace src/label.cpp "return std" "return  std"; }
unformat_h() { replace include/kit/scale.h "int scaleValue" "int  scaleValue"; }
unformat_hpp() { replace include/kit/label.hpp "std::string formatLabel" "std::string  formatLabel"; }
unformat_test() { replace test/kit_test.cpp "return scale_correct" "return  scale_correct"; }
accept() { last conf/style_accepted.txt "$1"; }

preset="'style_preset(recommended)'"
warn="'style_policy(GLOBAL FORMAT WARN BECAUSE \"w\")'"
at_warn="policies $preset $warn && unformat_c"
c_finding="src/scale.c:1: error: not formatted; build the format target to fix it [format]"
c_warning="src/scale.c:1: warning: not formatted; build the format target to fix it [format]"
as_before="src/scale.c:1: not formatted; build the format target to fix it [clang-format]"

quick "nothing to report" pass "true" "No findings" "!warning"
full "nothing to report" pass "true" "No findings" "!src/"

quick "formatting at FAIL" findings "unformat_c" "$c_finding" \
    "Seen by: clang-format Why: code that is laid out in one way" \
    "Instead: Build the format target" "1 finding." "!To keep it"
full "formatting in C++, headers and tests" findings \
    "unformat_cpp && unformat_h && unformat_hpp && unformat_test" \
    "src/label.cpp:1: error: not formatted" "include/kit/scale.h:1: error: not formatted" \
    "include/kit/label.hpp:1: error: not formatted" \
    "test/kit_test.cpp:1: error: not formatted" "4 findings."
quick "formatting at WARN" findings \
    "policies $preset 'style_policy(GLOBAL FORMAT WARN BECAUSE \"w\" INSTEAD \"i\")' && unformat_c" \
    "$c_warning" "Why: w Instead: i" \
    "To keep it, add this to conf/style_accepted.txt, with the reason:" \
    "format | src/scale.c | <why it is right here> | *" "1 finding." \
    "A style warning that is right to keep goes in conf/style_accepted.txt"
full "formatting at WARN" findings "$at_warn" "$c_warning" "1 finding."
quick "formatting at OFF" pass \
    "policies $preset 'style_policy(GLOBAL FORMAT OFF BECAUSE \"o\")' && unformat_c" \
    "No findings" "!not formatted"
full "formatting at OFF" pass \
    "policies $preset 'style_policy(GLOBAL FORMAT OFF BECAUSE \"o\")' && unformat_c" \
    "No findings" "!not formatted"
quick "formatting at OFF for some files" findings \
    "policies $preset 'style_policy(PATHS test/* FORMAT OFF BECAUSE \"t\")' &&
        unformat_c && unformat_test" \
    "$c_finding" "!test/kit_test.cpp" "1 finding."
quick "a level for some files, and none elsewhere" findings \
    "policies 'style_policy(PATHS src/scale.c FORMAT FAIL)' && unformat_c && unformat_cpp" \
    "$c_finding" "src/label.cpp:1: not formatted; build the format target to fix it [clang-format]" \
    "2 findings."

# Where nothing says what level FORMAT has, it is as without style policies.
nothing_about_it="policies 'style_policy(GLOBAL NOUN_NAME WARN)' && unformat_c"
quick "no level for formatting" findings "$nothing_about_it" "$as_before" "1 finding." \
    "add it to conf/reviewed.txt" "!To keep it"
quick "no level for formatting, and reviewed" pass \
    "$nothing_about_it && last conf/reviewed.txt 'src/scale.c | clang-format | *'" "No findings"
quick "no policies" findings "policies '' && unformat_c" "$as_before" "!style_accepted"
check "quick: turned off" findings "-DSTYLE_ENFORCE=OFF" \
    "run_check() { cmake/check quick --all; } && unformat_c" "$as_before" "!style_accepted"

# ---- The language ------------------------------------------------------------

for_c="policies $preset 'style_policy(LANGUAGE C FORMAT WARN BECAUSE \"c\")'"
quick "a level for one language" findings "$for_c && unformat_c && unformat_cpp" \
    "$c_warning" "src/label.cpp:1: error: not formatted" "2 findings."
quick "a header that a C source includes" findings "$for_c && unformat_h && unformat_hpp" \
    "include/kit/scale.h:1: warning: not formatted" \
    "include/kit/label.hpp:1: error: not formatted" "2 findings."
cxx_header='printf "%s\n" "#pragma once" "int  only_here;" > include/kit/only.h &&
    replace src/label.cpp "#include \"kit/label.hpp\"" "#include \"kit/label.hpp\"
#include \"kit/only.h\""'
quick "a .h header that only C++ includes" findings "$for_c && $cxx_header" \
    "include/kit/only.h:1: error: not formatted" "1 finding."
c_project='replace CMakeLists.txt "LANGUAGES C CXX" "LANGUAGES C" &&
    rm src/label.cpp test/kit_test.cpp include/kit/label.hpp &&
    printf "%s\n" "int main(void) { return 0; }" > test/kit_test.c &&
    printf "%s\n" "#pragma once" "int  unused_here(void);" > include/kit/unused.h'
quick "a header in a project without C++" findings "$for_c && $c_project" \
    "include/kit/unused.h:1: warning: not formatted" "1 finding."

# A subsystem in C, with a header that no source includes, and two groups.
wire='mkdir -p wire/src wire/include &&
    echo "int getWireId(void) { return 1; }" > wire/src/wire.c &&
    printf "%s\n" "#pragma once" "int  getWireId(void);" > wire/include/wire.h &&
    replace CMakeLists.txt "include(sanitizers)" "include(sanitizers)
include(architecture)
add_subsystem(wire PURPOSE \"w\" SOURCES wire/src/wire.c PUBLIC_HEADERS wire/include/wire.h)
arch_group(portable SUBSYSTEMS wire)" &&
    replace CMakeLists.txt "SOURCE_DIRS include src" "SOURCE_DIRS include src wire"'
quick "a header of a subsystem in C" findings "$for_c && $wire" \
    "wire/include/wire.h:1: warning: not formatted" "1 finding."
quick "a level for a subsystem" findings \
    "policies $preset 'style_policy(SUBSYSTEM wire FORMAT WARN BECAUSE \"s\")' && $wire && unformat_c" \
    "wire/include/wire.h:1: warning: not formatted" "$c_finding" "Why: s"
quick "a level for a group" findings \
    "policies $preset 'style_policy(GROUP portable FORMAT WARN BECAUSE \"g\")' && $wire && unformat_c" \
    "wire/include/wire.h:1: warning: not formatted" "$c_finding" "Why: g"

# ---- Accepted findings -------------------------------------------------------

show_report='afterwards() { cat build/static-analysis/quick-report.txt; }'
quick "an accepted finding" pass \
    "$at_warn && accept 'format | src/scale.c | generated | *' && $show_report" \
    "No findings" "Accepted, as conf/style_accepted.txt says:" "$c_warning"
full "an accepted finding" pass \
    "$at_warn && accept '# why
FORMAT | src/* | generated | /**'" "No findings"
quick "an accepted finding without a reason" findings \
    "$at_warn && accept 'format | src/scale.c | <why it is right here> | *'" \
    "conf/style_accepted.txt:1: error:" \
    "this has to be <rule> | <path> | <reason> | <the line of code>, with a reason" \
    "$c_warning" "2 findings."
quick "an accepted finding at FAIL" findings \
    "unformat_c && accept 'format | src/scale.c | generated | *'" "$c_finding" \
    "conf/style_accepted.txt:1: error: format is FAIL at src/scale.c:1, which can't be accepted" \
    "change the policy with style_policy()" "2 findings."
unused="policies $preset $warn && accept 'format | src/scale.c | generated | *'"
full "an entry that matches nothing" findings "$unused" \
    "conf/style_accepted.txt:1: this entry no longer matches anything; remove or update it [accepted]" \
    "1 finding."
quick "an entry that matches nothing" pass "$unused" "No findings"
full "reviewed.txt can't accept a finding with a level" findings \
    "unformat_c && last conf/reviewed.txt 'src/scale.c | clang-format | *'" "$c_finding" \
    "conf/reviewed.txt:1: this entry no longer matches anything" "2 findings."

# ---- With behaviour policies too ---------------------------------------------

both='printf "%s\n" "HeaderFilterRegex: /(include|src|test)/" > conf/clang-tidy &&
    replace CMakeLists.txt "include(style_policies.cmake)" "include(style_policies.cmake)
include(behaviour)
include(behaviour_policies.cmake)" &&
    printf "%s\n" "behaviour_preset(recommended)" > behaviour_policies.cmake'
unused_variable='last src/scale.c "
int twice(int value);
/** */
int twice(int value) {
    int half = value / 2;
    return value * 2;
}"'
quick "behaviour and style findings" findings "$both && $at_warn && $unused_variable" \
    "$c_warning" "[suspicious-code]" "2 findings." \
    "A warning that is right to keep goes in conf/behaviour_accepted.txt" \
    "A style warning that is right to keep goes in conf/style_accepted.txt"
quick "each side accepts its own" pass \
    "$both && $at_warn && $unused_variable && accept 'format | src/scale.c | r | *' &&
        last conf/behaviour_accepted.txt 'suspicious-code | src/scale.c | r | int half = value / 2;'" \
    "No findings"
quick "neither side accepts the other's" findings \
    "$both && $at_warn && $unused_variable &&
        accept 'suspicious-code | src/scale.c | r | int half = value / 2;' &&
        last conf/behaviour_accepted.txt 'clang-format | src/scale.c | r | *'" \
    "$c_warning" "2 findings."

# ---- For a commit ------------------------------------------------------------

# Commits the fixture, so that a case can stage its changes.
committed='git add CMakeLists.txt style_policies.cmake conf src include test &&
    git -c user.name=t -c user.email=t@example.invalid commit -qm kept'
staged_check='run_check() { cmake/check quick --all --staged "$PWD/.git/index"; }'
check "a commit: a finding in a file that isn't staged" findings "" \
    "policies $preset $warn && $committed && unformat_c && unformat_cpp &&
        git add src/scale.c && $staged_check" \
    "In files with nothing staged, so these only stop the push: src/label.cpp:1: warning:" \
    "For this commit: src/scale.c:1: warning:"
check "a commit: only findings that aren't staged" pass "" \
    "policies $preset $warn && $committed && unformat_cpp && $staged_check" \
    "In files with nothing staged, so these only stop the push: src/label.cpp:1: warning:"
check "a commit: a new reason" pass "" \
    "policies $preset $warn && $committed && unformat_c &&
        accept 'format | src/scale.c | generated | *' &&
        git add src/scale.c conf/style_accepted.txt && $staged_check" \
    "This commit adds reasons to conf/style_accepted.txt: format | src/scale.c | generated | *"

finish
