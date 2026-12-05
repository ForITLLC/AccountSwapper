#!/bin/bash
# Produce a guest capture copy of a verified Store installer with a new signature.
set -euo pipefail
umask 077

if [[ $# != 2 || ! ${2:-} =~ ^[0-9a-f]{64}$ ]]; then
    printf 'Usage: ./install.sh --store-preview STORE_PKG SHA256\n' >&2
    exit 64
fi

fail() { printf '%s\n' "$1" >&2; exit 65; }

input=$1
expected_sha=$2
team=UUSSWWML2A
bundle_id=io.forit.accountswapper
[[ -f "$input" && -r "$input" ]] || fail 'Provide the verified Mac App Store installer.'
: "${FORIT_CODESIGN_IDENTITY:?Provide the approved job-local Developer ID identity}"
: "${FORIT_CODESIGN_KEYCHAIN:?Provide the approved job-local Developer ID keychain}"
[[ -r "$FORIT_CODESIGN_KEYCHAIN" ]] || fail 'The job keychain must be readable.'

root=$(cd -- "$(dirname -- "$0")/.." && pwd)
output="$root/build/store-preview"
mkdir -p "$output"
staging=$(mktemp -d "$output/.preview.XXXXXXXX")
trap 'rm -rf -- "$staging"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

cp -- "$input" "$staging/store.pkg"
digest=$(shasum -a 256 "$staging/store.pkg")
[[ ${digest%% *} == "$expected_sha" ]] || fail 'Installer SHA-256 differs from the release receipt.'
installer_signature=$(pkgutil --check-signature "$staging/store.pkg")
grep -Eq "1\. (3rd Party Mac Developer Installer|Mac Installer Distribution): .*\($team\)" <<< "$installer_signature" ||
    fail 'The installer must use the ForIT Mac App Store installer signature.'
pkgutil --expand-full "$staging/store.pkg" "$staging/expanded"
original=$(find "$staging/expanded" -type d -name 'Account Swapper.app' -print)
info="$original/Contents/Info.plist"
[[ -d "$original" && $(plutil -extract CFBundleIdentifier raw "$info") == "$bundle_id" ]] ||
    fail 'The installer payload must contain the Account Swapper Store edition.'
codesign --verify --strict "$original"
original_signature=$(codesign -dvv "$original" 2>&1)
grep -Fxq "TeamIdentifier=$team" <<< "$original_signature" || fail 'The original app must belong to the ForIT team.'
grep -Eq '^Authority=(Apple Distribution|3rd Party Mac Developer Application):' <<< "$original_signature" ||
    fail 'The original app must carry its Mac App Store distribution signature.'

preview="$staging/Account Swapper.app"
/usr/bin/ditto "$original" "$preview"
executable="Contents/MacOS/Account Swapper"
cmp "$original/$executable" "$preview/$executable"
rm -f -- "$preview/Contents/embedded.provisionprofile"
codesign --force --options runtime --timestamp=none --sign "$FORIT_CODESIGN_IDENTITY" \
    --keychain "$FORIT_CODESIGN_KEYCHAIN" --entitlements "$root/Resources/AccountSwapper.entitlements" "$preview"
codesign --verify --strict "$preview"
preview_signature=$(codesign -dvvv --arch arm64 "$preview" 2>&1)
grep -Fxq "TeamIdentifier=$team" <<< "$preview_signature" || fail 'The preview must use the ForIT team identity.'
grep -Eq '^Authority=Developer ID Application:' <<< "$preview_signature" || fail 'The preview requires Developer ID signing.'

cp "$original/$executable" "$staging/original-executable"
cp "$preview/$executable" "$staging/preview-executable"
codesign --remove-signature "$staging/original-executable"
codesign --remove-signature "$staging/preview-executable"
for architecture in arm64 x86_64; do
    xcrun lipo -thin "$architecture" "$staging/original-executable" -output "$staging/original-$architecture"
    xcrun lipo -thin "$architecture" "$staging/preview-executable" -output "$staging/preview-$architecture"
done
executable_digest=$(python3 "$root/tools/verify-preview-executable.py" "$staging")
diff -qr -x _CodeSignature -x embedded.provisionprofile -x 'Account Swapper' "$original" "$preview" ||
    fail 'The preview changed an app resource.'

cdhash=$(sed -n 's/^CDHash=//p' <<< "$preview_signature")
[[ $cdhash =~ ^[0-9a-f]{40}$ ]] || fail 'The preview signature must have a CDHash.'
version=$(plutil -extract CFBundleShortVersionString raw "$info")
build=$(plutil -extract CFBundleVersion raw "$info")
artifact_dir="$output/$expected_sha-$cdhash"
mkdir "$staging/artifacts"
archive="$staging/artifacts/AccountSwapperStorePreview.zip"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$preview" "$archive"
preview_digest=$(shasum -a 256 "$archive")
python3 -c 'import json,sys; print(json.dumps(dict(zip(
    ("bundleIdentifier", "version", "build", "storePackageSHA256", "normalizedExecutableSHA256",
     "previewCDHash", "previewZipSHA256", "installation"), sys.argv[1:])), indent=2))' \
    "$bundle_id" "$version" "$build" "$expected_sha" "$executable_digest" "$cdhash" \
    "${preview_digest%% *}" store-capture-preview > "$staging/artifacts/receipt.json"
python3 -c 'import errno, os, sys
try:
    os.rename(sys.argv[1], sys.argv[2])
except OSError as error:
    if error.errno not in (errno.EEXIST, errno.ENOTEMPTY):
        raise' "$staging/artifacts" "$artifact_dir"
test -s "$artifact_dir/AccountSwapperStorePreview.zip"
test -s "$artifact_dir/receipt.json"
printf '%s\n' "$artifact_dir/receipt.json"
