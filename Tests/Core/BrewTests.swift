import Foundation
import Testing
@testable import UninstallerCore

private let inventory = Data(#"{"formulae":[{"name":"lib","installed":[{"version":"1"}],"versions":{"stable":"2"},"outdated":true},{"name":"client","dependencies":["lib"],"installed":[{"version":"1"}],"pinned":true}],"casks":[{"token":"demo","installed":"1.0","artifacts":[{"app":["Demo.app"]}]}]}"#.utf8)

@Test func checkDependenciesAndPins() throws {
    let packages = try PackageInfo.decode(inventory)
    #expect(packages.last?.users(in: packages) == ["client"])
    #expect(packages[1].apps == ["Demo.app"])
    #expect(throws: Problem.self) { try Change.uninstall.arguments(["lib"], kind: .formula, inventory: packages) }
    #expect(throws: Problem.self) { try Change.upgrade.arguments(["client"], kind: .formula, inventory: packages) }
    #expect(throws: Problem.self) { try Change.upgrade.arguments([], kind: .formula, inventory: packages) }
    #expect(try Change.upgrade.arguments(["lib"], kind: .formula, inventory: packages) == ["upgrade", "--formula", "lib"])
}

@Test func rejectUnsafeInput() throws {
    for bad in ["--force", "--zap", "a; exit", "../bin", "x\ny", "", "x//y", "/etc/path"] {
        #expect(!Brew.valid(bad))
    }
    #expect(throws: Problem.self) { try Brewfile.parse("brew \"git\"\nsystem('unexpected')") }
    #expect(try Brewfile.parse(Brewfile.export(PackageInfo.decode(inventory)))[.formula] == ["client", "lib"])
}

@Test func incompleteCoverageWithFindingsAndNonzeroExit() throws {
    let data = Data(#"{"findings":[{"formula":"lib","version":"1","vulnerabilities":[{"id":"GHSA-example","severity":"High (8.0)","aliases":["CVE-TEST"],"fixed_versions":["3"]}],"patched":[]}],"checked":1,"complete":false,"skipped_formulae":["client"],"outdated_without_sbom":[],"unscanned_formulae":{}}"#.utf8)
    let report = try Report(Output(data: data, error: "", status: 1), inventory: PackageInfo.decode(inventory), exploited: ["CVE-TEST"])
    #expect(report.alerts.first?.priority == 1)
    #expect(report.alerts.first?.fixMatches == false)
    #expect(!report.complete)
    #expect(report.unchecked.count == 2)
}

@Test func missingEvidenceIsNotClean() throws {
    let inventory = try PackageInfo.decode(inventory)
    #expect(throws: Problem.self) { try Report(Output(data: Data(), error: "offline", status: 1), inventory: inventory, exploited: nil) }
    let data = Data(#"{"findings":[],"checked":0,"complete":true,"skipped_formulae":[],"outdated_without_sbom":[],"unscanned_formulae":{}}"#.utf8)
    let report = try Report(Output(data: data, error: "", status: 0), inventory: inventory, exploited: nil)
    #expect(!report.complete)
}

@Test func changedPreviewBlocksUpgradeBeforeExecution() throws {
    func client(preview: String, allowUpgrade: Bool) -> BrewClient {
        BrewClient(prefix: .arm) { args in
            let data: Data
            switch args {
            case ["info", "--installed", "--json=v2"]: data = inventory
            case ["help", "upgrade"]: data = Data("--dry-run".utf8)
            case ["upgrade", "--formula", "lib", "--dry-run"]: data = Data(preview.utf8)
            case ["upgrade", "--formula", "lib"] where allowUpgrade: data = Data("upgraded".utf8)
            default:
                Issue.record("Unexpected command")
                throw Problem("Unexpected command")
            }
            return Output(data: data, error: "", status: 0)
        }
    }
    let original = client(preview: "lib 2", allowUpgrade: true)
    let plan = try original.plan(.upgrade, ["lib"], kind: .formula)
    #expect(throws: Problem.self) { try client(preview: "lib 3", allowUpgrade: false).apply(plan) }
    #expect(try original.apply(plan).contains("upgraded"))
}

@Test func missingDryRunCannotProduceAnInstallPlan() {
    let client = BrewClient(prefix: .arm) { args in
        switch args {
        case ["info", "--installed", "--json=v2"]: return Output(data: inventory, error: "", status: 0)
        case ["help", "install"]: return Output(data: Data("install".utf8), error: "", status: 0)
        default:
            Issue.record("Installation must stop before executing a command without a preview")
            throw Problem("Unexpected command")
        }
    }
    #expect(throws: Problem.self) { try client.plan(.install, ["new"], kind: .formula) }
}
