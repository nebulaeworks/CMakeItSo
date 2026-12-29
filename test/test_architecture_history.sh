#!/usr/bin/env bash
# Takes copies of the architecture fixture through commits, pushes and clones, to
# check the accepted warnings, the hooks and the metrics history.
#
# usage: test/test_architecture_history.sh [<part of a scenario's name>]
#
# Everything happens in a temporary directory, with a repository in it as the
# remote. The scenarios run at the same time.
set -uo pipefail

test_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
module_dir=${test_dir%/*}
only=${1:-}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$work/gitconfig"
printf '%s\n' '[user]' 'name = Test' 'email = test@example.com' \
    '[init]' 'defaultBranch = main' '[protocol "file"]' 'allow = always' > "$work/gitconfig"
closing="DO NOT IGNORE WARNINGS: Either fix or suppress them but YOU MUST JUSTIFY YOUR CHOICE"

# CMake only looks at the compilers once.
mkdir "$work/empty"
printf '%s\n' 'cmake_minimum_required(VERSION 3.24)' 'project(empty C CXX)' \
    > "$work/empty/CMakeLists.txt"
cmake -G Ninja -S "$work/empty" -B "$work/compilers" > "$work/compilers.log" 2>&1

# ---- What the scenarios use --------------------------------------------------

fail() {
    echo "line ${BASH_LINENO[1]}: $1"
    echo "--- the last output:"
    cat "$dir/output"
    exit 1
}
# Runs a command that has to succeed, or fail, and keeps its output.
ok() { "$@" > "$dir/output" 2>&1 || fail "failed ($?): $*"; }
no() { ! "$@" > "$dir/output" 2>&1 || fail "should have failed: $*"; }
# Checks the output of the last one.
prints() { grep -qF -- "$1" "$dir/output" || fail "should print: $1"; }
silent() { ! grep -qF -- "$1" "$dir/output" || fail "should not print: $1"; }
closes() { [[ $(grep -v '^error: ' "$dir/output" | tail -1) == "$closing" ]] || fail "the closing message isn't last"; }
same() { [[ $1 == "$2" ]] || fail "should be the same: '$1' and '$2'"; }

replace() {
    grep -qF -- "$2" "$1" || fail "the change doesn't apply: $2"
    local text
    text=$(< "$1")
    printf '%s\n' "${text/"$2"/"$3"}" > "$1"
}
policy() { printf '%s\n' "$1" >> architecture_policies.cmake; }
accept() { mkdir -p conf && printf '%s\n' "$1" >> conf/architecture_accepted.txt; }
configure() {
    mkdir -p build/CMakeFiles
    cp -r "$work/compilers"/CMakeFiles/[0-9]* build/CMakeFiles/
    cmake -G Ninja -S . -B build "$@"
}
check() { cmake/check architecture "$@"; }
commit() { git add -A && git commit --quiet --message "$@"; }
notes() { git notes --ref=metrics show "${1:-HEAD}^{tree}" 2> /dev/null; }

# A project with the hooks and an empty remote, before its first commit. The modules
# are in a submodule, as they usually are.
project() {
    git init --quiet --bare "$dir/remote.git"
    git init --quiet "$dir/modules"
    cp -r "$module_dir"/*.cmake "$module_dir/check" "$module_dir/hooks" \
        "$module_dir/architecture" "$module_dir/behaviour" "$module_dir/staticAnalysis" \
        "$module_dir/common" "$dir/modules/"
    git -C "$dir/modules" add -A
    git -C "$dir/modules" commit --quiet --message modules
    git init --quiet "$dir/the project"
    cd "$dir/the project" || exit 1
    cp -r "$test_dir/fixtures/architecture/." .
    git submodule --quiet add "$dir/modules" cmake
    git remote add origin "$dir/remote.git"
    echo /build > .gitignore
    replace CMakeLists.txt '${CMAKEITSO_DIR}' '${CMAKE_CURRENT_SOURCE_DIR}/cmake'
    replace CMakeLists.txt 'include(architecture)' $'include(architecture)\ninclude(gitHooks)'
    printf '%s\n' 'add_git_hooks()' >> CMakeLists.txt
}
# The same with one commit that has been checked, measured and pushed.
started_project() {
    project
    policy 'arch_policy(GLOBAL NEW_DEPENDENCY WARN)'
    ok configure
    ok commit first
    ok git push origin main
}
add_dependency() {
    replace CMakeLists.txt 'PURPOSE "Sets up one card"' 'PURPOSE "Sets up one card" DEPENDS wire'
    replace CMakeLists.txt $'    DEPENDS audio\n' ''
    replace CMakeLists.txt 'DEPENDS wire' 'DEPENDS wire audio'
}
max_dependencies() { replace architecture_policies.cmake "$1 WARN" "$2 WARN"; }

# ---- Projects without subsystems ---------------------------------------------

# A project with a library and a program, and the hooks, before its first commit.
plain_project() {
    project
    rm -r app audio card panel rates vendor wire
    mkdir -p include/plain src tool
    printf '%s\n' '#pragma once' 'int plain_twice(int x);' > include/plain/plain.h
    printf '%s\n' '#include "plain/plain.h"' 'int plain_twice(int x) { return 2 * x; }' > src/plain.c
    printf '%s\n' '#include "plain/plain.h"' 'int main(void) { return plain_twice(0); }' > tool/main.c
    printf '%s\n' 'cmake_minimum_required(VERSION 3.24)' 'project(plain LANGUAGES C CXX)' \
        'list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")' \
        'include(architecture)' 'include(gitHooks)' \
        'include(${CMAKE_CURRENT_SOURCE_DIR}/architecture_policies.cmake)' \
        'add_library(plain src/plain.c)' 'target_include_directories(plain PUBLIC include)' \
        'add_executable(tool tool/main.c)' 'target_link_libraries(tool PRIVATE plain)' \
        'add_git_hooks()' > CMakeLists.txt
    echo 'arch_preset(recommended)' > architecture_policies.cmake
}
# Adds a function of <lines> lines to the program.
grow() {
    printf '%s\n' 'int helper(int x);' 'int helper(int x) {'
    for ((i = 0; i < $1 - 2; i++)); do echo "    x += $i;"; done
    printf '%s\n' '    return x;' '}'
} >> tool/main.c

scenario_hooks_without_subsystems() {
    plain_project
    ok configure
    ok commit first
    ok git push origin main
    notes | grep -q '^measured tools=' || fail "the note isn't right: $(notes)"
    ok cmake/check history
    cp tool/main.c short.c
    grow 92
    no commit second
    prints "tool/main.c:4: error: helper is 92 lines long, and the limit is 60"
    cp short.c tool/main.c
    grow 55
    no commit second
    prints "max-function-lines | tool:helper | 55 | <why it is right here>"
    accept "max-function-lines | tool:helper | 55 | it is one table"
    ok commit second
    notes | grep -q '^size=tool:helper ' && fail "only subsystems have their sizes noted: $(notes)"
    ok git push origin main
}

scenario_adopting_policies_without_subsystems() {
    plain_project
    grow 92
    mv architecture_policies.cmake policies && : > architecture_policies.cmake
    ok commit before --no-verify
    mv policies architecture_policies.cmake
    ok configure
    no check
    prints "no earlier commit has subsystems or architecture policies"
    prints "check architecture --start"
    ok check --start
    prints "Now known, and only reported again if they get worse: 1 errors, 0 warnings"
    ok commit policies
    ok git push origin main
    ok cmake --build build
    silent "helper is"
    sed -i 's/    return x;/    x++;\n&/' tool/main.c
    no check
    prints "helper is 93 lines long"
}

# ---- Accepted warnings -------------------------------------------------------

scenario_accepting_a_warning() {
    project
    max_dependencies 3 1
    ok configure
    prints "card depends on 2 others, and the limit is 1"
    prints "max-dependencies | card | 2 | <why it is right here>"
    no check
    prints "To keep it, add this to conf/architecture_accepted.txt, with the reason:"
    prints "Architecture warnings: 1, notes: 0"
    closes

    accept "max-dependencies | card | 2 | <why it is right here>"
    no check
    prints "conf/architecture_accepted.txt:1: error: this has to be"
    accept "max-dependencies | card | 2 |"
    no check
    prints "conf/architecture_accepted.txt:2: error: this has to be"

    printf '%s\n' "# About the card" "" "max-dependencies | card | 2 | it brings the others together" \
        > conf/architecture_accepted.txt
    ok check
    prints "Architecture warnings: 0, notes: 0, accepted: 1"
    silent "the limit is"
    ok cmake --build build
    silent "$closing"

    # It covers fewer, but not more.
    sed -i 's/| 2 |/| 3 |/' conf/architecture_accepted.txt
    ok check
    sed -i 's/| 3 |/| 1 |/' conf/architecture_accepted.txt
    no check
    prints "card depends on 2 others"
}

scenario_a_line_that_covers_nothing() {
    project
    accept "max-dependencies | card | 3 | it used to be true"
    ok configure
    no check
    prints "conf/architecture_accepted.txt:1: warning: this line no longer covers anything [accepted]"
    closes
}

scenario_errors_cannot_be_accepted() {
    project
    printf '%s\n' '#include "kit/wire.h"' | cat - card/src/card.c > new && mv new card/src/card.c
    accept "undeclared-dependency | card | wire | we are in a hurry"
    ok configure
    no check
    prints "card/src/card.c:1: error: card uses wire, which is not in its DEPENDS"
    prints "Architecture errors: 1"
}

scenario_accepting_a_warning_from_the_build() {
    project
    printf '%s\n' '#include "kit/wire.h"' | cat - card/src/card.c > new && mv new card/src/card.c
    policy 'arch_policy(GLOBAL UNDECLARED_DEPENDENCY WARN BECAUSE test)'
    ok configure -DARCHITECTURE_WARNINGS_AS_ERRORS=ON
    no cmake --build build
    prints "undeclared-dependency | card | wire | <why it is right here>"
    accept "undeclared-dependency | card | wire | the card sends its own frames"
    ok cmake --build build
    # And without the reason, it is an error again although the file is compiled.
    rm conf/architecture_accepted.txt
    no cmake --build build
    prints "card uses wire, which is not in its DEPENDS"
}

scenario_accepting_a_long_function() {
    project
    policy 'arch_policy(GLOBAL MAX_FUNCTION_LINES 5 WARN BECAUSE test)'
    long() { printf '%s\n' 'int audio_long(int x);' 'int audio_long(int x) {'
        for ((i = 0; i < $1; i++)); do echo '    x++;'; done
        printf '%s\n' '    return x;' '}'; }
    cp audio/src/audio.c short.c
    long 4 >> audio/src/audio.c
    ok configure
    no check
    prints "audio_long is 6 lines long, and the limit is 5"
    prints "max-function-lines | audio:audio_long | 6 | <why it is right here>"
    accept "max-function-lines | audio:audio_long | 6 | it is one table"
    ok commit first
    ok git push origin main
    notes | grep -q '^size=audio longest=6 complexity=0 tools=clang-tidy-[0-9]' ||
        fail "the note isn't right: $(notes)"
    ok cmake/check history
    prints "longest"
    ok cmake/check history --csv
    prints ",audio,longest-function,6"
    # Adding to it is a new warning, and it stays one until it is as short again.
    { cat short.c && long 5; } > audio/src/audio.c
    no commit second
    prints "audio_long is 7 lines long"
    { cat short.c && long 3; } > audio/src/audio.c
    no check
    prints "this line no longer covers anything"
    rm conf/architecture_accepted.txt
    ok commit second
}

# ---- Changes -----------------------------------------------------------------

scenario_a_new_dependency() {
    started_project
    ok check
    notes | grep -q '^subsystem=card lines=[0-9]* public-headers=1 uses=audio,rates,vendor used-by=1 tools=' ||
        fail "the note isn't right: $(notes)"
    add_dependency
    ok cmake --build build
    prints "card now depends on wire, which it didn't before [new-dependency]"
    closes
    no check
    prints "new-dependency | card | wire | <why it is right here>"
    no commit second
    prints "Nothing was committed."
    closes
    same "$(git rev-list --count HEAD)" 1

    accept "new-dependency | card | wire | it names the errors of the wire"
    ok commit second
    notes | grep -q 'subsystem=card .* uses=audio,rates,vendor,wire ' || fail "the note isn't right: $(notes)"
    # The reason stays right once the dependency isn't new.
    ok check
    ok git push origin main
    # But not once it is gone.
    replace CMakeLists.txt 'DEPENDS wire audio' 'DEPENDS audio'
    no check
    prints "this line no longer covers anything"
}

scenario_a_new_subsystem() {
    started_project
    policy 'arch_policy(GLOBAL NEW_SUBSYSTEM WARN)'
    mkdir meter && echo 'int meter;' > meter/meter.c
    echo 'add_subsystem(meter PURPOSE "Measures" SOURCES meter/meter.c DEPENDS kit)' >> CMakeLists.txt
    no check
    prints "meter is a new subsystem [new-subsystem]"
    silent "new-dependency"
    prints "Architecture warnings: 1"
    accept "new-subsystem | meter | | it is for the front panel"
    ok check
}

offer() { replace audio/include/kit/audio.h 'int audio_mix(int left, int right);' "int audio_mix(int left, int right);
$1"; }

scenario_more_functions() {
    project
    policy 'arch_policy(GLOBAL API_GROWTH WARN)'
    ok configure
    ok commit first
    ok git push origin main
    notes | grep -q '^api=audio functions=1 tools=ctags-[0-9]' || fail "the note isn't right: $(notes)"
    offer 'static inline int audio_twice(int x) { return 2 * x; }'
    no check
    prints "audio now offers 2 functions, up from 1"
    prints "api-growth | audio | 2 | <why it is right here>"
    silent "card now offers"
    closes
    no commit second
    accept "api-growth | audio | 2 | the panel needs both"
    ok commit second
    ok git push origin main
    # The reason stays as long as there are as many.
    ok check
    silent "no longer covers"
    # One more than the reason is for.
    offer 'static inline int audio_half(int x) { return x / 2; }'
    no check
    prints "audio now offers 3 functions, up from 2"
    git checkout --quiet audio
    ok check
    # Fewer are always fine, and nobody has to change the accepted number for that.
    replace audio/include/kit/audio.h 'static inline int audio_twice(int x) { return 2 * x; }' ''
    ok check
    silent "now offers"
    ok commit third
    ok cmake/check history audio
    prints "functions"
}

scenario_more_functions_since_an_earlier_commit() {
    project
    # Nobody has measured this one.
    policy 'arch_policy(GLOBAL API_GROWTH WARN)'
    ok git -c core.hooksPath=/dev/null commit --quiet --allow-empty --message nothing
    ok commit first
    ok git push origin main
    offer 'static inline int audio_twice(int x) { return 2 * x; }'
    ok configure
    no check
    prints "audio now offers 2 functions, up from 1"
}

scenario_functions_without_ctags() {
    project
    policy 'arch_policy(GLOBAL NEW_DEPENDENCY WARN)
arch_policy(GLOBAL MAX_CLASS_LINES OFF BECAUSE test)
arch_policy(GLOBAL MAX_CLASS_METHODS OFF BECAUSE test)
arch_policy(GLOBAL MAX_CLASS_FIELDS OFF BECAUSE test)
arch_policy(GLOBAL MAX_INHERITANCE_DEPTH OFF BECAUSE test)'
    ok configure -DCTAGS_EXECUTABLE=/bin/true
    ok commit first
    ok git push origin main
    notes | grep -q '^api=' && fail "there is nothing to count them with: $(notes)"
    ok cmake/check history
    prints "functions"
    # These can't be compared with a commit that has no numbers.
    policy 'arch_policy(GLOBAL API_GROWTH WARN)'
    offer 'static inline int audio_twice(int x) { return 2 * x; }'
    ok cmake -B build -U CTAGS_EXECUTABLE
    ok check
    silent "now offers"
}

scenario_accepting_what_is_not_used() {
    project
    policy 'arch_policy(GLOBAL UNUSED_API WARN)
arch_policy(GLOBAL HIDDEN_STATE WARN)
arch_policy(GLOBAL CALL_WITHOUT_HEADER WARN BECAUSE test)'
    offer 'int audio_spare(void);'
    printf '%s\n' 'int audio_spare(void) { static int calls; return ++calls; }' >> audio/src/audio.c
    printf '%s\n' 'int wire_secret(void) { return 1; }' >> wire/src/wire.c
    printf '%s\n' 'int wire_secret(void); int card_sneak(void) { return wire_secret(); }' >> card/src/card.c
    ok configure
    no check
    prints "nothing in the project uses audio_spare outside audio"
    prints "audio keeps calls between calls"
    prints "card uses wire_secret from wire, but declares it itself"
    prints "Architecture warnings: 3"
    closes
    accept "unused-api | audio | audio_spare | the next release needs it"
    accept "hidden-state | audio | calls | there is one mixer"
    accept "call-without-header | card | wire_secret | wire is being replaced"
    ok check
    prints "Architecture warnings: 0, notes: 0, accepted: 3"

    # What uses it can come and go, also in a file that Git doesn't know yet.
    printf '%s\n' '#include "kit/audio.h"' 'int again() { return audio_spare(); }' > app/again.cpp
    no check
    prints "conf/architecture_accepted.txt:1: warning: this line no longer covers anything"
    printf '%s\n' '#include "kit/audio.h"' 'int again() { return 1; }' > app/again.cpp
    ok check
    rm app/again.cpp
    ok check

    # Each line goes when what it covers does, also with a whole file.
    replace card/src/card.c 'int wire_secret(void); int card_sneak(void) { return wire_secret(); }' ''
    printf '%s\n' 'int audio_unused_here(void) { return 1; }' > audio/src/more.c
    printf '%s\n' 'int calls = 0; int* more(void) { static int others; return &others; }' >> audio/src/more.c
    replace CMakeLists.txt 'SOURCES audio/src/audio.c' 'SOURCES audio/src/audio.c audio/src/more.c'
    no check
    prints "conf/architecture_accepted.txt:3: warning: this line no longer covers anything"
    prints "audio keeps others between calls"
    replace CMakeLists.txt ' audio/src/more.c' ''
    rm audio/src/more.c
    no check
    silent "others"
    prints "Architecture warnings: 1"
}

scenario_a_change_that_is_an_error() {
    started_project
    replace architecture_policies.cmake 'NEW_DEPENDENCY WARN' 'NEW_DEPENDENCY FAIL'
    add_dependency
    no cmake --build build
    prints "error: card now depends on wire"
    no check
    prints "Architecture errors: 1"
}

scenario_a_commit_without_the_hooks() {
    started_project
    add_dependency
    ok commit second --no-verify
    # It isn't measured, so the warning is still there for the push.
    no check
    prints "card now depends on wire"
    no git push origin main
    prints "Nothing was pushed."
    closes
    same "$(git -C "$dir/remote.git" rev-list --count main)" 1
}

# ---- Starting a history ------------------------------------------------------

scenario_an_earlier_commit_is_built() {
    project
    max_dependencies 3 1
    policy 'arch_policy(GLOBAL NEW_DEPENDENCY WARN)'
    ok commit first --no-verify
    ok configure
    prints "card depends on 2 others"
    ok check
    grep -q "this builds .* (first) once" build/architecture/log.txt || fail "it wasn't built"
    prints "older than the history: 1"
    notes | grep -q '^known rule=max-dependencies subject=card value=2$' || fail "the note isn't right: $(notes)"

    # Nothing is left behind, and the clone's settings are as they were.
    same "$(git worktree list | wc -l)" 1
    same "$(git -C cmake worktree list | wc -l)" 1
    same "$(git config core.hooksPath)" cmake/hooks
    same "$(git status --short)" ""
    same "$(ls build/architecture/earlier | tr '\n' ' ')" "build cache.cmake log.txt "

    # Only something new or worse is shown from now on.
    ok cmake --build build
    silent "warning"
    add_dependency
    no check
    prints "card depends on 3 others, and the limit is 1"
    prints "card now depends on wire"
}

scenario_commits_that_are_not_pushed_are_new() {
    project
    policy 'arch_policy(GLOBAL NEW_DEPENDENCY WARN)'
    ok commit first --no-verify
    ok git push --no-verify origin main
    add_dependency
    ok commit second --no-verify
    ok configure
    no check
    prints "card now depends on wire"
}

scenario_an_earlier_commit_that_cannot_be_built() {
    project
    max_dependencies 3 1
    policy 'arch_policy(GLOBAL NEW_DEPENDENCY WARN)'
    echo 'broken' >> audio/src/audio.c
    ok commit first --no-verify
    git show HEAD:audio/src/audio.c | grep -v broken > audio/src/audio.c
    ok configure
    no check
    prints "Nothing to compare with"
    prints "(first) couldn't be built"
    prints "card depends on 2 others"
    prints "audio now depends on wire"
    same "$(git worktree list | wc -l)" 1
    ok check --start
    ok check
}

scenario_adopting_policies() {
    git init --quiet --bare "$dir/remote.git"
    project
    mkdir "$dir/later" && mv CMakeLists.txt "$dir/later/"
    echo 'project(before)' > CMakeLists.txt
    ok commit before --no-verify
    mv "$dir/later/CMakeLists.txt" .
    max_dependencies 3 1
    ok configure
    no commit policies
    prints "no earlier commit has subsystems or architecture policies"
    prints "check architecture --start"
    closes
    ok check --start
    prints "Now known, and only reported again if they get worse: 0 errors, 1 warnings"
    ok commit policies
    notes | grep -q '^known rule=max-dependencies' || fail "the note isn't right: $(notes)"
    no check --start
    prints "There already is a history"
}

long_function() {
    printf '%s\n' "int $1(int x);" "int $1(int x) {"
    for ((i = 0; i < $2 - 2; i++)); do echo '    x++;'; done
    printf '%s\n' '    return x;' '}'
}

# Limits that old code exceeds can be left for later, although they are errors.
scenario_starting_with_errors_about_limits() {
    project
    mkdir "$dir/later" && mv CMakeLists.txt "$dir/later/"
    echo 'project(before)' > CMakeLists.txt
    cp audio/src/audio.c "$dir/audio.c"
    long_function audio_long 72 >> audio/src/audio.c
    ok commit before --no-verify
    mv "$dir/later/CMakeLists.txt" .
    replace architecture_policies.cmake '3 WARN' '1 FAIL'
    no configure
    prints "card depends on 2 others, and the limit is 1"
    ok check --start
    prints "Now known, and only reported again if they get worse: 2 errors, 0 warnings"
    ok commit policies
    notes | grep -q '^known rule=max-function-lines subject=audio:audio_long value=72' ||
        fail "the note isn't right: $(notes)"
    ok configure
    ok cmake --build build
    silent "audio_long is"
    ok check
    prints "older than the history: 2"
    silent "audio_long is"
    echo 'int card_more;' >> card/src/card.c
    ok commit "something else"
    notes | grep -q 'max-function-lines' || fail "it is no longer known: $(notes)"

    # Worse is an error again, and so is another one.
    { cat "$dir/audio.c" && long_function audio_long 73; } > audio/src/audio.c
    no cmake --build build
    prints "audio_long is 73 lines long, and the limit is 60"
    no commit longer
    prints "audio_long is 73 lines long, and the limit is 60"
    { cat "$dir/audio.c" && long_function audio_long 70 && long_function audio_new 61; } > audio/src/audio.c
    no commit another
    prints "audio_new is 61 lines long"
    silent "audio_long is"
    # Once it is shorter, it has to stay so.
    { cat "$dir/audio.c" && long_function audio_long 70; } > audio/src/audio.c
    ok commit shorter
    { cat "$dir/audio.c" && long_function audio_long 72; } > audio/src/audio.c
    no commit "as before"
    prints "audio_long is 72 lines long, and the limit is 60"
}

scenario_starting_with_other_errors() {
    project
    mkdir "$dir/later" && mv CMakeLists.txt "$dir/later/"
    echo 'project(before)' > CMakeLists.txt
    ok commit before --no-verify
    mv "$dir/later/CMakeLists.txt" .
    long_function audio_long 72 >> audio/src/audio.c
    ok configure
    no cmake --build build
    prints "audio_long is 72 lines long"
    prints "To leave the limits that older code exceeds for later, run once: check architecture --start"
    printf '%s\n' '#include "kit/wire.h"' | cat - card/src/card.c > new && mv new card/src/card.c
    no check
    prints "That can only leave errors about limits for later"
    no check --start
    prints "card uses wire, which is not in its DEPENDS"
    prints "Only errors about limits can be left for later"
    silent "audio_long is"
    no check
    prints "audio_long is 72 lines long"
}

scenario_an_earlier_commit_with_errors_about_limits() {
    project
    long_function audio_long 72 >> audio/src/audio.c
    ok commit first --no-verify
    ok git push --no-verify origin main
    ok configure
    ok check
    prints "older than the history: 1"
    long_function card_long 61 >> card/src/card.c
    no check
    prints "card_long is 61 lines long"
    silent "audio_long is"
}

# ---- The hooks ---------------------------------------------------------------

scenario_files_that_are_not_committed() {
    started_project
    echo '/* staged */' >> audio/src/audio.c
    git add audio/src/audio.c
    echo '/* not staged */' >> wire/src/wire.c
    ok git commit --message second
    prints "The check includes changes that are not in this commit:"
    prints "This commit isn't added to the metrics history"
    same "$(notes)" ""
    # The next push measures it.
    git checkout --quiet wire/src/wire.c
    ok git push origin main
    notes | grep -q '^subsystem=audio' || fail "the push didn't measure it"
}

