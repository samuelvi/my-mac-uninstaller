import Foundation
import Testing
@testable import UninstallerCore

private func release(tag: String = "v0.2.1", draft: Bool = false, beta: Bool = false,
                     archive: String = "MyMacUninstaller-arm64.zip") throws -> GitHubRelease {
    let json = """
    {"tag_name":"\(tag)","draft":\(draft),"prerelease":\(beta),"assets":[
      {"name":"MyMacUninstaller-arm64.dmg","id":9},
      {"name":"\(archive)","id":10,"url":"https://other.invalid/file"},
      {"name":"appcast.xml","id":11,"browser_download_url":"https://other.invalid/feed"}
    ]}
    """
    return try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
}

@Test func onlyUseRepositoryAssetIDsForPrivateDownloads() throws {
    let assets = try release().updateAssets()
    #expect(assets.feed.absoluteString == "https://api.github.com/repos/samuelvi/my-mac-uninstaller/releases/assets/11")
    #expect(assets.archive.absoluteString == "https://api.github.com/repos/samuelvi/my-mac-uninstaller/releases/assets/10")
    #expect(assets.download.absoluteString == "https://github.com/samuelvi/my-mac-uninstaller/releases/download/v0.2.1/MyMacUninstaller-arm64.zip")
}

@Test func rejectUnpublishedOrIncompleteAppUpdates() throws {
    for candidate in try [release(draft: true), release(beta: true), release(tag: "v0.2.1-beta.1"),
                          release(tag: "v0.2.1/../other"), release(archive: "wrong.zip")] {
        #expect(throws: Problem.self) { try candidate.updateAssets() }
    }
}
