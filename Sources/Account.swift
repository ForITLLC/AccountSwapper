import Foundation

struct Account: Codable, Identifiable {
    let id: UUID
    var name: String
    var bundleIdentifier: String
    var bookmark: Data
}

func nextAccount(in accounts: [Account], after current: UUID?) -> Account? {
    guard let current, let index = accounts.firstIndex(where: { $0.id == current }) else {
        return accounts.first
    }
    return accounts[(index + 1) % accounts.count]
}

enum LauncherCommand: String {
#if DESKTOP_TEAMS
    static let scheme = "forit-account-swapper-desktop"
#else
    static let scheme = "forit-account-swapper"
#endif

    case next
    case accounts

    init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == Self.scheme,
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.percentEncodedPath.isEmpty, parts.query == nil, parts.fragment == nil,
              let host = parts.host, parts.percentEncodedHost == host else { return nil }
        self.init(rawValue: host)
    }
}
