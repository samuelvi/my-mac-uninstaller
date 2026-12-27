import SwiftUI

private enum AppFilter: CaseIterable {
    case all, local, brew, protected

    var title: String {
        switch self {
        case .all: tr("All", "Todas")
        case .local: "Mac"
        case .brew: "Homebrew"
        case .protected: tr("Protected", "Protegidas")
        }
    }

    func includes(_ entry: AppEntry) -> Bool {
        switch self {
        case .all: true
        case .local: entry.origin == .local || entry.origin == .unchecked
        case .brew: entry.managed
        case .protected: entry.protection != nil || entry.origin == .ambiguous
        }
    }
}

extension AppEntry {
    var sourceLabel: String {
        switch origin {
        case .homebrew: "Homebrew"
        case .unchecked: tr("Check origin", "Origen sin verificar")
        case .ambiguous: tr("Ambiguous origin", "Origen ambiguo")
        case .local: app.store ? "App Store" : "Mac"
        }
    }
}

struct Applications: View {
    @Bindable var session: Session
    @State private var filter = AppFilter.all
    @State private var selectedID: String?

    var body: some View {
        let entries = session.catalog.entries
        let visible = entries.filter {
            filter.includes($0) && (session.query.isEmpty ||
                ($0.app.name + " " + $0.app.bundle).localizedCaseInsensitiveContains(session.query))
        }
        let current = visible.first { $0.id == selectedID } ?? visible.first { $0.protection == nil } ?? visible.first
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Picker(tr("Show", "Mostrar"), selection: $filter) {
                    ForEach(AppFilter.allCases, id: \.self) { item in Text(item.title).tag(item) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Text("\(visible.count)").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(tr("Search apps", "Buscar aplicaciones"), text: $session.query)
                        .textFieldStyle(.plain).accessibilityIdentifier("appSearch")
                    if !session.query.isEmpty {
                        Button { session.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).help(tr("Clear", "Limpiar"))
                    }
                }.padding(7).frame(minWidth: 140, maxWidth: 250)
                    .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
            }.padding(.horizontal, 18).padding(.vertical, 12)
            Divider()
            if !session.brew.enabled && !Brew.detected.isEmpty {
                HStack {
                    Label(tr("Check app ownership with Homebrew. May use the network.",
                             "Comprueba el origen de las apps con Homebrew. Puede usar la red."), systemImage: "shippingbox")
                        .font(.callout)
                    Spacer()
                    Button(tr("Enable Homebrew", "Activar Homebrew")) { session.configureBrew(enabled: true) }
                }.padding(.horizontal, 18).padding(.vertical, 9).background(Color.accentColor.opacity(0.08))
                Divider()
            }
            if let current {
                GeometryReader { area in
                    HSplitView {
                        ScrollViewReader { reader in
                            List(visible, selection: Binding<String?>(get: { current.id }, set: { selectedID = $0 })) { entry in
                                AppRow(entry: entry).tag(entry.id).id(entry.id)
                            }
                            .listStyle(.inset)
                            .accessibilityIdentifier("applicationList")
                            .onChange(of: current.id, initial: true) { _, id in reader.scrollTo(id) }
                        }
                        .frame(minWidth: 240, idealWidth: 318, maxWidth: 430)
                        .frame(height: area.size.height)
                        AppInspector(session: session, entry: current)
                            .id(current).frame(minWidth: 350, maxWidth: .infinity)
                            .frame(height: area.size.height)
                    }.frame(width: area.size.width, height: area.size.height)
                }
            } else if session.busy {
                ProgressView(tr("Reading applications…", "Leyendo aplicaciones…")).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(tr("No matching apps", "Sin aplicaciones coincidentes"), systemImage: "magnifyingglass",
                                       description: Text(tr("Try a different name or filter.", "Prueba con otro nombre o filtro.")))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .dropDestination(for: URL.self) { urls, _ in
            guard urls.count == 1, let url = urls.first, entries.contains(where: { $0.id == url.path }) else { return false }
            filter = .all
            session.query = ""
            selectedID = url.path
            return true
        }
    }
}

private struct AppRow: View {
    let entry: AppEntry
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: entry.id)).resizable().frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.app.name).fontWeight(.medium)
                Text(entry.sourceLabel + " · " + entry.app.version).font(.caption).foregroundStyle(.secondary)
            }.lineLimit(1)
            Spacer()
            if let reason = entry.protection {
                Image(systemName: "lock").foregroundStyle(.secondary).help(reason)
            }
        }.padding(.vertical, 5).contentShape(Rectangle())
    }
}

struct Remnants: View {
    @Bindable var session: Session
    private var target: RemovedApp? {
        session.followUps.first { $0.id == session.reviewID } ?? session.followUps.first
    }

    var body: some View {
        List {
            if let target {
                HStack {
                    Picker(tr("Review", "Revisar"), selection: Binding(
                        get: { target.id }, set: { session.reviewID = $0 }
                    )) {
                        ForEach(session.followUps) { app in
                            Text("\(app.name) · \(app.version)").tag(app.id)
                        }
                    }.frame(maxWidth: 350)
                    Spacer()
                    Button(tr("Dismiss", "Descartar")) { session.dismissFollowUp(target) }
                        .help(tr("Forget this review without moving files", "Olvidar esta revisión sin mover archivos"))
                }
                CleanupPanel(session: session, target: target).id(target)
            }
            Text(tr("Other possible preferences · read only. Other apps may still use them.",
                    "Otras posibles preferencias · solo lectura. Otras apps podrían usarlas.")).foregroundStyle(.secondary)
            ForEach((session.inventory?.remnants ?? []).filter {
                (session.query.isEmpty || $0.path.localizedCaseInsensitiveContains(session.query)) &&
                    $0.deletingPathExtension().lastPathComponent.lowercased() != target?.id
            }, id: \.self) { url in
                HStack {
                    Text(url.lastPathComponent)
                    Spacer()
                    Button("Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
            }
        }.searchable(text: $session.query, prompt: tr("Other preferences", "Otras preferencias"))
    }
}
