#!/bin/bash
set -euo pipefail

if [[ ! ${RELEASE_TAG:-} =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "::error::Publish the release with a vX.Y.Z tag."
    exit 64
fi

if [[ ${GITHUB_REF:-} != "refs/tags/$RELEASE_TAG" ||
      "$(git rev-parse "refs/tags/$RELEASE_TAG^{commit}")" != "$GITHUB_SHA" ||
      "$(git rev-parse HEAD)" != "$GITHUB_SHA" ]]; then
    echo "::error::The tag, event and checked out commit do not match."
    exit 1
fi

if ! git merge-base --is-ancestor "$GITHUB_SHA" origin/main; then
    echo "::error::Release commits must already be merged into main."
    exit 1
fi

signature_verified="$(gh api "repos/$GITHUB_REPOSITORY/commits/$GITHUB_SHA" --jq .commit.verification.verified)"
if [[ "$signature_verified" != true ]]; then
    echo "::error::GitHub reports that the release commit signature is unverified."
    exit 1
fi

if [[ ! $GITHUB_RUN_NUMBER =~ ^[1-9][0-9]{0,3}$ ||
      ! $GITHUB_RUN_ATTEMPT =~ ^[1-9][0-9]?$ ]]; then
    echo "::error::The Actions run number or attempt is outside the supported build number range."
    exit 1
fi

# Reserve the four build numbers previously uploaded before this workflow.
build_major=$((GITHUB_RUN_NUMBER + 4))
if (( build_major > 9999 )); then
    echo "::error::The Actions run number is outside the supported build number range."
    exit 1
fi

echo "Waiting for CI on main at $GITHUB_SHA"
for ((attempt = 1; attempt <= 70; attempt++)); do
    ci_status="$(gh api --method GET "repos/$GITHUB_REPOSITORY/actions/workflows/ci.yml/runs" \
        -f "head_sha=$GITHUB_SHA" -f 'branch=main' -f 'event=push' -F 'per_page=1' \
        --jq '.workflow_runs[0] // {} | [.status, .conclusion] | join(":")')"
    case "$ci_status" in
        completed:success)
            {
                printf 'marketing_version=%s\n' "${RELEASE_TAG#v}"
                printf 'build_number=%s.%s\n' "$build_major" "$GITHUB_RUN_ATTEMPT"
            } >> "$GITHUB_OUTPUT"
            exit 0
            ;;
        completed:*)
            echo "::error::The latest CI run on main for this commit did not pass. Rerun CI before distributing."
            exit 1
            ;;
    esac
    sleep 30
done

echo "::error::Timed out waiting for CI on main for this commit."
exit 1
