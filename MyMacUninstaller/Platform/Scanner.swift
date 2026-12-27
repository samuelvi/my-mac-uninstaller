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
                          "Library/PrivilegedHelperTools", "Library/Extensions", "Library/LaunchServices"].filter {
            fm.fileExists(atPath: contents.appendingPathComponent($0).path)
        }
        let plugins = contents.appendingPathComponent("PlugIns")
        if fm.fileExists(atPath: plugins.path) {
            let children = try? fm.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            if (try? Stamp.read(plugins).directory) != true || children.map(EmbeddedComponents.selfContained) != true {
                components.append("PlugIns")
            }
        }
        let login = contents.appendingPathComponent("Library/LoginItems")
        if fm.fileExists(atPath: login.path) {
            let items = try? fm.contentsOfDirectory(at: login, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            if items?.allSatisfy({ $0.pathExtension == "app" && (try? Stamp.read($0).directory) == true }) != true {
                components.append("Library/LoginItems")
            }
        }
        if plist["SMPrivilegedExecutables"] != nil { components.append("SMPrivilegedExecutables") }
        components += network
        components += uninstallers(for: url).map(\.lastPathComponent)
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
            groups: groups.sorted(), components: components.sorted(), updateFeed: MacUpdateSource.feed(in: plist))
    }

    private static func uninstallers(for app: URL) -> [URL] {
        let parent = app.deletingLastPathComponent()
        let folders = ["Resources", "Helpers", "MacOS", "Library"].map { app.appendingPathComponent("Contents/" + $0) }
        return ([parent] + folders).flatMap { folder -> [URL] in
            let shared = folder.path == parent.path &&
                parent.lastPathComponent.caseInsensitiveCompare(app.deletingPathExtension().lastPathComponent) != .orderedSame
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            return files.filter {
                $0.path != app.path && VendorTool.matches($0.lastPathComponent,
                    appName: app.deletingPathExtension().lastPathComponent, sharedFolder: shared)
            }
        }
    }

    static func vendorTool(for app: InstalledApp) -> VendorTool? {
        guard !app.team.isEmpty, RemovalScope.permitsBundle(app.bundle),
              Uninstaller.recovery.scope.permitsApp(app.url, bundle: app.bundle) else { return nil }
        if app.bundle == "com.ronnystiftel.docktopus" { return .docktopus }
        let tools = uninstallers(for: app.url).filter {
            (try? Stamp.read($0).directory) == true && signature($0, verify: true).0 == app.team
        }
        guard tools.count == 1, let tool = tools.first else { return nil }
        return .uninstaller(tool)
    }

    private static func applicationURLs() -> [URL] {
        let fm = FileManager.default
        var urls = [URL]()
        for root in roots {
            guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey],
                                                  options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in enumerator {
                if enumerator.level >= 3 { enumerator.skipDescendants() }
                if url.pathExtension.lowercased() == "app" {
                    enumerator.skipDescendants()
                    urls.append(url)
                }
            }
        }
        return urls
    }

    static func inventory() -> [InstalledApp] {
        applicationURLs().compactMap { read($0) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func installed(_ bundle: String) -> Bool {
        applicationURLs().contains { url in
            let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
            return (info?["CFBundleIdentifier"] as? String)?.caseInsensitiveCompare(bundle) == .orderedSame
        }
    }

    static func running(_ app: InstalledApp) -> Bool {
        running(bundle: app.bundle, path: app.id)
    }

    static func running(bundle: String, path: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty ||
            NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.path.hasPrefix(path + "/") == true }
    }

    @MainActor static func requestQuit(_ app: InstalledApp) {
        guard app.bundle != Bundle.main.bundleIdentifier else { return }
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: app.bundle)
            where running.bundleURL?.path == app.id {
            running.terminate()
        }
        for helper in NSWorkspace.shared.runningApplications
            where helper.bundleURL?.path.hasPrefix(app.id + "/Contents/Library/LoginItems/") == true {
            helper.terminate()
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
