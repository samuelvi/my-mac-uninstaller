import AppKit
import Sparkle

enum StoreUpdates {
    static let updates = URL(string: "macappstore://showUpdatesPage")!

    static func check(_ app: InstalledApp) async throws -> MacUpdateResult {
        var url = URLComponents(string: "https://itunes.apple.com/lookup")!
        url.queryItems = [URLQueryItem(name: "bundleId", value: app.bundle),
                          URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "US"),
                          URLQueryItem(name: "entity", value: "macSoftware")]
        guard let endpoint = url.url else { return .unknown }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: endpoint, timeoutInterval: 12))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return .unknown }
        return try MacUpdateResult.store(data, app: app)
    }
}

/// One explicit Sparkle cycle for another app, using its own feed and keys.
@MainActor final class ExternalUpdater: NSObject, SPUUpdaterDelegate {
    private var updater: SPUUpdater?
    private var completion: CheckedContinuation<MacUpdateResult, Never>?
    private var result = MacUpdateResult.unknown
    private let app: InstalledApp

    init(_ app: InstalledApp) {
        self.app = app
        super.init()
    }

    func run(interactive: Bool) async throws -> MacUpdateResult {
        let target = app
        try await Task.detached { try Uninstaller.verifyLaunch(target) }.value
        try Task.checkCancellation()
        guard let feed = target.updateFeed, let host = Bundle(url: target.url),
              host.bundleIdentifier == target.bundle, let info = host.infoDictionary,
              MacUpdateSource.feed(in: info as NSDictionary) == feed else {
            throw Problem(tr("Update source changed.", "El origen de actualización cambió."))
        }
        let driver = SPUStandardUserDriver(hostBundle: host, delegate: nil)
        let client = SPUUpdater(hostBundle: host, applicationBundle: host, userDriver: driver, delegate: self)
        updater = client
        defer { updater = nil }
        try client.start()
        return await withCheckedContinuation { continuation in
            completion = continuation
            if interactive { client.checkForUpdates() }
            else { client.checkForUpdateInformation() }
        }
    }

    func feedURLString(for updater: SPUUpdater) -> String? { app.updateFeed?.absoluteString }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard completion != nil, updateCheck != .updatesInBackground else { throw CancellationError() }
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        result = .available(item.displayVersionString)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        result = .current
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        completion?.resume(returning: result)
        completion = nil
    }
}
