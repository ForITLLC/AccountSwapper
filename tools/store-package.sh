#!/bin/bash
set -euo pipefail
umask 077

if [[ $# != 3 || ! ${1:-} =~ ^[1-9][0-9]*$ || ! ${3:-} =~ ^[0-9a-f]{64}$ ]]; then
    printf 'Usage: ./install.sh --store-package BUILD_NUMBER ARCHIVE_ZIP SHA256\n' >&2
    exit 64
fi

build_number=$1
archive_zip=$2
archive_sha=$3
bundle_id=io.forit.accountswapper
root=$(cd -- "$(dirname -- "$0")/.." && pwd)

fail() {
    printf '%s\n' "$1" >&2
    exit 65
}

[[ -f "$archive_zip" && -r "$archive_zip" ]] || fail 'Provide a readable Build-Server archive ZIP.'
: "${ACCOUNT_SWAPPER_STORE_KEYCHAIN:?Provide the signing job keychain path}"
: "${ACCOUNT_SWAPPER_STORE_PROFILE:?Provide the Mac App Store provisioning profile path}"
: "${ACCOUNT_SWAPPER_STORE_APP_IDENTITY:?Provide the Apple Distribution signing identity}"
: "${ACCOUNT_SWAPPER_STORE_INSTALLER_IDENTITY:?Provide the Mac Installer Distribution signing identity}"
[[ -r "$ACCOUNT_SWAPPER_STORE_KEYCHAIN" && -r "$ACCOUNT_SWAPPER_STORE_PROFILE" ]] ||
    fail 'The signing job keychain and provisioning profile must be readable.'

output_dir="$root/build/store/$archive_sha"
mkdir -p "$output_dir"
staging=$(mktemp -d "$output_dir/.package.XXXXXXXX")
trap 'rm -rf -- "$staging"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# Verify the private copy before extracting it or using the signing credentials.
cp -- "$archive_zip" "$staging/input.zip"
digest=$(shasum -a 256 "$staging/input.zip")
[[ ${digest%% *} == "$archive_sha" ]] || fail 'Archive SHA-256 differs from the Build-Server receipt.'
/usr/bin/ditto -x -k "$staging/input.zip" "$staging"

app="$staging/Account Swapper.xcarchive/Products/Applications/Account Swapper.app"
info="$app/Contents/Info.plist"
[[ -d "$app" && -f "$info" ]] || fail 'The archive must contain Account Swapper.app.'
[[ -z $(find "$app" -type l -print -quit) ]] || fail 'The archived app contains a symbolic link.'
if [[ $(plutil -extract CFBundleIdentifier raw "$info") != "$bundle_id" ||
      $(plutil -extract CFBundleVersion raw "$info") != "$build_number" ||
      $(plutil -extract CFBundleExecutable raw "$info") != 'Account Swapper' ]]; then
    fail 'The archive bundle ID, build number or executable does not match Account Swapper.'
fi
architectures=$(xcrun lipo -archs "$app/Contents/MacOS/Account Swapper")
[[ " $architectures " == *' arm64 '* && " $architectures " == *' x86_64 '* ]] ||
    fail 'The archive must contain both arm64 and x86_64.'

profile="$staging/profile.plist"
embedded_profile="$staging/embedded.provisionprofile"
cp "$ACCOUNT_SWAPPER_STORE_PROFILE" "$embedded_profile"
if ! security cms -D -i "$embedded_profile" > "$profile" || [[ ! -s "$profile" ]]; then
    fail 'Provide an Apple-issued Mac App Store distribution profile.'
fi
team_id=$(plutil -extract TeamIdentifier.0 raw "$profile")
app_id=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.application-identifier' "$profile")
[[ $team_id =~ ^[A-Z0-9]{10}$ && "$app_id" == "$team_id.$bundle_id" ]] ||
    fail 'The distribution profile must name Account Swapper and its signing team.'
if plutil -extract ProvisionedDevices xml1 -o - "$profile" >/dev/null 2>&1 ||
   [[ $(plutil -extract ProvisionsAllDevices raw "$profile" 2>/dev/null || true) == true ]]; then
    fail 'Use a Mac App Store distribution profile.'
fi
for debug_key in com.apple.security.get-task-allow get-task-allow; do
    if [[ $(/usr/libexec/PlistBuddy -c "Print :Entitlements:$debug_key" "$profile" 2>/dev/null || true) == true ]]; then
        fail 'The distribution profile must disable debugger attachment.'
    fi
done

entitlements="$staging/AccountSwapper.entitlements"
cp "$root/Resources/AccountSwapper.entitlements" "$entitlements"
/usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $app_id" "$entitlements"
/usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $team_id" "$entitlements"
cp "$embedded_profile" "$app/Contents/embedded.provisionprofile"
codesign --force --sign "$ACCOUNT_SWAPPER_STORE_APP_IDENTITY" \
    --keychain "$ACCOUNT_SWAPPER_STORE_KEYCHAIN" --entitlements "$entitlements" "$app"
# Include the signature files created under the signing job's private umask.
chmod -R a+rX "$app"
codesign --verify --strict "$app"
signature=$(codesign -dvv "$app" 2>&1)
if ! grep -Fxq "TeamIdentifier=$team_id" <<< "$signature" ||
   ! grep -Eq '^Authority=(Apple Distribution|3rd Party Mac Developer Application):' <<< "$signature"; then
    fail 'The app must carry the provisioning team’s Mac App Store distribution signature.'
fi
signed_entitlements="$staging/signed-entitlements.plist"
codesign -d --entitlements - --xml "$app" > "$signed_entitlements"
for entitlement in app-sandbox files.bookmarks.app-scope files.user-selected.read-only; do
    if [[ $(/usr/libexec/PlistBuddy -c "Print :com.apple.security.$entitlement" "$signed_entitlements") != true ]]; then
        fail "The app signature is missing the required $entitlement entitlement."
    fi
done

pending_package="$staging/AccountSwapper.pkg"
package="$output_dir/AccountSwapper-$build_number.pkg"
productbuild --sign "$ACCOUNT_SWAPPER_STORE_INSTALLER_IDENTITY" --keychain "$ACCOUNT_SWAPPER_STORE_KEYCHAIN" \
    --component "$app" /Applications "$pending_package"
verify_package() {
    local details
    details=$(pkgutil --check-signature "$1") || fail 'The installer package signature could not be verified.'
    grep -Eq "1\. (3rd Party Mac Developer Installer|Mac Installer Distribution): .*\($team_id\)" <<< "$details" ||
        fail 'The package requires a Mac Installer Distribution signature from the provisioning team.'
}
verify_payload() {
    local inspection bom
    inspection=$(mktemp -d "$staging/.bom.XXXXXXXX") || return 1
    pkgutil --expand "$1" "$inspection/expanded" || return 1
    bom=$(find "$inspection/expanded" -type f -name Bom -print) || return 1
    [[ -f "$bom" ]] || return 1
    lsbom -p fm "$bom" | awk -F '\t' -v app='./Account Swapper.app' '
        $1 == app { found = 1 }
        $1 == app || index($1, app "/") == 1 {
            if ($2 !~ /^4[0-7]*[57][57][57]$/ && $2 !~ /^10[0-7]*[4-7][4-7][4-7]$/) {
                print "Unreadable installer payload path: " $1 " (mode " $2 ")" > "/dev/stderr"
                bad = 1
            }
        }
        END { exit (bad || !found) }
    '
}
verify_package "$pending_package"
verify_payload "$pending_package" || fail 'The installer payload must be readable by all users.'
# Keep the first verified package for an archive even if another signing job races this one.
ln -hn "$pending_package" "$package" 2>/dev/null || true
[[ -f "$package" && ! -L "$package" ]] || fail 'The verified installer package could not be saved.'
verify_package "$package"
verify_payload "$package" || fail 'The saved installer payload must be readable by all users.'
shasum -a 256 "$package"
