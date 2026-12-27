import Foundation

struct InstalledApp: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let bundle: String
    let version: String
    let team: String
    let architecture: String
    let store: Bool
    let groups: [String]
    let components: [String]
    var updateFeed: URL?
    var id: String { url.path }
}

struct RemovedApp: Codable, Hashable, Identifiable, Sendable {
    let name: String
    let version: String
    let bundle: String
    let path: String
    var id: String { bundle.lowercased() }

    init(_ app: InstalledApp) {
        name = app.name
        version = app.version
        bundle = app.bundle
        path = app.id
    }
}

enum Safety: Sendable {
    case application, optional, protected, blocked
    var selectable: Bool { self == .application || self == .optional }
}

struct Candidate: Identifiable, Hashable, Sendable {
    let url: URL
    let safety: Safety
    let reason: String
    let size: Int64?
    let stamp: Stamp?
    var id: String { url.path }
}

struct Review: Sendable {
    let app: InstalledApp
    let items: [Candidate]
    let blockers: [String]
    let notes: [String]
    let supportURL: URL?
    let running: Bool

    var initialSelection: Set<String> { blockers.isEmpty ? [app.id] : [] }

    func confirmedItems(_ selected: Set<String>, current: Review) throws -> [Candidate] {
        let choices = items.filter { selected.contains($0.id) }
        guard blockers.isEmpty, current.blockers.isEmpty, app == current.app,
              Set(choices.map(\.id)) == selected, choices.count == selected.count,
              choices.first?.id == app.id, choices.first?.safety == .application,
              choices.first?.stamp?.directory == true,
              choices.dropFirst().allSatisfy({ $0.safety == .optional && $0.stamp?.directory == false }),
              choices == current.items.filter({ selected.contains($0.id) }) else {
            throw Problem(tr("Review the selection again", "Vuelve a revisar la selección"))
        }
        return choices
    }
}
