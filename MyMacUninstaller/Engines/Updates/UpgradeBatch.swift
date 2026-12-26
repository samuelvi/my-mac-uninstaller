import Foundation

struct UpgradeBatch: Sendable {
    let prefix: Brew
    let targets: [PackageInfo]
    let groups: [BrewPlan]

    struct Result: Identifiable, Sendable {
        enum State: Sendable { case updated, pending, failed, unverified }
        let package: PackageInfo
        let state: State
        let issue: String?
        var id: String { package.id }
    }

    static var changed: Problem {
        Problem(tr("Updates changed. Refresh and review again.", "Las actualizaciones han cambiado. Actualiza la lista y vuelve a revisar."))
    }

    func results(after inventory: [PackageInfo]?, attempted: Set<String>, issue: String?) -> [Result] {
        targets.map { package in
            let current = inventory?.first { $0.id == package.id }
            let state: Result.State
            if let current, current.source == package.source {
                let versions = current.kind == .formula ? current.installed.components(separatedBy: ", ") : [current.installed]
                if versions.contains(package.latest) && !current.outdated {
                    state = .updated
                } else if !attempted.contains(package.id) {
                    state = .pending
                } else {
                    state = current.outdated ? .failed : .unverified
                }
            } else {
                state = .unverified
            }
            return Result(package: package, state: state, issue: state == .updated ? nil : issue)
        }
    }
}

extension BrewClient {
    func prepareUpgrades(_ targets: [PackageInfo]) throws -> UpgradeBatch {
        let ids = Set(targets.map(\.id))
        guard !targets.isEmpty, ids.count == targets.count, targets.allSatisfy(\.canUpgrade) else {
            throw UpgradeBatch.changed
        }
        let current = try inventory(checkUpdates: true)
        let selected = current.filter { ids.contains($0.id) }
        guard selected.count == targets.count, Set(selected) == Set(targets) else { throw UpgradeBatch.changed }
        let groups = try [Kind.formula, .cask].compactMap { kind -> BrewPlan? in
            let names = selected.filter { $0.kind == kind }.map(\.name)
            return names.isEmpty ? nil : try plan(.upgrade, names, kind: kind, prior: current)
        }
        return UpgradeBatch(prefix: prefix, targets: selected, groups: groups)
    }

    func applyUpgrades(_ batch: UpgradeBatch,
                       progress: @Sendable (Int, Kind) async -> Void) async -> [UpgradeBatch.Result] {
        var attempted = Set<String>()
        var issue: String?
        do {
            guard batch.prefix == prefix else { throw UpgradeBatch.changed }
            for (index, group) in batch.groups.enumerated() {
                await progress(index, group.kind)
                // Earlier groups change the inventory. Recheck the remaining targets
                // and the full dry-run, not a stale snapshot of unrelated packages.
                let expected = batch.targets.filter { $0.kind == group.kind }
                let fresh = try prepareUpgrades(expected)
                guard fresh.groups.count == 1, let plan = fresh.groups.first,
                      plan.arguments == group.arguments, plan.preview == group.preview else {
                    throw UpgradeBatch.changed
                }
                attempted.formUnion(expected.map(\.id))
                _ = try run(plan.arguments).checked()
            }
        } catch {
            issue = error.localizedDescription
        }
        let final = try? inventory(checkUpdates: true)
        return batch.results(after: final, attempted: attempted, issue: issue)
    }
}
