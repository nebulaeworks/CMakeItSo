#!/usr/bin/env bash
# Copies the style fixture, changes one thing in each copy, and checks what configuring
# it says, or `check quick` and `check full`. The cases about the policy language only
# configure the copy.
#
# usage: test/test_style.sh [<part of a case's name>]
#
# Runs every case with Ninja and with Makefiles, several at the same time. It needs
# clang-format, clang-tidy, Cppcheck and Go.
set -uo pipefail

test_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
suite=style
fixture=$test_dir/fixtures/style
only=${1:-}
. "$test_dir/harness.sh"
# Many cases run at the same time.
export CMAKEITSO_JOBS=2

# Most cases turn rules on that need the style checker. It is built once, for all of them.
(cd "$test_dir/../style/checker" && CGO_ENABLED=0 go build -buildvcs=false -o "$work/checker" .) ||
    exit 1
# What configuring is given. A change can empty it, to have the checker built.
checker="-DSTYLE_CHECKER_EXECUTABLE='$work/checker'"
# And a word file of a few words, so that nothing is downloaded. A change can empty it too.
tagger=$test_dir/fixtures/style-tagger.txt
words="-DSTYLE_TAGGER_FILE='$tagger'"

# A change can replace it, to run a check. It ends as the check does: pass without
# findings, findings with some, and stuck if the check couldn't finish.
run_check() { :; }
# A change can replace it, to look at more than what the check prints.
afterwards() { :; }
run_steps() {
    [[ -e cmake ]] || ln -s "${test_dir%/*}" cmake
    know_compilers build/sanitized
    if ! eval "cmake -G '$generator' -S . -B build $checker $words $args"; then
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

# ---- The checker -------------------------------------------------------------

own='checker='
program=build/_deps/style-checker/style-checker
# Each ends with findings if it isn't so.
splits="run_check() { [[ \$(echo userIDs | $program split) == 'user ids' ]]; }"
unbuilt='run_check() { [[ ! -e build/_deps/style-checker ]]; }'
no_go=-DSTYLE_GO_EXECUTABLE=/no/go

check "the checker: built for the preset" pass "" "$own && $splits"
check "the checker: built for one naming rule" pass "" \
    "$own && policies 'style_policy(GLOBAL NOUN_NAME WARN)' && $splits"
check "the checker: built for a comment rule in some files" pass "" \
    "$own && policies 'style_policy(PATHS src/* MISSING_COMMENT FAIL)' && $splits"
check "the checker: not built for case styles and formatting" pass "$no_go" \
    "$own && policies 'style_policy(GLOBAL CASE_STYLE WARN)' 'style_policy(GLOBAL FORMAT FAIL)' &&
        $unbuilt"
all_off() {
    local rule
    for rule in BOOL_NAME QUERY_NAME ACCESSOR_NAME VERB_FIRST CONVERSION_NAME NOUN_NAME \
        PLURAL_NAME ENUM_NAME TEMPLATE_PARAMETER_NAME SINGLE_LETTER UNKNOWN_WORD \
        MISSING_COMMENT INCOMPLETE_COMMENT COMMENT_FORM IMPLEMENTATION_COMMENT \
        SCENARIO_COMMENT; do
        last style_policies.cmake "style_policy(GLOBAL $rule OFF BECAUSE \"o\")"
    done
}
check "the checker: not built with every naming and comment rule OFF" pass "$no_go" \
    "$own && all_off && last style_policies.cmake 'style_policy(GLOBAL CASE_STYLE OFF BECAUSE \"o\")' &&
        $unbuilt"
# That a namespace is one word is the checker's part of the case styles.
check "the checker: built for case styles where a namespace is in small letters" pass "" \
    "$own && policies 'style_name(NAMESPACE lower_case)' 'style_policy(GLOBAL CASE_STYLE WARN)' &&
        $splits"
check "the checker: not built where a namespace is written another way" pass "$no_go" \
    "$own && policies 'style_name(NAMESPACE CamelCase)' 'style_policy(GLOBAL CASE_STYLE WARN)' &&
        $unbuilt"
check "the checker: not built with the policies turned off" pass "$no_go -DSTYLE_ENFORCE=OFF" \
    "$own && $unbuilt"
check "the checker: one that is named, so no Go" pass "$no_go" "$unbuilt"
check "the checker: a named one that isn't there" configure \
    "-DSTYLE_CHECKER_EXECUTABLE=/no/checker" "$own" \
    "STYLE_CHECKER_EXECUTABLE is /no/checker, and there is no such file"
check "the checker: no Go" configure "$no_go" "$own" \
    "need Go" "-DSTYLE_CHECKER_EXECUTABLE=<path>"
check "the checker: a build that fails" configure \
    "-DSTYLE_GO_EXECUTABLE=$(type -P false)" "$own" "Building the style checker with"
check "the checker: built for this machine, whatever the Go settings" pass "" \
    "$own && printf 'go 1.22\n' > go.work &&
        export GOWORK=\"\$PWD/go.work\" GOFLAGS=-n GOOS=windows && $splits"
# A copy of CMakeItSo, so that the case can change the checker's source.
copied='mkdir cmake &&
    cp -r "${test_dir%/*}"/{*.cmake,architecture,behaviour,check,common,hooks,staticAnalysis,style} cmake'
newer='run_check() {
    local source=cmake/style/checker files
    files=$(ls -R $source)
    touch before && cmake -S . -B build && [[ ! '$program' -nt before ]] &&
    replace $source/main.go "\"usage: \"" "\"newer usage: \"" &&
        cmake --build build --target kit &&
        # It exits with 2 where it prints how it is used.
        [[ $('$program' 2>&1) == *"newer usage:"* ]] &&
        [[ $(ls -R $source) == "$files" ]]
}'
check "the checker: replaced only when its source changes, where nothing is written" pass "" \
    "$own && $copied && $newer"