# What is wrong in a file with nothing staged is shown, but only stops the push.
scenario_findings_in_files_that_are_not_staged() {
    started_project
    policy 'arch_policy(GLOBAL HIDDEN_STATE WARN)'
    ok commit policies
    local state='(void); int NAME(void) { static int calls; return ++calls; }'
    echo "int wire_calls${state//NAME/wire_calls}" >> wire/src/wire.c
    long_function wire_long 61 >> wire/src/wire.c
    echo '/* staged */' >> audio/src/audio.c
    git add audio/src/audio.c
    ok git commit --quiet --message second
    prints "In files with nothing staged, so these only stop the push:"
    prints "wire keeps calls between calls"
    prints "wire_long is 61 lines long"
    silent "Nothing was committed."
    closes
    no git push origin main
    prints "wire keeps calls between calls"
    prints "Nothing was pushed."

    # Those that are staged still do, and so does the same file once it is.
    echo "int audio_calls${state//NAME/audio_calls}" >> audio/src/audio.c
    git add audio/src/audio.c
    no git commit --message third
    prints "For this commit:"
    prints "audio keeps calls between calls"
    prints "Nothing was committed."
    closes
    git checkout --quiet HEAD audio/src/audio.c
    no git commit --message third wire/src/wire.c
    prints "wire keeps calls between calls"
    silent "In files with nothing staged"

    # These aren't in one source file.
    git checkout --quiet .
    echo '/* staged */' >> audio/src/audio.c
    git add audio/src/audio.c
    max_dependencies 3 1
    no git commit --message third
    prints "card depends on 2 others"
    prints "Nothing was committed."
}

