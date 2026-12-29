#!/usr/bin/env bash
# Copies the behaviour fixture, breaks one thing in each copy, and checks what
# `check quick` and `check full` say about it. The cases about the
# policy language only configure the copy, and check what behaviour.cmake says.
#
# usage: test/test_behaviour.sh [<part of a case's name>]
#
# Runs every case with Ninja and with Makefiles, several at the same time. It needs
# clang-tidy, Cppcheck and Flawfinder.
set -uo pipefail

test_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
suite=behaviour
fixture=$test_dir/fixtures/behaviour
only=${1:-}
. "$test_dir/harness.sh"
# Many cases run at the same time.
export CMAKEITSO_JOBS=2

# Each case ends as the check does: pass without findings, findings with some, and stuck
# if the check couldn't finish.
#
# quick <name> <expected> <change> <patterns...>
quick() { check_with quick "$@"; }
full() { check_with full "$@"; }
check_with() {
    local kind=$1 name=$2 expected=$3
    shift 3
    check "$kind: $name" "$expected" "" "$@"
}
configure() {
    [[ -e cmake ]] || ln -s "${test_dir%/*}" cmake
    know_compilers build/sanitized
    eval "cmake -G '$generator' -S . -B build $args"
}
# Runs the check of this case. A change can use it for an earlier run.
run_check() { cmake/check "$kind" --all; }
# A change can replace it, to look at more than what the check prints.
afterwards() { :; }
run_steps() {
    if ! configure; then
        result=configure
        return
    fi
    checked
}
# Sets result to how the check of this case ends.
checked() {
    run_check
    case $? in
    0) ;;
    1) result=findings ;;
    *) result=stuck ;;
    esac
    afterwards
}
review() { last conf/reviewed.txt "$1"; }

# ---- Without findings --------------------------------------------------------

quick "nothing to report" pass "true" "No findings" "!warning"
full "nothing to report" pass "true" "No findings" "!src/"
quick "the highest metrics" pass \
    'afterwards() { cat build/static-analysis/quick-report.txt; }' \
    "Highest: length 3 (scale), parameters 2 (scale), uses 0 (scale.c)"

# ---- What each tool finds ----------------------------------------------------

quick "formatting in C" findings \
    'replace src/scale.c "int whole = 100" "int  whole = 100"' \
    "src/scale.c:1: not formatted; build the format target to fix it [clang-format]" \
    "1 finding."
quick "formatting in C++" findings \
    'replace src/label.cpp "return std" "return  std"' \
    "src/label.cpp:1: not formatted" "1 finding."
quick "formatting in a header" findings \
    'replace include/kit/label.hpp "int value" "int  value"' \
    "include/kit/label.hpp:1: not formatted" "1 finding."
quick "formatting in a test" findings \
    'replace test/kit_test.cpp "return scales" "return  scales"' \
    "test/kit_test.cpp:1: not formatted" "1 finding."

unused_in_c='last src/scale.c "
int twice(int value);
int twice(int value) {
    int half = value / 2;
    return value * 2;
}"'
quick "the compiler, in C" findings "$unused_in_c" \
    "src/scale.c:10: unused variable 'half' [-Wunused-variable]" \
    "src/scale.c:10: unused variable 'half' [clang-diagnostic-unused-variable]"
quick "the compiler, in C++" findings \
    'replace src/label.cpp "    return" "    const int half = value / 2;
    return"' \
    "src/label.cpp:4: unused variable 'half' [clang-diagnostic-unused-variable]" \
    "![-Wunused-variable]"

use_after_free='last src/scale.c "
int after(void);
int after(void) {
    int *value = calloc(1, sizeof *value);
    if (!value) {
        return 0;
    }
    free(value);
    return *value;
}" && first src/scale.c "#include <stdlib.h>"'
quick "the analyzer of GCC" findings "$use_after_free" \
    "src/scale.c:16: use after 'free' of 'value' [CWE-416] [-Wanalyzer-use-after-free]" \
    "[-Wuse-after-free=]" "[deallocret]" "!clang-analyzer"
full "one defect under five names" findings "$use_after_free" \
    "[-Wanalyzer-use-after-free]" "[-Wuse-after-free=]" "[deallocret]" \
    "src/scale.c:16: Use of memory after it is released [clang-analyzer-unix.Malloc]"

quick "clang-tidy, in C" findings \
    'last src/scale.c "
long long wide(int value);
long long wide(int value) { return value * value; }"' \
    "[bugprone-implicit-widening-of-multiplication-result]"
quick "clang-tidy, in C++" findings \
    'last src/label.cpp "
std::string both(std::string text);
std::string both(std::string text) {
    const std::string moved = std::move(text);
    return moved + text;
}" && replace src/label.cpp "#include \"kit/label.hpp\"" "#include \"kit/label.hpp\"

#include <utility>"' \
    "'text' used after it was moved [bugprone-use-after-move]"
quick "clang-tidy, in a header" findings \
    'replace include/kit/scale.h "#ifdef" "#define DOUBLED(x) x * 2

#ifdef"' \
    "include/kit/scale.h:3: macro replacement list should be enclosed in parentheses [bugprone-macro-parentheses]" \
    "1 finding."

# Only the Clang analyzer follows the value of divisor there.
divides='
int divides(int value);
int divides(int value) {
    int divisor = 1;
    for (int i = 0; i < 1; ++i) {
        divisor -= 1;
    }
    return value / divisor;
}'
for language in "C|src/scale.c" "C++|src/label.cpp"; do
    file=${language#*|}
    quick "not the Clang analyzer, in ${language%|*}" pass \
        "last $file '$divides'" "!clang-analyzer"
    full "the Clang analyzer, in ${language%|*}" findings \
        "last $file '$divides'" "Division by zero [clang-analyzer-core.DivideZero]"
done

quick "Cppcheck, in C" findings \
    'last src/scale.c "
int lost(void);
int lost(void) {
    int value;
    value = 1;
    value = 2;
    return value;
}"' "[redundantAssignment]"
quick "Cppcheck, in C++" findings \
    'last src/label.cpp "
int size(std::string text);
int size(std::string text) { return static_cast<int>(text.size()); }"' \
    "src/label.cpp:8: Function parameter 'text' should be passed by const reference. [passedByValue]"

quick "Flawfinder, in C" findings \
    'last src/scale.c "
void copy(char *to, const char *from);
void copy(char *to, const char *from) { strcpy(to, from); }" &&
     replace src/scale.c "#include \"kit/scale.h\"" "#include \"kit/scale.h\"

#include <string.h>"' \
    "src/scale.c:11: strcpy: Does not check for buffer overflows when copying to destination" \
    "[flawfinder-strcpy]"
quick "Flawfinder, in a file with an unusual name" findings \
    'printf "%s\n" "#include <string.h>" "" "void copy(char *to, const char *from);" \
        "void copy(char *to, const char *from) { strcpy(to, from); }" > src/c++.c' \
    "src/c++.c:4: strcpy: Does not check"
quick "Flawfinder, only in its directories" pass \
    'replace test/kit_test.cpp "int main() {" "int main() {
    // strcpy("' "!flawfinder"

loop_in_c='printf "%s\n" "int one(int value);" "int two(int value);" > src/pair.h &&
    printf "%s\n" "#include \"pair.h\"" "" "int one(int value) { return value > 0 ? two(value - 1) : 0; }" > src/one.c &&
    printf "%s\n" "#include \"pair.h\"" "" "int two(int value) { return value > 0 ? one(value - 1) : 0; }" > src/two.c'
quick "files that form a loop, in C" findings \
    "$loop_in_c"' && afterwards() { cat build/static-analysis/quick-report.txt; }' \
    "src/one.c:1: 2 files depend on each other in a loop: one, two [dependency-loop]" \
    "one uses two" "two uses one"
quick "files that form a loop, in C++" findings \
    'printf "%s\n" "#pragma once" "" "#include \"right.hpp\"" > src/left.hpp &&
     printf "%s\n" "#pragma once" "" "#include \"left.hpp\"" > src/right.hpp &&
     printf "%s\n" "#include \"left.hpp\"" > src/left.cpp &&
     printf "%s\n" "#include \"right.hpp\"" > src/right.cpp' \
    "2 files depend on each other in a loop: left, right [dependency-loop]"

# Architecture policies look for loops and measure the functions themselves.
architecture='replace CMakeLists.txt "include(sanitizers)" "include(sanitizers)
include(architecture)
arch_preset(recommended)"'
show_report='afterwards() { cat build/static-analysis/*-report.txt
    [[ -e build/static-analysis/metrics/src/scale.c.txt || -e build/static-analysis/dependencies.txt ]] ||
        echo "nothing measured"; }'
quick "architecture policies, so no loops or highest metrics" pass \
    "$architecture && $loop_in_c && $show_report" \
    "No findings" "nothing measured" "!dependency-loop" "!Highest:"
full "architecture policies, so no loops or highest metrics" pass \
    "$architecture && $loop_in_c && $show_report" \
    "No findings" "nothing measured" "!dependency-loop" "!Highest:"
quick "architecture policies keep the metrics target" pass \
    "$architecture && $loop_in_c"' && afterwards() { cmake --build build --target metrics; }' \
    "Cognitive complexity, highest first:" "Source files and what they use:" "src/one.c: two"
# Including it alone turns nothing on.
quick "architecture without policies" findings \
    'replace CMakeLists.txt "include(sanitizers)" "include(sanitizers)
include(architecture)" && '"$loop_in_c && $show_report" \
    "[dependency-loop]" "Highest:"
check "quick: architecture policies that aren't enforced" findings "-DARCHITECTURE_ENFORCE=OFF" \
    "kind=quick && $architecture && $loop_in_c && $show_report" "[dependency-loop]" "Highest:"
quick "architecture policies that come too late" findings \
    'last CMakeLists.txt "include(architecture)
arch_preset(recommended)" && '"$loop_in_c && $show_report" \
    "architecture policies come after add_static_analysis()" "[dependency-loop]" "Highest:"

quick "several findings of a kind" findings \
    'for i in 1 2 3; do last src/scale.c "
int odd$i(int value);
int odd$i(int value) {
    int half = value / 2;
    return value * $i;
}"; done && run_check() { cmake/check quick | sed "s/^/| /"; return "${PIPESTATUS[0]}"; }' \
    "Fix findings in the code. If one is wrong, add it to conf/reviewed.txt with the reason:" \
    "<path> | <check> | <the line of code>"

# ---- Which files each check looks at -----------------------------------------

in_a_test='replace test/kit_test.cpp "int main() {" "namespace {
long long wide(int value) { return value * value; }
} // namespace

int main() {" && replace test/kit_test.cpp "scales && labels" "scales && labels && wide(2) == 4"'
quick "not clang-tidy in tests" pass "$in_a_test" "No findings"
full "clang-tidy in tests" findings "$in_a_test" \
    "test/kit_test.cpp:5: performing an implicit widening conversion" \
    "[bugprone-implicit-widening-of-multiplication-result]"
quick "the compiler for a test in C" findings \
    'printf "%s\n" "int half(int value);" "int half(int value) {" "    int unused = value;" \
        "    return value / 2;" "}" > test/half.c' \
    "test/half.c:3: unused variable 'unused' [-Wunused-variable]" "!clang-diagnostic"

parameters='int four(int a, int b, int c, int d);
int four(int a, int b, int c, int d) { return a + b + c + d; }'
quick "a limit for functions" findings "last src/scale.c '
$parameters'" \
    "function 'four' is too large: 4 parameters (threshold 3) [readability-function-size]"
full "no limits for functions in tests" pass \
    "printf '%s\n' '$parameters' > test/four.c && replace conf/clang-tidy '  misc-*,' ''" \
    "No findings"

# A warning in a header of someone else, outside the project.
dependency='mkdir ../vendor &&
    echo "static int vendor_half(int value) { return value / 2; }" > ../vendor/vendor.h &&
    replace CMakeLists.txt "PUBLIC include PRIVATE src" "PUBLIC include PRIVATE src ../vendor" &&
    replace src/scale.c "#include \"kit/scale.h\"" "#include \"kit/scale.h\"

#include \"vendor.h\""'
quick "a warning about a dependency" pass "$dependency" \
    "No findings" "warnings about dependencies' code, listed in" "!vendor_half"
quick "a warning about a dependency, by a longer way" pass \
    "${dependency/src ..\/vendor/src src\/..\/..\/vendor}" "No findings" "!vendor_half"
quick "a dependency's warning in the report" pass \
    "$dependency"' && afterwards() { cat build/static-analysis/quick-report.txt; }' \
    "Left out, as they are about dependencies' code:" \
    "'vendor_half' defined but not used [-Wunused-function]"

edit_header='afterwards() {
        replace include/kit/label.hpp "#include <string>" "#include <string>

#define DOUBLED(x) (x * 2)"
        run_check
        cat build/static-analysis/quick-log.txt
    }'
for directory in "the project" project; do
    # A space in the path would hide that a source is checked again without reason.
    directory=$directory quick "only what an edit affects, in $directory" pass "$edit_header" \
        "[bugprone-macro-parentheses]" "Checking src/label.cpp (tidy-quick)" \
        "!Checking src/scale.c (tidy-quick)" "!Checking src/scale.c (compiler)"
done
unset directory
quick "a broken header, once it is fixed" findings \
    'replace include/kit/scale.h "#pragma once" "#pragma once
#error broken" && afterwards() {
        replace include/kit/scale.h "#pragma once
#error broken" "#pragma once"
        run_check
    }' \
    "#error broken" "No findings"

# ---- What can't be checked ---------------------------------------------------

broken='replace src/scale.c "return value" "return valeu"'
quick "code that doesn't compile" findings "$broken" \
    "src/scale.c:5: error: 'valeu' undeclared" \
    "src/scale.c:5: error: use of undeclared identifier 'valeu'"
quick "code that doesn't compile can't be excused" findings \
    "$broken && review 'src/* | clang-diagnostic-error | *'" \
    "src/scale.c:5: error: use of undeclared identifier 'valeu'"
