import SwiftUI

struct BrewPanel: View {
    @Bindable var session: Session
    @State private var marked: Set<String> = []
    @State private var sort = [KeyPathComparator(\PackageInfo.name)]
    @State private var tap = ""
    @State private var orphaned = false
    @State private var imported: [Kind: [String]] = [:]
    var packages: [PackageInfo] {
        let brew = session.brew
        let source = session.page == .discover ? brew.results : session.page == .updates ? brew.updates : brew.packages
        return source.filter { package in
            (session.page == .discover || session.query.isEmpty || (package.name + package.detail).localizedCaseInsensitiveContains(session.query)) &&
            (!orphaned || (package.dependencyOnly && package.users(in: brew.packages).isEmpty))
        }.sorted(using: sort)
    }
    var chosen: [PackageInfo] { packages.filter { marked.contains($0.id) } }
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(session.brew.prefix.rawValue).font(.callout.monospaced()).foregroundStyle(.secondary)
                Spacer()
                if session.page == .installed {
                    Menu("Brewfile") {
                        Button(tr("Export…", "Exportar…")) { exportFile() }.disabled(session.brew.inventory == nil)
                        Button(tr("Import…", "Importar…")) { importFile() }
                    }.fixedSize()
                    Button("brew doctor") { session.brewQuery(.overview) }
                    Button("brew update…") { session.plan(.update, []) }
                }
                if session.page == .dependencies {
                    Toggle(tr("Possible orphans", "Posibles huérfanos"), isOn: $orphaned)
                }
                if session.page != .discover {
                    Button(tr("Refresh", "Actualizar lista")) { session.brewQuery(session.page) }
                }
            }.padding(.horizontal).padding(.top, 12)
            if session.page == .services {
                List(session.brew.services) { service in
                    HStack {
                        Text(service.name).bold(); Text(service.status ?? "—").foregroundStyle(.secondary); Spacer()
                        Button(tr("Start…", "Iniciar…")) { session.plan(.start, [service.name]) }
                        Button(tr("Stop…", "Detener…")) { session.plan(.stop, [service.name]) }
                        Button(tr("Restart…", "Reiniciar…")) { session.plan(.restart, [service.name]) }
                    }.padding(.vertical, 4)
                }
            } else if session.page == .taps {
                HStack {
                    TextField("user/repo", text: $tap)
                    Button(tr("Add repository…", "Añadir repositorio…")) { session.plan(.tap, [tap]) }
                }.padding(.horizontal)
                List(session.brew.taps, id: \.self) { name in
                    HStack { Text(name); Spacer(); Button(tr("Remove…", "Quitar…")) { session.plan(.untap, [name]) } }
                }
            } else {
                if session.page == .discover {
                    HStack {
                        TextField(tr("Package name", "Nombre del paquete"), text: $session.query)
                            .onSubmit { session.brewQuery(.discover, session.query) }
                        Button(tr("Search", "Buscar")) { session.brewQuery(.discover, session.query) }
                    }.padding(.horizontal)
                } else {
                    TextField(tr("Filter packages", "Filtrar paquetes"), text: $session.query).padding(.horizontal)
                }
                if !imported.isEmpty {
                    HStack {
                        ForEach([Kind.formula, .cask], id: \.self) { kind in
                            if let names = imported[kind], !names.isEmpty {
                                Button(tr("Review import", "Revisar importación") + " · \(names.count) \(kind.rawValue)") {
                                    session.plan(.install, names, kind)
                                }
                            }
                        }
                        Button(tr("Close", "Cerrar")) { imported = [:] }
                    }
                }
                Table(packages, selection: $marked, sortOrder: $sort) {
                    TableColumn(tr("Package", "Paquete"), value: \.name)
                    TableColumn(tr("Type", "Tipo")) { item in Text(item.kind.rawValue) }.width(75)
                    TableColumn(tr("Installed", "Instalado"), value: \.installed)
                    TableColumn(tr("Catalog", "Catálogo"), value: \.latest)
                    TableColumn(tr("Status", "Estado")) { item in
                        if item.pinned { Label(tr("Pinned", "Fijado"), systemImage: "pin") }
                        else if item.outdated { Label(tr("Update", "Actualizar"), systemImage: "arrow.down.circle").foregroundStyle(.tint) }
                    }
                }
                if let first = chosen.first {
                    VStack(alignment: .leading, spacing: 8) {
                        if chosen.count == 1 {
                            Text(first.source + " · " + first.detail).bold()
                            Text(tr("Requires: ", "Requiere: ") + first.dependencies.joined(separator: ", "))
                            Text(tr("Required by: ", "Lo usan: ") + first.users(in: session.brew.packages).joined(separator: ", "))
                        }
                        HStack {
                            Text("\(chosen.count) · \(first.kind.rawValue)"); Spacer()
                            if session.page == .discover {
                                Button(tr("Install…", "Instalar…")) { session.plan(.install, chosen.map(\.name), first.kind) }
                                    .disabled(chosen.contains { !$0.installed.isEmpty })
                            } else {
                                if chosen.count == 1 {
                                    Button(first.pinned ? tr("Unpin…", "Desfijar…") : tr("Pin…", "Fijar…")) {
                                        session.plan(first.pinned ? .unpin : .pin, [first.name], first.kind)
                                    }
                                    Button(tr("Uninstall…", "Desinstalar…")) { session.plan(.uninstall, [first.name], first.kind) }.disabled(first.pinned)
                                }
                                Button(tr("Upgrade…", "Actualizar…")) { session.plan(.upgrade, chosen.map(\.name), first.kind) }
                                    .buttonStyle(.borderedProminent).disabled(chosen.contains { $0.pinned || !$0.outdated })
                            }
                        }.disabled(chosen.contains { $0.kind != first.kind })
                    }.lineLimit(3).textSelection(.enabled).padding()
                }
            }
        }
    }

    func exportFile() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Brewfile"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try Brewfile.export(session.brew.packages).write(to: url, atomically: true, encoding: .utf8) }
        catch { session.notice = error.localizedDescription }
    }
    func importFile() {
        let panel = NSOpenPanel()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            imported = try Brewfile.parse(String(contentsOf: url, encoding: .utf8))
            for package in session.brew.packages { imported[package.kind]?.removeAll { $0 == package.name } }
        } catch { session.notice = error.localizedDescription }
    }
}
