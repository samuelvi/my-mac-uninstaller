import Foundation

struct Service: Decodable, Identifiable, Sendable {
    let name: String
    let status: String?
    var id: String { name }
}

enum Change: String, Sendable {
    case install, uninstall, upgrade, pin, unpin, start, stop, restart, tap, untap, update

    func arguments(_ names: [String], kind: Kind, inventory: [PackageInfo]) throws -> [String] {
        guard names.allSatisfy(Brew.valid), Set(names).count == names.count,
              self == .update ? names.isEmpty : !names.isEmpty else { throw Problem("Homebrew: invalid request") }
        switch self {
        case .update: return ["update"]
        case .tap, .untap:
            guard names.count == 1, names[0].split(separator: "/").count == 2 else { throw Problem("user/repo") }
            return [self == .tap ? "tap" : "untap"] + names
        default: break
        }
        for name in names {
            guard name.split(separator: "/").count != 2 else { throw Problem(name) }
            let existing = inventory.first { $0.kind == kind && $0.name == name }
            if self == .install {
                guard existing == nil else { throw Problem(tr("Already installed: ", "Ya instalado: ") + name) }
                continue
            }
            guard let package = existing else { throw Problem(name) }
            if [.uninstall, .upgrade].contains(self) && package.pinned { throw Problem("Pinned: " + name) }
            if self == .uninstall {
                let users = package.users(in: inventory)
                guard users.isEmpty else { throw Problem(tr("Required by: ", "Necesario para: ") + users.joined(separator: ", ")) }
            }
        }
        switch self {
        case .start, .stop, .restart: return ["services", rawValue] + names
        default: return [rawValue, kind.flag] + names
        }
    }
}

struct BrewPlan: Equatable, Sendable {
    let prefix: Brew
    let change: Change
    let kind: Kind
    let names: [String]
    let arguments: [String]
    let preview: String
    let prior: [PackageInfo]
    var command: String { ([prefix.binary] + arguments).joined(separator: " ") }
    var previousVersions: String {
        prior.filter { $0.kind == kind && names.contains($0.name) }
            .map { $0.name + " " + $0.installed }.joined(separator: ", ")
    }
}

extension BrewClient {
    func services() throws -> [Service] {
        try JSONDecoder().decode([Service].self, from: run(["services", "list", "--json"]).checked())
    }

    func taps() throws -> [String] {
        String(decoding: try run(["tap"]).checked(), as: UTF8.self).split(separator: "\n").map(String.init)
    }

    func plan(_ change: Change, _ names: [String], kind: Kind) throws -> BrewPlan {
        let prior = try inventory()
        return try plan(change, names, kind: kind, prior: prior)
    }

    func plan(_ change: Change, _ names: [String], kind: Kind, prior: [PackageInfo]) throws -> BrewPlan {
        var args = try change.arguments(names, kind: kind, inventory: prior)
        let help = try run(["help", args[0]]).checked()
        let options = String(decoding: help, as: UTF8.self)
        if change == .upgrade, kind == .cask,
           prior.contains(where: { $0.kind == .cask && names.contains($0.name) && $0.autoUpdates }) {
            guard options.contains("--greedy-auto-updates") else {
                throw Problem(tr("Update self-managed apps separately.", "Actualiza por separado las apps con actualizador propio."))
            }
            args.insert("--greedy-auto-updates", at: 2)
        }
        var description = tr("No dry run available. Check the command.", "Sin simulación. Revisa el comando.")
        if change == .uninstall && kind == .formula {
            for name in names {
                let data = try run(["uses", "--installed", "--recursive", name]).checked()
                let users = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if !users.isEmpty { throw Problem(tr("Required by: ", "Necesario para: ") + users) }
            }
        }
        if [.install, .uninstall, .upgrade].contains(change) {
            guard options.contains("--dry-run") else { throw Problem("Homebrew: --dry-run " + tr("required", "obligatorio")) }
            let output = try run(args + ["--dry-run"])
            _ = try output.checked()
            description = output.text + "\n" + output.error
        }
        return BrewPlan(prefix: prefix, change: change, kind: kind, names: names, arguments: args,
                        preview: description, prior: prior)
    }

    func apply(_ proposal: BrewPlan) throws -> String {
        guard prefix == proposal.prefix, try plan(proposal.change, proposal.names, kind: proposal.kind) == proposal else {
            throw Problem(tr("Plan changed. Review again.", "El plan cambió. Vuelve a revisarlo."))
        }
        let result = try run(proposal.arguments)
        _ = try result.checked()
        return result.text + "\n" + result.error
    }

    func verifyOwner(_ package: PackageInfo, app: InstalledApp) throws {
        guard package.kind == .cask, package.apps.count == 1, Brew.valid(package.name),
              package.apps[0].caseInsensitiveCompare(app.url.lastPathComponent) == .orderedSame else {
            throw Problem(tr("Review all installed apps for this cask.", "Revisa todas las apps que incluye este cask."))
        }
        let output = try run(["list", "--cask", package.name]).checked()
        let paths = String(decoding: output, as: UTF8.self).split(whereSeparator: \.isNewline)
        let matches = paths.contains { line in
            let path = (String(line) as NSString).expandingTildeInPath
            guard path != app.id else { return true }
            guard path.hasPrefix(app.id + " ("), path.hasSuffix(")") else { return false }
            return !path.dropFirst(app.id.count).contains("/")
        }
        guard matches else {
            throw Problem(tr("Homebrew could not verify this app path.", "Homebrew no pudo verificar la ruta de esta app."))
        }
    }
}

enum Brewfile {
    static func parse(_ text: String) throws -> [Kind: [String]] {
        var result: [Kind: [String]] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") || line.isEmpty { continue }
            let parts = line.components(separatedBy: "\"")
            guard parts.count == 3, parts[2].isEmpty, ["brew ", "cask "].contains(parts[0]),
                  Brew.valid(parts[1]), !parts[1].contains("/") else {
                throw Problem(tr("Only simple official brew/cask entries supported", "Solo se admiten entradas simples brew/cask oficiales"))
            }
            result[parts[0] == "brew " ? .formula : .cask, default: []].append(parts[1])
        }
        return result
    }

    static func export(_ packages: [PackageInfo]) -> String {
        packages.map { ($0.kind == .formula ? "brew" : "cask") + " \"" + $0.name + "\"" }.joined(separator: "\n") + "\n"
    }
}
