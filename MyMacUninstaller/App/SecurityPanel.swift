import SwiftUI

struct SecurityPanel: View {
    let session: Session
    @State private var filter = ""
    private var alerts: [AlertItem] {
        (session.brew.report?.alerts ?? []).filter {
            (session.page != .patches || $0.fixMatches) &&
            (filter.isEmpty || ($0.finding.formula + " " + $0.advisory.id + " " + ($0.advisory.cve ?? "")).localizedCaseInsensitiveContains(filter))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(session.brew.prefix.rawValue, systemImage: "shippingbox")
                Spacer()
                if session.page == .patches && !alerts.isEmpty {
                    Button(tr("Review matching upgrades…", "Revisar actualizaciones coincidentes…")) {
                        let ids = Set(alerts.compactMap { $0.package?.id })
                        session.prepareUpgrades(session.brew.packages.filter { ids.contains($0.id) })
                    }
                }
                Button(tr("Scan now", "Analizar ahora")) { session.brewQuery(.alerts) }
                    .buttonStyle(.borderedProminent)
            }.padding(.horizontal).padding(.top)
            if let report = session.brew.report {
                HStack {
                    Label(report.date.formatted(), systemImage: "clock")
                    Spacer()
                    Text("\(report.checked) " + tr("checked", "analizadas") + " · \(report.patched) " + tr("patched", "parcheadas"))
                    if !report.complete {
                        Label(tr("Partial scan", "Análisis parcial"), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                }.font(.callout).padding(.horizontal)
                Text(tr("Formulae only. Casks need vendor review. ", "Solo fórmulas. Los casks requieren revisión del fabricante. ") +
                    (report.kev ? "CISA KEV ✓" : tr("CISA KEV not verified", "CISA KEV sin verificar")))
                    .foregroundStyle(.secondary).padding(.horizontal)
                if session.page == .coverage {
                    List {
                        if !report.diagnostics.isEmpty { Text(report.diagnostics).textSelection(.enabled) }
                        Section(tr("Not verified", "Sin verificar")) {
                            ForEach(report.unchecked, id: \.self) { item in
                                HStack {
                                    Text(item)
                                    Spacer()
                                    if let url = vendor(item) { Link(tr("Security notices", "Avisos de seguridad"), destination: url) }
                                }
                            }
                        }
                    }
                } else {
                    TextField(tr("Filter by package or CVE", "Filtrar por paquete o CVE"), text: $filter).padding(.horizontal)
                    List(alerts) { item in row(item) }
                        .overlay {
                            if alerts.isEmpty {
                                ContentUnavailableView(session.page == .patches ?
                                    tr("No exact patch matches", "Sin parches coincidentes") :
                                    tr("No findings in this view", "Sin hallazgos en esta vista"), systemImage: "magnifyingglass")
                            }
                        }
                }
            } else {
                ContentUnavailableView(tr("Not assessed", "Sin verificar"), systemImage: "shield",
                    description: Text(tr("Uses Homebrew and OSV. An empty report does not prove safety.",
                                         "Usa Homebrew y OSV. Un informe vacío no garantiza seguridad.")))
            }
        }
    }

    func vendor(_ item: String) -> URL? {
        let links = [
            "cask: firefox": "https://www.mozilla.org/security/known-vulnerabilities/firefox/",
            "cask: google-chrome": "https://chromereleases.googleblog.com/",
            "cask: visual-studio-code": "https://github.com/microsoft/vscode/security/advisories",
            "cask: docker-desktop": "https://docs.docker.com/security/security-announcements/",
            "cask: 1password": "https://support.1password.com/security/"
        ]
        return links[item].flatMap { URL(string: $0) }
    }

    func row(_ item: AlertItem) -> some View {
        let issue = item.advisory
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(item.finding.formula + " · " + item.finding.version).font(.headline)
                if item.exploited { Text("CISA KEV").bold().foregroundStyle(.red) }
                Spacer()
                Text(issue.severity).foregroundStyle(issue.high ? Color.red : Color.orange)
            }
            if item.uncertain { Text(tr("Installed version not confirmed", "Versión instalada sin confirmar")).foregroundStyle(.orange) }
            if let text = issue.summary { Text(text).textSelection(.enabled) }
            Text(tr("Fixed in: ", "Corregida en: ") + (issue.fixed_versions.isEmpty ? "—" : issue.fixed_versions.joined(separator: ", ")) +
                 " · Homebrew: " + (item.package?.latest ?? "—"))
            HStack {
                if let url = URL(string: "https://osv.dev/vulnerability/" + issue.id) { Link(issue.id, destination: url) }
                if let cve = issue.cve, let url = URL(string: "https://nvd.nist.gov/vuln/detail/" + cve) { Link("NVD · " + cve, destination: url) }
                if let ghsa = issue.ghsa, let url = URL(string: "https://github.com/advisories/" + ghsa) { Link("GitHub", destination: url) }
                Spacer()
                if item.fixMatches, let package = item.package {
                    Button(tr("Review upgrade…", "Revisar actualización…")) { session.prepareUpgrades([package]) }
                } else { Text(tr("Review advisory", "Consulta el aviso")).foregroundStyle(.secondary) }
            }
        }.padding(.vertical, 10)
    }
}