scenario_unstaged_errors_that_hide_the_rest() {
    started_project
    printf '%s\n' '#include "kit/wire.h"' | cat - card/src/card.c > new && mv new card/src/card.c
    echo '/* staged */' >> audio/src/audio.c
    git add audio/src/audio.c
    no git commit --message second
    prints "In files with nothing staged, but the rest can't be checked because of these:"
    prints "card uses wire"
    prints "Nothing was committed."
    git checkout --quiet card/src/card.c
    echo 'broken' >> card/src/card.c
    no git commit --message second
    prints "check-architecture could not finish:"
}

# The static analysis goes by the same rules. This only stands in for it.
scenario_static_analysis_of_files_that_are_not_staged() {
    project
    printf '%s\n' 'file(WRITE "${CMAKE_BINARY_DIR}/static-analysis/quick-results.txt" "")' \
        'add_custom_target(check-quick COMMAND ${CMAKE_COMMAND} -E copy' \
        '    "${CMAKE_SOURCE_DIR}/quick.txt" "${CMAKE_BINARY_DIR}/static-analysis/quick-summary.txt")' \
        >> CMakeLists.txt
    echo '0 0 conf/reviewed.txt' > quick.txt
    ok configure
    ok commit first
    printf '%s\n' '2 0 conf/reviewed.txt' 'wire/src/wire.c:1:2: warning: one [a]' \
        'audio/src/audio.c:3:4: error: two [b]' > quick.txt
    git add quick.txt
    ok git commit --message second
    prints "In files with nothing staged, so these only stop the push:"
    echo '/* staged */' >> audio/src/audio.c
    mkdir -p conf && echo 'wire/src/wire.c | c | int a; | it is right' > conf/reviewed.txt
    git add audio/src/audio.c conf
    no git commit --message third
    prints "For this commit:"
    prints "This commit adds reasons to conf/reviewed.txt:"
    prints "  wire/src/wire.c | c | int a; | it is right"
    same "$(grep -c 'Nothing was committed.' "$dir/output")" 1
    no cmake/check quick
}

