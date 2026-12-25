import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension Brew {
    var available: Bool { FileManager.default.isExecutableFile(atPath: binary) }
    static var detected: [Self] { allCases.filter(\.available) }

    var client: BrewClient {
        BrewClient(prefix: self) { args in
            let path = URL(fileURLWithPath: binary).resolvingSymlinksInPath().path
            guard available, getuid() != 0, path.hasPrefix(rawValue + "/"),
                  try FileManager.default.attributesOfItem(atPath: path)[.ownerAccountID] as? NSNumber == NSNumber(value: getuid())
            else { throw Problem(tr("Check Homebrew ownership", "Revisa el propietario de Homebrew") + ": " + binary) }
            return try Runner.run("/usr/bin/arch", [self == .arm ? "-arm64" : "-x86_64", binary] + args, prefix: rawValue)
        }
    }
}

enum CISA {
    static func exploitedIDs() async -> Set<String>? {
        guard let url = URL(string: "https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json"),
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = body["vulnerabilities"] as? [[String: Any]] else { return nil }
        let ids = Set(rows.compactMap { $0["cveID"] as? String })
        return ids.isEmpty ? nil : ids
    }
}
