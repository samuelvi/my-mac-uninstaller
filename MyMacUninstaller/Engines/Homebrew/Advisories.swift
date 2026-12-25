import Foundation

struct Advisory: Decodable, Sendable {
    let id: String
    let severity: String
    let summary: String?
    let aliases: [String]
    let fixed_versions: [String]
    var cve: String? { ([id] + aliases).first { $0.hasPrefix("CVE-") } }
    var ghsa: String? { ([id] + aliases).first { $0.hasPrefix("GHSA-") } }
    var high: Bool { ["critical", "high"].contains(where: severity.lowercased().contains) }
}

struct Scan: Decodable, Sendable {
    struct Finding: Decodable, Sendable {
        let formula: String
        let version: String
        let vulnerabilities: [Advisory]
        let patched: [Advisory]
    }
    let findings: [Finding]
    let checked: Int
    let complete: Bool
    let skipped_formulae: [String]
    let outdated_without_sbom: [String]
    let unscanned_formulae: [String: String]
}

struct AlertItem: Identifiable, Sendable {
    let finding: Scan.Finding
    let advisory: Advisory
    let package: PackageInfo?
    let exploited: Bool
    let uncertain: Bool
    var id: String { finding.formula + ":" + advisory.id }
    var priority: Int { exploited ? 1 : advisory.high ? 2 : advisory.fixed_versions.isEmpty ? 3 : 4 }
    var fixMatches: Bool {
        guard let package, !uncertain, package.outdated, !package.pinned else { return false }
        return advisory.fixed_versions.contains(package.latest)
    }
}

struct Report: Sendable {
    let date = Date()
    let alerts: [AlertItem]
    let unchecked: [String]
    let checked: Int
    let complete: Bool
    let patched: Int
    let diagnostics: String
    let kev: Bool

    init(_ output: Output, inventory: [PackageInfo], exploited: Set<String>?) throws {
        guard let scan = try? JSONDecoder().decode(Scan.self, from: output.data), scan.checked >= 0 else {
            throw Problem(tr("Scan unavailable. Check brew vulns --json. ", "Análisis no disponible. Comprueba brew vulns --json. ") + String(output.error.prefix(500)))
        }
        let gaps = Set(scan.skipped_formulae + scan.outdated_without_sbom + Array(scan.unscanned_formulae.keys))
        let formulae = inventory.filter { $0.kind == .formula }
        unchecked = (gaps.sorted() + inventory.filter { $0.kind == .cask }.map { "cask: " + $0.name })
        checked = scan.checked
        patched = scan.findings.reduce(0) { $0 + $1.patched.count }
        diagnostics = output.error
        kev = exploited != nil
        var matches: [AlertItem] = []
        for finding in scan.findings {
            let candidates = formulae.filter { $0.name == finding.formula || $0.short == finding.formula }
            let package = candidates.count == 1 ? candidates.first : nil
            let uncertain = package == nil || gaps.contains(finding.formula) ||
                package?.installed.split(separator: "_").first.map(String.init) != finding.version
            for advisory in finding.vulnerabilities {
                let active = ([advisory.id] + advisory.aliases).contains { exploited?.contains($0) == true }
                matches.append(AlertItem(finding: finding, advisory: advisory, package: package,
                                         exploited: active, uncertain: uncertain))
            }
        }
        alerts = matches.sorted { $0.priority < $1.priority }
        complete = scan.complete && gaps.isEmpty && checked == formulae.count && output.error.isEmpty &&
            (output.status == 0 || (output.status == 1 && !matches.isEmpty)) && !matches.contains(where: \.uncertain)
    }
}

extension BrewClient {
    func scan(inventory: [PackageInfo], exploited: @Sendable () async -> Set<String>?) async throws -> Report {
        let help = try run(["help", "vulns"]).checked()
        guard String(decoding: help, as: UTF8.self).contains("--json") else { throw Problem("brew vulns --json") }
        let output = try run(["vulns", "--json"])
        return try await Report(output, inventory: inventory, exploited: exploited())
    }
}