scenario_what_is_accepted_at_a_commit() {
    started_project
    max_dependencies 3 1
    accept "# About the card"
    accept "max-dependencies | card | 2 | it brings the others together"
    ok commit second
    prints "This commit adds reasons to conf/architecture_accepted.txt:"
    prints "  max-dependencies | card | 2 | it brings the others together"
    silent "  # About"
    echo '/* more */' >> audio/src/audio.c
    ok commit third
    silent "This commit adds reasons"
}

# Errors come last, and each explanation once for the warnings and once for the errors.
scenario_the_order_of_the_findings() {
    project
    policy 'arch_policy(GLOBAL HIDDEN_STATE WARN)'
    policy 'arch_policy(SUBSYSTEM audio HIDDEN_STATE FAIL)'
    local each
    for each in 1 2 3; do
        echo "int audio_$each(void); int audio_$each(void) { static int kept_$each; return ++kept_$each; }" >> audio/src/audio.c
        echo "int wire_$each(void); int wire_$each(void) { static int kept_$each; return ++kept_$each; }" >> wire/src/wire.c
    done
    ok configure
    no check
    same "$(grep -c 'Why: ' "$dir/output")" 2
    same "$(grep -c 'Do one of these' "$dir/output")" 2
    same "$(grep -c '<why it is right here>' "$dir/output")" 3
    same "$(grep -o ': \(error\|warning\): ' "$dir/output" | uniq -c | tr -s ' \n' ' ')" " 3 : warning: 3 : error: "
    closes
    no cmake --build build
    same "$(grep -c 'Why: ' "$dir/output")" 1

    # With too many, the errors are kept.
    for each in {4..30}; do
        echo "int wire_$each(void); int wire_$each(void) { static int kept_$each; return ++kept_$each; }" >> wire/src/wire.c
    done
    no check
    same "$(grep -c ': error: ' "$dir/output")" 3
    same "$(grep -c ': warning: ' "$dir/output")" 17
    prints "13 more: 13 [hidden-state] (--all lists them)"
    no check --all
    same "$(grep -c ': warning: ' "$dir/output")" 30
}