# ---- The words ---------------------------------------------------------------

index=build/_deps/style-words/words.index
unindexed='run_check() { [[ ! -e build/_deps/style-words ]]; }'
# A place that can't be downloaded from, for where nothing may be.
nowhere='-DSTYLE_TAGGER_URL=file:///no/words'
# has <word> <pattern>: whether the index reads the word in this way.
define_has="has() { grep -P \"^\$1\\t\" $index | grep -qF -- \"\$(printf '%b' \"\$2\")\"; }"

# The tagger's words, with its verbs renamed, and CMakeItSo's own.
merged="run_check() {
    $define_has
    has dance 'dance\tXVB' && has get 'get\tVB' && has queue 'queue\tNN:collective' &&
        has conn 'conn\tNN' && ! has conn VB && has http 'HTTP\tNNP'
}"
check "words: from a named file, and CMakeItSo's own" pass "" "$merged"
# The project's file is read when it is added, changed and removed, and a build after none
# of those leaves the index as it is.
projects="run_check() {
    $define_has
    ! has gizmo NN &&
        printf '# ours\ngizmo noun\n' > conf/style_words.txt && cmake --build build --target kit &&
        has gizmo 'gizmo\tNN' &&
        printf '!dance adjective\n' > conf/style_words.txt && cmake --build build --target kit &&
        ! has gizmo NN && has dance 'dance\tJJ' && ! has dance XVB &&
        touch before && cmake -S . -B build && [[ ! $index -nt before ]] &&
        rm conf/style_words.txt && cmake --build build --target kit &&
        has dance 'dance\tXVB'
}"
check "words: the project's own, and again when they change" pass "" "$projects"
others="run_check() {
    $define_has
    printf 'newt\tnewt\tNN\n' >> tagger.txt && cmake --build build --target kit &&
        has newt 'newt\tNN' &&
        printf 'gizmo noun\n' >> cmake/style/words/verbs.txt && cmake --build build --target kit &&
        has gizmo 'gizmo\tNN' &&
        printf 'doodad noun\n' > cmake/style/words/more.txt && cmake --build build --target kit &&
        has doodad 'doodad\tNN'
}"
check "words: again when the named file or CMakeItSo's own change" pass "" \
    "$copied && cp '$tagger' tagger.txt && words=\"-DSTYLE_TAGGER_FILE='\$PWD/tagger.txt'\" && $others"
# A part of the file, as a download that failed can leave.
part='mkdir -p build/_deps/style-words && echo part > build/_deps/style-words/english-tagger.txt'
check "words: the hint again after a download that failed" configure "$nowhere" \
    "words= && $part" "name a copy with -DSTYLE_TAGGER_FILE=<path>"
check "words: the project's own, in another configuration directory" pass "" \
    "mv conf settings && printf 'gizmo noun\n' > settings/style_words.txt &&
        replace CMakeLists.txt 'SOURCE_DIRS include src' 'CONFIG_DIR settings
    SOURCE_DIRS include src' && run_check() { grep -q ^gizmo $index; }"
check "words: a bad line of the project's" configure "" \
    "printf 'gizmo noun\ngizmo thing\n' > conf/style_words.txt" \
    "/conf/style_words.txt:2: there is no kind thing"
check "words: a named file that isn't there" configure "-DSTYLE_TAGGER_FILE=/no/words" "true" \
    "STYLE_TAGGER_FILE is /no/words, and there is no such file"
check "words: a downloaded file that is another one" configure \
    "-DSTYLE_TAGGER_URL=file://'$tagger'" "words=" "file DOWNLOAD HASH mismatch"
check "words: a download that fails" configure "$nowhere" "words=" \
    "name a copy with -DSTYLE_TAGGER_FILE=<path>" "file DOWNLOAD cannot compute hash"
