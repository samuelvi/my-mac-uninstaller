import SwiftUI

struct MacUpdates: View {
    @Bindable var session: Session

    var body: some View {
        let entries = session.catalog.entries
        let visible = entries.filter {
            session.query.isEmpty || $0.app.name.localizedCaseInsensitiveContains(session.query)
        }
        let sources = visible.filter { MacUpdateSource.source(for: $0) != nil }
        let candidates = sources.filter { MacUpdateSource.source(for: $0) != .vendor }
        let available = candidates.filter { session.macResults[$0.id]?.available == true }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(session.macProgress ?? tr("Mac app updates", "Actualizaciones de apps de Mac")).font(.title2.bold())
                    Text(tr("Check sends App Store IDs to Apple and contacts each compatible app’s Sparkle feed.",
                            "Buscar consulta a Apple con los identificadores de la App Store y a los catálogos Sparkle compatibles."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if session.macProgress != nil {
                    ProgressView().controlSize(.small)
                    Button(tr("Stop", "Detener")) { session.cancelMacCheck() }
                } else {
                    Button(tr("Check for updates", "Buscar actualizaciones")) {
                        session.checkMacUpdates(candidates)
                    }.buttonStyle(.borderedProminent).disabled(candidates.isEmpty)
                        .accessibilityIdentifier("checkMacUpdates")
                }
            }.padding(18)
            HStack {
                TextField(tr("Filter apps", "Filtrar apps"), text: $session.query).textFieldStyle(.roundedBorder)
                Button(tr("Open App Store", "Abrir App Store")) { NSWorkspace.shared.open(StoreUpdates.updates) }
            }.padding(.horizontal, 18).padding(.bottom, 12)
            Divider()
            List {
                group(tr("Available", "Disponibles"), available)
                group(tr("Compatible apps", "Apps compatibles"),
                      candidates.filter { session.macResults[$0.id]?.available != true })
                group(tr("Check in the app", "Consultar desde la app"),
                      sources.filter { MacUpdateSource.source(for: $0) == .vendor })
                if visible.contains(where: \.managed) {
                    Button(tr("See updates for Homebrew apps", "Ver actualizaciones de apps de Homebrew")) {
                        session.page = .updates
                    }
                }
            }.overlay {
                if sources.isEmpty && !visible.contains(where: \.managed) {
                    ContentUnavailableView(tr("No matching apps", "No hay apps coincidentes"), systemImage: "magnifyingglass")
                }
            }
        }
        .onDisappear { session.cancelMacCheck() }
    }

    @ViewBuilder private func group(_ title: String, _ entries: [AppEntry]) -> some View {
        if !entries.isEmpty {
            Section("\(title) · \(entries.count)") {
                ForEach(entries) { entry in
                    if let source = MacUpdateSource.source(for: entry) {
                        row(entry, source: source)
                    }
                }
            }
        }
    }

    private func row(_ entry: AppEntry, source: MacUpdateSource) -> some View {
        let app = entry.app
        let result = session.macResults[entry.id]
        return HStack {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.id)).resizable().frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).fontWeight(.medium)
                Text("\(app.version) · \(source.title)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            switch result {
            case .available(let version, _): Text(version).bold().foregroundStyle(.tint)
            case .current: Text(tr("No update offered", "Sin actualización ofrecida")).foregroundStyle(.secondary)
            case .unknown: Text(tr("Unverified", "Sin verificar")).foregroundStyle(.secondary)
            case nil: EmptyView()
            }
            if source != .vendor {
                Button(tr("Check", "Comprobar")) { session.checkMacUpdates([entry]) }
            }
            switch source {
            case .store:
                Button("App Store") {
                    if case .available(_, let id?) = result, let url = URL(string: "macappstore://itunes.apple.com/app/id\(id)") {
                        NSWorkspace.shared.open(url)
                    } else { NSWorkspace.shared.open(StoreUpdates.updates) }
                }
            case .sparkle where result?.available == true && (entry.origin == .local || session.brew.enabled):
                Button(tr("Update…", "Actualizar…")) { session.proposal = .macUpdate(app) }
                    .buttonStyle(.borderedProminent)
            case .sparkle where result?.available == true && !session.brew.enabled:
                Button(tr("Verify with Homebrew", "Verificar con Homebrew")) { session.configureBrew(enabled: true) }
                    .help(tr("This may use the network.", "Puede usar la red."))
            default:
                Button(tr("Open app", "Abrir app")) { session.openApp(app) }
            }
        }.padding(.vertical, 4).disabled(session.macProgress != nil)
    }
}