scenario_libraries_that_are_not_subsystems() {
    project
    mkdir legacy && echo 'int legacy;' > legacy/legacy.c
    echo 'add_library(legacy legacy.c)' > legacy/CMakeLists.txt
    printf '%s\n' 'add_subdirectory(legacy)' 'add_library(old STATIC legacy/legacy.c)' >> CMakeLists.txt
    ok configure
    ok check
    prints "Boundaries aren't checked for these libraries, as they aren't subsystems: old, legacy"
    # Those in a submodule are someone else's.
    git init --quiet legacy
    ok configure
    ok check
    prints "Boundaries aren't checked for these libraries, as they aren't subsystems: old"
    silent "legacy"
}

scenario_a_limit_for_jobs() {
    project
    ok configure
    mkdir "$dir/bin"
    printf '%s\n' '#!/bin/sh' "echo \"\$@\" >> '$dir/calls'" "exec $(command -v cmake) \"\$@\"" > "$dir/bin/cmake"
    chmod +x "$dir/bin/cmake"
    CMAKEITSO_JOBS=3 PATH=$dir/bin:$PATH ok check
    grep -q -- '--parallel 3 ' "$dir/calls" || fail "it wasn't limited: $(< "$dir/calls")"
}

scenario_rewriting_commits() {
    started_project
    echo '/* more */' >> audio/src/audio.c
    ok commit second
    local before
    before=$(notes)
    ok git commit --amend --message "a better title"
    same "$(notes)" "$before"
    ok git checkout --quiet -b other HEAD~1
    echo '/* else */' >> wire/src/wire.c
    ok commit third
    ok git merge --quiet --no-edit main
    same "$(notes)" ""
    ok check
}

