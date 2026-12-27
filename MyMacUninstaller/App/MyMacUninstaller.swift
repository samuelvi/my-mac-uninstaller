import SwiftUI
import SwiftData

@Model final class Event {
    var date: Date
    var operation: String
    var result: String
    init(_ operation: String, _ result: String) {
        date = Date()
        self.operation = operation
        self.result = result
    }
}

@main struct MyMacUninstaller: App {
    @State private var session = Session()
    @AppStorage("menu") private var menu = false
    var body: some Scene {
        Window("MyMacUninstaller", id: "main") {
            Workspace(session: session)
                .frame(minWidth: 970, minHeight: 640)
        }
        .modelContainer(for: Event.self)
        .defaultSize(width: 1150, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(tr("Check for Updates…", "Buscar actualizaciones…")) { session.appUpdates.check() }
                    .disabled(!session.appUpdates.configured || session.appUpdates.checking || session.busy ||
                              session.proposal != nil || session.macProgress != nil)
            }
            CommandGroup(after: .toolbar) {
                Button(tr("Refresh inventory", "Actualizar inventario")) { session.refresh() }
                    .keyboardShortcut("r").disabled(session.busy)
            }
        }
        MenuBarExtra("MyMacUninstaller", systemImage: "shield.checkered", isInserted: $menu) {
            MenuActions(session: session)
        }
    }
}

private struct MenuActions: View {
    let session: Session
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        ForEach([SectionID.apps, .macUpdates, .updates, .alerts]) { page in
            Button(page.info.0) {
                session.page = page
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
        }
        Divider()
        Button(tr("Quit", "Salir")) { NSApp.terminate(nil) }.disabled(session.busy)
    }
}
