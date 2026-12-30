import SwiftUI

struct CleanupPanel: View {
    let session: Session
    let target: RemovedApp
    @Environment(\.scenePhase) private var phase
    @State private var refresh = UUID()
    @State private var cleanup: Cleanup?
    @State private var selected = Set<String>()
    @State private var issue: String?

    var body: some View {
        Section {
            HStack {
                Text(target.bundle).font(.headline)
                Spacer()
                Button(tr("Check again", "Volver a comprobar")) { refresh = UUID() }
            }
            if let issue {
                Label(issue, systemImage: "exclamationmark.triangle")
                if session.inventory?.apps.contains(where: { $0.id == target.path && $0.bundle == target.bundle }) == true {
                    Button(tr("Show in Finder", "Mostrar en Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: target.path)])
                    }
                }
            } else if let cleanup {
                if cleanup.items.isEmpty {
                    Label(tr("No accessible leftovers found in the checked paths.",
                             "No se encontraron residuos accesibles en las rutas revisadas."), systemImage: "checkmark.circle")
                } else {
                    Text(tr("Select only data you no longer need. Shared containers are excluded.",
                            "Marca solo los datos que ya no necesites. Se excluyen los contenedores compartidos."))
                        .foregroundStyle(.secondary)
                    ForEach(cleanup.items) { item in row(item) }
                    HStack {
                        Text(bytes(cleanup.items.filter { selected.contains($0.id) }.compactMap(\.size).reduce(0, +)))
                        Spacer()
                        Button(tr("Clean selection", "Limpiar selección") + " (\(selected.count))…") {
                            session.proposal = .cleanup(cleanup, selected)
                        }.buttonStyle(.borderedProminent).disabled(selected.isEmpty)
                            .accessibilityIdentifier("cleanLeftovers")
                    }
                }
            } else { ProgressView().controlSize(.small) }
        }
        .onChange(of: phase) { _, value in
            if value == .active, session.proposal == nil, !session.busy, issue != nil { refresh = UUID() }
        }
        .onChange(of: session.revision) { _, _ in refresh = UUID() }
        .task(id: refresh) { await inspect() }
    }

    private func row(_ item: Candidate) -> some View {
        HStack {
            Toggle(isOn: Binding(get: { selected.contains(item.id) }, set: { value in
                if value { selected.insert(item.id) } else { selected.remove(item.id) }
            })) {
                VStack(alignment: .leading) {
                    Text(item.id).textSelection(.enabled)
                    Text(item.reason).font(.caption).foregroundStyle(.secondary)
                }
            }.toggleStyle(.checkbox).disabled(!item.safety.selectable)
            Spacer()
            if let size = item.size { Text(bytes(size)) }
            Button("Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        }.padding(.vertical, 4)
    }

    private func inspect() async {
        selected = []
        issue = nil
        cleanup = nil
        let ignored = session.ignored
        let app = target
        do {
            let result = try await Task.detached { try Uninstaller.leftovers(app, ignored: ignored) }.value
            if !Task.isCancelled {
                cleanup = result
                if session.inventory?.apps.contains(where: { $0.id == app.path }) == true {
                    session.refresh()
                }
            }
        } catch {
            if !Task.isCancelled { issue = error.localizedDescription }
        }
    }
}
