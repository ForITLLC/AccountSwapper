# Account Swapper design

This is the only current design of Account Swapper. It describes the code on `main` and the release records as read on December 24, 2026. "Not known" means that no source proved it. Dates are in UTC.

## 1. What it is for

Account Swapper is a macOS menu bar app for people who use more than one Microsoft Teams account on one Mac. One key press goes to the next account.

There are two editions, built from the same source:

| | Account Swapper Desktop | Account Swapper (web edition) |
| --- | --- | --- |
| What it does | Changes the account inside the Microsoft Teams desktop app | Opens a separate Safari web app for each account |
| How people will get it | Free download outside the App Store | Mac App Store, as "Account Swapper for Teams", USD 0.99 |
| Bundle ID | `io.forit.accountswapper.desktop` | `io.forit.accountswapper` |
| Sandboxed | No | Yes |
| State | Signed and notarized, not public | Uploaded to Apple, not submitted for review |

The source is open under the MIT License. The app is not affiliated with Microsoft.

**Owner:** ForIT.

## 2. How it is built

Both editions are one Swift app (AppKit and SwiftUI) for macOS 14 or later. It has no server part. The compiler flag `DESKTOP_TEAMS` selects the desktop edition.

| Part | Job |
| --- | --- |
| [App.swift](Sources/App.swift) | Menu bar item, accounts window, and the links that launchers open |
| [Shortcut.swift](Sources/Shortcut.swift) | Records and registers the global shortcut |
| [TeamsDesktop.swift](Sources/TeamsDesktop.swift), [DesktopAccountsView.swift](Sources/DesktopAccountsView.swift) | Desktop edition: switching, account list and settings |
| [AccountStore.swift](Sources/AccountStore.swift), [AccountsView.swift](Sources/AccountsView.swift) | Web edition: opening web apps, account list and settings |
| [Account.swift](Sources/Account.swift) | Account order and the check of launcher links |
| [raycast/](raycast/) | Raycast extension with two commands |
| [install.sh](install.sh), [tools/](tools/) | Build, signing, packaging and Store pictures |

**A switch in the desktop edition**

1. The user presses the shortcut (Control–Option–Command–S by default), picks an account in the menu, or uses a launcher command.
2. The app reads the title of the active Teams window to find the current account. It opens Teams if Teams has no window.
3. It opens the Teams menu in the Dock and presses the row with the next account's address.
4. It reads the window title again. It reports success only if the title shows the chosen address. Otherwise it shows an error.

This needs the macOS Accessibility permission. It also depends on the Dock menu and window title that Teams shows, so a Teams update can break it.

**A switch in the web edition** opens the next Safari web app that the user added. The app knows only that macOS opened it. It does not check which account is signed in.

**Launchers.** Raycast and Tinycast open one of two links: `forit-account-swapper-desktop://next` or `forit-account-swapper-desktop://accounts`. The app ignores links with anything added to them. Links work only after **Allow launcher commands** is on, and it is off by default. When it is on, any app on the Mac can open these links. The web edition has the same two links under `forit-account-swapper://`.

The app must be running for the shortcut to work. It does not start itself at login.

## 3. Data and connections

All data stays on the Mac, in the app's own macOS preferences (`UserDefaults`), under the bundle ID.

| Edition | What it stores |
| --- | --- |
| Both | Shortcut, launcher setting, window position |
| Desktop | For each account: name, Teams address, optional menu key; and the order |
| Web | For each account: name, web app ID, read-only reference to the web app; the order; the last two accounts opened |

The desktop edition keeps the last confirmed account in memory only. Neither edition stores passwords or sign-ins. Teams and Safari keep those.

| The app talks to | How |
| --- | --- |
| Microsoft Teams and the Dock (desktop edition) | macOS Accessibility, on the same Mac |
| Safari web apps (web edition) | Asks macOS to open them |
| Raycast, Tinycast | They open the app's links |

The source has no network code. The app sends nothing to ForIT and has no analytics. See the [privacy policy](PRIVACY.md).

## 4. How it is released and put back

**Source.** The public source is [ForITLLC/AccountSwapper](https://github.com/ForITLLC/AccountSwapper) on GitHub. A merge to `main` releases nothing: the repository has no workflows.

**What is out now**

| Edition | Build | Source commit | State |
| --- | --- | --- | --- |
| Desktop | 1.0 (1) | `d77abd60` | Notarized December 5, 2026. No public download. |
| Web | 1.0 (1) | `ce5fc32a` | Uploaded to Apple December 5, 2026. Not submitted for review, not in the App Store. |

The app source on `main` is the same as in the desktop build. It is newer than the web build.

**Commands.** These run on a Mac with Xcode. The [README](README.md#build-from-source) lists the signing inputs.

| Step | Command |
| --- | --- |
| Test build, desktop | `./install.sh --desktop-check` |
| Test build, web | `./install.sh --check` |
| Desktop release: sign, notarize, zip | `./install.sh --desktop-release BUILD` |
| Web archive, unsigned | `./install.sh --export BUILD` |
| Web installer, signed for the Store | `./install.sh --store-package BUILD ARCHIVE_ZIP SHA256` |
| Store pictures | See the [picture guide](Tests/StoreShots/README.md) |

ForIT runs the release commands on its own Mac build service, which accepts only registered commits. Upload to App Store Connect is a separate step, and its exact command is not known.

**Open holds**

- The desktop download and the App Store submission wait for proof of a switch between two real Teams accounts. No test has shown such a switch yet.
- The Raycast extension is a draft request in Raycast's store ([34458](https://github.com/raycast/extensions/pull/34458)). It waits for the public download.

**Putting it back**

- *Source:* revert the merge on `main`.
- *Desktop app:* there is no older signed build to return to. To stop using it, quit it and remove it. Teams keeps its sign-ins.
- *Local web build:* `./install.sh --install` keeps the previous copy and prints where it is.
- *App Store:* nothing is live, so there is nothing to put back.

## 5. How it is watched

Nothing watches the app from outside. It sends no reports, writes no log of its own, and the repository has no automatic checks.

- **It works:** the accounts window says "Teams confirmed" with the account name, and the menu shows a check mark. In the web edition the check mark means only "last opened".
- **It does not work:** the accounts window opens with the reason, for example a missing permission, an account that is not in the Teams menu, or a shortcut that another app uses. Only the person at that Mac sees this. ForIT hears of it only if they say so.
- **Before a release:** `--check` and `--desktop-check` test account order, launcher links and, for the desktop edition, reading the account from a window title. They do not switch accounts in Teams.

Who answers reports from the public is not known.

## 6. Decisions

| Date | What | Why | Who decided |
| --- | --- | --- | --- |
| Dec 5, 2026 | Turn an earlier Teams switcher script into an open source Mac app with one key press, at USD 0.99 in the App Store | The script already did the job | Owner |
| Dec 5, 2026 | The web edition opens separate Safari web apps and stays in the sandbox | No documented way was found for a sandboxed app to change the account in the Teams desktop app | Project team |
| Dec 5, 2026 | A separate desktop edition, free and notarized, changes the account in Teams itself | Store apps must be sandboxed, and a sandboxed app cannot control another app through Accessibility | Project team |
| Dec 5, 2026 | Ship both editions | Only the desktop edition can change the account in the Teams app, and only the web edition can be in the App Store | Project team |
| Dec 5, 2026 | No public desktop download and no Store submission before a proven switch between two real accounts | No test had shown the app switching real accounts | Project team |

A change to how the product works also changes this file in the same pull request.
