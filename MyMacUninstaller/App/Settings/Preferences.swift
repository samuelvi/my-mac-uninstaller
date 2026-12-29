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
                    .accessibilityIdentifier("dailyAppUpdates")
                Text(tr("Checks public releases on GitHub without signing in. You decide whether to install each update.",
                        "Consulta las versiones públicas de GitHub sin iniciar sesión. Tú decides si instalas cada actualización."))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text(tr("This build has no Sparkle public key.", "Esta compilación no incluye la clave pública de Sparkle."))
            }
        }.disabled(!updater.configured || updater.checking)
    }
}