check "words: not needed by the comment rules, or by that about template parameters" pass \
    "$nowhere" "words= && policies 'style_policy(GLOBAL MISSING_COMMENT WARN)' \
        'style_policy(GLOBAL TEMPLATE_PARAMETER_NAME WARN)' && $unindexed"
# A letter with a number may be a word, such as u8.
check "words: needed for single letters" configure "$nowhere" \
    "words= && policies 'style_policy(GLOBAL SINGLE_LETTER WARN)'" \
    "file DOWNLOAD cannot compute hash"
check "words: needed by one rule for some files" configure "$nowhere" \
    "words= && policies 'style_policy(PATHS src/* UNKNOWN_WORD WARN)'" \
    "file DOWNLOAD cannot compute hash"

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

# ---- How names are written ---------------------------------------------------

rejected "a name of an unknown kind" "'style_name(VALUE camelBack)'" \
    "style_name(VALUE camelBack): there is no such kind. There are: TYPE CONCEPT FUNCTION"
rejected "a name in an unknown case" "'style_name(TYPE PascalCase)'" \
    "style_name(TYPE PascalCase): there is no such case. There are: lower_case UPPER_CASE camelBack CamelCase"
rejected "a name without a case" "'style_name(TYPE)'" "style_name(TYPE) needs a kind and a case"
rejected "a name in an unknown language" "'style_name(TYPE CamelCase LANGUAGE Rust)'" \
    "style_name(TYPE CamelCase): there is no language Rust. There are: C and CXX"
rejected "a prefix with other characters" "'style_name(MEMBER lower_case PREFIX m-)'" \
    "style_name(MEMBER lower_case): PREFIX can only have letters, digits and _"
rejected "a suffix without a value" "'style_name(MEMBER lower_case SUFFIX)'" \
    "style_name(MEMBER lower_case): SUFFIX needs a value"
rejected "a name with an argument too many" "'style_name(TYPE CamelCase lower)'" \
    "style_name(TYPE CamelCase lower): unknown arguments: lower"
rejected "the same name twice" "'style_name(TYPE CamelCase)' 'style_name(TYPE lower_case)'" \
    "style_name(TYPE lower_case) has already been set"
rejected "a name of a preset" "'style_preset_name(TYPE CamelCase)'" \
    "style_preset_name(): this is only for preset files. Use style_name() in policies"
check "a name after the checks" configure "" \
    "$after && policies 'style_name(TYPE CamelCase)'" \
    "style_name(TYPE CamelCase) has to come before add_static_analysis()"
check "only names, without add_static_analysis()" configure "" \
    "$without_analysis && policies 'style_name(TYPE CamelCase)'" \
    "There are style policies, but add_static_analysis() is never called"

# ---- Case styles -------------------------------------------------------------

# The code that these add isn't formatted, and its names are only there for their case.
no_format="'style_policy(GLOBAL FORMAT OFF BECAUSE \"f\")'"
no_words="'style_policy(GLOBAL UNKNOWN_WORD OFF BECAUSE \"u\")'"
no_letters="'style_policy(GLOBAL SINGLE_LETTER OFF BECAUSE \"s\")'"
cased="policies $preset $no_format $no_words $no_letters"
# Names of several kinds, written wrongly.
wrong_c() {
    cat >> src/scale.c <<'EOF'
struct Bad_Tag {
    int Bad_Field;
};
enum scale_step { lower_step };
static const int file_limit = 2;
#define DOUBLE_OF(x) ((x) * 2)
/** */
int Bad_Function(const int Bad_Parameter) {
    static int Kept_Count = 0;
    int First_One = file_limit, Second_One = DOUBLE_OF(Bad_Parameter);
    struct Bad_Tag tag = {First_One};
    Kept_Count += tag.Bad_Field + Second_One + lower_step;
    return Kept_Count;
}
EOF
}
wrong_cxx() {
    # A concept needs the -std that CMake leaves out for the compiler's own standard.
    replace CMakeLists.txt "CMAKE_CXX_STANDARD 20" "CMAKE_CXX_STANDARD 23" &&
        cat >> src/label.cpp <<'EOF'
namespace Kit_Space {
constexpr int max_count = 4;
using Bad_alias = int;
template <class value_T> concept bad_concept = true;
struct bad_widget {
    void Bad_Method() {}
    int count = max_count;

  private:
    Bad_alias Private_Field = 0;
};
enum class Colour { dark_red };
} // namespace Kit_Space
EOF
}
wrong="invalid case style for"

quick "wrong names in C" findings "$cased && wrong_c" \
    "src/scale.c:" "warning: $wrong struct 'Bad_Tag' [case-style]" \
    "Seen by: readability-identifier-naming Why: the case of a name tells what kind" \
    "Instead: Write it in the case that is configured for its kind" \
    "case-style | src/scale.c | <why it is right here> | struct Bad_Tag {" \
    "$wrong member 'Bad_Field'" "$wrong enum constant 'lower_step'" \
    "$wrong global constant 'file_limit'" "$wrong macro definition 'DOUBLE_OF'" \
    "$wrong function 'Bad_Function'" "$wrong constant parameter 'Bad_Parameter'" \
    "$wrong static variable 'Kept_Count'" "$wrong variable 'First_One'" \
    "$wrong variable 'Second_One'"
