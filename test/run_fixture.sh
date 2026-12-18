#!/usr/bin/env bash
# Usage: test/run_fixture.sh <fixture-dir> [-- cmake args...]
#
# Configures the fixture in a fresh temp build directory and exits with
# cmake's status. The environment is emptied and PATH holds only the fake
# tools in test/fakebin/ and the real tools listed below.
#
# The fixture gets FIXTURE_GIT_REPOSITORY: a local git repository holding a
# tiny CMake project named TinyDep, tagged v1.0.0.
#
# FIXTURE_HIDE    space-separated tools to leave off PATH, e.g. "conan ninja"
# FAKE_CONAN_MODE ok (default), fail or missing
# FAKE_CONAN_LOG  file the fake conan appends its arguments to
set -euo pipefail

if [[ $# -lt 1 ]]; then
    echo "usage: $0 <fixture-dir> [-- cmake args...]" >&2
    exit 2
fi
fixture=$(cd "$1" && pwd)
shift
if [[ ${1:-} == -- ]]; then
    shift
fi

test_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin" "$work/home" "$work/repo"

hidden() {
    [[ " ${FIXTURE_HIDE:-} " == *" $1 "* ]]
}

for tool in "$test_dir"/fakebin/*; do
    name=${tool##*/}
    hidden "$name" || ln -s "$tool" "$work/bin/$name"
done

for name in cmake git ninja make sh basename cat cp dirname mkdir mv rm sed touch tr uname; do
    hidden "$name" && continue
    [[ -e $work/bin/$name ]] && continue
    if path=$(command -v "$name"); then
        ln -s "$path" "$work/bin/$name"
    elif [[ $name != ninja ]]; then
        echo "$0: required tool not found: $name" >&2
        exit 1
    fi
done

run() {
    env -i PATH="$work/bin" HOME="$work/home" GIT_CONFIG_NOSYSTEM=1 \
        FAKE_CONAN_MODE="${FAKE_CONAN_MODE:-ok}" \
        FAKE_CONAN_LOG="${FAKE_CONAN_LOG:-$work/conan.log}" \
        "$@"
}

# Local stand-in for a dependency's upstream repository.
cat > "$work/repo/CMakeLists.txt" <<'CMAKE'
cmake_minimum_required(VERSION 3.24)
project(TinyDep LANGUAGES NONE)
CMAKE
run git -C "$work/repo" init --quiet
run git -C "$work/repo" add CMakeLists.txt
run git -C "$work/repo" -c user.name=fixture -c user.email=fixture@invalid \
    commit --quiet -m TinyDep
run git -C "$work/repo" tag v1.0.0

run cmake -S "$fixture" -B "$work/build" \
    -DFIXTURE_GIT_REPOSITORY="$work/repo" "$@"
