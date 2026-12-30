import Foundation
import Observation
import SwiftData
import AppKit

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
    private(set) var followUps: [RemovedApp] = {
        guard let data = UserDefaults.standard.data(forKey: "removedApps") else { return [] }
        return (try? JSONDecoder().decode([RemovedApp].self, from: data)) ?? []
    }() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(followUps), forKey: "removedApps") }
    }
    var reviewID: String?
    private(set) var deniedApp: RemovedApp?
    var selectedAppID: String?
    private(set) var macResults: [String: MacUpdateResult] = [:]
    private(set) var macProgress: String?
    private var macCheck: Task<Void, Never>?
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

    var installedCopy: Bool {
        Scanner.roots.contains { Bundle.main.bundleURL.path.hasPrefix($0.path + "/") }
    }

    var canRelaunch: Bool {
        installedCopy && !busy && proposal == nil && macCheck == nil && !appUpdates.checking
    }

    func relaunch() {
        guard canRelaunch else { return }
        perform {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            let replacement = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
            guard !replacement.isTerminated, replacement.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
                throw Problem(tr("Quit with ⌘Q and reopen MyMacUninstaller from Applications.",
                                 "Sal con ⌘Q y vuelve a abrir MyMacUninstaller desde Aplicaciones."))
            }
            NSApp.terminate(nil)
        }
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
        macCheck?.cancel()
        macResults = [:]
        let exclusions = ignored
        inventory = try await Task.detached { try Uninstaller.inventory(ignored: exclusions) }.value
        if let app = deniedApp, inventory?.apps.contains(where: { $0.id == app.path && $0.bundle == app.bundle }) != true {
            deniedApp = nil
        }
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

    func dismissFollowUp(_ app: RemovedApp) {
        followUps.removeAll { $0.id == app.id }
        if deniedApp == app { deniedApp = nil }
        if reviewID == app.id { reviewID = nil }
    }

    private func reviewLeftovers(_ app: InstalledApp) {
        let target = RemovedApp(app)
        followUps.removeAll { $0.id == target.id }
        followUps.insert(target, at: 0)
        reviewID = target.id
        page = .remnants
    }

    func checkMacUpdates(_ entries: [AppEntry]) {
        guard macCheck == nil, !busy, proposal == nil else { return }
        let targets = entries.compactMap { entry -> (InstalledApp, MacUpdateSource)? in
            guard let source = MacUpdateSource.source(for: entry), source != .vendor else { return nil }
            return (entry.app, source)
        }
        macCheck = Task {
            defer { macCheck = nil; macProgress = nil }
            for (index, target) in targets.enumerated() {
                if Task.isCancelled { return }
                let (app, source) = target
                macProgress = "\(index + 1)/\(targets.count) · \(app.name)"
                let result: MacUpdateResult?
                switch source {
                case .store: result = try? await StoreUpdates.check(app)
                case .sparkle: result = try? await ExternalUpdater(app).run(interactive: false)
                case .vendor: continue
                }
                if Task.isCancelled { return }
                macResults[app.id] = result ?? .unknown
            }
        }
    }

    func cancelMacCheck() { macCheck?.cancel() }

    func openApp(_ app: InstalledApp) {
        perform {
            try await Task.detached { try Uninstaller.verifyLaunch(app) }.value
            _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
        }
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
        if case .vendor(let app, let tool) = proposal {
            do {
                try await Uninstaller.openVendor(tool, app: app, ignored: exclusions, allowBrew: allowedBrew != nil)
            } catch {
                try log(proposal.title, error.localizedDescription)
                throw error
            }
            reviewLeftovers(app)
            try log(proposal.title, tr("Opened; removal not yet verified", "Abierto; retirada pendiente de verificar"))
            return
        }
        var failures: [String] = []
        var trashIssue: AppTrashIssue?
        do {
            for plan in proposal.plans { try log(plan.command, plan.previousVersions) }
            if case .macUpdate(let app) = proposal {
                guard macCheck == nil, let feed = app.updateFeed, catalog.entries.contains(where: {
                    $0.app == app && MacUpdateSource.source(for: $0) == .sparkle(feed)
                }) else { throw Problem(tr("Check the app again.", "Vuelve a comprobar la app.")) }
                try await Task.detached { try Uninstaller.verifyUnmanaged(app, allowBrew: allowedBrew != nil) }.value
                _ = try await ExternalUpdater(app).run(interactive: true)
            } else if case .upgrades(let batch) = proposal {
                page = .updates
                try await brew.upgrade(batch)
                let incomplete = brew.upgradeResults.filter { $0.state != .updated }
                if !incomplete.isEmpty {
                    failures.append(tr("Not confirmed: ", "Sin confirmar: ") + incomplete.map(\.package.name).joined(separator: ", "))
                }
            } else {
                _ = try await Task.detached {
                    try await proposal.execute(ignored: exclusions, allowedBrew: allowedBrew)
                }.value
                switch proposal {
                case .remove(let review, _): reviewLeftovers(review.app)
                case .cask(let app, _, _): reviewLeftovers(app)
                default: notice = proposal.title + "\n" + tr("Operation completed.", "Operación completada.")
                }
            }
        } catch let issue as AppTrashIssue {
            trashIssue = issue
            if issue == .denied, case .remove(let review, _) = proposal {
                reviewLeftovers(review.app)
                deniedApp = RemovedApp(review.app)
                page = .permissions
            }
        } catch {
            failures.append(error.localizedDescription)
        }

        let status: String
        if let trashIssue { status = trashIssue.localizedDescription }
        else if !failures.isEmpty { status = tr("Check the result.", "Revisa el resultado.") }
        else if case .macUpdate = proposal { status = tr("Sparkle session ended", "Sesión de Sparkle finalizada") }
        else { status = tr("Command completed", "Operación ejecutada") }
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
        if let trashIssue, trashIssue == .cancelled || deniedApp == nil { throw trashIssue }
    }
}
