import Foundation

enum Brew: String, CaseIterable, Identifiable, Sendable {
    case arm = "/opt/homebrew", intel = "/usr/local"
    var id: String { rawValue }
    var binary: String { rawValue + "/bin/brew" }

    static func valid(_ name: String) -> Bool {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        return [1, 2, 3].contains(parts.count) && parts.allSatisfy {
            $0.first?.isLetter == true || $0.first?.isNumber == true
        } && name.utf8.count <= 250 && name.allSatisfy {
            $0.isASCII && ($0.isLetter || $0.isNumber || "-_.+@/".contains($0))
        }
    }
}

struct Output: Sendable {
    let data: Data
    let error: String
    let status: Int32
    var text: String { String(decoding: data, as: UTF8.self) }
    func checked() throws -> Data {
        guard status == 0 else { throw Problem(String((error.isEmpty ? text : error).prefix(2500)) + " (exit \(status))") }
        return data
    }
}

struct BrewClient: Sendable {
    let prefix: Brew
    let run: @Sendable ([String]) throws -> Output

    func diagnostics() throws -> String {
        let output = try run(["doctor"])
        return output.text + output.error
    }
}
