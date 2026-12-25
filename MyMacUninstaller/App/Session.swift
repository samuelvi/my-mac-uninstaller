import Foundation
import Observation
import SwiftData

@MainActor @Observable final class Session {
    var page = SectionID.overview
    var query = ""
    private(set) var busy = false
    var notice: String?
    var proposal: Proposal?
    var live = false
    let brew = BrewState()
    private(set) var inventory = Uninstaller.Inventory(apps: [], protectedIDs: [], remnants: [])
    private(set) var review: Review?
    var selected: Set<String> = []
    private(set) var receipts: [Receipt] = []
    private(set) var ignored = Set(UserDefaults.standard.stringArray(forKey: "ignored") ?? [])
    @ObservationIgnored var context: ModelContext?

    var selectedBytes: Int64 {
        review?.items.filter { selected.contains($0.id) }.compactMap(\.size).reduce(0, +) ?? 0
    }

    private func perform(_ job: @escaping @MainActor () async throws -> Void) {
        guard !busy, proposal == nil else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await job() }
            catch { notice = error.localizedDescription }
        }
    }

    private func log(_ action: String, _ result: String) throws {
        guard let context else { throw Problem("SwiftData") }
        context.insert(Event(action, result))
        try context.save()
    }

    func refresh() {
        perform { try await self.reload() }
    }

    private func reload(scan: Bool = false) async throws {
        review = nil
        selected = []
        receipts = try await Task.detached { try Uninstaller.recovery.journal.history() }.value
        let exclusions = ignored
        inventory = try await Task.detached { try Uninstaller.inventory(ignored: exclusions) }.value
        if scan {
            try await scanPackages()
        } else if brew.enabled && brew.prefix.available {
            try await brew.load()
        }
    }

    func exclude(_ bundle: String) {
        guard !busy, proposal == nil else { return }
        if !ignored.insert(bundle).inserted { ignored.remove(bundle) }
        UserDefaults.standard.set(Array(ignored), forKey: "ignored")
        refresh()
    }

    func inspect(_ app: InstalledApp) {
        perform {
            self.review = nil
            self.selected = []
            let exclusions = self.ignored
            let allowBrew = self.brew.enabled
            let review = try await Task.detached {
                try Uninstaller.inspect(app, ignored: exclusions, allowBrew: allowBrew)
            }.value
            self.review = review
            self.selected = review.initialSelection
        }
    }

    func requestQuit(_ app: InstalledApp) {
        guard live, !busy, proposal == nil, review?.app == app else { return }
        Scanner.requestQuit(app)
    }

    private func scanPackages() async throws {
        let scan = try await brew.scan()
        let total = scan.alerts.count
        let summary = "\(scan.checked) · \(total) " + tr("alerts", "avisos")
        try log("brew vulns · \(brew.prefix.rawValue)", summary + (scan.complete ? "" : " · " + tr("partial", "parcial")))
        try await ScanNotifications.send(count: total)
    }

    func scheduledScan() {
        if brew.scanDue { perform { try await self.scanPackages() } }
    }

    func brewQuery(_ section: SectionID, _ text: String = "") {
        perform {
            let brew = self.brew
            guard brew.enabled, brew.prefix.available else { return }
            switch section {
            case .discover: try await brew.search(text)
            case .services: try await brew.loadServices()
            case .taps: try await brew.loadTaps()
            case .overview:
                let client = brew.prefix.client
                self.notice = try await Task.detached { try client.diagnostics() }.value
            case .updates: try await brew.load(checkUpdates: true)
            case .coverage, .alerts, .patches: try await self.scanPackages()
            case .installed, .dependencies: try await brew.load()
            default: break
            }
        }
    }

    func plan(_ action: Change, _ names: [String], _ kind: Kind = .formula) {
        perform {
            guard self.brew.enabled else { return }
            let client = self.brew.prefix.client
            let plan = try await Task.detached { try client.plan(action, names, kind: kind) }.value
            self.proposal = .brew(plan)
        }
    }

    func confirm() {
        guard live, !busy, let proposal else { return }
        self.proposal = nil
        perform { try await self.apply(proposal) }
    }

    private func apply(_ proposal: Proposal) async throws {
        guard live else { return }
        let exclusions = ignored
        let allowedBrew = brew.enabled ? brew.prefix : nil
        try log(proposal.title, tr("Started", "Iniciada"))
        var failures: [String] = []
        do {
            if case .brew(let plan) = proposal { try log(plan.command, plan.previousVersions) }
            let result = try await Task.detached {
                try proposal.execute(ignored: exclusions, allowedBrew: allowedBrew)
            }.value
            notice = result.map { String($0.suffix(3000)) }
        } catch {
            failures.append(error.localizedDescription)
        }

        let status = failures.isEmpty ? tr("Command completed", "Operación ejecutada")
                                      : tr("Failed. Check changes.", "Falló. Revisa los cambios.")
        do { try log(proposal.title, status) }
        catch { failures.append("SwiftData: " + error.localizedDescription) }

        // Even a failed command can have moved files or changed installed packages.
        do { try await reload(scan: proposal.requiresScan) }
        catch { failures.append(tr("Refresh failed: ", "Falló la actualización: ") + error.localizedDescription) }
        guard failures.isEmpty else { throw Problem(([status] + failures).joined(separator: "\n")) }
        page = proposal.requiresScan ? .alerts : .history
    }
}
