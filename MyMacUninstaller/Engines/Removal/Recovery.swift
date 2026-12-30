import Foundation

struct Recovery: Sendable {
    let journal: ReceiptJournal
    let trash: URL
    let scope: RemovalScope

    private func checkParent(_ entry: Receipt.Entry) throws {
        let parent = try Stamp.read(entry.original.deletingLastPathComponent())
        guard parent.device == entry.parent.device, parent.inode == entry.parent.inode else {
            throw Problem(tr("Parent directory changed", "La carpeta original cambió"))
        }
    }

    func execute(_ review: Review, selected: Set<String>, current: Review,
                 validate: () throws -> Void, move: (URL) async throws -> URL) async throws -> Receipt {
        let choices = try review.confirmedItems(selected, current: current)
        guard scope.permitsApp(review.app.url, bundle: review.app.bundle) else { throw Problem(review.app.id) }
        return try await moveToTrash(RemovedApp(review.app), choices: choices, validate: validate, move: move)
    }

    func clean(_ review: Cleanup, selected: Set<String>, current: Cleanup,
               validate: () throws -> Void, move: (URL) async throws -> URL) async throws -> Receipt {
        let choices = try review.confirmedItems(selected, current: current)
        for item in choices {
            guard let stamp = item.stamp,
                  scope.permitsResidue(item.url, bundle: review.app.bundle, directory: stamp.directory) else {
                throw Problem(item.id)
            }
        }
        return try await moveToTrash(review.app, choices: choices, validate: validate, move: move)
    }

    private func moveToTrash(_ app: RemovedApp, choices: [Candidate],
                             validate: () throws -> Void, move: (URL) async throws -> URL) async throws -> Receipt {
        let entries = try choices.map { item -> Receipt.Entry in
            guard let stamp = item.stamp,
                  scope.permits(item.url, bundle: app.bundle, directory: stamp.directory) else {
                throw Problem(item.id)
            }
            try stamp.verify(item.url)
            let entry = Receipt.Entry(original: item.url, stamp: stamp, parent: try Stamp.read(item.url.deletingLastPathComponent()))
            guard entry.parent.device == stamp.device else { throw Problem(item.id) }
            return entry
        }
        try validate()
        var record = Receipt(id: UUID(), date: Date(), name: app.name, version: app.version,
                             bundle: app.bundle, bytes: choices.compactMap(\.size).reduce(0,+), entries: entries)
        try journal.save(record)
        do {
            for index in entries.indices {
                let entry = entries[index]
                record.entries[index].state = .moving
                try journal.save(record)
                try validate()
                try checkParent(entry)
                try entry.stamp.verify(entry.original)
                let destination: URL
                do {
                    destination = try await move(entry.original)
                } catch {
                    if choices[index].safety == .application, let issue = AppTrashIssue(error),
                       (try? Stamp.read(entry.original)) == entry.stamp {
                        record.entries[index].state = .failed
                        throw issue
                    }
                    throw error
                }
                guard destination.isFileURL, destination.path == destination.standardizedFileURL.path,
                      destination.deletingLastPathComponent().path == trash.path,
                      !FileManager.default.fileExists(atPath: entry.original.path) else {
                    throw Problem(tr("Check Trash manually", "Revisa la Papelera manualmente"))
                }
                record.entries[index].destination = destination
                record.entries[index].state = .trashed
                try journal.save(record)
            }
        } catch {
            record.issue = error.localizedDescription
            try journal.save(record)
            throw error
        }
        return record
    }

    func restore(_ confirmed: Receipt, only: String? = nil, move: (URL, URL) throws -> Void) throws {
        var record = try journal.load(confirmed.id)
        let selection = Set(confirmed.restorePaths(only: only))
        guard record.bundle == confirmed.bundle, record.entries == confirmed.entries,
              !selection.isEmpty else {
            throw Problem(tr("Recovery selection changed. Review again.", "La selección de recuperación cambió. Vuelve a revisarla."))
        }
        for i in record.entries.indices.reversed() where selection.contains(record.entries[i].id) {
            let entry = record.entries[i]
            do {
                guard let source = entry.destination,
                      scope.permits(entry.original, bundle: record.bundle, directory: entry.stamp.directory),
                      source.deletingLastPathComponent().path == trash.path,
                      !FileManager.default.fileExists(atPath: entry.original.path) else {
                    throw Problem(tr("Cannot overwrite or restore: ", "No se puede sobrescribir o restaurar: ") + entry.id)
                }
                try checkParent(entry)
                record.entries[i].state = .restoring
                try journal.save(record)
                try entry.stamp.verify(source)
                try move(source, entry.original)
                try entry.stamp.verify(entry.original)
                record.entries[i].state = .restored
                if !record.entries.contains(where: { $0.state == .moving || $0.state == .restoring }) {
                    record.issue = nil
                }
                try journal.save(record)
            } catch {
                record.issue = error.localizedDescription
                try journal.save(record)
                throw error
            }
        }
    }
}
