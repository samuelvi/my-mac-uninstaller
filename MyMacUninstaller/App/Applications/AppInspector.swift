import SwiftUI

struct AppInspector: View {
    let session: Session
    let entry: AppEntry
    @State private var review: Review?
    @State private var selected: Set<String> = []
    @State private var issue: String?
    @State private var loading = true
    @State private var running = false
    @State private var confirmQuit = false
    @State private var size: Int64?
    @State private var vendor: VendorTool?
    private var app: InstalledApp { entry.app }
    private var ignored: Bool { session.ignored.contains(app.bundle) }
    private var supportURL: URL? {
        session.inventory?.rules.match(app.bundle).flatMap { URL(string: $0.guide) }
    }
    private var ready: Bool {
        guard !loading, !running, issue == nil, entry.protection == nil else { return false }
        return entry.managed || (review?.blockers.isEmpty == true && selected.contains(app.id))
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 13) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.id)).resizable().frame(width: 64, height: 64)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.name).font(.title2.bold()).lineLimit(2)
                            Text([app.version, app.architecture, size.map(bytes)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.callout).foregroundStyle(.secondary)
                            Label(entry.sourceLabel, systemImage: entry.managed ? "shippingbox" : "macwindow")
                                .foregroundStyle(.tint).font(.callout)
                        }
                        Spacer()
                        Menu {
                            Button(ignored ? tr("Remove exclusion", "Quitar exclusión") : tr("Exclude", "Excluir")) {
                                session.exclude(app.bundle)
                            }
                            Button(tr("Reveal in Finder", "Mostrar en Finder")) {
                                NSWorkspace.shared.activateFileViewerSelecting([app.url])
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                            .menuStyle(.borderlessButton).fixedSize().accessibilityLabel(tr("Options", "Opciones"))
                    }
                    Text(app.id).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    Divider()
                    if loading {
                        ProgressView(tr("Checking app…", "Comprobando aplicación…")).controlSize(.small)
                    } else if let vendor {
                        Label(tr("Vendor uninstaller", "Desinstalador del fabricante"), systemImage: "app.badge.checkmark")
                            .font(.headline)
                        Text(vendor.instructions)
                        Text(vendor.target(app).path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    } else if let reason = entry.protection ?? issue {
                        Label(tr("Protected", "Protegida"), systemImage: "lock.fill").font(.headline)
                        Text(reason).foregroundStyle(.secondary)
                        if supportURL == nil && !ignored {
                            Text(tr("Check the installation source in Finder. For apps with helpers, use the vendor's uninstaller.",
                                    "Comprueba la instalación en Finder. Si la app tiene componentes auxiliares, usa el desinstalador del fabricante."))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    } else if case .homebrew(let prefix, let package) = entry.origin {
                        Label(tr("Uninstall with Homebrew", "Desinstalar con Homebrew"), systemImage: "shippingbox").font(.headline)
                        Text("\(package.name) · \(prefix.rawValue)").textSelection(.enabled)
                        Text(tr("Homebrew will remove this cask without extra cleanup. You cannot restore it from History.",
                                "Homebrew retirará este cask sin limpieza adicional. No se puede restaurar desde Historial."))
                            .foregroundStyle(.secondary)
                    } else if let review {
                        removalDetails(review)
                    }
                    if running {
                        Text(tr("Quit the app and check it again before uninstalling.", "Cierra la app y vuelve a comprobarla antes de desinstalar."))
                    }
                    if ready {
                        Text(tr("After removal, review any remaining settings and local data separately.",
                                "Tras desinstalar, podrás revisar por separado los ajustes y datos locales restantes."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    DisclosureGroup(tr("Technical details", "Detalles técnicos")) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.bundle)
                            if !app.team.isEmpty { Text("Team ID: " + app.team) }
                            ForEach(review?.notes ?? [], id: \.self) { Text($0) }
                        }.font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Button { NSWorkspace.shared.activateFileViewerSelecting([app.url]) } label: {
                    Label("Finder", systemImage: "folder")
                }
                Spacer()
                if ignored {
                    Button(tr("Remove exclusion", "Quitar exclusión")) { session.exclude(app.bundle) }
                } else if let vendor {
                    Button(vendor == .docktopus ? tr("Uninstall in Docktopus…", "Desinstalar en Docktopus…") :
                            tr("Open uninstaller…", "Abrir desinstalador…")) {
                        session.proposal = .vendor(app, vendor)
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                } else if running && app.bundle != Bundle.main.bundleIdentifier {
                    Button(tr("Ask to quit…", "Solicitar cierre…")) { confirmQuit = true }
                } else if case .homebrew(_, let package) = entry.origin, package.pinned {
                    Button(tr("Unpin version…", "Desfijar versión…")) { session.plan(.unpin, [package.name], .cask) }
                } else if let supportURL, !ready && !loading {
                    Link(tr("Uninstall guide", "Guía de desinstalación"), destination: supportURL)
                } else if !loading, !ready, entry.origin == .local, !app.team.isEmpty,
                          RemovalScope.permitsBundle(app.bundle), !app.components.isEmpty || review?.blockers.isEmpty == false {
                    Button(tr("Open app and review later…", "Abrir app y revisar después…")) {
                        session.proposal = .vendor(app, .manual)
                    }
                } else {
                    Button { uninstall() } label: {
                        Label(tr("Uninstall…", "Desinstalar…"), systemImage: "trash")
                    }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!ready)
                        .accessibilityIdentifier("uninstall")
                }
            }.padding(16).background(.bar)
        }
        .task(id: session.revision) { await inspect() }
        .alert(tr("Ask to quit ", "Solicitar el cierre de ") + app.name + "?", isPresented: $confirmQuit) {
            Button(tr("Cancel", "Cancelar"), role: .cancel) {}
            Button(tr("Quit and recheck", "Cerrar y comprobar")) {
                Scanner.requestQuit(app)
                Task {
                    for _ in 0..<20 where Scanner.running(app) { try? await Task.sleep(for: .milliseconds(250)) }
                    await inspect()
                }
            }
        }
    }

    @ViewBuilder private func removalDetails(_ review: Review) -> some View {
        if review.blockers.isEmpty {
            Label(tr("Move to Trash", "Mover a la Papelera"), systemImage: "trash").font(.headline)
            ForEach(review.items.filter(\.safety.selectable)) { item in
                HStack {
                    Toggle(item.url.lastPathComponent, isOn: Binding(get: { selected.contains(item.id) }, set: { on in
                        if on { selected.insert(item.id) } else { selected.remove(item.id) }
                    })).toggleStyle(.checkbox).disabled(item.safety == .application)
                    Spacer()
                    if let size = item.size { Text(bytes(size)).foregroundStyle(.secondary) }
                }
                if item.safety == .optional { Text(item.reason).font(.caption).foregroundStyle(.secondary) }
            }
            Text(tr("Unselected items stay on your Mac. Restore from History while items remain in Trash.",
                    "Lo que no marques se conserva. Puedes restaurar desde Historial mientras los elementos sigan en la Papelera."))
                .foregroundStyle(.secondary)
        } else {
            ForEach(review.blockers, id: \.self) { Label($0, systemImage: "lock") }
        }
        let kept = review.items.filter { !$0.safety.selectable && $0.id != app.id }
        if !kept.isEmpty {
            DisclosureGroup(tr("Protected files", "Archivos protegidos") + " (\(kept.count))") {
                ForEach(kept) { item in
                    Text(item.id).font(.caption).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func uninstall() {
        guard ready else { return }
        if case .homebrew(let prefix, let package) = entry.origin {
            session.uninstallCask(app, package: package, prefix: prefix)
        } else if let review {
            session.proposal = .remove(review, selected)
        }
    }

    private func inspect() async {
        loading = true
        issue = nil
        review = nil
        selected = []
        size = nil
        running = false
        vendor = nil
        defer { if !Task.isCancelled { loading = false } }
        let app = self.app
        if !self.ignored, !entry.managed, entry.origin != .ambiguous {
            let tool = await Task.detached { Scanner.vendorTool(for: app) }.value
            guard !Task.isCancelled else { return }
            if let tool, entry.origin == .local || session.brew.enabled || tool == .docktopus {
                vendor = tool
                return
            }
        }
        guard entry.protection == nil else { return }
        switch entry.origin {
        case .ambiguous:
            issue = tr("Several installations match this name. Check their paths in Finder.",
                       "Varias instalaciones coinciden. Comprueba sus rutas en Finder.")
            return
        case .homebrew(_, let package):
            running = Scanner.running(app)
            if package.pinned { issue = tr("Unpin this cask in Homebrew first.", "Desfija primero el cask en Homebrew.") }
            if package.apps.count > 1 { issue = tr("This cask contains multiple apps: ", "Este cask contiene varias apps: ") + package.apps.joined(separator: ", ") }
            loading = false
            let measured = await Task.detached {
                guard (try? Stamp.read(app.url))?.directory == true else { return Int64?.none }
                return SafetyEngine.size(app.url)
            }.value
            if !Task.isCancelled { size = measured }
            return
        case .unchecked, .local: break
        }
        let ignored = session.ignored, snapshot = session.inventory
        let enabled = session.brew.enabled, packages = session.brew.inventory, prefix = session.brew.prefix
        do {
            try await Task.sleep(for: .milliseconds(140))
            let result = try await Task.detached {
                try Uninstaller.inspect(app, ignored: ignored, allowBrew: enabled, snapshot: snapshot, packages: packages, cachedPrefix: prefix)
            }.value
            try Task.checkCancellation()
            review = result
            running = result.running
            size = result.items.first?.size
            selected = result.initialSelection
        } catch {
            if !Task.isCancelled { issue = error.localizedDescription }
        }
    }
}
