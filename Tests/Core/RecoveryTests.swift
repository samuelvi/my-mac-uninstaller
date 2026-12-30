import Foundation
import Testing
@testable import UninstallerCore

struct Fixture {
    let root: URL
    let app: InstalledApp
    let engine: SafetyEngine
    let recovery: Recovery
    let prefs: URL
    var review: Review { engine.review(app, inventory: [app]) }

    init() throws {
        let fm = FileManager.default
        // Avoid macOS's /var symlink without weakening the path checks under test.
        let project = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let base = project.appendingPathComponent("tmp/recovery-\(UUID().uuidString)")
        root = base
        let apps = base.appendingPathComponent("Applications")
        let library = base.appendingPathComponent("Library")
        let appURL = apps.appendingPathComponent("Demo.app")
        let trash = base.appendingPathComponent("Trash")
        prefs = library.appendingPathComponent("Preferences/org.example.demo.plist")
        for dir in [appURL, trash, prefs.deletingLastPathComponent()] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try Data("settings".utf8).write(to: prefs)
        try Data("contents".utf8).write(to: appURL.appendingPathComponent("file"))
        app = InstalledApp(url: appURL, name: "Demo", bundle: "org.example.demo", version: "2",
                           team: "TEST", architecture: "arm64", store: false, groups: [], components: [])
        let scope = RemovalScope(roots: [apps], library: library)
        engine = SafetyEngine(scope: scope, rules: Rules(version: 1, reviewed: "", entries: []), ignored: [])
        recovery = Recovery(journal: ReceiptJournal(directory: base.appendingPathComponent("History")), trash: trash, scope: scope)
    }

    func move(_ source: URL) throws -> URL {
        let destination = recovery.trash.appendingPathComponent(source.lastPathComponent)
        try FileManager.default.moveItem(at: source, to: destination)
        return destination
    }
    func clear() throws { try FileManager.default.removeItem(at: root) }
}

@Test func journalRoundTripAndConflict() async throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let plan = f.review
    try #require(plan.blockers.isEmpty)
    try #require(plan.items.map(\.safety) == [.application, .optional])
    let record = try await f.recovery.execute(plan, selected: [f.app.id, f.prefs.path], current: f.review, validate: {}, move: f.move)
    #expect(try f.recovery.journal.history().first?.entries.count == 2)
    try Data("new".utf8).write(to: f.prefs)
    #expect(throws: Problem.self) { try f.recovery.restore(record, move: FileManager.default.moveItem) }
    #expect(try Data(contentsOf: f.prefs) == Data("new".utf8))
    try FileManager.default.removeItem(at: f.prefs)
    try f.recovery.restore(record, move: FileManager.default.moveItem)
    #expect(try Data(contentsOf: f.prefs) == Data("settings".utf8))
    #expect(try f.recovery.journal.load(record.id).entries.allSatisfy { $0.state == .restored })
}

@Test func deniedOrCancelledTrashKeepsPreferencesAndAllowsFreshReview() async throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let selected: Set = [f.app.id, f.prefs.path]
    let denied = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError, userInfo: [
        NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
    ])
    let cancelled = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError, userInfo: [
        NSUnderlyingErrorKey: NSError(domain: NSOSStatusErrorDomain, code: -128)
    ])
    for (error, expected) in [(denied, AppTrashIssue.denied), (cancelled, .cancelled)] {
        await #expect(throws: expected) {
            _ = try await f.recovery.execute(f.review, selected: selected, current: f.review, validate: {}) { url in
                #expect(url.path == f.app.id)
                throw error
            }
        }
        #expect(FileManager.default.fileExists(atPath: f.app.id))
        #expect(try Data(contentsOf: f.prefs) == Data("settings".utf8))
    }
    let attempts = try f.recovery.journal.history()
    #expect(attempts.count == 2)
    #expect(attempts.allSatisfy { $0.entries.map(\.state) == [.failed, .prepared] && $0.restorePaths().isEmpty })
    let result = try await f.recovery.execute(f.review, selected: [f.app.id], current: f.review, validate: {}, move: f.move)
    #expect(result.restorePaths() == [f.app.id])
    #expect(FileManager.default.fileExists(atPath: f.prefs.path))
}

@Test func uncertainMoveCannotAuthorizePreferenceRemoval() async throws {
    let f = try Fixture()
    defer { try? f.clear() }
    await #expect(throws: Problem.self) {
        _ = try await f.recovery.execute(f.review, selected: [f.app.id, f.prefs.path], current: f.review, validate: {}) { url in
            _ = try f.move(url)
            return f.root.appendingPathComponent("Demo.app")
        }
    }
    let saved = try #require(f.recovery.journal.history().first)
    #expect(saved.entries.map(\.state) == [.moving, .prepared])
    #expect(saved.restorePaths().isEmpty)
    #expect(FileManager.default.fileExists(atPath: f.prefs.path))
}

