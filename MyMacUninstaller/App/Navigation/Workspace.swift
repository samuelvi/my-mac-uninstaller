import SwiftUI
import SwiftData

func bytes(_ count: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
}

struct Workspace: View {
    @Bindable var session: Session
    @Environment(\.modelContext) private var context
    @State private var more = false
    private let timer = Timer.publish(every: 3600, on: .main, in: .common).autoconnect()
    private let tools: [SectionID] = [.discover, .taps, .alerts, .patches, .coverage]

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<SectionID?>(get: { session.page }, set: { if let page = $0 { session.page = page } })) {
                Section(tr("Mac apps", "Apps de Mac")) {
                    navigation([.apps, .macUpdates, .remnants])
                }
                Section("Homebrew") {
                    navigation([.installed, .updates, .services, .dependencies])
                    DisclosureGroup(isExpanded: $more) {
                        navigation(tools)
                    } label: {
                        Label(tr("More options", "Más opciones"), systemImage: "ellipsis.circle")
                    }
                }
                Section(tr("General", "General")) { navigation([.history, .permissions]) }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 186, ideal: 214, max: 265)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Label(session.live ? tr("Changes enabled", "Cambios activos") : tr("Simulation", "Simulación"),
                          systemImage: session.live ? "exclamationmark.triangle" : "lock.shield")
                        .foregroundStyle(session.live ? Color.orange : Color.secondary)
                    Spacer()
                    Button { session.page = .settings } label: {
                        Label(SectionID.settings.info.0, systemImage: "gearshape")
                    }.labelStyle(.iconOnly).buttonStyle(.borderless)
                        .accessibilityIdentifier("settings").help(SectionID.settings.info.0)
                }.font(.callout).padding(15)
            }
        } detail: {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .navigationTitle(session.page == .apps ? tr("Installed apps", "Aplicaciones instaladas") : session.page.info.0)
                .toolbar {
                    if session.busy { ProgressView().controlSize(.small) }
                    Button { session.refresh() } label: {
                        Label(tr("Reload inventory", "Recargar inventario"), systemImage: "arrow.clockwise")
                    }.help(tr("Reload inventory", "Recargar inventario"))
                }
        }
        .disabled(session.busy)
        .onChange(of: session.page) { _, value in
            session.query = ""
            if tools.contains(value) { more = true }
            if [.services, .taps, .updates].contains(value) { session.brewQuery(value) }
        }
        .onAppear {
            session.context = context
            session.refresh()
        }
        .onChange(of: session.busy) { _, busy in
            if !busy { session.appUpdates.check(background: true) }
        }
        .onReceive(timer) { _ in
            session.scheduledScan()
            session.appUpdates.check(background: true)
        }
        .sheet(item: $session.proposal) { proposal in
            Confirmation(session: session, proposal: proposal)
        }
        .alert("MyMacUninstaller", isPresented: Binding(get: { session.notice != nil }, set: { if !$0 { session.notice = nil } })) {
            Button(tr("OK", "Aceptar")) { session.notice = nil }
        } message: { Text(String((session.notice ?? "").prefix(1800))) }
    }

    private func navigation(_ pages: [SectionID]) -> some View {
        ForEach(pages) { page in
            Label(page.info.0, systemImage: page.info.1)
                .tag(page).accessibilityIdentifier(page.rawValue)
                .badge(page == .updates ? session.brew.updates.filter(\.canUpgrade).count :
                       page == .macUpdates ? session.macResults.values.filter(\.available).count : 0)
        }
    }

    @ViewBuilder private var content: some View {
        switch session.page {
        case .settings: Preferences(session: session)
        case .history: Activity(session: session)
        case .permissions: PermissionGuide(session: session)
        case .apps: Applications(session: session)
        case .macUpdates: MacUpdates(session: session)
        case .remnants: Remnants(session: session)
        default:
            if !session.brew.enabled || !session.brew.prefix.available {
                ContentUnavailableView {
                    Label("Homebrew", systemImage: "shippingbox")
                } description: {
                    Text(Brew.detected.isEmpty ? tr("Homebrew is not installed.", "Homebrew no está instalado.") :
                        tr("Homebrew can contact its repositories to check installed packages.",
                           "Homebrew puede consultar sus repositorios para comprobar los paquetes instalados."))
                } actions: {
                    if !Brew.detected.isEmpty {
                        Button(tr("Enable Homebrew", "Activar Homebrew")) { session.configureBrew(enabled: true) }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("enableHomebrew")
                    }
                    Link("brew.sh", destination: URL(string: "https://brew.sh/")!)
                }
            } else {
                switch session.page {
                case .alerts, .coverage, .patches: SecurityPanel(session: session)
                case .updates: Updates(session: session)
                case .services: Services(session: session)
                case .dependencies: Dependencies(session: session)
                default: BrewPanel(session: session).id(session.page)
                }
            }
        }
    }
}