quick "a tool that fails" findings \
    'echo "Checks: [" > conf/clang-tidy && review "src/* | tool-failed | *"' \
    "src/scale.c:1: error: tidy-quick failed" "[tool-failed]"
check "quick: a tool that is missing" stuck "-DCPPCHECK_EXECUTABLE=" "kind=quick" \
    "Static analysis needs these tools: cppcheck. Install them and reconfigure."
quick "without compile commands" configure \
    'replace CMakeLists.txt "COMPILE_COMMANDS ON" "COMPILE_COMMANDS OFF"' \
    "add_static_analysis() needs CMAKE_EXPORT_COMPILE_COMMANDS to be ON"

# ---- Reviewed findings -------------------------------------------------------

# Only clang-tidy reports it.
macro='last src/scale.c "
#define DOUBLED(x) x * 2"'
entry='src/scale.c | bugprone-macro-parentheses | #define DOUBLED(x) x * 2'
quick "a reviewed finding" pass "$macro && review '# It is small.
$entry'" "No findings"
quick "a reviewed finding in the report" pass "$macro && review '$entry'"' &&
     afterwards() { cat build/static-analysis/quick-report.txt; }' \
    "Reviewed, as conf/reviewed.txt says:" \
    "[bugprone-macro-parentheses]"
quick "a reviewed finding whose line has changed" findings \
    "$macro && review '$entry' && replace src/scale.c 'x * 2' 'x * 3'" \
    "[bugprone-macro-parentheses]"
quick "one entry is for one line" findings \
    "$macro && review '$entry' && last src/scale.c '
#undef DOUBLED
#define DOUBLED(x) x * 2'" \
    "src/scale.c:11: macro replacement list should be enclosed" "1 finding."
quick "a review for all files and lines" pass \
    "$macro && review 'src/* | bugprone-macro-parentheses | *'" \
    "No findings"
quick "a review of another check" findings \
    "$macro && review 'src/* | bugprone-use-after-move | *'" \
    "[bugprone-macro-parentheses]"
quick "a review without a finding" pass "review '$entry'" "No findings"
full "a review without a finding" findings "review '# Old.
$entry'" \
    "conf/reviewed.txt:2: this entry no longer matches anything; remove or update it [reviewed]" \
    "1 finding."
quick "a review with a part missing" findings \
    'review "src/scale.c | bugprone-macro-parentheses"' \
    "conf/reviewed.txt:1: error: expected <path> | <check> | <the line of code> [reviewed]"

# ---- The sanitized build -----------------------------------------------------

full "a test that fails" stuck \
    'replace test/kit_test.cpp "== 150" "== 151"' \
    "check-full could not finish:" "kit_test (Failed)"
# Nothing else notices this one, as the index comes from the test.
outside='printf "%s\n" "int pick(int at);" "int pick(int at) {" "    const int all[2] = {1, 2};" \
        "    return all[at];" "}" > src/pick.c &&
    replace test/kit_test.cpp "int main() {" "extern \"C\" int pick(int at);

