import AppKit
import Combine
import UniformTypeIdentifiers

@MainActor
final class AccountStore: ObservableObject {
    @Published private(set) var accounts: [Account]
    @Published private(set) var lastOpened: UUID?
    @Published private(set) var previous: UUID?
    @Published private(set) var opening = false
    @Published private(set) var message: String?
    @Published private(set) var shortcut: Shortcut?
    @Published private(set) var shortcutProblem: String?
    @Published private(set) var removedAccount: Account?
    @Published var allowLauncherCommands: Bool {
        didSet { defaults.set(allowLauncherCommands, forKey: "AllowLauncherCommands") }
    }

    var onNeedsAttention: (() -> Void)?
    private let defaults = UserDefaults.standard
    private var removedIndex = 0
    private lazy var globalShortcut = GlobalShortcut { [weak self] in self?.openNext() }

    var canOpenPrevious: Bool {
        accounts.count > 1 && accounts.contains(where: { $0.id == previous && $0.id != lastOpened })
    }

    init() {
        let preferences = UserDefaults.standard
        let roster = preferences.data(forKey: "Accounts")
        accounts = roster.flatMap { try? JSONDecoder().decode([Account].self, from: $0) } ?? []
        lastOpened = preferences.string(forKey: "LastOpened").flatMap(UUID.init(uuidString:))
        previous = preferences.string(forKey: "Previous").flatMap(UUID.init(uuidString:))
        allowLauncherCommands = preferences.bool(forKey: "AllowLauncherCommands")
        if let record = preferences.data(forKey: "Shortcut") {
            shortcut = try? JSONDecoder().decode(Shortcut.self, from: record)
            if shortcut == nil { shortcutProblem = "The saved shortcut could not be read. Record a new shortcut." }
        } else if !preferences.bool(forKey: "ShortcutCleared") {
            shortcut = .standard
        }
        if roster != nil && accounts.isEmpty {
            message = "No saved accounts could be loaded. Add a web app to set up your accounts."
        }
    }

    func registerShortcut() {
        if let shortcut {
            shortcutProblem = globalShortcut.register(shortcut) ? nil : "\(shortcut.display) is unavailable. Record another shortcut."
        }
        if shortcutProblem != nil { onNeedsAttention?() }
    }

    func beginRecordingShortcut() {
        globalShortcut.clear()
    }

    func finishRecordingShortcut(_ choice: Shortcut?) {
        guard let choice else { return registerShortcut() }
        guard globalShortcut.register(choice) else {
            let restored = shortcut.map { globalShortcut.register($0) } ?? false
            shortcutProblem = restored ? "\(choice.display) is unavailable. Your previous shortcut is still active."
                : "\(choice.display) is unavailable. Record another shortcut."
            return
        }
        shortcut = choice
        shortcutProblem = nil
        defaults.set(try? JSONEncoder().encode(choice), forKey: "Shortcut")
        defaults.removeObject(forKey: "ShortcutCleared")
    }

    func clearShortcut() {
        globalShortcut.clear()
        shortcut = nil
        shortcutProblem = nil
        defaults.removeObject(forKey: "Shortcut")
        defaults.set(true, forKey: "ShortcutCleared")
    }

