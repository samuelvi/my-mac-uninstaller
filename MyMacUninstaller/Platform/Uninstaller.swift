import Foundation
import AppKit

enum Uninstaller {
    struct Inventory: Sendable {
        let apps: [InstalledApp]
        let protection: [String: String]
        let remnants: [URL]
        let rules: Rules
    }

    static var recovery: Recovery {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let scope = RemovalScope(roots: Scanner.roots, library: home.appendingPathComponent("Library"))
        let journal = ReceiptJournal(directory: scope.library.appendingPathComponent("Application Support/MyMacUninstaller/Journal"))
        return Recovery(journal: journal, trash: home.appendingPathComponent(".Trash"), scope: scope)
    }

    private static func engine(_ ignored: Set<String>) throws -> SafetyEngine {
        guard let url = Bundle.main.url(forResource: "SafetyRules", withExtension: "json") else {
            throw Problem("SafetyRules.json")
        }
        let rules = try JSONDecoder().decode(Rules.self, from: Data(contentsOf: url))
        guard rules.version == 1, !rules.entries.isEmpty else { throw Problem("SafetyRules.json") }
        return SafetyEngine(scope: recovery.scope, rules: rules, ignored: ignored)
    }

    static func inventory(ignored: Set<String>) throws -> Inventory {
        let safety = try engine(ignored)
        let apps = Scanner.inventory()
        var protection: [String: String] = [:]
        for app in apps { protection[app.id] = safety.policy(app, managed: true) }
        return Inventory(apps: apps, protection: protection, remnants: safety.leftovers(inventory: apps), rules: safety.rules)
    }

    static func inspect(_ app: InstalledApp, ignored: Set<String>, allowBrew: Bool,
                        snapshot: Inventory? = nil, packages: [PackageInfo]? = nil, cachedPrefix: Brew? = nil) throws -> Review {
        let safety = try engine(ignored)
        guard let fresh = Scanner.read(app.url, verify: true), fresh == app else {
            throw Problem(tr("Application changed or invalid signature", "Aplicación modificada o firma inválida"))
        }
        var reasons = ownershipBlockers(app, allowBrew: allowBrew, packages: packages, cachedPrefix: cachedPrefix)
        do {
            if try Scanner.packageReceipts(app) { reasons.append(tr("PKG: use the vendor uninstaller", "PKG: usa el desinstalador del fabricante")) }
        } catch { reasons.append(error.localizedDescription) }
        reasons += systemComponents(app.bundle)
        return safety.review(app, inventory: snapshot?.apps ?? Scanner.inventory(), running: Scanner.running(app), extra: reasons)
    }

    private static func ownershipBlockers(_ app: InstalledApp, allowBrew: Bool,
                                          packages: [PackageInfo]? = nil, cachedPrefix: Brew? = nil) -> [String] {
        var reasons = [String]()
        let installations = Brew.detected
        if !allowBrew && !installations.isEmpty {
            reasons.append(tr("Enable Homebrew to check package ownership.", "Activa Homebrew para verificar la procedencia."))
        }
        for prefix in installations where allowBrew {
            do {
                let installed: [PackageInfo]
                if prefix == cachedPrefix, let packages { installed = packages }
                else { installed = try prefix.client.inventory() }
                for package in installed where package.apps.contains(where: {
                    $0.caseInsensitiveCompare(app.url.lastPathComponent) == .orderedSame
                }) { reasons.append("Homebrew · \(prefix.rawValue) · \(package.name)") }
            } catch { reasons.append("Homebrew: " + error.localizedDescription) }
        }
        return reasons
    }

    static func verifyUnmanaged(_ app: InstalledApp, allowBrew: Bool) throws {
        let blockers = ownershipBlockers(app, allowBrew: allowBrew)
        if !blockers.isEmpty { throw Problem(blockers.joined(separator: "\n")) }
    }

    private static func systemComponents(_ bundle: String) -> [String] {
        var reasons = [String]()
        let userAgents = recovery.scope.library.appendingPathComponent("LaunchAgents").path
        for path in [userAgents, "/Library/LaunchAgents", "/Library/LaunchDaemons", "/Library/PrivilegedHelperTools"] {
            do {
                let files = try FileManager.default.contentsOfDirectory(atPath: path)
                for name in files where name == bundle || name.hasPrefix(bundle + ".") {
                    reasons.append(path + "/" + name)
                }
            } catch CocoaError.fileReadNoSuchFile {
                continue
            } catch {
                reasons.append(tr("Cannot verify: ", "No se puede comprobar: ") + path)
            }
        }
        return reasons
    }

