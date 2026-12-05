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

precondition(command("forit-account-swapper://next") == .next)
precondition(command("forit-account-swapper://accounts") == .accounts)
for value in [
    "https://next", "forit-account-swapper://account", "forit-account-swapper://next/extra",
    "forit-account-swapper://next?target=x", "forit-account-swapper://next?",
    "forit-account-swapper://next#", "forit-account-swapper://next:1", "forit-account-swapper://user@next",
    "forit-account-swapper://ne%78t", "forit-account-swapper:next",
] {
    precondition(command(value) == nil, "Unexpected command: \(value)")
}

print("Account order and launcher URL checks passed.")
