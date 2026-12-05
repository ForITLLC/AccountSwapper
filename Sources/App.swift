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
#if DESKTOP_TEAMS
    private let store = DesktopAccountStore()
    private let name = "Account Swapper Desktop"
    private let nextLabel = "Switch to Next Account"
    private let previousLabel = "Switch to Previous Account"
#else
    private let store = AccountStore()
    private let name = "Account Swapper"
    private let nextLabel = "Open Next Account"
    private let previousLabel = "Open Previous Account"
#endif
    private var statusItem: NSStatusItem?
    private var accountsWindow: NSWindow?

    override init() {
        super.init()
        store.onNeedsAttention = { [weak self] in self?.showAccounts() }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        let mainMenu = NSMenu()
        let appMenu = NSMenu()
        addItem("About \(name)", action: #selector(showAbout), to: appMenu)
        appMenu.addItem(.separator())
        addItem("Quit \(name)", action: #selector(quit), key: "q", to: appMenu)
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let windowItem = NSMenuItem()
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: name)
        item.button?.toolTip = name
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        store.registerShortcut()
#if DESKTOP_TEAMS
        if store.needsSetup { showAccounts() }
#else
        if store.accounts.isEmpty { showAccounts() }
#endif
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
        addItem(nextLabel, action: #selector(openNext), to: menu)
        if store.canOpenPrevious {
            addItem(previousLabel, action: #selector(openPrevious), to: menu)
        }
        if !store.accounts.isEmpty {
            menu.addItem(.separator())
            for account in store.accounts {
                let item = addItem(account.name, action: #selector(openAccount(_:)), to: menu)
                item.representedObject = account.id.uuidString
                item.state = store.lastOpened == account.id ? .on : .off
#if DESKTOP_TEAMS
                item.keyEquivalent = account.key
                item.keyEquivalentModifierMask = []
                if item.state == .on { item.toolTip = "Last verified in Teams" }
#else
                if item.state == .on { item.toolTip = "Last opened" }
#endif
            }
        }
        menu.addItem(.separator())
        addItem("Manage Accounts…", action: #selector(showAccounts), to: menu)
        addItem("About \(name)", action: #selector(showAbout), to: menu)
        addItem("Quit \(name)", action: #selector(quit), key: "q", to: menu)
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
            window.title = name
            window.isReleasedWhenClosed = false
#if DESKTOP_TEAMS
            window.contentViewController = NSHostingController(rootView: DesktopAccountsView(store: store))
#else
            window.contentViewController = NSHostingController(rootView: AccountsView(store: store))
#endif
            if !window.setFrameUsingName("Accounts") { window.center() }
            window.setFrameAutosaveName("Accounts")
            accountsWindow = window
        }
        accountsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        if !NSApp.isActive { accountsWindow?.orderFrontRegardless() }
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
#if DESKTOP_TEAMS
        let description = "Switch accounts in the Microsoft Teams desktop app. Account Swapper is independent and is not affiliated with Microsoft."
#else
        let description = "Open separate, signed-in Safari web apps for Microsoft Teams. This edition works with Teams on the web. Account Swapper is independent and is not affiliated with Microsoft."
#endif
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(
                string: description,
                attributes: [.foregroundColor: NSColor.labelColor]
            ),
        ])
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
