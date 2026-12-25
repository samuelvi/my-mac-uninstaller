import AppKit
import Security

enum Scanner {
    static var roots: [URL] {
        [URL(fileURLWithPath: "/Applications"), FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
    }

    private static func signature(_ url: URL, verify: Bool) -> (String, [String], [String]) {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else {
            return ("", [], [])
        }
        if verify && SecStaticCodeCheckValidity(code, [], nil) != errSecSuccess { return ("", [], []) }
        var raw: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &raw) == errSecSuccess,
              let info = raw as? [String: Any] else { return ("", [], []) }
        let entitlements = info[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        return (info[kSecCodeInfoTeamIdentifier as String] as? String ?? "",
                entitlements?["com.apple.security.application-groups"] as? [String] ?? [],
                Array((entitlements?["com.apple.developer.networking.networkextension"] as? [String]) ?? []))
    }

    static func read(_ url: URL, verify: Bool = false) -> InstalledApp? {
        let fm = FileManager.default
        guard url.pathExtension.lowercased() == "app",
              (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              let plist = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let id = plist["CFBundleIdentifier"] as? String, !id.isEmpty else { return nil }
        let (team, groups, network) = signature(url, verify: verify)
        let contents = url.appendingPathComponent("Contents")
        var components = ["Library/SystemExtensions", "Library/LaunchDaemons", "Library/LaunchAgents",
                          "Library/PrivilegedHelperTools", "Library/LoginItems", "Library/Extensions",
                          "Library/LaunchServices", "PlugIns"].filter {
            fm.fileExists(atPath: contents.appendingPathComponent($0).path)
        }
        if plist["SMPrivilegedExecutables"] != nil { components.append("SMPrivilegedExecutables") }
        components += network
        for dir in [url.deletingLastPathComponent(), contents.appendingPathComponent("Resources")] {
            let siblings = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
            components += siblings.filter {
                ($0.localizedCaseInsensitiveContains("uninstall") || $0.localizedCaseInsensitiveContains("desinstal")) &&
                (dir != url.deletingLastPathComponent() || !roots.map(\.path).contains(dir.path) ||
                 $0.localizedCaseInsensitiveContains(url.deletingPathExtension().lastPathComponent))
            }
        }
        let arch = Bundle(url: url)?.executableArchitectures?.compactMap { number -> String? in
            switch number.intValue {
            case 0x0100000c: "arm64"
            case 0x01000007: "x86_64"
            default: nil
            }
        }.joined(separator: " + ") ?? ""
        return InstalledApp(url: url, name: url.deletingPathExtension().lastPathComponent,
            bundle: id, version: plist["CFBundleShortVersionString"] as? String ?? "—",
            team: team, architecture: arch, store: fm.fileExists(atPath: contents.appendingPathComponent("_MASReceipt/receipt").path),
            groups: groups.sorted(), components: components.sorted())
    }

    static func inventory() -> [InstalledApp] {
        let fm = FileManager.default
        var apps = [InstalledApp]()
        for root in roots {
            guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey],
                                                  options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in enumerator {
                if enumerator.level >= 3 { enumerator.skipDescendants() }
                if url.pathExtension.lowercased() == "app" {
                    enumerator.skipDescendants()
                    if let app = read(url) { apps.append(app) }
                }
            }
        }
        return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func running(_ app: InstalledApp) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundle).isEmpty
    }

    @MainActor static func requestQuit(_ app: InstalledApp) {
        guard app.bundle != Bundle.main.bundleIdentifier else { return }
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: app.bundle)
            where running.bundleURL?.path == app.id {
            running.terminate()
        }
    }

    static func packageReceipts(_ app: InstalledApp) throws -> Bool {
        let result = try Runner.run("/usr/sbin/pkgutil", ["--file-info-plist", app.id])
        guard result.status == 0,
              let info = try PropertyListSerialization.propertyList(from: result.data, format: nil) as? [String: Any] else {
            // Some macOS versions return no record for a drag-installed application.
            if result.data.isEmpty && result.error.isEmpty && result.status == 1 { return false }
            throw Problem(tr("Cannot verify package receipts", "No se pudieron comprobar los recibos PKG"))
        }
        return !(info["pkgids"] as? [String] ?? []).isEmpty || info["pkgid"] != nil ||
            !(info["pkg-info"] as? [Any] ?? []).isEmpty || info["pkg-info"] is [String: Any]
    }
}