    static func verifyCask(_ app: InstalledApp, package: PackageInfo, prefix: Brew, ignored: Set<String>) throws {
        let safety = try engine(ignored)
        guard let fresh = Scanner.read(app.url, verify: true), fresh == app, safety.policy(fresh, managed: true) == nil,
              !Scanner.running(fresh), !package.pinned, (try Stamp.read(app.url)).directory else {
            throw Problem(tr("App changed, protected or still open. Refresh and review.", "App modificada, protegida o abierta. Actualiza y revisa."))
        }
        for installation in Brew.detected {
            let owners = try installation.client.inventory().filter {
                $0.apps.contains { $0.caseInsensitiveCompare(app.url.lastPathComponent) == .orderedSame }
            }
            let matches = owners.count == 1 && owners.first?.id == package.id &&
                owners.first?.installed == package.installed && owners.first?.apps == package.apps &&
                owners.first?.source == package.source && owners.first?.pinned == false
            guard installation == prefix ? matches : owners.isEmpty else {
                throw Problem(tr("Ambiguous Homebrew ownership", "No se puede confirmar qué instalación de Homebrew gestiona la app"))
            }
        }
        try prefix.client.verifyOwner(package, app: fresh)
    }

    static func remove(_ review: Review, selected: Set<String>, ignored: Set<String>, allowBrew: Bool) async throws {
        let current = try inspect(review.app, ignored: ignored, allowBrew: allowBrew)
        _ = try await recovery.execute(review, selected: selected, current: current, validate: {
            guard !Scanner.running(review.app) else { throw Problem(review.app.name) }
        }) { url in
            guard url.path == review.app.id else { return try trash(url) }
            // Finder can present system authorization for apps the user doesn't own.
            let moved = try await NSWorkspace.shared.recycle([url])
            guard let destination = moved.first(where: { $0.key.path == url.path })?.value else {
                throw Problem(tr("Finder did not confirm the move. Check Trash.",
                                 "Finder no confirmó el traslado. Revisa la Papelera."))
            }
            return destination
        }
    }

    private static func trash(_ url: URL) throws -> URL {
        var destination: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &destination)
        guard let destination else { throw Problem(tr("Check Trash manually", "Revisa la Papelera manualmente")) }
        return destination as URL
    }

    static func verifyLaunch(_ app: InstalledApp) throws {
        guard !app.team.isEmpty, recovery.scope.permitsApp(app.url, bundle: app.bundle),
              (try? Stamp.read(app.url).directory) == true, Scanner.read(app.url, verify: true) == app else {
            throw Problem(tr("The app changed or its signature is invalid.", "La app ha cambiado o su firma no es válida."))
        }
    }

    @MainActor static func openVendor(_ tool: VendorTool, app: InstalledApp, ignored: Set<String>, allowBrew: Bool) async throws {
        try await Task.detached {
            if tool != .docktopus { try verifyUnmanaged(app, allowBrew: allowBrew) }
            try verifyLaunch(app)
            guard !ignored.contains(app.bundle), tool == .manual || Scanner.vendorTool(for: app) == tool else {
                throw Problem(tr("Review the vendor tool again.", "Vuelve a revisar la herramienta del fabricante."))
            }
        }.value
        _ = try await NSWorkspace.shared.openApplication(at: tool.target(app), configuration: .init())
    }

    private static func validateCleanup(_ app: RemovedApp, safety: SafetyEngine) throws {
        try safety.validateCleanup(app, installed: Scanner.installed(app.bundle),
                                   running: Scanner.running(bundle: app.bundle, path: app.path))
        let services = systemComponents(app.bundle)
        if !services.isEmpty { throw Problem(services.joined(separator: "\n")) }
    }

    static func leftovers(_ app: RemovedApp, ignored: Set<String>) throws -> Cleanup {
        let safety = try engine(ignored)
        try validateCleanup(app, safety: safety)
        return Cleanup(app: app, items: safety.scope.residues(for: app))
    }

    static func clean(_ review: Cleanup, selected: Set<String>, ignored: Set<String>) async throws {
        let safety = try engine(ignored)
        let current = try leftovers(review.app, ignored: ignored)
        _ = try await recovery.clean(review, selected: selected, current: current, validate: {
            try validateCleanup(review.app, safety: safety)
        }, move: trash)
    }

    static func restore(_ receipt: Receipt, only: String?) throws {
        try recovery.restore(receipt, only: only) { source, destination in
            // RENAME_EXCL prevents overwriting even if the destination appears during recovery.
            guard renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
        }
    }
}
