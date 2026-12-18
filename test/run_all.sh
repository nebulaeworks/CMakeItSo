#!/usr/bin/env bash
# Runs every fixture under test/fixtures/, stopping at the first failure.
set -euo pipefail

test_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
log=$(mktemp)
trap 'rm -f "$log"' EXIT

count=0
for fixture in "$test_dir"/fixtures/*/; do
    name=$(basename "$fixture")
    if ! "$test_dir/run_fixture.sh" "$fixture" > "$log" 2>&1; then
        cat "$log"
        echo "FAIL $name"
        exit 1
    fi
    echo "PASS $name"
    count=$((count + 1))
done
echo "$count fixture(s) passed"

"$test_dir/test_conan_helper.sh"
"$test_dir/test_find_or_fetch_conan.sh"
