# Mac App Store screenshot test

Run the installed-app test in an isolated guest as `forit-gui-test`, with that user on the guest console. Install and verify the signed Store candidate before running the test. Set the guest display to 1280 × 800, 1440 × 900, 2560 × 1600, or 2880 × 1800 captured pixels. Leave the guest desktop clear of unrelated windows and notifications.

```sh
./install.sh --store-shots "/Applications/Account Swapper.app" /private/path/to/empty-output
```

The test project builds an XCTest runner and uses the installed candidate unchanged. The runner passes the Teams Work and Teams Projects records as launch arguments, leaving persistent account records in place. The fixture records have empty bookmarks, so the test checks the installed app's rendered menu and account manager. Account setup and live Teams switching have separate acceptance tests. The runner selects each appearance in the guest's System Settings and restores the prior selection during teardown.

On success the output contains four full-display opaque RGB PNGs and `manifest.json` with their dimensions, file hashes, capture times, appearance and installed bundle metadata. The test records these files as attachments in `StoreShots.xcresult`. The launcher checks the PNGs against the manifest, which records the read-back appearance preference and brightness measurements. Visually confirm distinct light and dark appearances before selecting files for the App Store. The captures use the original display dimensions and composition. If XCTest encodes an alpha channel, the runner re-encodes the opaque display pixels as RGB for Apple.

If direct launch of the Store-signed app is refused and the guest has no TestFlight install, the signing operator can prepare a capture preview from the Apple-validated installer in an approved Developer ID job.

```sh
./install.sh --store-preview /private/path/to/AccountSwapper-1.pkg STORE_PACKAGE_SHA256
```

Use `FORIT_CODESIGN_IDENTITY` and `FORIT_CODESIGN_KEYCHAIN` for that job's approved signing inputs. The command copies the signed payload, changes its signature for guest capture, and checks that the executable without its signature and the app resources match the original. It returns a receipt and ZIP under `build/store-preview/`. Keep the preview private and use the original eligible build for Apple submission.

To capture the installed preview, pass its verified `previewCDHash` as `ACCOUNT_SWAPPER_STORE_SHOTS_PREVIEW_CDHASH` and `storePackageSHA256` as `ACCOUNT_SWAPPER_STORE_SHOTS_SOURCE_PACKAGE_SHA256`, then run `--store-shots` as above. The screenshot manifest records both values so the resulting images retain their signing provenance.
