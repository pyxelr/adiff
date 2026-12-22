#!/bin/bash
# check.sh [version]: download tuicr's release (default: the one in VERSION, "latest" for the newest),
# apply the patches in order, and build it. Needs curl, tar, patch and cargo.
set -eu
here=$(cd "$(dirname "$0")" && pwd -P)
version=${1:-$(cat "$here/VERSION")}
if [ "$version" = latest ]; then
  version=$(curl -fsSL https://api.github.com/repos/agavra/tuicr/releases/latest | sed -n 's/.*"tag_name": *"v\{0,1\}\([^"]*\)".*/\1/p' | head -1)
  [ -n "$version" ] || { echo "check: could not find tuicr's latest release" >&2; exit 1; }
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo "check: tuicr $version"
curl -fsSL "https://github.com/agavra/tuicr/archive/refs/tags/v$version.tar.gz" | tar -xz -C "$work" --strip-components=1
for p in "$here"/*.patch; do
  (cd "$work" && patch -p1 --no-backup-if-mismatch -i "$p" >/dev/null) || { echo "check: $(basename "$p") does not apply to tuicr $version" >&2; exit 1; }
done
echo "check: all patches apply"
(cd "$work" && cargo build --release --locked 2>&1 | tail -1)
"$work/target/release/tuicr" --version
