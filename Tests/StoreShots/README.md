# Mac App Store screenshot test

Run the installed-app test in an isolated guest as `forit-gui-test`, with that user on the guest console. Install and verify the signed Store candidate before running the test. Set the guest display to 1280 × 800, 1440 × 900, 2560 × 1600, or 2880 × 1800 captured pixels. Leave the guest desktop clear of unrelated windows and notifications.

```sh
./install.sh --store-shots "/Applications/Account Swapper.app" /private/path/to/empty-output
```

The test project builds an XCTest runner and uses the installed candidate unchanged. The runner passes the Teams Work and Teams Projects records and each appearance as launch arguments. Those fixture records have empty bookmarks, so this test checks the installed app's rendered menu and account manager. Account setup and live Teams switching have separate acceptance tests. The argument defaults leave the user's persistent account records and system appearance in place.

On success the output contains four full-display opaque RGB PNGs and `manifest.json` with their dimensions, file hashes, capture times, appearance and installed bundle metadata. `StoreShots.xcresult` records the test outcome. The captures use the original display dimensions and composition. If XCTest encodes an alpha channel, the runner re-encodes the opaque display pixels as RGB for Apple.
