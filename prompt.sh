#!/usr/bin/bash
#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# Copyright: Ivan Stepanov
set -euo pipefail
shopt -s globstar
shopt -s nullglob
#set -x

function markcat() {
    if [ "$#" -eq 0 ]; then
        echo "No files given." >&2
        return 1
    fi

    for filepath in "$@"; do
        echo "### $filepath"
        echo '```'
        cat "$filepath"
        echo
        echo '```'
        echo
    done
}
export -f markcat

function marktree() {
    echo '## Project tree'
    echo '```'
    git ls-files -co --exclude-standard | tree --fromfile .
#    git ls-files --recurse-submodules | tree --fromfile .
    echo '```'
    echo
}

function markdiff() {
    echo '## git diff'
    echo '```'
    git diff
    echo '```'
    echo
}

function markfiles() {
    echo '## File contents'
#    git ls-files --recurse-submodules | \
#        grep -E '\.(zig|frag|vert)$' | \
#        xargs --no-run-if-empty -d '\n' -- bash -c 'markcat "$@"' _
    git ls-files --recurse-submodules | \
        grep -E '\.(jl|md)$' | \
        xargs --no-run-if-empty -d '\n' -- bash -c 'markcat "$@"' _
#    markcat shaders/**/* src/vulkan_renderer*
}

function prompt() {
    echo '# Tsetlin.jl'
#    marktree
    markfiles
#    markdiff
}

prompt
#prompt | wl-copy
