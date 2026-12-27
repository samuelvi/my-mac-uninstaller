import Foundation

struct Cleanup: Sendable {
    let app: RemovedApp
    let items: [Candidate]

    func confirmedItems(_ selected: Set<String>, current: Cleanup) throws -> [Candidate] {
        let choices = items.filter { selected.contains($0.id) }
        guard app == current.app, !selected.isEmpty, Set(choices.map(\.id)) == selected,
              choices.count == selected.count, choices.allSatisfy({ $0.safety == .optional }),
              choices == current.items.filter({ selected.contains($0.id) }) else {
            throw Problem(tr("Leftovers changed. Review again.", "Los residuos han cambiado. Vuelve a revisarlos."))
        }
        return choices
    }
}

extension RemovalScope {
    private func residuePaths(_ id: String) -> [(path: String, directory: Bool)] {
        let directories = ["Caches/\(id)", "Logs/\(id)", "Saved Application State/\(id).savedState",
                           "WebKit/\(id)", "HTTPStorages/\(id)", "Application Support/\(id)",
                           "Containers/\(id)/Data/Library/Caches/\(id)"]
        let files = ["Preferences/\(id).plist", "Cookies/\(id).binarycookies",
                     "HTTPStorages/\(id).binarycookies", "Containers/\(id)/Data/Library/Preferences/\(id).plist"]
        return files.map { ($0, false) } + directories.map { ($0, true) }
    }

    private func hostPreference(_ name: String, bundle: String) -> Bool {
        let prefix = bundle + "."
        guard name.hasPrefix(prefix), name.hasSuffix(".plist") else { return false }
        return UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(6))) != nil
    }

    func permitsResidue(_ url: URL, bundle: String, directory: Bool) -> Bool {
        guard Self.permitsBundle(bundle), url.isFileURL, url.path == url.standardizedFileURL.path else { return false }
        if !directory, url.deletingLastPathComponent().path == library.appendingPathComponent("Preferences/ByHost").path {
            return hostPreference(url.lastPathComponent, bundle: bundle)
        }
        return residuePaths(bundle).contains {
            $0.directory == directory && library.appendingPathComponent($0.path).path == url.path
        }
    }

    func residues(for app: RemovedApp) -> [Candidate] {
        guard Self.permitsBundle(app.bundle) else { return [] }
        var candidates = residuePaths(app.bundle)
        let byHost = library.appendingPathComponent("Preferences/ByHost")
        if (try? Stamp.read(byHost).directory) == true,
           let files = try? FileManager.default.contentsOfDirectory(atPath: byHost.path) {
            for name in files.sorted() where hostPreference(name, bundle: app.bundle) {
                candidates.append(("Preferences/ByHost/" + name, false))
            }
        }
        return candidates.compactMap { path, directory in
            let url = library.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            guard let stamp = try? Stamp.read(url), stamp.directory == directory else {
                return Candidate(url: url, safety: .blocked, reason: tr("Unverified path", "Ruta no verificada"),
                                 size: nil, stamp: nil)
            }
            let reason = path.hasPrefix("Application Support/")
                ? tr("May contain projects or personal data. Inspect in Finder first.",
                     "Puede contener proyectos o datos personales. Revisa antes en Finder.")
                : tr("Settings or local data", "Ajustes o datos locales")
            return Candidate(url: url, safety: .optional, reason: reason, size: SafetyEngine.size(url), stamp: stamp)
        }
    }
}

extension SafetyEngine {
    func validateCleanup(_ app: RemovedApp, installed: Bool, running: Bool) throws {
        guard scope.permitsApp(URL(fileURLWithPath: app.path), bundle: app.bundle),
              !ignored.contains(app.bundle), rules.match(app.bundle) == nil else {
            throw Problem(tr("Settings protected by policy.", "La política protege los ajustes de esta app."))
        }
        guard !running, !installed, !FileManager.default.fileExists(atPath: app.path) else {
            throw Problem(tr("Finish uninstalling and quit all copies before checking again.",
                             "Termina la desinstalación y cierra todas las copias antes de volver a comprobar."))
        }
        let agent = scope.library.appendingPathComponent("LaunchAgents/\(app.bundle).plist")
        guard !FileManager.default.fileExists(atPath: agent.path) else {
            throw Problem(tr("A login agent remains: ", "Queda un agente de inicio: ") + agent.path)
        }
    }
}