quick "wrong names in C++" findings "$cased && wrong_cxx" \
    "$wrong namespace 'Kit_Space' [case-style]" "$wrong constexpr variable 'max_count'" \
    "$wrong type alias 'Bad_alias'" "$wrong concept 'bad_concept'" "$wrong struct 'bad_widget'" \
    "$wrong method 'Bad_Method'" "$wrong private member 'Private_Field'" \
    "$wrong enum constant 'dark_red'"
full "wrong names" findings "$cased && wrong_c && wrong_cxx" \
    "$wrong struct 'Bad_Tag' [case-style]" "$wrong struct 'bad_widget' [case-style]"

# Each file also has a name that is reported, to show that it is checked.
exempt() {
    mkdir -p vendor &&
        printf '%s\n' '#pragma once' '#define vendorMacro 1' 'void HAL_Weak_Callback(int value);' \
            > vendor/vendor.h &&
        printf '%s\n' '/* A guard' ' * after comments. */' '// and another' '#ifndef kit_guard_h' \
            '#define kit_guard_h' '#define _kit_private 1' '#define wrong_macro 1' '#endif' \
            > include/kit/guard.h &&
        last CMakeLists.txt 'target_include_directories(kit PRIVATE vendor)' &&
        cat >> src/scale.c <<'EOF' &&
#include "kit/guard.h"
#include <vendor.h>
void HAL_Weak_Callback(int value) { (void)value; }
/** */
int test_outside_the_tests(void) { return 0; }
EOF
        cat >> src/label.cpp <<'EOF' &&
#include <cstddef>
#include <utility>
struct Buffer {
    using value_type = int;
    using iterator = int *;
    void push_back(value_type) {}
    static constexpr bool value = true;
    struct my_size_type {};
};
template <std::size_t N, std::size_t... Is> void expandAll(std::index_sequence<Is...>) {}
extern "C" int LLVMFuzzerTestOneInput(const unsigned char *, unsigned long) { return 0; }
EOF
        cat >> test/kit_test.cpp <<'EOF'
void test_scaling() {}
void scaling_test() {}
void Latest_Scaling() {}
EOF
}
quick "names that aren't checked" findings "$cased && exempt" \
    "$wrong macro definition 'wrong_macro'" "$wrong function 'test_outside_the_tests'" \
    "$wrong struct 'my_size_type'" "$wrong function 'Latest_Scaling'" \
    "!kit_guard_h" "!_kit_private" "!vendorMacro" "!'HAL_Weak_Callback'" "!'value_type'" \
    "!'iterator'" "!'push_back'" "!variable 'value'" "!'N'" "!'Is'" \
    "!'LLVMFuzzerTestOneInput'" "!'test_scaling'" "!'scaling_test'"

# scale.h is included by C and C++, only.h by C++ alone.
headers='printf "%s\n" "struct scale_range {};" "struct ScaleLimit {};" >> include/kit/scale.h &&
    printf "%s\n" "#pragma once" "struct only_here {};" "struct OnlyThere {};" \
        > include/kit/only.h &&
    printf "%s\n" "struct label_style {};" >> include/kit/label.hpp &&
    replace src/label.cpp "#include \"kit/label.hpp\"" "#include \"kit/label.hpp\"
#include \"kit/only.h\"
#include \"../include/kit/scale.h\""'
quick "the language of a header" findings "$cased && $headers" \
    "include/kit/scale.h:" "$wrong struct 'ScaleLimit'" "!'scale_range'" \
    "include/kit/only.h:2: warning: $wrong struct 'only_here'" "!'OnlyThere'" \
    "include/kit/label.hpp:" "$wrong struct 'label_style'" "3 findings."

quick "a kind for both languages" findings "$cased 'style_name(FUNCTION lower_case)'" \
    "$wrong function 'scaleValue'" "$wrong function 'formatLabel'"
quick "a kind for one language" findings \
    "$cased 'style_name(FUNCTION lower_case LANGUAGE CXX)'" \
    "$wrong function 'formatLabel'" "!'scaleValue'"
quick "a kind for one language over one for both" findings \
    "$cased 'style_name(FUNCTION camelBack LANGUAGE C)' 'style_name(FUNCTION lower_case)'" \
    "$wrong function 'formatLabel'" "!'scaleValue'"
affix='printf "%s\n" "struct Widget {" "    int count = 0;" "    int m_size = 0;" "" \
    "  private:" "    int total = 0;" "};" >> src/label.cpp &&
    printf "%s\n" "struct range_of {" "    int low;" "};" >> src/scale.c'
