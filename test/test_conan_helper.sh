#!/usr/bin/env bash
# Runs the conan_helper fixture through each case of _find_or_fetch_try_conan()
# and checks what the fake conan was asked to do.
set -euo pipefail

test_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export FAKE_CONAN_LOG="$work/conan.log"

fail() {
    cat "$work/output"
    echo "FAIL conan helper: $1"
    exit 1
}

# run <case name> <cmake args...>; takes FAKE_CONAN_MODE and FIXTURE_HIDE
# from the environment.
run() {
    case_name=$1
    shift
    : > "$FAKE_CONAN_LOG"
    "$test_dir/run_fixture.sh" "$test_dir/fixtures/conan_helper" -- "$@" \
        > "$work/output" 2>&1 || fail "$case_name"
}

logged() {
    grep -qF -- "$1" "$FAKE_CONAN_LOG" || fail "$case_name: conan not passed '$1'"
}

not_called() {
    [[ ! -s $FAKE_CONAN_LOG ]] || fail "$case_name: conan should not have run"
}

release=-DCMAKE_BUILD_TYPE=Release

run ok $release -DEXPECT=TRUE
logged "install --requires=tinydep/1.0.0 -g CMakeDeps"
logged "-s build_type=Release"
if grep -qF -- --build "$FAKE_CONAN_LOG"; then
    fail "ok: conan passed --build"
fi

run "tag without v, version request" $release -DTAG=1.2.3 -DVERSION=1 -DEXPECT=TRUE
logged "--requires=tinydep/1.2.3"

run "compiler settings" $release -DFAKE_GNU=ON -DEXPECT=TRUE
logged "-s compiler=gcc -s compiler.version=13"

run "name not matching the package" $release -DCONAN_NAME=other
logged "--requires=other/1.0.0"

run "version too new" $release -DVERSION=2
logged "--requires=tinydep/1.0.0"

FIXTURE_HIDE=conan run "conan absent" $release
not_called

FAKE_CONAN_MODE=fail run "conan fails" $release
logged "--requires=tinydep/1.0.0"

FAKE_CONAN_MODE=missing run "binary missing" $release
logged "--requires=tinydep/1.0.0"

run "branch tag" $release -DTAG=main
not_called

run "hash tag" $release -DTAG=1234567
not_called

run "disabled" $release -DCMAKEITSO_USE_CONAN=OFF
not_called

run "disabled after conan" $release -DCMAKEITSO_USE_CONAN=OFF -DSTALE_DIR=ON
not_called

run "multi-config" $release -G "Ninja Multi-Config"
not_called

run "empty build type"
not_called

echo "PASS conan helper"
