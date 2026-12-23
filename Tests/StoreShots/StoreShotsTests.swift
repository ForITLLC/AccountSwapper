import AppKit
import CryptoKit
import ImageIO
import UniformTypeIdentifiers
import XCTest

final class StoreShotsTests: XCTestCase {
    private let labels = ["Teams Work", "Teams Projects"]
    private let storeBundleID = "io.forit.accountswapper"
    private let desktopBundleID = "io.forit.accountswapper.desktop"

    func testInstalledApp() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        let appearance = try XCTUnwrap(environment["ACCOUNT_SWAPPER_SHOTS_APPEARANCE"])
        XCTAssertTrue(["light", "dark"].contains(appearance))
        let appURL = URL(fileURLWithPath: try XCTUnwrap(environment["ACCOUNT_SWAPPER_SHOTS_APP"]))
        let bundle = try XCTUnwrap(Bundle(url: appURL))
        let bundleID = try XCTUnwrap(bundle.bundleIdentifier)
        XCTAssertTrue([storeBundleID, desktopBundleID].contains(bundleID), "Unexpected app: \(bundleID)")
        let desktop = bundleID == desktopBundleID
        let name = desktop ? "Account Swapper Desktop" : "Account Swapper"
        let version = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        let build = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
        XCTAssertTrue(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty,
                      "Quit the existing Account Swapper instance before the guest test.")

        let accounts: Data
        if desktop {
            // The app stores keys in lowercase and shows them in uppercase.
            accounts = try JSONEncoder().encode([
                DesktopAccount(id: UUID(), name: labels[0], address: "work@example.com", key: "w"),
                DesktopAccount(id: UUID(), name: labels[1], address: "projects@example.com", key: "p"),
            ])
        } else {
            accounts = try JSONEncoder().encode(labels.enumerated().map { index, label in
                Account(id: UUID(), name: label, bundleIdentifier: "com.apple.Safari.WebApp.StoreShots\(index)",
                        bookmark: Data())
            })
        }
        let app = XCUIApplication(url: appURL)
        addTeardownBlock {
            if app.state != .notRunning { app.terminate() }
        }
        app.launchArguments = [desktop ? "-DesktopAccounts" : "-Accounts", "<\(hex(accounts))>",
                               "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        XCTAssertEqual(running.map { $0.bundleURL?.resolvingSymlinksInPath() }, [appURL.resolvingSymlinksInPath()])

        let status = app.statusItems[name]
        XCTAssertTrue(status.waitForExistence(timeout: 20), "\(name) status item did not appear.")
        let manage = app.menuItems["Manage Accounts…"]
        let window = app.windows[name]
        if desktop {
            // Check access before the first capture, then close the window to leave the menu capture clear.
            status.click()
            XCTAssertTrue(manage.waitForExistence(timeout: 10))
            manage.click()
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            requireAccessibilityAccess(in: window)
            window.buttons[XCUIIdentifierCloseWindow].click()
            XCTAssertTrue(window.waitForNonExistence(timeout: 10), "The Manage Accounts window did not close.")
        }
        status.click()
        XCTAssertTrue(manage.waitForExistence(timeout: 10))
        for label in labels { XCTAssertTrue(app.menuItems[label].exists) }
        let menuBrightness = try brightness(of: decode(manage.screenshot().pngRepresentation))
        let menu = try capture("menu", appearance: appearance)

        manage.click()
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        for label in labels { XCTAssertTrue(window.staticTexts[label].exists) }
        XCTAssertTrue(window.buttons[desktop ? "Add Account…" : "Add Web App…"].exists)
        let windowBrightness = try brightness(of: decode(window.screenshot().pngRepresentation))
        let accountsWindow = try capture("manage-accounts", appearance: appearance)
        let manifest = Manifest(bundleIdentifier: bundleID, version: version, build: build,
                                macOSVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                                fixtureLabels: labels, captures: [menu, accountsWindow],
                                menuBrightness: menuBrightness, windowBrightness: windowBrightness,
                                reportedAppearance: UserDefaults.standard.string(forKey: "AppleInterfaceStyle") ?? "Light",
                                previewCDHash: environment["ACCOUNT_SWAPPER_SHOTS_PREVIEW_CDHASH"],
                                sourcePackageSHA256: environment["ACCOUNT_SWAPPER_SHOTS_SOURCE_PACKAGE_SHA256"],
                                desktopCDHash: environment["ACCOUNT_SWAPPER_SHOTS_DESKTOP_CDHASH"])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        attach(try encoder.encode(manifest), as: .json, named: "store-shots-metadata-\(appearance)")
    }

