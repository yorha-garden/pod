#!/usr/bin/env bash
#
# Assembles dist/Pod.app from a build.
#
# Pod has no Xcode project, so the bundle is laid out by hand. The result is
# ad-hoc signed unless POD_SIGN_IDENTITY names a certificate: it runs locally,
# and real signing and notarisation are left to whoever ships it.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

configuration="${1:-release}"
app="dist/Pod.app"

swift build -c "$configuration"

binary="$(swift build -c "$configuration" --show-bin-path)/Pod"
if [[ ! -x "$binary" ]]; then
    echo "error: no executable at ${binary}" >&2
    exit 1
fi

rm -rf "$app"
mkdir -p "${app}/Contents/MacOS" "${app}/Contents/Resources"

cp "$binary" "${app}/Contents/MacOS/Pod"
cp Resources/Info.plist "${app}/Contents/Info.plist"
printf 'APPL????' > "${app}/Contents/PkgInfo"

# A certificate keeps the permissions the user has granted across rebuilds; an
# ad-hoc signature does not, because macOS sees a new app each time.
if ! codesign --force --sign "${POD_SIGN_IDENTITY:--}" "$app" 2>/dev/null; then
    echo "warning: signing failed; the app will still run" >&2
fi

echo "built ${app}"
