import SwiftUI
import SwiftData

func bytes(_ count: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
}

struct Workspace: View {
    @Bindable var session: Session
    @Environment(\.modelContext) private var context
    @AppStorage("brewEnabled") private var enabled = false
    private let timer = Timer.publish(every: 3600, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<SectionID?>(get: { session.page }, set: { if let page = $0 { session.page = page } })) {
                navigation([.overview])
                Section(tr("Mac", "Mac")) { navigation([.apps, .remnants, .protectedApps]) }
                Section("Homebrew") { navigation([.installed, .discover, .updates, .dependencies, .services, .taps]) }
                Section(tr("Security", "Seguridad")) { navigation([.alerts, .patches, .coverage]) }
                Section { navigation([.history, .settings]) }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 185, ideal: 210, max: 260)
            .safeAreaInset(edge: .bottom) {
                Label(session.live ? tr("Changes enabled", "Cambios activos") : tr("Simulation", "Simulación"),
                      systemImage: session.live ? "exclamationmark.triangle" : "lock.shield")
                    .font(.callout.weight(.medium)).foregroundStyle(session.live ? Color.orange : Color.secondary)
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
        } detail: {
            content.navigationTitle(session.page.info.0)
                .toolbar {
                    if session.busy { ProgressView().controlSize(.small) }
                    Button { session.refresh() } label: { Label(tr("Refresh", "Actualizar"), systemImage: "arrow.clockwise") }
                }
        }
        .disabled(session.busy)
        .onChange(of: session.page) { _, value in
            session.query = ""
            if [.services, .taps].contains(value) { session.brewQuery(value) }
        }
        .onAppear {
            session.context = context
            session.refresh()
        }
        .onReceive(timer) { _ in session.scheduledScan() }
        .sheet(item: $session.proposal) { proposal in
            VStack(alignment: .leading, spacing: 16) {
                Text(proposal.title).font(.title2.bold()).textSelection(.enabled)
                if case .brew = proposal {
                    Label(tr("Homebrew may change dependencies, run installers or stop services. No automatic undo.",
                             "Homebrew puede modificar dependencias, ejecutar instaladores o detener servicios. No hay deshacer automático."),
                          systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                ScrollView { Text(proposal.detail).font(.system(.body, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(height: 225)
                if !session.live { Text(tr("Preview only. Enable changes for this session in Settings.", "Solo simulación. Habilita los cambios para esta sesión en Ajustes.")) }
                HStack {
                    Spacer()
                    Button(tr("Close", "Cerrar")) { session.proposal = nil }.keyboardShortcut(.cancelAction)
                    Button(tr("Confirm changes", "Confirmar cambios"), role: .destructive) { session.confirm() }
                        .disabled(!session.live || session.busy)
                }
            }.padding(24).frame(width: 580)
        }
        .alert("MyMacUninstaller", isPresented: Binding(get: { session.notice != nil }, set: { if !$0 { session.notice = nil } })) {
            Button("OK") { session.notice = nil }
        } message: { Text(String((session.notice ?? "").prefix(1800))) }
    }

    func navigation(_ pages: [SectionID]) -> some View {
        ForEach(pages) { page in
            Label(page.info.0, systemImage: page.info.1).tag(page).accessibilityIdentifier(page.rawValue)
        }
    }

    @ViewBuilder var content: some View {
        switch session.page {
        case .overview: Overview(session: session)
        case .settings: Preferences(session: session)
        case .history: Activity(session: session)
        case .apps, .protectedApps, .remnants: Applications(session: session)
        default:
            if !enabled || !session.brew.prefix.available {
                ContentUnavailableView {
                    Label("Homebrew", systemImage: "shippingbox")
                } description: {
                    Text(enabled ? tr("No supported installation detected.", "No se detectó una instalación compatible.") :
                        tr("Enable Homebrew and online queries in Settings.", "Activa Homebrew y las consultas en línea en Ajustes."))
                } actions: {
                    Button(SectionID.settings.info.0) { session.page = .settings }
                    Link("brew.sh", destination: URL(string: "https://brew.sh/")!)
                }
            } else if [.alerts, .coverage, .patches].contains(session.page) {
                SecurityPanel(session: session)
            } else { BrewPanel(session: session).id(session.page) }
        }
    }
}

private struct Overview: View {
    let session: Session
    @AppStorage("brewEnabled") private var enabled = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 18) {
                    Image(systemName: "macbook.and.iphone").font(.system(size: 43)).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(Host.current().localizedName ?? "Mac").font(.largeTitle.bold())
                        Text(ProcessInfo.processInfo.operatingSystemVersionString + " · Apple Silicon").foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 14) {
                    tile(.apps, session.inventory.apps.count, .blue)
                    tile(.updates, session.brew.inventory == nil ? nil : session.brew.updates.count, .indigo)
                    tile(.alerts, session.brew.report?.alerts.count, .orange)
                }
                if let disk = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
                   let total = disk.volumeTotalCapacity, let available = disk.volumeAvailableCapacity, total > 0 {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(tr("Storage", "Almacenamiento")).font(.headline)
                            Spacer()
                            Text(bytes(Int64(available)) + tr(" available", " disponibles")).foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(total - available), total: Double(total)).tint(.teal)
                        Text(tr("Current selection: ", "Selección actual: ") + bytes(session.selectedBytes))
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(18).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
                }
                Text(tr("Review your Mac", "Revisa tu Mac")).font(.title2.bold())
                action(.apps, tr("Review files before moving an app to Trash.", "Revisa los archivos antes de mover una app a la Papelera."))
                Divider()
                action(enabled ? .coverage : .settings, session.brew.report?.date.formatted() ?? tr("Security scan pending", "Análisis de seguridad pendiente"))
                Divider()
                action(.history, tr("Review operations and restore available items.", "Consulta operaciones y recupera elementos disponibles."))
            }.padding(32).frame(maxWidth: 950)
        }
    }
    func action(_ page: SectionID, _ text: String) -> some View {
        Button { session.page = page } label: {
            HStack(spacing: 14) {
                Image(systemName: page.info.1).font(.title2).foregroundStyle(.tint).frame(width: 30)
                VStack(alignment: .leading) { Text(page.info.0).bold(); Text(text).foregroundStyle(.secondary) }
                Spacer(); Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    func tile(_ page: SectionID, _ value: Int?, _ color: Color) -> some View {
        Button { session.page = page } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(value.map(String.init) ?? "—").font(.system(size: 32, weight: .semibold, design: .rounded))
                    Spacer(); Image(systemName: page.info.1).font(.title).foregroundStyle(color)
                }
                Text(page.info.0).font(.headline)
            }.padding(18).background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain)
    }
}