scenario_a_merge() {
    started_project
    ok git checkout --quiet -b other
    add_dependency
    accept "new-dependency | card | wire | it names the errors of the wire"
    ok commit second
    ok git checkout --quiet main
    echo '/* more */' >> audio/src/audio.c
    ok commit third
    # What came from one side isn't new, even with its reason gone.
    ok git merge --quiet --no-commit --no-ff other
    git rm --quiet --cached conf/architecture_accepted.txt
    rm conf/architecture_accepted.txt
    ok check
    ok commit merged
    ok check
}

scenario_turned_off() {
    started_project
    ok configure -DARCHITECTURE_ENFORCE=OFF
    echo '/* more */' >> audio/src/audio.c
    no commit second
    prints "The architecture policies are turned off"
    prints "Nothing was committed."
    ok configure -DARCHITECTURE_ENFORCE=ON
    ok commit second
}

scenario_without_the_hooks() {
    started_project
    git config --get-all remote.origin.fetch | grep -q notes || fail "there is no fetch setting"
    ok configure
    same "$(git config --get-all remote.origin.fetch | grep -c notes)" 1
    ok configure -DGIT_HOOKS=OFF
    same "$(git config --get-all remote.origin.fetch)" "+refs/heads/*:refs/remotes/origin/*"
    same "$(git config core.hooksPath)" ""
}

scenario_every_problem_at_once() {
    project
    printf '%s\n' '#include "kit/rates.h"' | cat - audio/src/audio.c > new && mv new audio/src/audio.c
    printf '%s\n' '#include "kit/wire.h"' | cat - card/src/card.c > new && mv new card/src/card.c
    ok configure
    no check
    prints "card/src/card.c:1: error: card uses wire"
    prints "audio/src/audio.c:1: error: audio uses rates"
    prints "Architecture errors: 2"
}

scenario_with_makefiles() {
    project
    policy 'arch_policy(GLOBAL NEW_DEPENDENCY WARN)'
    ok commit first --no-verify
    ok cmake -G "Unix Makefiles" -S . -B build
    ok check
    grep -q "this builds .* (first) once" build/architecture/log.txt || fail "it wasn't built"
    notes | grep -q '^subsystem=card' || fail "there is no note"
    printf '%s\n' '#include "kit/rates.h"' | cat - audio/src/audio.c > new && mv new audio/src/audio.c
    printf '%s\n' '#include "kit/wire.h"' | cat - card/src/card.c > new && mv new card/src/card.c
    no check
    prints "Architecture errors: 2"
}

scenario_code_that_does_not_compile() {
    project
    echo 'broken' >> audio/src/audio.c
    ok configure
    no check
    prints "check-architecture could not finish:"
    prints "audio.c"
    check > /dev/null
    same $? 2
}

scenario_an_error_next_to_a_finding() {
    project
    echo 'broken' >> audio/src/audio.c
    printf '%s\n' '#include "kit/wire.h"' | cat - card/src/card.c > new && mv new card/src/card.c
    ok configure
    no check
    prints "check-architecture could not finish:"
    prints "audio/src/audio.c:"
    prints "card/src/card.c:1: error: card uses wire, which is not in its DEPENDS"
    check > /dev/null
    same $? 2
    no check --start
    prints "check-architecture could not finish:"
}

scenario_who_calls_a_function() {
    project
    policy 'arch_policy(GLOBAL COULD_BE_PRIVATE WARN)'
    echo 'int driver_spare(int x);' >> card/src/driver.h
    cp card/src/driver.c "$dir/old.c"
    { echo 'int driver_spare(int x) { return x; }' && echo 'int driver_twice(void);' &&
        echo 'int driver_twice(void) { return 2 * driver_spare(1); }'; } >> card/src/driver.c
    ok configure
    no check
    prints "other files can call driver_spare, but only its own does"
    # Nothing has to be compiled again for this one.
    echo 'int main(void) { return driver_spare(0); }' > app/test.c
    ok check
    rm app/test.c
    no check
    prints "other files can call driver_spare, but only its own does"
    # Now nobody can tell.
    cp card/src/driver.c "$dir/new.c"
    echo 'broken' >> card/src/driver.c
    no check
    prints "check-architecture could not finish:"
    silent "other files can call driver_spare"
    cp "$dir/new.c" card/src/driver.c
    accept "could-be-private | card | driver_spare | the next driver needs it"
    ok check
    prints "accepted: 1"
    cp "$dir/old.c" card/src/driver.c
    no check
    prints "this line no longer covers anything"
}

