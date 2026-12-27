#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"
paths=(Package.swift Sources Tests)

lint() {
    xcrun swift-format lint --configuration .swift-format --strict --parallel --recursive "${paths[@]}"
}

check_format() (
    formatted="$(mktemp -d)"
    trap 'rm -rf -- "$formatted"' EXIT
    cp -R "${paths[@]}" "$formatted"
    xcrun swift-format format --configuration .swift-format --parallel --recursive --in-place \
        "$formatted/Package.swift" "$formatted/Sources" "$formatted/Tests"

    result=0
    for path in "${paths[@]}"; do
        if ! diff -ru "$path" "$formatted/$path"; then
            result=1
        fi
    done
    if (( result != 0 )); then
        echo "Run ./scripts/check-swift-style.sh fix to format Swift sources." >&2
    fi
    exit "$result"
)

usage() {
    echo "Usage: $0 [check|lint|format|fix]" >&2
    exit 64
}

if (( $# > 1 )); then
    usage
fi

case "${1:-check}" in
    check)
        lint
        check_format
        ;;
    lint)
        lint
        ;;
    format)
        check_format
        ;;
    fix)
        xcrun swift-format format --configuration .swift-format --parallel --recursive --in-place "${paths[@]}"
        ;;
    *)
        usage
        ;;
esac
