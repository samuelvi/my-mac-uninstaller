import Foundation

enum Runner {
    // Both pipes must be drained concurrently, including when a command fails.
    static func run(_ path: String, _ arguments: [String], prefix: String = "") throws -> Output {
        let process = Process(), out = Pipe(), err = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = err
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        process.environment = [
            "PATH": "\(prefix)/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "USER": NSUserName(), "LOGNAME": NSUserName(), "LANG": "en_US.UTF-8",
            "TMPDIR": FileManager.default.temporaryDirectory.path,
            "HOMEBREW_NO_ANALYTICS": "1", "HOMEBREW_NO_AUTO_UPDATE": "1",
            "HOMEBREW_NO_INSTALL_CLEANUP": "1", "HOMEBREW_NO_AUTOREMOVE": "1",
            "HOMEBREW_NO_COLOR": "1", "HOMEBREW_NO_ENV_HINTS": "1",
            "HOMEBREW_NO_UPGRADE_QUIT_CASKS": "1", "GIT_TERMINAL_PROMPT": "0"
        ]
        try process.run()
        let errorPipe = err.fileHandleForReading
        let stderr = LockedData()
        let work = DispatchWorkItem {
            stderr.store(errorPipe.readDataToEndOfFile())
        }
        DispatchQueue.global().async(execute: work)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        work.wait()
        return Output(data: data, error: String(decoding: stderr.read(), as: UTF8.self),
                      status: process.terminationStatus)
    }

    private final class LockedData: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Data()
        func store(_ data: Data) { lock.withLock { value = data } }
        func read() -> Data { lock.withLock { value } }
    }
}
