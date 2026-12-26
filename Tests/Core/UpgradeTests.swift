import Foundation
import Synchronization
import Testing
@testable import UninstallerCore

/// Simulates two independent Homebrew commands sharing one installed inventory.
private final class SimulatedBrew: Sendable {
    private struct State: Sendable {
        var commands: [[String]] = []
        var formula = "1"
        var cask = "1"
    }
    enum Outcome { case success, changedPreview, commandFailure }
    private let state = Mutex(State())
    let outcome: Outcome
    init(_ outcome: Outcome) { self.outcome = outcome }
    var executed: [[String]] { state.withLock { $0.commands } }

    var client: BrewClient {
        BrewClient(prefix: .arm) { [self] args in
            try state.withLock { s in
                let response: String
                switch args {
                case ["info", "--installed", "--json=v2"]:
                    response = """
                    {"formulae":[{"name":"tool","installed":[{"version":"\(s.formula)"}]},
                                 {"name":"locked","installed":[{"version":"1"}],"pinned":true}],
                     "casks":[{"token":"demo","installed":"\(s.cask)","auto_updates":true}]}
                    """
                case ["outdated", "--greedy", "--json=v2"]:
                    let tool = s.formula == "1" ? #",{"name":"tool","current_version":"2"}"# : ""
                    let demo = s.cask == "1" ? #"{"name":"demo","current_version":"2"}"# : ""
                    response = """
                    {"formulae":[{"name":"locked","current_version":"2"}\(tool)],"casks":[\(demo)]}
                    """
                case ["help", "upgrade"]: response = "--dry-run --greedy-auto-updates"
                case ["upgrade", "--formula", "tool", "--dry-run"]: response = "tool 2"
                case ["upgrade", "--cask", "--greedy-auto-updates", "demo", "--dry-run"]:
                    response = outcome == .changedPreview && s.formula == "2" ? "demo 3" : "demo 2"
                case ["upgrade", "--formula", "tool"]:
                    s.commands.append(args)
                    s.formula = "2"
                    response = "ok"
                case ["upgrade", "--cask", "--greedy-auto-updates", "demo"]:
                    s.commands.append(args)
                    if outcome == .commandFailure { return Output(data: Data(), error: "offline", status: 1) }
                    s.cask = "2"
                    response = "ok"
                default:
                    Issue.record("Unexpected command: \(args)")
                    throw Problem("Unexpected command")
                }
                return Output(data: Data(response.utf8), error: "", status: 0)
            }
        }
    }
}

@Test func mixedUpgradeVerifiesEachGroupAndSkipsPinnedPackages() async throws {
    let brew = SimulatedBrew(.success)
    let client = brew.client
    let available = try client.inventory(checkUpdates: true)
    #expect(throws: Problem.self) { try client.prepareUpgrades(available) }
    let plan = try client.prepareUpgrades(available.filter(\.canUpgrade))
    #expect(brew.executed.isEmpty)
    let results = await client.applyUpgrades(plan) { _, _ in }
    #expect(results.count == 2)
    #expect(results.allSatisfy { $0.state == .updated })
    #expect(brew.executed.map { $0.last } == ["tool", "demo"])
}

@Test func changedSecondGroupRequiresReviewAfterFirstGroupSucceeded() async throws {
    let brew = SimulatedBrew(.changedPreview)
    let client = brew.client
    let plan = try client.prepareUpgrades(client.inventory(checkUpdates: true).filter(\.canUpgrade))
    let results = await client.applyUpgrades(plan) { _, _ in }
    #expect(results.first { $0.package.name == "tool" }?.state == .updated)
    #expect(results.first { $0.package.name == "demo" }?.state == .pending)
    #expect(brew.executed.count == 1)
}

@Test func failedGroupLeavesOnlyFailedItemsForRetry() async throws {
    let brew = SimulatedBrew(.commandFailure)
    let client = brew.client
    let plan = try client.prepareUpgrades(client.inventory(checkUpdates: true).filter(\.canUpgrade))
    let results = await client.applyUpgrades(plan) { _, _ in }
    #expect(results.filter { $0.state == .failed }.map(\.package.name) == ["demo"])
    #expect(results.filter { $0.state == .updated }.map(\.package.name) == ["tool"])
}
