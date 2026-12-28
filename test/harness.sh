# What the suites that break copies of a fixture have in common. A suite sets these,
# and then sources this file:
#
#   suite    what it is called in the results
#   fixture  the project that each case gets a copy of
#   only     a part of the names of the cases to run, or nothing for all of them
#   closing  the message that LAST in a case is about, if the suite has one
#
# It defines run_steps, which each case runs in its copy after making its change. That
# sets result to the step that has failed, and leaves it alone if none has. It can use
# generator, for CMake, and args, which are the case's arguments for configuring.
#
# A case runs in a directory with a space in its name, or in $directory if that is set.
#
# After its cases, the suite calls finish.

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
jobs=$(getconf _NPROCESSORS_ONLN)

# CMake looks at the compilers once for each generator, not once for each case,
# as that takes longer than all the rest.
gcc_args=""
clang_args="-DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++"
mkdir "$work/empty"
printf '%s\n' 'cmake_minimum_required(VERSION 3.24)' 'project(empty C CXX)' \
    > "$work/empty/CMakeLists.txt"
for generator in Ninja "Unix Makefiles"; do
    for compiler in gcc clang; do
        args=${compiler}_args
        # shellcheck disable=SC2086
        cmake -G "$generator" -S "$work/empty" -B "$work/$compiler $generator" \
            ${!args} > "$work/$compiler $generator.log" 2>&1 &
    done
done
wait

# Gives the build directory $1 what CMake has found out about the compilers.
know_compilers() {
    local compiler=gcc
    [[ $args == *clang* ]] && compiler=clang
    mkdir -p "$1/CMakeFiles"
    cp -r "$work/$compiler $generator"/CMakeFiles/[0-9]* "$1/CMakeFiles/"
}

# run_case <directory> <generator> <expected> <args> <change> <patterns...>
run_case() {
    local dir=$1 generator=$2 expected=$3 args=$4 change=$5
    shift 5
    local project="$dir/${directory:-the project}" result=pass pattern
    mkdir -p "$dir"
    cp -r "$fixture" "$project"
    cd "$project" || return 1
    git init --quiet .
    know_compilers build
    # Puts a line at the start of a file, or a text in place of another.
    first() { printf '%s\n' "$2" | cat - "$1" > "$dir/new" && cp "$dir/new" "$1"; }
    replace() {
        grep -qF -- "$2" "$1" || { echo "the change doesn't apply: $2"; return 1; }
        local text
        text=$(< "$1")
        printf '%s\n' "${text/"$2"/"$3"}" > "$1"
    }
    # The same at the end of a file.
    last() { printf '%s\n' "$2" >> "$1"; }
    {
        if ! eval "$change"; then
            result=setup
        else
            run_steps
        fi
    } > "$dir/output" 2>&1
    [[ $result == "$expected" ]] || {
        echo "expected: $expected, got: $result"
        return 1
    }
    # CMake wraps long messages.
    tr -s ' \n' ' ' < "$dir/output" > "$dir/unwrapped"
    for pattern in "$@"; do
        if [[ $pattern == !* ]]; then
            ! grep -qF -- "${pattern#!}" "$dir/unwrapped" || {
                echo "should not print: ${pattern#!}"
                return 1
            }
        elif [[ $pattern == LAST ]]; then
            # Ninja and Make add lines of their own after it.
            [[ $(grep -vE '^(\[|make|gmake|$|Built target)' "$dir/output" | tail -1) == "$closing" ]] || {
                echo "the closing message isn't last"
                return 1
            }
        else
            grep -qF -- "$pattern" "$dir/unwrapped" || {
                echo "should print: $pattern"
                return 1
            }
        fi
    done
}

# check <name> <expected> <args> <change> <patterns...>
#
# <expected> is pass, or the step that has to fail, as run_steps calls it.
# <args> are for configuring, and <change> is shell code that runs in the copy.
# A pattern that starts with ! must not be printed, and LAST means that the
# closing message has to come last. In the output, any run of spaces and new lines
# counts as one space.
count=0
check() {
    local name=$1 generator
    shift
    [[ $name == *"$only"* ]] || return 0
    for generator in Ninja "Unix Makefiles"; do
        while (($(jobs -rp | wc -l) >= jobs)); do wait -n; done
        count=$((count + 1))
        local dir="$work/$count"
        mkdir "$dir"
        echo "$name ($generator)" > "$dir/name"
        (run_case "$dir" "$generator" "$@" > "$dir/problem" && touch "$dir/passed") &
    done
}

# Waits for the cases, prints those that have failed and ends the suite.
finish() {
    wait
    local failed=0 number dir
    if ((count == 0)); then
        echo "no $suite case has this in its name: $only"
        exit 1
    fi
    for ((number = 1; number <= count; number++)); do
        dir="$work/$number"
        if [[ ! -e $dir/passed ]]; then
            failed=$((failed + 1))
            echo "FAIL $(< "$dir/name"): $(< "$dir/problem")"
            tail -n 25 "$dir/output" | sed 's/^/    /'
        fi
    done
    if ((failed > 0)); then
        echo "$failed of $count $suite cases failed"
        exit 1
    fi
    echo "PASS $suite ($count cases)"
    exit 0
}
