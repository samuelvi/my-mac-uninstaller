import SwiftUI

struct Updates: View {
    let session: Session
    @State private var skipped = Set<String>()
    @State private var showResults = true
    private var brew: BrewState { session.brew }
    private var eligible: [PackageInfo] { brew.updates.filter(\.canUpgrade) }
    private var chosen: [PackageInfo] { eligible.filter { !skipped.contains($0.id) } }
    private var retry: [PackageInfo] {
        let ids = Set(brew.upgradeResults.filter { $0.state == .failed }.map(\.id))
        return eligible.filter { ids.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(brew.progress ?? tr("Homebrew updates", "Actualizaciones de Homebrew")).font(.title2.bold())
                    Text(brew.prefix.rawValue).font(.callout.monospaced()).foregroundStyle(.secondary)
                }
                Spacer()
                Button(tr("Check again", "Buscar de nuevo")) { session.brewQuery(.updates) }
                Button(tr("Update all", "Actualizar todo") + " (\(eligible.count))…") {
                    session.prepareUpgrades(eligible)
                }.buttonStyle(.borderedProminent).controlSize(.large).disabled(eligible.isEmpty)
                    .accessibilityIdentifier("upgradeAll")
            }.padding(18)
            Divider()
            if session.busy { ProgressView().progressViewStyle(.linear) }
            List {
                if !brew.upgradeResults.isEmpty {
                    Section {
                        DisclosureGroup(isExpanded: $showResults) {
                            ForEach(brew.upgradeResults) { result in
                                HStack {
                                    Text(result.package.name)
                                    Spacer()
                                    Text(status(result.state)).foregroundStyle(result.state == .updated ? Color.green : Color.secondary)
                                }
                            }
                            if let issue = brew.upgradeResults.compactMap(\.issue).first {
                                Text(issue).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                            if !retry.isEmpty {
                                Button(tr("Retry failed", "Reintentar fallidos") + " (\(retry.count))…") { session.prepareUpgrades(retry) }
                            }
                        } label: { Text(tr("Last result", "Último resultado")).font(.headline) }
                    }
                }
                group(tr("Apps and casks", "Aplicaciones y casks"), eligible.filter { $0.kind == .cask })
                group(tr("Packages", "Paquetes"), eligible.filter { $0.kind == .formula && !$0.dependencyOnly })
                group(tr("Dependencies", "Dependencias"), eligible.filter { $0.dependencyOnly })
                group(tr("Excluded", "Excluidos"), brew.updates.filter { !$0.canUpgrade })
            }
            .overlay {
                if !session.busy && brew.updates.isEmpty && brew.upgradeResults.isEmpty {
                    ContentUnavailableView(brew.updatesChecked ? tr("Everything is up to date", "Todo actualizado") :
                        tr("Updates not checked", "Actualizaciones sin comprobar"),
                        systemImage: brew.updatesChecked ? "checkmark.circle" : "arrow.clockwise")
                }
            }
            if !eligible.isEmpty {
                Divider()
                HStack {
                    Button(chosen.count == eligible.count ? tr("Deselect all", "Desmarcar todo") : tr("Select all", "Marcar todo")) {
                        skipped = chosen.count == eligible.count ? Set(eligible.map(\.id)) : []
                    }
                    Spacer()
                    Button(tr("Update selection", "Actualizar selección") + " (\(chosen.count))…") {
                        session.prepareUpgrades(chosen)
                    }.disabled(chosen.isEmpty)
                }.padding(16).background(.bar)
            }
        }
    }

    @ViewBuilder private func group(_ title: String, _ packages: [PackageInfo]) -> some View {
        if !packages.isEmpty {
            Section(title + " · \(packages.count)") {
                ForEach(packages) { package in
                    HStack {
                        if package.canUpgrade {
                            Toggle(package.name, isOn: Binding(get: { !skipped.contains(package.id) }, set: { on in
                                if on { skipped.remove(package.id) } else { skipped.insert(package.id) }
                            })).toggleStyle(.checkbox).labelsHidden()
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(package.name).fontWeight(.medium)
                            if !package.canUpgrade {
                                Text(package.pinned ? tr("Pinned version", "Versión fijada") : tr("No verifiable version", "Versión sin verificar"))
                                    .font(.caption).foregroundStyle(.secondary)
                            } else if package.autoUpdates {
                                Text(tr("Includes its own updater", "Incluye actualizador propio")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(package.installed).foregroundStyle(.secondary)
                        Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                        Text(package.latest)
                        if package.canUpgrade {
                            Button(tr("Update…", "Actualizar…")) { session.prepareUpgrades([package]) }
                        }
                    }.padding(.vertical, 5)
                }
            }
        }
    }

    private func status(_ state: UpgradeBatch.Result.State) -> String {
        switch state {
        case .updated: tr("Updated", "Actualizado")
        case .failed: tr("Failed", "Falló")
        case .pending: tr("Pending review", "Pendiente de revisión")
        case .unverified: tr("Unverified", "Sin verificar")
        }
    }
}
