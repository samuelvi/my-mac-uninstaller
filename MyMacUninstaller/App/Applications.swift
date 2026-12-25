import SwiftUI

struct Applications: View {
    @Bindable var session: Session
    var filtered: [InstalledApp] {
        session.inventory.apps.filter {
            (session.page == .apps || session.inventory.protectedIDs.contains($0.id)) &&
            (session.query.isEmpty || ($0.name + " " + $0.bundle).localizedCaseInsensitiveContains(session.query))
        }
    }
    var body: some View {
        Group {
            if session.page == .remnants {
                List {
                    Text(tr("Possible leftovers only. Other applications may still use them. Read only.",
                            "Posibles residuos. Otras aplicaciones podrían utilizarlos. Solo lectura.")).foregroundStyle(.secondary)
                    ForEach(session.inventory.remnants.filter { session.query.isEmpty || $0.path.localizedCaseInsensitiveContains(session.query) }, id: \.self) { url in
                        HStack { Text(url.lastPathComponent); Spacer(); reveal(url) }
                    }
                }
            } else {
                HSplitView {
                    List(filtered) { app in
                        Button { session.inspect(app) } label: {
                            HStack(spacing: 10) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.id)).resizable().frame(width: 34, height: 34)
                                VStack(alignment: .leading) {
                                    Text(app.name).lineLimit(1).fontWeight(.medium)
                                    Text(app.version).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if session.inventory.protectedIDs.contains(app.id) { Image(systemName: "lock").foregroundStyle(.secondary) }
                            }.padding(5).contentShape(Rectangle())
                        }.buttonStyle(.plain).listRowBackground(session.review?.app.id == app.id ? Color.accentColor.opacity(0.13) : Color.clear)
                    }.frame(minWidth: 210, idealWidth: 260, maxWidth: 380)
                    if let review = session.review, filtered.contains(review.app) {
                        details(review)
                    } else {
                        ContentUnavailableView(tr("Select or drop an application", "Selecciona o arrastra una aplicación"), systemImage: "square.and.arrow.down")
                    }
                }
                .dropDestination(for: URL.self) { urls, _ in
                    guard urls.count == 1, let url = urls.first, let app = filtered.first(where: { $0.id == url.path }) else { return false }
                    session.inspect(app)
                    return true
                }
            }
        }.searchable(text: $session.query)
    }

    func reveal(_ url: URL) -> some View {
        Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Label("Finder", systemImage: "folder") }
            .labelStyle(.iconOnly).buttonStyle(.borderless).help(tr("Reveal in Finder", "Mostrar en Finder"))
    }

    func details(_ review: Review) -> some View {
        let app = review.app
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.id)).resizable().frame(width: 62, height: 62)
                    VStack(alignment: .leading) {
                        Text(app.name).font(.title.bold())
                        Text([app.version, app.architecture, app.store ? "App Store" : "macOS"].joined(separator: " · "))
                        Text(app.bundle + " · " + app.team).font(.caption).textSelection(.enabled)
                    }
                    Spacer()
                    Button(session.ignored.contains(app.bundle) ? tr("Include", "Incluir") : tr("Exclude", "Excluir")) { session.exclude(app.bundle) }
                }
                ForEach(review.blockers, id: \.self) { reason in Label(reason, systemImage: "lock.fill").foregroundStyle(.orange) }
                if let url = review.supportURL {
                    Link(tr("Manufacturer support", "Soporte del fabricante"), destination: url)
                }
                if review.running {
                    Button(tr("Ask to quit", "Solicitar cierre")) {
                        session.requestQuit(app)
                    }.disabled(!session.live || app.bundle == Bundle.main.bundleIdentifier)
                }
                ForEach(review.items) { item in
                    HStack {
                        if item.safety.selectable && review.blockers.isEmpty {
                            Toggle(item.url.lastPathComponent, isOn: Binding(get: { session.selected.contains(item.id) }, set: { on in
                                if on { session.selected.insert(item.id) } else { session.selected.remove(item.id) }
                            })).toggleStyle(.checkbox).labelsHidden().disabled(item.safety == .application)
                        } else { Image(systemName: "lock").foregroundStyle(.secondary) }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.reason).fontWeight(.medium)
                            Text(item.id).font(.caption).textSelection(.enabled).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let size = item.size { Text(bytes(size)).monospacedDigit() }
                        reveal(item.url)
                    }.padding(12).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                }
                ForEach(review.notes, id: \.self) { note in Text(note).foregroundStyle(.secondary).font(.caption) }
            }.padding(22)
        }.safeAreaInset(edge: .bottom) {
            HStack {
                Text("\(session.selected.count) · \(bytes(session.selectedBytes))").bold()
                Spacer()
                Button(tr("Review selection…", "Revisar selección…")) { session.proposal = .remove(review, session.selected) }
                    .buttonStyle(.borderedProminent).disabled(!review.blockers.isEmpty || !session.selected.contains(app.id))
            }.padding().background(.bar)
        }
    }
}
