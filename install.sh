#!/bin/bash
set -euo pipefail

case ${1:-} in
    --store-package) shift; exec /bin/bash "$(dirname -- "$0")/tools/store-package.sh" "$@" ;;
    --store-preview) shift; exec /bin/bash "$(dirname -- "$0")/tools/store-preview.sh" "$@" ;;
    --store-shots) shift; exec /bin/bash "$(dirname -- "$0")/tools/store-shots.sh" "$@" ;;
esac

cd -- "$(dirname -- "$0")"
mode=${1:---build}
usage() {
    printf 'Usage: %s [--build | --check | --install | --export BUILD_NUMBER | --store-package BUILD_NUMBER ARCHIVE_ZIP SHA256 | --store-preview STORE_PKG SHA256 | --store-shots INSTALLED_APP OUTPUT_DIR | --desktop-check | --desktop-release BUILD_NUMBER]\n' "$0" >&2
    exit 64
}
case "$mode" in
    --build|--install|--check|--desktop-check) [[ $# -le 1 ]] || usage ;;
    --export|--desktop-release) [[ $# -eq 2 && ${2:-} =~ ^[1-9][0-9]*$ ]] || usage ;;
    *) usage ;;
esac

if ! command -v xcodebuild >/dev/null; then
    printf 'Building Account Swapper requires Xcode on macOS.\n' >&2
    exit 69
fi

build="$PWD/build"
mkdir -p "$build"
xcode=(xcodebuild -project AccountSwapper.xcodeproj -scheme AccountSwapper
       -configuration Release -destination 'generic/platform=macOS')

if [[ "$mode" == --desktop-check || "$mode" == --desktop-release ]]; then
    signing=(--sign - --options runtime)
    if [[ "$mode" == --desktop-release ]]; then
        : "${ACCOUNT_SWAPPER_SIGN_IDENTITY:?Use an existing Developer ID Application identity}"
        [[ "$ACCOUNT_SWAPPER_SIGN_IDENTITY" == 'Developer ID Application: '* ]] || usage
        if [[ -n "${ACCOUNT_SWAPPER_NOTARY_PROFILE:-}" ]]; then
            notary_auth=(--keychain-profile "$ACCOUNT_SWAPPER_NOTARY_PROFILE")
            if [[ -n "${ACCOUNT_SWAPPER_KEYCHAIN:-}" ]]; then
                notary_auth+=(--keychain "$ACCOUNT_SWAPPER_KEYCHAIN")
            fi
        else
            : "${NOTARY_KEY:?Use the approved path to the notary key on the signing Mac}"
            : "${NOTARY_KEY_ID:?Set the approved notary key ID}"
            : "${NOTARY_ISSUER:?Set the approved notary key issuer}"
            notary_auth=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
        fi
        signing=(--sign "$ACCOUNT_SWAPPER_SIGN_IDENTITY" --options runtime --timestamp)
        if [[ -n "${ACCOUNT_SWAPPER_KEYCHAIN:-}" ]]; then
            signing+=(--keychain "$ACCOUNT_SWAPPER_KEYCHAIN")
        fi
    fi

    staging=$(mktemp -d "$build/.desktop.XXXXXXXX")
    trap 'rm -rf -- "$staging"' EXIT
    xcrun swiftc -D DESKTOP_TEAMS Sources/Account.swift Sources/TeamsDesktop.swift Tests/main.swift -o "$staging/desktop-tests"
    "$staging/desktop-tests"
    "${xcode[@]}" -derivedDataPath "$staging/DerivedData" CODE_SIGNING_ALLOWED=NO CODE_SIGN_ENTITLEMENTS= \
        ENABLE_APP_SANDBOX=NO SWIFT_ACTIVE_COMPILATION_CONDITIONS=DESKTOP_TEAMS \
        PRODUCT_BUNDLE_IDENTIFIER=io.forit.accountswapper.desktop 'PRODUCT_NAME=Account Swapper Desktop' \
        ACCOUNT_SWAPPER_URL_SCHEME=forit-account-swapper-desktop CURRENT_PROJECT_VERSION="${2:-1}" build
    app="$staging/DerivedData/Build/Products/Release/Account Swapper Desktop.app"
    plist="$app/Contents/Info.plist"
    [[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$plist") == io.forit.accountswapper.desktop ]]
    [[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$plist") == "${2:-1}" ]]
    [[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleURLTypes:0:CFBundleURLSchemes:0' "$plist") == forit-account-swapper-desktop ]]
    codesign --force "${signing[@]}" "$app"
    codesign --verify --strict "$app"
    if codesign -d --entitlements - "$app" 2>/dev/null | grep -q 'com.apple.security.app-sandbox'; then
        printf 'The desktop edition was unexpectedly sandboxed.\n' >&2
        exit 65
    fi
    if [[ "$mode" == --desktop-check ]]; then
        ditto -c -k --sequesterRsrc --keepParent "$app" "$staging/check.zip"
        mv -f "$staging/check.zip" "$build/AccountSwapperDesktop-check.zip"
        printf '%s\n' "$build/AccountSwapperDesktop-check.zip"
        exit 0
    fi

    version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$plist")
    zip="AccountSwapperDesktop-$version-$2.zip"
    ditto -c -k --sequesterRsrc --keepParent "$app" "$staging/$zip"
    xcrun notarytool submit "$staging/$zip" "${notary_auth[@]}" --wait --timeout 20m
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    spctl --assess --type execute --verbose "$app"
    rm -- "$staging/$zip"
    ditto -c -k --sequesterRsrc --keepParent "$app" "$staging/$zip"
    mkdir -p "$build/releases"
    mv -f "$staging/$zip" "$build/releases/$zip"
    printf '%s\n' "$build/releases/$zip"
    exit 0
fi

if [[ "$mode" == --export ]]; then
    build_number=$2
    mkdir -p "$build/exports"
    staging=$(mktemp -d "$build/.archive.XXXXXXXX")
    trap 'rm -rf -- "$staging"' EXIT
    archive="$staging/Account Swapper.xcarchive"
    "${xcode[@]}" -derivedDataPath "$staging/DerivedData" -archivePath "$archive" \
        CURRENT_PROJECT_VERSION="$build_number" CODE_SIGNING_ALLOWED=NO archive

    info="$archive/Products/Applications/Account Swapper.app/Contents/Info.plist"
    if [[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$info") != io.forit.accountswapper ||
          $(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$info") != "$build_number" ]]; then
        printf 'Archive bundle ID or build number did not match.\n' >&2
        exit 65
    fi
    zip="AccountSwapper-$build_number.xcarchive.zip"
    /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$archive" "$staging/$zip"
    mv -f "$staging/$zip" "$build/exports/$zip"
    printf '%s\n' "$build/exports/$zip"
    exit 0
fi

if [[ "$mode" == --check ]]; then
    xcrun swiftc Sources/Account.swift Tests/main.swift -o "$build/account-tests"
    "$build/account-tests"
fi

"${xcode[@]}" -derivedDataPath "$build/DerivedData" \
    CODE_SIGNING_ALLOWED=NO build

app="$build/DerivedData/Build/Products/Release/Account Swapper.app"
codesign --force --sign - --options runtime --entitlements Resources/AccountSwapper.entitlements "$app"
codesign --verify --strict "$app"

if [[ "$mode" == --install ]]; then
    mkdir -p "$HOME/Applications"
    target="$HOME/Applications/Account Swapper.app"
    if [[ -e "$target/Contents/_MASReceipt/receipt" || -e '/Applications/Account Swapper.app/Contents/_MASReceipt/receipt' ]]; then
        printf 'The Mac App Store copy of Account Swapper is already installed.\n' >&2
        exit 73
    fi
    if [[ -e "$target" ]]; then
        bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$target/Contents/Info.plist")
        if [[ "$bundle_id" != io.forit.accountswapper ]]; then
            printf 'The install destination belongs to another app: %s\n' "$target" >&2
            exit 73
        fi
    fi
    staging=$(mktemp -d "$HOME/Applications/.account-swapper.XXXXXXXX")
    staged_app="$staging/Account Swapper.app"
    backup="$staging/Previous Account Swapper.app"
    ditto "$app" "$staged_app"
    codesign --verify --strict "$staged_app"
    if [[ -e "$target" ]]; then mv "$target" "$backup"; fi
    if ! mv "$staged_app" "$target"; then
        if [[ -e "$backup" && ! -e "$target" ]]; then mv "$backup" "$target"; fi
        exit 73
    fi
    if [[ -e "$backup" ]]; then
        printf 'Previous local build kept at %s\n' "$backup"
    else
        rmdir "$staging"
    fi
    printf '%s\n' "$target"
else
    printf '%s\n' "$app"
fi
