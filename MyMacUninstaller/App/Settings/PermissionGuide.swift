import SwiftUI

struct PermissionGuide: View {
    let session: Session
    @Environment(\.scenePhase) private var phase
    @State private var waitingForSettings = false
    @State private var confirmRelaunch = false

    var body: some View {
        Form {
            if let app = session.deniedApp {
                Section {
                    Label(tr("macOS denied the move to Trash: ", "macOS denegó el traslado a la Papelera: ") + app.name,
                          systemImage: "exclamationmark.triangle").font(.headline)
                    Text(app.path).textSelection(.enabled)
                    Text(tr("Your preferences are still in place. Review permissions or finish in Finder below.",
                            "Se conservan tus preferencias. Revisa los permisos o termina en Finder siguiendo las instrucciones de abajo."))
                }
            }
            Section(tr("1. Check the running copy", "1. Comprueba qué copia está abierta")) {
                Text(Bundle.main.bundleURL.path).textSelection(.enabled)
                if !session.installedCopy {
                    Label(tr("Quit with ⌘Q. Copy MyMacUninstaller to Applications, eject the disk image and open the installed copy.",
                             "Sal con ⌘Q. Copia MyMacUninstaller a Aplicaciones, expulsa la imagen de disco y abre la copia instalada."),
                          systemImage: "info.circle")
                }
            }
            Section(tr("2. Allow app management", "2. Permite gestionar apps")) {
                Text(tr("To allow updates or removal of other apps, open System Settings > Privacy & Security > App Management. Enable MyMacUninstaller. If it is missing, use + to add the installed copy if available.",
                        "Para permitir que MyMacUninstaller actualice o elimine otras apps, actívala en Ajustes del Sistema > Privacidad y seguridad > Gestión de apps. Si no aparece y ves el botón +, añade la copia instalada."))
                Button(tr("Open App Management", "Abrir Gestión de apps")) { openSettings() }
                    .buttonStyle(.borderedProminent).accessibilityIdentifier("openAppManagement")
            }
            Section(tr("3. Return and review", "3. Vuelve y revisa")) {
                Text(tr("Returning from Settings refreshes the inventory. Only a new, confirmed operation can check permission to move the app. macOS may also ask for an administrator.",
                        "Al volver de Ajustes se recarga el inventario. Solo una nueva operación confirmada comprueba el permiso de traslado. macOS también puede pedir autorización de un administrador."))
                HStack {
                    Button(tr("Reload inventory", "Recargar inventario")) { session.refresh() }
                    Button(tr("Review app", "Revisar app")) {
                        if let app = session.deniedApp { session.selectedAppID = app.path }
                        session.page = .apps
                    }.accessibilityIdentifier("reviewAfterPermissions")
                }
                Text(tr("If the change hasn't taken effect, quit and reopen just MyMacUninstaller. Closing the window is not enough.",
                        "Si el cambio no surte efecto, cierra y vuelve a abrir solo MyMacUninstaller. Cerrar la ventana no basta."))
                Button(tr("Restart MyMacUninstaller…", "Reiniciar MyMacUninstaller…")) { confirmRelaunch = true }
                    .disabled(!session.canRelaunch).accessibilityIdentifier("restartApp")
                if session.installedCopy && !session.canRelaunch {
                    Text(tr("Wait for the current operation or update check to finish.",
                            "Espera a que termine la operación o la búsqueda de actualizaciones.")).font(.callout)
                }
            }
            if let app = session.deniedApp {
                Section(tr("Finish in Finder", "Terminar en Finder")) {
                    Text(tr("Check the selected app, press ⌘⌫ and authorize if asked. To restore a manual move, use Finder. Keep the item in Trash.",
                            "Comprueba la app seleccionada, pulsa ⌘⌫ y autoriza si se solicita. Si haces el traslado manualmente, restaura desde Finder. Conserva el elemento en la Papelera."))
                    HStack {
                        Button(tr("Show in Finder", "Mostrar en Finder")) {
                            session.reviewID = app.id
                            session.page = .remnants
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
                        }
                        Button(tr("Check leftovers", "Revisar residuos")) {
                            session.reviewID = app.id
                            session.page = .remnants
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: phase) { _, value in
            guard value == .active, waitingForSettings else { return }
            waitingForSettings = false
            session.refresh()
        }
        .alert(tr("Restart MyMacUninstaller?", "¿Reiniciar MyMacUninstaller?"), isPresented: $confirmRelaunch) {
            Button(tr("Cancel", "Cancelar"), role: .cancel) {}
            Button(tr("Restart app", "Reiniciar app")) { session.relaunch() }.disabled(!session.canRelaunch)
        } message: {
            Text(tr("The app will reopen in simulation mode. No operation will be repeated.",
                    "La app volverá a abrirse en simulación. No se repetirá ninguna operación."))
        }
    }

    private func openSettings() {
        // macOS may open the parent pane instead. Keep the manual steps visible.
        let security = "x-apple.systempreferences:com.apple.preference.security"
        for path in [security + "?Privacy_AppBundles", security] {
            if let url = URL(string: path), NSWorkspace.shared.open(url) {
                waitingForSettings = true
                return
            }
        }
        session.notice = tr("Open System Settings > Privacy & Security > App Management manually.",
                            "Abre manualmente Ajustes del Sistema > Privacidad y seguridad > Gestión de apps.")
    }
}
