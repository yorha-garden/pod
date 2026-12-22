#!/usr/bin/env bash
#
# Assembles dist/Pod.app from a build.
#
# Pod has no Xcode project, so the bundle is laid out by hand. It is signed with
# a "Pod Development" certificate if the keychain has one, and ad hoc if not.
# POD_SIGN_IDENTITY names another certificate, or "-" for ad hoc. Either way it
# runs locally; real signing and notarisation are left to whoever ships it.
set -euo pipefail

# The fingerprint of a certificate in the keychain, or nothing. By fingerprint,
# because codesign refuses a name that two certificates share. A certificate of
# one's own is listed as not trusted, which does not matter for signing.
development_identity() {
    { security find-identity -p codesigning 2>/dev/null || true; } \
        | awk '/"Pod Development"/ && !/EXPIRED|REVOKED/ && !found++ { print $2 }'
}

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
identity="${POD_SIGN_IDENTITY:-$(development_identity)}"
if ! codesign --force --sign "${identity:--}" "$app"; then
    echo "warning: signing failed; the app will still run, but macOS will ask for its permissions again" >&2
elif [[ "${identity:--}" == "-" ]]; then
    echo "note: ad-hoc signed; macOS will ask for its permissions again" >&2
fi

echo "built ${app}"