int main() {" && replace test/kit_test.cpp "scales && labels" "scales && labels && pick(2) != 7"'
quick "not what only a sanitizer sees" pass "$outside" "No findings"
full "what only a sanitizer sees" stuck "$outside" \
    "check-full could not finish:" "src/pick.c:4:15: runtime error: index 2 out of bounds"
full "findings and a test that fails" stuck \
    "$macro"' && replace test/kit_test.cpp "== 150" "== 151"' \
    "[bugprone-macro-parentheses]" "kit_test (Failed)" "1 finding."
full "a project without tests" pass \
    'replace CMakeLists.txt "add_test(NAME kit_test COMMAND kit_test)" ""' "No findings"

# ---- The policy language -----------------------------------------------------

add_policies() {
    replace CMakeLists.txt "add_static_analysis(" "include(behaviour)
include(behaviour_policies.cmake)
add_static_analysis("
}
# With policies, conf/clang-tidy only has options.
include_policies() {
    add_policies && printf '%s\n' "HeaderFilterRegex: '/(include|src|test)/'" "" "CheckOptions:" \
        "  readability-function-size.ParameterThreshold: 3" > conf/clang-tidy
}
# Declares behaviour policies in the project, without running any check.
with_policies='include_policies && run_check() { :; }'
policies() { printf '%s\n' "$@" > behaviour_policies.cmake; }
# policy <name> <expected> <policies> <patterns...>
policy() {
    local name=$1 expected=$2 text=$3
    shift 3
    check "policy: $name" "$expected" "" "$with_policies && policies $text" "$@"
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

accepted "everything there is" \
    "'behaviour_preset(recommended)' \
     'behaviour_policy(GLOBAL MAX_STACK_BYTES 512 WARN 1024 FAIL)' \
     'behaviour_policy(GLOBAL MIN_COVERAGE 80 WARN 60 FAIL)' \
     'behaviour_policy(GLOBAL LEAK WARN AT PUSH BECAUSE \"slow\")' \
     'behaviour_policy(GLOBAL RECURSION FAIL AT COMMIT BECAUSE \"r\" INSTEAD \"l\" FINAL)' \
     'behaviour_policy(PATHS test/* LOSSY_CONVERSION OFF BECAUSE \"small\")' \
     'behaviour_policy(GLOBAL CHECK bugprone-signed-bitwise OFF BECAUSE \"c\")'"
rejected "an unknown rule" "'behaviour_policy(GLOBAL NO_BUGS FAIL)'" \
    "behaviour_policy(GLOBAL NO_BUGS): there is no such rule. There are: MEMORY_ERROR"
rejected "no rule" "'behaviour_policy(GLOBAL)'" "behaviour_policy(GLOBAL) needs a rule and a level"
rejected "an unknown scope" "'behaviour_policy(FILE a.c LEAK FAIL)'" \
    "behaviour_policy(FILE): the scope has to be GLOBAL, or GROUP, SUBSYSTEM or PATHS with a name"
rejected "no level" "'behaviour_policy(GLOBAL LEAK)'" \
    "behaviour_policy(GLOBAL LEAK) has to end in FAIL, WARN, INFO or OFF"
rejected "an unknown level" "'behaviour_policy(GLOBAL LEAK ERROR)'" \
    "behaviour_policy(GLOBAL LEAK) has to end in FAIL, WARN, INFO or OFF"
rejected "an unknown step" "'behaviour_policy(GLOBAL LEAK WARN AT LUNCH)'" \
    "behaviour_policy(GLOBAL LEAK): there is no step LUNCH. There are: BUILD, COMMIT and PUSH"
rejected "no step" "'behaviour_policy(GLOBAL LEAK WARN AT)'" \
    "behaviour_policy(GLOBAL LEAK): AT needs a value"
rejected "no reason" "'behaviour_policy(GLOBAL LEAK OFF BECAUSE)'" \
    "behaviour_policy(GLOBAL LEAK): BECAUSE needs a value"
rejected "a missing number" "'behaviour_policy(GLOBAL MAX_STACK_BYTES FAIL)'" \
    "behaviour_policy(GLOBAL MAX_STACK_BYTES) needs a number before FAIL"
rejected "a number for a rule without one" "'behaviour_policy(GLOBAL LEAK 5 FAIL)'" \
    "behaviour_policy(GLOBAL LEAK): unknown arguments: 5"
rejected "a number with OFF" "'behaviour_policy(GLOBAL MAX_STACK_BYTES 512 OFF)'" \
    "behaviour_policy(GLOBAL MAX_STACK_BYTES): OFF takes no number"
rejected "a number for a check" "'behaviour_policy(GLOBAL CHECK some-check 5 WARN)'" \
    "behaviour_policy(GLOBAL CHECK some-check): unknown arguments: 5"
rejected "a check without a name" "'behaviour_policy(GLOBAL CHECK WARN)'" \
    "behaviour_policy(GLOBAL CHECK): CHECK needs the name of a check and a level"
rejected "a number too many" "'behaviour_policy(GLOBAL MAX_STACK_BYTES 1 2 3 FAIL)'" \
    "needs one number, or two with a level each"
rejected "a number that isn't one" "'behaviour_policy(GLOBAL MAX_STACK_BYTES 1k FAIL)'" \
    "needs one number, or two with a level each"
rejected "stack limits the wrong way round" \
    "'behaviour_policy(GLOBAL MAX_STACK_BYTES 1024 WARN 512 FAIL)'" \
    "behaviour_policy(GLOBAL MAX_STACK_BYTES): the number for FAIL has to be higher than the one for WARN"
rejected "coverage limits the wrong way round" \
    "'behaviour_policy(GLOBAL MIN_COVERAGE 60 WARN 80 FAIL)'" \
    "behaviour_policy(GLOBAL MIN_COVERAGE): the number for FAIL has to be lower than the one for WARN"
rejected "levels the wrong way round" \
    "'behaviour_policy(GLOBAL MAX_STACK_BYTES 512 FAIL 1024 WARN)'" \
    "needs one number, or two with a level each"
rejected "more than all of the code covered" "'behaviour_policy(GLOBAL MIN_COVERAGE 101 FAIL)'" \
    "behaviour_policy(GLOBAL MIN_COVERAGE): 101 isn't from 1 to 100"
rejected "the same policy twice" \
    "'behaviour_policy(GLOBAL LEAK WARN)' 'behaviour_policy(GLOBAL LEAK FAIL)'" \
    "behaviour_policy(GLOBAL LEAK) has already been set"
rejected "the same check twice" \
    "'behaviour_policy(PATHS src/* CHECK some-check WARN)' \
     'behaviour_policy(PATHS ./src/* CHECK some-check FAIL)'" \
    "behaviour_policy(PATHS src/* CHECK some-check) has already been set"
rejected "sanitized tests for a part" "'behaviour_policy(PATHS src/* SANITIZED_TESTS WARN)'" \
    "SANITIZED_TESTS can only be GLOBAL"
rejected "two patterns" "'behaviour_policy(PATHS src/* test/* LEAK FAIL)'" \
    "PATHS takes one pattern"
rejected "a star in the middle of a pattern" "'behaviour_policy(PATHS src/*.c LEAK FAIL)'" \
    "a pattern can only have * at its end"
rejected "a pattern outside the project" "'behaviour_policy(PATHS /usr/* LEAK FAIL)'" \
    "a pattern is relative to the project"
rejected "a directory as a pattern" "'behaviour_policy(PATHS src/ LEAK FAIL)'" \
    "write src/* for what is in it"
rejected "an unknown preset" "'behaviour_preset(strict)'" \
    "behaviour_preset(strict): there is no such preset. There are: embedded recommended"
rejected "a line of a preset" "'behaviour_preset_rule(LEAK WARN)'" \
    "behaviour_preset_rule(LEAK): this is only for preset files. Use behaviour_policy()"
rejected "two presets" "'behaviour_preset(recommended)' 'behaviour_preset(recommended)'" \
    "there already is behaviour_preset(recommended)"
rejected "a preset with more" "'behaviour_preset(recommended WARN)'" \
    "behaviour_preset(recommended): unknown arguments: WARN"

rejected "looser than the preset" \
    "'behaviour_preset(recommended)' 'behaviour_policy(GLOBAL LEAK INFO)'" \
    "behaviour_policy(GLOBAL LEAK) is looser than behaviour_preset(recommended), so it needs BECAUSE"
rejected "looser for some files" \
    "'behaviour_policy(GLOBAL LEAK FAIL)' 'behaviour_policy(PATHS test/* LEAK WARN)'" \
    "behaviour_policy(PATHS test/* LEAK) is looser than behaviour_policy(GLOBAL LEAK), so it needs BECAUSE"
rejected "looser than a wider pattern" \
    "'behaviour_policy(PATHS src/* LEAK FAIL)' 'behaviour_policy(PATHS src/s* LEAK WARN)'" \
    "behaviour_policy(PATHS src/s* LEAK) is looser than behaviour_policy(PATHS src/* LEAK)"
rejected "a larger stack" \
    "'behaviour_policy(GLOBAL MAX_STACK_BYTES 512 FAIL)' \
     'behaviour_policy(PATHS test/* MAX_STACK_BYTES 1024 FAIL)'" \
    "is looser than behaviour_policy(GLOBAL MAX_STACK_BYTES), so it needs BECAUSE"
rejected "less coverage" \
    "'behaviour_policy(GLOBAL MIN_COVERAGE 80 FAIL)' \
     'behaviour_policy(PATHS src/* MIN_COVERAGE 60 FAIL)'" \
    "is looser than behaviour_policy(GLOBAL MIN_COVERAGE), so it needs BECAUSE"
rejected "a check that is looser than a wider one" \
    "'behaviour_policy(GLOBAL CHECK some-check FAIL)' \
     'behaviour_policy(PATHS test/* CHECK some-check OFF)'" \
    "behaviour_policy(PATHS test/* CHECK some-check) is looser than behaviour_policy(GLOBAL CHECK some-check)"
rejected "looser than what is final" \
    "'behaviour_policy(GLOBAL LEAK FAIL FINAL)' \
     'behaviour_policy(PATHS test/* LEAK WARN BECAUSE \"t\")'" \
    "behaviour_policy(PATHS test/* LEAK) is looser than what applies there, which is FINAL with behaviour_policy(GLOBAL LEAK)"
rejected "looser than what a FINAL pattern was tightened to" \
    "'behaviour_policy(PATHS s* MAX_STACK_BYTES 1024 FAIL FINAL)' \
     'behaviour_policy(PATHS src/* MAX_STACK_BYTES 256 FAIL)' \
     'behaviour_policy(PATHS src/s* MAX_STACK_BYTES 512 FAIL BECAUSE \"b\")'" \
    "behaviour_policy(PATHS src/s* MAX_STACK_BYTES) is looser than what applies there, which is FINAL with behaviour_policy(PATHS s* MAX_STACK_BYTES)"
accepted "stricter needs no reason" \
    "'behaviour_preset(recommended)' \
     'behaviour_policy(GLOBAL LEAK FAIL)' \
     'behaviour_policy(GLOBAL UNSAFE_CALL WARN)' \
     'behaviour_policy(PATHS src/* MIN_COVERAGE 80 FAIL)' \
     'behaviour_policy(PATHS src/s* MIN_COVERAGE 90 WARN 80 FAIL)' \
     'behaviour_policy(GLOBAL MAX_STACK_BYTES 1024 FAIL)' \
     'behaviour_policy(PATHS src/* MAX_STACK_BYTES 512 WARN 1024 FAIL)'"

# Two subsystems, of which wire is in two groups.
subsystems='mkdir -p wire/src wire/include audio/src &&
    echo "int wire_id(void);" > wire/include/wire.h &&
    printf "%s\n" "#include \"wire.h\"" "int wire_id(void) { return 1; }" > wire/src/wire.c &&
    printf "%s\n" "int audio_id(void);" "int audio_id(void) { return 2; }" > audio/src/audio.c &&
    replace CMakeLists.txt "include(sanitizers)" "include(sanitizers)
include(architecture)
add_subsystem(wire PURPOSE \"w\" SOURCES wire/src/wire.c PUBLIC_HEADERS wire/include/wire.h)
add_subsystem(audio PURPOSE \"a\" SOURCES audio/src/audio.c)
arch_group(portable SUBSYSTEMS wire)
arch_group(sound SUBSYSTEMS wire audio)
arch_group(vendor HEADERS stm32*.h)"'
# with_subsystems <name> <expected> <policies> <patterns...>
with_subsystems() {
    local name=$1 expected=$2 text=$3
    shift 3
    check "policy: $name" "$expected" "" "$subsystems && $with_policies && policies $text" "$@"
}
quick "subsystems, so no loops or highest metrics" pass \
    "$subsystems && $loop_in_c && $show_report" \
    "nothing measured" "!dependency-loop" "!Highest:"
with_subsystems "an unknown group" configure "'behaviour_policy(GROUP silent LEAK FAIL)'" \
    "behaviour_policy(GROUP silent LEAK): there is no group called silent"
with_subsystems "a group without subsystems" configure "'behaviour_policy(GROUP vendor LEAK FAIL)'" \
    "behaviour_policy(GROUP vendor LEAK): arch_group(vendor) has no subsystems"
with_subsystems "an unknown subsystem" configure "'behaviour_policy(SUBSYSTEM video LEAK FAIL)'" \
    "behaviour_policy(SUBSYSTEM video LEAK): there is no subsystem called video"
with_subsystems "looser than a group" configure \
    "'behaviour_policy(GROUP sound LEAK FAIL)' 'behaviour_policy(SUBSYSTEM audio LEAK WARN)'" \
    "behaviour_policy(SUBSYSTEM audio LEAK) is looser than behaviour_policy(GROUP sound LEAK), so it needs BECAUSE"
with_subsystems "a pattern that is looser in a subsystem" configure \
    "'behaviour_policy(SUBSYSTEM wire LEAK FAIL)' 'behaviour_policy(PATHS w* LEAK WARN)'" \
    "behaviour_policy(PATHS w* LEAK) is looser than behaviour_policy(SUBSYSTEM wire LEAK), so it needs BECAUSE"
with_subsystems "final in one of two groups that agree" configure \
    "'behaviour_policy(GROUP portable LEAK FAIL FINAL)' 'behaviour_policy(GROUP sound LEAK FAIL)' \
     'behaviour_policy(SUBSYSTEM wire LEAK WARN BECAUSE \"w\")'" \
    "behaviour_policy(SUBSYSTEM wire LEAK) is looser than what applies to wire, which is FINAL with behaviour_policy(GROUP portable LEAK)"
with_subsystems "a pattern that is stricter than its subsystem" pass \
    "'behaviour_preset(recommended)' \
     'behaviour_policy(SUBSYSTEM wire LEAK OFF BECAUSE \"pools\")' \
     'behaviour_policy(PATHS wire/src/* LEAK INFO)'"

with_subsystems "looser than what a FINAL policy was tightened to" configure \
    "'behaviour_policy(GLOBAL LEAK WARN FINAL)' 'behaviour_policy(GROUP portable LEAK FAIL)' \
     'behaviour_policy(SUBSYSTEM wire LEAK WARN BECAUSE \"w\")'" \
    "behaviour_policy(SUBSYSTEM wire LEAK) is looser than what applies to wire, which is FINAL with behaviour_policy(GLOBAL LEAK)"
with_subsystems "a looser group beside a FINAL one" pass \
    "'behaviour_policy(GROUP portable LEAK FAIL FINAL)' \
     'behaviour_policy(GROUP sound LEAK WARN BECAUSE \"the other one holds\")'"

# Defines print_levels(), which prints the level of each rule, check and path after it.
define_print_levels() {
    cat >> CMakeLists.txt <<'EOF'
function(print_levels)
    foreach(QUERY IN LISTS ARGN)
        string(REGEX MATCH "^([^ ]+) ([^ ]+) (.+)$" IGNORED "${QUERY}")
        set(RULE "${CMAKE_MATCH_1}")
        set(CHECK "${CMAKE_MATCH_2}")
        set(PATH "${CMAKE_MATCH_3}")
        string(REPLACE "-none-" "" RULE "${RULE}")
        string(REGEX REPLACE "^-$" "" CHECK "${CHECK}")
        _behaviour_find_level(IS "${RULE}" "${CHECK}" "${PATH}")
        message(STATUS "${QUERY} is ${IS_LEVEL} ${IS_LIMIT} ${IS_HARD_LEVEL} ${IS_HARD_LIMIT} <${IS_WHY}> <${IS_INSTEAD}> ${IS_AT}.")
    endforeach()
endfunction()
EOF
}
print_levels() {
    define_print_levels && cat >> CMakeLists.txt <<'EOF'
print_levels(
    "LEAK - src/scale.c"
    "LEAK - wire/src/wire.c"
    "LEAK - wire/src/unlisted.h"
    "LEAK - ${CMAKE_SOURCE_DIR}/wire/include/wire.h"
    "MAX_STACK_BYTES - wire/src/wire.c"
    "MAX_STACK_BYTES - audio/src/audio.c"
    "MAX_STACK_BYTES - src/scale.c"
    "UNSAFE_CALL - wire/src/wire.c"
    "UNSAFE_CALL - audio/src/audio.c"
    "LOSSY_CONVERSION - test/kit_test.cpp"
    "LOSSY_CONVERSION - test/slow_test.cpp"
    "LOSSY_CONVERSION - src/scale.c"
    "SUSPICIOUS_CODE some-check src/scale.c"
    "SUSPICIOUS_CODE some-check wire/src/wire.c"
    "SUSPICIOUS_CODE some-check audio/src/audio.c"
    "SUSPICIOUS_CODE other-check audio/src/audio.c"
    "-none- readability-magic-numbers src/scale.c"
    "-none- readability-magic-numbers wire/src/wire.c"
    "SANITIZED_TESTS - src/scale.c")
EOF
}
levels="'behaviour_preset(recommended)' \
    'behaviour_policy(GLOBAL LEAK FAIL)' \
    'behaviour_policy(SUBSYSTEM wire LEAK WARN BECAUSE \"pools\")' \
    'behaviour_policy(GROUP sound MAX_STACK_BYTES 4096 FAIL)' \
    'behaviour_policy(GROUP portable MAX_STACK_BYTES 512 WARN 1024 FAIL BECAUSE \"small\" INSTEAD \"pass it in\")' \
    'behaviour_policy(SUBSYSTEM wire UNSAFE_CALL WARN AT PUSH)' \
    'behaviour_policy(PATHS test/* LOSSY_CONVERSION OFF BECAUSE \"tiny\")' \
    'behaviour_policy(PATHS test/slow* LOSSY_CONVERSION INFO BECAUSE \"long\")' \
    'behaviour_policy(GLOBAL CHECK some-check OFF BECAUSE \"noise\")' \
    'behaviour_policy(SUBSYSTEM wire SUSPICIOUS_CODE FAIL)' \
    'behaviour_policy(SUBSYSTEM audio SUSPICIOUS_CODE FAIL)' \
    'behaviour_policy(SUBSYSTEM audio CHECK some-check INFO BECAUSE \"known\")' \
    'behaviour_policy(SUBSYSTEM wire CHECK readability-magic-numbers WARN)'"
check "policy: the levels at paths" pass "" "$subsystems && $with_policies && print_levels && policies $levels" \
    "LEAK - src/scale.c is FAIL <> <> ." \
    "LEAK - wire/src/wire.c is WARN <pools> <> ." \
    "LEAK - wire/src/unlisted.h is WARN <pools>" \
    "wire/include/wire.h is WARN <pools>" \
    "MAX_STACK_BYTES - wire/src/wire.c is WARN 512 FAIL 1024 <small> <pass it in> ." \
    "MAX_STACK_BYTES - audio/src/audio.c is FAIL 4096 <> <> ." \
    "MAX_STACK_BYTES - src/scale.c is OFF <> <> ." \
    "UNSAFE_CALL - wire/src/wire.c is WARN <> <> PUSH." \
    "UNSAFE_CALL - audio/src/audio.c is OFF <> <> ." \
    "LOSSY_CONVERSION - test/kit_test.cpp is OFF <tiny>" \
    "LOSSY_CONVERSION - test/slow_test.cpp is INFO <long>" \
    "LOSSY_CONVERSION - src/scale.c is WARN <> <> ." \
    "SUSPICIOUS_CODE some-check src/scale.c is OFF <noise>" \
    "SUSPICIOUS_CODE some-check wire/src/wire.c is FAIL <> <> ." \
    "SUSPICIOUS_CODE some-check audio/src/audio.c is INFO <known>" \
    "SUSPICIOUS_CODE other-check audio/src/audio.c is FAIL" \
    "-none- readability-magic-numbers src/scale.c is OFF <> <> ." \
    "-none- readability-magic-numbers wire/src/wire.c is WARN <> <> ." \
    "SANITIZED_TESTS - src/scale.c is FAIL <> <> ."

embedded="'behaviour_preset(embedded)'"
print_embedded() {
    define_print_levels && printf 'print_levels(%s)\n' '"LEAK - src/scale.c"
        "RECURSION - src/scale.c" "VARIABLE_ARRAY - src/scale.c" "FLOAT_EQUALITY - src/scale.c"
        "MAX_STACK_BYTES - src/scale.c" "UNSAFE_CALL - src/scale.c"
        "SANITIZED_TESTS - src/scale.c" "MIN_COVERAGE - src/scale.c"' >> CMakeLists.txt
}
check "policy: the embedded preset" pass "" "$with_policies && print_embedded && policies $embedded" \
    "LEAK - src/scale.c is WARN <> <> ." \
    "RECURSION - src/scale.c is FAIL <> <> ." \
    "VARIABLE_ARRAY - src/scale.c is FAIL <> <> ." \
    "FLOAT_EQUALITY - src/scale.c is WARN <> <> ." \
    "MAX_STACK_BYTES - src/scale.c is WARN 1024 <> <> ." \
    "UNSAFE_CALL - src/scale.c is OFF <> <> ." \
    "SANITIZED_TESTS - src/scale.c is FAIL <> <> ." \
    "MIN_COVERAGE - src/scale.c is OFF <> <> ."
rejected "looser than the embedded preset" \
    "$embedded 'behaviour_policy(GLOBAL RECURSION WARN)'" \
    "behaviour_policy(GLOBAL RECURSION) is looser than behaviour_preset(embedded), so it needs BECAUSE"
rejected "a larger stack than the embedded preset's" \
    "$embedded 'behaviour_policy(GLOBAL MAX_STACK_BYTES 2048 WARN)'" \
    "behaviour_policy(GLOBAL MAX_STACK_BYTES) is looser than behaviour_preset(embedded), so it needs BECAUSE"
accepted "stricter than the embedded preset" \
    "$embedded 'behaviour_policy(GLOBAL MAX_STACK_BYTES 512 WARN 1024 FAIL)' \
     'behaviour_policy(GLOBAL FLOAT_EQUALITY FAIL)'"

# A project that is part of another one has no say there.
part='mkdir part && printf "%s\n" "project(part LANGUAGES C)" "include(behaviour)" \
    "behaviour_preset(none)" "behaviour_policy(GLOBAL NO_BUGS FAIL)" > part/CMakeLists.txt &&
    echo "add_subdirectory(part)" >> CMakeLists.txt && run_check() { :; }'
check "policy: a project inside another one" pass "" "$part"
check "policy: turned off" pass "-DBEHAVIOUR_ENFORCE=OFF" \
    "$with_policies && policies 'behaviour_preset(recommended)' 'behaviour_policy(GLOBAL LEAK OFF)'"

# A CHECK is also compared with the rule that the check belongs to.
rejected "a check that is looser than the preset" \
    "'behaviour_preset(recommended)' 'behaviour_policy(GLOBAL CHECK bugprone-use-after-move OFF)'" \
    "behaviour_policy(GLOBAL CHECK bugprone-use-after-move) is looser than behaviour_preset(recommended), so it needs BECAUSE"
rejected "a check that is looser than its rule" \
    "'behaviour_policy(GLOBAL LEAK FAIL)' 'behaviour_policy(GLOBAL CHECK cppcheck-memleak WARN)'" \
    "behaviour_policy(GLOBAL CHECK cppcheck-memleak) is looser than behaviour_policy(GLOBAL LEAK), so it needs BECAUSE"
rejected "a check that is looser than a final rule" \
    "'behaviour_policy(GLOBAL LEAK FAIL FINAL)' \
     'behaviour_policy(PATHS test/* CHECK cppcheck-memleak OFF BECAUSE \"t\")'" \
    "behaviour_policy(PATHS test/* CHECK cppcheck-memleak) is looser than what applies there, which is FINAL with behaviour_policy(GLOBAL LEAK)"
rejected "a check of two rules that is looser than one" \
    "'behaviour_policy(GLOBAL LEAK FAIL)' 'behaviour_policy(GLOBAL CHECK clang-analyzer-unix.Malloc WARN)'" \
    "behaviour_policy(GLOBAL CHECK clang-analyzer-unix.Malloc) is looser than behaviour_policy(GLOBAL LEAK), so it needs BECAUSE"
rejected "a rule that is looser than a wider check" \
    "'behaviour_policy(GLOBAL CHECK cppcheck-memleak FAIL)' 'behaviour_policy(PATHS test/* LEAK WARN)'" \
    "behaviour_policy(PATHS test/* LEAK) is looser than behaviour_policy(GLOBAL CHECK cppcheck-memleak), so it needs BECAUSE"
accepted "a check that is stricter than its rule" \
    "'behaviour_preset(recommended)' 'behaviour_policy(GLOBAL CHECK cppcheck-memleak FAIL)' \
     'behaviour_policy(PATHS test/* LEAK WARN)' 'behaviour_policy(PATHS test/* CHECK cppcheck-memleak FAIL)'"
rejected "the same check under two names" \
    "'behaviour_policy(GLOBAL CHECK -Wfloat-equal WARN)' \
     'behaviour_policy(GLOBAL CHECK clang-diagnostic-float-equal FAIL)'" \
    "behaviour_policy(GLOBAL CHECK clang-diagnostic-float-equal) has already been set"

# What belongs to architecture is refused, with and without subsystems.
rejected "a check of the size of functions" \
    "'behaviour_policy(GLOBAL CHECK readability-function-size OFF BECAUSE \"r\")'" \
    "behaviour_policy(GLOBAL CHECK readability-function-size): that is about how the code is organised. Use MAX_FUNCTION_LINES in arch_policy()"
rejected "a check of loops of files" "'behaviour_policy(PATHS src/* CHECK dependency-loop WARN)'" \
    "behaviour_policy(PATHS src/* CHECK dependency-loop): that is about how the code is organised. Use NO_FILE_LOOPS in arch_policy()"
with_subsystems "a check of parameters in a subsystem" configure \
    "'behaviour_policy(SUBSYSTEM wire CHECK bugprone-easily-swappable-parameters WARN)'" \
    "that is about how the code is organised. Use SWAPPABLE_PARAMETERS in arch_policy()"

# The order of the calls.
rejected_after() {
    check "policy: $1" configure "" "include_policies && policies 'behaviour_preset(recommended)' &&
        last CMakeLists.txt '$2' && run_check() { :; }" "$3"
}
rejected_after "a policy after the analysis" "behaviour_policy(GLOBAL UNSAFE_CALL WARN)" \
    "behaviour_policy(GLOBAL UNSAFE_CALL) has to come before add_static_analysis()"
check "policy: a preset after the analysis" configure "" \
    'last CMakeLists.txt "include(behaviour)
behaviour_preset(recommended)" && run_check() { :; }' \
    "behaviour_preset(recommended) has to come before add_static_analysis()"
# Takes the call of add_static_analysis(), which ends the file, out.
without_analysis='sed "/^add_static_analysis(/,\$d" CMakeLists.txt > rest && mv rest CMakeLists.txt &&
    last CMakeLists.txt "include(behaviour)
behaviour_preset(recommended)" && run_check() { :; }'
check "policy: without the analysis" configure "" "$without_analysis" \
    "There are behaviour policies, but add_static_analysis() is never called"
check "policy: without the analysis, turned off" pass "-DBEHAVIOUR_ENFORCE=OFF" "$without_analysis"

# ---- Which checks the policies run -------------------------------------------

# chosen <name> <expected> <policies> <change> <patterns...>
chosen() {
    local kind=quick name=$1 expected=$2 text=$3 change=$4
    shift 4
    check "checks: $name" "$expected" "" "include_policies && policies $text && $change" "$@"
}
preset="'behaviour_preset(recommended)'"
# The commands that the checks run.
show_commands='afterwards() { cat build/build.ninja build/CMakeFiles/check-*.dir/build.make 2>/dev/null; }'

# One defect for each rule that the preset has on.
add_defects() {
    replace src/scale.c "#include \"kit/scale.h\"" "#include \"kit/scale.h\"

#include <stdlib.h>" && cat >> src/scale.c <<'EOF' &&

int after_free(void);
int after_free(void) {
    int *value = calloc(1, sizeof *value);
    if (!value) {
        return 0;
    }
    free(value);
    return *value;
}

int unset(void);
int unset(void) {
    int value;
    return value;
}

int kept(void);
int kept(void) {
    const int *value = calloc(1, sizeof *value);
    return value ? *value : 0;
}

int by_zero(int value);
int by_zero(int value) { return value / 0; }

int __reserved(void);
EOF
    cat >> src/label.cpp <<'EOF'

int narrow(double value);
int narrow(double value) { return value; }

int pick(int value);
int pick(int value) {
    switch (value) {
    case 1:
        return 2;
    case 2:
        return 3;
    }
    return 0;
}

void swallow(const std::string &text);
void swallow(const std::string &text) {
    try {
        static_cast<void>(std::stoi(text));
    } catch (...) {
    }
}

int doubled(int value);
int doubled(int value) {
    int twice = value * 2;
    return twice;
}

std::size_t length(std::string text);
std::size_t length(std::string text) { return text.size(); }

#define DOUBLED(x) x * 2
EOF
}

# The names that a finding is seen by are on one line, so each is printed on its own.
print_seen='print_seen() {
    sed -n "s/^    Seen by: //p" build/static-analysis/quick-summary.txt |
        tr "," "\n" | sed "s/^ */seen by </; s/\$/>/"
}'
seen="$print_seen"' && afterwards() { print_seen; }'

# The rules of the preset, each with the checks that report its defect.
defect_checks=(
    "MEMORY_ERROR|-Wanalyzer-use-after-free -Wuse-after-free cppcheck-deallocret"
    "UNINITIALISED|-Wuninitialized -Wanalyzer-use-of-uninitialized-value cppcheck-uninitvar"
    "LEAK|-Wanalyzer-malloc-leak cppcheck-memleak"
    "BAD_ARITHMETIC|-Wdiv-by-zero -Wdivision-by-zero cppcheck-zerodiv"
    "LOSSY_CONVERSION|cppcoreguidelines-narrowing-conversions"
    "MISSED_CASE|bugprone-switch-missing-default-case"
    "IGNORED_FAILURE|bugprone-empty-catch"
    "SUSPICIOUS_CODE|bugprone-macro-parentheses"
    "MISSING_CONST|misc-const-correctness"
    "WASTED_WORK|performance-unnecessary-value-param cppcheck-passedByValue"
    "NOT_PORTABLE|cert-dcl51-cpp"
)
# label <rule> -- how a finding names it
label() {
    local text=${1,,}
    echo "[${text//_/-}]"
}
all_found=()
for entry in "${defect_checks[@]}"; do
    for name in ${entry#*|}; do all_found+=("seen by <$name>"); done
    all_found+=("$(label "${entry%%|*}")")
done
chosen "a defect of each rule" findings "$preset" "add_defects && $seen" "${all_found[@]}" \
    "![clang-format]"
for entry in "${defect_checks[@]}"; do
    rule=${entry%%|*}
    gone=("!$(label "$rule")")
    for name in ${entry#*|}; do gone+=("!seen by <$name>"); done
    other=$(label LOSSY_CONVERSION)
    [[ $rule != LOSSY_CONVERSION ]] || other=$(label SUSPICIOUS_CODE)
    chosen "$rule off" findings \
        "$preset 'behaviour_policy(GLOBAL $rule OFF BECAUSE \"t\")'" "add_defects && $seen" \
        "$other" "${gone[@]}"
done

chosen "what is on is run" pass "$preset" "$show_commands" \
    "bugprone-use-after-move" "ANALYZER=ON" "!readability-function" \
    "--suppress=variableScope" "--suppress=staticFunction" "!--suppress=memleak" \
    "!--suppress=syntaxError" "!CHECK=flawfinder" "!CHECK=tidy-unlimited"
chosen "what is off isn't run" pass \
    "$preset 'behaviour_policy(GLOBAL MEMORY_ERROR OFF BECAUSE \"t\")' \
     'behaviour_policy(GLOBAL LEAK OFF BECAUSE \"t\")'" "$show_commands" \
    "!bugprone-use-after-move" "bugprone-macro-parentheses" "-Wno-analyzer-use-after-free" \
    "-Wno-analyzer-malloc-leak" "--suppress=memleak" "--suppress=deallocret"
chosen "nothing on" pass "'behaviour_policy(GLOBAL SANITIZED_TESTS FAIL)'" "add_defects && $show_commands" \
    "No findings" "ANALYZER=OFF" "!CHECK=tidy-quick" "!CHECK=tidy-full"
chosen "nothing on, and code that doesn't compile" findings \
    "'behaviour_policy(GLOBAL SANITIZED_TESTS FAIL)'" "$broken" \
    "src/scale.c:5: error: 'valeu' undeclared"
chosen "a rule that is only on for some files" findings "'behaviour_policy(PATHS src/* LEAK WARN)'" \
    "add_defects && $seen" "seen by <cppcheck-memleak>" "seen by <-Wanalyzer-malloc-leak>" \
    "!deallocret" "!bugprone-macro-parentheses"
chosen "files that form a loop" findings "$preset" "$loop_in_c" "[dependency-loop]"
chosen "files that form a loop, with architecture policies" pass "$preset" \
    "$architecture && $loop_in_c" "No findings" "!dependency-loop"

copies='last src/scale.c "
void copy(char *to, const char *from);
void copy(char *to, const char *from) { strcpy(to, from); }" &&
    replace src/scale.c "#include \"kit/scale.h\"" "#include \"kit/scale.h\"

#include <string.h>"'
chosen "no unsafe calls, no Flawfinder" pass "$preset" "$copies && $show_commands" \
    "No findings" "!CHECK=flawfinder"
chosen "unsafe calls" findings "$preset 'behaviour_policy(GLOBAL UNSAFE_CALL WARN)'" "$copies" \
    "[unsafe-call] Seen by: flawfinder-strcpy"
chosen "one check of Flawfinder" findings \
    "$preset 'behaviour_policy(GLOBAL CHECK flawfinder-strcpy WARN)'" "$copies" \
    "[unsafe-call] Seen by: flawfinder-strcpy"

chosen "a check that is off" pass \
    "$preset 'behaviour_policy(GLOBAL CHECK bugprone-macro-parentheses OFF BECAUSE \"t\")'" \
    "$macro && $show_commands" "No findings" "!bugprone-macro-parentheses"
style='last src/scale.c "
int many(int value);
int many(int value) { return value * 37; }

int scoped(int value);
int scoped(int value) {
    int half;
    if (value > 0) {
        half = value / 2;
        return half;
    }
    return 0;
}"'
chosen "style is off" pass "$preset" "$style" "No findings"
chosen "style that is asked for" findings \
    "$preset 'behaviour_policy(GLOBAL CHECK readability-magic-numbers WARN)' \
     'behaviour_policy(GLOBAL CHECK cppcheck-variableScope WARN)'" "$style" \
    "[readability-magic-numbers]" "[cppcheck-variableScope]"
chosen "a warning of the compiler that is off" findings \
    "$preset 'behaviour_policy(GLOBAL CHECK clang-diagnostic-unused-variable OFF BECAUSE \"t\")'" \
    "$unused_in_c && $seen" "seen by <cppcheck-unreadVariable>" "!-Wunused-variable" \
    "!seen by <clang-diagnostic-unused-variable>"

# The files that the checks depend on are only written when what a tool runs changes,
# and then the check sees what it did not before, also with Makefiles.
recheck='written() {
    for file in build/static-analysis/behaviour/*.txt; do
        [[ ! $file -nt mark ]] || echo "$1: ${file##*/}"
    done
}
afterwards() {
    touch mark
    policies "behaviour_preset(recommended)" \
        "behaviour_policy(GLOBAL LEAK OFF BECAUSE \"another\")"
    run_check
    written "for a reason"
    policies "behaviour_preset(recommended)"
    run_check
    written "for a level"
    print_seen
}'
chosen "a change of policy" findings \
    "$preset 'behaviour_policy(GLOBAL LEAK OFF BECAUSE \"t\")'" \
    "add_defects && $print_seen && $recheck" \
    "!for a reason:" "for a level: cppcheck.txt" "for a level: compiler.txt" \
    "seen by <cppcheck-memleak>" "seen by <-Wanalyzer-malloc-leak>"

check "checks: conf/clang-tidy still chooses them" configure "" \
    "add_policies && policies $preset && run_check() { :; }" \
    "conf/clang-tidy has Checks, but the behaviour policies choose the checks"
check "checks: conf/clang-tidy, with the policies turned off" findings "-DBEHAVIOUR_ENFORCE=OFF" \
    "add_policies && policies $preset && $macro && kind=quick" "[bugprone-macro-parentheses]"

# ---- From which step on ------------------------------------------------------

# stepped <quick|full> <name> <expected> <policies> <change> <patterns...>
stepped() {
    local kind=$1 name=$2 expected=$3 text=$4 change=$5
    shift 5
    check "steps: $kind: $name" "$expected" "" "include_policies && policies $text && $change" "$@"
}
# A leak that GCC's analyzer and Cppcheck find, in C, and one that only the Clang
# analyzer finds, in C++.
leaks='replace src/scale.c "#include \"kit/scale.h\"" "#include \"kit/scale.h\"

#include <stdlib.h>" && last src/scale.c "
int kept(void);
int kept(void) {
    const int *value = calloc(1, sizeof *value);
    return value ? *value : 0;
}" && last src/label.cpp "
namespace {
int *make(int value) { return new int(value); }
} // namespace

int held(int value);
int held(int value) {
    const int *made = make(value);
    return *made;
}"'
use_after_free='replace src/scale.c "#include \"kit/scale.h\"" "#include \"kit/scale.h\"

#include <stdlib.h>" && last src/scale.c "
int after_free(void);
int after_free(void) {
    int *value = calloc(1, sizeof *value);
    if (!value) {
        return 0;
    }
    free(value);
    return *value;
}"'
# What quick's run of clang-tidy and its report are given.
quick_tidy='afterwards() { cat build/static-analysis/behaviour/tidy-quick.txt; }'
quick_results='afterwards() { cat build/static-analysis/quick-results.txt; }'
c_leak="Seen by: -Wanalyzer-malloc-leak, cppcheck-memleak"
c_leak_by_all="Seen by: -Wanalyzer-malloc-leak, clang-analyzer-unix.Malloc, cppcheck-memleak"
analyzer_leak="Seen by: clang-analyzer-cplusplus.NewDeleteLeaks"

stepped quick "without AT, as before" findings "$preset" "$leaks" \
    "$c_leak" "!NewDeleteLeaks" "1 finding."
late_leaks="$preset 'behaviour_policy(GLOBAL LEAK WARN AT PUSH BECAUSE \"slow\")'"
stepped quick "leaks at the push" pass "$late_leaks" "$leaks" "No findings" "!leak"
stepped full "leaks at the push" findings "$late_leaks" \
    "$leaks" "$c_leak_by_all" "$analyzer_leak" "2 findings."
stepped quick "leaks at the commit" findings \
    "$preset 'behaviour_policy(GLOBAL LEAK WARN AT COMMIT)'" "$leaks && last src/scale.c '$divides'" \
    "$c_leak_by_all" "$analyzer_leak" "!DivideZero" "2 findings."
stepped quick "the other checks of the analyzer stay out" pass \
    "$preset 'behaviour_policy(GLOBAL LEAK WARN AT COMMIT)'" "$quick_tidy" \
    "clang-analyzer-cplusplus.NewDeleteLeaks" "clang-analyzer-unix.Malloc" \
    "!clang-analyzer-core.DivideZero" "!clang-analyzer-core.NullDereference"
stepped quick "a check of two rules, one at the commit" findings \
    "$preset 'behaviour_policy(GLOBAL LEAK WARN AT COMMIT)'" "$use_after_free" \
    "cppcheck-deallocret" "!clang-analyzer-unix.Malloc" "1 finding."
stepped quick "what the compiler finds at the build" findings \
    "$preset 'behaviour_policy(GLOBAL MEMORY_ERROR WARN AT BUILD)'" "$use_after_free" \
    "clang-analyzer-unix.Malloc" "cppcheck-deallocret" "1 finding."
stepped quick "a step for some paths" findings \
    "$late_leaks 'behaviour_policy(PATHS src/label* LEAK WARN AT COMMIT)'" \
    "$leaks" "$analyzer_leak" "!memleak" "1 finding."
stepped quick "a check at the push" findings \
    "$preset 'behaviour_policy(GLOBAL CHECK cppcheck-memleak WARN AT PUSH BECAUSE \"t\")'" \
    "$leaks" "Seen by: -Wanalyzer-malloc-leak" "!memleak" "1 finding."

# Every rule of the preset.
all_at_push=$preset
for rule in MEMORY_ERROR UNINITIALISED LEAK BAD_ARITHMETIC LOSSY_CONVERSION MISSED_CASE \
    IGNORED_FAILURE SUSPICIOUS_CODE MISSING_CONST WASTED_WORK NOT_PORTABLE; do
    all_at_push+=" 'behaviour_policy(GLOBAL $rule WARN AT PUSH BECAUSE \"t\")'"
done
stepped quick "everything at the push" pass "$all_at_push" "add_defects && $quick_results" \
    "No findings" "compiler/src/scale.c" "!cppcheck.txt" "!tidy-quick/"
stepped full "everything at the push" findings "$all_at_push" "add_defects" \
    "[memory-error]" "[not-portable]" "cppcheck-memleak"
copied="$preset 'behaviour_policy(GLOBAL UNSAFE_CALL WARN AT PUSH)'"
stepped quick "Flawfinder at the push" pass "$copied" "$copies && $quick_results" \
    "No findings" "cppcheck.txt" "!flawfinder.txt"
stepped full "Flawfinder at the push" findings "$copied" "$copies" \
    "[unsafe-call] Seen by: clang-analyzer-security.insecureAPI.strcpy, flawfinder-strcpy"

rejected "a step before the commit for a rule without compiler warnings" \
    "'behaviour_policy(GLOBAL LEAK WARN AT BUILD)'" \
    "behaviour_policy(GLOBAL LEAK): AT BUILD is only for what the compiler finds, and no compiler warning belongs to LEAK"
rejected "a check at the build that isn't the compiler's" \
    "'behaviour_policy(GLOBAL CHECK bugprone-use-after-move WARN AT BUILD)'" \
    "behaviour_policy(GLOBAL CHECK bugprone-use-after-move): AT BUILD is only for what the compiler finds, and bugprone-use-after-move isn't a compiler warning"
rejected "a check of GCC's analyzer at the build" \
    "'behaviour_policy(GLOBAL CHECK -Wanalyzer-malloc-leak WARN AT BUILD)'" \
    "-Wanalyzer-malloc-leak isn't a compiler warning"
rejected "the sanitized tests at a commit" "'behaviour_policy(GLOBAL SANITIZED_TESTS FAIL AT COMMIT)'" \
    "behaviour_policy(GLOBAL SANITIZED_TESTS): SANITIZED_TESTS can only be AT PUSH"
rejected "the sanitized tests at the build" "'behaviour_policy(GLOBAL SANITIZED_TESTS FAIL AT BUILD)'" \
    "behaviour_policy(GLOBAL SANITIZED_TESTS): SANITIZED_TESTS can only be AT PUSH"
rejected "coverage at a commit" "'behaviour_policy(GLOBAL MIN_COVERAGE 80 FAIL AT COMMIT)'" \
    "behaviour_policy(GLOBAL MIN_COVERAGE): MIN_COVERAGE can only be AT PUSH"
accepted "steps that can be" \
    "'behaviour_policy(GLOBAL LOSSY_CONVERSION WARN AT BUILD)' \
     'behaviour_policy(GLOBAL FLOAT_EQUALITY FAIL AT BUILD)' \
     'behaviour_policy(GLOBAL CHECK clang-diagnostic-shadow WARN AT BUILD)' \
     'behaviour_policy(GLOBAL SANITIZED_TESTS FAIL AT PUSH)' \
     'behaviour_policy(GLOBAL MIN_COVERAGE 80 FAIL AT PUSH)'"

# A later step is looser.
waits="(some checks would wait longer), so it needs BECAUSE"
rejected "a later step than the preset's" "$preset 'behaviour_policy(GLOBAL LEAK WARN AT PUSH)'" \
    "behaviour_policy(GLOBAL LEAK) is looser than behaviour_preset(recommended) $waits"
rejected "a later step than a final one" \
    "'behaviour_policy(GLOBAL LEAK FAIL FINAL)' \
     'behaviour_policy(PATHS src/* LEAK FAIL AT PUSH BECAUSE \"b\")'" \
    "behaviour_policy(PATHS src/* LEAK) is looser than what applies there (some checks would wait longer), which is FINAL with behaviour_policy(GLOBAL LEAK)"
# Without AT, the Clang analyzer's checks are back at the push.
rejected "the analyzer back at the push" \
    "'behaviour_policy(GLOBAL LEAK WARN AT COMMIT)' 'behaviour_policy(PATHS src/* LEAK WARN)'" \
    "behaviour_policy(PATHS src/* LEAK) is looser than behaviour_policy(GLOBAL LEAK) $waits"
rejected "the compiler's warnings out of the build" \
    "'behaviour_policy(GLOBAL MEMORY_ERROR FAIL)' \
     'behaviour_policy(PATHS src/* MEMORY_ERROR FAIL AT COMMIT)'" \
    "behaviour_policy(PATHS src/* MEMORY_ERROR) is looser than behaviour_policy(GLOBAL MEMORY_ERROR) $waits"
rejected "a warning out of the build" \
    "'behaviour_policy(GLOBAL FLOAT_EQUALITY WARN AT BUILD)' \
     'behaviour_policy(PATHS src/* FLOAT_EQUALITY WARN)'" \
    "behaviour_policy(PATHS src/* FLOAT_EQUALITY) is looser than behaviour_policy(GLOBAL FLOAT_EQUALITY) $waits"
rejected "a check that waits longer than its rule" \
    "'behaviour_policy(GLOBAL LEAK WARN)' \
     'behaviour_policy(PATHS test/* CHECK cppcheck-memleak WARN AT PUSH)'" \
    "behaviour_policy(PATHS test/* CHECK cppcheck-memleak) is looser than behaviour_policy(GLOBAL LEAK) $waits"
accepted "a later step with a reason" \
    "$preset 'behaviour_policy(GLOBAL LEAK WARN AT PUSH BECAUSE \"slow\")'"
accepted "a step that isn't later needs no reason" \
    "$preset 'behaviour_policy(GLOBAL LEAK WARN AT COMMIT)' \
     'behaviour_policy(GLOBAL MEMORY_ERROR WARN AT BUILD)' \
     'behaviour_policy(GLOBAL SANITIZED_TESTS FAIL AT PUSH)' \
     'behaviour_policy(GLOBAL UNSAFE_CALL WARN AT PUSH)' \
     'behaviour_policy(GLOBAL LOSSY_CONVERSION WARN AT COMMIT)' \
     'behaviour_policy(PATHS src/* LOSSY_CONVERSION WARN)'"
# Of two groups at the same level, the one that checks sooner holds, whichever it is.
queries=""
for rule in LEAK RECURSION MEMORY_ERROR UNINITIALISED; do
    queries+=" \"$rule - wire/src/wire.c\""
done
check "steps: two groups" pass "" \
    "$subsystems && $with_policies && print_levels && last CMakeLists.txt 'print_levels($queries)' &&
     policies 'behaviour_policy(GROUP portable LEAK WARN AT PUSH)' \
         'behaviour_policy(GROUP sound LEAK WARN AT COMMIT)' \
         'behaviour_policy(GROUP portable RECURSION WARN AT COMMIT)' \
         'behaviour_policy(GROUP sound RECURSION WARN AT PUSH)' \
         'behaviour_policy(GROUP portable MEMORY_ERROR FAIL)' \
         'behaviour_policy(GROUP sound MEMORY_ERROR FAIL AT COMMIT)' \
         'behaviour_policy(GROUP portable UNINITIALISED FAIL AT COMMIT)' \
         'behaviour_policy(GROUP sound UNINITIALISED FAIL)'" \
    "LEAK - wire/src/wire.c is WARN <> <> COMMIT." \
    "RECURSION - wire/src/wire.c is WARN <> <> COMMIT." \
    "MEMORY_ERROR - wire/src/wire.c is FAIL <> <> COMMIT." \
    "UNINITIALISED - wire/src/wire.c is FAIL <> <> COMMIT."

# ---- In the build ------------------------------------------------------------

# These cases build the project as well.
#
# built <name> <args> <policies> <change> <patterns...> expects it to build, and stopped
# that it doesn't, and that check quick then has findings.
built() { building pass goes_on "$@"; }
stopped() { building findings stops "$@"; }
building() {
    local kind=quick expected=$1 steps=$2 name=$3 with=$4 text=$5 change=$6
    shift 6
    check "build: $name" "$expected" "$with" \
        "include_policies && policies $text && $change && run_steps() { $steps; }" "$@"
}
goes_on() {
    if ! configure; then
        result=configure
    elif ! cmake --build build; then
        result=stuck
    fi
}
stops() {
    if ! configure; then
        result=configure
    elif cmake --build build; then
        result=built
    else
        checked
    fi
}

unset_value='
int unset(void);
int unset(void) {
    int value;
    return value;
}'
floats='
int same(double a, double b);
int same(double a, double b) { return a == b; }'
large_stack='
int deep(int at);
int deep(int at) {
    char buffer[2000] = {0};
    buffer[at] = 1;
    return buffer[0];
}'
converted='
unsigned turned(int value);
unsigned turned(int value) { return value; }'
uninitialised="'behaviour_policy(GLOBAL UNINITIALISED FAIL)'"
exact="'behaviour_policy(GLOBAL FLOAT_EQUALITY FAIL)'"
finished="!could not finish"

for compiler in gcc clang; do
    with=""
    [[ $compiler == clang ]] && with=$clang_args
    # Cppcheck also says that the value is never set where it is declared.
    for language in "C|src/scale.c|11" "C++|src/label.cpp|10"; do
        IFS='|' read -r spoken file line <<< "$language"
        stopped "a value that is never set, in $spoken, with $compiler" "$with" \
            "$uninitialised" "last $file '$unset_value'" \
            "uninitialized" "$file:$line: error: " "[uninitialised] Seen by:" \
            "2 findings." "$finished" "!tool-failed"
    done
    # The findings name the line where the function starts, though GCC points at its end.
    stopped "a stack that is too large, with $compiler" "$with" \
        "'behaviour_policy(GLOBAL MAX_STACK_BYTES 1024 FAIL)'" \
        "last src/scale.c '$large_stack'" \
        "frame" "src/scale.c:9: error: " "[max-stack-bytes]" "1 finding." "$finished" \
        "!tool-failed"
    built "a check that is off in a rule at FAIL, with $compiler" "$with" \
        "'behaviour_policy(GLOBAL LOSSY_CONVERSION FAIL)' \
         'behaviour_policy(GLOBAL CHECK -Wsign-conversion OFF BECAUSE \"a\")'" \
        "last src/scale.c '$converted'" "!sign-conversion"
done

stopped "what only CHECK turns to FAIL" "" \
    "'behaviour_policy(GLOBAL CHECK -Wfloat-equal FAIL)'" "last src/scale.c '$floats'" \
    "-Werror=float-equal" "src/scale.c:9: error: " "[float-equality]" "$finished"
stopped "a warning that a pattern of the map covers" "" \
    "'behaviour_policy(GLOBAL BAD_ARITHMETIC FAIL)'" \
    'last src/scale.c "
int far(void);
int far(void) { return 1 << 40; }"' \
    "-Werror=shift-count-overflow" "src/scale.c:9: error: " "[bad-arithmetic]" "$finished"
stopped "a target that is added later" "" "$exact" \
    'mkdir src/late && printf "%s\n" "$floats" > src/late/late.c &&
     last CMakeLists.txt "add_library(late src/late/late.c)"' \
    "-Werror=float-equal"
stopped "a test, in FULL_SOURCE_DIRS" "" "$exact" \
    'printf "%s\n" "$floats" > test/floats.c' \
    "-Werror=float-equal" "test/floats.c:3: error: " "[float-equality]"
stopped "a test in C++, in FULL_SOURCE_DIRS" "" "$exact" \
    'printf "%s\n" "$floats" > test/floats.cpp && sed -i "s|test/kit_test.cpp|& test/floats.cpp|" CMakeLists.txt && kind=full' \
    "-Werror=float-equal" "test/floats.cpp:3: error: " "[float-equality]"

# After an error, GCC's analyzer wouldn't run.
stopped "the rest of the file is still analysed" "" "$preset $exact" \
    "$use_after_free && last src/scale.c '$floats'" \
    "-Werror=float-equal" "-Wanalyzer-use-after-free" "[float-equality]" "$finished"

stopped "a source in PATHS" "" "'behaviour_policy(PATHS src/* FLOAT_EQUALITY FAIL)'" \
    "last src/scale.c '$floats'" "-Werror=float-equal" "[float-equality]"

# Those of subsystems and groups.
in_subsystems="$subsystems"' && replace CMakeLists.txt "SOURCE_DIRS include src" \
        "SOURCE_DIRS include src wire audio"'
for scope in "SUBSYSTEM audio" "GROUP portable|wire"; do
    IFS='|' read -r scope stops_in <<< "$scope"
    stops_in=${stops_in:-audio}
    goes_on_in=wire
    [[ $stops_in == wire ]] && goes_on_in=audio
    policy_there="'behaviour_policy($scope FLOAT_EQUALITY FAIL)'"
    stopped "in $scope" "" "$policy_there" \
        "$in_subsystems && last $stops_in/src/$stops_in.c '$floats'" \
        "-Werror=float-equal" "[float-equality]"
    built "not outside $scope" "" "$policy_there" \
        "$in_subsystems && last $goes_on_in/src/$goes_on_in.c '$floats'" "!-Wfloat-equal"
done
built "a source outside PATHS" "" "'behaviour_policy(PATHS src/* FLOAT_EQUALITY FAIL)'" \
    'last test/kit_test.cpp "
int same(double a, double b) { return a == b; }"' "!-Wfloat-equal"

built "a warning AT BUILD" "" "'behaviour_policy(GLOBAL FLOAT_EQUALITY WARN AT BUILD)'" \
    "last src/scale.c '$floats'" "[-Wfloat-equal]" "!-Werror"
built "not a warning without AT BUILD" "" "'behaviour_policy(GLOBAL FLOAT_EQUALITY WARN)'" \
    "last src/scale.c '$floats'" "!-Wfloat-equal"
built "not FAIL at the commit" "" \
    "'behaviour_policy(GLOBAL FLOAT_EQUALITY FAIL AT COMMIT)'" \
    "last src/scale.c '$floats'" "!-Wfloat-equal"
built "not with BEHAVIOUR_ENFORCE off" "-DBEHAVIOUR_ENFORCE=OFF" "$exact" \
    "last src/scale.c '$floats'" "!-Wfloat-equal"

dependency='mkdir -p vendor/dep &&
    printf "%s\n" "int same(double a, double b);" \
        "int same(double a, double b) { return a == b; }" > vendor/dep/dep.c &&
    echo "add_library(dep dep.c)" > vendor/dep/CMakeLists.txt &&
    last CMakeLists.txt "add_subdirectory(vendor/dep)"'
built "not a dependency" "" "$exact" "$dependency" "!-Wfloat-equal"
built "not a submodule" "" "$exact" \
    'mkdir src/module && : > src/module/.git &&
     printf "%s\n" "int equal(double a, double b);" \
        "int equal(double a, double b) { return a == b; }" > src/module/equal.c &&
     last CMakeLists.txt "add_library(module src/module/equal.c)"' "!-Wfloat-equal"
check "build: not as a dependency of another project" pass "" \
    "include_policies && policies $exact && last src/scale.c '$floats' && mkdir outer &&
     printf '%s\n' 'cmake_minimum_required(VERSION 3.24)' 'project(outer C CXX)' \
        'set(CMAKE_CXX_STANDARD 20)' 'add_subdirectory(\"\${CMAKE_SOURCE_DIR}/..\" kit)' \
        > outer/CMakeLists.txt &&
     run_steps() {
         ln -s \"\${test_dir%/*}\" cmake &&
             cmake -G \"\$generator\" -S outer -B build && cmake --build build || result=stuck
     }" "!-Wfloat-equal"

check "build: not in the sanitized one" findings "" \
    "include_policies && policies $exact && last src/scale.c '$floats' && kind=full" \
    "[float-equality]" "!check-full could not finish"

# The project's own -Werror makes an error of what has a rule.
werror='replace CMakeLists.txt "kit PRIVATE -Wall" "kit PRIVATE -Werror -Wall"'
for compiler in gcc clang; do
    with=""
    [[ $compiler == clang ]] && with=$clang_args
    stopped "the project's own -Werror, with $compiler" "$with" "$preset" \
        "$werror && $unused_in_c" \
        "src/scale.c:10: error: unused variable 'half' [suspicious-code] Seen by:" "1 finding."
done
stopped "the project's own -Werror, with the rule off" "" \
    "'behaviour_policy(GLOBAL SUSPICIOUS_CODE OFF)'" "$werror && $unused_in_c" \
    "src/scale.c:10: error: unused variable 'half' [-Werror=unused-variable]" "1 finding."

# ---- In both languages -------------------------------------------------------

# found <name> <expected> <args> <policies> <change> <patterns...>
found() {
    local kind=quick name=$1 expected=$2 with=$3 text=$4 change=$5
    shift 5
    check "checks: $name" "$expected" "$with" "include_policies && policies $text && $change" "$@"
}
warned() { echo "'behaviour_policy(GLOBAL $1 WARN)'"; }
ignored_c='
#include <stdio.h>
void skip(FILE *from, char *to);
void skip(FILE *from, char *to) { fread(to, 1, 8, from); }'
ignored_cxx='
#include <cstdio>
void skip(std::FILE *from, char *to);
void skip(std::FILE *from, char *to) { std::fread(to, 1, 8, from); }'
recursive='
int down(int at);
int down(int at) { return at > 0 ? down(at - 1) : 0; }'
sized='
int first_of(int count);
int first_of(int count) {
    char buffer[count];
    buffer[0] = 1;
    return buffer[0];
}'
# frame <bytes> -- a function that takes a little more than that of the stack
frame() {
    printf '%s\n' "" "int deep(int at);" "int deep(int at) {" \
        "    char buffer[$1] = {0};" "    buffer[at] = 1;" "    return buffer[0];" "}"
}
two_numbers="'behaviour_policy(GLOBAL MAX_STACK_BYTES 512 WARN 1024 FAIL)'"
method='
struct Deep {
    int at(int index) {
        char buffer[700] = {0};
        buffer[index] = 1;
        return buffer[0];
    }
};
int deep(int index);
int deep(int index) { return Deep{}.at(index); }'

for compiler in gcc clang; do
    with=""
    # What says which number a stack is over.
    over="is larger than "
    end=""
    if [[ $compiler == clang ]]; then
        with=$clang_args
        over="exceeds limit ("
        end=")"
    fi
    for language in "C|src/scale.c" "C++|src/label.cpp"; do
        IFS='|' read -r spoken file <<< "$language"
        where="in $spoken, with $compiler"
        ignored=$ignored_c
        [[ $spoken == C++ ]] && ignored=$ignored_cxx
        found "an ignored result, $where" findings "$with" "$(warned IGNORED_FAILURE)" \
            "last $file '$ignored'" "[ignored-failure]" "cert-err33-c" "1 finding."
        found "== on floats, $where" findings "$with" "$(warned FLOAT_EQUALITY)" \
            "last $file '$floats'" "[float-equality]" "-Wfloat-equal" "1 finding."
        found "recursion, $where" findings "$with" "$(warned RECURSION)" \
            "last $file '$recursive'" "[recursion]" "1 finding."
        found "an array of variable size, $where" findings "$with" "$(warned VARIABLE_ARRAY)" \
            "last $file '$sized'" "[variable-array]" "1 finding."
        found "a stack that fits, $where" pass "$with" "$two_numbers" \
            "last $file '$(frame 100)'" "No findings"
        found "a stack over the first number, $where" findings "$with" "$two_numbers" \
            "last $file '$(frame 700)'" ": warning: " "${over}512$end" "[max-stack-bytes]" \
            "1 finding."
        found "a stack over the second number, $where" findings "$with" "$two_numbers" \
            "last $file '$(frame 2000)'" ": error: " "${over}1024$end" "[max-stack-bytes]" \
            "1 finding."
        # GCC reports it at the closing brace, which wouldn't say which function is meant.
        found "a stack is accepted by the first line of its function, $where" findings "$with" \
            "$two_numbers" "last $file '$(frame 700)'" "| int deep(int at) {" "!| }"
    done
    found "a stack that is accepted, with $compiler" pass "$with" "$two_numbers" \
        "last src/scale.c '$(frame 700)' && printf '%s\n' \
            'max-stack-bytes | src/scale.c | t | int deep(int at) {' > conf/behaviour_accepted.txt" \
        "No findings"
    # The line is that of the function, not of what is around it.
    found "a stack is accepted by the first line of its method, with $compiler" findings "$with" \
        "$two_numbers" "last src/label.cpp '$method'" "| int at(int index) {" "!| }"
    built "a stack over the first number only, with $compiler" "$with" "$two_numbers" \
        "last src/label.cpp '$(frame 700)'"
    stopped "a stack over the second number, in C++, with $compiler" "$with" "$two_numbers" \
        "last src/label.cpp '$(frame 2000)'" "src/label.cpp:" "[max-stack-bytes]" "1 finding." \
        "!could not finish"

    # The build goes on with these, as only the checks have the warning.
    werror_warned="$werror && last src/scale.c '$floats'"
    found "a warning that only the checks have, under -Werror, with $compiler" findings \
        "$with" "$(warned FLOAT_EQUALITY)" "$werror_warned" \
        "src/scale.c:9: warning: " "[float-equality]" "1 finding." "!error:"
    # -Wall has this one, so the project's -Werror stops the build at it.
    found "a warning that the project's -Werror has, with $compiler" findings \
        "$with" "$(warned UNINITIALISED)" "$werror && last src/scale.c '$unset_value'" \
        "src/scale.c:11: error: " "[uninitialised]" "-Wuninitialized"
done

found "a stack over the embedded preset's" findings "" "$embedded" \
    "last src/scale.c '$(frame 2000)'" ": warning: " "is larger than 1024" "[max-stack-bytes]" \
    "1 finding."
found "a stack within the embedded preset's" pass "" "$embedded" \
    "last src/scale.c '$(frame 700)'" "No findings"
found "the embedded preset's number replaced" pass "" \
    "$embedded 'behaviour_policy(GLOBAL MAX_STACK_BYTES 4096 WARN BECAUSE \"big\")'" \
    "last src/scale.c '$(frame 2000)'" "No findings"
found "what the embedded preset adds" findings "" "$embedded" \
    "last src/scale.c '$floats$recursive$sized'" "[float-equality]" "[recursion]" \
    "[variable-array]" "3 findings."
stopped "what the embedded preset has at FAIL" "" "$embedded" "last src/scale.c '$sized'" \
    "[variable-array]" "1 finding."

found "a number for some files" findings "" \
    "'behaviour_policy(GLOBAL MAX_STACK_BYTES 4096 FAIL)' \
     'behaviour_policy(PATHS src/label* MAX_STACK_BYTES 512 FAIL)'" \
    "last src/scale.c '$(frame 2000)' && last src/label.cpp '$(frame 2000)'" \
    "src/label.cpp:" "!src/scale.c:" "1 finding."
found "a CHECK over the two numbers" findings "" \
    "$two_numbers 'behaviour_policy(GLOBAL CHECK -Wframe-larger-than WARN BECAUSE \"a\")'" \
    "last src/scale.c '$(frame 2000)'" ": warning: " "is larger than 512" "1 finding."
found "warnings that the project has turned off" findings "" "$(warned FLOAT_EQUALITY)" \
    'replace CMakeLists.txt "kit PRIVATE -Wall" "kit PRIVATE -w -Wall" && last src/scale.c "$floats"' \
    "[float-equality]"
# Compiling C++ tests takes long, so it waits for check-full. Those in C don't.
found "not the C++ of FULL_SOURCE_DIRS" pass "" "$(warned FLOAT_EQUALITY)" \
    'printf "%s\n" "$floats" > test/floats.cpp' "No findings"
found "the C++ of FULL_SOURCE_DIRS with check full" findings "" "$(warned FLOAT_EQUALITY)" \
    'printf "%s\n" "$floats" > test/floats.cpp && kind=full' \
    "test/floats.cpp:3: warning: " "[float-equality]"
found "the C of FULL_SOURCE_DIRS" findings "" "$(warned FLOAT_EQUALITY)" \
    'printf "%s\n" "$floats" > test/floats.c' "test/floats.c:3: warning: " "[float-equality]"
found "C++ that doesn't compile, with nothing on" findings "" \
    "'behaviour_policy(GLOBAL SANITIZED_TESTS FAIL)'" \
    'last src/label.cpp "int wrong() { return valeu; }"' "src/label.cpp:" "valeu"
check "checks: without policies, C++ isn't compiled" pass "" "kind=quick && $quick_results" \
    "compiler/src/scale.c" "!compiler/src/label.cpp"

# ---- What a finding is worth -------------------------------------------------

# level <name> <expected> <policies> <change> <patterns...>
level() {
    local kind=quick name=$1 expected=$2 text=$3 change=$4
    shift 4
    check "levels: $name" "$expected" "" "include_policies && policies $text && $change" "$@"
}
# One macro in a source, and one in a header that the source includes.
macros="$macro"' && replace include/kit/scale.h "#ifdef" "#define HALVED(x) x / 2

#ifdef"'
unenclosed="macro replacement list should be enclosed in parentheses"
named="[suspicious-code] Seen by: bugprone-macro-parentheses"
notes="'behaviour_policy(GLOBAL SUSPICIOUS_CODE INFO)'"
show_report='afterwards() { cat build/static-analysis/quick-report.txt; }'

level "a warning" findings "$preset" "$macro" \
    "src/scale.c:8: warning: $unenclosed $named" "1 finding." "!error:" "!note"
level "an error in one directory and a note in another" findings \
    "$notes 'behaviour_policy(PATHS src/* SUSPICIOUS_CODE FAIL)'" "$macros" \
    "src/scale.c:8: error: $unenclosed $named" "1 finding." \
    "1 note, listed in build/static-analysis/quick-report.txt" "!include/kit/scale.h"
level "a header has the level of its own place" findings \
    "$notes 'behaviour_policy(PATHS include/* SUSPICIOUS_CODE FAIL)'" "$macros" \
    "include/kit/scale.h:3: error: $unenclosed $named" "1 finding." "1 note" "!src/scale.c:8"
level "off at a place" findings \
    "$preset 'behaviour_policy(PATHS include/* SUSPICIOUS_CODE OFF BECAUSE \"h\")'" \
    "$macros && $show_report" "src/scale.c:8: warning: $unenclosed" "1 finding." \
    "!include/kit/scale.h" \
    "!note"
level "only notes" pass "$notes" "$macros && $show_report" \
    "No findings" "2 notes, listed in build/static-analysis/quick-report.txt" \
    "Notes, as the behaviour policies have these at INFO:" "note: $unenclosed $named"
level "only notes, from the target" pass "$notes" \
    "$macros"' && run_check() { cmake --build build --target check-quick; }' \
    "2 notes, listed in" "No findings"
level "a level that is changed" findings "$preset" \
    "$macro"' && afterwards() { policies "behaviour_policy(GLOBAL SUSPICIOUS_CODE INFO)"; run_check; }' \
    "1 finding." "1 note"

# Those of subsystems and groups, which the report has to be told about.
in_subsystems="$in_subsystems"' && last wire/src/wire.c "
#define DOUBLED(x) x * 2" && last audio/src/audio.c "
#define DOUBLED(x) x * 2"'
level "a group" findings "$notes 'behaviour_policy(GROUP portable SUSPICIOUS_CODE FAIL)'" \
    "$in_subsystems && $show_report" "wire/src/wire.c:4: error: $unenclosed" \
    "audio/src/audio.c:4: note:" "1 finding." "1 note"
level "a subsystem" findings "$notes 'behaviour_policy(SUBSYSTEM audio SUSPICIOUS_CODE FAIL)'" \
    "$in_subsystems && $show_report" "audio/src/audio.c:4: error: $unenclosed" \
    "wire/src/wire.c:4: note:" "1 finding." "1 note"

everything_off="'behaviour_policy(GLOBAL LEAK OFF)'"
level "what doesn't compile is an error, with everything off" findings "$everything_off" \
    "$broken" "src/scale.c:5: error: 'valeu' undeclared"
level "a tool that fails is an error, with everything off" findings "$everything_off" \
    'replace CMakeLists.txt "kit PRIVATE -Wall" "kit PRIVATE -fno-such-option -Wall"' \
    "error: compiler failed" "[tool-failed]"
level "a tool that fails isn't a note" findings \
    "'behaviour_policy(GLOBAL CHECK bugprone-macro-parentheses INFO)'" \
    'echo "CheckOptions: [" > conf/clang-tidy' "error: tidy-quick failed" "[tool-failed]"

level "one check above its rule" findings \
    "$preset 'behaviour_policy(GLOBAL CHECK bugprone-macro-parentheses FAIL)'" "$macro" \
    "src/scale.c:8: error: $unenclosed $named"
level "the strictest of the names of a finding" findings \
    "$preset 'behaviour_policy(GLOBAL CHECK cppcoreguidelines-narrowing-conversions FAIL)'" \
    'last src/label.cpp "
int narrow(double value);
int narrow(double value) { return value; }"' \
    "error: conversion from 'double' to 'int' may change value" \
    "[lossy-conversion] Seen by: -Wfloat-conversion, bugprone-narrowing-conversions, cppcoreguidelines-narrowing-conversions"
twice_set='last src/scale.c "
int lost(void);
int lost(void) {
    int value;
    value = 1;
    value = 2;
    return value;
}"'
level "a name of Cppcheck has its prefix" findings "$preset" "$twice_set" \
    "Seen by: cppcheck-redundantAssignment Why:"
level "a finding accepted by the name of Cppcheck" pass "$preset" \
    "$twice_set && last conf/behaviour_accepted.txt \
        'cppcheck-redundantAssignment | src/scale.c | it is a test | value = 2;'" "No findings"
level "a style check goes by its name" findings \
    "$preset 'behaviour_policy(GLOBAL CHECK readability-magic-numbers WARN)'" \
    'last src/scale.c "
int seven(void);
int seven(void) { return 777; }"' "[readability-magic-numbers] Seen by: readability-magic-numbers" \
    "Why: the behaviour policies ask for this check"

as_errors="$macro"' && echo "WarningsAsErrors: \"*\"" >> conf/clang-tidy'
level "warnings that clang-tidy calls errors" findings "$preset" "$as_errors" \
    "src/scale.c:8: warning: $unenclosed $named" "!error:"
level "a note that clang-tidy calls an error" pass "$notes" "$as_errors" "No findings" "1 note"
# The build doesn't run GCC's analyzer, so -Werror doesn't keep this from compiling.
level "a note of GCC's analyzer with -Werror" pass "'behaviour_policy(GLOBAL LEAK INFO)'" \
    'replace CMakeLists.txt "kit PRIVATE -Wall" "kit PRIVATE -Werror -Wall" &&
     replace src/scale.c "#include \"kit/scale.h\"" "#include \"kit/scale.h\"

#include <stdlib.h>" && last src/scale.c "
int kept(void);
int kept(void) {
    const int *value = calloc(1, sizeof *value);
    return value ? *value : 0;
}" && '"$show_report" "No findings" "[leak] Seen by: -Wanalyzer-malloc-leak"

# Commits with the hooks in place. A commit that goes through is printed.
commit='run_check() {
    git add CMakeLists.txt conf src include test behaviour_policies.cmake &&
        git -c core.hooksPath=cmake/hooks -c user.name=t -c user.email=t@example.invalid \
            commit -qm kept
    local status=$?
    git log --format="committed: %s"
    return $status
}'
level "a commit with only a note" pass "$notes" "$macro && $commit" "1 note" "committed: kept"
level "a commit with a warning" findings "$preset" "$macro && $commit" \
    "[suspicious-code]" "!committed:"

# ---- One finding for each defect ---------------------------------------------

# one <name> <expected> <policies> <change> <patterns...>
one() {
    local kind=full name=$1 expected=$2 text=$3 change=$4
    shift 4
    check "one finding: $name" "$expected" "" "include_policies && policies $text && $change" "$@"
}
freed='replace src/scale.c "#include \"kit/scale.h\"" "#include \"kit/scale.h\"

#include <stdlib.h>" && last src/scale.c "
int after(void);
int after(void) {
    int *value = calloc(1, sizeof *value);
    if (!value) {
        return 0;
    }
    free(value);
    return *value;
}"'
freed_text="pointer 'value' used after 'free' [memory-error]"
freed_by="Seen by: -Wanalyzer-use-after-free, -Wuse-after-free, clang-analyzer-unix.Malloc, cppcheck-deallocret"
memory_why="Why: memory that is gone or was never there makes the program fail at random"
memory_instead="Instead: Check the pointer or index first, or have one owner decide when memory goes"
show_full_report='afterwards() { cat build/static-analysis/full-report.txt; }'

one "a use after free" findings "$preset" "$freed" \
    "warning: $freed_text $freed_by $memory_why $memory_instead" "1 finding." \
    "!What the tools said"
one "what the tools said is in the report" findings "$preset" "$freed && $show_full_report" \
    "What the tools said:" "note: call to 'free' here" "note: Memory is allocated" "1 finding."
one "a note" pass "'behaviour_policy(GLOBAL MEMORY_ERROR INFO)'" "$freed && $show_full_report" \
    "1 note, listed in" "note: $freed_text $freed_by" "No findings"
one "a check above its rule" findings \
    "$preset 'behaviour_policy(GLOBAL CHECK cppcheck-deallocret FAIL BECAUSE \"seen it\")'" \
    "$freed" "error: $freed_text $freed_by Why: seen it $memory_instead" "1 finding." \
    "!src/scale.c:17: warning:"
two_rules='last src/label.cpp "
int narrowed(double value);
int narrowed(double value) {
    int result = value;
    return result;
}"'
level "two rules on one line" findings "$preset" "$two_rules" \
    "[lossy-conversion] Seen by:" "[missing-const] Seen by: misc-const-correctness" \
    "2 findings."
level "texts from a policy" findings \
    "$preset 'behaviour_policy(GLOBAL SUSPICIOUS_CODE WARN BECAUSE \"they bite; always\" INSTEAD \"write a [function]\")'" \
    "$macro" "$named Why: they bite; always Instead: write a [function]" "1 finding."
level "a text from a policy, and the other one" findings \
    "$preset 'behaviour_policy(GLOBAL SUSPICIOUS_CODE FAIL BECAUSE \"they bite\")'" \
    "$macro" "$named Why: they bite Instead: Write what is meant"
# The hook lists what only stops the push apart from what stops the commit.
partly='run_check() {
    git add CMakeLists.txt conf src/scale.c include test behaviour_policies.cmake &&
        git -c core.hooksPath=cmake/hooks -c user.name=t -c user.email=t@example.invalid \
            commit -qm kept
}'
level "a commit with a finding in a file that isn't staged" findings "$preset" \
    "$macro"' && last src/label.cpp "#define HALVED(x) x / 2" && '"$partly" \
    "these only stop the push: src/label.cpp:" "For this commit: src/scale.c:8: warning:" \
    "$named Why: it probably does something else than it seems to Instead: Write what is meant"

# ---- Accepted findings -------------------------------------------------------

# kept <name> <expected> <policies> <change> <patterns...>
kept() {
    local kind=quick name=$1 expected=$2 text=$3 change=$4
    shift 4
    check "accepted: $name" "$expected" "" "include_policies && policies $text && $change" "$@"
}
# The same, with check full.
kept_full() {
    local kind=full name=$1 expected=$2 text=$3 change=$4
    shift 4
    check "accepted: $name" "$expected" "" "include_policies && policies $text && $change" "$@"
}
accept() { last conf/behaviour_accepted.txt "$1"; }

macro_line='#define DOUBLED(x) x * 2'
accepted_macro="suspicious-code | src/scale.c | it is small | $macro_line"
wrong_entry="conf/behaviour_accepted.txt:1: error: this has to be <rule> | <path> | <reason> | <the line of code>, with a reason [accepted]"
unused="this entry no longer matches anything; remove or update it [accepted]"
# Runs the check, gives a reason to each line that it suggests, and runs it again.
keep_all='run_check() {
    cmake/check "$kind" --all | sed -n "s/<why it is right here>/it is right here/p" \
        >> conf/behaviour_accepted.txt
    cmake/check "$kind" --all
}'

kept "the line that keeps a warning" findings "$preset" "$macro" \
    "Why: it probably does something else than it seems to" \
    "To keep it, add this to conf/behaviour_accepted.txt, with the reason: suspicious-code | src/scale.c | <why it is right here> | $macro_line" \
    "A warning that is right to keep goes in conf/behaviour_accepted.txt, with the reason: <rule> | <path> | <reason> | <the line of code>" \
    "!reviewed.txt"
kept "the line, from the target" findings "$preset" \
    "$macro"' && run_check() { cmake --build build --target check-quick || return 1; }' \
    "suspicious-code | src/scale.c | <why it is right here> | $macro_line" \
    "A warning that is right to keep goes in conf/behaviour_accepted.txt"
kept "the suggested line, with a reason" pass "$preset" "$macro && $keep_all" "No findings"
kept "a finding with a reason" pass "$preset" \
    "$macro && accept '# It is small.
$accepted_macro' && $show_report" \
    "No findings" "Accepted, as conf/behaviour_accepted.txt says:" "warning: $unenclosed"
# A | in the code, and what could make the lines be counted wrong.
awkward='last src/scale.c "
/* [ ; */
#define BUMPED(a)                                                              \\
    do {                                                                       \\
        (a)++;                                                                 \\
    } while (0)
#define EITHER(a, b) a[0] || b;"'
kept "code with a | in it" findings "$preset" "$awkward" \
    "suspicious-code | src/scale.c | <why it is right here> | #define EITHER(a, b) a[0] || b;"
kept "code with a | in it, accepted" pass "$preset" "$awkward && $keep_all" "No findings"
kept "by the name of its only check" pass "$preset" \
    "$macro && accept 'bugprone-macro-parentheses | src/scale.c | it is small | $macro_line'" \
    "No findings"
kept "for all files and lines" pass "$preset" \
    "$macro && accept 'suspicious-code | src/* | they are small | *'" "No findings"
kept "a finding without a rule, by its name" pass "$preset" \
    'replace src/scale.c "int whole = 100" "int  whole = 100" &&
     accept "clang-format | src/scale.c | it is lined up | *"' "No findings"
kept "one entry is for one line" findings "$preset" \
    "$macro && accept '$accepted_macro' && last src/scale.c '
#undef DOUBLED
$macro_line'" \
    "src/scale.c:11: warning: $unenclosed" "1 finding."
kept "a line that has changed" findings "$preset" \
    "$macro && accept '$accepted_macro' && replace src/scale.c 'x * 2' 'x * 3'" \
    "src/scale.c:8: warning: $unenclosed" "1 finding."

kept "without a reason" findings "$preset" \
    "$macro && accept 'suspicious-code | src/scale.c |  | $macro_line'" \
    "$wrong_entry" "a warning that is accepted without a reason is just ignored." \
    "src/scale.c:8: warning: $unenclosed" "2 findings."
kept "with the suggested reason left in" findings "$preset" \
    "$macro && accept 'suspicious-code | src/scale.c | <why it is right here> | $macro_line'" \
    "$wrong_entry" "2 findings."
kept "an entry of reviewed.txt" findings "$preset" \
    "$macro && accept 'src/scale.c | bugprone-macro-parentheses | $macro_line'" \
    "$wrong_entry" "2 findings."
kept "a finding at FAIL" findings "$preset 'behaviour_policy(GLOBAL SUSPICIOUS_CODE FAIL)'" \
    "$macro && accept '$accepted_macro'" \
    "conf/behaviour_accepted.txt:1: error: suspicious-code is FAIL at src/scale.c:8, which can't be accepted [accepted]" \
    "change the policy with behaviour_policy()" "src/scale.c:8: error: $unenclosed" \
    "2 findings." "!To keep it"
kept "an entry for two findings at FAIL" findings \
    "$preset 'behaviour_policy(GLOBAL SUSPICIOUS_CODE FAIL)'" \
    "$macros && accept 'suspicious-code | * | they are small | *'" "3 findings."

kept_full "a finding of several checks" pass "$preset" \
    "$freed && accept 'memory-error | src/scale.c | it is a test | return *value;'" \
    "No findings" "!no longer matches"
kept_full "not by one of several checks" findings "$preset" \
    "$freed && accept 'cppcheck-deallocret | src/scale.c | it is a test | return *value;'" \
    "warning: $freed_text" "conf/behaviour_accepted.txt:1: $unused" "2 findings."
kept_full "a note is still counted" pass "'behaviour_policy(GLOBAL SUSPICIOUS_CODE INFO)'" \
    "$macro && accept '$accepted_macro'" "1 note" "No findings"
kept "not what matches nothing" pass "$preset" "accept '$accepted_macro'" "No findings"
kept_full "what matches nothing" findings "$preset" \
    "accept '# Old.
$accepted_macro'" "conf/behaviour_accepted.txt:2: $unused" "1 finding."

kept "a commit that adds a reason" pass "$preset" \
    "$macro && accept '$accepted_macro' && $commit" \
    "This commit adds reasons to conf/behaviour_accepted.txt: $accepted_macro" "committed: kept"

kept "entries left in reviewed.txt" configure "$preset" \
    "review '# Why.
src/scale.c | bugprone-macro-parentheses | $macro_line'" \
    "conf/reviewed.txt has entries, but with behaviour policies the accepted findings are in conf/behaviour_accepted.txt" \
    "<rule> | <path> | <reason> | <the line of code>"
kept "only comments left in reviewed.txt" pass "$preset" "review '# Why.'" "No findings"

# ---- What the tests show -----------------------------------------------------

# tested <name> <expected> <policies> <change> <patterns...>
tested() {
    local kind=full name=$1 expected=$2 text=$3 change=$4
    shift 4
    check "tests: $name" "$expected" "" "include_policies && policies $text && $change" "$@"
}
fails='replace test/kit_test.cpp "== 150" "== 151"'
failed="CMakeLists.txt: error: the test kit_test fails in the sanitized build [sanitized-tests]"
flaky="'behaviour_policy(GLOBAL SANITIZED_TESTS WARN BECAUSE \"flaky\")'"
# Says so if the sanitized build has been configured.
was_sanitized='afterwards() { [[ ! -f build/sanitized/CMakeCache.txt ]] || echo "was sanitized"; }'
# Breaks only the sanitized build.
only_sanitized='last test/kit_test.cpp "
#ifdef __SANITIZE_ADDRESS__
#error only with sanitizers
#endif"'

tested "a test that fails" findings "$preset" "$fails" \
    "$failed" "Why: the sanitizers only see what the tests run" \
    "Instead: Fix what the test shows. If there are no tests, write one" \
    "build/sanitized/Testing/Temporary/LastTest.log" "1 finding." "!could not finish"
tested "what only a sanitizer sees" findings "$preset" "$outside" \
    "$failed" "src/pick.c:4:15: runtime error: index 2 out of bounds" "!could not finish"
tested "two tests that fail, with findings" findings "$preset" \
    "$fails && $macro"' && last CMakeLists.txt "add_test(NAME \"odd; [one] <&>\" COMMAND kit_test)"' \
    "$failed" "the test odd; [one] <&> fails in the sanitized build [sanitized-tests]" \
    "[suspicious-code]" "3 findings."
# A test can log errors that it expects, and says at the end what is wrong.
chatty='replace test/kit_test.cpp "int main() {" "#include <cstdio>

int main() {
    std::puts(\"error: this one is expected\");
    for (int i = 0; i < 20; i++) {
        std::puts(\"still going\");
    }
    std::puts(\"the gain is wrong\");" && '"$fails"
tested "what a failed test said last" findings "$preset" "$chatty" \
    "$failed" "the gain is wrong" "!this one is expected"
tested "a test that can't be run" findings "$preset" \
    'last CMakeLists.txt "add_test(NAME gone COMMAND nothing-there)"' \
    "the test gone fails in the sanitized build (Unable to find executable) [sanitized-tests]" \
    "1 finding."
tested "no tests" findings "$preset" \
    'replace CMakeLists.txt "add_test(NAME kit_test COMMAND kit_test)" ""' \
    "CMakeLists.txt: error: there are no tests, so the sanitizers have nothing to see [sanitized-tests]" \
    "1 finding."
tested "none of the tests run" findings "$preset" \
    'last CMakeLists.txt "set_tests_properties(kit_test PROPERTIES DISABLED ON)"' \
    "none of the tests run, so the sanitizers have nothing to see [sanitized-tests]"
tested "a note" pass \
    "$preset 'behaviour_policy(GLOBAL SANITIZED_TESTS INFO BECAUSE \"t\")'" "$fails" \
    "1 note" "No findings"
tested "turned off" pass \
    "$preset 'behaviour_policy(GLOBAL SANITIZED_TESTS OFF BECAUSE \"t\")'" \
    "$fails && $was_sanitized" "No findings" "!was sanitized"
tested "nothing asks for tests" pass "'behaviour_policy(GLOBAL LEAK WARN)'" \
    "$fails && $was_sanitized" "No findings" "!was sanitized"
quick "not the tests" pass "include_policies && policies $preset && $fails" "No findings"
tested "a sanitized build that fails" stuck "$preset" "$only_sanitized && $macro" \
    "only with sanitizers" "[suspicious-code]" "check-full could not finish:"
tested "a sanitized build that fails, and an accepted test" stuck "$preset $flaky" \
    "$only_sanitized && accept 'sanitized-tests | GLOBAL | it is flaky | *'" \
    "check-full could not finish:" "!no longer matches"
tested "from the target" findings "$preset" \
    "$fails"' && run_check() { cmake --build build --target check-full || return 1; }' \
    "$failed"

tested "the line that keeps one" findings "$preset $flaky" "$fails" \
    "CMakeLists.txt: warning: the test kit_test fails in the sanitized build [sanitized-tests]" \
    "To keep it, add this to conf/behaviour_accepted.txt, with the reason: sanitized-tests | GLOBAL | <why it is right here> | *"
tested "accepted" pass "$preset $flaky" \
    "$fails && accept 'sanitized-tests | GLOBAL | it is flaky | *' &&
     afterwards() { cat build/static-analysis/full-report.txt; }" \
    "No findings" "Accepted, as conf/behaviour_accepted.txt says:" "the test kit_test fails"
tested "not accepted at FAIL" findings "$preset" \
    "$fails && accept 'sanitized-tests | GLOBAL | it is flaky | *'" \
    "conf/behaviour_accepted.txt:1: error: sanitized-tests is FAIL at GLOBAL, which can't be accepted [accepted]" \
    "$failed" "2 findings."
tested "an entry that matches nothing" findings "$preset $flaky" \
    "accept 'sanitized-tests | GLOBAL | it is flaky | *'" \
    "conf/behaviour_accepted.txt:1: $unused" "1 finding."

# The fixture's test covers all of src. spare() is not called, so 5 of 9 lines are run
# once it is there.
add_coverage='replace CMakeLists.txt "add_static_analysis(" "include(coverage)
add_coverage_target(TESTS kit_test TARGETS kit kit_test SOURCE_DIRS src)
add_static_analysis("'
spare='printf "%s\n" "int spare(int value);" "int spare(int value) {" "    value += 1;" \
    "    value += 2;" "    return value;" "}" > src/spare.c'
# covered <name> <expected> <policies> <change> <patterns...>
covered() {
    local kind=full name=$1 expected=$2 text=$3 change=$4
    shift 4
    check "coverage: $name" "$expected" "-DENABLE_COVERAGE=ON" \
        "include_policies && policies $text && $add_coverage && $change" "$@"
}
enough() { echo "'behaviour_policy(GLOBAL MIN_COVERAGE $1)'"; }
of_project="coverage of the project is 55.5% (5 of 9 lines)"

covered "above the numbers" pass "$(enough '55 WARN 40 FAIL')" "$spare" "No findings"
covered "all of it" pass "$(enough '100 FAIL')" "true" "No findings"
covered "between the numbers" findings "$(enough '80 WARN 50 FAIL')" "$spare" \
    "CMakeLists.txt: warning: $of_project, under 80% [min-coverage]" \
    "Lines not run: src/spare.c: 4 of 4" "build/Testing/coverage/index.html" \
    "Why: what no test runs, no one has seen working" \
    "Instead: Test the lines that are listed in the coverage report" \
    "To keep it, add this to conf/behaviour_accepted.txt, with the reason: min-coverage | GLOBAL | <why it is right here> | *" \
    "1 finding."
covered "below the numbers" findings "$(enough '80 WARN 60 FAIL')" "$spare" \
    "CMakeLists.txt: error: $of_project, under 60% [min-coverage]" "!To keep it"
covered "a note" pass "$(enough '80 INFO')" "$spare" "1 note" "No findings"
covered "a path with a number of its own" findings \
    "$(enough '90 FAIL') 'behaviour_policy(PATHS src/spare.c MIN_COVERAGE 50 FAIL BECAUSE \"new\")'" \
    "$spare" \
    "coverage of src/spare.c is 0.0% (0 of 4 lines), under 50% [min-coverage]" \
    "1 finding." "!coverage of the project"
covered "a path that is left out" pass \
    "$(enough '90 FAIL') 'behaviour_policy(PATHS src/spare.c MIN_COVERAGE OFF BECAUSE \"new\")'" \
    "$spare" "No findings"
covered "the policy's own words" findings \
    "'behaviour_policy(PATHS src/* MIN_COVERAGE 80 FAIL BECAUSE \"it flies\" INSTEAD \"Test it\")'" \
    "$spare" "coverage of src/* is 55.5%" "Why: it flies Instead: Test it"
covered "accepted" pass "$(enough '80 WARN')" \
    "$spare && accept 'min-coverage | GLOBAL | it is new | *'" "No findings"
covered "the history's report, without subsystems" pass "$(enough '50 FAIL')" \
    'afterwards() { cat build/Testing/coverage/summary.json; }' '"filename": "src/scale.c"'
covered "a path that isn't in the report" findings \
    "'behaviour_policy(PATHS test/* MIN_COVERAGE 50 WARN)'" "true" \
    "CMakeLists.txt: warning: coverage of test/* can't be measured: none of its files are in the report [min-coverage]" \
    "SOURCE_DIRS" "TARGETS"
covered "with a test that fails" findings "$preset $(enough '80 FAIL')" "$fails" \
    "$failed" \
    "coverage of the project can't be measured: the coverage target failed [min-coverage]" \
    "2 findings." "!could not finish"
covered "a warning at FAIL that stops the build" findings \
    "$(enough '80 FAIL') 'behaviour_policy(GLOBAL CHECK -Wunused-variable FAIL)'" "$unused_in_c" \
    "src/scale.c:10: error: unused variable 'half'" \
    "coverage of the project can't be measured: the coverage target failed [min-coverage]" \
    "!could not finish"
# Counts of an earlier run must not hide that a test no longer calls a function.
calls='replace test/kit_test.cpp "int main() {" "extern \"C\" int spare(int value);

int main() {" && replace test/kit_test.cpp "scales && labels" "scales && labels && spare(1) == 4"'
covered "not the counts of an earlier run" findings "$(enough '80 FAIL')" \
    "$spare && cp test/kit_test.cpp without && $calls && "'run_check() {
        cmake/check full --all | grep -q "No findings" || return 2
        cp without test/kit_test.cpp
        cmake/check full --all
    }' "$of_project, under 80%"
covered "nothing asks for it" pass "$(enough 'OFF')" \
    "$spare && $show_commands" "No findings"

quick "no coverage" pass \
    "include_policies && policies $(enough '80 FAIL') && $add_coverage && $spare" "No findings"
tested "coverage that is turned off" findings "$(enough '80 WARN 60 FAIL')" "$add_coverage" \
    "CMakeLists.txt: error: coverage of the project can't be measured: coverage is turned off [min-coverage]" \
    "To turn it on: configure with -DENABLE_COVERAGE=ON" "1 finding."
tested "coverage without a target" findings "$(enough '80 WARN')" "true" \
    "CMakeLists.txt: warning: coverage of the project can't be measured: add_coverage_target() is never called [min-coverage]" \
    "To turn it on: call add_coverage_target()"
with_subsystem_coverage='replace CMakeLists.txt "SOURCE_DIRS src)" "SOURCE_DIRS src wire audio)" &&
    replace CMakeLists.txt "TARGETS kit kit_test SOURCE" "TARGETS kit kit_test wire audio SOURCE"'
covered "a subsystem" findings \
    "'behaviour_policy(SUBSYSTEM wire MIN_COVERAGE 80 FAIL)'" \
    "$subsystems && $with_subsystem_coverage" \
    "coverage of subsystem wire is 0.0%" "wire/src/wire.c:" "1 finding."
covered "a group" findings "'behaviour_policy(GROUP sound MIN_COVERAGE 80 WARN)'" \
    "$subsystems && $with_subsystem_coverage" \
    "coverage of group sound is 0.0%" "min-coverage | GROUP sound | <why" "1 finding."

finish
