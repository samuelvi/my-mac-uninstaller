import SwiftUI

struct Dependencies: View {
    @Bindable var session: Session
    @State private var orphaned = false

    var body: some View {
        let inventory = session.brew.packages
        let rows = session.catalog.dependencies.filter {
            (session.query.isEmpty || $0.name.localizedCaseInsensitiveContains(session.query)) &&
            (!orphaned || $0.users(in: inventory).isEmpty)
        }
        VStack(spacing: 0) {
            HStack {
                TextField(tr("Search dependencies", "Buscar dependencias"), text: $session.query)
                Toggle(tr("Possible orphans", "Posibles huérfanas"), isOn: $orphaned)
            }.padding()
            Divider()
            List(rows) { item in
                let users = item.users(in: inventory)
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.name + " · " + item.installed).fontWeight(.medium)
                        Text(users.isEmpty ? tr("No known users. Homebrew will verify before removal.",
                                                "Sin usos conocidos. Homebrew lo verificará antes de desinstalar.") :
                                tr("Used by: ", "La usan: ") + users.joined(separator: ", "))
                            .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Spacer()
                    if item.pinned {
                        Label(tr("Pinned", "Fijada"), systemImage: "pin")
                    } else if users.isEmpty {
                        Button(tr("Uninstall…", "Desinstalar…")) { session.plan(.uninstall, [item.name], item.kind) }
                    }
                }.padding(.vertical, 6)
            }.overlay {
                if rows.isEmpty && !session.busy {
                    ContentUnavailableView(tr("No matching dependencies", "Sin dependencias coincidentes"),
                                           systemImage: "point.3.connected.trianglepath.dotted")
                }
            }
        }
    }
}
