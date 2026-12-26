import SwiftUI
import SwiftData

struct Activity: View {
    let session: Session
    @Query(sort: \Event.date, order: .reverse) private var events: [Event]

    var body: some View {
        List {
            Section(tr("Recovery · requires items in Trash", "Recuperación · requiere elementos en la Papelera")) {
                ForEach(session.receipts) { record in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(record.name + " " + record.version).bold(); Text(record.date.formatted()); Text(bytes(record.bytes))
                            Spacer()
                            Button(tr("Restore all…", "Restaurar todo…")) { session.proposal = .restore(record, nil) }
                                .disabled(record.restorePaths().isEmpty)
                        }
                        if let issue = record.issue { Text(issue).foregroundStyle(.orange) }
                        ForEach(record.entries) { entry in
                            HStack {
                                Text(entry.id).textSelection(.enabled); Spacer(); Text(entry.state.rawValue).foregroundStyle(.secondary)
                                if entry.canRestore {
                                    Button(tr("Restore…", "Restaurar…")) { session.proposal = .restore(record, entry.id) }
                                } else if entry.state == .moving {
                                    Text(tr("Check Trash manually", "Revisa la Papelera manualmente")).foregroundStyle(.orange)
                                }
                            }
                        }
                    }.padding(.vertical, 8)
                }
            }
            Section(tr("Operations", "Operaciones")) {
                ForEach(events) { event in
                    VStack(alignment: .leading) {
                        Text(event.operation).bold(); Text(event.date.formatted() + " · " + event.result).foregroundStyle(.secondary)
                    }.textSelection(.enabled)
                }
            }
        }.overlay {
            if session.receipts.isEmpty && events.isEmpty { ContentUnavailableView(tr("No operations yet", "Sin operaciones todavía"), systemImage: "clock") }
        }
    }
}