# What was found in code that has changed since then may no longer be true.
scenario_findings_that_are_out_of_date() {
    project
    policy 'arch_policy(GLOBAL MAX_FUNCTION_LINES 5 WARN BECAUSE test)'
    policy 'arch_policy(GLOBAL HIDDEN_STATE WARN)'
    { echo 'int audio_long(int x);' && echo 'int audio_long(int x) {'
        for ((i = 0; i < 9; i++)); do echo '    x++;'; done
        echo '    return x;' && echo '}'; } > long.c
    cp audio/src/audio.c short.c
    cat long.c >> audio/src/audio.c
    sed 's/audio_long/card_long/' long.c >> card/src/card.c
    echo 'int card_calls(void); int card_calls(void) { static int calls; return ++calls; }' >> card/src/card.c
    ok configure
    no check
    prints "audio_long is 11 lines long"
    prints "card_long is 11 lines long"
    prints "[hidden-state]"
    { cat short.c && echo 'broken'; } > audio/src/audio.c
    no check
    prints "check-architecture could not finish:"
    silent "audio_long is"
    # This one is about a file that is still the same.
    prints "card_long is 11 lines long"
    prints "[hidden-state]"
    prints "Not checked again, as the build stopped:"
    cp short.c audio/src/audio.c
    no check
    prints "card_long is 11 lines long"
    silent "Not checked again"
}

scenario_a_mistake_in_a_policy() {
    project
    echo 'int audio_state;' >> audio/src/audio.c
    policy 'arch_policy(GLOBAL WRITABLE_GLOBAL FAIL)'
    ok configure
    no check
    prints "[writable-global]"
    policy 'arch_policy(SUBSYSTEM audio WRITABLE_GLOBAL OFF)'
    no check
    prints "so it needs BECAUSE"
    silent "[writable-global]"
    check > /dev/null
    same $? 2
}

scenario_a_policy_that_stops_configuring() {
    project
    echo 'int audio_state;' >> audio/src/audio.c
    policy 'arch_policy(GLOBAL WRITABLE_GLOBAL FAIL)'
    ok configure
    no check
    policy 'arch_policy(GROUP middle MAY_NOT_USE wire FAIL)'
    no check
    prints "audio depends on wire, but middle may not use wire"
    prints "Nothing else was checked, as configuring stopped"
    silent "[writable-global]"
    silent "could not finish"
}

# A copy brings along where the original is built.
scenario_a_copied_repository() {
    project
    ok configure
    ok commit first
    cp -r "$dir/the project" "$dir/copy"
    cd "$dir/copy" || exit 1
    rm -r build
    no check
    prints "/copy/build is not configured"
    ok configure
    same "$(cat .git/cmakeitso-build-dir)" "$dir/copy/build"
    printf '%s\n' '#include "kit/wire.h"' | cat - card/src/card.c > new && mv new card/src/card.c
    no commit second
    prints "card uses wire, which is not in its DEPENDS"
}

# ---- Sharing -----------------------------------------------------------------

clone() {
    git clone --quiet --recurse-submodules "$dir/remote.git" "$dir/$1" 2> /dev/null
    cd "$dir/$1" || exit 1
    ok configure
}

scenario_sharing() {
    started_project
    git -C "$dir/remote.git" show-ref --quiet refs/notes/metrics || fail "the notes weren't pushed"
    clone theirs
    # It has the history right away, so nothing has to be built.
    ok check
    silent "no history"
    add_dependency
    no check
    prints "card now depends on wire"
    git checkout --quiet .
    echo '/* theirs */' >> audio/src/audio.c
    ok commit theirs
    ok git push origin main

    # Both have notes that the other one doesn't.
    cd "$dir/the project" || exit 1
    ok git checkout --quiet -b other
    echo '/* ours */' >> wire/src/wire.c
    ok commit ours
    ok git push origin other
    same "$(git -C "$dir/remote.git" notes --ref=metrics list | wc -l)" 3
    ok git fetch --quiet origin main:main
    same "$(notes main | grep -c '^subsystem')" 5

    cd "$dir/theirs" || exit 1
    ok git fetch
    ok cmake/check history
    prints "theirs"
}

# What docs/architecture.md says to run there.
scenario_a_build_server() {
    started_project
    git checkout --quiet -b work
    add_dependency
    ok git commit --quiet --all --no-verify --message work
    ok git push --quiet --no-verify origin work
    ok git clone --quiet --recurse-submodules --branch work "$dir/remote.git" "$dir/server"
    cd "$dir/server" || exit 1
    ok cmake -S . -B build
    no cmake/check architecture -B build
    prints "card now depends on wire"
    silent "no history"

    cd "$dir/the project" || exit 1
    accept "new-dependency | card | wire | it needs the format"
    ok git add -A
    ok git commit --quiet --message accepted
    ok git push --quiet origin work
    cd "$dir/server" || exit 1
    ok git pull --quiet
    ok cmake/check architecture -B build
    silent "card now depends on wire"
}

scenario_notes_that_are_refused() {
    started_project
    printf '%s\n' '#!/bin/sh' 'case $1 in refs/notes/*) exit 1 ;; esac' > "$dir/remote.git/hooks/update"
    chmod +x "$dir/remote.git/hooks/update"
    echo '/* more */' >> audio/src/audio.c
    ok commit second
    ok git push origin main
    prints "The metrics history couldn't be shared with origin. The next push tries again."
    same "$(git -C "$dir/remote.git" rev-parse main)" "$(git rev-parse HEAD)"
    rm "$dir/remote.git/hooks/update"
    ok git push origin main:again
    same "$(git -C "$dir/remote.git" notes --ref=metrics list | wc -l)" 2
}

scenario_someone_else_pushes_first() {
    started_project
    clone theirs
    echo '/* theirs */' >> audio/src/audio.c
    ok commit theirs
    # Their notes arrive between our fetch and our push, once.
    ok git push --no-verify "$dir/remote.git" refs/notes/metrics:refs/heads/waiting
    printf '%s\n' '#!/bin/sh' 'case $1 in refs/notes/*) ;; *) exit 0 ;; esac' \
        'git show-ref --verify --quiet refs/heads/waiting || exit 0' \
        'unset GIT_QUARANTINE_PATH' \
        'git update-ref refs/notes/metrics refs/heads/waiting && git update-ref -d refs/heads/waiting' \
        'touch got-in-between' 'exit 1' > "$dir/remote.git/hooks/update"
    chmod +x "$dir/remote.git/hooks/update"
    cd "$dir/the project" || exit 1
    echo '/* ours */' >> wire/src/wire.c
    ok commit ours
    ok git push origin main
    silent "couldn't be shared"
    [[ -f $dir/remote.git/got-in-between ]] || fail "nothing got in between"
    same "$(git -C "$dir/remote.git" notes --ref=metrics list | wc -l)" 3
}

