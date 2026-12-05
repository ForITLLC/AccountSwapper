#if DESKTOP_TEAMS
import ApplicationServices
import SwiftUI

@MainActor
final class DesktopAccountStore: ObservableObject {
    @Published private(set) var accounts: [DesktopAccount] = []
    @Published private(set) var lastOpened: UUID?
    @Published private(set) var shortcut: Shortcut?
    @Published private(set) var shortcutProblem: String?
    @Published private(set) var message: String?
    @Published private(set) var trusted: Bool
    @Published private(set) var switching = false
    @Published private(set) var removed: DesktopAccount?
    @Published var allowLauncherCommands = UserDefaults.standard.bool(forKey: "AllowLauncherCommands") {
        didSet { UserDefaults.standard.set(allowLauncherCommands, forKey: "AllowLauncherCommands") }
    }
    var onNeedsAttention: (() -> Void)?
    private var previous: UUID?
    private var removedIndex = 0
    private lazy var globalShortcut = GlobalShortcut { [weak self] in self?.openNext() }

    init(trusted: Bool = AXIsProcessTrusted()) {
        self.trusted = trusted
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: "DesktopAccounts") {
            accounts = (try? JSONDecoder().decode([DesktopAccount].self, from: data)) ?? []
        }
        if let data = defaults.data(forKey: "Shortcut") {
            shortcut = try? JSONDecoder().decode(Shortcut.self, from: data)
        } else if !defaults.bool(forKey: "ShortcutCleared") {
            shortcut = .standard
        }
    }

    var needsSetup: Bool { accounts.isEmpty || !trusted }
    var canOpenPrevious: Bool { accounts.count > 1 && accounts.contains { $0.id == previous } }

    func refreshPermission() { trusted = AXIsProcessTrusted() }

    func requestPermission() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        trusted = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func registerShortcut() {
        guard let shortcut else { return }
        shortcutProblem = globalShortcut.register(shortcut) ? nil : "\(shortcut.display) is unavailable. Record another shortcut."
        if shortcutProblem != nil { onNeedsAttention?() }
    }

    func beginRecordingShortcut() { globalShortcut.clear() }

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
        UserDefaults.standard.set(try? JSONEncoder().encode(choice), forKey: "Shortcut")
        UserDefaults.standard.removeObject(forKey: "ShortcutCleared")
    }

    func clearShortcut() {
        globalShortcut.clear()
        shortcut = nil
        shortcutProblem = nil
        UserDefaults.standard.removeObject(forKey: "Shortcut")
        UserDefaults.standard.set(true, forKey: "ShortcutCleared")
    }

    func save(_ draft: DesktopAccount) -> String? {
        var account = draft
        account.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        account.address = draft.address.trimmingCharacters(in: .whitespacesAndNewlines)
        account.key = draft.key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sections = account.address.split(separator: "@", omittingEmptySubsequences: false)
        guard !account.name.isEmpty else { return "Enter an account name." }
        guard sections.count == 2, sections.allSatisfy({ !$0.isEmpty }),
              account.address.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            return "Enter the exact account address shown in the Teams Dock menu."
        }
        if !account.key.isEmpty && (account.key.utf8.count != 1 || !"abcdefghijklmnopqrstuvwxyz0123456789".contains(account.key)) {
            return "Use one letter or digit for the account key."
        }
        let others = accounts.filter { $0.id != account.id }
        if others.contains(where: { $0.address.caseInsensitiveCompare(account.address) == .orderedSame }) {
            return "That Teams account is already on the list."
        }
        if !account.key.isEmpty && others.contains(where: { $0.key == account.key }) {
            return "Choose a key that another account isn’t using."
        }
        if let index = accounts.firstIndex(where: { $0.id == account.id }) { accounts[index] = account }
        else { accounts.append(account) }
        saveRoster()
        return nil
    }

    func remove(_ account: DesktopAccount) {
        guard let index = accounts.firstIndex(of: account) else { return }
        removedIndex = index
        removed = accounts.remove(at: index)
        saveRoster()
    }

    func move(_ account: DesktopAccount, by offset: Int) {
        guard let index = accounts.firstIndex(of: account), accounts.indices.contains(index + offset) else { return }
        accounts.swapAt(index, index + offset)
        saveRoster()
    }

    func undoRemoval() {
        guard let account = removed else { return }
        if let issue = save(account) { message = issue }
        else if let index = accounts.firstIndex(of: account) {
            accounts.remove(at: index)
            accounts.insert(account, at: min(removedIndex, accounts.count))
            saveRoster()
        }
        removed = nil
    }

    private func saveRoster() {
        UserDefaults.standard.set(try? JSONEncoder().encode(accounts), forKey: "DesktopAccounts")
    }

    func openNext() { open(nil) }

    func openPrevious() {
        guard let account = accounts.first(where: { $0.id == previous }) else { return }
        open(account)
    }

    func open(_ account: DesktopAccount?) {
        guard !switching else { return }
        refreshPermission()
        guard !accounts.isEmpty, trusted else {
            message = trusted ? "Add the accounts already signed in to Teams." : TeamsDesktop.Failure.permission.localizedDescription
            onNeedsAttention?()
            return
        }
        switching = true
        message = "Switching in Teams…"
        let roster = accounts
        Task {
            defer { switching = false }
            do {
                let verified = try await TeamsDesktop().switchAccount(in: roster, to: account)
                if lastOpened != verified.id { previous = lastOpened }
                lastOpened = verified.id
                message = "Teams confirmed \(verified.name)."
            } catch {
                message = error.localizedDescription
                onNeedsAttention?()
            }
        }
    }

    func launcherCommandsDisabled() {
        message = "Turn on Allow launcher commands to use Raycast or Tinycast."
        onNeedsAttention?()
    }
}

