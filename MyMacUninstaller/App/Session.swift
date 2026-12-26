import Foundation
import Observation
import SwiftData

@MainActor @Observable final class Session {
    var page = SectionID.apps
    var query = ""
    private(set) var busy = false
    var notice: String?
    var proposal: Proposal?
    var live = false
    let brew = BrewState()
    @ObservationIgnored lazy var appUpdates = AppUpdater(session: self)
    private(set) var inventory: Uninstaller.Inventory?
    private(set) var revision = 0
    private(set) var receipts: [Receipt] = []
    private(set) var ignored = Set(UserDefaults.standard.stringArray(forKey: "ignored") ?? [])
    @ObservationIgnored var context: ModelContext?

    var catalog: Catalog {
        Catalog(apps: inventory?.apps ?? [], protection: inventory?.protection ?? [:],
                packages: brew.packages, prefix: brew.prefix,
                ownershipKnown: Brew.detected.isEmpty || (brew.inventory != nil && Brew.detected == [brew.prefix]))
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

    func configureBrew(enabled: Bool) {
        guard !busy, proposal == nil else { return }
        brew.enabled = enabled
        brew.clear()
        brew.upgradeResults = []
        refresh()
    }

    private func reload() async throws {
        defer { revision += 1 }
        let exclusions = ignored
        inventory = try await Task.detached { try Uninstaller.inventory(ignored: exclusions) }.value
        do {
            receipts = try await Task.detached { try Uninstaller.recovery.journal.history() }.value
        } catch {
            receipts = []
            notice = tr("History: ", "Historial: ") + error.localizedDescription
        }
        brew.clear()
        if brew.enabled && brew.prefix.available {
            try await brew.load(checkUpdates: page == .updates)
            if page == .services { try await brew.loadServices() }
            if page == .taps { try await brew.loadTaps() }
        }
    }

    func exclude(_ bundle: String) {
        guard !busy, proposal == nil else { return }
        if !ignored.insert(bundle).inserted { ignored.remove(bundle) }
        UserDefaults.standard.set(Array(ignored), forKey: "ignored")
        refresh()
    }

    func uninstallCask(_ app: InstalledApp, package: PackageInfo, prefix: Brew) {
        perform {
            guard self.brew.enabled, prefix == self.brew.prefix else { throw Problem("Homebrew") }
            let exclusions = self.ignored
            let plan = try await Task.detached {
                try Uninstaller.verifyCask(app, package: package, prefix: prefix, ignored: exclusions)
                return try prefix.client.plan(.uninstall, [package.name], kind: .cask)
            }.value
            self.proposal = .cask(app, package, plan)
        }
    }

    func prepareUpgrades(_ packages: [PackageInfo]) {
        perform {
            guard self.brew.enabled else { throw Problem("Homebrew") }
            let client = self.brew.prefix.client
            let batch = try await Task.detached { try client.prepareUpgrades(packages) }.value
            self.proposal = .upgrades(batch)
        }
    }

    private func scanPackages(refresh: Bool = true) async throws {
        let scan = try await brew.scan(refresh: refresh)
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
            case .updates: try await brew.load(checkUpdates: true)
            case .coverage, .alerts, .patches: try await self.scanPackages()
            case .installed, .dependencies: try await brew.load()
            default: break
            }
        }
    }

    func diagnostics() {
        perform {
            guard self.brew.enabled else { return }
            let client = self.brew.prefix.client
            self.notice = try await Task.detached { try client.diagnostics() }.value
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

    func confirm(authorizedOnce: Bool) {
        guard live || authorizedOnce, !busy, let proposal else { return }
        self.proposal = nil
        perform { try await self.apply(proposal) }
    }

    private func apply(_ proposal: Proposal) async throws {
        let exclusions = ignored
        let allowedBrew = brew.enabled ? brew.prefix : nil
        try log(proposal.title, tr("Started", "Iniciada"))
        var failures: [String] = []
        do {
            for plan in proposal.plans { try log(plan.command, plan.previousVersions) }
            if case .upgrades(let batch) = proposal {
                page = .updates
                try await brew.upgrade(batch)
                let incomplete = brew.upgradeResults.filter { $0.state != .updated }
                if !incomplete.isEmpty {
                    failures.append(tr("Not confirmed: ", "Sin confirmar: ") + incomplete.map(\.package.name).joined(separator: ", "))
                }
            } else {
                _ = try await Task.detached {
                    try proposal.execute(ignored: exclusions, allowedBrew: allowedBrew)
                }.value
                notice = proposal.title + "\n" + tr("Operation completed.", "Operación completada.")
            }
        } catch {
            failures.append(error.localizedDescription)
        }

        let status = failures.isEmpty ? tr("Command completed", "Operación ejecutada")
                                      : tr("Check the result.", "Revisa el resultado.")
        do { try log(proposal.title, status) }
        catch { failures.append("SwiftData: " + error.localizedDescription) }

        // Even a failed command can have moved files or changed installed packages.
        do {
            try await reload()
            if case .upgrades = proposal {
                do { try await scanPackages(refresh: false) }
                catch { failures.append(tr("Security scan: ", "Análisis de seguridad: ") + error.localizedDescription) }
            }
        }
        catch { failures.append(tr("Refresh failed: ", "Falló la actualización: ") + error.localizedDescription) }
        guard failures.isEmpty else { throw Problem(([status] + failures).joined(separator: "\n")) }
        if case .remove = proposal { page = .history }
    }
}
