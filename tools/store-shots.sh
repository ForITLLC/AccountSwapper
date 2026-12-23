#!/bin/bash
set -euo pipefail
umask 077

if [[ $# != 2 ]]; then
    printf 'Usage: ./install.sh --store-shots INSTALLED_APP OUTPUT_DIR\n' >&2
    exit 64
fi
if [[ $(id -un) != forit-gui-test || $(/usr/sbin/sysctl -n hw.model) != VirtualMac* ||
      $(stat -f '%Su' /dev/console) != forit-gui-test ]]; then
    printf 'Store capture needs the isolated Mac guest test console.\n' >&2
    exit 69
fi

app=$(cd -- "$1" && pwd -P)
info="$app/Contents/Info.plist"
bundle_id=$(plutil -extract CFBundleIdentifier raw "$info")
case $bundle_id in
    io.forit.accountswapper|io.forit.accountswapper.desktop) ;;
    *) printf 'Provide the installed Mac App Store or desktop edition of Account Swapper.\n' >&2; exit 65 ;;
esac
codesign --verify --strict "$app"
preview_cdhash=${ACCOUNT_SWAPPER_STORE_SHOTS_PREVIEW_CDHASH:-}
if [[ $bundle_id == io.forit.accountswapper.desktop ]]; then
    desktop_cdhash=${ACCOUNT_SWAPPER_DESKTOP_SHOTS_CDHASH:-}
    signature=$(codesign -dvvv --arch arm64 "$app" 2>&1)
    if [[ ! $desktop_cdhash =~ ^[0-9a-f]{40}$ ]] ||
       ! grep -Fxq "CDHash=$desktop_cdhash" <<< "$signature" ||
       ! grep -Fxq 'TeamIdentifier=UUSSWWML2A' <<< "$signature" ||
       ! grep -Eq '^Authority=Developer ID Application:' <<< "$signature"; then
        printf 'The desktop edition must be ForIT Developer ID signed and match ACCOUNT_SWAPPER_DESKTOP_SHOTS_CDHASH.\n' >&2
        exit 65
    fi
    export TEST_RUNNER_ACCOUNT_SWAPPER_SHOTS_DESKTOP_CDHASH="$desktop_cdhash"
elif [[ -n "$preview_cdhash" ]]; then
    signature=$(codesign -dvvv --arch arm64 "$app" 2>&1)
    if [[ ! $preview_cdhash =~ ^[0-9a-f]{40}$ || ! ${ACCOUNT_SWAPPER_STORE_SHOTS_SOURCE_PACKAGE_SHA256:-} =~ ^[0-9a-f]{64}$ ]] ||
       ! grep -Fxq "CDHash=$preview_cdhash" <<< "$signature" ||
       ! grep -Fxq 'TeamIdentifier=UUSSWWML2A' <<< "$signature" ||
       ! grep -Eq '^Authority=Developer ID Application:' <<< "$signature" ||
       [[ -e "$app/Contents/embedded.provisionprofile" ]]; then
        printf 'The signed capture preview must match its pinned receipt.\n' >&2
        exit 65
    fi
    export TEST_RUNNER_ACCOUNT_SWAPPER_SHOTS_PREVIEW_CDHASH="$preview_cdhash"
    export TEST_RUNNER_ACCOUNT_SWAPPER_SHOTS_SOURCE_PACKAGE_SHA256="$ACCOUNT_SWAPPER_STORE_SHOTS_SOURCE_PACKAGE_SHA256"
else
    signature=$(codesign -dvv "$app" 2>&1)
    if ! grep -Eq '^Authority=(Apple Distribution|3rd Party Mac Developer Application|Apple Mac OS Application Signing)(:|$)' <<< "$signature"; then
        printf 'Provide the Apple-signed Account Swapper app.\n' >&2
        exit 65
    fi
fi

mkdir -p -- "$2"
output=$(cd -- "$2" && pwd -P)
if [[ -n $(find "$output" -mindepth 1 -maxdepth 1 -print -quit) ]]; then
    printf 'Provide a fresh private output directory.\n' >&2
    exit 73
fi
chmod 700 "$output"
original_style=$(/usr/bin/defaults read -g AppleInterfaceStyle 2>/dev/null || true)
original_automatic=$(/usr/bin/defaults read -g AppleInterfaceStyleSwitchesAutomatically 2>/dev/null || true)
case $original_style in ''|Light|Dark) ;; *) exit 65 ;; esac
case $original_automatic in
    0) original_automatic=false ;;
    1) original_automatic=true ;;
    '') ;;
    *) exit 65 ;;
esac

set_appearance_preference() {
    local key=$1 type=$2 value=$3
    if [[ -n "$value" ]]; then
        /usr/bin/defaults write -g "$key" "$type" "$value"
    elif /usr/bin/defaults read -g "$key" >/dev/null 2>&1; then
        /usr/bin/defaults delete -g "$key"
    fi
}

notify_appearance_changed() {
    /usr/bin/swift -e 'import Foundation
DistributedNotificationCenter.default().post(name: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil)'
}

cleanup() {
    local status=$?
    set_appearance_preference AppleInterfaceStyle -string "$original_style" || status=1
    set_appearance_preference AppleInterfaceStyleSwitchesAutomatically -bool "$original_automatic" || status=1
    notify_appearance_changed || status=1
    rm -rf -- "$scratch" || status=1
    exit "$status"
}

scratch=$(mktemp -d "$output/.build.XXXXXXXX")
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
root=$(cd -- "$(dirname -- "$0")/.." && pwd)

export TEST_RUNNER_ACCOUNT_SWAPPER_SHOTS_APP="$app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app"
set_appearance_preference AppleInterfaceStyleSwitchesAutomatically -bool false
for appearance in light dark; do
    style=''
    [[ $appearance == dark ]] && style=Dark
    set_appearance_preference AppleInterfaceStyle -string "$style"
    notify_appearance_changed
    TEST_RUNNER_ACCOUNT_SWAPPER_SHOTS_APPEARANCE=$appearance \
        xcodebuild -project "$root/Tests/StoreShots/StoreShots.xcodeproj" -scheme StoreShots \
        -destination 'platform=macOS' -derivedDataPath "$scratch/derived" -resultBundlePath "$scratch/$appearance.xcresult" \
        -parallel-testing-enabled NO -only-testing:StoreShots/StoreShotsTests/testInstalledApp test \
        CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
done
xcrun xcresulttool merge "$scratch/light.xcresult" "$scratch/dark.xcresult" --output-path "$output/StoreShots.xcresult"
xcrun xcresulttool export attachments --path "$output/StoreShots.xcresult" --output-path "$scratch/attachments"
python3 "$root/tools/export-store-shots.py" "$scratch/attachments" "$output"
printf '%s\n' "$output/manifest.json"
