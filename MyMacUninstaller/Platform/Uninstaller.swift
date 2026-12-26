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
        for app in apps { protection[app.id] = safety.policy(app) }
        return Inventory(apps: apps, protection: protection, remnants: safety.leftovers(inventory: apps), rules: safety.rules)
    }

    static func inspect(_ app: InstalledApp, ignored: Set<String>, allowBrew: Bool,
                        snapshot: Inventory? = nil, packages: [PackageInfo]? = nil, cachedPrefix: Brew? = nil) throws -> Review {
        let safety = try engine(ignored)
        var reasons = [String]()
        guard let fresh = Scanner.read(app.url, verify: true), fresh == app else {
            throw Problem(tr("Application changed or invalid signature", "Aplicación modificada o firma inválida"))
        }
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
        do {
            if try Scanner.packageReceipts(app) { reasons.append(tr("PKG: use the vendor uninstaller", "PKG: usa el desinstalador del fabricante")) }
        } catch { reasons.append(error.localizedDescription) }
        for path in ["/Library/LaunchAgents", "/Library/LaunchDaemons", "/Library/PrivilegedHelperTools"] {
            do {
                let files = try FileManager.default.contentsOfDirectory(atPath: path)
                for name in files where name == app.bundle || name.hasPrefix(app.bundle + ".") {
                    reasons.append(path + "/" + name)
                }
            } catch CocoaError.fileReadNoSuchFile {
                continue
            } catch {
                reasons.append(tr("Cannot verify: ", "No se puede comprobar: ") + path)
            }
        }
        return safety.review(app, inventory: snapshot?.apps ?? Scanner.inventory(), running: Scanner.running(app), extra: reasons)
    }

    static func verifyCask(_ app: InstalledApp, package: PackageInfo, prefix: Brew, ignored: Set<String>) throws {
        let safety = try engine(ignored)
        guard let fresh = Scanner.read(app.url, verify: true), fresh == app, safety.policy(fresh) == nil,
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

    static func remove(_ review: Review, selected: Set<String>, ignored: Set<String>, allowBrew: Bool) throws {
        let current = try inspect(review.app, ignored: ignored, allowBrew: allowBrew)
        _ = try recovery.execute(review, selected: selected, current: current, validate: {
            guard !Scanner.running(review.app) else { throw Problem(review.app.name) }
        }) { url in
            var destination: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &destination)
            guard let destination else { throw Problem(tr("Check Trash manually", "Revisa la Papelera manualmente")) }
            return destination as URL
        }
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
