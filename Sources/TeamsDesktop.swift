#if DESKTOP_TEAMS
import AppKit
import ApplicationServices

struct DesktopAccount: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var address: String
    var key: String

    static func selected(in title: String, from accounts: [DesktopAccount]) -> DesktopAccount? {
        let fields = Set(title.split(separator: "|").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        })
        let matches = accounts.filter { fields.contains($0.address.lowercased()) }
        return matches.count == 1 ? matches.first : nil
    }
}

@MainActor
struct TeamsDesktop {
    private static let teamsID = "com.microsoft.teams2"
    private static let dockID = "com.apple.dock"

    enum Failure: LocalizedError {
        case permission, missingTeams, missingWindow, missingMenu, ambiguousAccount, noAccount, unconfirmed

        var errorDescription: String? {
            switch self {
            case .permission: return "Allow Accessibility to switch accounts inside Teams."
            case .missingTeams: return "Install the Microsoft Teams desktop app and sign in to your accounts."
            case .missingWindow: return "Open a Teams window and finish signing in, then try again."
            case .missingMenu: return "Account Swapper couldn’t open the Teams account menu in the Dock."
            case .ambiguousAccount: return "More than one Teams menu item matched this account."
            case .noAccount: return "The saved address didn’t match an account in the Teams Dock menu."
            case .unconfirmed: return "Teams received the selection, but its active window didn’t confirm the account."
            }
        }
    }

    func switchAccount(in roster: [DesktopAccount], to requested: DesktopAccount?) async throws -> DesktopAccount {
        guard AXIsProcessTrusted() else { throw Failure.permission }
        let teams = try await prepareTeams()
        _ = teams.activate(options: [])
        let teamElement = root(teams)
        guard let title = await waitForValue(attempts: 25, operation: { windowTitle(of: teamElement) }) else {
            throw Failure.missingWindow
        }
        let current = DesktopAccount.selected(in: title, from: roster)
        let next = current.flatMap { account in
            roster.firstIndex(of: account).map { roster[($0 + 1) % roster.count] }
        }
        guard let target = requested ?? next ?? roster.first else { throw Failure.noAccount }
        if current == target { return target }

        let (menu, row) = try await findAccountRow(target.address, teams: teams)
        guard action(kAXPressAction, on: row) else {
            _ = action(kAXCancelAction, on: menu)
            throw Failure.unconfirmed
        }
        guard await waitForValue(attempts: 45, operation: {
            guard let title = windowTitle(of: teamElement),
                  DesktopAccount.selected(in: title, from: roster)?.id == target.id else { return nil as DesktopAccount? }
            return target
        }) != nil else { throw Failure.unconfirmed }
        return target
    }

    private func findAccountRow(_ address: String, teams: NSRunningApplication) async throws -> (AXUIElement, AXUIElement) {
        var reason = Failure.missingMenu
        for attempt in 0..<3 {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(500)) }
            guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: Self.dockID).first,
                  let tile = teamsTile(in: root(dock), bundleURL: teams.bundleURL),
                  action("AXShowMenu", on: tile) else { continue }
            guard let menu = await waitForValue(attempts: 8, operation: { children(of: tile).first(where: isMenu) }) else {
                _ = action(kAXCancelAction, on: tile)
                continue
            }
            do {
                return (menu, try await accountRow(address, menu: menu))
            } catch Failure.noAccount {
                _ = action(kAXCancelAction, on: menu)
                reason = .noAccount
            } catch {
                _ = action(kAXCancelAction, on: menu)
                throw error
            }
        }
        throw reason
    }

    private func prepareTeams() async throws -> NSRunningApplication {
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.teamsID).first,
           !elements(kAXWindowsAttribute, of: root(running)).isEmpty { return running }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.teamsID) else {
            throw Failure.missingTeams
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do { return try await NSWorkspace.shared.openApplication(at: url, configuration: configuration) }
        catch { throw Failure.missingWindow }
    }

    private func accountRow(_ address: String, menu: AXUIElement) async throws -> AXUIElement {
        if let row = try uniqueRow(address, menu: menu) { return row }
        let accountMenus = Set(["account", "accounts", "switch account"])
        let candidates = children(of: menu).filter {
            title(of: $0).map { accountMenus.contains($0.lowercased()) } ?? false
        }
        guard candidates.count < 2 else { throw Failure.ambiguousAccount }
        guard let accountMenu = candidates.first, action(kAXPressAction, on: accountMenu),
              let row = try await waitForValue(attempts: 8, operation: {
                  guard let submenu = children(of: accountMenu).first(where: isMenu) else { return nil as AXUIElement? }
                  return try uniqueRow(address, menu: submenu)
              }) else { throw Failure.noAccount }
        return row
    }

    private func uniqueRow(_ address: String, menu: AXUIElement) throws -> AXUIElement? {
        let rows = children(of: menu).filter { title(of: $0)?.caseInsensitiveCompare(address) == .orderedSame }
        guard rows.count < 2 else { throw Failure.ambiguousAccount }
        return rows.first
    }

    private func teamsTile(in dock: AXUIElement, bundleURL: URL?) -> AXUIElement? {
        let tiles = children(of: dock).filter {
            attribute(kAXRoleAttribute, of: $0) as? String == kAXListRole
        }.flatMap(children)
        if let bundleURL {
            let exact = tiles.filter {
                let value = attribute(kAXURLAttribute, of: $0) as? URL
                return value?.resolvingSymlinksInPath().standardizedFileURL == bundleURL.resolvingSymlinksInPath().standardizedFileURL
            }
            if !exact.isEmpty { return exact.count == 1 ? exact.first : nil }
        }
        let names = Set(["microsoft teams", "microsoft teams (work or school)", "msteams"])
        let named = tiles.filter { title(of: $0).map { names.contains($0.lowercased()) } ?? false }
        return named.count == 1 ? named.first : nil
    }

    private func windowTitle(of app: AXUIElement) -> String? {
        for name in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if let window = element(name, of: app), let value = title(of: window),
               !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return value }
        }
        let windows = elements(kAXWindowsAttribute, of: app)
        return windows.count == 1 ? windows.first.flatMap(title) : nil
    }

    private func root(_ app: NSRunningApplication) -> AXUIElement {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.3)
        return element
    }

    private func waitForValue<T>(attempts: Int, operation: () throws -> T?) async rethrows -> T? {
        for index in 0..<attempts {
            if let value = try operation() { return value }
            if index < attempts - 1 {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return nil }
            }
        }
        return nil
    }

    private func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }

    private func element(_ name: String, of parent: AXUIElement) -> AXUIElement? {
        guard let value = attribute(name, of: parent), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func elements(_ name: String, of parent: AXUIElement) -> [AXUIElement] {
        attribute(name, of: parent) as? [AXUIElement] ?? []
    }

    private func children(of element: AXUIElement) -> [AXUIElement] { elements(kAXChildrenAttribute, of: element) }
    private func isMenu(_ element: AXUIElement) -> Bool { attribute(kAXRoleAttribute, of: element) as? String == kAXMenuRole }
    private func title(of element: AXUIElement) -> String? { attribute(kAXTitleAttribute, of: element) as? String }

    private func action(_ name: String, on element: AXUIElement) -> Bool {
        AXUIElementPerformAction(element, name as CFString) == .success
    }
}
#endif
