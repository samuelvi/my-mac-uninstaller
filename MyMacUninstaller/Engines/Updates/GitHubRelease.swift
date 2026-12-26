import Foundation

struct GitHubRelease: Decodable, Sendable {
    static let api = "https://api.github.com/repos/samuelvi/my-mac-uninstaller/releases"
    static let latest = URL(string: "\(api)/latest")!

    struct Asset: Decodable, Sendable {
        let id: Int
        let name: String
        var apiURL: URL { URL(string: "\(GitHubRelease.api)/assets/\(id)")! }
    }

    private let assets: [Asset]
    private let draft: Bool
    private let prerelease: Bool
    private let tag_name: String

    func updateAssets() throws -> (feed: URL, archive: URL, download: URL) {
        let zip = "MyMacUninstaller-arm64.zip"
        guard !draft, !prerelease,
              tag_name.wholeMatch(of: /v[0-9]+\.[0-9]+\.[0-9]+/) != nil,
              let feed = assets.first(where: { $0.name == "appcast.xml" }), feed.id > 0,
              let archive = assets.first(where: { $0.name == zip }), archive.id > 0,
              let download = URL(string: "https://github.com/samuelvi/my-mac-uninstaller/releases/download/\(tag_name)/\(zip)")
        else { throw Problem(tr("Incomplete GitHub release.", "La versión publicada en GitHub está incompleta.")) }
        return (feed.apiURL, archive.apiURL, download)
    }
}