quick "a prefix, which private members also need" findings \
    "$cased 'style_name(MEMBER lower_case PREFIX m_ LANGUAGE CXX)' && $affix" \
    "$wrong member 'count'" "$wrong private member 'total'" "!'m_size'" "!'low'"
follows='printf "%s\n" "/** */" "int sumOf(int first_part) {" "    int whole_sum = first_part;" \
    "    return whole_sum;" "}" >> src/scale.c'
quick "kinds that follow the variables" findings \
    "$cased 'style_name(VARIABLE camelBack)' && $follows" \
    "$wrong parameter 'first_part'" "$wrong variable 'whole_sum'" \
    "$wrong local constant 'scale_correct'" "!'percent'"

# Only a const that the whole program has one of is a constant.
consts='printf "%s\n" "struct Gadget {" "    const int SerialId = 1;" \
    "    static const int max_uses = 2;" "" "  private:" "    const int OwnerId = 3;" "};" \
    >> src/label.cpp &&
    printf "%s\n" "/** */" "int countUp(void) {" "    static const int first_step = 1;" \
        "    return first_step;" "}" >> src/scale.c'
quick "what is a constant" findings "$cased && $consts" \
    "$wrong member 'SerialId'" "$wrong private member 'OwnerId'" \
    "$wrong class constant 'max_uses'" "!'first_step'"
quick "const members have the style of members" findings \
    "$cased 'style_name(PRIVATE_MEMBER lower_case PREFIX m_ LANGUAGE CXX)' &&
        printf '%s\n' 'class Gadget {' '    const int owner_id = 3;' '    const int m_serial = 1;' \
            '};' >> src/label.cpp" \
    "$wrong private member 'owner_id'" "!'m_serial'"

# Without a preset, only what the project names is checked.
only_constants="policies 'style_name(CONSTANT UPPER_CASE)' 'style_policy(GLOBAL CASE_STYLE WARN)'"
constants='printf "%s\n" "static const int file_limit = 2;" "/** */" \
    "int Bad_Function(const int Fixed_One) {" "    const int Local_One = Fixed_One;" \
    "    return Local_One + file_limit;" "}" >> src/scale.c'
quick "one kind without a preset" findings "$only_constants && $constants" \
    "$wrong global constant 'file_limit'" "!'Fixed_One'" "!'Local_One'" "!'Bad_Function'" \
    "1 finding."
quick "names without a level" pass "policies 'style_name(FUNCTION lower_case)'" \
    "No findings" "!case style"

# check quick only runs clang on the C++ tests to look at their names.
warned='replace CMakeLists.txt "set(CMAKE_CXX_STANDARD 20)" "set(CMAKE_CXX_STANDARD 20)
add_compile_options(-Wall -Werror)" &&
    replace test/kit_test.cpp "int main() {" "int main() {
    int unused_value = 0;"'
quick "case styles with the project's -Werror" pass "$cased && $warned" \
    "No findings" "!unused_value"
quick "case styles at OFF" pass \
    "$cased 'style_policy(GLOBAL CASE_STYLE OFF BECAUSE \"o\")' && wrong_c &&
        run_check() { cmake/check quick --all && ! ls -d build/static-analysis/case-*; }" \
    "!case style"
quick "case styles at OFF for one language" findings \
    "$cased 'style_policy(LANGUAGE C CASE_STYLE OFF BECAUSE \"c\")' && wrong_c && wrong_cxx" \
    "$wrong struct 'bad_widget'" "!'Bad_Tag'" "!'Bad_Function'"
quick "case styles at OFF for some files" findings \
    "$cased 'style_policy(PATHS src/scale.c CASE_STYLE OFF BECAUSE \"p\")' && wrong_c && wrong_cxx" \
    "$wrong struct 'bad_widget'" "!'Bad_Tag'" "!'Bad_Function'"
quick "case styles at FAIL" findings "$cased 'style_policy(GLOBAL CASE_STYLE FAIL)' && wrong_c" \
    "error: $wrong struct 'Bad_Tag'" "!To keep it"

bad_value='printf "%s\n" "int Bad_Value = 1;" >> src/scale.c'
kept="accept 'case-style | src/scale.c | generated | int Bad_Value = 1;'"
quick "an accepted name" pass "$cased && $bad_value && $kept && $show_report" \
    "No findings" "Accepted, as conf/style_accepted.txt says:" "$wrong global variable 'Bad_Value'"
full "an accepted name" pass \
    "$cased && $bad_value && accept 'CASE_STYLE | src/* | generated | int Bad_Value = 1;'" \
    "No findings"
full "an accepted name that is gone" findings "$cased && $kept" \
    "conf/style_accepted.txt:1: this entry no longer matches anything"

# ---- Names -------------------------------------------------------------------

