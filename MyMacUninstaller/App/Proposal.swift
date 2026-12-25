import Foundation

enum Proposal: Identifiable, Sendable {
    case remove(Review, Set<String>)
    case restore(Receipt, String?)
    case brew(BrewPlan)

    var id: String { title }
    var title: String {
        switch self {
        case .remove(let review, _): tr("Move to Trash: ", "Mover a la Papelera: ") + review.app.name
        case .restore(let receipt, _): tr("Restore: ", "Restaurar: ") + receipt.name
        case .brew(let plan): plan.command
        }
    }

    var detail: String {
        switch self {
        case .remove(_, let paths): paths.sorted().joined(separator: "\n")
        case .restore(let record, let path):
            record.restorePaths(only: path).joined(separator: "\n")
        case .brew(let plan): plan.preview
        }
    }

    var requiresScan: Bool {
        if case .brew(let plan) = self { return plan.change == .upgrade }
        return false
    }

    func execute(ignored: Set<String>, allowedBrew: Brew?) throws -> String? {
        switch self {
        case .remove(let review, let selected):
            try Uninstaller.remove(review, selected: selected, ignored: ignored, allowBrew: allowedBrew != nil)
        case .restore(let receipt, let path):
            try Uninstaller.restore(receipt, only: path)
        case .brew(let plan):
            guard let allowedBrew, allowedBrew == plan.prefix else { throw Problem("Homebrew") }
            return try allowedBrew.client.apply(plan)
        }
        return nil
    }
}
