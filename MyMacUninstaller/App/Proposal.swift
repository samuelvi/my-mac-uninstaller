import Foundation

enum Proposal: Identifiable, Sendable {
    case remove(Review, Set<String>)
    case vendor(InstalledApp, VendorTool)
    case cleanup(Cleanup, Set<String>)
    case restore(Receipt, String?)
    case brew(BrewPlan)
    case cask(InstalledApp, PackageInfo, BrewPlan)
    case upgrades(UpgradeBatch)
    case macUpdate(InstalledApp)

    var id: String { title }
    var title: String {
        switch self {
        case .remove(let review, _): tr("Move to Trash: ", "Mover a la Papelera: ") + review.app.name
        case .vendor(let app, _): tr("Vendor uninstall: ", "Desinstalación del fabricante: ") + app.name
        case .cleanup(let review, _): tr("Clean leftovers: ", "Limpiar residuos: ") + review.app.name
        case .restore(let receipt, _): tr("Restore: ", "Restaurar: ") + receipt.name
        case .brew(let plan): plan.change.title + (plan.names.isEmpty ? "" : ": " + plan.names.joined(separator: ", "))
        case .cask(let app, _, _): tr("Uninstall: ", "Desinstalar: ") + app.name
        case .upgrades(let batch): tr("Update", "Actualizar") + " · \(batch.targets.count)"
        case .macUpdate(let app): tr("Update: ", "Actualizar: ") + app.name
        }
    }

    var detail: String {
        switch self {
        case .remove(_, let paths), .cleanup(_, let paths): paths.sorted().joined(separator: "\n")
        case .vendor(let app, let tool):
            "\(tool.target(app).path)\nTeam ID: \(app.team)\n\n\(tool.instructions)"
        case .restore(let record, let path):
            record.restorePaths(only: path).joined(separator: "\n")
        case .brew(let plan): plan.previousVersions
        case .cask(let app, let package, _): "\(app.id)\nHomebrew · \(package.name) \(package.installed)"
        case .upgrades(let batch):
            batch.targets.map { "\($0.name)   \($0.installed) → \($0.latest)" }.joined(separator: "\n")
        case .macUpdate(let app): "\(app.id)\n\(app.version) · \(app.updateFeed?.host ?? "Sparkle")"
        }
    }

    var plans: [BrewPlan] {
        switch self {
        case .brew(let plan), .cask(_, _, let plan): [plan]
        case .upgrades(let batch): batch.groups
        default: []
        }
    }

    var action: String {
        switch self {
        case .remove, .cask: Change.uninstall.title
        case .vendor: tr("Open", "Abrir")
        case .cleanup: tr("Move to Trash", "Mover a la Papelera")
        case .restore: tr("Restore", "Restaurar")
        case .upgrades, .macUpdate: Change.upgrade.title
        case .brew(let plan): plan.change.title
        }
    }

    func execute(ignored: Set<String>, allowedBrew: Brew?) async throws -> String? {
        switch self {
        case .remove(let review, let selected):
            try await Uninstaller.remove(review, selected: selected, ignored: ignored, allowBrew: allowedBrew != nil)
        case .cleanup(let review, let selected):
            try await Uninstaller.clean(review, selected: selected, ignored: ignored)
        case .vendor, .macUpdate: throw Problem("Requires an interactive session")
        case .restore(let receipt, let path):
            try Uninstaller.restore(receipt, only: path)
        case .brew(let plan):
            guard let allowedBrew, allowedBrew == plan.prefix else { throw Problem("Homebrew") }
            return try allowedBrew.client.apply(plan)
        case .cask(let app, let package, let plan):
            guard let allowedBrew, allowedBrew == plan.prefix, plan.kind == .cask,
                  plan.names == [package.name], plan.change == .uninstall else { throw Problem("Homebrew") }
            try Uninstaller.verifyCask(app, package: package, prefix: allowedBrew, ignored: ignored)
            return try allowedBrew.client.apply(plan)
        case .upgrades: throw UpgradeBatch.changed
        }
        return nil
    }
}

extension Change {
    var title: String {
        switch self {
        case .install: tr("Install", "Instalar")
        case .uninstall: tr("Uninstall", "Desinstalar")
        case .upgrade: tr("Update", "Actualizar")
        case .pin: tr("Pin version", "Fijar versión")
        case .unpin: tr("Unpin version", "Desfijar versión")
        case .start: tr("Start service", "Iniciar servicio")
        case .stop: tr("Stop service", "Detener servicio")
        case .restart: tr("Restart service", "Reiniciar servicio")
        case .tap: tr("Add repository", "Añadir repositorio")
        case .untap: tr("Remove repository", "Quitar repositorio")
        case .update: tr("Refresh catalog", "Actualizar catálogo")
        }
    }
}
