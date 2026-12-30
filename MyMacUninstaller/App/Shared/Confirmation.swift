import SwiftUI

struct Confirmation: View {
    let session: Session
    let proposal: Proposal
    @State private var authorize = false

    private var warning: String {
        switch proposal {
        case .remove: tr("Finder may ask for authorization. Cancelling leaves the app and preferences in place. Keep items in Trash for recovery.",
                         "Finder puede pedir autorización. Si cancelas, se conservan la app y sus preferencias. No vacíes la Papelera si quieres restaurarlas.")
        case .cleanup: tr("Only the following items will move to Trash. Keep them there to allow recovery.",
                          "Solo estos elementos irán a la Papelera. Consérvalos allí para poder restaurarlos.")
        case .vendor: tr("The vendor controls removal. Its changes cannot be undone from History.",
                         "El fabricante controla la desinstalación. Sus cambios no se pueden deshacer desde Historial.")
        case .macUpdate: tr("Sparkle will check again and show the vendor’s update. Installing may restart the selected app.",
                            "Sparkle comprobará de nuevo la versión y mostrará la actualización. Instalarla puede reiniciar la app seleccionada.")
        case .restore: tr("Existing files will not be overwritten.", "No se sobrescribirán archivos existentes.")
        default: tr("Homebrew can change dependencies, run installers or stop services. There is no automatic undo.",
                    "Homebrew puede cambiar dependencias, ejecutar instaladores o detener servicios. No hay recuperación automática.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(proposal.title).font(.title2.bold()).lineLimit(2)
            Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !proposal.detail.isEmpty { Text(proposal.detail).lineSpacing(5) }
                    ForEach(proposal.plans, id: \.command) { plan in
                        Divider()
                        Text(plan.prefix.rawValue).font(.caption.monospaced())
                        if !plan.preview.isEmpty { Text(plan.preview).font(.callout) }
                        DisclosureGroup(tr("Technical details", "Detalles técnicos")) {
                            Text(plan.command).font(.caption.monospaced()).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).padding(12)
            }.frame(height: 206).background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
            if !session.live {
                Toggle(tr("Allow these changes once", "Autorizar estos cambios solo esta vez"), isOn: $authorize)
                    .toggleStyle(.checkbox).accessibilityIdentifier("authorizeOnce")
                Text(tr("Simulation stays on for the next operation.", "La siguiente operación seguirá en simulación."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button(tr("Cancel", "Cancelar")) { session.proposal = nil }.keyboardShortcut(.cancelAction)
                Button(proposal.action) { session.confirm(authorizedOnce: authorize) }
                    .buttonStyle(.borderedProminent)
                    .tint(proposal.action == Change.uninstall.title ? .red : .accentColor)
                    .disabled((!session.live && !authorize) || session.busy)
                    .accessibilityIdentifier("confirmOperation")
            }
        }.padding(24).frame(width: 560)
    }
}