# Each adds lines to a file, laid out as clang-format has them.
add_c() { printf '%s\n' "$@" >> src/scale.c; }
add_cxx() { printf '%s\n' "$@" >> src/label.cpp; }
unknown_c() { add_c "/** */" "int frobValue(void) { return 0; }"; }
unknown_cxx() { add_cxx "/** */" "int frobUnit() { return 0; }"; }
unknown_test() { printf '%s\n' "int frobScale() { return 0; }" >> test/kit_test.cpp; }
named="policies $preset $no_format"
frob="'frob' in frobValue is not a known word"

quick "an unknown word" findings "unknown_c" \
    "src/scale.c:13: warning: $frob: write a whole word, or add it to style_words.txt [unknown-word]" \
    "Why: a word that no list has" "Instead: Write a whole word, or add a line <word> <kind>" \
    "unknown-word | src/scale.c | <why it is right here> | int frobValue(void) { return 0; }" \
    "1 finding."
full "an unknown word in a test" findings "unknown_test" "'frob' in frobScale" "1 finding."
quick "an unknown word in a test" findings "unknown_test" "test/kit_test.cpp:" "'frob' in frobScale"
# The report runs again after the word is added.
added='run_check() { ! cmake/check quick --all &&
    printf "frob noun\n" > conf/style_words.txt && cmake/check quick --all; }'
check "an unknown word that the project adds" pass "" "$added && unknown_c" "No findings"
quick "a word in several files is one finding" findings \
    "unknown_c && unknown_cxx && unknown_test" \
    "src/scale.c:13: warning: $frob" "(also in src/label.cpp, test/kit_test.cpp) [unknown-word]" \
    "!frobUnit" "1 finding."
quick "a word at FAIL in one file" findings \
    "$named 'style_policy(PATHS src/label.cpp UNKNOWN_WORD FAIL)' && unknown_c && unknown_cxx" \
    "error: 'frob' in frobUnit is not a known word" "(also in src/scale.c)" "1 finding."
