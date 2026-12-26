import SwiftUI

struct Preferences: View {
    @Bindable var session: Session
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
                Text(tr("Starts in simulation. You can also authorize each action from its preview.",
                        "Arranca en simulación. También puedes autorizar cada operación en su vista previa."))
                Toggle(tr("Show in menu bar", "Mostrar en la barra de menús"), isOn: $menu)
            }
            AppUpdateSettings(updater: session.appUpdates)
            Section("Homebrew") {
                Toggle(tr("Allow Homebrew and network queries", "Permitir Homebrew y consultas de red"),
                       isOn: Binding(get: { brew.enabled }, set: { session.configureBrew(enabled: $0) }))
                Text(tr("Homebrew can contact repositories, OSV and GitHub with package identities and versions.", "Homebrew puede consultar repositorios, OSV y GitHub con identificadores y versiones."))
                if brew.enabled {
                    if Brew.detected.count > 1 {
                        Picker(tr("Installation", "Instalación"), selection: $brew.prefix) {
                            ForEach(Brew.detected) { prefix in Text(prefix.rawValue).tag(prefix) }
                        }.onChange(of: brew.prefix) { _, _ in session.configureBrew(enabled: true) }
                    }
                    Toggle("CISA KEV", isOn: $cisa)
                    Picker(tr("While open", "Mientras esté abierta"), selection: $days) {
                        Text("Manual").tag(0); Text(tr("Daily", "Diario")).tag(1); Text(tr("Weekly", "Semanal")).tag(7)
                    }
                    Toggle(tr("Notify about findings", "Notificar hallazgos"), isOn: $notify)
                }
            }
            if !session.ignored.isEmpty {
                Section(tr("Exclusions", "Exclusiones")) {
                    ForEach(session.ignored.sorted(), id: \.self) { bundle in
                        HStack { Text(bundle); Spacer(); Button(tr("Remove exclusion", "Quitar exclusión")) { session.exclude(bundle) } }
                    }
                }
            }
        }.formStyle(.grouped)
    }
}

private struct AppUpdateSettings: View {
    @Bindable var updater: AppUpdater
    @State private var token = ""
    private var trimmed: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Section("MyMacUninstaller") {
            let info = Bundle.main.infoDictionary
            let version = info?["CFBundleShortVersionString"] as? String ?? ""
            let build = info?["CFBundleVersion"] as? String ?? ""
            HStack {
                Text("\(version) (\(build))")
                Spacer()
                if updater.checking { ProgressView().controlSize(.small) }
                Button(tr("Check for Updates…", "Buscar actualizaciones…")) { updater.check() }
                    .accessibilityIdentifier("checkAppUpdates")
            }
            if updater.configured {
                Toggle(tr("Check daily while open", "Buscar a diario mientras esté abierta"), isOn: $updater.daily)
                Text(tr("Private releases require a GitHub token with read-only Contents access to samuelvi/my-mac-uninstaller.",
                        "Las versiones privadas requieren un token de GitHub con acceso de solo lectura a Contents de samuelvi/my-mac-uninstaller."))
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    SecureField(tr("GitHub token", "Token de GitHub"), text: $token)
                    Button(tr("Save in Keychain", "Guardar en el llavero")) {
                        updater.setToken(trimmed)
                        token = ""
                    }.disabled(trimmed.isEmpty || trimmed.contains(where: \.isWhitespace))
                    Button(tr("Remove token", "Eliminar token")) {
                        token = ""
                        updater.setToken(nil)
                    }
                }
                if let message = updater.message { Text(message).font(.callout) }
            } else {
                Text(tr("This build has no Sparkle public key.", "Esta compilación no incluye la clave pública de Sparkle."))
            }
        }.disabled(!updater.configured || updater.checking)
    }
}
