#!/bin/bash
# refresh.sh <tuicr checkout> <branch> <version>: rewrite the patches from <branch>, whose commits
# sit on top of the tag v<version>, and set VERSION. Only the *.patch files and VERSION change.
set -eu
[ $# -eq 3 ] || { echo "usage: refresh.sh <tuicr checkout> <branch> <version, e.g. 0.31.0>" >&2; exit 2; }
repo=$1 branch=$2 version=$3
here=$(cd "$(dirname "$0")" && pwd -P)
git -C "$repo" rev-parse -q --verify "refs/tags/v$version" >/dev/null || { echo "refresh: no tag v$version in $repo" >&2; exit 1; }
git -C "$repo" merge-base --is-ancestor "v$version" "$branch" || { echo "refresh: $branch is not based on v$version" >&2; exit 1; }
rm -f "$here"/*.patch
# no commit hashes or git version in the files, so a refresh with no change shows no diff
git -C "$repo" format-patch --quiet --no-signature --zero-commit --no-stat -o "$here" "v$version..$branch"
printf '%s\n' "$version" >"$here/VERSION"
echo "refresh: $(find "$here" -name '*.patch' | wc -l | tr -d ' ') patches for tuicr $version"
