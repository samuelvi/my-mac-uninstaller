import Foundation

struct Stamp: Codable, Hashable, Sendable {
    let device: UInt64
    let inode: UInt64
    let modified: Date
    let bytes: UInt64
    let directory: Bool

    static func read(_ url: URL) throws -> Self {
        let fm = FileManager.default
        let path = url.path
        guard url.isFileURL, path == url.standardizedFileURL.path, path != "/",
              !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            throw Problem("Invalid path: \(path)")
        }
        var current = url.deletingLastPathComponent()
        while current.path != "/" {
            let attrs = try fm.attributesOfItem(atPath: current.path)
            guard attrs[.type] as? FileAttributeType == .typeDirectory else {
                throw Problem(tr("Link or special file: ", "Enlace o archivo especial: ") + current.path)
            }
            current.deleteLastPathComponent()
        }
        let a = try fm.attributesOfItem(atPath: path)
        let kind = a[.type] as? FileAttributeType
        guard kind == .typeDirectory || kind == .typeRegular else {
            throw Problem(tr("Link or special file: ", "Enlace o archivo especial: ") + path)
        }
        let directory = kind == .typeDirectory
        guard let device = a[.systemNumber] as? NSNumber, let inode = a[.systemFileNumber] as? NSNumber,
              let date = a[.modificationDate] as? Date, let size = a[.size] as? NSNumber,
              directory || (a[.referenceCount] as? NSNumber)?.intValue == 1 else { throw Problem(path) }
        return Self(device: device.uint64Value, inode: inode.uint64Value, modified: date,
                    bytes: size.uint64Value, directory: directory)
    }

    func verify(_ url: URL) throws {
        guard try Self.read(url) == self else {
            throw Problem(tr("Changed since review: ", "Ha cambiado desde la revisión: ") + url.path)
        }
    }
}

struct Rules: Decodable, Sendable {
    struct Rule: Decodable, Sendable {
        let prefix: String
        let protect: String
        let guide: String
        let appOnly: [String: String]?
    }
    let version: Int
    let reviewed: String
    let entries: [Rule]
    func match(_ bundle: String) -> Rule? {
        let id = bundle.lowercased()
        return entries.first { id == $0.prefix || id.hasPrefix($0.prefix + ".") }
    }
}

struct SafetyEngine: Sendable {
    let scope: RemovalScope
    let rules: Rules
    let ignored: Set<String>

    func policy(_ app: InstalledApp, managed: Bool = false) -> String? {
        if ignored.contains(app.bundle) { return tr("Excluded", "Excluida") }
        if !scope.permitsApp(app.url, bundle: app.bundle) {
            return tr("Protected location or identity", "Ubicación o identidad protegida")
        }
        if app.team.isEmpty {
            return tr("Cannot verify the signing team. Use the original installer or contact the developer.",
                      "No se puede verificar el equipo de firma. Usa el instalador original o consulta al fabricante.")
        }
        if let rule = rules.match(app.bundle), rule.appOnly?[app.bundle] != app.team {
            return tr("Use vendor instructions: ", "Sigue las instrucciones del fabricante: ") + rule.protect
        }
        return managed ? nil : Self.componentWarning(app)
    }

    static func componentWarning(_ app: InstalledApp) -> String? {
        guard !app.components.isEmpty else { return nil }
        return tr("Use the vendor uninstaller for these components: ", "Usa el desinstalador del fabricante para estos componentes: ") +
            app.components.joined(separator: ", ")
    }

    static func size(_ url: URL) -> Int64? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let info = try? url.resourceValues(forKeys: keys), info.isSymbolicLink != true else { return nil }
        if info.isRegularFile == true { return Int64(info.fileAllocatedSize ?? info.fileSize ?? 0) }
        guard let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return nil }
        var total: Int64 = 0
        for case let file as URL in walk {
            guard let item = try? file.resourceValues(forKeys: keys) else { continue }
            if item.isSymbolicLink == true { walk.skipDescendants(); continue }
            if item.isRegularFile == true { total += Int64(item.fileAllocatedSize ?? item.fileSize ?? 0) }
        }
        return total
    }

    func review(_ app: InstalledApp, inventory: [InstalledApp], running: Bool = false, extra: [String] = []) -> Review {
        var blockers = extra, items = [Candidate](), notes = [String]()
        if let reason = policy(app) { blockers.append(reason) }
        if running { blockers.append(tr("Quit this application first", "Cierra primero la aplicación")) }
        let matches = inventory.filter { $0.bundle.caseInsensitiveCompare(app.bundle) == .orderedSame }
        let unique = matches.count == 1 && matches.first?.id == app.id
        if !unique {
            notes.append(tr("Unconfirmed or duplicate identity. Preserving preferences.",
                            "Identidad sin confirmar o duplicada. Se conservan las preferencias."))
        }
        let fm = FileManager.default
        func add(_ url: URL, _ safety: Safety, _ reason: String) {
            guard let stamp = try? Stamp.read(url) else {
                items.append(Candidate(url: url, safety: .blocked, reason: tr("Unverified path", "Ruta no verificada"), size: nil, stamp: nil))
                if url.path == app.id { blockers.append(url.path) }
                return
            }
            let unexpectedType = (safety == .optional && stamp.directory) || (safety == .application && !stamp.directory)
            let safe = unexpectedType ? Safety.blocked : safety
            if unexpectedType && url.path == app.id { blockers.append(url.path) }
            items.append(Candidate(url: url, safety: safe, reason: reason,
                                  size: safe.selectable ? Self.size(url) : nil, stamp: stamp))
        }
        if RemovalScope.validID(app.bundle) {
            let id = app.bundle
            let locations = ["Caches/\(id)", "Logs/\(id)", "Application Support/\(id)",
                              "Saved Application State/\(id).savedState", "WebKit/\(id)", "HTTPStorages/\(id)",
                              "LaunchAgents/\(id).plist"]
            let protectedReason = tr("May contain user or shared data", "Puede contener datos personales o compartidos")
            for path in locations {
                let url = scope.library.appendingPathComponent(path)
                guard fm.fileExists(atPath: url.path) else { continue }
                if path.hasPrefix("LaunchAgents/") { blockers.append(path) }
                add(url, .protected, protectedReason)
            }
            let preferences = scope.preferences(for: id)
            if fm.fileExists(atPath: preferences.path) {
                let optional = unique && blockers.isEmpty && rules.match(id) == nil
                add(preferences, optional ? .optional : .protected,
                    optional ? tr("Resets settings on reinstall", "Restablece los ajustes al reinstalar") : protectedReason)
            }
            for path in ["Containers/\(id)"] + app.groups.map({ "Group Containers/\($0)" }) {
                notes.append(tr("Not inspected: ", "Sin inspeccionar: ") + "~/Library/" + path)
            }
        }
        add(app.url, blockers.isEmpty ? .application : .blocked, app.bundle)
        return Review(app: app, items: items.reversed(), blockers: blockers, notes: notes,
                      supportURL: rules.match(app.bundle).flatMap { URL(string: $0.guide) }, running: running)
    }

    func leftovers(inventory: [InstalledApp]) -> [URL] {
        let known = Set(inventory.map { $0.bundle.lowercased() })
        let dir = scope.library.appendingPathComponent("Preferences")
        guard (try? Stamp.read(dir)) != nil else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter {
            let id = $0.deletingPathExtension().lastPathComponent
            return $0.pathExtension == "plist" && RemovalScope.permitsBundle(id) && id.split(separator: ".").count >= 3 &&
                !known.contains(id.lowercased()) && !ignored.contains(id)
        }.sorted { $0.path < $1.path }
    }
}
