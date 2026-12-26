import Foundation

struct PrivateUpdate: Sendable {
    let feed: URL
    let download: URL
    let archive: URLRequest

    static func latest() async throws -> PrivateUpdate {
        let token = try UpdateToken.read()
        func request(_ url: URL, accept: String = "application/octet-stream") -> URLRequest {
            var request = URLRequest(url: url, timeoutInterval: 30)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue(accept, forHTTPHeaderField: "Accept")
            return request
        }

        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request(GitHubRelease.latest, accept: "application/vnd.github+json"))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Problem(tr("Cannot read the latest release. Check the GitHub token and repository access.",
                             "No se puede consultar la última versión. Revisa el token y el acceso al repositorio."))
        }
        let assets = try JSONDecoder().decode(GitHubRelease.self, from: data).updateAssets()
        // Sparkle overrides Accept for feeds. Resolve GitHub's short-lived CDN link before starting it.
        let (_, redirect) = try await session.data(for: request(assets.feed))
        guard let http = redirect as? HTTPURLResponse, http.statusCode == 302,
              let location = http.value(forHTTPHeaderField: "Location"),
              let feed = URL(string: location), feed.scheme == "https",
              feed.host == "release-assets.githubusercontent.com" else {
            throw Problem(tr("GitHub did not provide a private feed link.",
                             "GitHub no proporcionó un enlace privado al catálogo."))
        }
        return PrivateUpdate(feed: feed, download: assets.download, archive: request(assets.archive))
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