scenario_hooks_of_its_own() {
    project
    printf '%s\n' '#!/bin/sh' 'touch "$(git rev-parse --git-dir)/own-hook-ran"' > .git/hooks/pre-commit
    chmod +x .git/hooks/pre-commit
    ok configure
    prints "Git hooks not set up, as there are some in"
    same "$(git config core.hooksPath)" ""
    same "$(git config --get-all remote.origin.fetch)" "+refs/heads/*:refs/remotes/origin/*"
    ok commit first
    [[ -f .git/own-hook-ran ]] || fail "its own hook didn't run"
    # The check still works without them.
    ok check
}

scenario_a_remote_that_is_not_there() {
    project
    git remote set-url origin "$dir/nowhere.git"
    ok configure
    prints "Fetching it from origin failed"
    ok commit first
}

# ---- The project's own checks ------------------------------------------------

scenario_a_script() {
    project
    printf '%s\n' '#!/bin/sh' 'cat findings.txt' '[ ! -f broken ]' > names.sh
    chmod +x names.sh
    : > findings.txt
    echo 'arch_script(names COMMAND ./names.sh DEPENDS names.sh findings.txt)' >> CMakeLists.txt
    ok configure
    ok cmake --build build
    printf '%s\n' 'Checking...' 'audio/src/audio.c:3: warning: mix is too short a name [names]' \
        '  Say what it mixes.' 'wire/src/wire.c:1: note: that is fine [names]' > findings.txt
    ok cmake --build build
    prints "audio/src/audio.c:3: warning: mix is too short a name [names]"
    prints "Say what it mixes."
    prints "names | audio/src/audio.c | mix is too short a name | <why it is right here>"
    prints "Architecture warnings: 1, notes: 1"
    closes
    accept "names | audio/src/audio.c | mix is too short a name | everyone calls it that"
    ok check
    prints "accepted: 1"

    echo 'wire/src/wire.c:1: error: that is wrong [names]' > findings.txt
    no cmake --build build
    prints "wire/src/wire.c:1: error: that is wrong [names]"
    no cmake --build build
    prints "wire/src/wire.c:1: error: that is wrong [names]"
    no check
    prints "Architecture errors: 1"

    echo 'it is broken' > findings.txt
    touch broken
    no check
    prints "The check names failed (1):"
    prints "it is broken"
}

# ---- Looking at the history --------------------------------------------------

scenario_looking_at_the_history() {
    started_project
    ok cmake/check history
    prints "date        commit"
    echo 'int more;' >> audio/src/audio.c
    ok commit second
    echo 'int again;' >> audio/src/audio.c
    ok commit third --no-verify
    echo 'int last;' >> audio/src/audio.c
    ok commit fourth --no-verify
    ok cmake/check history
    prints "  second"
    silent "  third"
    ok cmake/check history --fill
    prints "Measuring"
    prints "  third"
    prints "  fourth"
    same "$(git worktree list | wc -l)" 1
    same "$(git -C cmake worktree list | wc -l)" 1
    ok cmake/check history audio
    prints "used by"
    same "$(awk 'NR > 1 { print $3 }' "$dir/output" | tr '\n' ' ' | awk '{ print $1 - $4 }')" 3
    ok cmake/check history --csv
    prints "date,commit,subsystem,metric,value"
    prints ",audio,uses,1"
    no cmake/check history nothing
    prints "There is no subsystem called nothing. There are: card, audio, wire, rates, panel"
}

scenario_filling_does_not_hide_warnings() {
    started_project
    max_dependencies 3 1
    ok commit second --no-verify
    no check
    ok cmake/check history --fill 5
    same "$(notes | grep -c '^subsystem')" 5
    same "$(notes | grep -c '^known')" 0
    no check
    prints "card depends on 2 others"
}

scenario_coverage() {
    command -v gcovr > /dev/null || { echo "gcovr isn't installed"; exit 0; }
    project
    replace CMakeLists.txt 'include(gitHooks)' $'include(gitHooks)\ninclude(coverage)'
    printf '%s\n' 'enable_testing()' \
        'add_coverage_target(TESTS app TARGETS kit audio card wire app SOURCE_DIRS audio card wire' \
        '    DEFAULT_ON_BUILD_TYPES Debug)' >> CMakeLists.txt
    ok configure -DCMAKE_BUILD_TYPE=Debug
    ok commit first
    ok cmake --build build --target coverage
    notes | grep -qE '^coverage lines=[0-9.]+ branches=[0-9.]+ tools=gcovr-[0-9.]+$' || fail "the note isn't right: $(notes)"
    same "$(notes | grep -c '^subsystem')" 5
    ok cmake --build build --target coverage
    same "$(notes | grep -c '^coverage')" 1
    ok cmake/check history
    prints "%"
    # It stays when the commit is measured again.
    ok git commit --amend --message other
    same "$(notes | grep -c '^coverage')" 1
    echo '/* more */' >> audio/src/audio.c
    ok cmake --build build --target coverage
    prints "The coverage isn't added to the history"
}

# ---- Running them ------------------------------------------------------------

names=()
for scenario in $(declare -F | sed -n 's/^declare -f scenario_//p'); do
    [[ $scenario == *"${only// /_}"* ]] || continue
    while (($(jobs -rp | wc -l) * 2 >= $(getconf _NPROCESSORS_ONLN))); do wait -n; done
    names+=("$scenario")
    mkdir "$work/$scenario"
    (
        dir=$work/$scenario
        "scenario_$scenario" > "$dir/problem" 2>&1
        [[ ${dir##*/} == "$scenario" ]] && touch "$dir/passed"
    ) &
done
wait
failed=0
for scenario in "${names[@]}"; do
    [[ -f $work/$scenario/passed ]] && continue
    failed=$((failed + 1))
    echo "FAIL ${scenario//_/ }"
    sed 's/^/    /' "$work/$scenario/problem"
done
if ((failed)); then
    echo "$failed of ${#names[@]} architecture history scenarios failed"
    exit 1
fi
echo "PASS architecture history (${#names[@]} scenarios)"
