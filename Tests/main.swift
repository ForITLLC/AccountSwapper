import Foundation

let work = Account(id: UUID(), name: "Work", bundleIdentifier: "test.work", bookmark: Data())
let personal = Account(id: UUID(), name: "Personal", bundleIdentifier: "test.personal", bookmark: Data())
let accounts = [work, personal]

precondition(nextAccount(in: [], after: work.id) == nil)
precondition(nextAccount(in: accounts, after: nil)?.id == work.id)
precondition(nextAccount(in: accounts, after: work.id)?.id == personal.id)
precondition(nextAccount(in: accounts, after: personal.id)?.id == work.id)
precondition(nextAccount(in: [work], after: personal.id)?.id == work.id)

func command(_ string: String) -> LauncherCommand? {
    URL(string: string).flatMap(LauncherCommand.init(url:))
}

let scheme = LauncherCommand.scheme
precondition(command("\(scheme)://next") == .next)
precondition(command("\(scheme)://accounts") == .accounts)
for value in [
    "https://next", "\(scheme)://account", "\(scheme)://next/extra", "\(scheme)://next?target=x", "\(scheme)://next?",
    "\(scheme)://next#", "\(scheme)://next:1", "\(scheme)://user@next", "\(scheme)://ne%78t", "\(scheme):next",
] {
    precondition(command(value) == nil, "Unexpected command: \(value)")
}

print("Account order and launcher URL checks passed.")

#if DESKTOP_TEAMS
let first = DesktopAccount(name: "Work", address: "first@example.com", key: "w")
let second = DesktopAccount(name: "Personal", address: "second@example.com", key: "p")
let desktop = [first, second]
precondition(DesktopAccount.selected(in: "Chat | Work | FIRST@example.com | Microsoft Teams", from: desktop) == first)
precondition(DesktopAccount.selected(in: "Chat | different-first@example.com | Microsoft Teams", from: desktop) == nil)
precondition(DesktopAccount.selected(in: "Chat | first@example.com | second@example.com | Microsoft Teams", from: desktop) == nil)
precondition(DesktopAccount.selected(in: "Chat | Microsoft Teams", from: desktop) == nil)
precondition(command("forit-account-swapper://next") == nil)
print("Teams title verification checks passed.")
#endif
