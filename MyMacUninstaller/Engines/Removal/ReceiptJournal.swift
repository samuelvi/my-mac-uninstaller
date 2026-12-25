import Foundation

struct Receipt: Codable, Identifiable, Sendable {
    enum State: String, Codable { case prepared, moving, trashed, restoring, restored, failed }
    struct Entry: Codable, Identifiable, Equatable, Sendable {
        let original: URL
        let stamp: Stamp
        let parent: Stamp
        var destination: URL?
        var state = State.prepared
        var id: String { original.path }
        var canRestore: Bool { destination != nil && (state == .trashed || state == .restoring) }
    }
    let id: UUID
    let date: Date
    let name: String
    let version: String
    let bundle: String
    let bytes: Int64
    var entries: [Entry]
    var issue: String?

    func restorePaths(only path: String? = nil) -> [String] {
        entries.reversed().compactMap { entry in
            guard entry.canRestore, path == nil || entry.id == path else { return nil }
            return entry.id
        }
    }
}

struct ReceiptJournal: Sendable {
    let directory: URL

    private func file(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".json")
    }

    func save(_ receipt: Receipt) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        _ = try Stamp.read(directory)
        try JSONEncoder().encode(receipt).write(to: file(receipt.id), options: .atomic)
    }

    func load(_ id: UUID) throws -> Receipt {
        try read(file(id))
    }

    private func read(_ url: URL) throws -> Receipt {
        guard try !Stamp.read(url).directory else { throw Problem(url.path) }
        let record = try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: url))
        guard url.lastPathComponent == file(record.id).lastPathComponent,
              Set(record.entries.map(\.id)).count == record.entries.count else { throw Problem(url.path) }
        return record
    }

    func history() throws -> [Receipt] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        _ = try Stamp.read(directory)
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.map(read).sorted { $0.date > $1.date }
    }
}
