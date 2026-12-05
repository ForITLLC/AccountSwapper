# Account Swapper

Account Swapper Desktop switches between accounts already signed in to the Microsoft Teams desktop app. Press **Control–Option–Command–S** to switch to the next account, or choose a specific account from the menu bar. The app is free and open source.

Account Swapper is independent and is not affiliated with Microsoft.

## Set up the desktop edition

1. Open Account Swapper Desktop and choose **Request Access** to allow macOS Accessibility. The app also has an **Open Accessibility Settings** button.
2. Choose **Add Account** for each account you already signed in to in Teams. Use the address shown in the Teams Dock menu. Give each account a letter or digit if you want a one-key selection while the Account Swapper menu is open.
3. Record your preferred **Switch to Next Account** shortcut. A single function key works when macOS makes it available.

Account Swapper Desktop chooses the account through the Teams Dock menu and verifies the result from the active Teams window. If Teams does not show the account address in that window, the app reports that it could not confirm the switch.

## Safari web edition

The sandboxed edition opens separately signed-in Safari web apps for Teams. The desktop edition is the one that changes the account inside the Microsoft Teams desktop app.

1. Open Teams on the web in Safari on macOS 14 or later. Choose **File → Add to Dock** and name the web app after the account. Repeat with a different name for each account.
2. Open the web apps and sign in to the intended account in each one. Complete any sign-in steps in the web app itself.
3. Open **Manage Accounts** in the Account Swapper menu and choose **Add Web App** for each one. Move accounts up or down to change the shortcut order.

Each shortcut opens its own Safari web app. The menu’s check mark identifies the last web app opened by Account Swapper. If a session has expired, sign in again in that web app. Your organization’s Microsoft sign-in policy must allow access in the web app. Account Swapper works with the web version of Teams and cannot change the active identity in the Microsoft Teams desktop client.

## Raycast and Tinycast

Turn on **Allow launcher commands** in Account Swapper Desktop. The [launcher extension](raycast/) sends two local URLs to the desktop edition. The launchers do not need Microsoft sign-ins or a separate account list.

| Command | URL |
| --- | --- |
| Switch to Next Account | `forit-account-swapper-desktop://next` |
| List Accounts | `forit-account-swapper-desktop://accounts` |

## Build from source

On a Mac with Xcode installed, run `./install.sh --desktop-check` to build a locally signed desktop test copy and check title matching and URL handling. For a Developer ID release, run `./install.sh --desktop-release 42` with an existing signing identity in `ACCOUNT_SWAPPER_SIGN_IDENTITY` and an existing notarization profile in `ACCOUNT_SWAPPER_NOTARY_PROFILE`. The resulting zip is in `build/releases/`.

Run `./install.sh --check` to build a locally signed Safari edition and check account order and URL handling. The project also opens in Xcode.

To prepare a Release archive for separate signing, run `./install.sh --export 42`, replacing `42` with your build number. It creates `build/exports/AccountSwapper-42.xcarchive.zip`.

Account settings stay on your Mac. See the [privacy policy](PRIVACY.md).

Released under the [MIT License](LICENSE).
