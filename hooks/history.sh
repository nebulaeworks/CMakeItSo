# For the hooks: what has been measured goes in Git notes, which Git doesn't share by
# itself. architectureCheck.cmake describes them. Not a hook, so it isn't executable.
# shellcheck shell=sh

notes=refs/notes/metrics

# Prints the files on disk that differ from the commit $1, or from what is about to be
# committed without it. New source files are listed too, as they are easily left out by
# mistake.
list_others() {
    git diff --name-only --ignore-submodules=dirty ${1:+"$1"}
    git ls-files --others --exclude-standard -- \
        '*.c' '*.cc' '*.cpp' '*.cxx' '*.h' '*.hpp'
}

# Attaches what is in the file $2 to the tree $1. That only replaces lines of the same
# kinds, so any coverage stays.
add_note() {
    {
        git notes --ref="$notes" show "$1" 2>/dev/null | grep -vE '^(subsystem|api|size|known|measured|$)'
        cat "$2"
    } | git notes --ref="$notes" add --force --file=- "$1" >/dev/null 2>&1 ||
        echo "The metrics of this commit couldn't be added to the history"
}

# Merges the notes of the remote $1 with ours, and pushes the result. Someone else may
# push theirs in between, so it tries a few times.
share_notes() {
    git config --get "remote.$1.url" >/dev/null || return 0
    git show-ref --verify --quiet "$notes" || return 0
    theirs=refs/notes/remotes/$1/metrics
    for _ in 1 2 3; do
        git fetch --quiet --no-tags "$1" \
            "+refs/notes/metrics*:refs/notes/remotes/$1/metrics*" </dev/null 2>/dev/null
        if git show-ref --verify --quiet "$theirs"; then
            git notes --ref="$notes" merge --quiet --strategy=cat_sort_uniq "$theirs" \
                >/dev/null 2>&1
            [ "$(git rev-parse "$notes")" != "$(git rev-parse "$theirs")" ] || return 0
        fi
        # The pre-push hook would start itself again.
        git push --quiet --no-verify "$1" "$notes:$notes" </dev/null 2>/dev/null && return 0
    done
    echo "The metrics history couldn't be shared with $1. The next push tries again."
}
