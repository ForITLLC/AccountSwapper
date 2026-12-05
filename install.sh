#!/bin/bash
set -euo pipefail

cd -- "$(dirname -- "$0")"
mode=${1:---build}
case "$mode" in
    --build|--install|--check) ;;
    *) printf 'Usage: %s [--build | --check | --install]\n' "$0" >&2; exit 64 ;;
esac

if ! command -v xcodebuild >/dev/null; then
    printf 'Building Account Swapper requires Xcode on macOS.\n' >&2
    exit 69
fi

build="$PWD/build"
mkdir -p "$build"
if [[ "$mode" == --check ]]; then
    xcrun swiftc Sources/Account.swift Tests/main.swift -o "$build/account-tests"
    "$build/account-tests"
fi

xcodebuild -project AccountSwapper.xcodeproj -scheme AccountSwapper -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$build/DerivedData" \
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
