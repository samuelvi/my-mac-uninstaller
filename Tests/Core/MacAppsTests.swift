import Foundation
import Testing
@testable import UninstallerCore

@Test func embeddedPluginsStayWithTheAppButLinksAndDriversRequireReview() throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let fm = FileManager.default
    let plugin = f.app.url.appendingPathComponent("Contents/PlugIns/TCX7ZipFS.bundle")
    try fm.createDirectory(at: plugin, withIntermediateDirectories: true)
    #expect(EmbeddedComponents.selfContained([plugin]))
    let link = plugin.deletingLastPathComponent().appendingPathComponent("Link.bundle")
    try fm.createSymbolicLink(at: link, withDestinationURL: plugin)
    #expect(!EmbeddedComponents.selfContained([plugin, link]))
    let driver = plugin.deletingLastPathComponent().appendingPathComponent("Driver.systemextension")
    try fm.createDirectory(at: driver, withIntermediateDirectories: true)
    #expect(!EmbeddedComponents.selfContained([driver]))
    #expect(VendorTool.matches("Uninstall Demo.app", appName: "Demo", sharedFolder: true))
    #expect(!VendorTool.matches("Uninstall Another.app", appName: "Demo", sharedFolder: true))
    #expect(!VendorTool.matches("Uninstall Demo Pro.app", appName: "Demo", sharedFolder: true))
    #expect(!VendorTool.matches("Uninstall Demo.sh", appName: "Demo", sharedFolder: false))
}

@Test func reviewResiduesOnlyAfterRemovalAndRestoreOnlySelectedFiles() async throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let app = RemovedApp(f.app)
    let fm = FileManager.default
    let scope = f.engine.scope
    let cache = scope.library.appendingPathComponent("Caches/\(app.bundle)")
    let link = scope.library.appendingPathComponent("WebKit/\(app.bundle)")
    let byHost = scope.library.appendingPathComponent("Preferences/ByHost")
    for path in [cache, byHost, link.deletingLastPathComponent(), scope.library.appendingPathComponent("Caches/\(app.bundle).extra"),
                 scope.library.appendingPathComponent("Group Containers/\(app.bundle)")] {
        try fm.createDirectory(at: path, withIntermediateDirectories: true)
    }
    try fm.createSymbolicLink(at: link, withDestinationURL: cache)
    let host = byHost.appendingPathComponent("\(app.bundle).\(UUID().uuidString).plist")
    try Data().write(to: host)
    try Data().write(to: byHost.appendingPathComponent("\(app.bundle).other.plist"))
    #expect(throws: Problem.self) { try f.engine.validateCleanup(app, installed: false, running: false) }
    _ = try f.move(f.app.url)
    #expect(throws: Problem.self) { try f.engine.validateCleanup(app, installed: true, running: false) }
    #expect(throws: Problem.self) { try f.engine.validateCleanup(app, installed: false, running: true) }
    try f.engine.validateCleanup(app, installed: false, running: false)
    let review = Cleanup(app: app, items: scope.residues(for: app))
    #expect(Set(review.items.map(\.id)) == [cache.path, link.path, f.prefs.path, host.path])
    #expect(scope.permitsResidue(host, bundle: app.bundle, directory: false))
    #expect(throws: Problem.self) { try review.confirmedItems([link.path], current: review) }
    let record = try await f.recovery.clean(review, selected: [cache.path], current: review, validate: {}, move: f.move)
    #expect(!fm.fileExists(atPath: cache.path))
    #expect(fm.fileExists(atPath: f.prefs.path))
    try f.recovery.restore(record, move: fm.moveItem)
    #expect(fm.fileExists(atPath: cache.path))
}

@Test func cleanupRefusesStalePreferencesAndForeignPathsBeforeMovingAnything() async throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let app = RemovedApp(f.app)
    _ = try f.move(f.app.url)
    let scope = f.engine.scope
    let before = Cleanup(app: app, items: scope.residues(for: app))
    try Data("new".utf8).write(to: f.prefs, options: .atomic)
    let after = Cleanup(app: app, items: scope.residues(for: app))
    await #expect(throws: Problem.self) {
        try await f.recovery.clean(before, selected: [f.prefs.path], current: after, validate: {}, move: f.move)
    }
    let other = scope.library.appendingPathComponent("Application Support/\(app.bundle).extra")
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    let forged = Cleanup(app: app, items: [Candidate(url: other, safety: .optional, reason: "", size: 0, stamp: try Stamp.read(other))])
    await #expect(throws: Problem.self) {
        try await f.recovery.clean(forged, selected: [other.path], current: forged, validate: {}, move: f.move)
    }
    #expect(try f.recovery.journal.history().isEmpty)
    #expect(try Data(contentsOf: f.prefs) == Data("new".utf8))
}

@Test func macUpdatesRespectTheProviderAndRequireAuthenticatedFeedMetadata() throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let key = Data(repeating: 1, count: 32).base64EncodedString()
    let url = "https://example.org/appcast.xml"
    #expect(MacUpdateSource.feed(in: ["SUFeedURL": url]) == nil)
    #expect(MacUpdateSource.feed(in: ["SUFeedURL": "http://example.org", "SUPublicEDKey": key]) == nil)
    var app = f.app
    app.updateFeed = MacUpdateSource.feed(in: ["SUFeedURL": url, "SUPublicEDKey": key])
    let feed = try #require(app.updateFeed)
    #expect(MacUpdateSource.source(for: AppEntry(app: app, origin: .local, protection: nil)) == .sparkle(feed))
    let data = Data(#"{"formulae":[],"casks":[{"token":"demo","installed":"2","artifacts":[{"app":["Demo.app"]}]}]}"#.utf8)
    let cask = try #require(PackageInfo.decode(data).first)
    #expect(MacUpdateSource.source(for: AppEntry(app: app, origin: .homebrew(.arm, cask), protection: nil)) == nil)
    #expect(MacUpdateSource.source(for: AppEntry(app: app, origin: .ambiguous, protection: nil)) == nil)
}

@Test func storeChecksMatchIdentityAndCompareVersionsNumerically() throws {
    let f = try Fixture()
    defer { try? f.clear() }
    func check(_ version: String, _ id: String = "org.example.demo", kind: String = "mac-software") throws -> MacUpdateResult {
        let json = #"{"results":[{"kind":"\#(kind)","bundleId":"\#(id)","version":"\#(version)","trackId":123}]}"#
        return try MacUpdateResult.store(Data(json.utf8), app: f.app)
    }
    #expect(try check("2.0.0") == .current)
    #expect(try check("10.1") == .available("10.1", storeID: 123))
    #expect(try check("3", "org.example.other") == .unknown)
    #expect(try check("3", kind: "software") == .unknown)
    #expect(try check("3.beta") == .unknown)
}
