import SwiftUI

@MainActor
struct AccountsView: View {
    @ObservedObject var store: AccountStore
    @State private var renaming: Account?
    @State private var removing: Account?

    var body: some View {
        Form {
            Section("Accounts") {
                if store.accounts.isEmpty {
                    Text("In Safari, open Teams on the web and choose File → Add to Dock. Create a separate web app for each account, then sign in to each one.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(store.accounts) { account in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(account.name)
                            if store.lastOpened == account.id {
                                Text("Last opened")
                                    .font(.caption)
                            }
                        }
                        Spacer()
                        Button("Open") { store.open(account) }
                            .disabled(store.opening)
                            .accessibilityLabel("Open \(account.name)")
                        Menu {
                            Button("Rename…") { renaming = account }
                            Button("Choose Replacement…") { store.chooseWebApp(replacing: account) }
                            Divider()
                            Button("Move Up") { store.move(account, by: -1) }
                                .disabled(store.accounts.first?.id == account.id)
                            Button("Move Down") { store.move(account, by: 1) }
                                .disabled(store.accounts.last?.id == account.id)
                            Divider()
                            Button("Remove…", role: .destructive) { removing = account }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel("Manage \(account.name)")
                    }
                }
                Button("Add Web App…") { store.chooseWebApp() }
                if let removed = store.removedAccount {
                    HStack {
                        Text("Removed \(removed.name)")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Undo") { store.undoRemoval() }
                            .accessibilityLabel("Undo removal of \(removed.name)")
                    }
                }
                if let message = store.message {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Section("Shortcut") {
                LabeledContent("Open Next Account") {
                    HStack {
                        ShortcutRecorder(shortcut: store.shortcut, onStart: store.beginRecordingShortcut,
                                         onFinish: store.finishRecordingShortcut)
                            .fixedSize()
                        if store.shortcut != nil {
                            Button("Clear") { store.clearShortcut() }
                                .accessibilityLabel("Clear global shortcut")
                        }
                    }
                }
                if let problem = store.shortcutProblem {
                    Text(problem)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Toggle("Allow launcher commands", isOn: $store.allowLauncherCommands)
                    .help("Allow Raycast and Tinycast to open the account list or the next account.")
            }
        }
        .formStyle(.grouped)
        .sheet(item: $renaming) { account in
            RenameAccountView(name: account.name) { store.rename(account, to: $0) }
        }
        .alert("Remove account shortcut?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { account in
            Button("Remove", role: .destructive) { store.remove(account) }
            Button("Cancel", role: .cancel) {}
        } message: { account in
            Text("\(account.name) will be removed from this list. Its web app and sign-in stay as they are.")
        }
        .frame(minWidth: 420, minHeight: 340)
    }
}

private struct RenameAccountView: View {
    @Environment(\.dismiss) private var dismiss
    @State var name: String
    @FocusState private var nameFocused: Bool
    var save: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename Account").font(.headline)
            TextField("Account name", text: $name)
                .focused($nameFocused)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    save(name)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding()
        .frame(width: 320)
        .onAppear { nameFocused = true }
    }
}
