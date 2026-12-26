import Foundation
import Observation

@MainActor @Observable final class BrewState {
    var prefix = Brew.detected.first ?? .arm
    private(set) var inventory: [PackageInfo]?
    private(set) var results: [PackageInfo] = []
    private(set) var services: [Service] = []
    private(set) var taps: [String] = []
    private(set) var report: Report?

    var packages: [PackageInfo] { inventory ?? [] }
    var updates: [PackageInfo] { packages.filter(\.outdated) }
    var enabled = UserDefaults.standard.bool(forKey: "brewEnabled") {
        didSet { UserDefaults.standard.set(enabled, forKey: "brewEnabled") }
    }
    var upgradeResults: [UpgradeBatch.Result] = []
    var progress: String?
    private(set) var updatesChecked = false
    private var lastScanKey: String { "lastScan-" + prefix.rawValue }

    var scanDue: Bool {
        let defaults = UserDefaults.standard
        let days = defaults.integer(forKey: "days")
        let last = defaults.object(forKey: lastScanKey) as? Date ?? .distantPast
        return enabled && days > 0 && prefix.available && Date().timeIntervalSince(last) >= Double(days) * 86400
    }

    func clear() {
        inventory = nil
        updatesChecked = false
        services = []
        taps = []
        results = []
        report = nil
    }

    func load(checkUpdates: Bool = false) async throws {
        guard enabled else { throw Problem("Homebrew") }
        let client = prefix.client
        clear()
        inventory = try await Task.detached { try client.inventory(checkUpdates: checkUpdates) }.value
        updatesChecked = checkUpdates
    }

    func upgrade(_ batch: UpgradeBatch) async throws {
        guard enabled, prefix == batch.prefix else { throw UpgradeBatch.changed }
        let client = prefix.client
        defer { progress = nil }
        upgradeResults = await Task.detached { [weak self] in
            await client.applyUpgrades(batch) { [weak self] index, kind in
                await self?.showProgress(index + 1, total: batch.groups.count, kind: kind)
            }
        }.value
    }

    private func showProgress(_ index: Int, total: Int, kind: Kind) {
        let label = kind == .formula ? tr("Packages", "Paquetes") : tr("Apps and casks", "Apps y casks")
        progress = "\(label) · \(index)/\(total)"
    }

    func scan(refresh: Bool = true) async throws -> Report {
        if refresh || !updatesChecked { try await load(checkUpdates: true) }
        let client = prefix.client
        let snapshot = packages
        let cisa = UserDefaults.standard.bool(forKey: "cisa")
        let scan = try await Task.detached {
            try await client.scan(inventory: snapshot) { cisa ? await CISA.exploitedIDs() : nil }
        }.value
        report = scan
        UserDefaults.standard.set(scan.date, forKey: lastScanKey)
        return scan
    }

    func search(_ text: String) async throws {
        let client = prefix.client
        results = []
        results = try await Task.detached { try client.search(text) }.value
    }

    func loadServices() async throws {
        let client = prefix.client
        services = try await Task.detached { try client.services() }.value
    }

    func loadTaps() async throws {
        let client = prefix.client
        taps = try await Task.detached { try client.taps() }.value
    }
}
