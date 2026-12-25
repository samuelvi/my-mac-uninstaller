import Foundation

/// Shared path boundaries for inspection, removal and recovery of persisted receipts.
struct RemovalScope: Sendable {
    let roots: [URL]
    let library: URL

    static func validID(_ value: String) -> Bool {
        value.contains(".") && value.utf8.count < 240 &&
        value.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    static func permitsBundle(_ bundle: String) -> Bool {
        let id = bundle.lowercased()
        return validID(bundle) && id != "com.apple" && !id.hasPrefix("com.apple.") &&
            id != Bundle.main.bundleIdentifier?.lowercased()
    }

    func preferences(for bundle: String) -> URL {
        library.appendingPathComponent("Preferences/\(bundle).plist")
    }

    func permits(_ url: URL, bundle: String, directory: Bool) -> Bool {
        guard Self.permitsBundle(bundle), url.isFileURL, url.path == url.standardizedFileURL.path else {
            return false
        }
        if !directory { return url.path == preferences(for: bundle).path }
        return url.pathExtension.lowercased() == "app" &&
            roots.contains { url.path.hasPrefix($0.path + "/") } &&
            !url.deletingLastPathComponent().pathComponents.contains { $0.lowercased().hasSuffix(".app") }
    }
}
