#!/usr/bin/env bash
# Copies the behaviour fixture, breaks one thing in each copy, and checks what
# `check quick` and `check full` say about it.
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

finish