private struct Preferences: View {
    @Bindable var session: Session
    @AppStorage("brewEnabled") var enabled = false
    @AppStorage("notify") var notify = false
    @AppStorage("cisa") var cisa = false
    @AppStorage("days") var days = 0
    @AppStorage("menu") var menu = false
    var body: some View {
        @Bindable var brew = session.brew
        Form {
            Section(tr("Safety", "Seguridad")) {
                Toggle(tr("Allow changes until quit", "Permitir cambios hasta salir"), isOn: $session.live)
                    .accessibilityIdentifier("live")
                Text(tr("Starts in simulation. Use only in an isolated test account until verified on macOS.", "Arranca en simulación. Usa solo una cuenta de prueba aislada hasta validar en macOS."))
                Toggle(tr("Show in menu bar", "Mostrar en la barra de menús"), isOn: $menu)
            }
            Section("Homebrew") {
                Toggle(tr("Allow Homebrew and network queries", "Permitir Homebrew y consultas de red"), isOn: $enabled)
                    .onChange(of: enabled) { _, active in
                        session.brew.clear()
                        if active { session.refresh() }
                    }
                Text(tr("Homebrew can contact repositories, OSV and GitHub with package identities and versions.", "Homebrew puede consultar repositorios, OSV y GitHub con identificadores y versiones."))
                if enabled {
                    Picker(tr("Installation", "Instalación"), selection: $brew.prefix) {
                        ForEach(Brew.detected) { prefix in Text(prefix.rawValue).tag(prefix) }
                    }.onChange(of: brew.prefix) { _, _ in brew.clear(); session.refresh() }
                    Toggle("CISA KEV", isOn: $cisa)
                    Picker(tr("While open", "Mientras esté abierta"), selection: $days) {
                        Text("Manual").tag(0); Text(tr("Daily", "Diario")).tag(1); Text(tr("Weekly", "Semanal")).tag(7)
                    }
                    Toggle(tr("Notify about findings", "Notificar hallazgos"), isOn: $notify)
                }
            }
            Section(tr("Exclusions", "Exclusiones")) {
                ForEach(session.ignored.sorted(), id: \.self) { bundle in
                    HStack { Text(bundle); Spacer(); Button(tr("Remove exclusion", "Quitar exclusión")) { session.exclude(bundle) } }
                }
            }
        }.formStyle(.grouped)
    }
}

private struct Activity: View {
    let session: Session
    @Query(sort: \Event.date, order: .reverse) private var events: [Event]
    var body: some View {
        List {
            Section(tr("Recovery · requires items in Trash", "Recuperación · requiere elementos en la Papelera")) {
                ForEach(session.receipts) { record in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(record.name + " " + record.version).bold(); Text(record.date.formatted()); Text(bytes(record.bytes))
                            Spacer()
                            Button(tr("Restore all…", "Restaurar todo…")) { session.proposal = .restore(record, nil) }
                                .disabled(record.restorePaths().isEmpty)
                        }
                        if let issue = record.issue { Text(issue).foregroundStyle(.orange) }
                        ForEach(record.entries) { entry in
                            HStack {
                                Text(entry.id).textSelection(.enabled); Spacer(); Text(entry.state.rawValue).foregroundStyle(.secondary)
                                if entry.canRestore {
                                    Button(tr("Restore…", "Restaurar…")) { session.proposal = .restore(record, entry.id) }
                                } else if entry.state == .moving {
                                    Text(tr("Check Trash manually", "Revisa la Papelera manualmente")).foregroundStyle(.orange)
                                }
                            }
                        }
                    }.padding(.vertical, 8)
                }
            }
            Section(tr("Operations", "Operaciones")) {
                ForEach(events) { event in
                    VStack(alignment: .leading) {
                        Text(event.operation).bold(); Text(event.date.formatted() + " · " + event.result).foregroundStyle(.secondary)
                    }.textSelection(.enabled)
                }
            }
        }.overlay {
            if session.receipts.isEmpty && events.isEmpty { ContentUnavailableView(tr("No operations yet", "Sin operaciones todavía"), systemImage: "clock") }
        }
    }
}