    /// Reads the switch controls without pressing them.
    private func requireAccessibilityAccess(in window: XCUIElement) {
        let message = "Allow Account Swapper Desktop under Accessibility in the guest before taking pictures."
        for label in labels {
            let button = window.buttons["Switch to \(label)"]
            XCTAssertTrue(button.waitForExistence(timeout: 10), "The Switch button for \(label) did not appear.")
            XCTAssertTrue(button.isEnabled, message)
        }
        XCTAssertFalse(window.staticTexts["Accessibility"].exists, message)
        XCTAssertFalse(window.buttons["Request Access"].exists, message)
    }

    /// Matches the records the desktop edition reads from its DesktopAccounts default.
    private struct DesktopAccount: Encodable {
        let id: UUID
        let name: String
        let address: String
        let key: String
    }

    private struct Manifest: Encodable {
        let bundleIdentifier: String
        let version: String
        let build: String
        let macOSVersion: String
        let fixtureLabels: [String]
        let captures: [Capture]
        let menuBrightness: Double
        let windowBrightness: Double
        let reportedAppearance: String
        let previewCDHash: String?
        let sourcePackageSHA256: String?
        let desktopCDHash: String?
    }

    private struct Capture: Encodable {
        let filename: String
        let scene: String
        let appearance: String
        let width: Int
        let height: Int
        let capturedUTC: String
        let sha256: String
        let bytes: Int
    }

    private func capture(_ scene: String, appearance: String) throws -> Capture {
        let original = XCUIScreen.main.screenshot().pngRepresentation
        let screenshot = try decode(original)
        let width = screenshot.width
        let height = screenshot.height
        let acceptedSizes = [1280: 800, 1440: 900, 2560: 1600, 2880: 1800]
        XCTAssertEqual(acceptedSizes[width], height, "Set a supported Mac screenshot resolution in the guest.")
        let name = "\(scene)-\(appearance.lowercased())"
        let png = try opaqueRGB(original, image: screenshot)
        attach(png, as: .png, named: "store-shot-\(name)")
        return Capture(filename: "\(name).png", scene: scene, appearance: appearance.lowercased(),
                       width: width, height: height, capturedUTC: ISO8601DateFormatter().string(from: Date()),
                       sha256: hex(SHA256.hash(data: png)), bytes: png.count)
    }

    private func attach(_ data: Data, as type: UTType, named name: String) {
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: type.identifier)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func decode(_ png: Data) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func opaqueRGB(_ original: Data, image: CGImage) throws -> Data {
        // The display capture is opaque. Encode its original dimensions as RGB for App Store Connect.
        if original.count > 25 && original[24] == 8 && original[25] == 2 { return original }
        let sRGB = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let colorSpace = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? sRGB
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
                                            bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let png = data as Data
        XCTAssertTrue(png.count > 25 && png[24] == 8 && png[25] == 2, "Capture must be an opaque RGB PNG.")
        return png
    }

    private func brightness(of image: CGImage) throws -> Double {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let sample = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                           bytesPerRow: 4, space: colorSpace,
                                           bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        sample.interpolationQuality = .high
        sample.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let pixel = try XCTUnwrap(sample.data).assumingMemoryBound(to: UInt8.self)
        return (0.2126 * Double(pixel[0]) + 0.7152 * Double(pixel[1]) + 0.0722 * Double(pixel[2])) / 255
    }

    private func hex<T: Sequence>(_ bytes: T) -> String where T.Element == UInt8 {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}
