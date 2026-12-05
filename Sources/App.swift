import AppKit
import SwiftUI

@main enum Main {
    @MainActor static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = AccountStore()
    private var statusItem: NSStatusItem?
    private var accountsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: "Account Swapper")
        item.button?.toolTip = "Account Swapper"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        store.onNeedsAttention = { [weak self] in self?.showAccounts() }
        store.registerShortcut()
        if store.accounts.isEmpty { showAccounts() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showAccounts()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let command = urls.lazy.compactMap(LauncherCommand.init(url:)).first else { return }
        guard store.allowLauncherCommands else { return store.launcherCommandsDisabled() }
        switch command {
        case .next: store.openNext()
        case .accounts: showAccounts()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        addItem("Open Next Account", action: #selector(openNext), to: menu)
        if let previous = store.previous, previous != store.lastOpened,
           store.accounts.contains(where: { $0.id == previous }) {
            addItem("Open Previous Account", action: #selector(openPrevious), to: menu)
        }
        if !store.accounts.isEmpty {
            menu.addItem(.separator())
            for account in store.accounts {
                let item = addItem(account.name, action: #selector(openAccount(_:)), to: menu)
                item.representedObject = account.id.uuidString
                item.state = store.lastOpened == account.id ? .on : .off
                if item.state == .on { item.toolTip = "Last opened" }
            }
        }
        menu.addItem(.separator())
        addItem("Manage Accounts…", action: #selector(showAccounts), to: menu)
        addItem("About Account Swapper", action: #selector(showAbout), to: menu)
        addItem("Quit Account Swapper", action: #selector(quit), key: "q", to: menu)
    }

    @discardableResult
    private func addItem(_ title: String, action: Selector, key: String = "", to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func showAccounts() {
        if accountsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 515, height: 385),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
            )
            window.title = "Account Swapper"
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: AccountsView(store: store))
            if !window.setFrameUsingName("Accounts") { window.center() }
            window.setFrameAutosaveName("Accounts")
            accountsWindow = window
        }
        NSApp.activate()
        accountsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func openNext() { store.openNext() }

    @objc private func openPrevious() { store.openPrevious() }

    @objc private func openAccount(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let account = store.accounts.first(where: { $0.id.uuidString == id }) else { return }
        store.open(account)
    }

    @objc private func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: "Account Swapper is an independent app and is not affiliated with Microsoft."),
        ])
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