struct DesktopAccountsView: View {
    @ObservedObject var store: DesktopAccountStore
    @State private var editing: DesktopAccount?
    @State private var removing: DesktopAccount?

    var body: some View {
        Form {
            if !store.trusted {
                Section("Accessibility") {
                    Text("Allow Account Swapper to choose an account in the Teams desktop app.")
                    HStack {
                        Button("Request Access") { store.requestPermission() }
                        Button("Open Accessibility Settings") { store.openAccessibility() }
                    }
                }
            }
            Section("Teams desktop accounts") {
                if store.accounts.isEmpty { Text("Add the accounts already signed in to Microsoft Teams.") }
                ForEach(store.accounts) { account in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(account.name)
                            if store.lastOpened == account.id { Text("Last verified in Teams").font(.caption) }
                        }
                        Spacer()
                        if !account.key.isEmpty {
                            Text(account.key.uppercased()).font(.system(.body, design: .monospaced))
                                .accessibilityLabel("Account menu key \(account.key.uppercased())")
                        }
                        Button("Switch") { store.open(account) }
                            .disabled(!store.trusted || store.switching)
                            .accessibilityLabel("Switch to \(account.name)")
                        Menu {
                            Button("Edit…") { editing = account }
                            Button("Move Up") { store.move(account, by: -1) }.disabled(store.accounts.first?.id == account.id)
                            Button("Move Down") { store.move(account, by: 1) }.disabled(store.accounts.last?.id == account.id)
                            Button("Remove…", role: .destructive) { removing = account }
                        } label: { Image(systemName: "ellipsis.circle") }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .accessibilityLabel("Manage \(account.name)")
                            .disabled(store.switching)
                    }
                }
                Button("Add Account…") { editing = DesktopAccount(name: "", address: "", key: "") }
                    .disabled(store.switching)
                if let removed = store.removed {
                    HStack { Text("Removed \(removed.name)"); Spacer(); Button("Undo") { store.undoRemoval() } }
                }
                if let message = store.message { Text(message).fixedSize(horizontal: false, vertical: true) }
            }
            Section("Shortcut") {
                LabeledContent("Switch to Next Account") {
                    HStack {
                        ShortcutRecorder(shortcut: store.shortcut, onStart: store.beginRecordingShortcut,
                                         onFinish: store.finishRecordingShortcut).fixedSize()
                        if store.shortcut != nil {
                            Button("Clear") { store.clearShortcut() }
                                .accessibilityLabel("Clear global shortcut")
                        }
                    }
                }
                if let problem = store.shortcutProblem { Text(problem).fixedSize(horizontal: false, vertical: true) }
                Toggle("Allow launcher commands", isOn: $store.allowLauncherCommands)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, minHeight: 360)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.refreshPermission() }
        .sheet(item: $editing) { account in DesktopAccountEditor(account: account, save: store.save) }
        .alert("Remove account shortcut?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { account in
            Button("Remove", role: .destructive) { store.remove(account) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Your sign-in in Teams stays in place.") }
    }
}

private struct DesktopAccountEditor: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State var account: DesktopAccount
    @State private var error: String?
    var save: (DesktopAccount) -> String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Account name", text: $account.name).focused($nameFocused)
            TextField("Address shown in Teams Dock menu", text: $account.address)
            TextField("Account menu key (optional)", text: $account.key)
            if let error { Text(error).foregroundStyle(.secondary) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    error = save(account)
                    if error == nil { dismiss() }
                }.keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 380)
        .onAppear { nameFocused = true }
    }
}
#endif