quick "a word accepted in one file" findings \
    "unknown_c && unknown_cxx &&
        accept 'unknown-word | src/scale.c | generated | int frobValue(void) { return 0; }' &&
        $show_report" \
    "'frob' in frobUnit" "!(also in" "1 finding." "Accepted, as conf/style_accepted.txt says:"
full "a word accepted in every file" pass \
    "unknown_c && unknown_cxx &&
        accept 'UNKNOWN_WORD | src/scale.c | generated | int frobValue(void) { return 0; }' &&
        accept 'unknown-word | src/label.cpp | generated | int frobUnit() { return 0; }'" \
    "No findings"
full "an accepted word that is gone" findings \
    "accept 'unknown-word | src/scale.c | generated | int frobValue(void) { return 0; }'" \
    "conf/style_accepted.txt:1: this entry no longer matches anything"
quick "unknown words at OFF for some files" findings \
    "$named 'style_policy(PATHS src/scale.c UNKNOWN_WORD OFF BECAUSE \"p\")' &&
        unknown_c && unknown_cxx" \
    "src/label.cpp:" "'frob' in frobUnit" "!frobValue" "!(also in" "1 finding."

letters='add_c "/** */" "int unitValue(int v) {" "    for (int i = 0; i < v; ++i) {}" \
    "    return v;" "}"'
quick "a single letter, but not that of a counter" findings "$named && $letters" \
    "src/scale.c:13: warning: 'v' is a single letter: write what it is [single-letter]" \
    "!'i'" "1 finding."
quick "single letters at OFF" pass \
    "$named 'style_policy(GLOBAL SINGLE_LETTER OFF BECAUSE \"o\")' && $letters" "No findings"
# u8 is a word, and the M of a macro is what the preset has it end in.
short='add_c "#define SCALE_UNIT_M(value) (value)" "typedef int scale_value_t;" &&
    printf "%s\n" "typedef int unit_value_t;" >> include/kit/scale.h'
quick "what isn't a single letter" pass "$named && $short" "No findings"
quick "a letter that a C++ alias ends in" findings \
    "$named && add_cxx 'using ScaleValue_t = int;'" \
    "'t' in ScaleValue_t is a single letter" "invalid case style for type alias" "2 findings."
# The check of the names runs again when how they are written changes, also with Makefiles.
restyled='run_check() { cmake/check quick --all &&
    last style_policies.cmake "style_name(MACRO UPPER_CASE)" && cmake/check quick --all; }'
check "a name again after its style changes" findings "" "$restyled && $named && $short" \
    "'m' in SCALE_UNIT_M is a single letter"

quick "a namespace of two words" findings \
    "$named && add_cxx 'namespace scale_unit {}'" \
    "warning: namespace scale_unit is more than one word: name it with one [case-style]" \
    "Seen by: style-checker" "1 finding."
quick "a namespace of two words that isn't in small letters either" findings \
    "$named && add_cxx 'namespace scaleUnit {}'" \
    "Seen by: readability-identifier-naming, style-checker" "1 finding."
quick "a namespace where it is written another way" pass \
    "$named 'style_name(NAMESPACE camelBack)' && add_cxx 'namespace scaleUnit {}'" "No findings"

# What only a compiler can tell, which clang-query finds for the sources and the headers
# that they include.
add_h() { printf '%s\n' "$@" >> include/kit/scale.h; }
add_hpp() { printf '%s\n' "$@" >> include/kit/label.hpp; }
one_letter() { printf "'%s' is a single letter: write what it is [single-letter]" "$1"; }
# A local i that counts nothing, in each place.
halve_c='add_c "/** */" "int halfValue(int value) {" "    int i = value / 2;" \
    "    for (int j = 0; j < i; ++j) {}" "    return i;" "}"'
halve_h='add_h "/** */" "static inline int halfValue(int value) {" "    int i = value / 2;" \
    "    return i;" "}"'
quick "a local i that isn't a counter, in C" findings "$named && $halve_c" \
    "src/scale.c:14: warning: $(one_letter i)" "!'j'" "1 finding."
quick "a local i that isn't a counter, in C++" findings \
    "$named && add_cxx '/** */' 'int halfUnit(int value) {' '    int i = value / 2;' \
        '    for (int k = 0; k < i; ++k) {}' '    return i;' '}'" \
    "src/label.cpp:" "$(one_letter i)" "!'k'" "1 finding."
quick "a counter that is declared before its loop" findings \
    "$named && add_c '/** */' 'int halfValue(int value) {' '    int i;' \
        '    for (i = 0; i < value; ++i) {}' '    return i;' '}'" \
    "$(one_letter i)" "1 finding."
quick "a local i that clang doesn't see" pass \
    "$named && add_c '#ifdef KIT_ELSEWHERE' && $halve_c && add_c '#endif'" "No findings"
quick "a local i in a C header" findings "$named && $halve_h" \
    "include/kit/scale.h:" "$(one_letter i)" "1 finding."
full "a header that several sources include is one finding" findings \
    "$named && $halve_h && printf '%s\n' '#include \"kit/scale.h\"' > src/more.c" \
    "$(one_letter i)" "1 finding."
quick "a local i in a header that nothing includes" pass \
    "$named && mkdir -p include/kit && printf '%s\n' '#pragma once' > include/kit/lone.h &&
        printf '%s\n' 'static inline int halfValue(int value) { int i = value; return i; }' \
            >> include/kit/lone.h" "No findings"
quick "a local i in a header outside the code that is checked" pass \
    "$named && mkdir other && printf '%s\n' '#pragma once' \
        'static inline int halfUnit(int value) { int i = value; return i; }' > other/lone.h &&
        add_c '#include \"../other/lone.h\"'" "No findings"
quick "a local i after a #line that names a file that isn't there" pass \
    "$named && add_c '#line 1 \"kit/none.y\"' '/** */' 'int halfValue(int value) {' \
        '    int i = value / 2;' '    return i;' '}'" "No findings"
# The check of a source runs again when a header of it changes.
edited='run_check() { cmake/check quick --all && '"$halve_h"' && cmake/check quick --all; }'
check "a name again after a header changes" findings "" "$edited && $named" "$(one_letter i)"

quick "the element of a range-for that is named i" findings \
    "$named && add_cxx '/** */' 'void unitValue(const std::string &value) {' \
        '    for (char i : value) { (void)i; }' '}'" \
    "$(one_letter i)" "1 finding."
quick "a single letter for the element of a list in braces" findings \
    "$named && add_cxx '/** */' 'void unitValue() {' '    for (int v : {1, 2}) { (void)v; }' '}'" \
    "$(one_letter v)" "1 finding."
quick "a single letter in a structured binding" findings \
    "$named && add_cxx '#include <utility>' '/** */' 'int unitValue() {' \
        '    auto [k, value] = std::pair{1, 2};' '    return k + value;' '}'" \
    "$(one_letter k)" "1 finding."
quick "an unknown word in a structured binding in a header" findings \
    "$named && add_hpp '#include <utility>' '/** */' 'inline int unitValue() {' \
        '    auto [frob, value] = std::pair{1, 2};' '    return frob + value;' '}'" \
    "include/kit/label.hpp:" "'frob' is not a known word" "1 finding."
quick "a single letter that a lambda captures" findings \
    "$named && add_cxx '/** */' 'int unitValue(int value) {' \
        '    const auto twice = [x = value] { return x; };' '    return twice();' '}'" \
    "$(one_letter x)" "1 finding."
# The standard isn't the compiler's default, so that clang-tidy reads the code too.
modern='replace CMakeLists.txt "CMAKE_CXX_STANDARD 20" "CMAKE_CXX_STANDARD 23"'
quick "an unknown word in a concept" findings \
    "$named && $modern && add_cxx '/** */' 'template <class value_T> concept Frob = true;'" \
    "'frob' in Frob is not a known word" "1 finding."
quick "a single letter for a value parameter of a qualified type" findings \
    "$named && add_cxx '#include <cstddef>' '/** */' 'template <std::size_t M> struct Unit {};'" \
    "'m' in M is a single letter" "1 finding."
quick "a single letter for a template template parameter" findings \
    "$named && add_cxx '/** */' 'template <template <class> class H> struct Unit {};'" \
    "'h' in H is a single letter" "1 finding."
quick "a concept's suffix isn't part of its name" pass \
    "$named 'style_name(CONCEPT CamelCase SUFFIX C)' && $modern &&
        add_cxx '/** */' 'template <class value_T> concept UnitC = true;'" "No findings"
# clang-tidy reads it as an older standard than the compiler's default, which clang-query
# is told of.
quick "a concept in the compiler's standard" findings \
    "$named && add_cxx '/** */' 'template <class value_T> concept Frob = true;'" \
    "'frob' in Frob is not a known word"

# A clang-query that fails, to see when it runs.
printf '#!/bin/sh\nexit 3\n' > "$work/no-query"
chmod +x "$work/no-query"
no_query="-DCLANG_QUERY_EXECUTABLE='$work/no-query'"
check "clang-query isn't run where nothing needs it" pass "$no_query" \
    "$named && run_check() { cmake/check full --all; } &&
        add_c '/** */' 'int halfValue(int value) {' \
            '    for (int unit = 0; unit < value; ++unit) {}' '    return value;' '}' &&
        add_cxx '/** */' 'template <class value_T> value_T halfUnit(value_T value) {' \
            '    return value;' '}'" "No findings"
quick "a clang-query that fails" findings \
    "$named && args=\$args\" $no_query\" && $halve_c" \
    "error: names failed (" "[tool-failed]"

# Comment rules alone need no ctags.
no_ctags=-DCTAGS_EXECUTABLE=/no/ctags
check "names: no ctags" configure "$no_ctags" "true" "need Universal Ctags" "CTAGS_EXECUTABLE"
check "names: another ctags" configure "-DCTAGS_EXECUTABLE=$(type -P true)" "true" \
    "need Universal Ctags"
check "names: no ctags needed without rules for names" pass "$no_ctags" \
    "policies 'style_policy(GLOBAL MISSING_COMMENT WARN)'"
check "names: no clang-query" configure "-DCLANG_QUERY_EXECUTABLE=/no/clang-query" "true" \
    "need clang-query" "CLANG_QUERY_EXECUTABLE"
check "names: no clang-query needed for namespaces" pass \
    "-DCLANG_QUERY_EXECUTABLE=/no/clang-query" \
    "policies 'style_name(NAMESPACE lower_case)' 'style_policy(GLOBAL CASE_STYLE WARN)'"
quick "a checker that fails" findings \
    "policies 'style_name(NAMESPACE lower_case)' 'style_policy(GLOBAL CASE_STYLE WARN)' &&
        checker=-DSTYLE_CHECKER_EXECUTABLE=$(type -P false)" \
    "error: names failed (" "and 1) [tool-failed]"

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

# Neither the project's settings nor those next to a header say how names are written.
own_settings='printf "%s\n" "CheckOptions:" \
        "  readability-identifier-naming.FunctionCase: lower_case" >> conf/clang-tidy &&
    printf "%s\n" "CheckOptions:" "  readability-identifier-naming.FunctionCase: CamelCase" \
        > include/.clang-tidy'
quick "the project's own clang-tidy settings" pass "policies $preset && $own_settings" \
    "No findings"
own_check='printf "%s\n" "Checks: -*,readability-identifier-naming" "CheckOptions:" \
    "  readability-identifier-naming.GlobalVariableCase: lower_case" > conf/clang-tidy'
quick "the project's own check of names, with case styles at OFF" findings \
    "$own_check && $cased 'style_policy(PATHS src/* CASE_STYLE OFF BECAUSE \"p\")' && $bad_value" \
    "$wrong global variable 'Bad_Value' [readability-identifier-naming]" "!case-style" \
    "1 finding."
quick "case styles with behaviour policies" findings \
    "$both && $own_settings && $cased && $bad_value" \
    "$wrong global variable 'Bad_Value' [case-style]" "!'scaleValue'" "1 finding." \
    "A style warning that is right to keep goes in conf/style_accepted.txt"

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
# The finding is at the first file, and stops a commit that stages only the second.
check "a commit: a word that a file that isn't staged has too" findings "" \
    "$named && $committed && unknown_c && unknown_cxx && git add src/label.cpp && $staged_check" \
    "src/scale.c:13: warning: $frob" "(also in src/label.cpp)" "!these only stop the push"

finish
