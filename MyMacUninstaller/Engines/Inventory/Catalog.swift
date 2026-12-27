import Foundation

struct AppEntry: Identifiable, Hashable, Sendable {
    enum Origin: Hashable, Sendable {
        case local, unchecked, ambiguous
        case homebrew(Brew, PackageInfo)
    }

    let app: InstalledApp
    let origin: Origin
    let protection: String?
    var id: String { app.id }
    var managed: Bool {
        if case .homebrew = origin { return true }
        return false
    }
}

/// One row per application path. A name match is only a hint; verify the installed
/// artifact path with Homebrew before proposing or executing an uninstall.
struct Catalog: Sendable {
    let entries: [AppEntry]
    let packages: [PackageInfo]
    let dependencies: [PackageInfo]

    init(apps: [InstalledApp], protection: [String: String], packages: [PackageInfo], prefix: Brew,
         ownershipKnown: Bool) {
        let files = Dictionary(grouping: apps, by: { $0.url.lastPathComponent.lowercased() })
        let casks = packages.filter { $0.kind == .cask && !$0.apps.isEmpty }
        var matches: [String: [PackageInfo]] = [:]
        for package in casks {
            for name in Set(package.apps.map({ $0.lowercased() })) {
                matches[name, default: []].append(package)
            }
        }
        entries = apps.map { app in
            let name = app.url.lastPathComponent.lowercased()
            let origin: AppEntry.Origin
            if let owners = matches[name], let owner = owners.first {
                origin = owners.count == 1 && files[name]?.count == 1 ? .homebrew(prefix, owner) : .ambiguous
            } else {
                origin = ownershipKnown ? .local : .unchecked
            }
            let warning: String?
            if case .homebrew = origin { warning = nil }
            else { warning = SafetyEngine.componentWarning(app) }
            return AppEntry(app: app, origin: origin, protection: protection[app.id] ?? warning)
        }
        dependencies = packages.filter(\.dependencyOnly)
        self.packages = packages.filter {
            !$0.dependencyOnly && !$0.apps.contains { files[$0.lowercased()] != nil }
        }
    }
}
