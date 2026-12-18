#!/usr/bin/env bash
# Runs the find_or_fetch_conan fixture through conan's cases and checks what
# the fake conan was asked to do.
set -euo pipefail

test_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export FAKE_CONAN_LOG="$work/conan.log"

fail() {
    cat "$work/output"
    echo "FAIL find_or_fetch with conan: $1"
    exit 1
}

# run <case name> <cmake args...>; takes FAKE_CONAN_MODE and FIXTURE_HIDE
# from the environment.
run() {
    case_name=$1
    shift
    : > "$FAKE_CONAN_LOG"
    "$test_dir/run_fixture.sh" "$test_dir/fixtures/find_or_fetch_conan" -- \
        -DCMAKE_BUILD_TYPE=Release "$@" > "$work/output" 2>&1 || fail "$case_name"
}

logged() {
    grep -qF -- "$1" "$FAKE_CONAN_LOG" || fail "$case_name: conan not passed '$1'"
}

not_called() {
    [[ ! -s $FAKE_CONAN_LOG ]] || fail "$case_name: conan should not have run"
}

FIXTURE_HIDE=conan run "conan absent" -DEXPECT=FETCHED
not_called

run "conan provides it" -DEXPECT=CONAN
logged "--requires=tinydep/1.0.0"

FAKE_CONAN_MODE=fail run "conan fails" -DEXPECT=FETCHED
logged "--requires=tinydep/1.0.0"

run "CONAN_NAME" -DCONAN_NAME=other -DEXPECT=FETCHED
logged "--requires=other/1.0.0"

run "fetchDependency" -DFETCH_FIRST=ON -DFETCH_ONLY=ON
not_called

# Already fetched in this build: that copy is what find_package() would give.
# (FETCHED, not FOUND, because the redirect doesn't set the custom FOUND_VAR.)
run "already fetched" -DFETCH_FIRST=ON -DEXPECT=FETCHED
not_called

echo "PASS find_or_fetch with conan"
