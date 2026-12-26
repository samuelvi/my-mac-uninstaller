import Foundation
import Testing
@testable import UninstallerCore

private func demo(_ path: String) -> InstalledApp {
    InstalledApp(url: URL(fileURLWithPath: path), name: "Demo", bundle: "org.example.demo", version: "1",
                 team: "TEST", architecture: "arm64", store: false, groups: [], components: [])
}

@Test func separatesDirectPackagesLibrariesAndRenamedApplications() throws {
    let data = Data("""
    {"formulae":[
      {"name":"client","installed":[{"version":"1","installed_on_request":true,"installed_as_dependency":true}]},
      {"name":"lib","installed":[{"version":"1","installed_on_request":false,"installed_as_dependency":true}]}
    ],"casks":[
      {"token":"demo","installed":"1","artifacts":[{"app":["Original.app",{"target":"Demo.app"}]}]},
      {"token":"font-example","installed":"1","artifacts":[{"font":["Example.ttf"]}]}
    ]}
    """.utf8)
    let packages = try PackageInfo.decode(data)
    let app = demo("/Applications/Demo.app")
    let catalog = Catalog(apps: [app], protection: [:], packages: packages, prefix: .arm, ownershipKnown: true)
    #expect(catalog.packages.map(\.name) == ["client", "font-example"])
    #expect(catalog.dependencies.map(\.name) == ["lib"])
    #expect(catalog.entries.map(\.id) == [app.id])
    let cask = try #require(packages.first { $0.name == "demo" })
    #expect(catalog.entries.first?.origin == .homebrew(.arm, cask))
    let other = demo("/Applications/Other/Demo.app")
    let duplicates = Catalog(apps: [app, other], protection: [:], packages: packages, prefix: .arm, ownershipKnown: true)
    #expect(duplicates.entries.allSatisfy { $0.origin == .ambiguous })
    let client = BrewClient(prefix: .arm) { args in
        #expect(args == ["list", "--cask", "demo"])
        return Output(data: Data("/Applications/Demo.app (12MB)\n".utf8), error: "", status: 0)
    }
    try client.verifyOwner(cask, app: app)
    #expect(throws: Problem.self) { try client.verifyOwner(cask, app: other) }
}

@Test func familyExceptionsRequireExactTeamAndKeepPreferences() throws {
    let fixture = try Fixture()
    defer { try? fixture.clear() }
    let rule = Rules.Rule(prefix: "org.example", protect: "Example", guide: "https://example.org",
                          appOnly: [fixture.app.bundle: fixture.app.team])
    let safety = SafetyEngine(scope: fixture.engine.scope, rules: Rules(version: 1, reviewed: "", entries: [rule]), ignored: [])
    let review = safety.review(fixture.app, inventory: [fixture.app])
    #expect(review.blockers.isEmpty)
    #expect(review.items.first { $0.id == fixture.prefs.path }?.safety == .protected)
    let wrongTeam = Rules.Rule(prefix: rule.prefix, protect: rule.protect, guide: rule.guide, appOnly: [fixture.app.bundle: "OTHER"])
    let other = SafetyEngine(scope: safety.scope, rules: Rules(version: 1, reviewed: "", entries: [wrongTeam]), ignored: [])
    #expect(other.policy(fixture.app) != nil)
}