@Test func interruptedOperationRecoversFirstItem() async throws {
    let f = try Fixture()
    defer { try? f.clear() }
    await #expect(throws: Problem.self) {
        _ = try await f.recovery.execute(f.review, selected: [f.app.id, f.prefs.path], current: f.review, validate: {}) { url in
            if url.path == f.prefs.path { throw Problem("simulated failure") }
            return try f.move(url)
        }
    }
    let saved = try #require(f.recovery.journal.history().first)
    #expect(saved.entries.map(\.state) == [.trashed, .moving])
    #expect(saved.restorePaths() == [f.app.id])
    try f.recovery.restore(saved, move: FileManager.default.moveItem)
    #expect(FileManager.default.fileExists(atPath: f.app.id))
    #expect(try f.recovery.journal.load(saved.id).issue != nil)
}

@Test func refuseReplacedFileBeforeFirstMove() async throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let plan = f.review
    try Data("replacement".utf8).write(to: f.prefs, options: .atomic)
    await #expect(throws: Problem.self) {
        _ = try await f.recovery.execute(plan, selected: [f.app.id, f.prefs.path], current: f.review, validate: {}, move: f.move)
    }
    #expect(FileManager.default.fileExists(atPath: f.app.id))
}

@Test func protectedLinksAndDuplicateIdentity() async throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let duplicate = f.engine.review(f.app, inventory: [f.app, f.app])
    #expect(duplicate.items.last?.safety == .protected)
    try FileManager.default.removeItem(at: f.prefs)
    try FileManager.default.createSymbolicLink(at: f.prefs, withDestinationURL: f.app.url)
    #expect(f.review.items.last?.safety == .blocked)
    await #expect(throws: Problem.self) {
        _ = try await f.recovery.execute(f.review, selected: [f.app.id, f.prefs.path], current: f.review, validate: {}, move: f.move)
    }
    #expect(!RemovalScope.validID("../evil"))
    #expect(!RemovalScope.validID("org..demo"))
}

@Test func activeAppAndUnexpectedItemsAreBlocked() async throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let plan = f.review
    await #expect(throws: Problem.self) {
        _ = try await f.recovery.execute(plan, selected: [f.app.id], current: f.review, validate: { throw Problem("running") }, move: f.move)
    }
    await #expect(throws: Problem.self) {
        _ = try await f.recovery.execute(plan, selected: [f.app.id, f.root.appendingPathComponent("Documents").path],
                                   current: f.review, validate: {}, move: f.move)
    }
    #expect(try f.recovery.journal.history().isEmpty)
    #expect(FileManager.default.fileExists(atPath: f.app.id))
}

@Test func keepCachesSupportAndSimilarNames() async throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let fm = FileManager.default
    for path in ["Application Support/org.example.demo", "Caches/org.example.demo", "Caches/org.example.demo.extra"] {
        try fm.createDirectory(at: f.engine.scope.library.appendingPathComponent(path), withIntermediateDirectories: true)
    }
    let review = f.review
    #expect(review.items.filter { $0.safety == .protected }.count == 2)
    #expect(!review.items.contains { $0.id.hasSuffix(".extra") })
    _ = try await f.recovery.execute(review, selected: [f.app.id], current: f.review, validate: {}, move: f.move)
    #expect(fm.fileExists(atPath: f.prefs.path))
    #expect(fm.fileExists(atPath: f.engine.scope.library.appendingPathComponent("Caches/org.example.demo").path))
}

@Test func staleRestoreCannotSilentlyChangeTheConfirmedSelection() async throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let record = try await f.recovery.execute(f.review, selected: [f.app.id, f.prefs.path], current: f.review, validate: {}, move: f.move)
    try f.recovery.restore(record, only: f.prefs.path, move: FileManager.default.moveItem)
    #expect(throws: Problem.self) {
        try f.recovery.restore(record, move: FileManager.default.moveItem)
    }
    #expect(!FileManager.default.fileExists(atPath: f.app.id))
}

@Test func preferencesRequireTheExactAppInTheInventory() throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let other = InstalledApp(url: f.app.url.deletingLastPathComponent().appendingPathComponent("Other.app"),
                             name: "Other", bundle: f.app.bundle, version: "2", team: "TEST",
                             architecture: "arm64", store: false, groups: [], components: [])
    let review = f.engine.review(f.app, inventory: [other])
    #expect(review.items.first { $0.id == f.prefs.path }?.safety == .protected)
}

@Test func newBlockerCancelsRemovalBeforeWritingTheJournal() async throws {
    let f = try Fixture()
    defer { try? f.clear() }
    let confirmed = f.review
    let current = f.engine.review(f.app, inventory: [f.app], running: true)
    await #expect(throws: Problem.self) {
        _ = try await f.recovery.execute(confirmed, selected: confirmed.initialSelection, current: current,
                                   validate: {}, move: f.move)
    }
    #expect(try f.recovery.journal.history().isEmpty)
    #expect(FileManager.default.fileExists(atPath: f.app.id))
}