    func chooseWebApp(replacing existing: Account? = nil) {
        let panel = NSOpenPanel()
        panel.title = existing == nil ? "Add a Safari Web App" : "Choose a Replacement Web App"
        panel.message = "Choose the web app you created in Safari and signed in to for this account."
        panel.prompt = "Choose"
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        if let home = NSHomeDirectoryForUser(NSUserName()) {
            panel.directoryURL = URL(fileURLWithPath: home, isDirectory: true).appendingPathComponent("Applications", isDirectory: true)
        }
        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.saveWebApp(url, replacing: existing)
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: window, completionHandler: completion)
        } else {
            panel.begin(completionHandler: completion)
        }
    }

    private func saveWebApp(_ url: URL, replacing existing: Account?) {
        guard let identifier = Self.bundleIdentifier(at: url),
              identifier.hasPrefix("com.apple.Safari.WebApp.") else {
            message = "Choose an app created with Safari’s File → Add to Dock."
            return
        }
        guard !accounts.contains(where: { $0.bundleIdentifier == identifier && $0.id != existing?.id }) else {
            message = "That web app is already on your account list."
            return
        }
        do {
            let bookmark = try Self.bookmark(for: url)
            if let existing, let index = accounts.firstIndex(where: { $0.id == existing.id }) {
                accounts[index].bundleIdentifier = identifier
                accounts[index].bookmark = bookmark
            } else if existing == nil {
                accounts.append(Account(id: UUID(), name: url.deletingPathExtension().lastPathComponent,
                                        bundleIdentifier: identifier, bookmark: bookmark))
            }
            message = nil
            saveAccounts()
        } catch {
            message = "The web app could not be saved. Choose it again."
        }
    }

    private static func bookmark(for url: URL) throws -> Data {
        try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                             includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private static func bundleIdentifier(at url: URL) -> String? {
        let plist = url.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return info["CFBundleIdentifier"] as? String
    }

    func rename(_ account: Account, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[index].name = name
        saveAccounts()
    }

    func move(_ account: Account, by offset: Int) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }),
              accounts.indices.contains(index + offset) else { return }
        accounts.swapAt(index, index + offset)
        saveAccounts()
    }

    func remove(_ account: Account) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        removedIndex = index
        removedAccount = accounts.remove(at: index)
        saveAccounts()
    }

    func undoRemoval() {
        guard let account = removedAccount else { return }
        defer { removedAccount = nil }
        if !accounts.contains(where: { $0.bundleIdentifier == account.bundleIdentifier }) {
            accounts.insert(account, at: min(removedIndex, accounts.count))
            saveAccounts()
        } else {
            message = "This web app is already on your account list."
        }
    }

    private func saveAccounts() {
        if accounts.isEmpty {
            defaults.removeObject(forKey: "Accounts")
        } else {
            defaults.set(try? JSONEncoder().encode(accounts), forKey: "Accounts")
        }
    }

    func openNext() {
        guard let account = nextAccount(in: accounts, after: lastOpened) else {
            message = "Add a web app for each account you want to switch to."
            onNeedsAttention?()
            return
        }
        open(account)
    }

    func openPrevious() {
        guard canOpenPrevious, let account = accounts.first(where: { $0.id == previous }) else { return }
        open(account)
    }

    func open(_ account: Account) {
        guard !opening else { return }
        opening = true
        message = nil
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: account.bookmark, options: [.withSecurityScope, .withoutUI],
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else {
            openFailed(account)
            return
        }
        guard Self.bundleIdentifier(at: url) == account.bundleIdentifier else {
            url.stopAccessingSecurityScopedResource()
            openFailed(account)
            return
        }
        let refreshed = stale ? try? Self.bookmark(for: url) : nil
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] application, error in
            url.stopAccessingSecurityScopedResource()
            let succeeded = application != nil && error == nil
            DispatchQueue.main.async {
                guard let self else { return }
                guard succeeded else { return self.openFailed(account) }
                defer { self.opening = false }
                guard let index = self.accounts.firstIndex(where: { $0.id == account.id }),
                      self.accounts[index].bookmark == account.bookmark else { return }
                if let refreshed {
                    self.accounts[index].bookmark = refreshed
                    self.saveAccounts()
                }
                if self.lastOpened != account.id {
                    self.previous = self.lastOpened
                    self.lastOpened = account.id
                    self.defaults.set(self.previous?.uuidString, forKey: "Previous")
                    self.defaults.set(account.id.uuidString, forKey: "LastOpened")
                }
            }
        }
    }

    private func openFailed(_ account: Account) {
        opening = false
        message = "Couldn’t open \(account.name). Use Choose Replacement if the web app moved or was removed."
        onNeedsAttention?()
    }

    func launcherCommandsDisabled() {
        message = "Turn on Allow launcher commands to use the Raycast or Tinycast extension."
        onNeedsAttention?()
    }
}
