import Foundation

enum Kind: String, Codable, Sendable {
    case formula, cask
    var flag: String { "--" + rawValue }
}

struct PackageInfo: Identifiable, Hashable, Sendable {
    let name: String
    let kind: Kind
    let installed: String
    let latest: String
    let detail: String
    let dependencies: [String]
    let apps: [String]
    let pinned: Bool
    let outdated: Bool
    let dependencyOnly: Bool
    let source: String
    let autoUpdates: Bool
    var id: String { kind.rawValue + ":" + name }
    var short: String { String(name.split(separator: "/").last ?? "") }
    var canUpgrade: Bool { outdated && !pinned && !installed.isEmpty && latest != "—" && latest != "latest" }

    func users(in inventory: [Self]) -> [String] {
        inventory.filter { $0.dependencies.contains(name) || $0.dependencies.contains(short) }.map(\.name)
    }

    static func decode(_ data: Data, updates: Data? = nil) throws -> [Self] {
        typealias Row = [String: Any]
        func rows(_ data: Data) throws -> [String: [Row]] {
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let formulae = object["formulae"] as? [Row], let casks = object["casks"] as? [Row]
            else { throw Problem("Homebrew: JSON v2") }
            return ["formulae": formulae, "casks": casks]
        }
        let all = try rows(data), newer = try updates.map(rows) ?? [:]
        var result = [Self]()
        for kind in [Kind.formula, .cask] {
            let key = kind == .formula ? "formulae" : "casks"
            let rows = all[key] ?? []
            let shortNames = rows.compactMap { ($0["token"] ?? $0["name"]) as? String }
            let counts = Dictionary(grouping: shortNames, by: { $0 })
            for row in rows {
                let cask = kind == .cask
                guard let name = (row[cask ? "full_token" : "full_name"] ?? row[cask ? "token" : "name"]) as? String,
                      Brew.valid(name) else { throw Problem("Homebrew: invalid name") }
                let builds = row["installed"] as? [Row] ?? []
                let versions = builds.compactMap { $0["version"] as? String }
                let current = cask ? row["installed"] as? String ?? "" : versions.joined(separator: ", ")
                let short = String(name.split(separator: "/").last ?? "")
                let update = newer[key]?.first {
                    let id = $0["name"] as? String
                    return id == name || (id == short && counts[short]?.count == 1)
                }
                let stable = (row["versions"] as? Row)?["stable"] as? String
                let revision = row["revision"] as? Int ?? 0
                let target = update?["current_version"] as? String ?? row["version"] as? String ??
                    ((stable ?? "—") + (revision > 0 ? "_\(revision)" : ""))
                let requirements = row["depends_on"] as? Row
                var deps = row["dependencies"] as? [String] ?? []
                for field in ["formula", "cask"] {
                    deps += requirements?[field] as? [String] ?? []
                    if let dep = requirements?[field] as? String { deps.append(dep) }
                }
                for build in builds {
                    deps += (build["runtime_dependencies"] as? [Row] ?? []).compactMap { $0["full_name"] as? String }
                }
                var apps = [String]()
                for artifact in row["artifacts"] as? [Row] ?? [] {
                    if let arguments = artifact["app"] as? [Any], let app = arguments.first as? String {
                        let target = arguments.compactMap { ($0 as? Row)?["target"] as? String }.first
                        let path = target ?? artifact["target"] as? String ?? app
                        apps.append(URL(fileURLWithPath: path).lastPathComponent)
                    }
                }
                result.append(Self(name: name, kind: kind, installed: current, latest: target,
                    detail: row["desc"] as? String ?? "", dependencies: Set(deps).sorted(), apps: apps,
                    pinned: row["pinned"] as? Bool == true || update?["pinned"] as? Bool == true,
                    outdated: updates == nil ? row["outdated"] as? Bool == true : update != nil,
                    dependencyOnly: builds.last?["installed_as_dependency"] as? Bool == true &&
                        builds.last?["installed_on_request"] as? Bool == false,
                    source: row["tap"] as? String ?? "", autoUpdates: row["auto_updates"] as? Bool == true))
            }
        }
        return result.sorted { $0.name < $1.name }
    }
}

extension BrewClient {
    func inventory(checkUpdates: Bool = false) throws -> [PackageInfo] {
        let info = try run(["info", "--installed", "--json=v2"]).checked()
        let updates = checkUpdates ? try run(["outdated", "--greedy", "--json=v2"]).checked() : nil
        return try PackageInfo.decode(info, updates: updates)
    }

    func search(_ term: String) throws -> [PackageInfo] {
        guard Brew.valid(term) else { throw Problem(tr("Invalid search", "Búsqueda inválida")) }
        var list = [PackageInfo]()
        for kind in [Kind.formula, .cask] {
            let search = try run(["search", kind.flag, term])
            if search.status != 0 && search.error.contains("No formulae or casks found") { continue }
            let data = try search.checked()
            let names = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isWhitespace)
                .map(String.init).filter(Brew.valid).prefix(25)
            if !names.isEmpty {
                list += try PackageInfo.decode(run(["info", "--json=v2", kind.flag] + Array(names)).checked())
            }
        }
        return list
    }
}
