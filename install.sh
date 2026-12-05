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
codesign --force --sign - --entitlements Resources/AccountSwapper.entitlements "$app"
codesign --verify --strict "$app"

if [[ "$mode" == --install ]]; then
    mkdir -p "$HOME/Applications"
    target="$HOME/Applications/Account Swapper.app"
    if [[ -e "$target/Contents/_MASReceipt/receipt" ]]; then
        printf 'The Mac App Store copy is already installed at %s.\n' "$target" >&2
        exit 73
    fi
    ditto "$app" "$target"
    codesign --verify --strict "$target"
    printf '%s\n' "$target"
else
    printf '%s\n' "$app"
fi
