import SwiftUI

struct Services: View {
    let session: Session
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tr("Background processes. Stopping a service leaves its package installed.",
                    "Procesos en segundo plano. Detener un servicio conserva el paquete instalado."))
                .foregroundStyle(.secondary).padding()
            Divider()
            List(session.brew.services) { service in
                let active = service.status == "started"
                HStack(spacing: 12) {
                    Circle().fill(active ? Color.green : Color.secondary).frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(service.name).fontWeight(.medium)
                        Text(status(service.status)).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(active ? tr("Stop…", "Detener…") : tr("Start…", "Iniciar…")) {
                        session.plan(active ? .stop : .start, [service.name])
                    }
                    Button(tr("Restart…", "Reiniciar…")) { session.plan(.restart, [service.name]) }
                }.padding(.vertical, 6)
            }.overlay {
                if session.brew.services.isEmpty && !session.busy {
                    ContentUnavailableView(tr("No services", "Sin servicios"), systemImage: "gearshape.2")
                }
            }
        }
    }

    private func status(_ value: String?) -> String {
        switch value {
        case "started": tr("Running", "En ejecución")
        case "none", "stopped": tr("Stopped", "Detenido")
        case "error": "Error"
        default: value ?? tr("Unknown", "Sin verificar")
        }
    }
}
