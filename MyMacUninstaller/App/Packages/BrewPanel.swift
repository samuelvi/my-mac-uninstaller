import SwiftUI

struct BrewPanel: View {
    @Bindable var session: Session
    @State private var marked: Set<String> = []
    @State private var sort = [KeyPathComparator(\PackageInfo.name)]
    @State private var tap = ""
    @State private var imported: [Kind: [String]] = [:]
    var packages: [PackageInfo] {
        let source = session.page == .discover ? session.brew.results : session.catalog.packages
        return source.filter { package in
            session.page == .discover || session.query.isEmpty || (package.name + package.detail).localizedCaseInsensitiveContains(session.query)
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
                    Button(tr("Diagnostics", "Diagnóstico")) { session.diagnostics() }
                    Button(tr("Refresh catalog…", "Actualizar catálogo…")) { session.plan(.update, []) }
                }
            }.padding(.horizontal).padding(.top, 12)
            if session.page == .taps {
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
                    Text(tr("Direct installs. Find graphical apps under Uninstall and libraries under Dependencies.",
                            "Instalaciones directas. Las apps gráficas están en Desinstalar y las bibliotecas en Dependencias."))
                        .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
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
                    TableColumn(tr("Type", "Tipo")) { item in
                        Text(item.kind == .formula ? tr("Formula", "Fórmula") : "Cask")
                    }.width(75)
                    TableColumn(tr("Installed", "Instalado"), value: \.installed)
                    TableColumn(tr("Catalog", "Catálogo"), value: \.latest)
                    TableColumn(tr("Status", "Estado")) { item in
                        if item.pinned { Label(tr("Pinned", "Fijado"), systemImage: "pin") }
                        else if item.outdated { Label(tr("Update", "Actualizar"), systemImage: "arrow.down.circle").foregroundStyle(.tint) }
                    }
                }.overlay {
                    if packages.isEmpty && !session.busy {
                        ContentUnavailableView(session.page == .discover ? tr("Search Homebrew", "Buscar en Homebrew") :
                            tr("No matching packages", "No hay paquetes coincidentes"), systemImage: "shippingbox")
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
                                    Button(tr("Uninstall…", "Desinstalar…")) { session.plan(.uninstall, [first.name], first.kind) }
                                        .disabled(first.pinned || !first.users(in: session.brew.packages).isEmpty)
                                }
                                Button(tr("Upgrade…", "Actualizar…")) { session.prepareUpgrades(chosen) }
                                    .buttonStyle(.borderedProminent).disabled(!chosen.allSatisfy(\.canUpgrade))
                            }
                        }.disabled(session.page == .discover && chosen.contains { $0.kind != first.kind })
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
