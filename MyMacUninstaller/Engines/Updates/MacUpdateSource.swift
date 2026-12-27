import Foundation

enum MacUpdateSource: Equatable, Sendable {
    case store, sparkle(URL), vendor

    static func feed(in plist: NSDictionary) -> URL? {
        guard let key = plist["SUPublicEDKey"] as? String, Data(base64Encoded: key)?.count == 32,
              let value = plist["SUFeedURL"] as? String, let url = URL(string: value),
              url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }

    static func source(for entry: AppEntry) -> Self? {
        let app = entry.app
        guard !entry.managed, entry.origin != .ambiguous, RemovalScope.validID(app.bundle) else { return nil }
        if app.store { return .store }
        guard !app.team.isEmpty, RemovalScope.permitsBundle(app.bundle) else { return nil }
        if let feed = app.updateFeed { return .sparkle(feed) }
        return .vendor
    }

    var title: String {
        switch self {
        case .store: "App Store"
        case .sparkle: "Sparkle"
        case .vendor: tr("In the app", "Desde la app")
        }
    }
}

enum MacUpdateResult: Equatable, Sendable {
    case available(String, storeID: Int? = nil)
    case current
    case unknown

    var available: Bool {
        if case .available = self { return true }
        return false
    }

    static func store(_ data: Data, app: InstalledApp) throws -> Self {
        struct Lookup: Decodable {
            struct Item: Decodable {
                let kind: String
                let bundleId: String
                let version: String
                let trackId: Int
                let minimumOsVersion: String?
            }
            let results: [Item]
        }
        let matches = try JSONDecoder().decode(Lookup.self, from: data).results.filter {
            $0.kind == "mac-software" && $0.bundleId == app.bundle
        }
        guard matches.count == 1, let item = matches.first, item.trackId > 0 else { return .unknown }
        func numbers(_ value: String) -> [Int]? {
            let fields = value.split(separator: ".", omittingEmptySubsequences: false)
            var parts = fields.compactMap { Int($0) }
            guard !parts.isEmpty, fields.count == parts.count, parts.allSatisfy({ $0 >= 0 }) else { return nil }
            while parts.last == 0 { parts.removeLast() }
            return parts
        }
        guard let current = numbers(app.version), let latest = numbers(item.version) else { return .unknown }
        if let minimum = item.minimumOsVersion, let required = numbers(minimum) {
            let os = ProcessInfo.processInfo.operatingSystemVersion
            if [os.majorVersion, os.minorVersion, os.patchVersion].lexicographicallyPrecedes(required) { return .unknown }
        }
        return current.lexicographicallyPrecedes(latest) ? .available(item.version, storeID: item.trackId) : .current
    }
}
