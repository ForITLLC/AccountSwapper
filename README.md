# Account Swapper

Account Swapper is a macOS menu bar app for moving between Microsoft Teams web accounts. Press **Control–Option–Command–S** to open the next account, or choose an account from the menu bar. Set your own shortcut under **Manage Accounts**, including a single function key when macOS makes it available.

Account Swapper is independent and is not affiliated with Microsoft.

## Set up your accounts

1. Open Teams on the web in Safari on macOS 14 or later. Choose **File → Add to Dock** and name the web app after the account. Repeat with a different name for each account.
2. Open the web apps and sign in to the intended account in each one. Complete any sign-in steps in the web app itself.
3. Open **Manage Accounts** in the Account Swapper menu and choose **Add Web App** for each one. Move accounts up or down to change the shortcut order.

Each shortcut opens its own Safari web app. The menu’s check mark identifies the last web app opened by Account Swapper. If a session has expired, sign in again in that web app. Your organization’s Microsoft sign-in policy must allow access in the web app. Account Swapper works with the web version of Teams and cannot change the active identity in the Microsoft Teams desktop client.

## Raycast and Tinycast

Turn on **Allow launcher commands** in **Manage Accounts**. The [launcher extension](raycast/) sends two local URLs to Account Swapper. The launchers do not need Microsoft sign-ins or a separate account list.

| Command | URL |
| --- | --- |
| Open Next Account | `forit-account-swapper://next` |
| List Accounts | `forit-account-swapper://accounts` |

## Build from source

On a Mac with Xcode installed, run `./install.sh --check` to build a locally signed copy and check the account order and URL handling. Run `./install.sh --install` to install a local copy in your Applications folder. You can also open `AccountSwapper.xcodeproj` in Xcode. If local re-signing invalidates a saved web app reference, use **Choose Replacement** to select it again.

To prepare a Release archive for separate signing, run `./install.sh --export 42`, replacing `42` with your build number. It creates `build/exports/AccountSwapper-42.xcarchive.zip`.

Account names, a shortcut, and bookmarks for the web apps you choose remain in the app’s local settings. See the [privacy policy](PRIVACY.md).

Released under the [MIT License](LICENSE).
